//! Day Night example: evaluate solar state from a world clock at noon and midnight.
const std = @import("std");
const day_night = @import("day_night");
const world_time = @import("world_time");

pub fn main() !void {
    const noon_clock = world_time.WorldTime.init(.{ .initial_seconds = 12 * 3600 });
    const midnight_clock = world_time.WorldTime.init(.{ .initial_seconds = 0 });
    const noon = day_night.evaluateClock(noon_clock);
    const midnight = day_night.evaluateClock(midnight_clock);

    if (!(noon.daylight_factor > 0.9) or !(midnight.moonlight_factor > 0.9) or noon.sun_elevation <= 0) {
        return error.UnexpectedDayNight;
    }

    std.debug.print(
        "noon_daylight={d:.2} midnight_moon={d:.2} noon_elev={d:.2}\n",
        .{ noon.daylight_factor, midnight.moonlight_factor, noon.sun_elevation },
    );
}
