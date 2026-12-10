class_name Units
extends RefCounted
## Short engineering text for analog values ("4.52 V", "12.3 mA", "2.2k").


static func volts(v: float) -> String:
	return "%.2f V" % v


## A number without a trailing ".0": 9, 4.5, 0.15.
static func num(x: float, decimals: int = 2) -> String:
	if is_equal_approx(x, roundf(x)):
		return str(roundi(x))
	return String.num(snappedf(x, pow(10.0, -decimals)), decimals)


## A battery: "9 V", "4.5 V".
static func supply(v: float) -> String:
	return "%s V" % num(v)


## A current window: "6-18 mA" (no unit with `unit` false).
static func ma_range(lo: float, hi: float, unit: bool = true) -> String:
	return "%s-%s%s" % [num(lo * 1000.0, 1), num(hi * 1000.0, 1), " mA" if unit else ""]


static func milliamps(a: float) -> String:
	var ma := a * 1000.0
	return ("%.1f mA" if absf(ma) < 100.0 else "%.0f mA") % ma


## Resistor value as printed on the part: 100, 220, 1k, 2.2k, 10k, 470k, 1M.
static func ohms(r: float) -> String:
	if r >= 1000000.0:
		var m := r / 1000000.0
		return ("%dM" % roundi(m)) if is_equal_approx(m, roundf(m)) else ("%.1fM" % m)
	if r >= 1000.0:
		var k := r / 1000.0
		return ("%dk" % roundi(k)) if is_equal_approx(k, roundf(k)) else ("%.1fk" % k)
	return "%d" % roundi(r)


static func milliwatts(w: float) -> String:
	var mw := w * 1000.0
	return ("%.1f mW" if absf(mw) < 100.0 else "%.0f mW") % mw


## A power window: "40-60 mW" (no unit with `unit` false).
static func mw_range(lo: float, hi: float, unit: bool = true) -> String:
	return "%s-%s%s" % [num(lo * 1000.0, 0), num(hi * 1000.0, 0), " mW" if unit else ""]


## A check's reading in its unit: volts, milliamps (LED) or milliwatts (power).
static func reading(kind: String, v: float) -> String:
	match kind:
		"voltage":
			return volts(v)
		"power":
			return milliwatts(v)
	return milliamps(v)



## Capacitance: "47uF", "2.2uF", "1000uF" (the font has no micro sign).
static func farads(f: float) -> String:
	return "%suF" % num(f * 1e6, 1)


## Time: "1.2 s", "350 ms".
static func seconds(s: float) -> String:
	if absf(s) < 1.0:
		return "%d ms" % roundi(s * 1000.0)
	return "%s s" % num(s, 2)


## Frequency: "1.25 Hz".
static func hertz(f: float) -> String:
	return "%s Hz" % num(f, 2)


## A 0..1 share as a percentage: "62%".
static func percent(x: float) -> String:
	return "%d%%" % roundi(x * 100.0)


## Inductance as printed on the part: "47mH", "1H" (no space, like "47uF").
static func henries(h: float) -> String:
	if h >= 1.0:
		return "%sH" % num(h, 2)
	return "%smH" % num(h * 1000.0, 1)
