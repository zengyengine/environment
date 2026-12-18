//! Deterministic headless wind field built on Foundation Fields and Zones.
//!
//! Consumers sample `WindSampler` without depending on a renderer.

const std = @import("std");
const foundation = @import("zengy_foundation");

const math = foundation.math;
const fields = foundation.fields;
const zones = foundation.zones;

/// Three-component wind velocity in world units per second.
pub const Vec3 = math.Vec3;

/// Replaceable wind sampling contract. Community implementations can provide the same vtable.
pub const WindSampler = struct {
    context: *const anyopaque,
    vtable: *const VTable,

    /// Function table for a wind source.
    pub const VTable = struct {
        sample: *const fn (context: *const anyopaque, position: Vec3, tick: u64) Vec3,
    };

    /// Samples wind velocity at `position` and simulation `tick`.
    pub fn sample(self: WindSampler, position: Vec3, tick: u64) Vec3 {
        return self.vtable.sample(self.context, position, tick);
    }

    /// Samples many positions. Lengths must match.
    pub fn sampleBatch(self: WindSampler, positions: []const Vec3, tick: u64, out: []Vec3) bool {
        if (positions.len != out.len) return false;
        for (positions, 0..) |position, i| out[i] = self.sample(position, tick);
        return true;
    }
};

/// Local wind contribution limited by a Foundation zone.
pub const LocalWind = struct {
    zone: zones.Zone,
    velocity: Vec3 = .{ 0, 0, 0 },
    /// Extra tangential speed around `zone` when the shape is a sphere. Zero disables the vortex.
    vortex_speed: f32 = 0,
};

/// Global wind parameters plus optional local sources.
pub const WindField = struct {
    direction: Vec3 = .{ 1, 0, 0 },
    speed: f32 = 0,
    gust_strength: f32 = 0,
    gust_period_ticks: u64 = 240,
    turbulence: f32 = 0,
    seed: u64 = 1,
    locals: []const LocalWind = &.{},

    /// Samples global wind, gusts, turbulence, and local zones.
    pub fn sample(self: *const WindField, position: Vec3, tick: u64) Vec3 {
        const dir = math.normalize3(self.direction);
        var velocity = math.scale3(dir, @max(0, self.speed));
        velocity = math.add3(velocity, self.gust(dir, tick));
        velocity = math.add3(velocity, self.turbulenceAt(position, tick));
        for (self.locals) |local| {
            const weight = local.zone.sampleWeight(position);
            if (!(weight > 0)) continue;
            velocity = math.add3(velocity, math.scale3(local.velocity, weight));
            if (local.vortex_speed != 0) {
                velocity = math.add3(velocity, vortexVelocity(local, position, weight));
            }
        }
        return velocity;
    }

    /// Returns a replaceable sampler borrowing `self`.
    pub fn sampler(self: *const WindField) WindSampler {
        return .{ .context = self, .vtable = &wind_vtable };
    }

    /// Adapts this field to Foundation `VectorSampler`.
    pub fn vectorSampler(self: *const WindField) fields.VectorSampler {
        return .{ .context = self, .sampleFn = sampleVector };
    }

    fn gust(self: *const WindField, dir: Vec3, tick: u64) Vec3 {
        if (!(self.gust_strength > 0)) return .{ 0, 0, 0 };
        const period = if (self.gust_period_ticks == 0) 1 else self.gust_period_ticks;
        const phase = @as(f32, @floatFromInt(tick % period)) / @as(f32, @floatFromInt(period));
        const wave = 0.5 + 0.5 * @sin(phase * std.math.tau);
        return math.scale3(dir, self.gust_strength * wave);
    }

    fn turbulenceAt(self: *const WindField, position: Vec3, tick: u64) Vec3 {
        if (!(self.turbulence > 0)) return .{ 0, 0, 0 };
        const nx = fields.hashNoise(position, tick, self.seed) * 2 - 1;
        const ny = fields.hashNoise(position, tick, self.seed +% 17) * 2 - 1;
        const nz = fields.hashNoise(position, tick, self.seed +% 31) * 2 - 1;
        return math.scale3(.{ nx, ny, nz }, self.turbulence);
    }
};

const wind_vtable = WindSampler.VTable{ .sample = sampleWind };

fn sampleWind(context: *const anyopaque, position: Vec3, tick: u64) Vec3 {
    const self: *const WindField = @ptrCast(@alignCast(context));
    return self.sample(position, tick);
}

fn sampleVector(context: *const anyopaque, position: Vec3, tick: u64) Vec3 {
    return sampleWind(context, position, tick);
}

fn vortexVelocity(local: LocalWind, position: Vec3, weight: f32) Vec3 {
    const center = switch (local.zone.shape) {
        .sphere => |s| s.center,
        else => return .{ 0, 0, 0 },
    };
    const offset = math.sub3(position, center);
    const tangent = math.normalize3(.{ -offset[2], 0, offset[0] });
    return math.scale3(tangent, local.vortex_speed * weight);
}

test "wind sampling is deterministic and zone-local" {
    var field = WindField{
        .direction = .{ 1, 0, 0 },
        .speed = 4,
        .gust_strength = 2,
        .gust_period_ticks = 10,
        .seed = 42,
    };
    const a = field.sample(.{ 0, 0, 0 }, 3);
    const b = field.sample(.{ 0, 0, 0 }, 3);
    try std.testing.expectEqual(a[0], b[0]);
    try std.testing.expect(a[0] > 4);

    const local = LocalWind{
        .zone = .{
            .shape = .{ .sphere = .{ .center = .{ 0, 0, 0 }, .radius = 5 } },
            .blend_distance = 1,
        },
        .velocity = .{ 0, 0, 3 },
    };
    field.locals = &.{local};
    const inside = field.sample(.{ 0, 0, 0 }, 0);
    const outside = field.sample(.{ 20, 0, 0 }, 0);
    try std.testing.expect(inside[2] > outside[2]);
}

test "sampler contract can be consumed without knowing WindField" {
    const field = WindField{ .speed = 2, .direction = .{ 0, 0, 1 } };
    const sampler = field.sampler();
    const velocity = sampler.sample(.{ 1, 2, 3 }, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 2), velocity[2], 1e-5);
}
