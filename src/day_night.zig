//! Abstract solar cycle derived from a normalized day fraction.
//!
//! Rendering adapters decide how to apply the returned state.

const std = @import("std");
const math = @import("zengy_foundation").math;
const world_time = @import("world_time");

/// Evaluated sun/moon state. Directions are unit vectors pointing toward the body.
pub const SolarState = struct {
    sun_direction: math.Vec3,
    sun_elevation: f32,
    daylight_factor: f32,
    moonlight_factor: f32,
    twilight_factor: f32,
};

/// Evaluates the solar cycle. `0.25` is sunrise and `0.75` is sunset for a default day.
pub fn evaluate(day_fraction: f32) SolarState {
    const fraction = math.clamp01(day_fraction);
    const phase = (fraction - 0.25) * std.math.tau;
    const elevation = @sin(phase);
    const azimuth = @cos(phase);
    const sun = math.normalize3(.{ azimuth, elevation, 0.35 });
    const daylight = math.clamp01(elevation);
    const moonlight = math.clamp01(-elevation);
    const twilight = math.clamp01(1 - @abs(elevation) * 6);
    return .{
        .sun_direction = sun,
        .sun_elevation = elevation,
        .daylight_factor = daylight,
        .moonlight_factor = moonlight,
        .twilight_factor = twilight,
    };
}

/// Evaluates the cycle from a world clock.
pub fn evaluateClock(clock: world_time.WorldTime) SolarState {
    return evaluate(@floatCast(clock.dayFraction()));
}

test "noon is daylight and midnight is moonlight" {
    const noon = evaluate(0.5);
    try std.testing.expect(noon.sun_elevation > 0.9);
    try std.testing.expect(noon.daylight_factor > 0.9);
    try std.testing.expectEqual(@as(f32, 0), noon.moonlight_factor);

    const midnight = evaluate(0.0);
    try std.testing.expect(midnight.sun_elevation < -0.9);
    try std.testing.expect(midnight.moonlight_factor > 0.9);
    try std.testing.expectEqual(@as(f32, 0), midnight.daylight_factor);
}
