import Toybox.Lang;
import Toybox.Test;
import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.System;
import Toybox.Time;

(:debug, :nearby)
class ChristchurchBusTileTestData {
    static function tile() as Dictionary {
        return {"v" => 1, "g" => "2026-11-13",
                "s" => [[53090, -4353100, 17263700, "Rāpaki Rd near Main Rd"]]} as Dictionary;
    }
}

(:test, :nearby)
function testTileValidation(logger as Logger) as Boolean {
    var tile = ChristchurchBusTileTestData.tile();
    Test.assertMessage(ChristchurchBusTileReader.validTile(tile), "valid raw name");
    tile["m"] = 2;
    tile["i"] = ["unrecognised"];
    Test.assertMessage(ChristchurchBusTileReader.validTile(tile),
        "extra root metadata tolerated without using it");
    tile.remove("m");
    tile.remove("i");
    tile["s"] = [] as Array;
    Test.assertMessage(ChristchurchBusTileReader.validTile(tile), "empty tile");
    tile["v"] = 2;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "version");
    tile["v"] = 1;
    tile["g"] = "2026-13-40";
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "invalid date");
    tile["g"] = "2026-11-13";
    tile["s"] = "not an array";
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "s type");
    tile["s"] = [[53090, -4353100, 17263700]] as Array;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "row length");
    tile["s"] = [[999, -4353100, 17263700, "Name"]] as Array;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "code lower bound");
    tile["s"] = [[100000, -4353100, 17263700, "Name"]] as Array;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "code upper bound");
    tile["s"] = [[53090, "-4353100", 17263700, "Name"]] as Array;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "coordinate type");
    tile["s"] = [[53090, -4353100, 17263700, 12]] as Array;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(tile), "name type");
    Test.assertMessage(!ChristchurchBusTileReader.validTile(null), "null");
    Test.assertMessage(!ChristchurchBusTileReader.validTile([] as Array), "root type");
    return true;
}

(:test, :nearby)
function testTileResponses(logger as Logger) as Boolean {
    var valid = ChristchurchBusTileTestData.tile();
    Test.assertEqualMessage(ChristchurchBusTileReader.READY, ChristchurchBusTileReader.resultFor(200, valid), "200 JSON");
    Test.assertEqualMessage(ChristchurchBusTileReader.NO_STOPS, ChristchurchBusTileReader.resultFor(-400, null), "404 HTML");
    Test.assertEqualMessage(ChristchurchBusTileReader.OFFLINE, ChristchurchBusTileReader.resultFor(-104, null), "BLE");
    Test.assertEqualMessage(ChristchurchBusTileReader.UNAVAILABLE, ChristchurchBusTileReader.resultFor(-403, null), "out of memory");
    Test.assertEqualMessage(ChristchurchBusTileReader.UNAVAILABLE, ChristchurchBusTileReader.resultFor(200, null), "empty body");
    Test.assertEqualMessage(ChristchurchBusTileReader.UNAVAILABLE, ChristchurchBusTileReader.resultFor(500, valid), "server error");
    valid["v"] = 0;
    Test.assertEqualMessage(ChristchurchBusTileReader.UNAVAILABLE, ChristchurchBusTileReader.resultFor(200, valid), "wrong version");
    return true;
}

(:test, :nearby)
function testTileCacheBoundAndExpiry(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    var tile = ChristchurchBusTileTestData.tile();
    var keys = ["test-a", "test-b", "test-c"];
    // Storage persists between simulator tests and test runs.
    Storage.deleteValue("nearby:test-index");
    for (var i = 0; i < keys.size(); i++) {
        Storage.deleteValue("nearby:" + keys[i]);
    }
    for (var i = 0; i < keys.size(); i++) {
        reader.writeCache(keys[i], tile);
        Test.assertMessage(reader.readCache(keys[i], false) != null, "fresh cache " + i);
    }
    Test.assertMessage(reader.readCache(keys[0], true) == null, "evicted oldest");
    Test.assertMessage(reader.readCache(keys[1], true) != null, "second remains");
    Test.assertMessage(reader.readCache(keys[2], true) != null, "third remains");
    var stored = Storage.getValue("nearby:test-b") as Dictionary;
    stored["at"] = 0;
    Storage.setValue("nearby:test-b", stored as PropertyValueType);
    Test.assertMessage(reader.readCache(keys[1], false) == null, "expired");
    Test.assertMessage(reader.readCache(keys[1], true) != null, "offline stale");
    for (var i = 0; i < keys.size(); i++) {
        Storage.deleteValue("nearby:" + keys[i]);
    }
    Storage.deleteValue("nearby:test-index");
    return true;
}

(:test, :nearby)
function testTileExtraRootKeysSurviveCache(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    var oldIndex = Storage.getValue("nearby:test-index");
    var oldTile = Storage.getValue("nearby:test-extra-root");
    try {
        Storage.deleteValue("nearby:test-index");
        Storage.deleteValue("nearby:test-extra-root");
        var tile = ChristchurchBusTileTestData.tile();
        tile["m"] = 2;
        tile["i"] = ["not used by the widget"];
        Test.assertEqualMessage(ChristchurchBusTileReader.READY,
            ChristchurchBusTileReader.resultFor(200, tile),
            "v1 tile with optional m=2 and extra root keys is accepted");
        reader.writeCache("test-extra-root", tile);
        var cached = reader.readCache("test-extra-root", false);
        Test.assertMessage(cached != null, "extra root keys do not invalidate cache");
        Test.assertEqualMessage(2, (cached as Dictionary)["m"],
            "cache preserves optional metadata without interpreting it");
        Test.assertEqualMessage(53090, (((cached as Dictionary)["s"] as Array)[0] as Array)[0],
            "validated stop row survives cache round trip");
    } finally {
        if (oldTile == null) {
            Storage.deleteValue("nearby:test-extra-root");
        } else {
            Storage.setValue("nearby:test-extra-root", oldTile as PropertyValueType);
        }
        if (oldIndex == null) {
            Storage.deleteValue("nearby:test-index");
        } else {
            Storage.setValue("nearby:test-index", oldIndex as PropertyValueType);
        }
    }
    return true;
}

(:test, :nearby)
function testCachedFavouriteTitleRows(logger as Logger) as Boolean {
    var index = Storage.getValue("nearby:test-index");
    var previous = Storage.getValue("nearby:test-title");
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    try {
        Storage.deleteValue("nearby:test-index");
        Storage.deleteValue("nearby:test-title");
        Test.assertMessage(reader.cachedRowsFor(53090) == null, "missing tile");
        reader.writeCache("test-title", ChristchurchBusTileTestData.tile());
        var rows = reader.cachedRowsFor(53090);
        Test.assertMessage(rows != null, "matching validated tile");
        Test.assertEqualMessage("Rāpaki Rd near Main Rd", ((rows as Array)[0] as Array)[3],
            "raw tile name remains available");
        Test.assertMessage(reader.cachedRowsFor(53091) == null, "not in cached tile");
        Storage.setValue("nearby:test-title",
            {"at" => 0, "tile" => ["obsolete"]} as PropertyValueType);
        Test.assertMessage(reader.cachedRowsFor(53090) == null, "invalid old cache ignored");
        Test.assertMessage(Storage.getValue("nearby:test-title") == null,
            "invalid tile discarded");
    } finally {
        if (previous == null) {
            Storage.deleteValue("nearby:test-title");
        } else {
            Storage.setValue("nearby:test-title", previous as PropertyValueType);
        }
        if (index == null) {
            Storage.deleteValue("nearby:test-index");
        } else {
            Storage.setValue("nearby:test-index", index as PropertyValueType);
        }
    }
    return true;
}

(:test, :nearby)
function testTileCacheLarge(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    Storage.deleteValue("nearby:test-index");
    Storage.deleteValue("nearby:test-large");
    var tile = ChristchurchBusTileTestData.tile();
    var stops = [] as Array;
    for (var i = 0; i < 56; i++) {
        stops.add([1000 + i, -4353100 + i, 17263700 + i,
                   "Rāpaki Rd near Main Rd (Platform " + i + ")"]);
    }
    tile["s"] = stops;
    Test.assertMessage(ChristchurchBusTileReader.validTile(tile), "56 raw names");
    reader.writeCache("test-large", tile);
    var stored = reader.readCache("test-large", false);
    Test.assertMessage(stored != null, "56-stop tile fits storage");
    if (stored != null) {
        Test.assertEqualMessage(56, (stored["s"] as Array).size(), "all stops retained");
    }
    Storage.deleteValue("nearby:test-large");
    Storage.deleteValue("nearby:test-index");
    return true;
}

(:debug, :nearby)
class TileCallbackProbe {
    var calls as Number = 0;
    var throws as Boolean;
    var lastResult as Number = -1;
    var lastStale as Boolean = false;

    function initialize(throws as Boolean) {
        self.throws = throws;
    }

    function onTile(result as Number, context as Dictionary?, stale as Boolean) as Void {
        calls++;
        lastResult = result;
        lastStale = stale;
        if (throws) {
            throw new Lang.Exception();
        }
    }
}

(:test, :nearby)
function testStaleTileCallbackNeedsAFreeRequestSlot(logger as Logger) as Boolean {
    if (!System.getDeviceSettings().connectionAvailable) {
        // Offline, an expired tile is delivered without any request slot.
        return true;
    }
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    Storage.deleteValue("nearby:test-index");
    Storage.deleteValue("nearby:7777,8889");
    reader.writeCache("7777,8889", ChristchurchBusTileTestData.tile());
    var stored = Storage.getValue("nearby:7777,8889") as Dictionary;
    stored["at"] = 0;
    Storage.setValue("nearby:7777,8889", stored as PropertyValueType);
    var held = 0;
    while (NearbyRequestSlots.acquire()) {
        held++;
    }
    var probe = new TileCallbackProbe(false);
    var started = reader.getTile(7777, 8889, probe.method(:onTile));
    for (var i = 0; i < held; i++) {
        NearbyRequestSlots.release();
    }
    Test.assertMessage(!started, "no slot, no request");
    Test.assertEqualMessage(0, probe.calls, "false means no callback was invoked");
    Test.assertMessage(!reader.isPending(), "nothing pending");
    Storage.deleteValue("nearby:7777,8889");
    Storage.deleteValue("nearby:test-index");
    return true;
}

(:test, :nearby)
function testTileCacheIsTiedToItsSource(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    var previousUrl = Properties.getValue("customTilesUrl");
    try {
        Properties.setValue("customTilesUrl", "");
        Storage.deleteValue("nearby:test-index");
        Storage.deleteValue("nearby:test-source");
        reader.writeCache("test-source", ChristchurchBusTileTestData.tile());
        Test.assertMessage(reader.readCache("test-source", false) != null, "default source");
        Properties.setValue("customTilesUrl", "https://example.invalid/tiles/");
        Test.assertMessage(reader.readCache("test-source", false) == null,
            "a tile from the default source is not served for a custom source");
        Test.assertMessage(reader.readCache("test-source", true) == null,
            "nor as an offline stale tile");
        Test.assertMessage(reader.cachedRowsFor(53090) == null, "nor as title rows");
        Test.assertMessage(Storage.getValue("nearby:test-source") != null,
            "the record is kept for the source it belongs to");
        reader.writeCache("test-source", ChristchurchBusTileTestData.tile());
        Test.assertMessage(reader.readCache("test-source", false) != null, "custom source");
        Properties.setValue("customTilesUrl", "https://example.invalid/tiles");
        Test.assertMessage(reader.readCache("test-source", false) != null,
            "a trailing slash names the same source");
        Test.assertEqualMessage("https://example.invalid/tiles",
            ChristchurchBusTileReader.currentSource(), "normalised source");
        Properties.setValue("customTilesUrl", "");
        Test.assertEqualMessage(ChristchurchBusTileReader.DEFAULT_URL,
            ChristchurchBusTileReader.currentSource(), "default source name");
        Test.assertMessage(reader.readCache("test-source", false) == null,
            "back on the default source the custom tile is not served");
    } finally {
        Properties.setValue("customTilesUrl", previousUrl);
        Storage.deleteValue("nearby:test-source");
        Storage.deleteValue("nearby:test-index");
    }
    return true;
}

(:test, :nearby)
function testTileCacheAcceptsLongIntegers(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    Storage.deleteValue("nearby:test-index");
    Storage.deleteValue("nearby:test-long");
    var tile = {"v" => 1l, "g" => "2026-11-13",
        "s" => [[53090l, -4353100l, 17263700l, "Rāpaki Rd near Main Rd"]]} as Dictionary;
    Test.assertMessage(ChristchurchBusTileReader.validTile(tile), "a Long tile is valid");
    var wrong = {"v" => 1, "g" => "2026-11-13",
        "s" => [[53090l + 4294967296l, -4353100, 17263700, "Name"]]} as Dictionary;
    Test.assertMessage(!ChristchurchBusTileReader.validTile(wrong),
        "a huge Long stop code is out of range, not wrapped into range");
    Storage.setValue("nearby:test-long", {"at" => Time.now().value().toLong(),
        "g" => "2026-11-13", "tile" => tile,
        "src" => ChristchurchBusTileReader.currentSource()} as PropertyValueType);
    var cached = reader.readCache("test-long", false);
    Test.assertMessage(cached != null, "a cache record with Long fields is read, not deleted");
    var row = ((cached as Dictionary)["s"] as Array)[0] as Array;
    Test.assertMessage(row[0] instanceof Number && row[1] instanceof Number &&
        row[2] instanceof Number, "stored integers are normalised to Numbers");
    Test.assertEqualMessage(53090, row[0], "stop code kept");
    Test.assertMessage((cached as Dictionary)["v"] instanceof Number, "version normalised");
    Storage.deleteValue("nearby:test-long");
    Storage.deleteValue("nearby:test-index");
    return true;
}

(:test, :nearby)
function testUnsentTileRequestKeepsAStaleTile(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    Storage.deleteValue("nearby:test-index");
    Storage.deleteValue("nearby:test-unsent");
    var probe = new TileCallbackProbe(false);
    NearbyRequestSlots.acquire();
    reader.completeUnsent("test-unsent", probe.method(:onTile));
    Test.assertEqualMessage(1, probe.calls, "terminal callback");
    Test.assertEqualMessage(ChristchurchBusTileReader.OFFLINE, probe.lastResult,
        "no stale tile: a network problem, not a service error");
    Test.assertEqualMessage(-104, reader.getFailureCode(), "same code as an asynchronous failure");
    Test.assertMessage(!reader.isPending(), "nothing left pending");

    reader.writeCache("test-unsent", ChristchurchBusTileTestData.tile());
    var stored = Storage.getValue("nearby:test-unsent") as Dictionary;
    stored["at"] = 0;
    Storage.setValue("nearby:test-unsent", stored as PropertyValueType);
    probe = new TileCallbackProbe(false);
    NearbyRequestSlots.acquire();
    reader.completeUnsent("test-unsent", probe.method(:onTile));
    Test.assertEqualMessage(ChristchurchBusTileReader.READY, probe.lastResult,
        "a stale tile is kept rather than replaced by an error");
    Test.assertMessage(probe.lastStale, "and marked stale");
    Storage.deleteValue("nearby:test-unsent");
    Storage.deleteValue("nearby:test-index");
    return true;
}

(:test, :nearby)
function testTileIsCachedForTheSourceItWasRequestedFrom(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    var previousUrl = Properties.getValue("customTilesUrl");
    try {
        Storage.deleteValue("nearby:test-index");
        Storage.deleteValue("nearby:test-race");
        Properties.setValue("customTilesUrl", "");
        // The setting changed to another source after a request to the
        // default one, then its response is cached under the request's source.
        Properties.setValue("customTilesUrl", "https://example.invalid/b");
        reader.writeCacheFor("test-race", ChristchurchBusTileTestData.tile(),
            ChristchurchBusTileReader.DEFAULT_URL);
        Test.assertMessage(reader.readCache("test-race", true) == null,
            "a tile cached for the earlier source is not served for the new one");
        Properties.setValue("customTilesUrl", "");
        Test.assertMessage(reader.readCache("test-race", false) != null,
            "it is still there for the source it came from");
    } finally {
        Properties.setValue("customTilesUrl", previousUrl);
        Storage.deleteValue("nearby:test-race");
        Storage.deleteValue("nearby:test-index");
    }
    return true;
}

(:test, :nearby)
function testResponseFromAnotherSourceDoesNotOverwriteTheCurrentSourcesTile(logger as Logger) as Boolean {
    var reader = new ChristchurchBusTileReader();
    reader.useTestIndex();
    var previousUrl = Properties.getValue("customTilesUrl");
    try {
        Storage.deleteValue("nearby:test-index");
        Storage.deleteValue("nearby:test-swap");
        // The user is now on source B, which already has a tile for this key.
        Properties.setValue("customTilesUrl", "https://example.invalid/b");
        var current = ChristchurchBusTileReader.currentSource();
        var ownTile = ChristchurchBusTileTestData.tile();
        var ownRow = (ownTile["s"] as Array)[0] as Array;
        ownRow[3] = "Own tile of the current source";
        reader.writeCacheFor("test-swap", ownTile, current);
        // A request made to source A (the default) completes with a tile.
        var probe = new TileCallbackProbe(false);
        reader.benchSetPending("test-swap", probe.method(:onTile),
            ChristchurchBusTileReader.DEFAULT_URL);
        reader.onReceiveTile(200, ChristchurchBusTileTestData.tile());
        Test.assertEqualMessage(1, probe.calls, "one callback");
        Test.assertEqualMessage(ChristchurchBusTileReader.READY, probe.lastResult,
            "the current source's own tile is used, not an error");
        Test.assertMessage(probe.lastStale, "and it is not presented as fresh from this response");
        var kept = reader.readCache("test-swap", true);
        Test.assertMessage(kept != null, "the current source's record is still there");
        var keptRow = ((kept as Dictionary)["s"] as Array)[0] as Array;
        Test.assertEqualMessage("Own tile of the current source", keptRow[3],
            "and was not overwritten by the other source's tile");

        // With no tile of its own, the current source gets a service problem.
        Storage.deleteValue("nearby:test-swap");
        probe = new TileCallbackProbe(false);
        reader.benchSetPending("test-swap", probe.method(:onTile),
            ChristchurchBusTileReader.DEFAULT_URL);
        reader.onReceiveTile(200, ChristchurchBusTileTestData.tile());
        Test.assertEqualMessage(ChristchurchBusTileReader.UNAVAILABLE, probe.lastResult,
            "no tile of its own: the next refresh will request the current source");
        Test.assertMessage(Storage.getValue("nearby:test-swap") == null,
            "the other source's tile was not cached");
    } finally {
        Properties.setValue("customTilesUrl", previousUrl);
        Storage.deleteValue("nearby:test-swap");
        Storage.deleteValue("nearby:test-index");
    }
    return true;
}
