import Toybox.Lang;
import Toybox.Test;
import Toybox.Application;
import Toybox.Application.Storage;

(:test)
function testStoredBusDataUpgradeValidation(logger as Logger) as Boolean {
    var favourites = [{"stopId" => 52927, "displayName" => "Willesden Ave"},
                      {"stopId" => 53185, "displayName" => ""}] as Array<Dictionary>;
    Test.assertMessage(StoredBusData.validStop(favourites[0]), "published stop shape");
    Test.assertMessage(StoredBusData.validStop(favourites[1]), "blank favourite name");
    Test.assertMessage(!StoredBusData.validStop({"stopId" => "52927", "displayName" => "Stop"}),
        "reject string id");
    Test.assertMessage(StoredBusData.validStop({"stopId" => 52927, "displayName" => null}),
        "optional name is valid");
    Test.assertMessage(!StoredBusData.validStop(null), "reject missing stop");
    Test.assertMessage(StoredBusData.validLastStop({"stopIndex" => 1}, favourites),
        "published legacy index");
    Test.assertMessage(StoredBusData.validLastStop({"stopId" => 53185}, favourites),
        "new id");
    Test.assertMessage(!StoredBusData.validLastStop({"stopIndex" => 2}, favourites),
        "out of range legacy index");
    Test.assertMessage(!StoredBusData.validLastStop({"stopId" => "53185"}, favourites),
        "invalid id");
    Test.assertMessage(!StoredBusData.validLastStop({"stopId" => 53185,
        "resetTime" => "later"}, favourites), "invalid expiry");
    Test.assertMessage(!StoredBusData.validLastStop(["stopIndex", 0], favourites),
        "invalid dictionary");
    Test.assertMessage(StoredBusData.validDeparture({
        "ValidUntil" => "2026-11-15T19:31:20+13:00",
        "MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "VehicleAtStop" => false, "PublishedLineName" => "8",
            "DestinationName" => "Lyttelton"}]
    }), "published departures");
    Test.assertMessage(!StoredBusData.validDeparture({
        "ValidUntil" => "2026-11-15T19:31:20+13:00",
        "MonitoredStopVisit" => [[1, 2, 3]]
    }), "reject old or malformed visits");
    Test.assertMessage(!StoredBusData.validDeparture({"ValidUntil" => 42}),
        "reject invalid expiry shape");
    var oneVisit = [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
        "VehicleAtStop" => false, "PublishedLineName" => "8",
        "DestinationName" => "Lyttelton"}] as Array;
    Test.assertMessage(!StoredBusData.validDeparture({"ValidUntil" => "soon",
        "MonitoredStopVisit" => oneVisit}), "reject unparsable expiry");
    Test.assertMessage(!StoredBusData.validDeparture({"ValidUntil" => "2026-13-15T19:31:20+13:00",
        "MonitoredStopVisit" => oneVisit}), "reject impossible expiry date");
    Test.assertMessage(StoredBusData.validDeparture({"ValidUntil" => "2026-11-15T19:31:20.5Z",
        "MonitoredStopVisit" => oneVisit}), "accept fractional expiry");
    return true;
}

(:test, :nearby)
function testStoredNearbyResultValidation(logger as Logger) as Boolean {
    Test.assertMessage(StoredBusData.validNearbyResult({
        "at" => 1234, "stops" => [[52927, "Willesden Ave", 120]]
    }), "current nearby result");
    Test.assertMessage(!StoredBusData.validNearbyResult({
        "at" => 1234, "stops" => [[52927, "Willesden Ave"]]
    }), "reject obsolete nearby row");
    Test.assertMessage(!StoredBusData.validNearbyResult({
        "at" => "1234", "stops" => []
    }), "reject invalid nearby timestamp");
    return true;
}

(:test)
function testStoredLongIntegersAreAccepted(logger as Logger) as Boolean {
    var favourites = [{"stopId" => 52927, "displayName" => "A"},
                      {"stopId" => 53185, "displayName" => "B"}] as Array<Dictionary>;
    Test.assertMessage(StoredBusData.validLastStop({"stopId" => 53185l,
        "resetTime" => 1900000000l}, favourites), "Long id");
    Test.assertMessage(StoredBusData.validLastStop({"stopIndex" => 1l}, favourites),
        "Long legacy index");
    Test.assertMessage(!StoredBusData.validLastStop({"stopIndex" => 2l}, favourites),
        "Long index out of range");
    Test.assertMessage(!StoredBusData.validLastStop({"stopId" => 4294967296l + 53185l},
        favourites), "a huge Long must not wrap into range");
    Test.assertMessage(!StoredBusData.validLastStop({"stopId" => 999l}, favourites),
        "Long id below range");
    Test.assertMessage(StoredBusData.storedInRange(1000, 1000, 99999), "Number in range");
    Test.assertMessage(!StoredBusData.storedInRange("1000", 1000, 99999), "String rejected");
    Test.assertMessage(!StoredBusData.storedInRange(null, 1000, 99999), "null rejected");
    return true;
}

(:test, :nearby)
function testStoredNearbyResultAcceptsLongTimestamp(logger as Logger) as Boolean {
    Test.assertMessage(StoredBusData.validNearbyResult({
        "at" => 1234l, "stops" => [[52927, "Willesden Ave", 120]]
    }), "Long timestamp");
    Test.assertMessage(!StoredBusData.validNearbyResult({
        "at" => 1.5, "stops" => []
    }), "Float timestamp still rejected");
    return true;
}

(:test, :nearby)
function testStoredNearbyRowsAcceptLongAndRejectHugeValues(logger as Logger) as Boolean {
    Test.assertMessage(StoredBusData.validNearbyResult({
        "at" => 1234, "stops" => [[52927l, "Willesden Ave", 120l]]
    }), "Long stop id and distance");
    Test.assertMessage(!StoredBusData.validNearbyResult({
        "at" => 1234, "stops" => [[52927l + 4294967296l, "Willesden Ave", 120]]
    }), "a huge Long stop id must not wrap into range");
    Test.assertMessage(!StoredBusData.validNearbyResult({
        "at" => 1234, "stops" => [[52927, "Willesden Ave", -1l]]
    }), "negative Long distance");
    Test.assertMessage(!StoredBusData.validNearbyResult({
        "at" => 4294967296l + 5l, "stops" => []
    }), "a huge Long timestamp");
    var previous = Storage.getValue("nearby:last");
    try {
        Storage.setValue("nearby:last", {"at" => 1234l,
            "stops" => [[52927l, "Willesden Ave", 120l]]} as PropertyValueType);
        var stop = ChristchurchBusDataCache.getNearbyStop(null);
        Test.assertMessage(stop != null, "the glance still finds the stop");
        Test.assertMessage((stop as Dictionary)["stopId"] instanceof Number, "stop id is a Number");
        Test.assertEqualMessage(52927, (stop as Dictionary)["stopId"], "stop id kept");
        Test.assertMessage(ChristchurchBusDataCache.getNearbyStop(52927) != null,
            "a Number stop id matches a stored Long row");
    } finally {
        if (previous == null) {
            Storage.deleteValue("nearby:last");
        } else {
            Storage.setValue("nearby:last", previous as PropertyValueType);
        }
    }
    return true;
}

(:test)
function testHugeStoredResetTimeIsRejected(logger as Logger) as Boolean {
    var favourites = [{"stopId" => 52927, "displayName" => "A"}] as Array<Dictionary>;
    Test.assertMessage(StoredBusData.validLastStop({"stopId" => 52927,
        "resetTime" => 1900000000l}, favourites), "a Long epoch time in range");
    Test.assertMessage(!StoredBusData.validLastStop({"stopId" => 52927,
        "resetTime" => 4294967296l + 1900000000l}, favourites),
        "a Long outside the Number range is corrupt, not narrowed");
    return true;
}
