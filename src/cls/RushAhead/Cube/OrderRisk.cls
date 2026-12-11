/// Cube over the projected risk of every open store order (current baseline run).
Class RushAhead.Cube.OrderRisk Extends %DeepSee.CubeDefinition [ DependsOn = RushAhead.Data.OrderRisk ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="RAOrderRisk" displayName="Rush Ahead: store orders at risk" sourceClass="RushAhead.Data.OrderRisk" countMeasureName="%COUNT" defaultListing="Orders">
  <dimension name="risk" displayName="Risk" hasAll="false">
    <hierarchy name="H1">
      <level name="band" displayName="Risk band" sourceProperty="RiskBand"/>
    </hierarchy>
  </dimension>
  <dimension name="store" displayName="Store" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Store" sourceProperty="StoreName"/>
    </hierarchy>
  </dimension>
  <dimension name="blockedBy" displayName="Blocking part" hasAll="false">
    <hierarchy name="H1">
      <level name="part" displayName="Blocking part" sourceProperty="BlockedByName"/>
    </hierarchy>
  </dimension>
  <dimension name="due" displayName="Due week" hasAll="false">
    <hierarchy name="H1">
      <level name="week" displayName="Due week" sourceProperty="DueWeek"/>
    </hierarchy>
  </dimension>
  <measure name="orderValue" displayName="Order value" sourceProperty="OrderValue" aggregate="SUM" type="number" scale="2"/>
  <measure name="valueAtRisk" displayName="Value at risk" sourceExpression="%source.OrderValue*%source.PLate" aggregate="SUM" type="number" scale="2"/>
  <measure name="pLate" displayName="Chance late" sourceProperty="PLate" aggregate="AVG" type="number" scale="3"/>
  <measure name="daysLate" displayName="Expected days late" sourceProperty="ExpDaysLate" aggregate="SUM" type="number" scale="1"/>
  <listing name="Orders" fieldList="OrderId,StoreName,DueDate,OrderValue,PLate,ExpDaysLate,BlockedByName"/>
</cube>
}

}
