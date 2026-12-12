import Toybox.Lang;
import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Position;
import Toybox.Test;
import Toybox.Time;
import Toybox.Time.Gregorian;

// Startup with a stored fix, a cached tile and stored departure records, the
// state of a watch that has shown the widget before. initialize() applies the
// stored fix through NearbyLocation.start() and the tile through getTile(), so
// the whole page build runs inside the constructor. Requesting the departures
// at the bottom of that chain read and validated a stored record and parsed
// its date about twenty calls deep, which overflowed the stack on the Descent Mk1
// ("Stack Overflow Error" in the CIQ log, and in the simulator for that device).
// A stack overflow cannot be caught, so a regression shows as an ERROR for the
// test rather than a failed assertion.
(:debug, :nearby)
class ColdStartFixture {
    static const LAT = -4350000;
    static const LON = 17260000;
    static const FIRST = 1000;
    static const FAVOURITE = 1001;
    static const LAST_CODE = 1010;
    private static const KEYS = ["LastStop", "nearby:fix", "nearby:tiles", "nearby:last"] as Array;
    private static const SETTINGS = ["nearbyEnabled", "stopResetTimeMin", "nearbyStopsToShow",
        "favouritesBeforeNearby"] as Array;

    static function favourites() as Array<Dictionary> {
        return [{"stopId" => FIRST, "displayName" => "First"},
                {"stopId" => FAVOURITE, "displayName" => "Second"}] as Array<Dictionary>;
    }

    private static function tileKey() as String {
        var id = NearbyStopMaths.tileId(LAT, LON);
        return "nearby:" + id[0] + "," + id[1];
    }

    // Everything the fixture writes, so that a test can leave Storage as it
    // found it. Values are read back after the test is over, never kept.
    static function save() as Array {
        var saved = [] as Array;
        for (var i = 0; i < KEYS.size(); i++) {
            saved.add(Storage.getValue(KEYS[i] as String));
        }
        saved.add(Storage.getValue(tileKey()));
        for (var code = FIRST; code <= LAST_CODE; code++) {
            saved.add(Storage.getValue(code));
        }
        for (var i = 0; i < SETTINGS.size(); i++) {
            saved.add(Properties.getValue(SETTINGS[i] as String));
        }
        return saved;
    }

    static function restore(saved as Array) as Void {
        var keys = [] as Array;
        for (var i = 0; i < KEYS.size(); i++) {
            keys.add(KEYS[i]);
        }
        keys.add(tileKey());
        for (var code = FIRST; code <= LAST_CODE; code++) {
            keys.add(code);
        }
        for (var i = 0; i < keys.size(); i++) {
            if (saved[i] == null) {
                Storage.deleteValue(keys[i]);
            } else {
                Storage.setValue(keys[i], saved[i] as PropertyValueType);
            }
        }
        for (var i = 0; i < SETTINGS.size(); i++) {
            Properties.setValue(SETTINGS[i] as String, saved[keys.size() + i]);
        }
    }

    // An ISO time in UTC with a Z suffix (see NearbyDepartureCoverageTestData).
    static function utc(moment as Time.Moment) as String {
        var info = Gregorian.utcInfo(moment, Time.FORMAT_SHORT);
        return Lang.format("$1$-$2$-$3$T$4$:$5$:$6$Z", [
            info.year.format("%04d"), (info.month as Number).format("%02d"),
            info.day.format("%02d"), info.hour.format("%02d"),
            info.min.format("%02d"), info.sec.format("%02d")]);
    }

    // A stored departure record that is still valid, for every stop of the tile.
    static function stageDepartures() as Void {
        var expires = utc(Time.now().add(new Time.Duration(1200)));
        for (var code = FIRST; code <= LAST_CODE; code++) {
            Storage.setValue(code, {"ValidUntil" => expires, "MonitoredStopVisit" => [
                {"ExpectedDepartureTime" => expires, "VehicleAtStop" => false,
                 "PublishedLineName" => "8", "DestinationName" => "City"}
            ] as Array} as PropertyValueType);
        }
    }

    // Nine non-favourite stops 330 to 420 m away. The two favourites are
    // nearer when they are near, and several kilometres further than every
    // stop the widget would consider (the nearest count + 3 = 6) when not.
    static function stageTile(favouritesNear as Boolean) as Void {
        var rows = [] as Array;
        rows.add([FIRST, LAT + (favouritesNear ? 100 : 5000), LON, "A"] as Array);
        rows.add([FAVOURITE, LAT + (favouritesNear ? 200 : 6000), LON, "B"] as Array);
        for (var k = 0; k < 9; k++) {
            rows.add([FAVOURITE + 1 + k, LAT + 300 + k * 10, LON, "N" + k] as Array);
        }
        var tile = {"v" => 1, "g" => "2026-11-20", "s" => rows} as Dictionary;
        Test.assertMessage(ChristchurchBusTileReader.validTile(tile), "fixture tile is valid");
        var id = NearbyStopMaths.tileId(LAT, LON);
        (new ChristchurchBusTileReader()).writeCache(id[0] + "," + id[1], tile);
    }

    static function stage(favouritesNear as Boolean, remembered as Number?) as Void {
        var now = Time.now().value();
        NearbyStoredFix.save({"v" => NearbyStoredFix.VERSION, "lat" => LAT, "lon" => LON,
            "at" => now, "unknown" => false, "quality" => Position.QUALITY_GOOD} as Dictionary, now);
        stageTile(favouritesNear);
        stageDepartures();
        if (remembered == null) {
            Storage.deleteValue("LastStop");
        } else {
            Storage.setValue("LastStop", {"stopId" => remembered} as PropertyValueType);
        }
        Properties.setValue("nearbyEnabled", true);
        Properties.setValue("stopResetTimeMin", -1);
        Properties.setValue("nearbyStopsToShow", 3);
        Properties.setValue("favouritesBeforeNearby", 0);
    }

    // Open the widget below some extra frames, so that the test holds only if
    // startup leaves headroom on the stack rather than just fitting.
    static function open(extraFrames as Number) as ChristchurchBusViewManager {
        var a = extraFrames;
        var b = a + 1;
        var c = b + 1;
        var d = c + 1;
        var e = d + 1;
        var manager = extraFrames <= 0 ? new ChristchurchBusViewManager(favourites()) :
            open(extraFrames - 1);
        return a + b + c + d + e > 0 ? manager : manager;
    }

    static function count(ids as Array, code as Number) as Number {
        var n = 0;
        for (var i = 0; i < ids.size(); i++) {
            if (ids[i] == code) {
                n++;
            }
        }
        return n;
    }

    static function hasDuplicate(ids as Array) as Boolean {
        for (var i = 0; i < ids.size(); i++) {
            if (ids[i] != null && count(ids, ids[i] as Number) > 1) {
                return true;
            }
        }
        return false;
    }

    static function coldStartBody(logger as Logger) as Boolean {
        ColdStartFixture.stage(true, ColdStartFixture.FAVOURITE);
        var manager = ColdStartFixture.open(3);
        NearbyTestSettings.manager = manager;
        Test.assertEqualMessage(ColdStartFixture.FAVOURITE, manager.benchSelectedStop(),
            "the remembered favourite is shown as the widget opens");
        // The first timer tick applies the cached tile and requests the departures.
        manager.onDelayedRefresh();
        var ids = manager.benchPageIds();
        Test.assertEqualMessage(5, ids.size(), "three nearby pages and two favourites");
        Test.assertEqualMessage(ColdStartFixture.FAVOURITE, manager.benchSelectedStop(),
            "the remembered favourite is still shown once the tile is applied");
        Test.assertEqualMessage(1, ColdStartFixture.count(ids, ColdStartFixture.FAVOURITE),
            "a favourite that is also nearby has one page");
        Test.assertMessage(!ColdStartFixture.hasDuplicate(ids), "no stop has two pages");
        Test.assertMessage(manager.benchPageMetres(ColdStartFixture.FAVOURITE) != null,
            "the favourite page carries its distance once it is in range");
        return true;
    }

    static function rememberedFavouriteBecomesNearbyBody(logger as Logger) as Boolean {
        ColdStartFixture.stage(false, null);
        var first = new ChristchurchBusViewManager(ColdStartFixture.favourites());
        NearbyTestSettings.manager = first;
        first.onDelayedRefresh();
        var ids = first.benchPageIds();
        Test.assertEqualMessage(5, ids.size(), "three nearby pages and two favourites");
        Test.assertMessage(first.benchPageMetres(ColdStartFixture.FAVOURITE) == null,
            "the favourite is beyond the nearby range");
        for (var i = 0; i < ids.size() &&
             first.benchSelectedStop() != ColdStartFixture.FAVOURITE; i++) {
            first.nextStop();
        }
        Test.assertEqualMessage(ColdStartFixture.FAVOURITE, first.benchSelectedStop(),
            "Select reached the favourite");
        // Back before the coalesced navigation runs saves the selected favourite.
        first.benchHideCurrentView();
        first.stop();
        NearbyTestSettings.manager = null;
        var record = Storage.getValue("LastStop");
        Test.assertMessage(record instanceof Dictionary &&
            (record as Dictionary)["stopId"] == ColdStartFixture.FAVOURITE,
            "the favourite is remembered");

        ColdStartFixture.stageTile(true);
        var second = ColdStartFixture.open(2);
        NearbyTestSettings.manager = second;
        Test.assertEqualMessage(ColdStartFixture.FAVOURITE, second.benchSelectedStop(),
            "the remembered favourite is shown as the widget opens");
        second.onDelayedRefresh();
        ids = second.benchPageIds();
        Test.assertEqualMessage(ColdStartFixture.FAVOURITE, second.benchSelectedStop(),
            "the remembered favourite is shown once the tile is applied");
        Test.assertEqualMessage(1, ColdStartFixture.count(ids, ColdStartFixture.FAVOURITE),
            "the favourite has one page although it is now nearby too");
        Test.assertMessage(!ColdStartFixture.hasDuplicate(ids), "no stop has two pages");
        Test.assertMessage(second.benchPageMetres(ColdStartFixture.FAVOURITE) != null,
            "the favourite page now carries its distance");
        return true;
    }

    static function rebuildRequestsFromTheTimerBody(logger as Logger) as Boolean {
        // Stored records for the stops, as on a watch that has shown them, so
        // that the first tick has one to parse.
        ColdStartFixture.stageDepartures();
        Properties.setValue("nearbyEnabled", false);
        var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        NearbyTestSettings.manager = manager;
        Properties.setValue("nearbyEnabled", true);
        Properties.setValue("nearbyStopsToShow", 3);
        manager.benchSetup(ColdStartFixture.favourites(), new NearbyBudgetLocation());
        manager.benchSetStarted();
        var rows = [] as Array;
        for (var k = 0; k < 6; k++) {
            rows.add([ColdStartFixture.FAVOURITE + 1 + k, ColdStartFixture.LAT + 300 + k * 10,
                ColdStartFixture.LON, "N" + k] as Array);
        }
        manager.onTile(ChristchurchBusTileReader.READY,
            {"v" => 1, "g" => "2026-11-20", "s" => rows} as Dictionary, false);
        Test.assertEqualMessage(5, manager.benchPageIds().size(), "the tile rebuilt the pages");
        Test.assertMessage(manager.benchSelectedStop() != null, "the rebuilt page is shown");
        Test.assertEqualMessage(0, manager.benchReader().requests,
            "the rebuild does not request departures itself");
        // The first tick parses one stored record for the coverage seed, and
        // leaves the requests to the next one (see runTickWork()).
        manager.onDelayedRefresh();
        Test.assertEqualMessage(0, manager.benchReader().requests,
            "a tick that parsed a stored record does not request departures");
        manager.onDelayedRefresh();
        Test.assertMessage(manager.benchReader().requests > 0,
            "the refresh timer requests the departures");
        return true;
    }
}

(:test, :nearby)
function testOpeningWithACachedTileAndStoredDeparturesLeavesStackHeadroom(
        logger as Logger) as Boolean {
    var saved = ColdStartFixture.save();
    try {
        return ColdStartFixture.coldStartBody(logger);
    } finally {
        if (NearbyTestSettings.manager != null) {
            (NearbyTestSettings.manager as ChristchurchBusViewManager).stop();
            NearbyTestSettings.manager = null;
        }
        ColdStartFixture.restore(saved);
    }
}

// The remembered favourite was last shown while it was beyond the nearby range
// and is within it when the widget is opened again.
(:test, :nearby)
function testRememberedFavouriteThatBecomesNearbyIsShownOnce(logger as Logger) as Boolean {
    var saved = ColdStartFixture.save();
    try {
        return ColdStartFixture.rememberedFavouriteBecomesNearbyBody(logger);
    } finally {
        if (NearbyTestSettings.manager != null) {
            (NearbyTestSettings.manager as ChristchurchBusViewManager).stop();
            NearbyTestSettings.manager = null;
        }
        ColdStartFixture.restore(saved);
    }
}

// A rebuilt page list shows the page at once, but its departures are
// requested from the refresh timer, not from the callback that rebuilt it.
(:test, :nearby)
function testRebuildStartsDeparturesFromTheRefreshTimer(logger as Logger) as Boolean {
    var saved = ColdStartFixture.save();
    try {
        return ColdStartFixture.rebuildRequestsFromTheTimerBody(logger);
    } finally {
        if (NearbyTestSettings.manager != null) {
            (NearbyTestSettings.manager as ChristchurchBusViewManager).stop();
            NearbyTestSettings.manager = null;
        }
        ColdStartFixture.restore(saved);
    }
}

// A request is made for a page index chosen before a callback rebuilt the
// page list into a shorter one.
(:test, :nearby)
function testRequestForAnIndexBeyondTheRebuiltPageListIsIgnored(logger as Logger) as Boolean {
    var saved = ColdStartFixture.save();
    try {
        Properties.setValue("nearbyEnabled", false);
        var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        NearbyTestSettings.manager = manager;
        manager.benchSetup(ColdStartFixture.favourites(), new NearbyBudgetLocation());
        manager.benchSetStarted();
        manager.benchRequestPage(2);
        manager.benchRequestPage(-1);
        Test.assertEqualMessage(0, manager.benchReader().requests,
            "an index outside the page list requests nothing");
        manager.benchRequestPage(1);
        Test.assertEqualMessage(1, manager.benchReader().requests,
            "an index inside the page list still requests its stop");
        return true;
    } finally {
        if (NearbyTestSettings.manager != null) {
            (NearbyTestSettings.manager as ChristchurchBusViewManager).stop();
            NearbyTestSettings.manager = null;
        }
        ColdStartFixture.restore(saved);
    }
}
