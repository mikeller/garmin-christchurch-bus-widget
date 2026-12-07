import Toybox.Lang;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Test;
import Toybox.Time;
import Toybox.Time.Gregorian;

// A cached record that has expired is shown while the refresh runs, and again
// when the refresh fails. It may only be drawn as departures: with none left
// to draw it must not say "No more buses!", which is a statement about now.
(:debug)
class CachedPreviewFixture {
    static const STOP = 99998;

    static function visit(departure as String) as Dictionary {
        return {"ExpectedDepartureTime" => departure, "VehicleAtStop" => false,
                "PublishedLineName" => "8", "DestinationName" => "City"} as Dictionary;
    }

    static function at(now as Time.Moment, seconds as Number) as String {
        var info = Gregorian.utcInfo(now.add(new Time.Duration(seconds)), Time.FORMAT_SHORT);
        return Lang.format("$1$-$2$-$3$T$4$:$5$:$6$Z", [
            info.year.format("%04d"), (info.month as Number).format("%02d"),
            info.day.format("%02d"), info.hour.format("%02d"),
            info.min.format("%02d"), info.sec.format("%02d")]);
    }

    static function record(validUntil as String, visits as Array)
            as Dictionary<String, String or Array> {
        return {"ValidUntil" => validUntil, "MonitoredStopVisit" => visits}
            as Dictionary<String, String or Array>;
    }

    // An expired record whose every departure has passed.
    static function expiredAllPast(now as Time.Moment) as Dictionary<String, String or Array> {
        return record(at(now, -600), [visit(at(now, -300)), visit(at(now, -60))] as Array);
    }

    // An expired record that still has a departure ahead.
    static function expiredWithFuture(now as Time.Moment) as Dictionary<String, String or Array> {
        return record(at(now, -600), [visit(at(now, -60)), visit(at(now, 300))] as Array);
    }

    static function store(data as Dictionary<String, String or Array>) as Void {
        Storage.deleteValue(STOP);
        ChristchurchBusDataCache.setCachedData(STOP, data);
    }
}

(:test)
function testDrawnRuleHasNowAsItsBoundary(logger as Logger) as Boolean {
    var now = Time.now();
    Test.assertMessage(ChristchurchBusView.isDrawn(now, now), "a departure at now is drawn");
    Test.assertMessage(ChristchurchBusView.isDrawn(now.add(new Time.Duration(1)), now),
        "a departure a second ahead is drawn");
    Test.assertMessage(!ChristchurchBusView.isDrawn(now.subtract(new Time.Duration(1)), now),
        "a departure a second ago is not drawn");
    Test.assertMessage(!ChristchurchBusView.isDrawn(null, now), "no time is not drawn");

    var edge = [CachedPreviewFixture.visit(CachedPreviewFixture.at(now, 0))] as Array;
    Test.assertMessage(ChristchurchBusView.hasDrawnDeparture(edge, now),
        "a record whose only departure is now has something to draw");
    var gone = [CachedPreviewFixture.visit(CachedPreviewFixture.at(now, -1))] as Array;
    Test.assertMessage(!ChristchurchBusView.hasDrawnDeparture(gone, now),
        "a record whose only departure was a second ago has nothing to draw");
    return true;
}

(:test)
function testRecordWithOnlyDepartedVisitsHasNothingToDraw(logger as Logger) as Boolean {
    var now = Time.now();
    var past = CachedPreviewFixture.expiredAllPast(now);
    Test.assertMessage(!ChristchurchBusView.hasDrawnDeparture(
        past["MonitoredStopVisit"] as Array, now), "all past: nothing to draw");
    var future = CachedPreviewFixture.expiredWithFuture(now);
    Test.assertMessage(ChristchurchBusView.hasDrawnDeparture(
        future["MonitoredStopVisit"] as Array, now), "one future: a preview is worth showing");
    Test.assertMessage(!ChristchurchBusView.hasDrawnDeparture([] as Array, now), "empty list");
    Test.assertMessage(!ChristchurchBusView.hasDrawnDeparture(null, now), "no list");
    // A record that only carries an earlier error has no departure either.
    Test.assertMessage(!ChristchurchBusView.hasDrawnDeparture(
        ({"ErrorCondition" => {"Description" => "x"}} as Dictionary)["MonitoredStopVisit"] as Array?,
        now), "error record");
    return true;
}

(:test)
function testUnusableVisitsAreNeverDrawn(logger as Logger) as Boolean {
    var now = Time.now();
    var unusable = [{"ExpectedDepartureTime" => "soon"} as Dictionary,
        {"ExpectedDepartureTime" => 12} as Dictionary,
        {"PublishedLineName" => "8"} as Dictionary,
        "not a visit", null,
        {"ExpectedDepartureTime" => "2099-13-45T25:61:61Z"} as Dictionary] as Array;
    Test.assertMessage(!ChristchurchBusView.hasDrawnDeparture(unusable, now),
        "an unparsable time or visit is not a departure to draw");
    var data = {"MonitoredStopVisit" => unusable} as Dictionary<String, String or Array>;
    Test.assertMessage(ChristchurchBusView.emptyText(data, true, now) == null,
            "a cached record with unusable times says nothing");
    Test.assertEqualMessage(Constants.NO_INFORMATION_STRING,
        ChristchurchBusView.emptyText(data, false, now),
        "a live answer with unusable times is still reported as uncertain");
    return true;
}

(:test)
function testCachedOnlyRecordNeverClaimsNoMoreBuses(logger as Logger) as Boolean {
    var now = Time.now();
    var past = CachedPreviewFixture.expiredAllPast(now);
    Test.assertMessage(ChristchurchBusView.emptyText(past, true, now) == null,
            "an expired all-departed record is loading, not 'No more buses!'");
    var empty = CachedPreviewFixture.record(CachedPreviewFixture.at(now, -600), [] as Array);
    Test.assertMessage(ChristchurchBusView.emptyText(empty, true, now) == null,
            "an expired record with no visits is loading too");
    var trips = {"ValidUntil" => CachedPreviewFixture.at(now, -600),
        "ErrorCondition" => {"OtherError" => {"ErrorText" => "No trips on stop."}}}
        as Dictionary<String, String or Array>;
    Test.assertMessage(ChristchurchBusView.emptyText(trips, true, now) == null,
            "an earlier 'No trips on stop.' is not current either");
    return true;
}

(:test)
function testLiveAnswerStillSaysNoMoreBuses(logger as Logger) as Boolean {
    var now = Time.now();
    Test.assertEqualMessage(Constants.NO_BUSES_STRING,
        ChristchurchBusView.emptyText(CachedPreviewFixture.expiredAllPast(now), false, now),
        "a successful response with every visit departed");
    Test.assertEqualMessage(Constants.NO_BUSES_STRING,
        ChristchurchBusView.emptyText(CachedPreviewFixture.record(
            CachedPreviewFixture.at(now, 120), [] as Array), false, now),
        "a successful response with no visits");
    var trips = {"ValidUntil" => CachedPreviewFixture.at(now, 120),
        "ErrorCondition" => {"OtherError" => {"ErrorText" => "No trips on stop."}}}
        as Dictionary<String, String or Array>;
    Test.assertEqualMessage(Constants.NO_BUSES_STRING,
        ChristchurchBusView.emptyText(trips, false, now), "'No trips on stop.' answer");
    Test.assertEqualMessage(DepartureFailure.message(401),
        ChristchurchBusView.emptyText(DepartureFailure.errorData(401), false, now),
        "a service failure keeps its own message");
    return true;
}

(:test)
function testFailureAfterAllDepartedCacheIsOfflineNotNoMoreBuses(logger as Logger) as Boolean {
    var now = Time.now();
    CachedPreviewFixture.store(CachedPreviewFixture.expiredAllPast(now));
    var codes = [-104, 500];
    for (var i = 0; i < codes.size(); i++) {
        var probe = new DepartureReaderProbe();
        var body = codes[i] == 500 ? {"message" => "x"} as Dictionary : null;
        var reader = new ChristchurchBusDataReader();
        reader.onReceiveData(codes[i], body, {
            "callback" => probe.method(:onData),
            "stopId" => CachedPreviewFixture.STOP,
            "handle" => CachedPreviewFixture.STOP,
        } as Dictionary<String, String or Method or Number or Boolean>);
        Test.assertEqualMessage(1, probe.calls, "one callback for " + codes[i]);
        Test.assertMessage(probe.completed && probe.stale,
            "terminal and marked offline for " + codes[i]);
        Test.assertMessage(probe.data != null, "the cached record is still delivered");
        Test.assertMessage(ChristchurchBusView.emptyText(probe.data as Dictionary<String, String or Array>,
                probe.stale, now) == null,
            "the offline page claims nothing for " + codes[i]);
    }
    Storage.deleteValue(CachedPreviewFixture.STOP);
    return true;
}

(:test)
function testFailureKeepsDeparturesThatAreStillAhead(logger as Logger) as Boolean {
    var now = Time.now();
    CachedPreviewFixture.store(CachedPreviewFixture.expiredWithFuture(now));
    var probe = new DepartureReaderProbe();
    DepartureReaderHarness.receive(-104, null, probe);
    Storage.deleteValue(CachedPreviewFixture.STOP);
    Test.assertMessage(probe.data != null && probe.stale, "cached record delivered as offline");
    Test.assertMessage(ChristchurchBusView.hasDrawnDeparture(
        (probe.data as Dictionary)["MonitoredStopVisit"] as Array, now),
        "the departure that is still ahead remains drawable");
    return true;
}

(:test, :nearby)
function testExpiredAllDepartedCacheOpensAsLoading(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        manager.benchSetup([{"stopId" => 1000, "displayName" => "F0"}] as Array<Dictionary>,
            new NearbyBudgetLocation());
        var now = Time.now();

        Storage.deleteValue(1000);
        ChristchurchBusDataCache.setCachedData(1000, CachedPreviewFixture.expiredAllPast(now));
        manager.displayBusesForCurrentStop();
        Test.assertMessage(!(manager.benchView() instanceof ChristchurchBusView),
            "an expired record with nothing to draw opens as the loading page");

        ChristchurchBusDataCache.setCachedData(1000, CachedPreviewFixture.expiredWithFuture(now));
        manager.displayBusesForCurrentStop();
        Test.assertMessage(manager.benchView() instanceof ChristchurchBusView,
            "an expired record with a departure ahead is shown as a preview");

        var fresh = CachedPreviewFixture.expiredAllPast(now);
        fresh["ValidUntil"] = CachedPreviewFixture.at(now, 120);
        ChristchurchBusDataCache.setCachedData(1000, fresh);
        manager.displayBusesForCurrentStop();
        var view = manager.benchView();
        Test.assertMessage(view instanceof ChristchurchBusView,
            "a record that is still valid is an answer, as before");
        Test.assertEqualMessage(Constants.NO_BUSES_STRING,
            (view as ChristchurchBusView).emptyPageText(now),
            "and it still says that no more buses are due");
    } finally {
        Storage.deleteValue(1000);
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
    }
    return true;
}

(:test, :nearby)
function testManagerMarksOnlyStaleRecordsAsCachedOnly(logger as Logger) as Boolean {
    var previous = Properties.getValue("nearbyEnabled");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("nearbyEnabled", false);
        manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        manager.benchSetup([{"stopId" => 1000, "displayName" => "F0"}] as Array<Dictionary>,
            new NearbyBudgetLocation());
        var now = Time.now();
        var past = CachedPreviewFixture.expiredAllPast(now);

        manager.onBusDataReady(past, 1000, false, true);
        var view = manager.benchView() as ChristchurchBusView;
        Test.assertMessage(view.emptyPageText(now) == null,
            "a stale preview with nothing to draw says nothing");

        manager.onBusDataReady(past, 1000, true, true);
        view = manager.benchView() as ChristchurchBusView;
        Test.assertMessage(view.emptyPageText(now) == null,
            "a failure that falls back on that record says nothing");

        manager.onBusDataReady(past, 1000, true, false);
        view = manager.benchView() as ChristchurchBusView;
        Test.assertEqualMessage(Constants.NO_BUSES_STRING, view.emptyPageText(now),
            "a successful response with every visit departed is no more buses");
    } finally {
        if (manager != null) {
            manager.stop();
        }
        Properties.setValue("nearbyEnabled", previous);
    }
    return true;
}

// A departed-only record establishes no coverage, so a stale or fresh read of
// it cannot hide a nearby stop that shares its line and destination.
(:test, :nearby)
function testDepartedOnlyRecordDoesNotHideNearbyStop(logger as Logger) as Boolean {
    var now = Time.now();
    var departed = CachedPreviewFixture.expiredAllPast(now);
    var live = CachedPreviewFixture.record(CachedPreviewFixture.at(now, 120),
        [CachedPreviewFixture.visit(CachedPreviewFixture.at(now, 300))] as Array);
    var stops = NearbyDepartureCoverageTestData.prepare(
        [[1001, 1l, live, false], [1002, 4l, departed, false]] as Array);
    Test.assertEqualMessage(2, NearbyDepartureCoverage.select(stops, [] as Array, 2).size(),
        "the stop with only departed visits stays visible");
    return true;
}
