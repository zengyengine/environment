//! Optional Zengy plugins that advance Environment resources.

const std = @import("std");
const engine = @import("engine");
const world_time = @import("world_time");
const wind = @import("wind");
const weather = @import("weather");
const day_night = @import("day_night");

/// Inserts and advances a `WorldTime` resource from the frame delta.
pub const WorldTimePlugin = struct {
    pub const id = "zengy.environment.world_time";

    /// Initial clock configuration.
    pub const Config = struct {
        ticks_per_second: u32 = 60,
        time_scale: f64 = 1,
        initial_seconds: f64 = 0,
        seconds_per_day: f64 = 86_400,
        hours_per_day: u32 = 24,

        pub fn eql(a: Config, b: Config) bool {
            return std.meta.eql(a, b);
        }
    };

    pub fn build(app: *engine.App, config: Config) !void {
        if (app.resources.get(world_time.WorldTime) == null) {
            try app.resources.insert(world_time.WorldTime, world_time.WorldTime.init(.{
                .ticks_per_second = config.ticks_per_second,
                .time_scale = config.time_scale,
                .initial_seconds = config.initial_seconds,
                .seconds_per_day = config.seconds_per_day,
                .hours_per_day = config.hours_per_day,
            }));
        }
        try app.addSystem(.{
            .name = "zengy.environment.world_time.step",
            .stage = .update,
            .writes = engine.access.resources(.{world_time.WorldTime}),
            .run = stepWorldTime,
        });
    }
};

/// Inserts a `WindField` resource. Sampling stays pull-based.
pub const WindPlugin = struct {
    pub const id = "zengy.environment.wind";

    /// Initial global wind.
    pub const Config = struct {
        field: wind.WindField = .{},

        pub fn eql(a: Config, b: Config) bool {
            return a.field.speed == b.field.speed and
                a.field.gust_strength == b.field.gust_strength and
                a.field.seed == b.field.seed;
        }
    };

    pub fn build(app: *engine.App, config: Config) !void {
        if (app.resources.get(wind.WindField) == null) {
            try app.resources.insert(wind.WindField, config.field);
        }
    }
};

/// Inserts and advances a `Weather` resource.
pub const WeatherPlugin = struct {
    pub const id = "zengy.environment.weather";

    /// Initial weather profile id.
    pub const Config = struct {
        initial_profile: []const u8 = "clear",

        pub fn eql(a: Config, b: Config) bool {
            return std.mem.eql(u8, a.initial_profile, b.initial_profile);
        }
    };

    pub fn build(app: *engine.App, config: Config) !void {
        if (app.resources.get(weather.Weather) == null) {
            var state = weather.Weather{};
            if (weather.Weather.builtin(config.initial_profile)) |profile| state.setProfile(profile);
            try app.resources.insert(weather.Weather, state);
        }
        try app.addSystem(.{
            .name = "zengy.environment.weather.step",
            .stage = .update,
            .writes = engine.access.resources(.{weather.Weather}),
            .run = stepWeather,
        });
    }
};

/// Writes `SolarState` from `WorldTime` when both resources exist.
pub const DayNightPlugin = struct {
    pub const id = "zengy.environment.day_night";

    pub fn build(app: *engine.App) !void {
        if (app.resources.get(day_night.SolarState) == null) {
            try app.resources.insert(day_night.SolarState, day_night.evaluate(0.25));
        }
        try app.addSystem(.{
            .name = "zengy.environment.day_night.step",
            .stage = .update,
            .reads = engine.access.resources(.{world_time.WorldTime}),
            .writes = engine.access.resources(.{day_night.SolarState}),
            .run = stepDayNight,
        });
    }
};

fn stepWorldTime(ctx: *engine.scheduler.SystemContext) anyerror!void {
    const clock = ctx.resources.get(world_time.WorldTime) orelse return;
    _ = clock.advanceSeconds(ctx.deltaSeconds());
}

fn stepWeather(ctx: *engine.scheduler.SystemContext) anyerror!void {
    const state = ctx.resources.get(weather.Weather) orelse return;
    state.advanceSeconds(ctx.deltaSeconds());
}

fn stepDayNight(ctx: *engine.scheduler.SystemContext) anyerror!void {
    const clock = ctx.resources.getConst(world_time.WorldTime) orelse return;
    const solar = ctx.resources.get(day_night.SolarState) orelse return;
    solar.* = day_night.evaluateClock(clock.*);
}

test "environment plugins tick headlessly" {
    var app = engine.App.init(std.testing.allocator, .{});
    defer app.deinit();
    try app.addPluginWithConfig(WorldTimePlugin, .{ .initial_seconds = 12 * 3600 });
    try app.addPlugin(WindPlugin);
    try app.addPlugin(WeatherPlugin);
    try app.addPlugin(DayNightPlugin);
    try app.initialize();
    try app.tick(1.0 / 60.0);
    const clock = app.resources.get(world_time.WorldTime).?;
    try std.testing.expect(clock.seconds > 12 * 3600);
    const solar = app.resources.get(day_night.SolarState).?;
    try std.testing.expect(solar.daylight_factor > 0.9);
}
