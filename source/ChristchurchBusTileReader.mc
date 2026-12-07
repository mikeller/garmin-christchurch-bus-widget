import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

// A single outstanding tile per reader. The callback receives (result, context,
// stale); context is the validated tile dictionary, or null when no tile is
// available.
(:nearby)
class ChristchurchBusTileReader {
    static const READY = 0;
    static const NO_STOPS = 1;
    static const OFFLINE = 2;
    static const UNAVAILABLE = 3;
    static const DEFAULT_URL = "https://mikeller.github.io/garmin-christchurch-bus-widget";
    static const TTL_SECONDS = 259200; // three days
    static const MAX_STOPS = 292;
    static const MAX_BYTES = 4096;
    private static const COORDINATE_LIMIT = 2000000000;
    private static const INDEX_KEY = "nearby:tiles";

    private var pendingKey as String?;
    private var pendingCallback as Method?;
    // The source the pending request was made to, which can differ from the
    // current setting by the time the response arrives.
    private var pendingSource as String?;
    private var indexKey as String = INDEX_KEY;
    private var failureCode as Number = 0;
    // Only the last validated tile is held in memory. Its Storage record may
    // be evicted, so invalidate this memo on every write or deletion path.
    private var memoKey as String?;
    private var memoTile as Dictionary?;
    private var memoAt as Number = 0;
    private var memoSource as String?;

    // The base URL tiles are requested from: the custom URL when set, else
    // the default. A trailing '/' is dropped so both spellings are one source.
    static function currentSource() as String {
        var base = ChristchurchBusAppProperties.getCustomTilesUrl();
        if (base == null) {
            return DEFAULT_URL;
        }
        var text = base as String;
        if (text.length() > 0 && "/".equals(text.substring(text.length() - 1, text.length()))) {
            text = text.substring(0, text.length() - 1);
        }
        return text;
    }

    function getFailureCode() as Number {
        return failureCode;
    }

    (:debug)
    function useTestIndex() as Void {
        indexKey = "nearby:test-index";
    }

    function isPending() as Boolean {
        return pendingKey != null;
    }

    // JSON responseType produces a Dictionary for an object root. Reject
    // malformed data before it can reach the distance maths or persistent cache.
    static function validTile(body as Object?) as Boolean {
        NearbyWorkCount.validate();
        if (!(body instanceof Dictionary)) {
            return false;
        }
        var tile = body as Dictionary;
        var generation = tile["g"];
        var stops = tile["s"];
        if (!StoredBusData.storedInRange(tile["v"], 1, 1) ||
            !(generation instanceof String) || (generation as String).length() != 10 ||
            !"-".equals((generation as String).substring(4, 5)) ||
            !"-".equals((generation as String).substring(7, 8)) || !(stops instanceof Array)) {
            return false;
        }
        var date = generation as String;
        for (var i = 0; i < date.length(); i++) { NearbyWorkCount.iteration();
            if (i != 4 && i != 7 && "0123456789".find(date.substring(i, i + 1)) == null) {
                return false;
            }
        }
        var month = date.substring(5, 7).toNumber();
        var day = date.substring(8, 10).toNumber();
        if (month < 1 || month > 12 || day < 1 || day > 31) {
            return false;
        }
        var list = stops as Array;
        if (list.size() > MAX_STOPS) {
            return false;
        }
        var previousCode = 0;
        for (var i = 0; i < list.size(); i++) { NearbyWorkCount.iteration();
            var stop = list[i];
            if (!(stop instanceof Array) || (stop as Array).size() != 4) {
                return false;
            }
            var row = stop as Array;
            // Storage can return a saved Number as a Long, so accept either.
            // Every value is range-checked as written, so narrowing is safe.
            if (!StoredBusData.storedInRange(row[0], 1000, 99999) ||
                !StoredBusData.storedInRange(row[1], -COORDINATE_LIMIT, COORDINATE_LIMIT) ||
                !StoredBusData.storedInRange(row[2], -COORDINATE_LIMIT, COORDINATE_LIMIT) ||
                !(row[3] instanceof String)) {
                return false;
            }
            var code = StoredBusData.toStoredNumber(row[0] as Object);
            if (code <= previousCode) {
                return false;
            }
            previousCode = code;
        }
        // Reject a core that cannot possibly fit the producer's 4096-byte
        // payload cap. Unknown root keys are tolerated for forward compatibility.
        var minimum = 20;
        for (var j = 0; j < list.size(); j++) { NearbyWorkCount.iteration();
            var row = list[j] as Array;
            minimum += (row[0] as Number).toString().length() +
                (row[1] as Number).toString().length() +
                (row[2] as Number).toString().length() +
                (row[3] as String).length() + 8;
            if (minimum > MAX_BYTES) {
                return false;
            }
        }
        return true;
    }

    // Returns the tile with every stored integer as a Number, so that the rest
    // of the widget can cast the fields. Call only on a tile validTile() has
    // accepted. The tile is modified in place; it is a fresh copy from Storage.
    static function normaliseTile(tile as Dictionary) as Dictionary {
        if (tile["v"] instanceof Long) {
            tile["v"] = StoredBusData.toStoredNumber(tile["v"] as Object);
        }
        var rows = tile["s"] as Array;
        for (var i = 0; i < rows.size(); i++) { NearbyWorkCount.iteration();
            var row = rows[i] as Array;
            for (var f = 0; f < 3; f++) {
                if (row[f] instanceof Long) {
                    row[f] = StoredBusData.toStoredNumber(row[f] as Object);
                }
            }
        }
        return tile;
    }

    static function resultFor(responseCode as Number, body as Object?) as Number {
        if (responseCode == -400) {
            return NO_STOPS;
        }
        if (responseCode == -104) {
            return OFFLINE;
        }
        return responseCode == 200 && validTile(body) ? READY : UNAVAILABLE;
    }

    // Returns false only when another request is pending or all HTTP slots
    // are occupied; no callback is invoked in that case.
    function getTile(ty as Number, tx as Number, callback as Method) as Boolean {
        if (pendingKey != null) {
            return false;
        }
        var key = ty.toString() + "," + tx.toString();
        var cached = readCache(key, false);
        if (cached != null) {
            deliver(callback, READY, cached, false);
            return true;
        }
        if (!System.getDeviceSettings().connectionAvailable) {
            failureCode = -104;
            deliverOffline(key, callback);
            return true;
        }
        // An expired but validated tile can still populate the page list
        // immediately while a replacement tile is requested.
        var stale = readCache(key, true);
        // Reserve the slot before any callback, so that returning false still
        // means that no callback was invoked.
        if (!NearbyRequestSlots.acquire()) {
            return false;
        }
        var base = currentSource();
        pendingKey = key;
        pendingCallback = callback;
        pendingSource = base;
        if (stale != null) {
            deliver(callback, READY, stale, true);
        }
        try {
            Communications.makeWebRequest(base + "/t/" + ty + "/" + tx + ".json",
                null, { :method => Communications.HTTP_REQUEST_METHOD_GET,
                        :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
                method(:onReceiveTile));
        } catch (e) {
            completeUnsent(key, callback);
        }
        return true;
    }

    // Lets a test put the reader into the state getTile() leaves it in, so
    // that onReceiveTile() can be driven without a real request.
    (:debug)
    function benchSetPending(key as String, callback as Method, source as String) as Void {
        NearbyRequestSlots.acquire();
        pendingKey = key;
        pendingCallback = callback;
        pendingSource = source;
    }

    // Request creation can fail synchronously when the phone link changes.
    // Treat it like the asynchronous transport failure: keep a usable stale
    // tile, or report that the network is unavailable, instead of discarding
    // the stale tile that was just delivered with a service error.
    function completeUnsent(key as String, callback as Method) as Void {
        pendingKey = null;
        pendingCallback = null;
        pendingSource = null;
        NearbyRequestSlots.release();
        failureCode = -104;
        deliverOffline(key, callback);
    }

    // No context argument: older devices may call this synchronously with
    // precisely two arguments when the BLE connection drops.
    function onReceiveTile(responseCode as Number, body as Communications.ContentType?) as Void {
        var key = pendingKey;
        var callback = pendingCallback;
        var requestSource = pendingSource;
        pendingKey = null;
        pendingCallback = null;
        pendingSource = null;
        if (key == null || callback == null) {
            return;
        }
        NearbyRequestSlots.release();
        failureCode = responseCode;
        var result = resultFor(responseCode, body);
        if (result != READY) {
            // Response details are useful in CIQ logs, but must not become
            // user-facing text: Connect IQ uses negative transport codes.
            Utils.log("Nearby tile result=" + result + ", response=" + responseCode);
        }
        if (result == READY) {
            var tile = body as Dictionary;
            var context = tile;
            var source = requestSource == null ? currentSource() : requestSource as String;
            if (source.equals(currentSource())) {
                writeCacheFor(key as String, tile, source);
                deliver(callback as Method, READY, context, false);
            } else {
                // The setting changed while the request was out, so this is
                // not the current source's tile. There is one cache record per
                // tile key, so storing it would overwrite the current source's
                // own record: discard it. Use the current source's stale tile,
                // or report a service problem so the next refresh requests it.
                var stale = readCache(key as String, true);
                if (stale != null) {
                    deliver(callback as Method, READY, stale, true);
                } else {
                    failureCode = -1;
                    deliver(callback as Method, UNAVAILABLE, null, false);
                }
            }
        } else if (result == OFFLINE) {
            deliverOffline(key as String, callback as Method);
        } else {
            deliver(callback as Method, result, null, false);
        }
    }

    // The callback runs from a timer or a communications callback. A failure
    // in the display code must not escape and end the widget, so contain and
    // log it. Pending state is always cleared before a callback is delivered.
    private function deliver(callback as Method, result as Number, context as Dictionary?,
                             stale as Boolean) as Void {
        try {
            callback.invoke(result, context, stale);
        } catch (e) {
            Utils.log("Unable to use nearby tile result=" + result);
        }
    }

    private function deliverOffline(key as String, callback as Method) as Void {
        var stale = readCache(key, true);
        if (stale != null) {
            deliver(callback, READY, stale, true);
        } else {
            deliver(callback, OFFLINE, null, false);
        }
    }

    function readCache(key as String, allowExpired as Boolean) as Dictionary? {
        try {
            var now = Time.now().value();
            var source = currentSource();
            if (INDEX_KEY.equals(indexKey) && memoKey != null && (memoKey as String).equals(key) &&
                memoTile != null && source.equals(memoSource) && now >= memoAt &&
                (allowExpired || now - memoAt < TTL_SECONDS)) {
                return memoTile;
            }
            NearbyWorkCount.read();
            var entry = Storage.getValue("nearby:" + key);
            if (!(entry instanceof Dictionary)) {
                return null;
            }
            var data = entry as Dictionary;
            var fetched = data["at"];
            var tile = data["tile"];
            if (!StoredBusData.storedInRange(fetched, 0, 2147483647) || !validTile(tile) ||
                !(data["g"] instanceof String) ||
                !((data["g"] as String).equals((tile as Dictionary)["g"]))) {
                Storage.deleteValue("nearby:" + key);
                if (memoKey != null && (memoKey as String).equals(key)) {
                    memoKey = null;
                    memoTile = null;
                }
                return null;
            }
            // A tile stored from another source (a changed custom URL, or a
            // record from before the source was kept) is not this source's.
            // Leave it in place: it is replaced when this source's tile is
            // fetched, and it is still valid if the setting is changed back.
            if (!source.equals(data["src"])) {
                return null;
            }
            var fetchedAt = StoredBusData.toStoredNumber(fetched as Object);
            if (!allowExpired && (Time.now().value() - fetchedAt >= TTL_SECONDS ||
                                   Time.now().value() < fetchedAt)) {
                return null;
            }
            normaliseTile(tile as Dictionary);
            memoKey = key;
            memoSource = source;
            memoTile = tile as Dictionary;
            memoAt = fetchedAt;
            return tile as Dictionary;
        } catch (e) {
            return null;
        }
    }

    // Only inspect validated, unexpired tiles already in Storage. A title
    // lookup must never start another network request or Position acquisition.
    function cachedRowsFor(stopId as Number) as Array? {
        NearbyWorkCount.title();
        try {
            if (INDEX_KEY.equals(indexKey) && memoTile != null &&
                currentSource().equals(memoSource) && Time.now().value() >= memoAt &&
                Time.now().value() - memoAt < TTL_SECONDS) {
                var memoRows = (memoTile as Dictionary)["s"] as Array;
                for (var m = 0; m < memoRows.size(); m++) {
                    NearbyWorkCount.iteration();
                    if ((memoRows[m] as Array)[0] == stopId) {
                        return memoRows;
                    }
                }
            }
            NearbyWorkCount.read();
            var stored = Storage.getValue(indexKey);
            if (!(stored instanceof Array)) {
                return null;
            }
            var keys = stored as Array;
            for (var i = keys.size(); i > 0; i--) {
                NearbyWorkCount.iteration();
                var key = keys[i - 1];
                if (!(key instanceof String)) {
                    continue;
                }
                var tile = readCache(key as String, false);
                if (tile == null) {
                    continue;
                }
                var rows = (tile as Dictionary)["s"] as Array;
                for (var j = 0; j < rows.size(); j++) {
                    NearbyWorkCount.iteration();
                    var row = rows[j] as Array;
                    if ((row[0] as Number) == stopId) {
                        return rows;
                    }
                }
            }
        } catch (e) {
            // A malformed or obsolete cache must not prevent favourite pages.
        }
        return null;
    }

    function writeCache(key as String, tile as Dictionary) as Void {
        writeCacheFor(key, tile, currentSource());
    }

    function writeCacheFor(key as String, tile as Dictionary, source as String) as Void {
        memoKey = null;
        memoTile = null;
        // The documented per-value cap is 32 KB; actual object-store capacity
        // varies by device. A tile is <= 4096 UTF-8 bytes on the wire, but
        // parsed objects have overhead. A failed write must not lose the tile
        // just fetched or affect live departures.
        var storageKey = "nearby:" + key;
        try {
            NearbyWorkCount.read();
            var old = Storage.getValue(indexKey);
            var previous = old instanceof Array ? old as Array : [] as Array;
            var keys = [] as Array;
            // Index order is oldest to newest. Retain the most recently used
            // previous tile, not the oldest one being evicted.
            for (var i = previous.size(); i > 0; i--) { NearbyWorkCount.iteration();
                var candidate = previous[i - 1];
                if (candidate instanceof String && !(candidate as String).equals(key) &&
                    keys.size() < 1) {
                    keys.add(candidate);
                }
            }
            storeCacheValue(storageKey, {
                "at" => Time.now().value(), "g" => tile["g"], "tile" => tile,
                "src" => source
            } as PropertyValueType);
            keys.add(key);
            try {
                storeCacheValue(indexKey, keys as PropertyValueType);
            } catch (e) {
                Storage.deleteValue(storageKey);
                return;
            }
            for (var i = 0; i < previous.size(); i++) { NearbyWorkCount.iteration();
                if (previous[i] instanceof String && !(previous[i] as String).equals(key) &&
                    !(previous[i] as String).equals(keys[0])) {
                    Storage.deleteValue("nearby:" + previous[i]);
                }
            }
        } catch (e) {
            // Device store may be full. The fetched response is still usable.
        }
    }

    // Separated so a pure test reader can exercise the write-exception path.
    function storeCacheValue(key as String, value as PropertyValueType) as Void {
        Storage.setValue(key, value);
    }

}
