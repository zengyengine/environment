//! Wind example: sample global wind, a local zone, and the replaceable sampler contract.
const std = @import("std");
const wind = @import("wind");

pub fn main() !void {
    const local = wind.LocalWind{
        .zone = .{
            .shape = .{ .sphere = .{ .center = .{ 0, 0, 0 }, .radius = 8 } },
            .blend_distance = 2,
        },
        .velocity = .{ 0, 0, 3 },
        .vortex_speed = 1,
    };
    var field = wind.WindField{
        .direction = .{ 1, 0, 0 },
        .speed = 4,
        .gust_strength = 1,
        .turbulence = 0.2,
        .seed = 7,
        .locals = &.{local},
    };

    const inside = field.sample(.{ 0, 0, 0 }, 12);
    const outside = field.sample(.{ 40, 0, 0 }, 12);
    const sampler = field.sampler();
    const sampled = sampler.sample(.{ 0, 0, 0 }, 12);
    if (inside[2] <= outside[2] or sampled[0] != inside[0]) return error.UnexpectedWind;

    std.debug.print(
        "inside=({d:.2},{d:.2},{d:.2}) outside_z={d:.2}\n",
        .{ inside[0], inside[1], inside[2], outside[2] },
    );
}
