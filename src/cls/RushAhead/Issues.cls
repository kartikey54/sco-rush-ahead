/// Raises SCO issues for what the simulation says is coming, BEFORE it happens:
///   Predicted stockout   one per part that runs short in at least half of the runs
///   Predicted write-off  the lots projected to lose the most value that can still be saved
///   Damp spell ahead     one per zone the humidity forecast puts over its limit, if it holds sensitive goods
/// Every issue names RushAhead.WhatIfAdvisor as its process, so SCO's own issue analysis
/// (SC_MasterTask, every minute) runs the advisor, which writes priced options back as
/// SCO action scenarios. Idempotent: uid per subject; a closed issue is left closed.
Class RushAhead.Issues
{

ClassMethod Raise() As %DynamicArray
{
    set out = []
    set asOf = ##class(RushAhead.Config).AsOf()
    set runId = $get(^RushAhead("baseline"))
    quit:runId="" out

    // 1. predicted stockouts
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT PartId, PartName, PShort, FirstShortP50, BasketsShort, UnitsShort FROM RushAhead_Data.PartRisk WHERE PShort >= 0.5 ORDER BY BasketsShort DESC")
    while rs.%Next() {
        set pct = $fnumber(rs.PShort * 100, "", 0)
        set desc = "Predicted stockout: "_rs.PartName_" short from "_rs.FirstShortP50_" ("_pct_"% of 200 runs), "_$fnumber(rs.BasketsShort, "", 0)_" baskets hit"
        set sev = $select(rs.BasketsShort >= 500: 1, rs.BasketsShort >= 50: 2, 1: 3)
        set data = {"part": (rs.PartId), "pShort": (+rs.PShort), "firstShort": (rs.FirstShortP50), "basketsShort": (+rs.BasketsShort), "unitsShort": (+rs.UnitsShort), "runId": (+runId)}
        do out.%Push(..Upsert("RA-SHORT-"_rs.PartId, "Predicted stockout", desc, "Product", rs.PartId, rs.PartId, sev, 1, data))
    }

    // 2. predicted write-offs that can still be prevented (not already too short-dated today)
    set res = ##class(RushAhead.Data.Run).%OpenId(runId)
    if $isobject(res) {
        set json = ""
        do res.ResultJson.Rewind()
        while 'res.ResultJson.AtEnd { set json = json_res.ResultJson.Read(32000) }
        set result = {}.%FromJSON(json)
        set minDays = 21, n = 0
        set it = result.lots.%GetIterator()
        while it.%GetNext(, .lot) && (n < 3) {
            continue:lot.expiry=""
            set daysLeft = $zdateh(lot.expiry, 3) - $zdateh(asOf, 3)
            continue:daysLeft<minDays
            continue:lot.wasteValue<2000
            set n = n + 1
            set partId = lot.part, pname = lot.part
            &sql(SELECT name INTO :pname FROM SC_Data.Product WHERE uid = :partId)
            set:SQLCODE'=0 pname = partId
            set desc = "Predicted write-off: lot "_lot.lot_" ("_pname_", exp "_lot.expiry_"), "_$fnumber(lot.wasteUnits, "", 0)_" units, $"_$fnumber(lot.wasteValue, ",", 0)
            set data = {"lot": (lot.lot), "inventoryId": (lot.id), "part": (lot.part), "zone": (lot.zone), "expiry": (lot.expiry), "wasteUnits": (lot.wasteUnits), "wasteValue": (lot.wasteValue)}
            do out.%Push(..Upsert("RA-WASTE-"_lot.lot, "Predicted write-off", desc, "ProductInventory", lot.id, lot.part, $select(lot.wasteValue >= 10000: 2, 1: 3), 2, data))
        }
    }

    // 3. damp spells ahead, per zone holding humidity-sensitive lots
    set zones = ##class(%SQL.Statement).%ExecDirect(, "SELECT ZoneId, Name, DraftFactor, RhLimitPct FROM RushAhead_Data.Zone")
    while zones.%Next() {
        // indoor RH = 38 + draft x (outdoor - 38) > limit  <=>  outdoor > 38 + (limit - 38) / draft
        continue:zones.DraftFactor<=0
        set threshold = 38 + ((zones.RhLimitPct - 38) / zones.DraftFactor)
        set hours = 0, first = ""
        set w = ##class(%SQL.Statement).%ExecDirect(, "SELECT HourStart FROM RushAhead_Data.WeatherHour WHERE OutdoorRhPct > ? ORDER BY HourStart", threshold)
        while w.%Next() { set hours = hours + 1 set:first="" first = $extract(w.HourStart, 1, 16) }
        continue:hours=0
        set c = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM RushAhead_Data.LotZone lz, SC_Data.ProductInventory pi, RushAhead_Data.PartProfile pp WHERE pi.uid = lz.InventoryId AND pp.PartId = pi.productId AND lz.ZoneId = ? AND pp.HumiditySensitive = 1 AND pi.quantity > 0", zones.ZoneId)
        set lots = $select(c.%Next(): +c.n, 1: 0)
        continue:lots=0
        set desc = "Damp spell ahead: "_zones.Name_" over "_(+zones.RhLimitPct)_"% RH for "_hours_" h, first "_first_"; "_lots_" sensitive lots"
        set data = {"zone": (zones.ZoneId), "hoursOver": (hours), "firstHour": (first), "outdoorThreshold": ($fnumber(threshold, "", 1)), "sensitiveLots": (lots)}
        do out.%Push(..Upsert("RA-DAMP-"_zones.ZoneId, "Damp spell ahead", desc, "Location", ##class(RushAhead.Config).#WAREHOUSE, zones.ZoneId, $select(hours >= 48: 2, 1: 3), 1, data))
    }
    quit out
}

/// Create or update one issue. A closed issue stays closed (Sam already dealt with it).
ClassMethod Upsert(uid As %String, category As %String, desc As %String, objType As %String, objId As %String, trigger As %String, severity As %Integer, urgency As %Integer, data As %DynamicObject) As %DynamicObject
{
    set id = ""
    &sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
    set issue = $select(SQLCODE=0: ##class(SC.Data.Issue).%OpenId(id), 1: "")
    set new = '$isobject(issue)
    if 'new && (issue.status = "closed") {
        quit {"uid": (uid), "action": "left closed"}
    }
    if new {
        set issue = ##class(SC.Data.Issue).%New()
        set issue.uid = uid
        set issue.status = "open"
        set issue.triggerType = "externalEvent"
        set issue.source = ##class(RushAhead.Config).#ISSUESOURCE
        set issue.issueCategory = category
        set issue.processName = ##class(RushAhead.Config).#PROCESSNAME
    }
    set issue.description = $extract(desc, 1, 128)
    set issue.severity = severity
    set issue.urgency = urgency
    set issue.impactedObjectType = objType
    set issue.impactedObjectId = objId
    set issue.triggerObjectId = $extract(trigger, 1, 64)
    set issue.issueRegion = ##class(RushAhead.Config).#WAREHOUSE
    set issue.issueData = $extract(data.%ToJSON(), 1, 512)
    set sc = issue.%Save()
    quit {"uid": (uid), "action": ($select(new: "created", 1: "updated")), "saved": ($select(sc: 1, 1: $system.Status.GetErrorText(sc))), "description": (issue.description)}
}

/// Queue a new SCO issue analysis for the issue: a new IssueAnalysis row in status "created"
/// with the advisor as its process. SCO's "Queue Issue Analysis" service picks it up and its
/// "Run Issue Analysis" router sends it to RushAhead.WhatIfAdvisor, exactly as for the
/// analyses SCO's master task starts by itself. (SCO's RunIssueAnalysis API needs more
/// privileges than the unauthenticated demo role has, so the row is created directly.)
ClassMethod Analyze(uid As %String) As %DynamicObject
{
    set issueId = "", status = ""
    &sql(SELECT ID, status INTO :issueId, :status FROM SC_Data.Issue WHERE uid = :uid)
    quit:SQLCODE'=0 {"uid": (uid), "error": "no such issue"}
    quit:status="closed" {"uid": (uid), "error": "issue is closed; SCO does not analyse closed issues"}
    set seq = 0
    &sql(SELECT MAX(runSequence) INTO :seq FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = :issueId)
    set a = ##class(SC.Core.Data.Internal.IssueAnalysis).%New()
    set a.issueId = issueId
    set a.runSequence = +$get(seq) + 1
    set a.processName = ##class(RushAhead.Config).#PROCESSNAME
    set a.status = "created"
    set sc = a.%Save()
    quit {"uid": (uid), "analysisId": (a.%Id()), "queued": ($select(sc: 1, 1: $system.Status.GetErrorText(sc)))}
}

/// Rush Ahead issues with the latest SCO analysis and its action scenarios.
ClassMethod List(includeClosed As %Boolean = 0) As %DynamicArray
{
    set out = []
    set sql = "SELECT ID, uid, issueCategory, description, severity, urgency, status, impactedObjectType, impactedObjectId, triggerObjectId, issueData, recordCreatedTime FROM SC_Data.Issue WHERE source = ?"_$select(includeClosed: "", 1: " AND status <> 'closed'")_" ORDER BY severity, uid"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, ##class(RushAhead.Config).#ISSUESOURCE)
    while rs.%Next() {
        set i = {"uid": (rs.uid), "category": (rs.issueCategory), "description": (rs.description), "severity": (+rs.severity),
                 "urgency": (+rs.urgency), "status": (rs.status), "impactedType": (rs.impactedObjectType), "impactedId": (rs.impactedObjectId),
                 "trigger": (rs.triggerObjectId), "created": (rs.recordCreatedTime)}
        try { set i.data = {}.%FromJSON(rs.issueData) } catch { set i.data = {} }
        set i.analysis = ..LatestAnalysis(rs.ID)
        do out.%Push(i)
    }
    quit out
}

ClassMethod LatestAnalysis(issueId As %Integer) As %DynamicObject
{
    set aid = ""
    &sql(SELECT TOP 1 ID INTO :aid FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = :issueId ORDER BY ID DESC)
    quit:SQLCODE'=0 ""
    set a = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(aid)
    quit:'$isobject(a) ""
    set o = {"id": (aid), "status": (a.status), "statusMessage": (a.statusMessage), "recommendation": (a.recommendation),
             "rootCause": (a.rootCauseAnalysis), "impact": (a.impactAnalysis), "processName": (a.processName), "scenarios": []}
    for k = 1:1:a.scenarios.Count() {
        set s = a.scenarios.GetAt(k)
        continue:'$isobject(s)
        do o.scenarios.%Push({"option": (s.optionNumber), "name": (s.optionName), "description": (s.description),
            "costImpact": (+s.costImpact), "timeImpact": (+s.timeImpact), "feasibility": (+s.feasibility),
            "recommended": (''s.recommended), "data": (s.supportingData)})
    }
    quit o
}

}
