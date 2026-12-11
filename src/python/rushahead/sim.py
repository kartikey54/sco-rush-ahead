"""Rush Ahead simulation engine: plays CrunchCo's warehouse forward day by day.

Pure Python (3.9+), no IRIS imports, so the same code runs inside IRIS
(Embedded Python) and in plain unit tests.

A *snapshot* is a dict (see snapshot_from_csv in csvsnap.py, or
RushAhead.Sim.Snapshot in IRIS) with:

  asOf, horizonEnd              "YYYY-MM-DD"
  parts    {part: {name, shelfLifeDays, humiditySensitive, staleDaysPer6h, receiveZone, unitCost}}
  baskets  {basket: {name, price, bom: [[part, qty], ...]}}
  lots     [{id, lot, part, qty, expiry: "YYYY-MM-DD" or None, zone}]
  inbound  [{id, kind: "shipment"|"po", ref, supplier, part, qty, due: "YYYY-MM-DD"}]
  lateness {supplier: [days late, ...]}   delivered minus committed, history
  orders   [{id, store, due: "YYYY-MM-DD", value, lines: [[basket, qty], ...]}]
  forecast [{basket, start: "YYYY-MM-DD", days, qty}]   SCO demand plan
  zones    {zone: {name, draftFactor, rhLimit}}
  weather  [[ "YYYY-MM-DD HH:MM", outdoor RH %], ...] hourly
  suppliers {supplier: name}

A *scenario* (levers Sam can pull) is a dict, every key optional:

  supplierDelay   {supplier: extra days}     a supplier slips further
  expedite        [inbound id, ...]          arrives on its due date, no slip
  extraSupply     [{part, qty, arrive, supplier}]  emergency order
  demandPct       100                        forecast demand, % of plan
  minLifeDays     21                         shelf life a part needs to ship
  moveZones       {fromZone: toZone}         humidity-sensitive lots moved
  dehumidify      [zone, ...]                halves that zone's draft factor
  weather         "forecast" | "dry" | "storm"   (storm adds +15 RH points)
"""
import random
from datetime import date, datetime, timedelta

INDOOR_BASE_RH = 38.0


def d2o(s):
    """'YYYY-MM-DD...' -> ordinal day number (None stays None)."""
    if s is None or s == "":
        return None
    if isinstance(s, int):
        return s
    return date(int(s[0:4]), int(s[5:7]), int(s[8:10])).toordinal()


def o2d(o):
    return date.fromordinal(int(o)).isoformat()


def percentile(sorted_vals, p):
    if not sorted_vals:
        return None
    k = (len(sorted_vals) - 1) * p
    lo = int(k)
    hi = min(lo + 1, len(sorted_vals) - 1)
    return sorted_vals[lo] + (sorted_vals[hi] - sorted_vals[lo]) * (k - lo)


class Model:
    """Static part of a simulation: snapshot + scenario, prepared once, run many times."""

    def __init__(self, snap, scenario=None):
        sc = dict(scenario or {})
        self.snap = snap
        self.scenario = sc
        self.as_of = d2o(snap["asOf"])
        self.end = d2o(snap["horizonEnd"])
        self.days = list(range(self.as_of, self.end + 1))
        self.parts = snap["parts"]
        self.baskets = snap["baskets"]
        self.min_life = int(sc.get("minLifeDays", 21))
        self.demand_pct = float(sc.get("demandPct", 100)) / 100.0
        self.supplier_delay = {k: int(v) for k, v in (sc.get("supplierDelay") or {}).items()}
        self.expedite = set(sc.get("expedite") or [])
        self.move = dict(sc.get("moveZones") or {})
        self.dehum = set(sc.get("dehumidify") or [])
        self.lateness = {s: sorted(float(x) for x in v) for s, v in snap["lateness"].items() if v}
        self.all_lateness = sorted(x for v in self.lateness.values() for x in v) or [0.0]

        # humidity: shelf life lost per day per zone (days), sensitive parts only
        self.stale = self._stale_by_zone_day(sc.get("weather", "forecast"))

        # demand: firm order lines due per day, forecast remainder per day per basket
        self.orders = sorted(snap["orders"], key=lambda o: (d2o(o["due"]), o["id"]))
        self.forecast = self._forecast_per_day()

    # ---------------------------------------------------------------- humidity
    def zone_of(self, zone, part):
        if self.parts.get(part, {}).get("humiditySensitive") and zone in self.move:
            return self.move[zone]
        return zone

    def indoor_rh(self, zone, outdoor):
        z = self.snap["zones"].get(zone)
        if not z:
            return INDOOR_BASE_RH
        draft = float(z["draftFactor"]) * (0.5 if zone in self.dehum else 1.0)
        return INDOOR_BASE_RH + draft * (outdoor - INDOOR_BASE_RH)

    def _stale_by_zone_day(self, mode):
        """{zone: {day: hours over the zone's RH limit}}"""
        out = {z: {} for z in self.snap["zones"]}
        for ts, rh in self.snap.get("weather") or []:
            day = d2o(ts)
            if day is None or day < self.as_of or day > self.end:
                continue
            rh = float(rh)
            if mode == "dry":
                rh = min(rh, 55.0)
            elif mode == "storm":
                rh = min(100.0, rh + 15.0)
            for z, zd in self.snap["zones"].items():
                if self.indoor_rh(z, rh) > float(zd["rhLimit"]):
                    out[z][day] = out[z].get(day, 0) + 1
        return out

    def damp_hours(self, zone, day):
        return self.stale.get(zone, {}).get(day, 0)

    # ------------------------------------------------------------------ demand
    def _forecast_per_day(self):
        """Forecast baskets per day = (plan - firm orders already due in that window), spread evenly."""
        firm = {}
        for o in self.orders:
            for b, q in o["lines"]:
                firm.setdefault(b, {})
                d = d2o(o["due"])
                firm[b][d] = firm[b].get(d, 0) + q
        per_day = {}
        for f in self.snap.get("forecast") or []:
            start = d2o(f["start"])
            n = int(f.get("days") or 7)
            days = [d for d in range(start, start + n) if self.as_of <= d <= self.end]
            if not days:
                continue
            share = float(f["qty"]) * len(days) / n
            already = sum(firm.get(f["basket"], {}).get(d, 0) for d in days)
            rest = max(0.0, share - already) * self.demand_pct
            acc = 0.0
            for d in days:
                acc += rest / len(days)
                q = int(acc)
                acc -= q
                if q:
                    per_day.setdefault(d, {}).setdefault(f["basket"], 0)
                    per_day[d][f["basket"]] += q
        return per_day

    # ----------------------------------------------------------------- inbound
    def arrival_day(self, rec, rng):
        """Due date plus a slip from the supplier's own history. Exactly one random draw
        per inbound line in every scenario, so levers never shift the draws of other lines."""
        due = d2o(rec["due"])
        pool = self.lateness.get(rec["supplier"]) or self.all_lateness
        u = rng.random()
        if due < self.as_of:
            # already overdue: draw only from the slips at least this large
            need = self.as_of - due
            tail = [x for x in pool if x >= need]
            slip = tail[int(u * len(tail))] if tail else need + 1
        else:
            slip = pool[int(u * len(pool))]
        if rec["id"] in self.expedite:
            return max(due, self.as_of + 1)
        day = due + int(round(slip)) + self.supplier_delay.get(rec["supplier"], 0)
        return max(day, self.as_of + 1)

    # --------------------------------------------------------------------- run
    def run_once(self, seed, track_lots=False):
        rng = random.Random(seed)
        parts = self.parts
        # lots: [expiry(float ordinal or None), qty, zone, lotId, part]
        stock = {p: [] for p in parts}
        for l in self.snap["lots"]:
            if l["part"] not in stock or float(l["qty"]) <= 0:
                continue
            exp = d2o(l.get("expiry"))
            stock[l["part"]].append([float(exp) if exp is not None else None, float(l["qty"]),
                                     self.zone_of(l.get("zone"), l["part"]), l["id"], l["part"]])
        arrivals = {}
        for rec in self.snap["inbound"]:
            day = self.arrival_day(rec, rng)
            if day <= self.end:
                arrivals.setdefault(day, []).append(rec)
        for x in self.scenario.get("extraSupply") or []:
            day = max(d2o(x["arrive"]), self.as_of + 1)
            if day <= self.end:
                arrivals.setdefault(day, []).append({"id": "EXTRA-" + x["part"], "part": x["part"], "qty": x["qty"], "supplier": x.get("supplier", ""), "due": o2d(day)})

        waste = {p: 0.0 for p in parts}
        waste_now = {p: 0.0 for p in parts}
        waste_lots = {}
        first_short = {}
        short_baskets = {p: 0.0 for p in parts}
        short_units = {p: 0.0 for p in parts}
        daily = {p: [] for p in parts}
        order_done = {}
        order_block = {}
        backlog = []          # firm order lines: [orderIdx, basket, qtyLeft, due]
        fc_backlog = []       # forecast: [basket, qtyLeft, neededDay]
        fc = {"onTime": 0, "late": 0, "lost": 0}
        oi = 0
        orders = self.orders
        lines_left = {}
        for idx, o in enumerate(orders):
            lines_left[idx] = len(o["lines"])

        def usable(lot, day):
            return lot[0] is None or lot[0] - day >= self.min_life

        # after the daily write-off every lot with quantity left is usable that day,
        # so the usable total per part is kept as a running number
        avail = {p: 0.0 for p in parts}

        def available(p, day):
            return avail[p]

        def take(p, qty, day):
            avail[p] -= qty
            for l in stock[p]:  # sorted FEFO
                if qty <= 0:
                    break
                if l[1] <= 0:
                    continue
                t = min(l[1], qty)
                l[1] -= t
                qty -= t

        def build(basket, want, day, item=None):
            """Pack up to `want` baskets from usable stock. The first time a demand item
            comes up short, the shortfall is booked against the limiting part (once)."""
            bom = self.baskets[basket]["bom"]
            can = want
            limiting = None
            for p, q in bom:
                n = int(avail[p] // q)
                if n < can:
                    can = n
                    limiting = p
            can = max(0, can)
            if can:
                for p, q in bom:
                    take(p, can * q, day)
            if can < want and limiting is not None:
                if limiting not in first_short:
                    first_short[limiting] = day
                if item is not None and not item[-1]:
                    item[-1] = True
                    short_baskets[limiting] += want - can
                    short_units[limiting] += (want - can) * dict(bom)[limiting]
            return can, limiting

        for day in self.days:
            # 1. receipts
            for rec in arrivals.get(day, []):
                p = rec["part"]
                if p not in stock:
                    continue
                life = parts[p].get("shelfLifeDays")
                # shelf life runs from when the supplier was due to ship it to us, so a
                # late delivery arrives with less life left (it does not get fresher by waiting)
                made = min(day, d2o(rec["due"])) if rec.get("due") else day
                exp = float(made + int(life)) if life else None
                stock[p].append([exp, float(rec["qty"]), self.zone_of(parts[p].get("receiveZone"), p), rec["id"], p])
            # 2. humidity: damp hours shorten the shelf life of sensitive goods
            for p, lots in stock.items():
                pp = parts[p]
                if not pp.get("humiditySensitive"):
                    continue
                rate = float(pp.get("staleDaysPer6h") or 0) / 6.0
                for l in lots:
                    if l[0] is not None and l[1] > 0:
                        h = self.damp_hours(l[2], day)
                        if h:
                            l[0] -= h * rate
            # 3. lots that can no longer ship are written off
            for p, lots in stock.items():
                if any(l[1] <= 0 for l in lots):
                    lots[:] = [l for l in lots if l[1] > 0]
                lots.sort(key=lambda l: (l[0] is None, l[0] if l[0] is not None else 0))
                total = 0.0
                for l in lots:
                    if not usable(l, day):
                        waste[p] += l[1]
                        if day == self.as_of:
                            waste_now[p] += l[1]
                        if track_lots:
                            waste_lots[l[3]] = waste_lots.get(l[3], 0) + l[1]
                        l[1] = 0.0
                    else:
                        total += l[1]
                avail[p] = total
            # 4. firm orders due today join the queue (oldest due first)
            while oi < len(orders) and d2o(orders[oi]["due"]) <= day:
                for b, q in orders[oi]["lines"]:
                    if b in self.baskets:
                        backlog.append([oi, b, float(q), d2o(orders[oi]["due"]), False])
                    else:
                        lines_left[oi] -= 1
                oi += 1
            # orders not yet due are packed early if stock allows? No: ship on the committed day.
            still = []
            for item in backlog:
                got, lim = build(item[1], int(item[2]), day, item)
                item[2] -= got
                if item[2] > 0:
                    if lim:
                        order_block.setdefault(item[0], set()).add(lim)
                    still.append(item)
                else:
                    lines_left[item[0]] -= 1
                    if lines_left[item[0]] <= 0:
                        order_done[item[0]] = day
            backlog = still
            # 5. forecast demand (store re-orders not placed yet): wait up to 7 days, then lost
            for b, q in self.forecast.get(day, {}).items():
                fc_backlog.append([b, float(q), day, False])
            still = []
            for item in fc_backlog:
                got, _ = build(item[0], int(item[1]), day, item)
                if got:
                    if day == item[2]:
                        fc["onTime"] += got
                    else:
                        fc["late"] += got
                    item[1] -= got
                if item[1] > 0:
                    if day - item[2] >= 7:
                        fc["lost"] += item[1]
                    else:
                        still.append(item)
            fc_backlog = still
            # 6. end-of-day usable stock
            for p in parts:
                daily[p].append(available(p, day))
        fc["lost"] += sum(i[1] for i in fc_backlog)
        return {
            "orderDone": order_done,
            "orderBlock": order_block,
            "waste": waste,
            "wasteNow": waste_now,
            "wasteLots": waste_lots,
            "firstShort": first_short,
            "shortBaskets": short_baskets,
            "shortUnits": short_units,
            "daily": daily,
            "forecast": fc,
        }


def simulate(snap, scenario=None, runs=200, seed=20261211, track_lots=True, keep_daily=True):
    """Monte Carlo over supplier slips. Same seeds for every scenario (common random
    numbers), so two scenarios differ only by the levers, not by luck."""
    m = Model(snap, scenario)
    n_orders = len(m.orders)
    late = [0] * n_orders
    unshipped = [0] * n_orders
    days_late = [0.0] * n_orders
    parts = list(m.parts)
    short_runs = {p: 0 for p in parts}
    first_short = {p: [] for p in parts}
    short_b = {p: 0.0 for p in parts}
    short_u = {p: 0.0 for p in parts}
    waste = {p: 0.0 for p in parts}
    waste_now = {p: 0.0 for p in parts}
    waste_lots = {}
    daily = {p: [[] for _ in m.days] for p in parts}
    fc = {"onTime": 0.0, "late": 0.0, "lost": 0.0}
    late_counts = []
    blocks = [dict() for _ in range(n_orders)]
    for r in range(runs):
        res = m.run_once(seed + r, track_lots=track_lots)
        nlate = 0
        for i, o in enumerate(m.orders):
            due = d2o(o["due"])
            done = res["orderDone"].get(i)
            if done is None:
                unshipped[i] += 1
                late[i] += 1
                nlate += 1
                days_late[i] += m.end + 1 - max(due, m.as_of)
            elif done > max(due, m.as_of):
                late[i] += 1
                nlate += 1
                days_late[i] += done - max(due, m.as_of)
        late_counts.append(nlate)
        for i, ps in res["orderBlock"].items():
            for p in ps:
                blocks[i][p] = blocks[i].get(p, 0) + 1
        for p in parts:
            if p in res["firstShort"]:
                short_runs[p] += 1
                first_short[p].append(res["firstShort"][p])
            short_b[p] += res["shortBaskets"][p]
            short_u[p] += res["shortUnits"][p]
            waste[p] += res["waste"][p]
            waste_now[p] += res["wasteNow"][p]
            if keep_daily:
                for k, v in enumerate(res["daily"][p]):
                    daily[p][k].append(v)
        for k, v in res["wasteLots"].items():
            waste_lots[k] = waste_lots.get(k, 0) + v
        for k in fc:
            fc[k] += res["forecast"][k]

    order_rows = []
    value_at_risk = 0.0
    for i, o in enumerate(m.orders):
        p_late = late[i] / runs
        value_at_risk += p_late * float(o.get("value") or 0)
        order_rows.append({
            "id": o["id"], "store": o.get("store"), "due": o["due"], "value": float(o.get("value") or 0),
            "pLate": round(p_late, 3), "pUnshipped": round(unshipped[i] / runs, 3),
            "expDaysLate": round(days_late[i] / runs, 2),
            "blockedBy": [p for p, _ in sorted(blocks[i].items(), key=lambda kv: -kv[1]) if _ / runs >= 0.1],
        })
    part_rows = []
    for p in parts:
        fs = sorted(first_short[p])
        unit_cost = float(m.parts[p].get("unitCost") or 0)
        part_rows.append({
            "part": p, "name": m.parts[p].get("name", p),
            "pShort": round(short_runs[p] / runs, 3),
            "firstShortP50": o2d(round(percentile(fs, 0.5))) if fs else None,
            "firstShortP10": o2d(round(percentile(fs, 0.1))) if fs else None,
            "basketsShort": round(short_b[p] / runs, 1),
            "unitsShort": round(short_u[p] / runs, 1),
            "wasteUnits": round(waste[p] / runs, 1),
            "wasteValue": round(waste[p] / runs * unit_cost, 2),
            "unshippableNow": round(waste_now[p] / runs, 1),
            "onHand": round(sum(float(l["qty"]) for l in snap["lots"] if l["part"] == p), 1),
        })
    fan = {}
    if keep_daily:
        for p in parts:
            rows = []
            for k, day in enumerate(m.days):
                vals = sorted(daily[p][k])
                rows.append([o2d(day), round(percentile(vals, 0.1), 1), round(percentile(vals, 0.5), 1), round(percentile(vals, 0.9), 1)])
            fan[p] = rows
    late_counts.sort()
    total_value = sum(float(o.get("value") or 0) for o in m.orders) or 1.0
    fc_total = sum(fc.values()) or 1.0
    summary = {
        "asOf": snap["asOf"], "horizonEnd": snap["horizonEnd"], "runs": runs,
        "openOrders": n_orders,
        "lateOrdersExpected": round(sum(late) / runs, 1),
        "lateOrdersP90": round(percentile(late_counts, 0.9), 1),
        "lateOrderDays": round(sum(days_late) / runs, 1),
        "ordersAtRisk": sum(1 for r in order_rows if r["pLate"] >= 0.5),
        "onTimePct": round(100.0 * (1 - sum(late) / runs / max(1, n_orders)), 1),
        "valueAtRisk": round(value_at_risk, 2),
        "valueAtRiskPct": round(100.0 * value_at_risk / total_value, 1),
        "wasteUnits": round(sum(waste.values()) / runs, 1),
        "wasteValue": round(sum(r["wasteValue"] for r in part_rows), 2),
        "unshippableNowUnits": round(sum(waste_now.values()) / runs, 1),
        "unshippableNowValue": round(sum(waste_now[p] / runs * float(m.parts[p].get("unitCost") or 0) for p in parts), 2),
        "partsAtRisk": sum(1 for r in part_rows if r["pShort"] >= 0.5),
        "forecastFillPct": round(100.0 * fc["onTime"] / fc_total, 1),
        "forecastLostBaskets": round(fc["lost"] / runs, 1),
        "forecastLostRevenue": round(lost_revenue(m, fc, runs), 2),
    }
    lot_rows = []
    lot_index = {l["id"]: l for l in snap["lots"]}
    for k, v in sorted(waste_lots.items(), key=lambda kv: -kv[1]):
        if k in lot_index:
            l = lot_index[k]
            lot_rows.append({"id": k, "lot": l.get("lot"), "part": l["part"], "zone": l.get("zone"),
                             "expiry": l.get("expiry"), "qty": float(l["qty"]),
                             "wasteUnits": round(v / runs, 1),
                             "wasteValue": round(v / runs * float(m.parts[l["part"]].get("unitCost") or 0), 2)})
    return {"summary": summary, "orders": order_rows, "parts": part_rows, "fan": fan,
            "lots": lot_rows, "scenario": m.scenario}


def lost_revenue(m, fc, runs):
    # average basket price weighted by forecast mix
    total_q = 0.0
    total_v = 0.0
    for day in m.forecast.values():
        for b, q in day.items():
            total_q += q
            total_v += q * float(m.baskets[b].get("price") or 0)
    avg = total_v / total_q if total_q else 0.0
    return fc["lost"] / runs * avg


def compare(base, alt):
    """What changed between two simulate() results (alt minus base)."""
    keys = ["lateOrdersExpected", "lateOrderDays", "ordersAtRisk", "onTimePct", "valueAtRisk", "wasteUnits",
            "wasteValue", "partsAtRisk", "forecastFillPct", "forecastLostBaskets", "forecastLostRevenue"]
    s0, s1 = base["summary"], alt["summary"]
    return {k: round((s1.get(k) or 0) - (s0.get(k) or 0), 2) for k in keys}
