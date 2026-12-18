//! World Time example: accumulate frame deltas, emit an hour change, then pause.
const std = @import("std");
const world_time = @import("world_time");

pub fn main() !void {
    var clock = world_time.WorldTime.init(.{
        .ticks_per_second = 60,
        .time_scale = 30,
        .initial_seconds = 6 * 3600,
    });

    var frames: u32 = 0;
    while (frames < 120) : (frames += 1) _ = clock.advanceSeconds(1.0 / 120.0);

    const event = clock.advanceSeconds(120) orelse return error.ExpectedHourChange;
    const saved = clock.snapshot();
    _ = clock.advanceSeconds(120);
    clock.restore(saved);

    clock.paused = true;
    _ = clock.advanceSeconds(10);
    if (event.previous_hour != 6 or event.hour != 7 or clock.hour() != 7 or clock.seconds != saved.seconds) {
        return error.UnexpectedWorldTime;
    }

    std.debug.print(
        "seconds={d:.2} hour={d} day={d}\n",
        .{ clock.seconds, clock.hour(), clock.dayIndex() },
    );
}
