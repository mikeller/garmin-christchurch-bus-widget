import Toybox.Lang;
import Toybox.Test;
import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Application.Properties;
import Toybox.Time;

(:test, :nearby)
function testLastStopIndexUpgrade(logger as Logger) as Boolean {
    var key = Constants.LAST_STOP_INDEX_NAME;
    var previous = Storage.getValue(key);
    var previousSetting = ChristchurchBusAppProperties.getStopResetTimeMin();
    var favourites = [
        {"stopId" => 53090, "displayName" => "First"},
        {"stopId" => 53091, "displayName" => "Second"}
    ] as Array<Dictionary>;
    try {
        // A zero-minute setting means never remember, including old records.
        // Enable remembering explicitly before testing legacy migration.
        Properties.setValue("stopResetTimeMin", -1);
        Storage.setValue(key, {"stopIndex" => 1} as PropertyValueType);
        Test.assertEqualMessage(53091, ChristchurchBusDataCache.getLastStop(favourites),
            "legacy index maps to stop id");
        Test.assertEqualMessage(53091,
            (Storage.getValue(key) as Dictionary)["stopId"], "upgrade persisted");
        Test.assertEqualMessage(53091, ChristchurchBusDataCache.getLastFavourite(favourites),
            "upgraded record survives another restart");
        Storage.setValue(key, {"stopIndex" => 1,
            "resetTime" => Time.now().value() + 300} as PropertyValueType);
        Properties.setValue("stopResetTimeMin", 5);
        Test.assertEqualMessage(53091, ChristchurchBusDataCache.getLastFavourite(favourites),
            "unexpired master record with finite reset");
        Storage.setValue(key, {"stopIndex" => 1l,
            "resetTime" => Time.now().value() + 300} as PropertyValueType);
        Test.assertEqualMessage(53091, ChristchurchBusDataCache.getLastFavourite(favourites),
            "stored Long legacy index maps to favourite");
        Test.assertEqualMessage(53091, ChristchurchBusDataCache.getLastFavourite(favourites),
            "unconverted Long index survives another restart");
        Properties.setValue("stopResetTimeMin", 0);
        Test.assertMessage(ChristchurchBusDataCache.getLastStop(favourites) == null,
            "zero minutes never restores");
        Properties.setValue("stopResetTimeMin", -1);
        Storage.setValue(key, {"stopIndex" => 5} as PropertyValueType);
        Test.assertMessage(ChristchurchBusDataCache.getLastStop(favourites) == null,
            "invalid legacy index discarded");
        Storage.setValue(key, {"stopIndex" => 0} as PropertyValueType);
        Test.assertMessage(ChristchurchBusDataCache.getLastFavourite([] as Array<Dictionary>) == null,
            "empty favourites cannot restore a legacy index");
        Storage.setValue(key, {"stopIndex" => "1"} as PropertyValueType);
        Test.assertMessage(ChristchurchBusDataCache.getLastFavourite(favourites) == null,
            "malformed index discarded");
        Storage.setValue(key, {"stopId" => 99999} as PropertyValueType);
        Test.assertEqualMessage(99999, ChristchurchBusDataCache.getLastStop(favourites),
            "unknown id left for caller's first-page fallback");
        Storage.setValue(key, {"stopId" => 53091,
            "resetTime" => Time.now().value() - 1} as PropertyValueType);
        Test.assertMessage(ChristchurchBusDataCache.getLastStop(favourites) == null,
            "expired id discarded");
    } finally {
        Properties.setValue("stopResetTimeMin", previousSetting);
        if (previous == null) {
            Storage.deleteValue(key);
        } else {
            Storage.setValue(key, previous as PropertyValueType);
        }
    }
    return true;
}

(:test, :nearby)
function testSavedFavouriteIsRestoredWhenNearbyIsOff(logger as Logger) as Boolean {
    var key = Constants.LAST_STOP_INDEX_NAME;
    var previous = Storage.getValue(key);
    var previousSetting = ChristchurchBusAppProperties.getStopResetTimeMin();
    var previousNearby = Properties.getValue("nearbyEnabled");
    var manager = null as ChristchurchBusViewManager?;
    try {
        Properties.setValue("stopResetTimeMin", -1);
        Properties.setValue("nearbyEnabled", false);
        Storage.setValue(key, {"stopId" => 53091} as PropertyValueType);
        manager = new ChristchurchBusViewManager([
            {"stopId" => 53090, "displayName" => "First"},
            {"stopId" => 53091, "displayName" => "Second"}
        ] as Array<Dictionary>);
        Test.assertEqualMessage(53091, (manager as ChristchurchBusViewManager).benchSelectedStop(),
            "the remembered favourite is shown first, not index 0");
        (manager as ChristchurchBusViewManager).stop();
        Storage.setValue(key, {"stopId" => 53999} as PropertyValueType);
        manager = new ChristchurchBusViewManager([
            {"stopId" => 53090, "displayName" => "First"},
            {"stopId" => 53091, "displayName" => "Second"}
        ] as Array<Dictionary>);
        Test.assertEqualMessage(53090, (manager as ChristchurchBusViewManager).benchSelectedStop(),
            "an unknown remembered stop falls back to the first favourite");
    } finally {
        if (manager != null) {
            (manager as ChristchurchBusViewManager).stop();
        }
        Properties.setValue("stopResetTimeMin", previousSetting);
        Properties.setValue("nearbyEnabled", previousNearby);
        if (previous == null) {
            Storage.deleteValue(key);
        } else {
            Storage.setValue(key, previous as PropertyValueType);
        }
    }
    return true;
}

// Select then Back before the 100 ms navigation timer runs. benchSetup() gives
// two favourites; "never expires" makes the saved record {"stopId" => id}.
(:debug, :nearby)
class PendingSelectFixture {
    static function manager() as ChristchurchBusViewManager {
        Properties.setValue("nearbyEnabled", false);
        var manager = new ChristchurchBusViewManager([] as Array<Dictionary>);
        NearbyTestSettings.manager = manager;
        manager.benchSetup(
            [{"stopId" => 1000, "displayName" => "First"},
             {"stopId" => 1001, "displayName" => "Second"}] as Array<Dictionary>,
            new NearbyBudgetLocation());
        manager.benchSetStarted();
        Properties.setValue("stopResetTimeMin", -1);
        return manager;
    }

    static function savedId() as Object? {
        var record = Storage.getValue(Constants.LAST_STOP_INDEX_NAME);
        return record instanceof Dictionary ? (record as Dictionary)["stopId"] : null;
    }
}

(:debug, :nearby)
function pendingSelectBody(logger as Logger, scenario as Number) as Boolean {
    var key = Constants.LAST_STOP_INDEX_NAME;
    var manager = PendingSelectFixture.manager();
    Storage.deleteValue(key);
    if (scenario == 0) {
        manager.nextStop();
        Test.assertEqualMessage(1001, manager.benchSelectedStop(), "Select moved to the second favourite");
        Test.assertMessage(PendingSelectFixture.savedId() == null, "nothing written on Select itself");
        manager.benchHideCurrentView();
        Test.assertEqualMessage(1001, PendingSelectFixture.savedId(),
            "hiding with a Select pending saves that favourite");
    } else if (scenario == 1) {
        Storage.setValue(key, {"stopId" => 1001} as PropertyValueType);
        manager.benchHideCurrentView();
        Test.assertEqualMessage(1001, PendingSelectFixture.savedId(),
            "hiding with no Select pending leaves Storage alone (a write would clear it)");
    } else if (scenario == 2) {
        Storage.setValue(key, {"stopId" => 1000} as PropertyValueType);
        manager.benchFailNextCommit();
        manager.nextStop();
        manager.benchHideCurrentView();
        Test.assertEqualMessage(1000, PendingSelectFixture.savedId(),
            "a failing write is contained and changes nothing (a write would save 1001)");
        Test.assertEqualMessage(1001, manager.benchSelectedStop(), "selection unaffected");
    } else {
        manager.nextStop();
        manager.benchHideCurrentView();
        Test.assertEqualMessage(1001, PendingSelectFixture.savedId(), "first hide saves");
        Storage.setValue(key, {"stopId" => 1000} as PropertyValueType);
        manager.benchHideCurrentView();
        Test.assertEqualMessage(1000, PendingSelectFixture.savedId(),
            "a repeated hide for the same Select does not write again");
        manager.nextStop();
        manager.benchHideCurrentView();
        Test.assertMessage(PendingSelectFixture.savedId() == null,
            "a second Select back to the first favourite saves again, which clears the record");
    }
    return true;
}

(:debug, :nearby)
function pendingSelectScenario(logger as Logger, scenario as Number) as Boolean {
    var key = Constants.LAST_STOP_INDEX_NAME;
    var previous = Storage.getValue(key);
    var previousSetting = Properties.getValue("stopResetTimeMin");
    var saved = NearbyTestSettings.save();
    try {
        return pendingSelectBody(logger, scenario);
    } finally {
        NearbyTestSettings.restore(saved);
        Properties.setValue("stopResetTimeMin", previousSetting);
        if (previous == null) {
            Storage.deleteValue(key);
        } else {
            Storage.setValue(key, previous as PropertyValueType);
        }
    }
}

(:test, :nearby)
function testHideWithPendingSelectSavesTheFavourite(logger as Logger) as Boolean {
    return pendingSelectScenario(logger, 0);
}

(:test, :nearby)
function testHideWithoutPendingSelectDoesNotWrite(logger as Logger) as Boolean {
    return pendingSelectScenario(logger, 1);
}

(:test, :nearby)
function testPendingSelectWriteFailureIsContained(logger as Logger) as Boolean {
    return pendingSelectScenario(logger, 2);
}

(:test, :nearby)
function testRepeatedHideSavesOnceAndNextSelectSavesAgain(logger as Logger) as Boolean {
    return pendingSelectScenario(logger, 3);
}
