/// Cube over the projected shortage and write-off of every part (current baseline run).
Class RushAhead.Cube.PartRisk Extends %DeepSee.CubeDefinition [ DependsOn = RushAhead.Data.PartRisk ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="RAPartRisk" displayName="Rush Ahead: parts" sourceClass="RushAhead.Data.PartRisk" countMeasureName="%COUNT" defaultListing="Parts">
  <dimension name="part" displayName="Part" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Part" sourceProperty="PartName"/>
    </hierarchy>
  </dimension>
  <dimension name="risk" displayName="Shortage risk" hasAll="false">
    <hierarchy name="H1">
      <level name="band" displayName="Risk band" sourceProperty="RiskBand"/>
    </hierarchy>
  </dimension>
  <measure name="pShort" displayName="Chance of stockout" sourceProperty="PShort" aggregate="MAX" type="number" scale="3"/>
  <measure name="basketsShort" displayName="Baskets short" sourceProperty="BasketsShort" aggregate="SUM" type="number" scale="0"/>
  <measure name="unitsShort" displayName="Units short" sourceProperty="UnitsShort" aggregate="SUM" type="number" scale="0"/>
  <measure name="wasteValue" displayName="Projected write-off $" sourceProperty="WasteValue" aggregate="SUM" type="number" scale="0"/>
  <measure name="unshippableNow" displayName="Too short-dated today" sourceProperty="UnshippableNow" aggregate="SUM" type="number" scale="0"/>
  <measure name="onHand" displayName="On hand" sourceProperty="OnHand" aggregate="SUM" type="number" scale="0"/>
  <listing name="Parts" fieldList="PartId,PartName,PShort,FirstShortP50,BasketsShort,WasteValue"/>
</cube>
}

}
