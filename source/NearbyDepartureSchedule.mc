import Toybox.Lang;

// Pure request order. Entries are [stop ID, favourite, last attempt time].
// Older attempts take precedence; favourites break ties. The visible stale
// page goes first. Proximity in cycling order breaks remaining ties.
//
// This runs inside the refresh tick, so its cost is bounded by the page count
// and the cap, not by their product times the number already chosen: every
// entry is looked at once to find its best duplicate, and then once more to
// place it among the (at most cap) chosen indexes. The order is the one a
// repeated search for the best remaining entry gives (the test keeps that
// search as its reference).
(:nearby)
class NearbyDepartureSchedule {
    static function choose(entries as Array, current as Number, cap as Number,
                           inFlight as Array<Number>, currentStale as Boolean) as Array<Number> {
        var chosen = [] as Array<Number>;
        var count = entries.size();
        if (count == 0 || cap <= 0) {
            return chosen;
        }
        var firstId = null as Number?;
        if (currentStale && current >= 0 && current < count) {
            var id = (entries[current] as Array)[0] as Number?;
            if (id != null && !isInFlight(inFlight, id as Number)) {
                chosen.add(current);
                firstId = id;
            }
        }
        // The best entry for each stop, in cycling order. A stop listed twice
        // can be chosen once, and only ever through its best entry.
        var bestByStop = {} as Dictionary<Number, Number>;
        for (var step = 0; step < count; step++) {
            NearbyWorkCount.iteration();
            var index = (current + step) % count;
            var entry = entries[index] as Array;
            var id = entry[0] as Number?;
            if (id == null || id == firstId || isInFlight(inFlight, id as Number)) {
                continue;
            }
            var held = bestByStop[id] as Number?;
            if (held == null || better(entry, entries[held] as Array)) {
                bestByStop[id] = index;
            }
        }
        // Insertion into a list ordered by age, then favourite, then cycling
        // order (an equal entry goes after the ones held). It never holds
        // more than the cap allows, so a worse entry is not placed at all.
        var ranked = [] as Array<Number>;
        var room = cap - chosen.size();
        for (var step = 0; room > 0 && step < count; step++) {
            NearbyWorkCount.iteration();
            var index = (current + step) % count;
            var entry = entries[index] as Array;
            var id = entry[0] as Number?;
            if (id == null || bestByStop[id] != index) {
                continue;
            }
            var at = ranked.size();
            if (at < room) {
                ranked.add(index);
            } else if (better(entry, entries[ranked[at - 1]] as Array)) {
                at--;
            } else {
                continue;
            }
            while (at > 0 && better(entry, entries[ranked[at - 1]] as Array)) {
                ranked[at] = ranked[at - 1];
                at--;
            }
            ranked[at] = index;
        }
        for (var r = 0; r < ranked.size(); r++) {
            chosen.add(ranked[r]);
        }
        return chosen;
    }

    // True when entry is strictly better than other: an older attempt, or the
    // same age and a favourite against a stop that is not one.
    private static function better(entry as Array, other as Array) as Boolean {
        var age = entry[2] as Number;
        var otherAge = other[2] as Number;
        return age < otherAge ||
            (age == otherAge && entry[1] == true && other[1] != true);
    }

    private static function isInFlight(inFlight as Array<Number>, id as Number) as Boolean {
        for (var i = 0; i < inFlight.size(); i++) {
            NearbyWorkCount.iteration();
            if (inFlight[i] == id) {
                return true;
            }
        }
        return false;
    }
}
