"""Turn simulation results into options Sam can act on, each one priced and
checked by re-running the simulation with that lever pulled (same random seeds
as the baseline, so the difference is the lever, not luck).
"""
import math
from datetime import date, timedelta

from . import sim

ON_TIME_GRACE_DAYS = 8 / 24.0      # same 8-hour tolerance as SCO's SupplyShipmentCube

# Cost assumptions (USD), stated in the README so a reviewer can change them.
MOVE_COST_PER_LOT = 35.0           # forklift + relabel, per lot moved out of a damp zone
DEHUMIDIFIER_COST = 600.0          # rent and run one industrial unit to the end of January
SHORT_DATE_AGREEMENT_COST = 0.0    # stores accept 14 days of shelf life instead of 21


def INDOOR_MAX(draft, outdoor=100.0):
    return sim.INDOOR_BASE_RH + draft * (outdoor - sim.INDOOR_BASE_RH)


def supplier_stats(snap):
    out = {}
    for s, vals in snap["lateness"].items():
        v = sorted(vals)
        if not v:
            continue
        on_time = sum(1 for x in v if x <= ON_TIME_GRACE_DAYS)
        out[s] = {
            "supplier": s, "name": snap["suppliers"].get(s, s), "shipments": len(v),
            "onTimePct": round(100.0 * on_time / len(v), 1),
            "p80DaysLate": round(sim.percentile(v, 0.8), 1),
            "worstDaysLate": round(v[-1], 1),
        }
    return out


def _benefit(delta):
    """$ protected by an option: value of store orders no longer at risk, forecast revenue
    no longer lost and stock no longer written off (positive = good)."""
    return round(-(delta["valueAtRisk"] + delta["forecastLostRevenue"] + delta["wasteValue"]), 2)


def evaluate(snap, base, scenario, runs, seed, cost, kind, title, detail, feasibility, short=None):
    alt = sim.simulate(snap, scenario, runs=runs, seed=seed, track_lots=False, keep_daily=False)
    delta = sim.compare(base, alt)
    protected = _benefit(delta)
    return {
        "kind": kind, "title": title, "short": (short or title)[:64], "detail": detail, "scenario": scenario,
        "cost": round(cost, 2), "protected": protected, "net": round(protected - cost, 2),
        "lateOrdersAvoided": round(-delta["lateOrdersExpected"], 1),
        "lateOrderDaysSaved": round(-delta["lateOrderDays"], 1),
        "wasteAvoided": round(-delta["wasteValue"], 2),
        "feasibility": feasibility, "delta": delta, "summary": alt["summary"],
    }


def _bom_qty(snap, part):
    qs = [q for b in snap["baskets"].values() for p, q in b["bom"] if p == part]
    return max(qs) if qs else 1


def options_for_part(snap, base, part, runs, seed, stats=None, limit=3):
    """Shortage options for one part: chase the inbound that matters, or place an emergency order."""
    stats = stats or supplier_stats(snap)
    terms = snap.get("supplierTerms", {})
    prow = next((r for r in base["parts"] if r["part"] == part), None)
    if prow is None:
        return []
    pname = prow["name"]
    out = []
    as_of = sim.d2o(snap["asOf"])
    horizon = sim.d2o(snap["firstShortHorizon"]) if snap.get("firstShortHorizon") else as_of + 21
    first = sim.d2o(prow["firstShortP50"]) if prow.get("firstShortP50") else horizon
    # 1. chase/expedite the inbound lines for this part due soonest (in transit first)
    # lines already overdue arrive as soon as possible in every run anyway: nothing to expedite
    cands = [i for i in snap["inbound"] if i["part"] == part and as_of <= sim.d2o(i["due"]) <= max(first, as_of) + 14]
    cands.sort(key=lambda i: (i["kind"] != "shipment", i["due"]))
    for rec in cands[:limit]:
        st = stats.get(rec["supplier"], {})
        fee = float(terms.get(rec["supplier"], {}).get("expediteFee", 300))
        what = "shipment " + rec["ref"][:8] if rec["kind"] == "shipment" else "PO " + rec["ref"][:8]
        title = "Expedite " + what + " (" + format(int(rec["qty"]), ",") + " " + pname + ") from " + snap["suppliers"].get(rec["supplier"], rec["supplier"])
        short = "Expedite " + what + " from " + snap["suppliers"].get(rec["supplier"], rec["supplier"])
        detail = ("Due " + rec["due"] + "; this supplier is on time " + str(st.get("onTimePct", "?")) + "% of the time and "
                  + str(st.get("p80DaysLate", "?")) + " days late at the 80th percentile. Expedite fee $" + str(int(fee)) + ".")
        feas = 4 if rec["kind"] == "shipment" else 3
        out.append(evaluate(snap, base, {"expedite": [rec["id"]]}, runs, seed, fee, "expedite", title,
                            detail, feas, short))
    # 2. emergency order from the most reliable supplier that has delivered this part
    if prow.get("unitsShort", 0) > 0:
        sups = list((snap.get("partSuppliers") or {}).get(part, {}).keys()) or list(stats.keys())
        sups = [s for s in sups if s in stats]
        if sups:
            best = max(sups, key=lambda s: (stats[s]["onTimePct"], -stats[s]["p80DaysLate"]))
            t = terms.get(best, {"emergencyLeadDays": 4, "emergencyPremiumPct": 20})
            qty = max(50, int(math.ceil(prow["unitsShort"] / 50.0) * 50))
            earliest = as_of + int(t["emergencyLeadDays"]) + int(math.ceil(max(0.0, stats[best]["p80DaysLate"])))
            # arrive just before the shortage starts, not earlier: fresh stock that waits
            # in the warehouse only burns shelf life
            target = sim.d2o(prow["firstShortP10"]) - 1 if prow.get("firstShortP10") else earliest
            arrive = max(earliest, target)
            unit = float(snap["parts"][part].get("unitCost") or 0)
            premium = qty * unit * float(t["emergencyPremiumPct"]) / 100.0
            title = "Emergency order " + format(qty, ",") + " " + pname + " from " + stats[best]["name"]
            detail = ("Most reliable supplier of this part (" + str(stats[best]["onTimePct"]) + "% on time). Planned to arrive by "
                      + sim.o2d(arrive) + " (" + str(t["emergencyLeadDays"]) + " days lead + 80th-percentile slip). Cost shown is the "
                      + str(int(t["emergencyPremiumPct"])) + "% rush premium on $" + str(round(qty * unit)) + " of stock.")
            out.append(evaluate(snap, base, {"extraSupply": [{"part": part, "qty": qty, "arrive": sim.o2d(arrive), "supplier": best}]},
                                runs, seed, premium, "emergency-order", title, detail, 3,
                                "Emergency order " + format(qty, ",") + " " + pname))
    return out


def options_for_humidity(snap, base, runs, seed):
    """Move humidity-sensitive lots out of zones that will be damp, or dry the zone."""
    m = sim.Model(snap, base.get("scenario"))
    out = []
    zones = snap["zones"]
    # driest zone; among zones that never go over their limit, the one with the highest
    # draft factor, which keeps the coolest bay free for chocolate
    safest = min(zones, key=lambda z: (sum(m.stale.get(z, {}).values()), -zones[z]["draftFactor"]))
    for z in zones:
        hours = sum(m.stale.get(z, {}).values())
        if hours <= 0 or z == safest:
            continue
        lots = [l for l in snap["lots"] if l.get("zone") == z and snap["parts"].get(l["part"], {}).get("humiditySensitive")]
        if not lots:
            continue
        zname = zones[z]["name"]
        move_cost = MOVE_COST_PER_LOT * len(lots)
        out.append(evaluate(snap, base, {"moveZones": {z: safest}}, runs, seed, move_cost, "move-lots",
                            "Move " + str(len(lots)) + " humidity-sensitive lots from " + zname + " to " + zones[safest]["name"],
                            zname + " will be over its " + str(int(zones[z]["rhLimit"])) + "% RH limit for about " + str(hours)
                            + " hours before the end of January; each damp hour costs cookies and popcorn shelf life. Cost covers the "
                            + str(len(lots)) + " lots there now; new receipts are put away in the drier zone too.",
                            4, "Move sensitive lots out of " + zname))
        out.append(evaluate(snap, base, {"dehumidify": [z]}, runs, seed, DEHUMIDIFIER_COST, "dehumidify",
                            "Run a dehumidifier in " + zname,
                            "Halves how much outdoor humidity reaches " + zname + " (draft factor " + str(zones[z]["draftFactor"]) + " to "
                            + str(round(zones[z]["draftFactor"] / 2, 2)) + ")"
                            + (", which keeps it under its limit in every forecast hour, so it saves as much as moving the lots."
                               if INDOOR_MAX(zones[z]["draftFactor"] / 2) <= zones[z]["rhLimit"] else "."), 5,
                            "Dehumidifier in " + zname))
    return out


def options_for_waste(snap, base, runs, seed):
    return [evaluate(snap, base, {"minLifeDays": 14}, runs, seed, SHORT_DATE_AGREEMENT_COST, "short-date",
                     "Agree 14-day minimum shelf life with stores (instead of 21)",
                     "Lots between 14 and 21 days from expiry can still ship, so fewer are written off (whole warehouse). Needs each store's agreement.",
                     2, "Agree a 14-day minimum shelf life with stores")]


def rush_plan(snap, base=None, runs=60, seed=20261211, top=8):
    """The ranked list of actions for the dashboard and the Monday PDF."""
    if base is None or base["summary"]["runs"] != runs:
        base = sim.simulate(snap, None, runs=runs, seed=seed)
    stats = supplier_stats(snap)
    opts = []
    for prow in sorted(base["parts"], key=lambda r: -r["basketsShort"]):
        if prow["pShort"] >= 0.2 and prow["basketsShort"] >= 1:
            opts.extend(options_for_part(snap, base, prow["part"], runs, seed, stats, limit=2))
    opts.extend(options_for_humidity(snap, base, runs, seed))
    opts.extend(options_for_waste(snap, base, runs, seed))
    opts.sort(key=lambda o: -o["net"])
    return {"baseline": base["summary"], "options": opts[:top], "suppliers": sorted(stats.values(), key=lambda s: s["onTimePct"])}
