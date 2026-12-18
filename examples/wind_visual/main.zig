//! Visual Wind example: a field of arrows driven by global wind, gusts, and a local zone.
const std = @import("std");
const engine = @import("engine");
const wind = @import("wind");
const canvas = @import("canvas");

const State = struct {
    canvas: *canvas.Canvas,
    tick: u64 = 0,
    label: [96]u8 = undefined,
};

fn render(ctx: *engine.SystemContext) !void {
    const state = ctx.resources.get(State) orelse return;
    const view = state.canvas;
    state.tick += 1;

    const local = wind.LocalWind{
        .zone = .{
            .shape = .{ .sphere = .{ .center = .{ 0, 0, 0 }, .radius = 10 } },
            .blend_distance = 4,
        },
        .velocity = .{ 0, 0, 4 },
        .vortex_speed = 2,
    };
    const field = wind.WindField{
        .direction = .{ 1, 0, 0.15 },
        .speed = 3,
        .gust_strength = 1.5,
        .gust_period_ticks = 90,
        .turbulence = 0.35,
        .seed = 4,
        .locals = &.{local},
    };

    try view.begin(canvas.rgb(0.05, 0.08, 0.11));
    try view.circle(550, 360, 14 * 8, canvas.rgba(0.3, 0.7, 0.9, 0.12));

    var z: i32 = -16;
    while (z <= 16) : (z += 4) {
        var x: i32 = -28;
        while (x <= 28) : (x += 4) {
            const position = wind.Vec3{ @floatFromInt(x), 0, @floatFromInt(z) };
            const velocity = field.sample(position, state.tick);
            const sx = 550 + position[0] * 8;
            const sy = 360 + position[2] * 8;
            const ex = sx + velocity[0] * 6;
            const ey = sy + velocity[2] * 6;
            try drawArrow(view, sx, sy, ex, ey);
        }
    }

    const center = field.sample(.{ 0, 0, 0 }, state.tick);
    const label = try std.fmt.bufPrint(&state.label, "center wind {d:.2}, {d:.2}", .{ center[0], center[2] });
    try view.text(24, 24, "Wind", canvas.rgb(0.95, 0.96, 0.98));
    try view.text(24, 52, label, canvas.rgb(0.78, 0.84, 0.92));
    try view.present();
}

fn drawArrow(view: *canvas.Canvas, x0: f32, y0: f32, x1: f32, y1: f32) !void {
    const dx = x1 - x0;
    const dy = y1 - y0;
    const steps: i32 = 8;
    var i: i32 = 0;
    while (i <= steps) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
        const size: f32 = if (i == steps) 5 else 2.5;
        try view.rect(x0 + dx * t - size * 0.5, y0 + dy * t - size * 0.5, size, size, canvas.rgb(0.75, 0.9, 1));
    }
}

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();

    var app = engine.App.init(gpa.allocator(), .{});
    defer app.deinit();
    try canvas.Canvas.prepare(&app, "Zengy Environment - Wind");
    try app.scheduler.addSystem(.{
        .name = "wind_visual.render",
        .stage = .render_extract,
        .run = render,
    });
    try app.initialize();

    var view = try canvas.Canvas.attach(&app);
    defer view.deinit();
    try app.resources.insert(State, .{ .canvas = &view });
    try canvas.run(&app);
}
