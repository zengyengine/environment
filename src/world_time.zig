//! Configurable world clock driven by explicit simulation ticks or deltas.
//!
//! This clock is independent of wall time and of Zengy's frame `Time`/`Clock`.
//! Advancing world time never changes the engine timestep.

const std = @import("std");

/// Hour-change notification produced by `advance*`.
pub const HourEvent = struct {
    previous_hour: u32,
    hour: u32,
    day_index: u64,
};

/// Persistent snapshot of a `WorldTime` clock.
pub const Snapshot = struct {
    tick: u64,
    seconds: f64,
    time_scale: f64,
    paused: bool,
    ticks_per_second: u32,
    seconds_per_day: f64,
    hours_per_day: u32,
    tick_remainder: f64,
};

/// Calendar clock owned by the consumer. Multiple instances may coexist.
pub const WorldTime = struct {
    /// Simulation ticks advanced so far, after pause/scale.
    tick: u64 = 0,
    /// World seconds elapsed.
    seconds: f64 = 0,
    /// Simulation ticks that correspond to one unscaled second.
    ticks_per_second: u32 = 60,
    /// Multiplier applied to incoming deltas.
    time_scale: f64 = 1,
    /// When true, scaled advances do nothing.
    paused: bool = false,
    /// Length of one world day in world seconds.
    seconds_per_day: f64 = 86_400,
    /// Number of labeled hours in one configured day.
    hours_per_day: u32 = 24,
    /// Fractional simulation ticks not yet applied by `advanceSeconds`.
    tick_remainder: f64 = 0,
    /// Last emitted hour, used to detect hour changes.
    last_hour: u32 = 0,

    /// Creates a clock starting at `initial_seconds`.
    pub fn init(options: struct {
        ticks_per_second: u32 = 60,
        time_scale: f64 = 1,
        initial_seconds: f64 = 0,
        seconds_per_day: f64 = 86_400,
        hours_per_day: u32 = 24,
    }) WorldTime {
        var clock = WorldTime{
            .ticks_per_second = if (options.ticks_per_second == 0) 60 else options.ticks_per_second,
            .time_scale = options.time_scale,
            .seconds = if (std.math.isFinite(options.initial_seconds)) options.initial_seconds else 0,
            .seconds_per_day = options.seconds_per_day,
            .hours_per_day = if (options.hours_per_day == 0) 24 else options.hours_per_day,
        };
        clock.last_hour = clock.hour();
        return clock;
    }

    /// Advances by unscaled host seconds. Fractional ticks are kept for the next call.
    /// Negative or non-finite deltas are ignored.
    pub fn advanceSeconds(self: *WorldTime, delta_seconds: f64) ?HourEvent {
        if (self.paused or !(delta_seconds > 0) or !std.math.isFinite(delta_seconds)) return null;
        if (!(self.time_scale >= 0) or !std.math.isFinite(self.time_scale)) return null;
        const scaled = delta_seconds * self.time_scale;
        const ticks = scaled * @as(f64, @floatFromInt(self.ticks_per_second)) + self.tick_remainder;
        if (!std.math.isFinite(ticks) or ticks <= 0) return null;
        const whole = @floor(ticks);
        self.tick_remainder = ticks - whole;
        if (whole < 1) return null;
        return self.advanceTicks(@intFromFloat(whole));
    }

    /// Advances by an explicit number of simulation ticks.
    pub fn advanceTicks(self: *WorldTime, ticks: u64) ?HourEvent {
        if (self.paused or ticks == 0) return null;
        const previous = self.hour();
        self.tick +%= ticks;
        const dt = @as(f64, @floatFromInt(ticks)) / @as(f64, @floatFromInt(self.ticks_per_second));
        self.seconds += dt;
        const current = self.hour();
        self.last_hour = current;
        if (current == previous) return null;
        return .{ .previous_hour = previous, .hour = current, .day_index = self.dayIndex() };
    }

    /// Fraction of the configured day in `[0, 1)`.
    pub fn dayFraction(self: WorldTime) f64 {
        if (!(self.seconds_per_day > 0) or !std.math.isFinite(self.seconds_per_day)) return 0;
        var remainder = @mod(self.seconds, self.seconds_per_day);
        if (remainder < 0) remainder += self.seconds_per_day;
        return remainder / self.seconds_per_day;
    }

    /// Whole days elapsed, including negative time before day 0.
    pub fn dayIndex(self: WorldTime) u64 {
        if (!(self.seconds_per_day > 0)) return 0;
        const days = @floor(self.seconds / self.seconds_per_day);
        if (days <= 0) return 0;
        return @intFromFloat(days);
    }

    /// Hour of day in `0..hours_per_day-1`.
    pub fn hour(self: WorldTime) u32 {
        const hours_per_day = if (self.hours_per_day == 0) 24 else self.hours_per_day;
        const hours = self.dayFraction() * @as(f64, @floatFromInt(hours_per_day));
        const truncated: u32 = @intFromFloat(@floor(hours));
        return truncated % hours_per_day;
    }

    /// Copies serializable state.
    pub fn snapshot(self: WorldTime) Snapshot {
        return .{
            .tick = self.tick,
            .seconds = self.seconds,
            .time_scale = self.time_scale,
            .paused = self.paused,
            .ticks_per_second = self.ticks_per_second,
            .seconds_per_day = self.seconds_per_day,
            .hours_per_day = self.hours_per_day,
            .tick_remainder = self.tick_remainder,
        };
    }

    /// Restores a previously captured snapshot.
    pub fn restore(self: *WorldTime, state: Snapshot) void {
        self.tick = state.tick;
        self.seconds = state.seconds;
        self.time_scale = state.time_scale;
        self.paused = state.paused;
        self.ticks_per_second = if (state.ticks_per_second == 0) 60 else state.ticks_per_second;
        self.seconds_per_day = state.seconds_per_day;
        self.hours_per_day = if (state.hours_per_day == 0) 24 else state.hours_per_day;
        self.tick_remainder = if (std.math.isFinite(state.tick_remainder) and state.tick_remainder >= 0) state.tick_remainder else 0;
        self.last_hour = self.hour();
    }
};

test "world time is deterministic and independent of pause" {
    var clock = WorldTime.init(.{ .ticks_per_second = 60, .time_scale = 30, .initial_seconds = 21_600 });
    try std.testing.expectEqual(@as(u32, 6), clock.hour());
    const event = clock.advanceSeconds(120); // 120s * 30 = 3600 world seconds = 1 hour
    try std.testing.expect(event != null);
    try std.testing.expectEqual(@as(u32, 7), clock.hour());

    const saved = clock.snapshot();
    _ = clock.advanceSeconds(120);
    clock.restore(saved);
    try std.testing.expectEqual(@as(u32, 7), clock.hour());

    clock.paused = true;
    try std.testing.expect(clock.advanceTicks(60) == null);
    try std.testing.expectEqual(@as(u32, 7), clock.hour());
}

test "fractional frame deltas accumulate instead of disappearing" {
    var clock = WorldTime.init(.{ .ticks_per_second = 60 });
    var i: u32 = 0;
    while (i < 120) : (i += 1) _ = clock.advanceSeconds(1.0 / 120.0);
    try std.testing.expectEqual(@as(u64, 60), clock.tick);
    try std.testing.expectApproxEqAbs(@as(f64, 1), clock.seconds, 1e-9);
}

test "custom day length keeps its own hour count" {
    var clock = WorldTime.init(.{ .seconds_per_day = 36 * 3600, .hours_per_day = 36, .initial_seconds = 30 * 3600 });
    try std.testing.expectEqual(@as(u32, 30), clock.hour());
}

test "same tick sequence reproduces the same day fraction" {
    var a = WorldTime.init(.{ .time_scale = 2 });
    var b = WorldTime.init(.{ .time_scale = 2 });
    var i: u32 = 0;
    while (i < 180) : (i += 1) {
        _ = a.advanceTicks(1);
        _ = b.advanceTicks(1);
    }
    try std.testing.expectEqual(a.seconds, b.seconds);
    try std.testing.expectEqual(a.dayFraction(), b.dayFraction());
}
