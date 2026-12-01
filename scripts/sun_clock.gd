class_name SunClock
## Time on the planet: where the star stands in the planet's own frame.

## Simulated seconds per real second.
const RATES: Array[float] = [0.0, 1.0, 60.0, 600.0, 3600.0, 36000.0, 360000.0]
const SPRING_PHASE := 0.5                 # orbit angle at the start, radians

var rate_index := 2
var hours := 0.0                          # since the start
var season_offset := 0.0                  # manual orbit shift, radians

var _params: PlanetParams
var _start_longitude := 0.0               # under the star at hour 0


## Starts with an afternoon star over `longitude` (radians).
func reset(params: PlanetParams, longitude: float) -> void:
	_params = params
	hours = 0.0
	season_offset = 0.0
	_start_longitude = 0.0 if params.tidally_locked else wrapf(longitude - 0.7, -PI, PI)


func advance(delta: float) -> void:
	hours += delta * RATES[rate_index] / 3600.0


func rate() -> float:
	return RATES[rate_index]


func year_hours() -> float:
	return _params.year_days * 24.0


## Angle along the orbit, 0 at the spring equinox.
func orbit_phase() -> float:
	return fposmod(SPRING_PHASE + season_offset + TAU * hours / year_hours(), TAU)


## Latitude under the star, radians.
func declination() -> float:
	if _params.tidally_locked:
		return 0.0
	return asin(sin(deg_to_rad(_params.axial_tilt)) * sin(orbit_phase()))


func subsolar_longitude() -> float:
	if _params.tidally_locked:
		return 0.0
	# Above 90 degrees of tilt the star rises in the west.
	var spin := -1.0 if _params.axial_tilt > 90.0 else 1.0
	return wrapf(_start_longitude - spin * TAU * hours / _params.rotation_hours, -PI, PI)


func direction() -> Vector3:
	return Terrain.up(declination(), subsolar_longitude())


## Solar time at a longitude, in 24ths of the local day.
func local_time(longitude: float) -> float:
	var spin := -1.0 if _params.axial_tilt > 90.0 else 1.0
	return fposmod(12.0 + spin * wrapf(longitude - subsolar_longitude(), -PI, PI) * 12.0 / PI, 24.0)


## Moves the clock so that it is noon at a longitude.
func set_noon(longitude: float) -> void:
	if not _params.tidally_locked:
		_start_longitude = wrapf(_start_longitude + longitude - subsolar_longitude(), -PI, PI)


## Seasonal temperature shift towards the hemisphere facing the star: thick air
## and oceans damp it.
func season_strength() -> float:
	return 0.8 * sin(declination()) / (1.0 + 0.4 * _params.pressure)
