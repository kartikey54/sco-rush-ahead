/// Hourly outdoor humidity at the warehouse: the live Open-Meteo forecast where it
/// reaches, the recorded winter (own dataset) for the rest of the horizon.
Class RushAhead.Data.WeatherHour Extends %Persistent
{

Property HourStart As %TimeStamp [ Required ];

Property OutdoorRhPct As %Numeric(SCALE = 1);

/// open-meteo or recorded
Property Source As %String;

Index HourIdx On HourStart [ Unique ];

}
