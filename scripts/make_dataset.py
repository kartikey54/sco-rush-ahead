#!/usr/bin/env python3
"""Build Rush Ahead's own dataset (data/rush-ahead/), the inputs the CrunchCo
snapshot does not have but a forward simulation needs. Deterministic (fixed seed).

  partProfiles.csv   shelf life of a freshly received lot, humidity sensitivity
                     (shelf-life days lost per 6 damp hours) and the zone a part is
                     received into
  zones.csv          storage zones: draft factor (how much outdoor humidity leaks in)
                     and the indoor RH limit
  lotZones.csv       where each lot of the snapshot (productInventory id) is stored
  supplierTerms.csv  what an expedite and an emergency order cost, per supplier
  weatherRecorded.csv hourly outdoor RH for Harrisburg, PA, Dec 11 2026 - Jan 31 2027:
                     a recorded-style winter with four damp spells. Used when the live
                     Open-Meteo forecast is unavailable and after its 16-day horizon.

Usage: python3 scripts/make_dataset.py [contest_dataset_dir] [out_dir]
"""
import csv
import math
import random
import sys
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTEST = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / ".cache" / "dataset"
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "data" / "rush-ahead"

ZONES = [
    # zone, name, draft factor, RH limit %
    ("Z-DOCK", "Receiving dock", 0.70, 72),
    ("Z-A", "Aisle A, north wall", 0.55, 65),
    ("Z-B", "Aisle B, centre racks", 0.30, 60),
    ("Z-C", "Chocolate cool bay", 0.20, 55),
]

# part: shelf life days (blank = does not expire), humidity sensitive, stale days per 6 damp h, receive zone
PARTS = {
    "PART001": (720, 1, 0.5, "Z-B"),   # candy canes go sticky
    "PART002": (120, 0, 0.0, "Z-C"),
    "PART003": (45, 1, 1.0, "Z-A"),    # butter sugar cookies
    "PART004": (45, 1, 1.0, "Z-A"),    # gingerbread cookies
    "PART005": (60, 1, 1.0, "Z-A"),    # gingerbread house kit
    "PART006": (90, 1, 0.5, "Z-A"),    # shortbread tin
    "PART007": (90, 0, 0.0, "Z-C"),
    "PART008": (180, 0, 0.0, "Z-C"),
    "PART009": (365, 0, 0.0, "Z-B"),
    "PART010": (120, 0, 0.0, "Z-B"),
    "PART011": (120, 0, 0.0, "Z-B"),
    "PART012": (120, 0, 0.0, "Z-B"),
    "PART013": (60, 1, 1.0, "Z-A"),    # caramel popcorn
    "PART014": (120, 1, 0.5, "Z-A"),   # granola bars
    "PART015": (120, 0, 0.0, "Z-B"),
    "PART016": ("", 0, 0.0, "Z-DOCK"), # baskets and wrap
}

SUPPLIER_TERMS = [
    # supplier, expedite fee per shipment USD, emergency lead days, emergency price premium %
    ("SUP-0001", 450, 4, 25),
    ("SUP-0002", 380, 3, 20),
    ("SUP-0003", 420, 5, 25),
    ("SUP-0004", 300, 4, 15),
    ("SUP-0005", 250, 3, 15),
    ("SUP-0006", 200, 2, 10),
]

# damp spells in the recorded winter: (start, hours, peak outdoor RH)
SPELLS = [("2026-12-15 18:00", 40, 99), ("2026-12-23 06:00", 30, 97),
          ("2027-01-06 12:00", 48, 100), ("2027-01-19 00:00", 26, 96)]


def main():
    rnd = random.Random(20261211)
    OUT.mkdir(parents=True, exist_ok=True)

    with open(OUT / "zones.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["ZoneId", "Name", "DraftFactor", "RhLimitPct"])
        w.writerows(ZONES)

    with open(OUT / "partProfiles.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["PartId", "ShelfLifeDays", "HumiditySensitive", "StaleDaysPer6DampHours", "ReceiveZone"])
        for p, (life, sens, stale, zone) in PARTS.items():
            w.writerow([p, life, sens, stale, zone])

    with open(OUT / "supplierTerms.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["SupplierId", "ExpediteFeeUSD", "EmergencyLeadDays", "EmergencyPremiumPct"])
        w.writerows(SUPPLIER_TERMS)

    # lots: usually in the part's receive zone, 1 in 4 left on the receiving dock
    inv = list(csv.DictReader(open(CONTEST / "productInventory.csv", encoding="utf-8-sig")))
    with open(OUT / "lotZones.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["InventoryId", "ZoneId"])
        for r in inv:
            zone = PARTS.get(r["ProductId"], (0, 0, 0, "Z-B"))[3]
            if zone in ("Z-A", "Z-B") and rnd.random() < 0.25:
                zone = "Z-DOCK"
            w.writerow([r["id"], zone])

    # hourly outdoor RH: diurnal cycle around 70%, noise, four damp spells
    start = datetime(2026, 12, 11)
    end = datetime(2027, 2, 1)
    spells = [(datetime.strptime(s, "%Y-%m-%d %H:%M"), h, peak) for s, h, peak in SPELLS]
    with open(OUT / "weatherRecorded.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["Time", "OutdoorRhPct", "TempC"])
        t = start
        while t < end:
            rh = 70 + 12 * math.cos((t.hour - 5) / 24 * 2 * math.pi) + rnd.gauss(0, 3)
            temp = -1 + 5 * math.sin((t.hour - 9) / 24 * 2 * math.pi) + rnd.gauss(0, 1)
            for s0, hours, peak in spells:
                k = (t - s0).total_seconds() / 3600
                if 0 <= k <= hours:
                    shape = math.sin(math.pi * k / hours)
                    rh = max(rh, 85 + (peak - 85) * shape + rnd.gauss(0, 1))
                    temp += 3
            w.writerow([t.strftime("%Y-%m-%d %H:%M"), round(min(100, max(25, rh)), 1), round(temp, 1)])
            t += timedelta(hours=1)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
