const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const with_zengy = b.option(bool, "with-zengy", "Build optional Zengy plugins and visual examples") orelse false;
    const foundation_dep = b.dependency("zengy_foundation", .{ .target = target, .optimize = optimize });
    const foundation = foundation_dep.module("zengy_foundation");

    const world_time = b.addModule("world_time", .{
        .root_source_file = b.path("src/world_time.zig"),
        .target = target,
        .optimize = optimize,
    });
    const wind = b.addModule("wind", .{
        .root_source_file = b.path("src/wind.zig"),
        .target = target,
        .optimize = optimize,
    });
    wind.addImport("zengy_foundation", foundation);
    const weather = b.addModule("weather", .{
        .root_source_file = b.path("src/weather.zig"),
        .target = target,
        .optimize = optimize,
    });
    weather.addImport("zengy_foundation", foundation);
    const day_night = b.addModule("day_night", .{
        .root_source_file = b.path("src/day_night.zig"),
        .target = target,
        .optimize = optimize,
    });
    day_night.addImport("zengy_foundation", foundation);
    day_night.addImport("world_time", world_time);

    const environment = b.addModule("zengy_environment", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    environment.addImport("zengy_foundation", foundation);
    environment.addImport("world_time", world_time);
    environment.addImport("wind", wind);
    environment.addImport("weather", weather);
    environment.addImport("day_night", day_night);

    const unit_tests = b.addTest(.{ .root_module = environment });
    const test_step = b.step("test", "Run Environment unit tests");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    inline for (.{ world_time, wind, weather, day_night }) |module| {
        const module_tests = b.addTest(.{ .root_module = module });
        test_step.dependOn(&b.addRunArtifact(module_tests).step);
    }

    if (with_zengy) {
        if (b.lazyDependency("zengy", .{ .target = target, .optimize = optimize, .@"sdk-only" = true })) |sdk| {
            const plugin = b.addModule("environment_plugin", .{
                .root_source_file = b.path("src/plugin.zig"),
                .target = target,
                .optimize = optimize,
            });
            plugin.addImport("engine", sdk.module("engine"));
            plugin.addImport("zengy_foundation", foundation);
            plugin.addImport("world_time", world_time);
            plugin.addImport("wind", wind);
            plugin.addImport("weather", weather);
            plugin.addImport("day_night", day_night);
            const plugin_tests = b.addTest(.{ .root_module = plugin });
            const plugin_step = b.step("test-plugin", "Run optional Zengy plugin tests");
            plugin_step.dependOn(&b.addRunArtifact(plugin_tests).step);
            test_step.dependOn(plugin_step);
        }
    }

    const example_mod = b.createModule(.{
        .root_source_file = b.path("examples/headless/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    example_mod.addImport("zengy_environment", environment);
    example_mod.addImport("zengy_foundation", foundation);
    const example = b.addExecutable(.{ .name = "environment-headless", .root_module = example_mod });
    const run_example = b.step("run-example", "Run the headless Environment example");
    run_example.dependOn(&b.addRunArtifact(example).step);

    const module_examples = [_]struct { name: []const u8, path: []const u8, imports: []const []const u8 }{
        .{ .name = "world-time", .path = "examples/world_time/main.zig", .imports = &.{"world_time"} },
        .{ .name = "wind", .path = "examples/wind/main.zig", .imports = &.{"wind"} },
        .{ .name = "weather", .path = "examples/weather/main.zig", .imports = &.{"weather"} },
        .{ .name = "day-night", .path = "examples/day_night/main.zig", .imports = &.{ "day_night", "world_time" } },
    };
    const run_examples = b.step("run-examples", "Run one usage example per Environment module");
    inline for (module_examples) |module_example| {
        const module_example_mod = b.createModule(.{
            .root_source_file = b.path(module_example.path),
            .target = target,
            .optimize = optimize,
        });
        inline for (module_example.imports) |import_name| {
            module_example_mod.addImport(import_name, b.modules.get(import_name).?);
        }
        const module_example_exe = b.addExecutable(.{
            .name = "environment-" ++ module_example.name,
            .root_module = module_example_mod,
        });
        const module_example_run = b.addRunArtifact(module_example_exe);
        run_examples.dependOn(&module_example_run.step);
        test_step.dependOn(&module_example_run.step);
        const module_example_step = b.step("run-example-" ++ module_example.name, "Run the " ++ module_example.name ++ " example");
        module_example_step.dependOn(&module_example_run.step);
    }

    if (with_zengy) {
        addVisualExamples(b, target, optimize, &.{
            .{ .name = "wind", .path = "examples/wind_visual/main.zig", .imports = &.{"wind"} },
            .{ .name = "day-night", .path = "examples/day_night_visual/main.zig", .imports = &.{ "day_night", "world_time" } },
        });
    }
}

const VisualExample = struct {
    name: []const u8,
    path: []const u8,
    imports: []const []const u8,
};

fn addVisualExamples(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    comptime examples: []const VisualExample,
) void {
    const wgpu_root = b.option([]const u8, "wgpu-root", "Absolute path to wgpu-native") orelse
        b.pathJoin(&.{ b.root.root_dir.path orelse ".", "..", "..", "..", ".deps", "wgpu-native" });
    const sdk = b.lazyDependency("zengy", .{
        .target = target,
        .optimize = optimize,
        .@"sdk-only" = true,
        .@"zengy-profile" = "desktop",
        .@"wgpu-root" = wgpu_root,
    }) orelse return;
    const zengy_mod = sdk.module("zengy");
    const draw_2d = zengy_mod.import_table.get("draw_2d") orelse return;
    const canvas = b.createModule(.{
        .root_source_file = b.path("examples/canvas.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    canvas.addImport("engine", sdk.module("engine"));
    canvas.addImport("zengy", zengy_mod);
    canvas.addImport("draw_2d", draw_2d);

    const run_visual = b.step("run-examples-visual", "Open the visual Environment examples one after another");
    inline for (examples) |example| {
        const module = b.createModule(.{
            .root_source_file = b.path(example.path),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        module.addImport("engine", sdk.module("engine"));
        module.addImport("zengy", zengy_mod);
        module.addImport("draw_2d", draw_2d);
        module.addImport("canvas", canvas);
        for (example.imports) |import_name| {
            module.addImport(import_name, b.modules.get(import_name).?);
        }
        const exe = b.addExecutable(.{
            .name = "environment-" ++ example.name ++ "-visual",
            .root_module = module,
        });
        exe.root_module.addRPath(.{ .cwd_relative = b.pathJoin(&.{ wgpu_root, "lib" }) });
        const run = b.addRunArtifact(exe);
        run_visual.dependOn(&run.step);
        const step = b.step("run-example-" ++ example.name ++ "-visual", "Open the visual " ++ example.name ++ " example");
        step.dependOn(&run.step);
    }
}
