//! Open weather profiles and deterministic transitions.
//!
//! Profiles are numeric channels, not a closed enum. Applications may register
//! additional named profiles without changing this module.

const std = @import("std");
const math = @import("zengy_foundation").math;

/// Named atmospheric values. Consumers may supply their own profiles through
/// `setProfile` or `transitionTo`; this type stores the built-in numeric channels.
pub const Profile = struct {
    id: []const u8 = "clear",
    cloud_coverage: f32 = 0,
    precipitation: f32 = 0,
    humidity: f32 = 0,
    wind_intensity: f32 = 0,
    visibility: f32 = 1,
    temperature_c: f32 = 20,

    /// Linearly blends each numeric channel toward `target`.
    pub fn blend(self: Profile, target: Profile, amount: f32) Profile {
        const t = math.clamp01(amount);
        return .{
            .id = if (t < 1) self.id else target.id,
            .cloud_coverage = mix(self.cloud_coverage, target.cloud_coverage, t),
            .precipitation = mix(self.precipitation, target.precipitation, t),
            .humidity = mix(self.humidity, target.humidity, t),
            .wind_intensity = mix(self.wind_intensity, target.wind_intensity, t),
            .visibility = mix(self.visibility, target.visibility, t),
            .temperature_c = mix(self.temperature_c, target.temperature_c, t),
        };
    }
};

/// Built-in starter profiles. Consumers may ignore them and register their own.
pub const builtin_profiles = [_]Profile{
    .{ .id = "clear", .cloud_coverage = 0.10, .precipitation = 0.00, .humidity = 0.35, .wind_intensity = 2, .visibility = 1.00, .temperature_c = 22 },
    .{ .id = "cloudy", .cloud_coverage = 0.70, .precipitation = 0.00, .humidity = 0.60, .wind_intensity = 4, .visibility = 0.80, .temperature_c = 16 },
    .{ .id = "rain", .cloud_coverage = 0.90, .precipitation = 0.70, .humidity = 0.85, .wind_intensity = 6, .visibility = 0.50, .temperature_c = 12 },
    .{ .id = "storm", .cloud_coverage = 0.98, .precipitation = 0.95, .humidity = 0.95, .wind_intensity = 14, .visibility = 0.25, .temperature_c = 10 },
    .{ .id = "snow", .cloud_coverage = 0.85, .precipitation = 0.60, .humidity = 0.70, .wind_intensity = 5, .visibility = 0.45, .temperature_c = -3 },
    .{ .id = "fog", .cloud_coverage = 0.55, .precipitation = 0.05, .humidity = 0.95, .wind_intensity = 1, .visibility = 0.20, .temperature_c = 8 },
};

/// Runtime weather state with optional transition.
pub const Weather = struct {
    current: Profile = builtin_profiles[0],
    target: Profile = builtin_profiles[0],
    remaining_ticks: u32 = 0,
    duration_ticks: u32 = 0,
    seed: u64 = 1,
    manual: bool = false,
    /// Fractional 60 Hz ticks not yet applied by `advanceSeconds`.
    pending_ticks: f64 = 0,

    /// Instantly applies `profile` and cancels any transition.
    pub fn setProfile(self: *Weather, profile: Profile) void {
        self.current = profile;
        self.target = profile;
        self.remaining_ticks = 0;
        self.duration_ticks = 0;
    }

    /// Starts a linear transition toward `profile` over `duration_ticks`.
    pub fn transitionTo(self: *Weather, profile: Profile, duration_ticks: u32) void {
        self.target = profile;
        self.duration_ticks = duration_ticks;
        self.remaining_ticks = duration_ticks;
        if (duration_ticks == 0) self.current = profile;
    }

    /// Advances an active transition by host seconds at 60 ticks per second.
    /// Fractional ticks are kept until they form a whole tick. Manual mode ignores the delta.
    pub fn advanceSeconds(self: *Weather, delta_seconds: f64) void {
        if (self.manual or !(delta_seconds > 0) or !std.math.isFinite(delta_seconds)) return;
        self.pending_ticks += delta_seconds * 60.0;
        if (!std.math.isFinite(self.pending_ticks) or self.pending_ticks < 1) return;
        const whole_f = @floor(self.pending_ticks);
        if (whole_f > @as(f64, @floatFromInt(std.math.maxInt(u32)))) {
            self.pending_ticks = 0;
            self.advance(std.math.maxInt(u32));
            return;
        }
        const whole: u32 = @intFromFloat(whole_f);
        self.pending_ticks -= whole_f;
        self.advance(whole);
    }

    /// Advances an active transition by `ticks`.
    pub fn advance(self: *Weather, ticks: u32) void {
        if (self.manual or ticks == 0 or self.remaining_ticks == 0) return;
        if (ticks >= self.remaining_ticks) {
            self.current = self.target;
            self.remaining_ticks = 0;
            return;
        }
        self.remaining_ticks -= ticks;
        const step = @as(f32, @floatFromInt(ticks)) / @as(f32, @floatFromInt(self.remaining_ticks + ticks));
        self.current = self.current.blend(self.target, step);
    }

    /// Looks up a built-in profile by id.
    pub fn builtin(id: []const u8) ?Profile {
        for (builtin_profiles) |profile| {
            if (std.mem.eql(u8, profile.id, id)) return profile;
        }
        return null;
    }

    /// Deterministic forecast: picks a built-in profile from seed and step.
    pub fn forecast(seed: u64, step: u64) Profile {
        var hasher = std.hash.Wyhash.init(seed);
        hasher.update(std.mem.asBytes(&step));
        const index = hasher.final() % builtin_profiles.len;
        return builtin_profiles[index];
    }
};

fn mix(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

test "transition reaches the target and forecast is deterministic" {
    var weather = Weather{};
    weather.transitionTo(Weather.builtin("storm").?, 10);
    weather.advance(5);
    try std.testing.expect(weather.current.precipitation > 0.4);
    weather.advance(5);
    try std.testing.expectEqualStrings("storm", weather.current.id);
    try std.testing.expectEqual(Weather.forecast(7, 3).id, Weather.forecast(7, 3).id);
}

test "sub-tick deltas accumulate to one weather tick" {
    var weather = Weather{};
    weather.transitionTo(Weather.builtin("rain").?, 60);
    var i: u32 = 0;
    while (i < 30) : (i += 1) weather.advanceSeconds(1.0 / 120.0);
    try std.testing.expectEqual(@as(u32, 45), weather.remaining_ticks);
}

test "manual mode freezes automatic advance" {
    var weather = Weather{};
    weather.transitionTo(Weather.builtin("rain").?, 4);
    weather.manual = true;
    weather.advance(4);
    try std.testing.expectEqualStrings("clear", weather.current.id);
}
