/// IRIS BI pivots and the "Monday briefing" dashboard for Rush Ahead (folder "Rush Ahead").
/// The pivots are in manual (MDX) mode: the query is in userMDX, which the dashboard viewer,
/// the Analyzer and DeepSee Web (through MDX2JSON) all run. The dashboard uses the 10 x 10
/// snap grid so the widgets take their homeRowL/homeColL/colSpanL/rowSpanL places.
/// Open it in the Management Portal: Analytics > User Portal > Rush Ahead > Monday briefing,
/// or print it to PDF: GET /rushahead/api/report.pdf (RushAhead.BI.PDFReport).
Class RushAhead.BI.Library Extends %DeepSee.UserLibrary.Container
{

XData Contents [ XMLNamespace = "http://www.intersystems.com/deepsee/library" ]
{
<items>
<pivot xmlns="http://www.intersystems.com/deepsee/library" name="Orders at risk by store" folderName="Rush Ahead" title="Store orders at risk, by store" description="Open store orders by projected risk band" shared="true" public="true" cubeName="RAOrderRisk" manualMode="true" userMDX="SELECT {[Measures].[%COUNT],[Measures].[valueAtRisk],[Measures].[daysLate]} ON 0, NON EMPTY ORDER([store].[H1].[name].Members,[Measures].[valueAtRisk],BDESC) ON 1 FROM [RAOrderRisk] %FILTER [risk].[H1].[band].&amp;[High]" mdx="SELECT {[Measures].[%COUNT],[Measures].[valueAtRisk],[Measures].[daysLate]} ON 0, NON EMPTY ORDER([store].[H1].[name].Members,[Measures].[valueAtRisk],BDESC) ON 1 FROM [RAOrderRisk] %FILTER [risk].[H1].[band].&amp;[High]">
</pivot>
<pivot xmlns="http://www.intersystems.com/deepsee/library" name="What blocks the orders" folderName="Rush Ahead" title="What stops orders from shipping" description="Orders at risk by the part that blocks them" shared="true" public="true" cubeName="RAOrderRisk" manualMode="true" userMDX="SELECT {[Measures].[%COUNT],[Measures].[valueAtRisk]} ON 0, NON EMPTY ORDER([blockedBy].[H1].[part].Members,[Measures].[%COUNT],BDESC) ON 1 FROM [RAOrderRisk] %FILTER [risk].[H1].[band].&amp;[High]" mdx="SELECT {[Measures].[%COUNT],[Measures].[valueAtRisk]} ON 0, NON EMPTY ORDER([blockedBy].[H1].[part].Members,[Measures].[%COUNT],BDESC) ON 1 FROM [RAOrderRisk] %FILTER [risk].[H1].[band].&amp;[High]">
</pivot>
<pivot xmlns="http://www.intersystems.com/deepsee/library" name="Orders at risk by week" folderName="Rush Ahead" title="When the late orders are due" description="Open store orders at risk by due week" shared="true" public="true" cubeName="RAOrderRisk" manualMode="true" userMDX="SELECT {[Measures].[%COUNT],[Measures].[valueAtRisk]} ON 0, NON EMPTY [due].[H1].[week].Members ON 1 FROM [RAOrderRisk] %FILTER [risk].[H1].[band].&amp;[High]" mdx="SELECT {[Measures].[%COUNT],[Measures].[valueAtRisk]} ON 0, NON EMPTY [due].[H1].[week].Members ON 1 FROM [RAOrderRisk] %FILTER [risk].[H1].[band].&amp;[High]">
</pivot>
<pivot xmlns="http://www.intersystems.com/deepsee/library" name="Parts short" folderName="Rush Ahead" title="Parts that run short" description="Projected shortage per part" shared="true" public="true" cubeName="RAPartRisk" manualMode="true" userMDX="SELECT {[Measures].[basketsShort],[Measures].[unitsShort],[Measures].[pShort]} ON 0, NON EMPTY ORDER(FILTER([part].[H1].[name].Members,[Measures].[basketsShort]&gt;0),[Measures].[basketsShort],BDESC) ON 1 FROM [RAPartRisk]" mdx="SELECT {[Measures].[basketsShort],[Measures].[unitsShort],[Measures].[pShort]} ON 0, NON EMPTY ORDER(FILTER([part].[H1].[name].Members,[Measures].[basketsShort]&gt;0),[Measures].[basketsShort],BDESC) ON 1 FROM [RAPartRisk]">
</pivot>
<pivot xmlns="http://www.intersystems.com/deepsee/library" name="Projected write-off" folderName="Rush Ahead" title="Stock that will be written off" description="Projected write-off per part to the end of January" shared="true" public="true" cubeName="RAPartRisk" manualMode="true" userMDX="SELECT {[Measures].[wasteValue],[Measures].[unshippableNow],[Measures].[onHand]} ON 0, NON EMPTY TOPCOUNT([part].[H1].[name].Members,10,[Measures].[wasteValue]) ON 1 FROM [RAPartRisk]" mdx="SELECT {[Measures].[wasteValue],[Measures].[unshippableNow],[Measures].[onHand]} ON 0, NON EMPTY TOPCOUNT([part].[H1].[name].Members,10,[Measures].[wasteValue]) ON 1 FROM [RAPartRisk]">
</pivot>
<dashboard xmlns="http://www.intersystems.com/deepsee/library" name="Monday briefing" folderName="Rush Ahead" title="Rush Ahead: Monday briefing" description="What breaks between now and January 31 if nothing changes" shared="true" public="true" snapTo="true" snapGrid="true" gridRows="10" gridCols="10" worklistCount="0">
  <widget name="ordersByStore" type="pivot" subtype="pivot" title="Store orders at risk, by store" dataSource="Rush Ahead/Orders at risk by store.pivot" homeRowL="0" homeColL="0" colSpanL="5" rowSpanL="5"></widget>
  <widget name="blockers" type="pivot" subtype="barChart" title="What stops orders from shipping" dataSource="Rush Ahead/What blocks the orders.pivot" homeRowL="0" homeColL="5" colSpanL="5" rowSpanL="5"></widget>
  <widget name="byWeek" type="pivot" subtype="columnChart" title="When the late orders are due" dataSource="Rush Ahead/Orders at risk by week.pivot" homeRowL="5" homeColL="0" colSpanL="4" rowSpanL="5"></widget>
  <widget name="partsShort" type="pivot" subtype="pivot" title="Parts that run short" dataSource="Rush Ahead/Parts short.pivot" homeRowL="5" homeColL="4" colSpanL="3" rowSpanL="5"></widget>
  <widget name="writeOff" type="pivot" subtype="barChart" title="Stock that will be written off" dataSource="Rush Ahead/Projected write-off.pivot" homeRowL="5" homeColL="7" colSpanL="3" rowSpanL="5"></widget>
</dashboard>
</items>
}

}
