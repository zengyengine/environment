//! zengy-environment public facade.
//!
//! Simulation modules stay headless. Visual presentation belongs in `zengy-visual`.

/// Shared Foundation math and sampling contracts used by Environment.
pub const foundation = @import("zengy_foundation");
/// Configurable world clock.
pub const world_time = @import("world_time");
/// Deterministic wind sampling.
pub const wind = @import("wind");
/// Open weather profiles and transitions.
pub const weather = @import("weather");
/// Abstract solar cycle.
pub const day_night = @import("day_night");

test {
    _ = world_time;
    _ = wind;
    _ = weather;
    _ = day_night;
}

test "thirty world days replay identically from the same seed" {
    const first = try simulateDays(30, 11);
    const second = try simulateDays(30, 11);
    try @import("std").testing.expectEqual(first.tick, second.tick);
    try @import("std").testing.expectEqual(first.precipitation, second.precipitation);
    try @import("std").testing.expectEqual(first.wind_x, second.wind_x);
}

const Replay = struct { tick: u64, precipitation: f32, wind_x: f32 };

fn simulateDays(days: u32, seed: u64) !Replay {
    var clock = world_time.WorldTime.init(.{ .ticks_per_second = 60, .time_scale = 1 });
    var weather_state = weather.Weather{ .seed = seed };
    const wind_field = wind.WindField{ .speed = 3, .gust_strength = 1, .turbulence = 0.2, .seed = seed };
    var day: u32 = 0;
    while (day < days) : (day += 1) {
        _ = clock.advanceTicks(60 * 60 * 24);
        const next = weather.Weather.forecast(seed, day);
        weather_state.transitionTo(next, 1);
        weather_state.advance(1);
    }
    const velocity = wind_field.sample(.{ 2, 0, 4 }, clock.tick);
    return .{
        .tick = clock.tick,
        .precipitation = weather_state.current.precipitation,
        .wind_x = velocity[0],
    };
}
