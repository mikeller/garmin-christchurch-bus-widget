import Toybox.Lang;
import Toybox.Application.Properties;
import Toybox.Test;
import Toybox.Time;

// Manager tests change shared settings and start a manager. Run each body
// through a wrapper that restores the settings and stops the manager, whether
// or not an assertion fails, so tests do not inherit each other's state.
(:debug, :nearby)
class NearbyTestSettings {
    static var manager as ChristchurchBusViewManager? = null;

    static function save() as Array {
        return [Properties.getValue("nearbyEnabled"), Properties.getValue("nearbyStopsToShow"),
                Properties.getValue("favouritesBeforeNearby")] as Array;
    }

    static function restore(saved as Array) as Void {
        if (manager != null) {
            (manager as ChristchurchBusViewManager).stop();
            manager = null;
        }
        Properties.setValue("nearbyEnabled", saved[0]);
        Properties.setValue("nearbyStopsToShow", saved[1]);
        Properties.setValue("favouritesBeforeNearby", saved[2]);
    }
}

(:test, :nearby)
class NearbySelectProbe {
    var selected as Number = 0;
    function nextStop() as Void { selected++; }
}

(:test, :nearby)
function testNearbySelectNeedsNoSecondCallback(logger as Logger) as Boolean {
    var probe = new NearbySelectProbe();
    var delegate = new ChristchurchBusBehaviorDelegate(null, probe.method(:nextStop));
    Test.assertMessage(delegate.onSelect(), "Select is handled");
    Test.assertEqualMessage(1, probe.selected, "queued navigation needs no extra callback");
    Test.assertMessage(!delegate.onBack(), "Back is left to the widget stack");
    Test.assertMessage(!delegate.onNextPage(), "Down is left to the widget carousel");
    Test.assertEqualMessage(1, probe.selected, "dismissal inputs never navigate pages");
    return true;
}

(:test, :nearby)
function testEmptyNearbyPayloadKeepsPageAndShowsStatus(logger as Logger) as Boolean {
    var shared = NearbyDepartureCoverageTestData.data("8", "City");
    var empty = {"MonitoredStopVisit" => [] as Array} as Dictionary;
    var stops = NearbyDepartureCoverageTestData.prepare(
        [[1001, 1l, shared, false], [1002, 4l, empty, false],
         [1003, 9l, shared, false]] as Array);
    Test.assertEqualMessage(2, NearbyDepartureCoverage.select(stops, [] as Array, 3).size(),
        "empty nearby stop retained while shared later stop is suppressed");
    Test.assertEqualMessage(1002,
        (NearbyDepartureCoverage.select(stops, [] as Array, 3)[1] as Array)[0],
        "empty stop remains visible");
    var now = Time.now();
    Test.assertEqualMessage(Constants.NO_BUSES_STRING,
        ChristchurchBusView.noDepartureMessage(empty["MonitoredStopVisit"] as Array, now),
        "successful empty payload shows no more buses");
    Test.assertEqualMessage(Constants.NO_INFORMATION_STRING,
        ChristchurchBusView.noDepartureMessage([shared] as Array, now),
        "unrenderable non-empty payload is not called empty");
    var past = {"ExpectedDepartureTime" => "2020-11-20T12:00:00Z"} as Dictionary;
    var future = {"ExpectedDepartureTime" => "2030-11-20T12:00:00Z"} as Dictionary;
    var unusable = {"ExpectedDepartureTime" => "soon"} as Dictionary;
    Test.assertEqualMessage(Constants.NO_BUSES_STRING,
        ChristchurchBusView.noDepartureMessage([past, past] as Array, now),
        "every visit departed shows no more buses");
    Test.assertEqualMessage(Constants.NO_INFORMATION_STRING,
        ChristchurchBusView.noDepartureMessage([past, unusable] as Array, now),
        "an unparsable time is uncertain");
    Test.assertEqualMessage(Constants.NO_INFORMATION_STRING,
        ChristchurchBusView.noDepartureMessage([past, future] as Array, now),
        "a live visit that was not drawn is uncertain");
    Test.assertMessage(!ChristchurchBusDataReader.hasVisits(empty["MonitoredStopVisit"] as Array),
        "empty response has no visit from which to persist a stop name");
    Test.assertMessage(ChristchurchBusDataReader.hasVisits([shared] as Array),
        "normal response retains stop-name persistence");
    Test.assertEqualMessage(0,
        ((new ChristchurchBusDataReader()).compressData(empty
            as Dictionary<String, String or Array>)["MonitoredStopVisit"] as Array).size(),
        "reader keeps successful zero-visit payload for explicit empty state");
    return true;
}

(:test, :nearby)
function testHiddenFavouriteIgnoresLateCallbacks(logger as Logger) as Boolean {
    var saved = NearbyTestSettings.save();
    try {
        return testHiddenFavouriteIgnoresLateCallbacksBody(logger);
    } finally {
        NearbyTestSettings.restore(saved);
    }
}

(:debug, :nearby)
function testHiddenFavouriteIgnoresLateCallbacksBody(logger as Logger) as Boolean {
    Properties.setValue("nearbyEnabled", false);
    var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
    NearbyTestSettings.manager = manager;
    manager.benchSetup(
        [{"stopId" => 1000, "displayName" => "Favourite"}] as Array<Dictionary>,
        new NearbyBudgetLocation());
    manager.benchSetStarted();
    manager.benchHideCurrentView();
    Test.assertMessage(!manager.benchIsVisible(), "Back hides current favourite");
    manager.onDelayedRefresh();
    manager.onBusDataReady(NearbyDepartureCoverageTestData.data("8", "City"),
        1000, true, false);
    Test.assertMessage(!manager.benchIsVisible(),
        "late refresh and HTTP callback cannot bring the widget back");
    manager.stop();
    return true;
}

(:test, :nearby)
function testHiddenTerminalCallbackReleasesReservations(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        manager.benchSetup(
            [{"stopId" => 1000, "displayName" => "Favourite"}] as Array<Dictionary>,
            new NearbyBudgetLocation());
        manager.benchSetStarted();
        manager.benchHideCurrentView();
        manager.benchReserve(1001, 1002);
        manager.onBusDataReady(null, 1003, true, true);
        Test.assertEqualMessage(1001, manager.benchReservations()[0],
            "another stop's answer keeps the candidate reservation");
        manager.onBusDataReady(null, 1001, false, true);
        Test.assertEqualMessage(1001, manager.benchReservations()[0],
            "a preview is not terminal");
        manager.onBusDataReady(null, 1001, true, true);
        manager.onBusDataReady(null, 1002, true, true);
        Test.assertMessage(manager.benchReservations()[0] == null &&
            manager.benchReservations()[1] == null,
            "terminal answers release both reservations while hidden");
    } finally {
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
    }
    return true;
}

(:test, :nearby)
function testResponseDuringPendingSelectIsNotDrawnUnderTheOldTitle(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        manager.benchSetup(
            [{"stopId" => 1000, "displayName" => "First"},
             {"stopId" => 1001, "displayName" => "Second"}] as Array<Dictionary>,
            new NearbyBudgetLocation());
        manager.benchSetStarted();
        manager.onDelayedRefresh();
        manager.nextStop();
        Test.assertEqualMessage(1001, manager.benchSelectedStop(), "Select moved the index");
        var before = manager.benchView();
        manager.onBusDataReady(NearbyDepartureCoverageTestData.data("8", "City"),
            1001, true, false);
        Test.assertMessage(manager.benchView() == before,
            "the new stop's rows are not drawn while the old title is still current");
        manager.onDelayedRefresh();
        Test.assertEqualMessage("Second", manager.benchCurrentTitle(),
            "the coalesced navigation builds the new stop's title");
    } finally {
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
    }
    return true;
}

(:test, :nearby)
function testDistanceUpdateReachesEveryListAPageRebuildReads(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var previousCount = Properties.getValue("nearbyStopsToShow");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        Properties.setValue("nearbyEnabled", true);
        Properties.setValue("nearbyStopsToShow", 1);
        manager.benchSetup([] as Array<Dictionary>, new NearbyBudgetLocation());
        var rows = [[1001, -4349998, 17260000, "A"],
                    [1002, -4349990, 17260000, "B"],
                    [1003, -4349980, 17260000, "C"]] as Array;
        manager.onTile(ChristchurchBusTileReader.READY,
            {"v" => 1, "g" => "2026-11-20", "s" => rows} as Dictionary, false);
        var before = (manager.benchCandidateState(1002) as Array)[5];
        // A distance-only update: the user steps 100 m north.
        var lat = -4349900;
        manager.benchRefreshDistances(rows, lat, 17260000);
        var expected = NearbyStopMaths.approxMetres(-4349990, 17260000, lat, 17260000);
        Test.assertMessage(expected != before, "the fixture really moved");
        Test.assertEqualMessage(expected, (manager.benchCandidateState(1002) as Array)[5],
            "the candidate row used by a coverage-driven rebuild has the new distance");
    } finally {
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
        Properties.setValue("nearbyStopsToShow", previousCount);
    }
    return true;
}

(:debug, :nearby)
function lapsingCoverageBody(logger as Logger) as Boolean {
    Properties.setValue("nearbyEnabled", false);
    var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
    NearbyTestSettings.manager = manager;
    Properties.setValue("nearbyEnabled", true);
    Properties.setValue("nearbyStopsToShow", 1);
    manager.benchSetup([{"stopId" => 1000, "displayName" => "F"}] as Array<Dictionary>,
        new NearbyBudgetLocation());
    manager.onTile(ChristchurchBusTileReader.READY,
        {"v" => 1, "g" => "2026-11-20", "s" => [
            [1000, -4349999, 17260000, "F"], [1001, -4349990, 17260000, "A"],
            [1002, -4349980, 17260000, "B"]]} as Dictionary, false);
    var now = Time.now().value();
    var city = NearbyDepartureCoverage.keys(NearbyDepartureCoverageTestData.data("8", "City"))
        as Array;
    var airport = NearbyDepartureCoverage.keys(
        NearbyDepartureCoverageTestData.data("9", "Airport")) as Array;
    var favourite = manager.benchFavouriteState(1000) as Array;
    var candidate = manager.benchCandidateState(1001) as Array;
    favourite[2] = [city[0], airport[0]] as Array;
    favourite[6] = {city[0] => now + 1000, airport[0] => now + 1000} as Dictionary;
    candidate[2] = [city[0]] as Array;
    candidate[6] = {city[0] => now + 1000} as Dictionary;
    favourite[8] = true;
    candidate[8] = true;
    // Every stop is seeded, so that no tick parses a stored record and leaves
    // the next one to the departure requests only (see runTickWork()).
    var other = manager.benchCandidateState(1002) as Array;
    other[8] = true;
    manager.onDelayedRefresh();
    Test.assertMessage(manager.benchIsDropped(1001),
        "the closer favourite covers the stop while its City departure is ahead");
    // City leaves the favourite. No response arrives; time alone passes.
    var index = favourite[6] as Dictionary;
    index[city[0]] = now - 1;
    manager.onDelayedRefresh();
    Test.assertMessage(!manager.benchIsDropped(1001),
        "the next refresh tick reselects: the stop with a live City departure is back");
    return true;
}

(:test, :nearby)
function testLapsedCoverageIsReselectedWithoutAResponse(logger as Logger) as Boolean {
    var saved = NearbyTestSettings.save();
    try {
        return lapsingCoverageBody(logger);
    } finally {
        NearbyTestSettings.restore(saved);
    }
}

(:test, :nearby)
function testCompletedResponseReachesAStopInTheHistory(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var previousCount = Properties.getValue("nearbyStopsToShow");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        Properties.setValue("nearbyEnabled", true);
        Properties.setValue("nearbyStopsToShow", 1);
        var location = new NearbyBudgetLocation();
        manager.benchSetup([] as Array<Dictionary>, location);
        var tile = {"v" => 1, "g" => "2026-11-20", "s" => [
            [1001, -4349999, 17260000, "A"], [1002, -4349995, 17260000, "B"],
            [1003, -4349990, 17260000, "C"], [1004, -4349980, 17260000, "D"],
            [1005, -4349970, 17260000, "E"]]} as Dictionary;
        manager.onTile(ChristchurchBusTileReader.READY, tile, false);
        var first = manager.benchCandidateState(1001) as Array;
        var oldKeys = NearbyDepartureCoverage.keys(
            NearbyDepartureCoverageTestData.data("8", "City")) as Array;
        first[2] = oldKeys;
        first[8] = true;
        location.moveTo(-4349960, 17260000);
        manager.onTile(ChristchurchBusTileReader.READY, tile, false);
        Test.assertMessage(manager.benchCandidateState(1001) == null, "the stop is in the history");
        // A response for it completes while it is outside the shortlist.
        var reader = manager.benchReader();
        reader.markRunning(1001);
        manager.onBusDataReady(NearbyDepartureCoverageTestData.data("9", "Airport"),
            1001, true, false);
        reader.finish(1001);
        location.moveTo(-4350000, 17260000);
        manager.onTile(ChristchurchBusTileReader.READY, tile, false);
        var back = manager.benchCandidateState(1001) as Array;
        Test.assertEqualMessage(2, (back[2] as Array).size(),
            "the stop returns with the key from the response as well as the old one");
        var airport = (NearbyDepartureCoverage.keys(
            NearbyDepartureCoverageTestData.data("9", "Airport")) as Array)[0] as String;
        Test.assertMessage((back[6] as Dictionary)[airport] instanceof Number &&
            ((back[6] as Dictionary)[airport] as Number) > Time.now().value(),
            "the response's key carries its own lapse time, still ahead");
    } finally {
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
        Properties.setValue("nearbyStopsToShow", previousCount);
    }
    return true;
}

(:test, :nearby)
function testObservedCoverageSurvivesLeavingAndReturningToTheShortlist(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var previousCount = Properties.getValue("nearbyStopsToShow");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        Properties.setValue("nearbyEnabled", true);
        Properties.setValue("nearbyStopsToShow", 1);
        var location = new NearbyBudgetLocation();
        manager.benchSetup([] as Array<Dictionary>, location);
        var tile = {"v" => 1, "g" => "2026-11-20", "s" => [
            [1001, -4349999, 17260000, "A"], [1002, -4349995, 17260000, "B"],
            [1003, -4349990, 17260000, "C"], [1004, -4349980, 17260000, "D"],
            [1005, -4349970, 17260000, "E"]]} as Dictionary;
        manager.onTile(ChristchurchBusTileReader.READY, tile, false);
        var first = manager.benchCandidateState(1001) as Array;
        first[2] = ["key"] as Array;
        first[8] = true;
        // The user walks north: stop 1001 drops to fifth and leaves the four
        // candidates (one page plus three) without a change of tile.
        location.moveTo(-4349960, 17260000);
        manager.onTile(ChristchurchBusTileReader.READY, tile, false);
        Test.assertMessage(manager.benchCandidateState(1001) == null,
            "the stop has left the shortlist");
        location.moveTo(-4350000, 17260000);
        manager.onTile(ChristchurchBusTileReader.READY, tile, false);
        var back = manager.benchCandidateState(1001);
        Test.assertMessage(back != null, "the stop is back in the shortlist");
        Test.assertMessage((back as Array)[2] != null && (back as Array)[8] == true,
            "what was observed for the stop is kept for the tile session");
    } finally {
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
        Properties.setValue("nearbyStopsToShow", previousCount);
    }
    return true;
}

// Exercise the manager's real response, page-preservation and navigation
// callbacks with a fake reader; neither HTTP nor a timer tick is required.
(:test, :nearby)
function testNearbyManagerResponseAndRecheckWiring(logger as Logger) as Boolean {
    var saved = NearbyTestSettings.save();
    try {
        return testNearbyManagerResponseAndRecheckWiringBody(logger);
    } finally {
        NearbyTestSettings.restore(saved);
    }
}

(:debug, :nearby)
function testNearbyManagerResponseAndRecheckWiringBody(logger as Logger) as Boolean {
    Properties.setValue("nearbyEnabled", false);
    var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
    NearbyTestSettings.manager = manager;
    Properties.setValue("nearbyEnabled", true);
    Properties.setValue("nearbyStopsToShow", 2);
    Properties.setValue("favouritesBeforeNearby", 1);
    var location = new NearbyBudgetLocation();
    manager.benchSetup([{"stopId" => 1000, "displayName" => "F0"}] as Array<Dictionary>,
        location);
    var rows = [[1000, -4350000, 17260000, "Favourite"],
                [1001, -4349998, 17260000, "A"],
                [1002, -4349996, 17260000, "B"],
                [1003, -4349994, 17260000, "C"]] as Array;
    var tile = {"v" => 1, "g" => "2026-11-20", "s" => rows} as Dictionary;
    manager.onTile(ChristchurchBusTileReader.READY, tile, false);
    Test.assertEqualMessage(1000, manager.benchSelectedStop(),
        "favourite selected before nearby list");
    Test.assertEqualMessage(2, manager.benchNearbyCount(), "two nearby pages");
    var reader = manager.benchReader();
    var shared = {"ValidUntil" => "2030-11-20T12:00:00Z", "MonitoredStopVisit" => [
        {"PublishedLineName" => " 8 ", "DestinationName" => " City ",
         "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"}]}
        as Dictionary<String, String or Array>;
    reader.markRunning(1000);
    manager.onBusDataReady(shared, 1000, true, false);
    reader.finish(1000);
    reader.markRunning(1001);
    manager.onBusDataReady(shared, 1001, true, false);
    reader.finish(1001);
    Test.assertMessage(manager.benchIsDropped(1001),
        "closer favourite covers candidate after its response arrives");
    Test.assertEqualMessage(1000, manager.benchSelectedStop(),
        "response-driven rebuild preserves viewed favourite");
    manager.benchSetRecheckAge(1001, 121);
    manager.benchStartNewRequestCycle();
    manager.nextStop();
    Test.assertEqualMessage(1002, manager.benchSelectedStop(),
        "navigation enters nearby list");
    Test.assertEqualMessage(0, reader.recheckCount,
        "Select must not issue a request synchronously");
    manager.onDelayedRefresh();
    Test.assertEqualMessage(1001, reader.lastRecheck,
        "only coverage-dropped stop gets rechecked on entry");
    Test.assertEqualMessage(1, reader.recheckCount, "one recheck in flight");
    manager.nextStop();
    Test.assertEqualMessage(1003, manager.benchSelectedStop(),
        "navigation continues within nearby list");
    Test.assertEqualMessage(1, reader.recheckCount,
        "navigation cannot start a second recheck while one is in flight");
    var distinct = {"ValidUntil" => "2030-11-20T12:00:00Z", "MonitoredStopVisit" => [
        {"PublishedLineName" => "9", "DestinationName" => "Airport",
         "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"}]}
        as Dictionary<String, String or Array>;
    manager.onBusDataReady(distinct, 1001, true, false);
    reader.finish(1001);
    Test.assertMessage(!manager.benchIsDropped(1001),
        "new response restores previously covered candidate");
    Test.assertEqualMessage(1000, manager.benchSelectedStop(),
        "restoring ahead of a full page limit falls back to first favourite");
    Test.assertEqualMessage(2,
        ((manager.benchCandidateState(1001) as Array)[2] as Array).size(),
        "responses accumulate keys once, rather than replaying cache visits");
    location.moveTo(-4349990, 17260000);
    manager.onTile(ChristchurchBusTileReader.READY, tile, false);
    Test.assertEqualMessage(2,
        ((manager.benchCandidateState(1001) as Array)[2] as Array).size(),
        "observed keys describe the stop and survive movement in the tile");
    Test.assertMessage(!manager.benchIsDropped(1001),
        "the restored stop stays visible after movement");
    var oversized = [] as Array;
    for (var i = 0; i <= NearbyDepartureCoverage.MAX_VISITS; i++) {
        oversized.add({"PublishedLineName" => "8", "DestinationName" => "City",
            "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"});
    }
    reader.markRunning(1001);
    manager.onBusDataReady({"ValidUntil" => "2030-11-20T12:00:00Z",
        "MonitoredStopVisit" => oversized} as Dictionary<String, String or Array>,
        1001, true, false);
    reader.finish(1001);
    var state = manager.benchCandidateState(1001) as Array;
    Test.assertMessage(state[7] == true && state[2] == null,
        "oversized response makes this stop's session coverage unknown");
    Test.assertMessage(!manager.benchIsDropped(1001),
        "unknown oversized response cannot drop the stop");
    manager.stop();
    return true;
}

(:test, :nearby)
function testChangedNearbyListStartsAtFirstPage(logger as Logger) as Boolean {
    var saved = NearbyTestSettings.save();
    try {
        return testChangedNearbyListStartsAtFirstPageBody(logger);
    } finally {
        NearbyTestSettings.restore(saved);
    }
}

(:debug, :nearby)
function testChangedNearbyListStartsAtFirstPageBody(logger as Logger) as Boolean {
    Properties.setValue("nearbyEnabled", false);
    var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
    NearbyTestSettings.manager = manager;
    Properties.setValue("nearbyEnabled", true);
    Properties.setValue("nearbyStopsToShow", 1);
    Properties.setValue("favouritesBeforeNearby", 16);
    var location = new NearbyBudgetLocation();
    manager.benchSetup([{"stopId" => 1000, "displayName" => "First"},
                        {"stopId" => 1001, "displayName" => "Last"}] as Array<Dictionary>,
        location);
    manager.onTile(ChristchurchBusTileReader.READY,
        {"v" => 1, "g" => "2026-11-20",
         "s" => [[1000, -4350000, 17260000, "First"],
                 [1001, -4350000, 17260001, "Last"],
                 [1002, -4350000, 17260002, "Near"]]} as Dictionary, false);
    manager.nextStop();
    manager.nextStop();
    Test.assertEqualMessage(1002, manager.benchSelectedStop(), "selected nearby page");
    manager.onTile(ChristchurchBusTileReader.READY,
        {"v" => 1, "g" => "2026-11-20",
         "s" => [[1000, -4350000, 17260000, "First"],
                 [1001, -4350000, 17260001, "Last"],
                 [1003, -4350000, 17260002, "Replacement"]]} as Dictionary, false);
    Test.assertEqualMessage(1000, manager.benchSelectedStop(),
        "missing nearby page restarts at first favourite, not last before Nearby");
    manager.nextStop();
    Test.assertEqualMessage(1001, manager.benchSelectedStop(),
        "Select continues forward from first page");
    manager.stop();
    return true;
}
