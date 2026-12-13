import Toybox.Lang;
import Toybox.Time;

// Values in Properties and Storage survive application upgrades. Never cast
// an unvalidated persisted object straight into a page or departure view.
(:glance)
class StoredBusData {
    // A value written as a Number (e.g. Time.Moment.value()) can come back
    // from Storage.getValue() typed as Long instead, even well within
    // 32-bit range; this was observed for "resetTime" via a real
    // Storage.setValue()/getValue() round trip in the SDK 9.3.0 simulator
    // (descentmk1), not yet confirmed on physical hardware. Treat both as
    // the same persisted integer rather than rejecting an otherwise-valid
    // record as malformed.
    static function isStoredInteger(value as Object?) as Boolean {
        return value instanceof Number || value instanceof Long;
    }

    static function toStoredNumber(value as Object) as Number {
        return value instanceof Long ? (value as Long).toNumber() : value as Number;
    }

    // True when value is a stored integer within low..high. A Long is compared
    // as a Long, so a huge value cannot wrap into range when narrowed.
    static function storedInRange(value as Object?, low as Number, high as Number) as Boolean {
        if (value instanceof Long) {
            return (value as Long) >= low.toLong() && (value as Long) <= high.toLong();
        }
        return value instanceof Number && (value as Number) >= low && (value as Number) <= high;
    }

    // Properties may return a Long for an integer, and an optional name may
    // be absent. Never mutate a persisted setting while validating it.
    static function normaliseStop(value as Object?) as Dictionary? {
        if (!(value instanceof Dictionary)) {
            return null;
        }
        var stop = value as Dictionary;
        var rawId = stop["stopId"];
        if (rawId instanceof Long) {
            if ((rawId as Long) < 1000l || (rawId as Long) > 99999l) {
                return null;
            }
        } else if (!(rawId instanceof Number) ||
                   (rawId as Number) < 1000 || (rawId as Number) > 99999) {
            return null;
        }
        var id = toStoredNumber(rawId as Object);
        var rawName = stop["displayName"];
        var name = rawName instanceof String ? rawName as String : "";
        var blank = true;
        for (var i = 0; i < name.length(); i++) {
            if (" \t\r\n".find(name.substring(i, i + 1)) == null) {
                blank = false;
                break;
            }
        }
        if (blank) {
            name = "";
        } else if (name.length() > 32) {
            name = name.substring(0, 32) as String;
        }
        return {"stopId" => id, "displayName" => name};
    }

    static function validStop(value as Object?) as Boolean {
        return normaliseStop(value) != null;
    }

    // Keep only the first sixteen usable favourites in memory. Duplicate
    // IDs are deliberately left to the existing getStopsProperty() path.
    static function normaliseStops(value as Object?) as Array<Dictionary> {
        var clean = [] as Array<Dictionary>;
        if (value instanceof Array) {
            var entries = value as Array;
            for (var i = 0; i < entries.size() && clean.size() < 16; i++) {
                var stop = normaliseStop(entries[i]);
                if (stop != null) {
                    clean.add(stop as Dictionary);
                }
            }
        }
        return clean;
    }

    static function validLastStop(value as Object?, favourites as Array<Dictionary>) as Boolean {
        if (!(value instanceof Dictionary)) {
            return false;
        }
        var entry = value as Dictionary;
        // An epoch time is narrowed to a Number before use. A Long outside
        // that range is corrupt: reject it instead of letting it wrap.
        if (entry["resetTime"] != null &&
            !storedInRange(entry["resetTime"], -2147483647, 2147483647)) {
            return false;
        }
        // Storage can return a saved Number as a Long (see isStoredInteger()).
        if (entry["stopId"] != null) {
            return storedInRange(entry["stopId"], 1000, 99999);
        }
        return storedInRange(entry["stopIndex"], 0, favourites.size() - 1);
    }

    static function validDeparture(value as Object?) as Boolean {
        return departureExpiry(value) != null;
    }

    // The expiry of a stored departure record that validDeparture() accepts,
    // null for one it rejects. ValidUntil is parsed here, once: a caller that
    // needs the expiry as well as the verdict takes it from here, not from a
    // second parse of the text.
    static function departureExpiry(value as Object?) as Moment? {
        if (!(value instanceof Dictionary)) {
            return null;
        }
        var data = value as Dictionary;
        // An expiry that cannot be parsed would be treated as stale yet still
        // returned by an expiry-ignoring read, so reject it here.
        var expires = data["ValidUntil"] instanceof String ?
            Utils.parseIsoDate(data["ValidUntil"] as String) : null;
        if (expires == null) {
            return null;
        }
        var visits = data["MonitoredStopVisit"];
        if (visits instanceof Array) {
            for (var i = 0; i < (visits as Array).size(); i++) {
                var visit = (visits as Array)[i];
                if (!(visit instanceof Dictionary)) {
                    return null;
                }
                var row = visit as Dictionary;
                if (!(row["ExpectedDepartureTime"] instanceof String) ||
                    !(row["VehicleAtStop"] instanceof Boolean) ||
                    !(row["PublishedLineName"] instanceof String) ||
                    !(row["DestinationName"] instanceof String)) {
                    return null;
                }
            }
            return expires;
        }
        var error = data["ErrorCondition"];
        if (error instanceof Dictionary) {
            var keys = (error as Dictionary).keys();
            for (var i = 0; i < keys.size(); i++) {
                var detail = (error as Dictionary)[keys[i]];
                if ("Description".equals(keys[i])) {
                    if (!(detail instanceof String)) {
                        return null;
                    }
                } else if (!(detail instanceof Dictionary) ||
                    !((detail as Dictionary)["ErrorText"] instanceof String)) {
                    return null;
                }
            }
            return expires;
        }
        return null;
    }

    (:nearby)
    static function validNearbyResult(value as Object?) as Boolean {
        if (!(value instanceof Dictionary)) {
            return false;
        }
        var result = value as Dictionary;
        if (!storedInRange(result["at"], -2147483647, 2147483647) ||
            !(result["stops"] instanceof Array)) {
            return false;
        }
        var rows = result["stops"] as Array;
        for (var i = 0; i < rows.size(); i++) {
            if (!(rows[i] instanceof Array) || (rows[i] as Array).size() != 3) {
                return false;
            }
            var row = rows[i] as Array;
            // Stop id and distance may come back from Storage as Long.
            if (!storedInRange(row[0], 1000, 99999) || !(row[1] instanceof String) ||
                !storedInRange(row[2], 0, 2147483647)) {
                return false;
            }
        }
        return true;
    }
}
