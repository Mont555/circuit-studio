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


## Resistor value as printed on the part: 100, 220, 1k, 2.2k, 10k.
static func ohms(r: float) -> String:
	if r >= 1000.0:
		var k := r / 1000.0
		return ("%dk" % roundi(k)) if is_equal_approx(k, roundf(k)) else ("%.1fk" % k)
	return "%d" % roundi(r)