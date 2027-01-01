# environment

Headless environment simulation for [Zengy](https://github.com/zengyengine/zengy): world time, wind, weather, and day/night.

These modules do not load textures, shaders, or particles. Visual presentation belongs in [visual](https://github.com/zengyengine/visual). Wind consumes [Foundation](https://github.com/zengyengine/foundation) Fields and Zones. Weather uses open numeric profiles. Day Night returns abstract solar values; a renderer adapter decides how to apply them.

| Module | Import | Needs | What it gives you |
| --- | --- | --- | --- |
| World Time | `@import("world_time")` | `std` | Tick-based calendar clock, pause, scale, snapshots |
| Wind | `@import("wind")` | Foundation | Global wind, gusts, turbulence, local zones, `WindSampler` |
| Weather | `@import("weather")` | Foundation math | Named profiles, transitions, deterministic forecast |
| Day Night | `@import("day_night")` | Foundation and World Time | Sun direction, daylight, moonlight, twilight |

The facade `@import("zengy_environment")` re-exports the same modules and Foundation.

World Time does not change the Zengy physics or ECS timestep. The SDK already provides frame `Clock` and `Timer`; this clock is a separate calendar.

Status: initial version (`0.1.0`). Tested with Zig `0.17.1` and the Zengy and Foundation revisions pinned in `build.zig.zon`. No release tag is published yet; pin the commit you fetch.

## Install

```sh
zig fetch --save=zengy_environment git+https://github.com/zengyengine/environment#8c9a4dd3371cbb048267e8c07bdaecfef0fc91c3
```

That revision is the initial published commit. It pins Foundation `661d317499a87cdf65e2325e53e47234cc444b4e`. Pin a later commit explicitly when you adopt one.

`build.zig` of your project:

```zig
const environment = b.dependency("zengy_environment", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("world_time", environment.module("world_time"));
exe.root_module.addImport("wind", environment.module("wind"));
exe.root_module.addImport("weather", environment.module("weather"));
exe.root_module.addImport("day_night", environment.module("day_night"));
exe.root_module.addImport("zengy_environment", environment.module("zengy_environment"));
// optional, requires the package's Zengy dependency to resolve:
exe.root_module.addImport("environment_plugin", environment.module("environment_plugin"));
```

`wind`, `weather`, and `day_night` import Foundation modules that this package already wires. `day_night` also imports `world_time`. Your project must use the same Zengy SDK revision as the plugin module.

## Quick start

```zig
const world_time = @import("world_time");
const wind = @import("wind");
const weather = @import("weather");
const day_night = @import("day_night");

var clock = world_time.WorldTime.init(.{ .time_scale = 30, .initial_seconds = 6 * 3600 });
_ = clock.advanceSeconds(1.0 / 60.0);

const field = wind.WindField{ .direction = .{ 1, 0, 0 }, .speed = 4, .gust_strength = 1 };
const velocity = field.sample(.{ 0, 0, 0 }, clock.tick);

var sky = weather.Weather{};
sky.transitionTo(weather.Weather.builtin("storm").?, 10);
sky.advance(5);

const solar = day_night.evaluateClock(clock);
```

Optional Zengy plugins:

```zig
const environment_plugin = @import("environment_plugin");

try app.addPlugin(environment_plugin.WorldTimePlugin);
try app.addPluginWithConfig(environment_plugin.WorldTimePlugin, .{
    .time_scale = 30,
    .initial_seconds = 12 * 3600,
});
try app.addPluginWithConfig(environment_plugin.WindPlugin, .{
    .field = .{ .speed = 3, .direction = .{ 0, 0, 1 } },
});
try app.addPluginWithConfig(environment_plugin.WeatherPlugin, .{ .initial_profile = "cloudy" });
try app.addPlugin(environment_plugin.DayNightPlugin);
```

`addPlugin` uses the default `Config` when the plugin declares one. Register Day Night together with World Time: the day/night system reads `WorldTime` and writes `SolarState`. Plugins are never registered implicitly.

| Plugin | Resource | Advance |
| --- | --- | --- |
| `WorldTimePlugin` | `world_time.WorldTime` | `advanceSeconds` from the frame delta |
| `WindPlugin` | `wind.WindField` | None. Sampling stays pull-based. |
| `WeatherPlugin` | `weather.Weather` | `advanceSeconds` from the frame delta |
| `DayNightPlugin` | `day_night.SolarState` | Recomputed from `WorldTime` each update |

The World Time plugin does not publish hour changes on the event bus. Call `advanceSeconds` yourself when you need the returned `HourEvent`.

## World Time (`world_time`)

`WorldTime` is owned by the caller. Several clocks may coexist.

| Field or method | Meaning |
| --- | --- |
| `ticks_per_second` | Simulation ticks in one unscaled second. `0` becomes 60. |
| `time_scale` | Multiplier applied to incoming deltas |
| `paused` | Scaled advances do nothing |
| `seconds_per_day`, `hours_per_day` | Day length and labeled hour count. `hours_per_day = 0` becomes 24. |
| `advanceSeconds` | Keeps fractional ticks. Negative or non-finite deltas are ignored. Returns an `HourEvent` when the hour changes. |
| `advanceTicks` | Advances an explicit tick count |
| `dayFraction` | Position in the configured day, in `[0, 1)` |
| `dayIndex`, `hour` | Whole days elapsed, and the current labeled hour |
| `snapshot`, `restore` | Copy and restore serializable state, including the fractional remainder |

```zig
var clock = world_time.WorldTime.init(.{
    .ticks_per_second = 60,
    .time_scale = 30,
    .initial_seconds = 6 * 3600,
});
const event = clock.advanceSeconds(120); // 120 s * 30 = 1 world hour
const saved = clock.snapshot();
clock.restore(saved);
```

## Wind (`wind`)

`WindField.sample` returns a velocity in world units per second. Direction is normalized. Speed is clamped to be non-negative.

| Field | Meaning |
| --- | --- |
| `direction`, `speed` | Steady global wind |
| `gust_strength`, `gust_period_ticks` | Sinusoidal gust along the global direction. Period `0` is treated as 1. |
| `turbulence`, `seed` | Deterministic noise from Foundation `hashNoise` |
| `locals` | Borrowed slice of `LocalWind` values |

```zig
const local = wind.LocalWind{
    .zone = .{
        .shape = .{ .sphere = .{ .center = .{ 0, 0, 0 }, .radius = 8 } },
        .blend_distance = 2,
    },
    .velocity = .{ 0, 0, 3 },
    .vortex_speed = 1, // sphere only; 0 disables the vortex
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
const sampler = field.sampler();          // wind.WindSampler
const as_field = field.vectorSampler();   // Foundation VectorSampler
```

`LocalWind.zone` uses Foundation zone weight, including blend falloff. Vortex velocity is tangential on the XZ plane and applies only when the zone shape is a sphere. `locals` must stay alive while the field is sampled.

`WindSampler` is the replaceable contract: `sample(position, tick)` and `sampleBatch`. A community wind implementation can provide the same vtable. Visual vegetation accepts a sampler of the same shape and does not import this package.

## Weather (`weather`)

A profile is a set of numeric channels, not a closed enum. Built-in ids are `clear`, `cloudy`, `rain`, `storm`, `snow`, and `fog`.

| Channel | Meaning |
| --- | --- |
| `cloud_coverage`, `precipitation`, `humidity` | Unitless amounts used by consumers |
| `wind_intensity` | Weather wind amount. It does not write `WindField` by itself. |
| `visibility` | `1` is clear |
| `temperature_c` | Celsius |

```zig
var state = weather.Weather{ .seed = 11 };
state.transitionTo(weather.Weather.builtin("storm").?, 10);
state.advance(5);

state.setProfile(.{
    .id = "ashfall",
    .cloud_coverage = 0.8,
    .precipitation = 0.4,
    .visibility = 0.35,
    .temperature_c = 28,
});
const next = weather.Weather.forecast(state.seed, 3);
```

| Method | Meaning |
| --- | --- |
| `setProfile` | Applies a profile immediately and cancels the transition |
| `transitionTo` | Linear blend over `duration_ticks`. `0` applies the target immediately. |
| `advance` | Advances the transition by ticks. `manual = true` ignores advances. |
| `advanceSeconds` | Converts host seconds at 60 ticks per second and keeps the fractional remainder |
| `builtin` | Looks up a built-in profile, or returns null |
| `forecast` | Picks a built-in profile from seed and step. Custom profiles are not part of the forecast table. |

During a transition, `current.id` stays on the previous profile until the blend finishes. `WeatherPlugin` starts from `clear` when `initial_profile` is not a built-in id.

## Day Night (`day_night`)

`evaluate(day_fraction)` returns unit directions pointing toward the sun, solar elevation, daylight, moonlight, and twilight. For the default cycle, `0.25` is sunrise, `0.5` is noon, `0.75` is sunset, and `0.0` is midnight. `evaluateClock` reads `WorldTime.dayFraction`.

```zig
const noon = day_night.evaluateClock(world_time.WorldTime.init(.{ .initial_seconds = 12 * 3600 }));
const midnight = day_night.evaluate(0.0);
```

The result does not write renderer lights. [visual](https://github.com/zengyengine/visual) can turn these numbers, plus weather channels, into sun, ambient, and fog values.

## Examples

```sh
zig build run-example-world-time
zig build run-example-wind
zig build run-example-weather
zig build run-example-day-night
zig build run-examples
```

Windowed examples need SDL3, the desktop Zengy profile, and wgpu-native:

```sh
# from a Zengy checkout
python3 tools/wgpu/install_wgpu.py --output .deps/wgpu-native

zig build run-example-wind-visual -Dwgpu-root=/absolute/path/to/.deps/wgpu-native -Dwith-zengy=true
zig build run-example-day-night-visual -Dwgpu-root=/absolute/path/to/.deps/wgpu-native -Dwith-zengy=true
zig build run-examples-visual -Dwgpu-root=/absolute/path/to/.deps/wgpu-native -Dwith-zengy=true
```

When this repository sits next to a Zengy checkout at `../../..`, the default `wgpu-root` points at that checkout's `.deps/wgpu-native`. Pass `-Dwgpu-root` otherwise. Escape or the close button ends the window. `ZENGY_EXAMPLE_FRAMES=12` exits after 12 frames.

| Example | What it shows |
| --- | --- |
| Wind | An arrow field driven by global wind, gusts, turbulence, and a local vortex |
| Day Night | A clock starting at 06:00 with `time_scale = 120`. The sky, sun, and ground follow daylight, twilight, and moonlight. |

World Time and Weather stay headless because they are clocks and numeric profiles.

## Tests

```sh
zig build test --summary all
zig build test-plugin -Dwith-zengy=true
```

`zig build test` runs the unit tests and the headless examples. The Zengy plugin and visual examples are opt-in with `-Dwith-zengy=true`; plain module imports and headless tests do not resolve the SDK. Simulation stays deterministic and does not need a window or a GPU.

## Limits and notes

- World Time hour changes are return values. The plugin does not emit EventBus events.
- Wind has no altitude model, timed transitions, or obstacle occlusion.
- Weather is global. There are no regions, serialization helpers, or clock/season coupling.
- Forecast chooses among the built-in profiles only.
- Day Night does not drive a renderer. Apply `SolarState` in your own adapter.
- Licensed under the MIT License (see `LICENSE`).
