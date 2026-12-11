/// Business KPIs registered with SCO's KPI service (the same JSON that
/// POST /api/SC/scbi/v1/kpi/definitions accepts). Values: GET /api/SC/scbi/v1/kpi/values/{name}.
Class RushAhead.Setup.KPIs
{

XData Definitions [ MimeType = application/json ]
{
[
  {
    "name": "RAOrdersAtRiskPct",
    "label": "Store orders at risk (projected)",
    "description": "Share of open store orders that miss their ship date in at least half of the simulated runs",
    "type": "Customer service",
    "baseObject": "SalesOrder",
    "status": "active",
    "watchingThreshold": 10,
    "warningThreshold": 20,
    "deepseeKpiSpec": {
      "cube": "RAOrderRisk",
      "kpiMeasure": "%COUNT",
      "valueType": "percentage",
      "baseConditions": [],
      "kpiConditions": ["[risk].[H1].[band].&[High]"],
      "kpiDimensions": [
        {"name": "store", "label": "Store", "cubeDimension": "[store].[H1].[name]"},
        {"name": "part", "label": "Blocking part", "cubeDimension": "[blockedBy].[H1].[part]"}
      ]
    }
  },
  {
    "name": "RAValueAtRisk",
    "label": "Order value at risk (projected, USD)",
    "description": "Sum over open store orders of order value x chance the order ships late",
    "type": "Customer service",
    "baseObject": "SalesOrder",
    "status": "active",
    "deepseeKpiSpec": {
      "cube": "RAOrderRisk",
      "kpiMeasure": "valueAtRisk",
      "valueType": "raw",
      "kpiConditions": [],
      "kpiDimensions": [{"name": "store", "label": "Store", "cubeDimension": "[store].[H1].[name]"}]
    }
  },
  {
    "name": "RAProjectedWriteOff",
    "label": "Projected write-off to Jan 31 (USD)",
    "description": "Stock value that will be too short-dated to ship before it is used, if nothing changes",
    "type": "Inventory",
    "baseObject": "ProductInventory",
    "status": "active",
    "deepseeKpiSpec": {
      "cube": "RAPartRisk",
      "kpiMeasure": "wasteValue",
      "valueType": "raw",
      "kpiConditions": [],
      "kpiDimensions": [{"name": "item", "label": "Item", "cubeDimension": "[part].[H1].[name]"}]
    }
  },
  {
    "name": "RAPartsAtRisk",
    "label": "Parts likely to run short",
    "description": "Parts that run short before Jan 31 in at least half of the simulated runs",
    "type": "Inventory",
    "baseObject": "Product",
    "status": "active",
    "watchingThreshold": 1,
    "warningThreshold": 3,
    "deepseeKpiSpec": {
      "cube": "RAPartRisk",
      "kpiMeasure": "%COUNT",
      "valueType": "raw",
      "kpiConditions": ["[risk].[H1].[band].&[High]"],
      "kpiDimensions": [{"name": "item", "label": "Item", "cubeDimension": "[part].[H1].[name]"}]
    }
  }
]
}

/// Create or replace every definition. Returns a JSON summary.
ClassMethod Install() As %DynamicArray
{
    set out = []
    set defs = ##class(%DynamicArray).%FromJSON(##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Definitions").Data)
    set impl = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
    set iter = defs.%GetIterator()
    while iter.%GetNext(.i, .def) {
        set r = {"name": (def.name)}
        try {
            if ..Exists(def.name) {
                do impl.UpdateKpiDefinition(def.name, def)
                set r.action = "updated"
            } else {
                do impl.CreateKpiDefinition(def)
                set r.action = "created"
            }
            set r.ok = ..Exists(def.name)
        } catch ex {
            set r.ok = 0, r.error = ex.DisplayString()
        }
        do out.%Push(r)
    }
    quit out
}

ClassMethod Exists(name As %String) As %Boolean
{
    &sql(SELECT ID INTO :id FROM SC_Core_Analytics_KPI.KpiDefinition WHERE name = :name)
    quit SQLCODE = 0
}

}
