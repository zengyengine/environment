const std = @import("std");
const environment = @import("zengy_environment");
const foundation = @import("zengy_foundation");

pub fn main() !void {
    var clock = environment.world_time.WorldTime.init(.{
        .time_scale = 30,
        .initial_seconds = 6 * 3600,
    });
    var weather = environment.weather.Weather{};
    weather.transitionTo(environment.weather.Weather.builtin("rain").?, 120);

    const local = environment.wind.LocalWind{
        .zone = .{
            .shape = .{ .sphere = .{ .center = .{ 0, 0, 0 }, .radius = 12 } },
            .blend_distance = 4,
        },
        .velocity = .{ 0, 0, 2 },
    };
    var wind = environment.wind.WindField{
        .speed = 3,
        .gust_strength = 1,
        .locals = &.{local},
    };

    var day: u32 = 0;
    while (day < 2) : (day += 1) {
        _ = clock.advanceSeconds(24 * 3600 / 30); // one world day at scale 30
        weather.advance(60);
        const solar = environment.day_night.evaluateClock(clock);
        const velocity = wind.sample(.{ 1, 0, 1 }, clock.tick);
        std.debug.print(
            "day {d} hour {d} rain {d:.2} sun {d:.2} wind {d:.2}\n",
            .{ clock.dayIndex(), clock.hour(), weather.current.precipitation, solar.daylight_factor, foundation.math.length3(velocity) },
        );
    }
}
