/// SCO production service: every 6 hours pulls the humidity forecast for the warehouse
/// (Open-Meteo), re-runs the baseline simulation on the current SC_Data, rebuilds the
/// Rush Ahead cubes and raises or updates the predicted-problem issues.
Class RushAhead.Interop.RefreshService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// Pull the live forecast (1) or use only the recorded winter (0, offline).
Property LiveWeather As %Boolean [ InitialExpression = 1 ];

Parameter SETTINGS = "LiveWeather:Basic";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set sc = $$$OK
    try {
        // the adapter also fires when the production starts: skip if the last refresh is recent
        set r = ##class(RushAhead.Sim.Engine).Refresh(..LiveWeather, 1800)
        $$$LOGINFO("Rush Ahead refresh: "_$extract(r.%ToJSON(), 1, 1000))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

}
