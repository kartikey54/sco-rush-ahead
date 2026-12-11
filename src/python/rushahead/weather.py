"""Outdoor humidity for the warehouse: live Open-Meteo forecast (16 days, no key),
then the recorded winter from the own dataset for the rest of the horizon."""
import json
import urllib.request

OPEN_METEO = ("https://api.open-meteo.com/v1/forecast?latitude={lat}&longitude={lon}"
              "&hourly=relative_humidity_2m,temperature_2m&forecast_days=16&timezone=America%2FNew_York")


def fetch_forecast(lat, lon, timeout=15, url=None):
    """[[ 'YYYY-MM-DD HH:MM', rh, tempC ], ...] from Open-Meteo (raises on failure)."""
    u = url or OPEN_METEO.format(lat=lat, lon=lon)
    req = urllib.request.Request(u, headers={"User-Agent": "rush-ahead/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.loads(r.read().decode("utf-8"))
    h = data["hourly"]
    out = []
    for t, rh, temp in zip(h["time"], h["relative_humidity_2m"], h.get("temperature_2m") or [None] * len(h["time"])):
        if rh is None:
            continue
        out.append([t.replace("T", " ")[:16], float(rh), temp])
    return out


def merge(live, recorded, as_of, horizon_end):
    """Live hours first; recorded hours fill every hour the live forecast does not cover.
    Live forecast hours are stamped with the real dates they were forecast for; when the
    app runs on a later date than the contest's as-of date, they are shifted back so
    day 1 of the forecast lines up with the as-of date (Sam's 'today')."""
    rows = {}
    for t, rh in recorded:
        if as_of <= t[:10] <= horizon_end:
            rows[t[:16]] = (float(rh), "recorded")
    if live:
        from datetime import datetime, timedelta
        first = datetime.strptime(live[0][0][:10], "%Y-%m-%d")
        shift = first - datetime.strptime(as_of, "%Y-%m-%d")
        for r in live:
            t = (datetime.strptime(r[0][:16], "%Y-%m-%d %H:%M") - shift).strftime("%Y-%m-%d %H:%M")
            if as_of <= t[:10] <= horizon_end:
                rows[t] = (float(r[1]), "open-meteo")
    return [[t, v[0], v[1]] for t, v in sorted(rows.items())]
