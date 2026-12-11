import Toybox.Lang;
import Toybox.Time;

// A departure is shared only when both the published line and destination
// match exactly. Unknown, empty and error responses do not establish coverage.
(:nearby)
class NearbyDepartureCoverage {
    static const MAX_VISITS = 32;
    static const MAX_SESSION_KEYS = 32;
    // How long past the end of the response that last listed it a key goes on
    // covering. A provider is requested again only once its cached response
    // has expired, at the first refresh tick (Constants.REFRESH_DELAY_S, 10 s)
    // after that, and the request can take up to DEPARTURE_TIMEOUT_S (15 s);
    // with up to 21 pages and eight requests per cycle a stop can also wait
    // two or three cycles for its turn. So the gap between a response expiring
    // and the next one is at most about 45 s, and 90 s leaves twice that, so a
    // service that is still listed never lapses between two normal responses.
    static const LAPSE_GRACE_S = 90;

    static function keys(data as Dictionary?) as Array? {
        var parsed = parse(data);
        return parsed == null ? null : (parsed as Array)[0] as Array;
    }

    // The epoch by key at which each key of a usable response stops covering,
    // or null: min(latest departure listed for the key, ValidUntil + the
    // grace). A missing or unparsable ValidUntil leaves just the departure,
    // which can only make a key last as long as it did before, never longer.
    static function lapseTimes(data as Dictionary?) as Dictionary? {
        var parsed = parse(data);
        return parsed == null ? null : (parsed as Array)[1] as Dictionary;
    }

    // The latest epoch up to which a response keeps a key covering.
    private static function validityBound(data as Dictionary) as Number {
        var until = data["ValidUntil"];
        if (!(until instanceof String)) {
            return NO_EXPIRY;
        }
        try {
            var moment = Utils.parseIsoDate(until as String);
            if (moment == null) {
                return NO_EXPIRY;
            }
            var value = (moment as Time.Moment).value();
            // Never let the sum wrap a 32-bit Number.
            return value > NO_EXPIRY - LAPSE_GRACE_S ? NO_EXPIRY : value + LAPSE_GRACE_S;
        } catch (e) {
            return NO_EXPIRY;
        }
    }

    // [keys, lapse epoch by key] for the live visits of a usable response, or
    // null. See lapseTimes().
    private static function parse(data as Dictionary?) as Array? {
        if (data == null || data["ErrorCondition"] != null) {
            return null;
        }
        var visits = data["MonitoredStopVisit"];
        if (!(visits instanceof Array) || (visits as Array).size() == 0 ||
            (visits as Array).size() > MAX_VISITS) {
            return null;
        }
        var result = [] as Array;
        var seen = {} as Dictionary<String, Number>;
        for (var i = 0; i < (visits as Array).size(); i++) {
            NearbyWorkCount.iteration();
            NearbyWorkCount.visit();
            var visit = (visits as Array)[i];
            if (!(visit instanceof Dictionary)) {
                return null;
            }
            var rawLine = (visit as Dictionary)["PublishedLineName"];
            var rawDestination = (visit as Dictionary)["DestinationName"];
            var departure = (visit as Dictionary)["ExpectedDepartureTime"];
            if (!(rawLine instanceof String) || !(rawDestination instanceof String) ||
                !(departure instanceof String)) {
                return null;
            }
            // Validate the text fields of every visit, including one that has
            // departed: a malformed visit makes the whole response unusable.
            var line = trimField(rawLine as String);
            var destination = trimField(rawDestination as String);
            if (line.length() == 0 || destination.length() == 0) {
                return null;
            }
            var epoch = 0;
            try {
                var departureTime = Utils.parseIsoDate(departure as String);
                if (departureTime == null) {
                    return null;
                }
                epoch = (departureTime as Time.Moment).value();
                // The display omits departed visits. They must not supply a
                // unique key that keeps an otherwise redundant stop visible,
                // nor cover another stop that still has live departures.
                if ((departureTime as Time.Moment).compare(Time.now()) < 0) {
                    continue;
                }
            } catch (e) {
                return null;
            }
            // Length-prefix the first field so any punctuation in either
            // field remains unambiguous. Do not case-fold or truncate names.
            var key = line.length().toString() + ":" + line + destination;
            if (!seen.hasKey(key)) {
                seen[key] = epoch;
                result.add(key);
            } else if (epoch > seen[key]) {
                seen[key] = epoch;
            }
        }
        // A valid response containing only departed visits is equivalent to
        // no live coverage. Keep the stop rather than treating an empty key
        // set as proof that another stop covers it.
        if (result.size() == 0) {
            return null;
        }
        var bound = validityBound(data as Dictionary);
        for (var k = 0; k < result.size(); k++) {
            NearbyWorkCount.iteration();
            var resultKey = result[k] as String;
            if ((seen[resultKey] as Number) > bound) {
                seen[resultKey] = bound;
            }
        }
        return [result, seen] as Array;
    }

    // Monkey C String has no trim(). Keep the source fields unchanged, and
    // normalise only surrounding whitespace before making a coverage key.
    private static function trimField(value as String) as String {
        var start = 0;
        var end = value.length();
        while (start < end && " \t\n\r\f".find(value.substring(start, start + 1)) != null) {
            start++;
        }
        while (end > start && " \t\n\r\f".find(value.substring(end - 1, end)) != null) {
            end--;
        }
        return value.substring(start, end);
    }

    // Entry index 2 holds accumulated keys, index 6 their membership
    // dictionary, and index 7 a sticky overflow flag. Never use an incomplete
    // union to suppress a stop after the per-session cap is exceeded.
    static function observe(entry as Array, data as Dictionary?) as Boolean {
        if (entry[7] == true) {
            return false;
        }
        if (data != null && data["ErrorCondition"] == null) {
            var visits = data["MonitoredStopVisit"];
            if (visits instanceof Array && (visits as Array).size() > MAX_VISITS) {
                return overflow(entry);
            }
        }
        var fresh = parse(data);
        if (fresh == null) {
            // An invalid, empty or error response cannot substantiate even
            // previously observed coverage for this stop. Retain it until
            // a valid response supplies keys again.
            var hadKeys = entry[2] != null;
            entry[2] = null;
            entry[6] = {} as Dictionary<String, Number>;
            return hadKeys;
        }
        return mergeKeys(entry, (fresh as Array)[0] as Array, (fresh as Array)[1] as Dictionary);
    }

    // A cache-hit callback may fire synchronously during page construction.
    // Only completed network responses are observed here; the cache seeder
    // handles cache hits outside the tile/display callback.
    static function observeResponse(candidates as Array, favourites as Array,
                                    id as Number, data as Dictionary?,
                                    completed as Boolean, stale as Boolean,
                                    live as Boolean) as Boolean {
        if (!completed || !live) {
            return false;
        }
        for (var group = 0; group < 2; group++) {
            var entries = group == 0 ? candidates : favourites;
            for (var i = 0; i < entries.size(); i++) {
                var entry = entries[i] as Array;
                if (entry[0] == id) {
                    entry[8] = true;
                    return observe(entry, stale || expired(data) ? null : data);
                }
            }
        }
        return false;
    }

    // A response whose own validity has already ended is not live data, even
    // when the service delivered it just now (for example with a skewed
    // clock): a fresh-only cache read would reject it as well. Treat it like a
    // stale one, so it cannot establish coverage. A missing or unparsable
    // ValidUntil is also treated as expired.
    private static function expired(data as Dictionary?) as Boolean {
        if (data == null || !(data["ValidUntil"] instanceof String)) {
            return true;
        }
        var until = Utils.parseIsoDate(data["ValidUntil"] as String);
        return until == null || (until as Time.Moment).lessThan(Time.now());
    }

    private static function overflow(entry as Array) as Boolean {
        entry[2] = null;
        entry[6] = {} as Dictionary<String, Number>;
        entry[7] = true;
        return true;
    }

    // Entry index 6 maps each accumulated key to the epoch at which it stops
    // covering another stop: min(its latest listed departure, ValidUntil +
    // LAPSE_GRACE_S) as set by the latest response that listed it. A key that
    // a later response no longer lists keeps that time and lapses at it.
    // A key without a recorded time (a hand-built entry) does not expire.
    static const NO_EXPIRY = 2147483647;

    private static function liveUntil(index as Dictionary<String, Number>?, key as String) as Number {
        return index != null && (index as Dictionary).hasKey(key) ?
            (index as Dictionary)[key] as Number : NO_EXPIRY;
    }

    // Merge only completed responses; a no-info response cannot revoke
    // already observed keys unless the response exceeds the safety bound.
    // Keys whose departures have all left are dropped first: they no longer
    // cover anything, so they must not keep occupying the session cap either.
    // A key seen again takes the lapse time of that response, replacing the
    // earlier one rather than keeping the later of the two.
    static function mergeInto(entry as Array, fresh as Array?) as Boolean {
        return mergeKeys(entry, fresh, null);
    }

    static function mergeKeys(entry as Array, fresh as Array?, times as Dictionary?) as Boolean {
        if (fresh == null || entry[7] == true) {
            return false;
        }
        var now = Time.now().value();
        var changed = false;
        var old = entry[2] as Array?;
        var index = entry[6] as Dictionary<String, Number>;
        var accumulated = [] as Array;
        var kept = {} as Dictionary<String, Number>;
        if (old != null) {
            for (var o = 0; o < (old as Array).size(); o++) {
                NearbyWorkCount.iteration();
                var oldKey = (old as Array)[o] as String;
                var until = liveUntil(index, oldKey);
                if (until >= now) {
                    accumulated.add(oldKey);
                    kept[oldKey] = until;
                } else {
                    // A key lapsing changes what the stop covers, even when
                    // the response adds no key: the caller must reselect.
                    changed = true;
                }
            }
        }
        for (var i = 0; i < (fresh as Array).size(); i++) {
            NearbyWorkCount.iteration();
            var key = (fresh as Array)[i] as String;
            var until = times != null && (times as Dictionary).hasKey(key) ?
                (times as Dictionary)[key] as Number : NO_EXPIRY;
            if (!kept.hasKey(key)) {
                if (accumulated.size() >= MAX_SESSION_KEYS) {
                    return overflow(entry);
                }
                accumulated.add(key);
                kept[key] = until;
                changed = true;
            } else {
                kept[key] = until;
            }
        }
        entry[2] = accumulated;
        entry[6] = kept;
        return changed;
    }

    // entries: [stop code, distance squared, accumulated keys or null, ...].
    // Favourites are only providers if strictly closer than the candidate.
    // The first n+3 non-favourites (at most eight) are considered. Incomplete
    // data stays visible and cannot hide another stop.
    static function select(entries as Array, favourites as Array, n as Number) as Array {
        return split(entries, favourites, n)[0] as Array;
    }

    // [selected, coverageDropped]. Do not label stops beyond the page limit
    // as dropped: their departure keys were never evaluated for coverage.
    static function split(entries as Array, favourites as Array, n as Number) as Array {
        var selected = [] as Array;
        var dropped = [] as Array;
        if (n <= 0) {
            return [selected, dropped];
        }
        var limit = n + 3;
        if (limit > 8) {
            limit = 8;
        }
        var now = Time.now().value();
        var covered = {} as Dictionary<String, Boolean>;
        // Keys of the selected stops at the current distance. They become
        // cover only for strictly farther stops: a tie broken by stop code
        // does not make one stop closer than the other.
        var pending = {} as Dictionary<String, Boolean>;
        var groupDistance = -1l;
        var considered = 0;
        var folded = {} as Dictionary<Number, Boolean>;
        for (var i = 0; i < entries.size() && considered < limit && selected.size() < n; i++) {
            NearbyWorkCount.iteration();
            var entry = entries[i] as Array;
            var isFavourite = entry[3] == true;
            if (isFavourite) {
                continue;
            }
            considered++;
            if ((entry[1] as Long) > groupDistance) {
                var pendingKeys = pending.keys();
                for (var p = 0; p < pendingKeys.size(); p++) {
                    NearbyWorkCount.iteration();
                    covered[pendingKeys[p] as String] = true;
                }
                pending = {} as Dictionary<String, Boolean>;
                groupDistance = entry[1] as Long;
            }
            var candidateKeys = entry[2] as Array?;
            var allCovered = candidateKeys != null && (candidateKeys as Array).size() > 0 &&
                entry[7] != true;
            var candidateIndex = entry[6] as Dictionary<String, Number>?;
            var liveKeys = 0;
            if (candidateKeys != null) {
                for (var f = 0; f < favourites.size(); f++) {
                    NearbyWorkCount.iteration();
                    var favourite = favourites[f] as Array;
                    if ((favourite[1] as Long) < (entry[1] as Long) &&
                        folded[f] != true) {
                        var provider = favourite[2] as Array?;
                        if (provider != null && favourite[7] != true) {
                            add(covered, provider as Array,
                                favourite[6] as Dictionary<String, Number>?, now);
                        }
                        folded[f] = true;
                    }
                }
                for (var k = 0; k < (candidateKeys as Array).size(); k++) {
                    NearbyWorkCount.iteration();
                    var candidateKey = (candidateKeys as Array)[k] as String;
                    // A key whose departure has left is not a service this
                    // stop still offers, so it needs no cover (and cannot
                    // make the stop redundant on its own).
                    if (liveUntil(candidateIndex, candidateKey) < now) {
                        continue;
                    }
                    liveKeys++;
                    if (!covered.hasKey(candidateKey)) {
                        allCovered = false;
                        break;
                    }
                }
                if (liveKeys == 0) {
                    allCovered = false;
                }
            }
            if (!allCovered) {
                selected.add(entry);
                if (candidateKeys != null && entry[7] != true) {
                    add(pending, candidateKeys as Array, candidateIndex, now);
                }
            } else {
                dropped.add(entry);
            }
        }
        return [selected, dropped];
    }

    // Only a key whose latest observed departure has not yet left covers.
    private static function add(covered as Dictionary<String, Boolean>, keys as Array,
                                index as Dictionary<String, Number>?, now as Number) as Void {
        for (var i = 0; i < keys.size(); i++) {
            NearbyWorkCount.iteration();
            var key = keys[i] as String;
            if (liveUntil(index, key) >= now) {
                covered[key] = true;
            }
        }
    }
}
