/// Settings shared by every Rush Ahead class.
Class RushAhead.Config
{

/// The contest snapshot is "as of Friday, December 11, 2026": that is Sam's today.
Parameter ASOF = "2026-12-11";

/// Last day of the snapshot's open orders and demand plan.
Parameter HORIZONEND = "2027-01-31";

Parameter WAREHOUSE = "LOC-WARE-001";

/// The contest dataset (sc-developer-contest-setup, MIT), pinned to one commit.
Parameter DATASETURL = "https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/90f15b90705043aab2cd79092db925acc3604a62/dataset/";

/// Production item SCO runs for Rush Ahead issues (Issue.processName).
Parameter PROCESSNAME = "RushAhead.WhatIfAdvisor";

Parameter ISSUESOURCE = "RushAhead";

/// Monte Carlo runs for the stored baseline; what-ifs from the page use WHATIFRUNS.
Parameter BASELINERUNS = 200;

Parameter WHATIFRUNS = 60;

ClassMethod AppDir() As %String
{
    quit $get(^RushAhead("appDir"), ##class(%File).NormalizeDirectory($system.Util.ManagerDirectory()_"rushahead"))
}

ClassMethod PythonDir() As %String
{
    quit ##class(%File).NormalizeDirectory(..AppDir()_"python")
}

ClassMethod AsOf() As %String
{
    quit $get(^RushAhead("asOf"), ..#ASOF)
}

ClassMethod SetAsOf(day As %String)
{
    set ^RushAhead("asOf") = day
}

ClassMethod DatasetUrl() As %String
{
    quit ..#DATASETURL
}

ClassMethod Warehouse() As %String
{
    quit ..#WAREHOUSE
}

ClassMethod WhatIfRuns() As %Integer
{
    quit ..#WHATIFRUNS
}

ClassMethod HorizonEnd() As %String
{
    quit ..#HORIZONEND
}

}
