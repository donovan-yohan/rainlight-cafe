extends RefCounted
## One controller-owned local state. No audio, device, account, network or disk data.

class VisualState extends RefCounted:
	var hour: float = 15.5
	var preset: String = "CLEAR"
	var cloud: float = 0.12
	var rain: float = 0.0
	var wetness: float = 0.0
	var wind: float = 0.30
	var snow: float = 0.0
	var snow_cover: float = 0.0
	var storm: float = 0.0
	var autumn: float = 0.0

# cloud, rain, wetness, wind, snowfall, settled snow, thunder, autumn drift
const WEATHER := {
	"CLEAR": [0.12, 0.0, 0.0, 0.30, 0.0, 0.0, 0.0, 0.0],
	"BLUE": [0.0, 0.0, 0.0, 0.18, 0.0, 0.0, 0.0, 0.0],
	"PARTLY_CLOUDY": [0.39, 0.0, 0.0, 0.35, 0.0, 0.0, 0.0, 0.0],
	"HEAVY_CLOUD": [0.69, 0.0, 0.0, 0.42, 0.0, 0.0, 0.0, 0.0],
	"OVERCAST": [0.86, 0.0, 0.0, 0.35, 0.0, 0.0, 0.0, 0.0],
	"WIND": [0.35, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0],
	"LIGHT_RAIN": [0.82, 0.34, 0.42, 0.41, 0.0, 0.0, 0.0, 0.0],
	"RAIN": [1.0, 0.80, 0.85, 0.67, 0.0, 0.0, 0.0, 0.0],
	"THUNDERSTORM": [1.0, 1.0, 1.0, 0.92, 0.0, 0.0, 1.0, 0.0],
	"LIGHT_SNOW": [0.66, 0.0, 0.0, 0.23, 0.34, 0.30, 0.0, 0.0],
	"HEAVY_SNOW": [0.90, 0.0, 0.0, 0.37, 0.78, 0.82, 0.0, 0.0],
	"BLIZZARD": [1.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0, 0.0],
	"AUTUMN": [0.29, 0.0, 0.0, 0.60, 0.0, 0.0, 0.0, 1.0],
}

class LocalDemoMediaState extends RefCounted:
	var track: int = 0
	var playing: bool = false
	var volume: float = 0.55

const TRACK_COUNT: int = 3
var visual := VisualState.new()
var media := LocalDemoMediaState.new()

func command(action: String) -> void:
	match action:
		"previous": media.track = posmod(media.track - 1, TRACK_COUNT)
		"next": media.track = posmod(media.track + 1, TRACK_COUNT)
		"play_pause": media.playing = not media.playing

func set_volume(value: float) -> void:
	if is_finite(value):
		media.volume = clampf(value, 0.0, 1.0)

func set_hour(value: float) -> void:
	if is_finite(value):
		visual.hour = fposmod(value, 24.0)

func set_preset(value: String) -> void:
	if not WEATHER.has(value):
		return
	var values: Array = WEATHER[value]
	visual.cloud = values[0]
	visual.rain = values[1]
	visual.wetness = values[2]
	visual.wind = values[3]
	visual.snow = values[4]
	visual.snow_cover = values[5]
	visual.storm = values[6]
	visual.autumn = values[7]
	visual.preset = value

func snapshot() -> Dictionary:
	return {
		"source": "local_demo",
		"visual": {"hour": visual.hour, "preset": visual.preset,
			"cloud": visual.cloud, "rain": visual.rain, "wetness": visual.wetness,
			"wind": visual.wind, "snow": visual.snow, "snow_cover": visual.snow_cover,
			"storm": visual.storm, "autumn": visual.autumn},
		"media": {"track": media.track, "playing": media.playing, "volume": media.volume},
		"audio_configured": false, "system_media_connected": false,
		"live_weather_connected": false,
	}
