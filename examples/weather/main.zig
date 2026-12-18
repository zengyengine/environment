//! Weather example: transition between open profiles and read a deterministic forecast.
const std = @import("std");
const weather = @import("weather");

pub fn main() !void {
    var state = weather.Weather{ .seed = 11 };
    const storm = weather.Weather.builtin("storm") orelse return error.MissingProfile;
    state.transitionTo(storm, 10);
    state.advance(5);
    const mid = state.current.precipitation;
    state.advance(5);

    const custom = weather.Profile{
        .id = "ashfall",
        .cloud_coverage = 0.8,
        .precipitation = 0.4,
        .humidity = 0.3,
        .wind_intensity = 9,
        .visibility = 0.35,
        .temperature_c = 28,
    };
    state.setProfile(custom);
    const forecast = weather.Weather.forecast(state.seed, 3);

    if (!(mid > 0.4 and mid < 0.95) or !std.mem.eql(u8, state.current.id, "ashfall") or forecast.id.len == 0) {
        return error.UnexpectedWeather;
    }

    std.debug.print(
        "mid_rain={d:.2} current={s} forecast={s}\n",
        .{ mid, state.current.id, forecast.id },
    );
}
