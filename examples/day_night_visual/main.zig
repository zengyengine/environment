//! Visual Day Night example: the sun crosses the sky while daylight changes the scene.
const std = @import("std");
const engine = @import("engine");
const day_night = @import("day_night");
const world_time = @import("world_time");
const canvas = @import("canvas");

const State = struct {
    canvas: *canvas.Canvas,
    clock: world_time.WorldTime,
    label: [96]u8 = undefined,
};

fn render(ctx: *engine.SystemContext) !void {
    const state = ctx.resources.get(State) orelse return;
    const view = state.canvas;
    _ = state.clock.advanceSeconds(@max(ctx.deltaSeconds(), 1.0 / 60.0));
    const solar = day_night.evaluateClock(state.clock);

    const sky = canvas.rgb(
        0.04 + 0.35 * solar.daylight_factor + 0.45 * solar.twilight_factor,
        0.06 + 0.45 * solar.daylight_factor + 0.18 * solar.twilight_factor,
        0.12 + 0.55 * solar.daylight_factor + 0.08 * solar.moonlight_factor,
    );
    try view.begin(sky);

    const sun_x = view.width * 0.5 + solar.sun_direction[0] * 280;
    const sun_y = view.height * 0.62 - solar.sun_direction[1] * 220;
    if (solar.sun_elevation > -0.15) {
        try view.circle(sun_x, sun_y, 28, canvas.rgb(1, 0.86, 0.45));
    } else {
        try view.circle(view.width * 0.5 - solar.sun_direction[0] * 280, view.height * 0.62 + solar.sun_direction[1] * 220, 18, canvas.rgb(0.75, 0.82, 0.95));
    }

    const ground = 0.12 + 0.28 * solar.daylight_factor + 0.08 * solar.moonlight_factor;
    try view.rect(0, view.height * 0.72, view.width, view.height * 0.28, canvas.rgb(ground * 0.7, ground, ground * 0.55));

    const label = try std.fmt.bufPrint(&state.label, "hour {d}  daylight {d:.2}  moon {d:.2}", .{
        state.clock.hour(),
        solar.daylight_factor,
        solar.moonlight_factor,
    });
    try view.text(24, 24, "Day Night", canvas.rgb(0.96, 0.97, 0.99));
    try view.text(24, 52, label, canvas.rgb(0.9, 0.93, 0.98));
    try view.present();
}

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();

    var app = engine.App.init(gpa.allocator(), .{});
    defer app.deinit();
    try canvas.Canvas.prepare(&app, "Zengy Environment - Day Night");
    try app.scheduler.addSystem(.{
        .name = "day_night_visual.render",
        .stage = .render_extract,
        .run = render,
    });
    try app.initialize();

    var view = try canvas.Canvas.attach(&app);
    defer view.deinit();
    try app.resources.insert(State, .{
        .canvas = &view,
        .clock = world_time.WorldTime.init(.{
            .time_scale = 120,
            .initial_seconds = 6 * 3600,
        }),
    });
    try canvas.run(&app);
}
