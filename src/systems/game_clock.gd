class_name GameClock
extends RefCounted
## In-game time, calendar and seasons.
##
## Time is stored as fractional game hours since the start date
## (14 March 2004, 07:00). Day length (real minutes per game day) comes from
## the world options. Southern hemisphere seasons (Santa Aurora).
##
## Usage:
## [codeblock]
## var clock := GameClock.new(60.0)       # 60 real minutes per game day
## clock.advance_real(delta)              # each frame
## clock.hour_of_day()                    # 0.0 .. 24.0
## [/codeblock]

signal hour_changed(hour: int)
signal day_changed(day: int)

const START_YEAR := 2004
const START_MONTH := 3
const START_DAY := 14
const START_HOUR := 7.0
const MONTH_DAYS := [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

## Game hours elapsed since the start.
var hours: float = 0.0
## Real minutes for one full game day.
var day_length_minutes: float = 60.0
## Multiplier used while sleeping/fast-forwarding.
var time_scale: float = 1.0

## Extra calendar days added to the start date (sandbox "starting month").
var start_day_offset: int = 0
var _last_hour: int = -1
var _last_day: int = 0


func _init(day_minutes: float = 60.0) -> void:
	day_length_minutes = maxf(day_minutes, 1.0)
	_last_hour = int(hour_of_day())


## Game hours that pass per real second at normal speed.
func hours_per_second() -> float:
	return 24.0 / (day_length_minutes * 60.0)


## Advances the clock by [param real_seconds]; returns elapsed game hours.
func advance_real(real_seconds: float) -> float:
	var dh := real_seconds * hours_per_second() * time_scale
	advance_hours(dh)
	return dh


## Advances the clock by game hours, emitting hour/day signals.
func advance_hours(dh: float) -> void:
	hours += dh
	var hod := int(hour_of_day())
	if hod != _last_hour:
		_last_hour = hod
		hour_changed.emit(hod)
	var d := days_survived_int()
	if d != _last_day:
		_last_day = d
		day_changed.emit(d)


## Hour of the day, 0.0 - 24.0.
func hour_of_day() -> float:
	return fmod(hours + START_HOUR, 24.0)


## Whole days since the start (day 0 is the first day).
func day_index() -> int:
	return int(floor((hours + START_HOUR) / 24.0))


## Fractional days survived (for the death screen and records).
func days_survived() -> float:
	return hours / 24.0


func days_survived_int() -> int:
	return int(floor(hours / 24.0))


## Calendar date as [year, month (1-12), day (1-31)].
func date() -> Array:
	return from_day_number(day_number(START_YEAR, START_MONTH, START_DAY) + day_index() + start_day_offset)


## Days from 1 Jan 2000 to [param y]-[param m]-[param d] (years 2000-2099).
static func day_number(y: int, m: int, d: int) -> int:
	var n := 0
	for yy in range(2000, y):
		n += 366 if yy % 4 == 0 else 365
	for mm in range(1, clampi(m, 1, 12)):
		n += month_length(y, mm)
	return n + d - 1


## [year, month, day] of day number [param n] (see [method day_number]).
static func from_day_number(n: int) -> Array:
	var y := 2000
	var left := maxi(n, 0)
	while left >= (366 if y % 4 == 0 else 365):
		left -= 366 if y % 4 == 0 else 365
		y += 1
	var m := 1
	while left >= month_length(y, m):
		left -= month_length(y, m)
		m += 1
	return [y, m, left + 1]


static func month_length(y: int, m: int) -> int:
	if m == 2:
		return 29 if y % 4 == 0 else 28
	return int(MONTH_DAYS[m - 1])


## Sets the calendar to [param y]-[param m]-[param d] at [param hour] (0-24),
## for the story mode's chapters and time cuts. The clock never runs
## backwards: game hours move forward to the next time the day reaches
## [param hour] (less than a day), and the calendar offset makes the date
## right. No hour/day signals are emitted.
func set_datetime(y: int, m: int, d: int, hour: float) -> void:
	hours += fposmod(hour - hour_of_day(), 24.0)
	start_day_offset = day_number(y, m, d) - day_number(START_YEAR, START_MONTH, START_DAY) - day_index()
	_last_hour = int(hour_of_day())
	_last_day = days_survived_int()


## Season id for the southern hemisphere: summer, autumn, winter, spring.
func season() -> String:
	var m: int = date()[1]
	if m == 12 or m <= 2:
		return "summer"
	if m <= 5:
		return "autumn"
	if m <= 8:
		return "winter"
	return "spring"


## Sunrise/sunset hours for the current season.
func daylight_hours() -> Vector2:
	match season():
		"summer": return Vector2(5.5, 19.5)
		"winter": return Vector2(7.0, 17.5)
	return Vector2(6.2, 18.3)


## 0 (deep night) .. 1 (full day) sunlight factor with dawn/dusk ramps.
func daylight() -> float:
	var h := hour_of_day()
	var sun := daylight_hours()
	var ramp := 1.2
	if h < sun.x - ramp * 0.5 or h > sun.y + ramp * 0.5:
		return 0.0
	if h < sun.x + ramp * 0.5:
		return clampf((h - (sun.x - ramp * 0.5)) / ramp, 0.0, 1.0)
	if h > sun.y - ramp * 0.5:
		return clampf(((sun.y + ramp * 0.5) - h) / ramp, 0.0, 1.0)
	return 1.0


func is_night() -> bool:
	return daylight() < 0.25


## "HH:MM" string.
func time_string() -> String:
	var h := hour_of_day()
	return "%02d:%02d" % [int(h), int(fmod(h, 1.0) * 60.0)]


## Moves the calendar start to the 14th of [param month] (1-12), keeping the year.
func set_start_month(month: int) -> void:
	var off := 0
	var m := START_MONTH
	var guard := 0
	while m != clampi(month, 1, 12) and guard < 12:
		off += int(MONTH_DAYS[m - 1]) if m != 2 else 29
		m = m % 12 + 1
		guard += 1
	start_day_offset = off


func to_dict() -> Dictionary:
	return {"hours": hours, "day_length": day_length_minutes, "offset": start_day_offset}


func from_dict(d: Dictionary) -> void:
	hours = float(d.get("hours", 0.0))
	day_length_minutes = float(d.get("day_length", 60.0))
	start_day_offset = int(d.get("offset", 0))
	_last_hour = int(hour_of_day())
	_last_day = days_survived_int()
