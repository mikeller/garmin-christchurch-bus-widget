import Toybox.Lang;
import Toybox.Test;
import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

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

    // A stored record is parsed once. validDeparture() and the reads that
    // follow it (the cache read and the read while a wait runs) used to parse
    // ValidUntil twice: once to validate it and again for the expiry. The
    // validation now returns the expiry. Here every combination of a ValidUntil
    // and a body is held to that two-parse logic, kept below as the reference.
    // It is inline, not a class or functions of its own, because each of
    // those is one more member of the test build's globals, which are at the
    // compiler's limit of 253.
    var good = {"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
        "VehicleAtStop" => false, "PublishedLineName" => "8", "DestinationName" => "Lyttelton"};
    // An hour ahead, so that some records are not expired. 2099 is past the
    // end of a 32-bit Moment, which these devices treat as long gone.
    var now = Time.now();
    var ahead = Gregorian.utcInfo(now.add(new Time.Duration(3600)), Time.FORMAT_SHORT);
    var fresh = Lang.format("$1$-$2$-$3$T$4$:$5$:$6$", [ahead.year.format("%04d"),
        (ahead.month as Number).format("%02d"), ahead.day.format("%02d"),
        ahead.hour.format("%02d"), ahead.min.format("%02d"), ahead.sec.format("%02d")]);
    var expiries = [fresh + "Z", fresh + ".5Z", fresh + "+00:00", "2037-06-30T12:00:00+12:00",
        "2099-01-01T00:00:00+13:00", "2020-01-01T00:00:00Z",
        "2026-11-15T19:31:20.5Z", "2026-11-15T19:31:20.250+13:00", "2024-02-29T23:59:59+14:00",
        "2096-02-29T12:00:00Z", "2023-02-29T00:00:00Z", "1970-01-01T00:00:00Z",
        "1969-12-31T23:59:59Z", "2105-12-31T23:59:59Z", "2106-01-01T00:00:00Z",
        "-001-11-15T19:31:20Z", "-0001-11-15T19:31:20Z", "", "soon", "2026-13-15T19:31:20+13:00",
        "2026-11-15T19:31:20", "2026-11-15T19:31:20+13", "2026-11-15T19:31:20.Z",
        "2026-11-15T19:31:20+25:00", "2026-11-15T19:31:20-05:30", "\u00e92026-11-15T19:31:20Z",
        "2026-11-15 19:31:20Z", "2026-11-15T24:00:00Z", "2026-11-15T19:31:60Z",
        "2099-01-01T00:00:00Zjunk", 42, 42l, 4294967296l + 1999l, 1.5, true, null, [] as Array,
        {} as Dictionary, ["2099-01-01T00:00:00Z"] as Array] as Array<Object?>;
    var bodies = [{"MonitoredStopVisit" => [] as Array},
        {"MonitoredStopVisit" => [good] as Array},
        {"MonitoredStopVisit" => [good, good] as Array},
        {"MonitoredStopVisit" => [{"VehicleAtStop" => false, "PublishedLineName" => "8",
            "DestinationName" => "Lyttelton"}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "PublishedLineName" => "8", "DestinationName" => "Lyttelton"}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "VehicleAtStop" => false, "DestinationName" => "Lyttelton"}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "VehicleAtStop" => false, "PublishedLineName" => "8"}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "VehicleAtStop" => "false", "PublishedLineName" => "8",
            "DestinationName" => "Lyttelton"}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "VehicleAtStop" => false, "PublishedLineName" => 8,
            "DestinationName" => "Lyttelton"}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => "2026-11-15T19:30:00+13:00",
            "VehicleAtStop" => false, "PublishedLineName" => "8", "DestinationName" => null}] as Array},
        {"MonitoredStopVisit" => [{"ExpectedDepartureTime" => 1794000000l,
            "VehicleAtStop" => false, "PublishedLineName" => "8",
            "DestinationName" => "Lyttelton"}] as Array},
        {"MonitoredStopVisit" => [[1, 2, 3] as Array] as Array},
        {"MonitoredStopVisit" => [good, 7] as Array},
        {"MonitoredStopVisit" => [good, good, {"ExpectedDepartureTime" => 1}] as Array},
        {"MonitoredStopVisit" => "text"},
        {"MonitoredStopVisit" => null, "ErrorCondition" => {"Description" => "No trips on stop."}},
        {"ErrorCondition" => {"Description" => "No trips on stop."}},
        {"ErrorCondition" => {"OtherError" => {"ErrorText" => "No trips."},
            "Description" => "No trips on stop."}},
        {"ErrorCondition" => {"Description" => 5}},
        {"ErrorCondition" => {"Other" => "text"}},
        {"ErrorCondition" => {"Other" => {"ErrorText" => 5}}},
        {"ErrorCondition" => {"Other" => {}}},
        {"ErrorCondition" => {}},
        {"ErrorCondition" => "No trips on stop."},
        {"MonitoredStopVisit" => [good] as Array, "ErrorCondition" => {"Description" => 5}},
        {"MonitoredStopVisit" => "text", "ErrorCondition" => {"Description" => "No trips."}},
        {} as Dictionary] as Array<Dictionary>;
    var notRecords = [null, "text", [1, 2, 3], 7, 7l, true] as Array<Object?>;
    for (var n = 0; n < notRecords.size(); n++) {
        Test.assertMessage(StoredBusData.departureExpiry(notRecords[n]) == null &&
            !StoredBusData.validDeparture(notRecords[n]), "not a record " + n);
    }
    var stop = DepartureReaderHarness.STOP;
    var reader = new ChristchurchBusDataReader();
    var accepted = 0;
    var expired = 0;
    for (var e = 0; e <= expiries.size(); e++) {
        for (var b = 0; b < bodies.size(); b++) {
            var data = bodies[b];
            if (e < expiries.size()) {
                data["ValidUntil"] = expiries[e];
            } else {
                data.remove("ValidUntil");
            }
            var name = "body " + b + ", ValidUntil " + e;

            // The reference: the validation as it was, then the second parse.
            var refValid = data["ValidUntil"] instanceof String &&
                Utils.parseIsoDate(data["ValidUntil"] as String) != null;
            var visits = data["MonitoredStopVisit"];
            var condition = data["ErrorCondition"];
            if (refValid && visits instanceof Array) {
                for (var i = 0; i < (visits as Array).size(); i++) {
                    var visit = (visits as Array)[i];
                    if (!(visit instanceof Dictionary) ||
                        !((visit as Dictionary)["ExpectedDepartureTime"] instanceof String) ||
                        !((visit as Dictionary)["VehicleAtStop"] instanceof Boolean) ||
                        !((visit as Dictionary)["PublishedLineName"] instanceof String) ||
                        !((visit as Dictionary)["DestinationName"] instanceof String)) {
                        refValid = false;
                    }
                }
            } else if (refValid && condition instanceof Dictionary) {
                var keys = (condition as Dictionary).keys();
                for (var i = 0; i < keys.size(); i++) {
                    var detail = (condition as Dictionary)[keys[i]];
                    if ("Description".equals(keys[i])) {
                        if (!(detail instanceof String)) {
                            refValid = false;
                        }
                    } else if (!(detail instanceof Dictionary) ||
                        !((detail as Dictionary)["ErrorText"] instanceof String)) {
                        refValid = false;
                    }
                }
            } else {
                refValid = false;
            }
            var refExpires = refValid ? Utils.parseIsoDate(data["ValidUntil"] as String?) : null;
            var refStale = refExpires == null || (refExpires as Moment).lessThan(now);

            var got = StoredBusData.departureExpiry(data);
            Test.assertEqualMessage(refValid, got != null, name + ": accepted");
            Test.assertEqualMessage(refValid, StoredBusData.validDeparture(data), name + ": valid");
            if (refValid) {
                accepted++;
                expired += refStale ? 1 : 0;
                Test.assertEqualMessage((refExpires as Moment).value(), (got as Moment).value(),
                    name + ": expiry");
                Test.assertEqualMessage(refStale, (got as Moment).lessThan(now), name + ": stale");
            }

            // The read while a wait runs, and the cache read, through Storage.
            Storage.setValue(stop, data as PropertyValueType);
            reader.backoffForTest().onFailure(503, System.getTimer(), null);
            var probe = new DepartureReaderProbe();
            Test.assertMessage(reader.getBusData(stop, stop, probe.method(:onData)),
                name + ": deferred read handled");
            Test.assertEqualMessage(1, probe.calls, name + ": one callback");
            var text = probe.description();
            Test.assertMessage(probe.data != null, name + ": something is delivered");
            Test.assertEqualMessage(!refValid, text != null &&
                (text as String).equals(DepartureFailure.message(503)),
                name + ": the service text, for a record that is not valid");
            Test.assertEqualMessage(refValid && refStale, probe.stale, name + ": deferred stale");
            Test.assertEqualMessage(refValid, Storage.getValue(stop) != null,
                name + ": kept or discarded by the deferred read");
            if (!refValid) {
                Storage.setValue(stop, data as PropertyValueType);
            }
            Test.assertEqualMessage(refValid && !refStale,
                ChristchurchBusDataCache.tryGetCachedData(stop, false) != null, name + ": cache read");
            var kept = ChristchurchBusDataCache.tryGetCachedData(stop, true);
            Test.assertEqualMessage(refValid, kept != null, name + ": cache read ignoring expiry");
            if (kept != null) {
                Test.assertMessage((kept as Dictionary)["ValidUntil"].equals(data["ValidUntil"]),
                    name + ": the record read");
            }
            Test.assertEqualMessage(refValid, Storage.getValue(stop) != null, name + ": kept or discarded");
            Storage.deleteValue(stop);
        }
    }
    // The corpus holds all three kinds of record, so that the counts are not
    // vacuous.
    logger.debug("stored record corpus: compared=" + (expiries.size() + 1) * bodies.size() +
        " accepted=" + accepted + " expired=" + expired + " different=0");
    Test.assertMessage(expired > 20 && accepted - expired > 20,
        "accepted " + accepted + ", expired " + expired);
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
