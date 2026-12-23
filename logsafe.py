"""Positions as they may appear in a log: rounded to a ~100 mile grid.

The game needs the exact position while it runs; the log never does. Every line
that prints where a trainer is goes through here.
"""
import math
import re

MILES = 100.0
_STEP = MILES / 69.05           # degrees of latitude in 100 miles
_QUERY = re.compile(r"(?i)\b(lat|lng|lon|latitude|longitude|ll|loc|pos)=[^&\s]*")


def where(lat, lng):
    """'~(40.6,-75.3)': the nearest grid point, not the trainer's position."""
    try:
        lat, lng = float(lat), float(lng)
        if not (math.isfinite(lat) and math.isfinite(lng)):
            return "~(?)"
        la = max(-89.0, min(89.0, round(lat / _STEP) * _STEP))
        # a degree of longitude shrinks towards the poles: widen the step to match
        step = min(180.0, _STEP / math.cos(math.radians(la)))
        lo = round(lng / step) * step
    except (TypeError, ValueError):
        return "~(?)"
    return f"~({la:.1f},{lo:.1f})"


def query(q):
    """A request's query string with any position in it blanked."""
    return _QUERY.sub(lambda m: m.group(1) + "=*", q or "")
