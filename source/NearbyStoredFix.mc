import Toybox.Lang;
import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Time;
import Toybox.Position;

(:nearby)
class NearbyStoredFix {
    static const KEY = "nearby:fix";
    static const VERSION = 1;

    static function valid(value as Object?, now as Number) as Boolean {
        if (!(value instanceof Dictionary)) {
            return false;
        }
        var fix = value as Dictionary;
        // Storage can return a saved Number as a Long. Every range below is
        // checked with the Long value, so narrowing in normalise() is safe.
        if (!StoredBusData.storedInRange(fix["v"], VERSION, VERSION) ||
            !StoredBusData.storedInRange(fix["lat"], -9000000, 9000000) ||
            !StoredBusData.storedInRange(fix["lon"], -18000000, 18000000) ||
            !StoredBusData.storedInRange(fix["at"], 0, now + 86400)) {
            return false;
        }
        var savedAt = fix["savedAt"];
        var unknown = fix["unknown"];
        var quality = fix["quality"];
        return (savedAt == null || StoredBusData.storedInRange(savedAt, 0, now + 86400)) &&
            (unknown == null || unknown instanceof Boolean) &&
            (quality == null || StoredBusData.storedInRange(quality,
                Position.QUALITY_NOT_AVAILABLE, Position.QUALITY_GOOD));
    }

    // Returns a copy of a valid stored fix in which every integer is a
    // Number, so later code can cast the fields without checking again.
    static function normalise(fix as Dictionary) as Dictionary {
        var result = {} as Dictionary;
        var keys = fix.keys();
        for (var i = 0; i < keys.size(); i++) {
            var value = fix[keys[i]];
            result[keys[i]] = value instanceof Long ?
                StoredBusData.toStoredNumber(value as Object) : value;
        }
        return result;
    }

    static function choose(fromDevice as Dictionary?, stored as Dictionary?,
                           now as Number) as Dictionary? {
        var deviceValid = valid(fromDevice, now);
        var storedValid = valid(stored, now);
        if (!deviceValid) {
            return storedValid ? stored : null;
        }
        if (storedValid) {
            var deviceUnknown = (fromDevice as Dictionary)["unknown"] == true;
            var storedUnknown = (stored as Dictionary)["unknown"] == true;
            if (deviceUnknown != storedUnknown) {
                return deviceUnknown ? stored : fromDevice;
            }
        }
        if (!storedValid || (fromDevice as Dictionary)["at"] >= (stored as Dictionary)["at"]) {
            return fromDevice;
        }
        return stored;
    }

    // Whether a fix received while one is already in use should replace it. A
    // fix of unknown age is stamped with the current time, so it must not win
    // on that stamp: a known-age fix beats an unknown one, an unknown one never
    // replaces a known one, and only equal kinds compare their timestamps.
    static function replaces(haveFix as Boolean, currentUnknown as Boolean, currentAt as Number,
                             candidateUnknown as Boolean, candidateAt as Number) as Boolean {
        if (!haveFix) {
            return true;
        }
        if (candidateUnknown != currentUnknown) {
            return currentUnknown;
        }
        return candidateAt >= currentAt;
    }

    static function shouldWrite(previous as Dictionary?, candidate as Dictionary,
                                now as Number) as Boolean {
        if (!valid(candidate, now)) {
            return false;
        }
        if (!valid(previous, now)) {
            return true;
        }
        var old = previous as Dictionary;
        if (candidate["unknown"] == true && old["unknown"] != true) {
            return false;
        }
        var lastWrite = old["savedAt"] instanceof Number ?
            old["savedAt"] as Number : old["at"] as Number;
        if (now < lastWrite || now - lastWrite < 60) {
            return false;
        }
        if ((candidate["at"] as Number) <= (old["at"] as Number)) {
            return false;
        }
        var moved = NearbyStopMaths.movedMoreThan(candidate["lat"] as Number,
            candidate["lon"] as Number, old["lat"] as Number, old["lon"] as Number, 100);
        return moved || now - (old["at"] as Number) > 600;
    }

    // The first callback in a short widget session must not inherit the
    // previous session's one-minute write throttle.
    static function shouldWriteNewer(previous as Dictionary?, candidate as Dictionary,
                                     now as Number) as Boolean {
        if (!valid(candidate, now)) {
            return false;
        }
        if (!valid(previous, now)) {
            return true;
        }
        var old = previous as Dictionary;
        if (candidate["unknown"] == true) {
            return false;
        }
        return old["unknown"] == true ||
            (candidate["at"] as Number) > (old["at"] as Number);
    }

    static function read(now as Number) as Dictionary? {
        try {
            NearbyWorkCount.read();
            var stored = Storage.getValue(KEY);
            return valid(stored, now) ? normalise(stored as Dictionary) : null;
        } catch (e) {
            return null;
        }
    }

    static function save(candidate as Dictionary, now as Number) as Void {
        try {
            if (shouldWrite(read(now), candidate, now)) {
                candidate["savedAt"] = now;
                SafeStorage.set(KEY, candidate as PropertyValueType);
            }
        } catch (e) {
            // A failed write must not prevent live location updates.
        }
    }

    static function saveNewer(candidate as Dictionary, now as Number) as Void {
        try {
            if (shouldWriteNewer(read(now), candidate, now)) {
                candidate["savedAt"] = now;
                SafeStorage.set(KEY, candidate as PropertyValueType);
            }
        } catch (e) {
            // Storage failures must not block a live location update.
        }
    }
}
