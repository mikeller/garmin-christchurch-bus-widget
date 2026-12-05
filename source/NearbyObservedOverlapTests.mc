import Toybox.Lang;
import Toybox.Application.Properties;
import Toybox.Test;

// Overlapping nearby pages observed on a watch, rebuilt as unit fixtures.
//
// Each departure is [line, destination, seconds after the first capture]. The
// offsets come from the displayed MM:SS countdowns and the capture times, so
// the same bus is the same offset at every stop that serves it. Only the first
// characters of some destinations were readable on the display; the full
// names below are placeholders because coverage compares whole strings.
// "Lincoln" was displayed in full at both of the stops that share it.
(:debug, :nearby)
class NearbyOverlapFixture {
    static const WESTLAKE = "Westlake Placeholder";
    static const REDWOOD = "Redwood Placeholder";
    static const PARKLANDS = "Parklands Placeholder";
    static const LINCOLN = "Lincoln";

    static const SPRINGS_AMYES = 2001;
    static const AWATEA = 2002;
    static const AMYES_REDWOOD = 2003;
    static const AMYES_WESTLAKE = 2004;
    static const BRYNLEY = 2005;
    static const DIX = 2006;
    static const DUFEK = 2007;

    // Walking snapshot: the five pages seen while standing near the stops.
    static function walking(id as Number) as Dictionary {
        if (id == SPRINGS_AMYES) {
            return build([["80", PARKLANDS, 49], ["125", WESTLAKE, 730],
                          ["80", PARKLANDS, 1930], ["125", WESTLAKE, 2388]] as Array);
        } else if (id == AWATEA) {
            return build([["125", REDWOOD, 1202], ["125", REDWOOD, 3002]] as Array);
        } else if (id == AMYES_REDWOOD) {
            return build([["125", REDWOOD, 1272], ["125", REDWOOD, 3072]] as Array);
        } else if (id == AMYES_WESTLAKE) {
            return build([["125", WESTLAKE, 694], ["125", WESTLAKE, 2337]] as Array);
        }
        return build([["80", LINCOLN, 1293], ["80", LINCOLN, 2648]] as Array);
    }

    // In-vehicle snapshot: the six pages seen while moving along the road.
    static function riding(id as Number) as Dictionary {
        if (id == SPRINGS_AMYES) {
            return build([["125", WESTLAKE, 732], ["80", PARKLANDS, 1932],
                          ["125", WESTLAKE, 2390]] as Array);
        } else if (id == AWATEA) {
            return build([["125", REDWOOD, 1202], ["125", REDWOOD, 3002]] as Array);
        } else if (id == AMYES_WESTLAKE) {
            return build([["125", WESTLAKE, 701], ["125", WESTLAKE, 2344]] as Array);
        } else if (id == DIX) {
            return build([["125", WESTLAKE, 751], ["125", WESTLAKE, 2409]] as Array);
        } else if (id == BRYNLEY) {
            return build([["80", LINCOLN, 1291], ["80", LINCOLN, 2646]] as Array);
        }
        return build([["80", LINCOLN, 1253], ["80", LINCOLN, 2633]] as Array);
    }

    // Fixed future clock time plus the offset, in UTC with a Z suffix: the
    // parser rejects an unknown (-00:00) zone, and the local zone must not
    // matter. Offsets are under twelve hours.
    static function build(departures as Array) as Dictionary {
        var visits = [] as Array;
        for (var i = 0; i < departures.size(); i++) {
            var row = departures[i] as Array;
            var seconds = 12 * 3600 + (row[2] as Number);
            visits.add({"PublishedLineName" => row[0], "DestinationName" => row[1],
                "ExpectedDepartureTime" => "2030-11-20T" +
                    (seconds / 3600).format("%02d") + ":" +
                    ((seconds % 3600) / 60).format("%02d") + ":" +
                    (seconds % 60).format("%02d") + "Z"});
        }
        return {"ValidUntil" => "2030-11-20T12:00:00Z",
            "MonitoredStopVisit" => visits} as Dictionary;
    }

    // [id, distance squared (metres squared stand in for the scaled value)]
    static function candidates(order as Array, snapshot as Number) as Array {
        var raw = [] as Array;
        for (var i = 0; i < order.size(); i++) {
            var row = order[i] as Array;
            var id = row[0] as Number;
            var metres = row[1] as Number;
            raw.add([id, (metres * metres).toLong(),
                snapshot == 0 ? walking(id) : riding(id), false]);
        }
        return NearbyDepartureCoverageTestData.prepare(raw);
    }

    static function codes(entries as Array) as Array<Number> {
        var result = [] as Array<Number>;
        for (var i = 0; i < entries.size(); i++) {
            result.add((entries[i] as Array)[0] as Number);
        }
        return result;
    }

    static function same(expected as Array<Number>, actual as Array<Number>) as Boolean {
        if (expected.size() != actual.size()) {
            return false;
        }
        for (var i = 0; i < expected.size(); i++) {
            if (expected[i] != actual[i]) {
                return false;
            }
        }
        return true;
    }
}

(:test, :nearby)
function testObservedWalkingOverlapIsCollapsed(logger as Logger) as Boolean {
    var entries = NearbyOverlapFixture.candidates(
        [[NearbyOverlapFixture.SPRINGS_AMYES, 46], [NearbyOverlapFixture.AWATEA, 152],
         [NearbyOverlapFixture.AMYES_REDWOOD, 156], [NearbyOverlapFixture.AMYES_WESTLAKE, 161],
         [NearbyOverlapFixture.BRYNLEY, 175]] as Array, 0);
    var split = NearbyDepartureCoverage.split(entries, [] as Array, 5);
    Test.assertMessage(NearbyOverlapFixture.same(
        [NearbyOverlapFixture.SPRINGS_AMYES, NearbyOverlapFixture.AWATEA,
         NearbyOverlapFixture.BRYNLEY] as Array<Number>,
        NearbyOverlapFixture.codes(split[0] as Array)),
        "one stop per distinct service remains");
    Test.assertMessage(NearbyOverlapFixture.same(
        [NearbyOverlapFixture.AMYES_REDWOOD, NearbyOverlapFixture.AMYES_WESTLAKE] as Array<Number>,
        NearbyOverlapFixture.codes(split[1] as Array)),
        "the farther stop of each shared direction is covered");

    // The Redwood and Westlake services share a stop name but are different
    // directions. Without a closer provider of the same destination, both stay.
    var opposite = NearbyOverlapFixture.candidates(
        [[NearbyOverlapFixture.AMYES_WESTLAKE, 161], [NearbyOverlapFixture.AMYES_REDWOOD, 156]] as Array, 0);
    Test.assertEqualMessage(2, (NearbyDepartureCoverage.split(opposite, [] as Array, 3)[0] as Array).size(),
        "opposite directions of one road are not duplicates");
    return true;
}

(:test, :nearby)
function testObservedRidingOverlapKeepsOnlyUniqueServices(logger as Logger) as Boolean {
    var entries = NearbyOverlapFixture.candidates(
        [[NearbyOverlapFixture.BRYNLEY, 41], [NearbyOverlapFixture.AMYES_WESTLAKE, 141],
         [NearbyOverlapFixture.DIX, 178], [NearbyOverlapFixture.DUFEK, 180],
         [NearbyOverlapFixture.SPRINGS_AMYES, 181], [NearbyOverlapFixture.AWATEA, 182]] as Array, 1);
    var split = NearbyDepartureCoverage.split(entries, [] as Array, 5);
    Test.assertMessage(NearbyOverlapFixture.same(
        [NearbyOverlapFixture.BRYNLEY, NearbyOverlapFixture.AMYES_WESTLAKE,
         NearbyOverlapFixture.SPRINGS_AMYES, NearbyOverlapFixture.AWATEA] as Array<Number>,
        NearbyOverlapFixture.codes(split[0] as Array)),
        "consecutive stops of the same trips collapse");
    Test.assertMessage(NearbyOverlapFixture.same(
        [NearbyOverlapFixture.DIX, NearbyOverlapFixture.DUFEK] as Array<Number>,
        NearbyOverlapFixture.codes(split[1] as Array)),
        "later stops with no other service are covered");
    // Springs Rd / Amyes Rd is the only provider of the second route, so it is
    // not wholly redundant even though one route is also shown at the nearer
    // Amyes Rd stop. A stop is never hidden for a partial overlap.
    return true;
}

(:test, :nearby)
function testOverlapNeverHidesStopWithUncertainCoverage(logger as Logger) as Boolean {
    var provider = (NearbyOverlapFixture.candidates(
        [[NearbyOverlapFixture.BRYNLEY, 41]] as Array, 1))[0] as Array;
    var dufek = [NearbyOverlapFixture.DUFEK, 32400l, null, false, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    Test.assertEqualMessage(2, (NearbyDepartureCoverage.split(
        [provider, dufek] as Array, [] as Array, 3)[0] as Array).size(),
        "a stop that has not been observed stays");

    NearbyDepartureCoverage.observe(dufek, NearbyOverlapFixture.riding(NearbyOverlapFixture.DUFEK));
    var split = NearbyDepartureCoverage.split([provider, dufek] as Array, [] as Array, 3);
    Test.assertEqualMessage(1, (split[0] as Array).size(), "an observed duplicate is covered");
    Test.assertEqualMessage(1, (split[1] as Array).size(), "and is reported as dropped");

    NearbyDepartureCoverage.observe(dufek,
        {"ErrorCondition" => {"OtherError" => {"ErrorText" => "No trips on stop."}}} as Dictionary);
    Test.assertMessage(dufek[2] == null, "an error response makes the stop unknown again");
    Test.assertEqualMessage(2, (NearbyDepartureCoverage.split(
        [provider, dufek] as Array, [] as Array, 3)[0] as Array).size(),
        "an unknown stop stays");

    NearbyDepartureCoverage.observe(dufek,
        NearbyOverlapFixture.riding(NearbyOverlapFixture.DUFEK));
    NearbyDepartureCoverage.observe(dufek,
        {"MonitoredStopVisit" => [{"PublishedLineName" => "80",
            "DestinationName" => 12}]} as Dictionary);
    Test.assertEqualMessage(2, (NearbyDepartureCoverage.split(
        [provider, dufek] as Array, [] as Array, 3)[0] as Array).size(),
        "an invalid response cannot hide the stop");

    var express = NearbyDepartureCoverageTestData.prepare(
        [[NearbyOverlapFixture.DUFEK, 32400l, NearbyOverlapFixture.build(
            [["80", "Lincoln Express", 1253]] as Array), false]] as Array);
    Test.assertEqualMessage(2, (NearbyDepartureCoverage.split(
        [provider, express[0]] as Array, [] as Array, 3)[0] as Array).size(),
        "a different destination is a different service");
    return true;
}

// Rebuilds the walking scenario through the manager: the pages collapse once
// the responses are in, survive movement inside the tile, and become unknown
// again, with every stop shown, when the user moves to a different tile.
(:test, :nearby)
function testObservedOverlapSurvivesMovementWithinTile(logger as Logger) as Boolean {
    var saved = NearbyTestSettings.save();
    try {
        return testObservedOverlapSurvivesMovementWithinTileBody(logger);
    } finally {
        NearbyTestSettings.restore(saved);
    }
}

(:debug, :nearby)
function testObservedOverlapSurvivesMovementWithinTileBody(logger as Logger) as Boolean {
    Properties.setValue("nearbyEnabled", false);
    var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
    NearbyTestSettings.manager = manager;
    Properties.setValue("nearbyEnabled", true);
    Properties.setValue("nearbyStopsToShow", 5);
    Properties.setValue("favouritesBeforeNearby", 0);
    var location = new NearbyBudgetLocation();
    manager.benchSetup([] as Array<Dictionary>, location);
    // One E5 latitude unit is about 1.1 m; the fix is at -4350000, 17260000.
    var rows = [[NearbyOverlapFixture.SPRINGS_AMYES, -4349959, 17260000, "Springs Rd / Amyes Rd"],
                [NearbyOverlapFixture.AWATEA, -4349863, 17260000, "Awatea Rd"],
                [NearbyOverlapFixture.AMYES_REDWOOD, -4349860, 17260000, "Amyes Rd"],
                [NearbyOverlapFixture.AMYES_WESTLAKE, -4349855, 17260000, "Amyes Rd"],
                [NearbyOverlapFixture.BRYNLEY, -4349843, 17260000, "Springs Rd / Brynley St"]] as Array;
    var tile = {"v" => 1, "g" => "2026-12-04", "s" => rows} as Dictionary;
    manager.onTile(ChristchurchBusTileReader.READY, tile, false);
    Test.assertEqualMessage(5, manager.benchNearbyCount(),
        "every stop is shown until its departures are known");

    var reader = manager.benchReader();
    for (var i = 0; i < rows.size(); i++) {
        var id = (rows[i] as Array)[0] as Number;
        reader.markRunning(id);
        manager.onBusDataReady(NearbyOverlapFixture.walking(id)
            as Dictionary<String, String or Array>, id, true, false);
        reader.finish(id);
    }
    Test.assertEqualMessage(3, manager.benchNearbyCount(), "observed overlap collapses");
    Test.assertMessage(manager.benchIsDropped(NearbyOverlapFixture.AMYES_REDWOOD) &&
        manager.benchIsDropped(NearbyOverlapFixture.AMYES_WESTLAKE),
        "both covered stops are dropped");

    // Walk about 30 m north, still inside the same tile, and rebuild.
    location.moveTo(-4349973, 17260000);
    manager.onTile(ChristchurchBusTileReader.READY, tile, false);
    Test.assertEqualMessage(3, manager.benchNearbyCount(),
        "movement inside the tile does not bring the duplicates back");
    Test.assertMessage(manager.benchIsDropped(NearbyOverlapFixture.AMYES_REDWOOD) &&
        manager.benchIsDropped(NearbyOverlapFixture.AMYES_WESTLAKE),
        "covered stops stay dropped after movement");
    Test.assertMessage((manager.benchCandidateState(
        NearbyOverlapFixture.SPRINGS_AMYES) as Array)[2] != null,
        "observed services are retained across movement");

    // Crossing into another tile starts a new location session.
    location.moveTo(-4350500, 17260000);
    manager.benchSetTile(-4350500, 17260000);
    manager.onTile(ChristchurchBusTileReader.READY, tile, false);
    Test.assertEqualMessage(5, manager.benchNearbyCount(),
        "a new tile shows every stop again until it is observed");
    Test.assertMessage((manager.benchCandidateState(
        NearbyOverlapFixture.SPRINGS_AMYES) as Array)[2] == null,
        "a new tile starts with unknown services");
    Test.assertMessage(!manager.benchIsDropped(NearbyOverlapFixture.AMYES_WESTLAKE),
        "nothing is dropped on unknown coverage");
    manager.stop();
    return true;
}
