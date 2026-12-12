import Toybox.Lang;

// Storage cannot enumerate its keys, so the stop ids that have a cached
// departure record are tracked here, oldest first, to bound their number.
class DepartureCacheIndex {
    static const KEY = "DepartureCacheIndex";
    // Favourites (at most sixteen) and the nearby stops, with room to spare.
    // A record is a few hundred bytes; the whole store is 128 KB on the
    // smallest supported device.
    static const LIMIT = 32;

    // Returns {"keys" => Array<Number> (stopId newest), "evicted" =>
    // Array<Number> (records to delete), "changed" => Boolean}. A persisted
    // index is untrusted: entries that are not integers or repeat are dropped.
    static function update(stored as Object?, stopId as Number, limit as Number) as Dictionary {
        var old = stored instanceof Array ? stored as Array : [] as Array;
        var keys = [] as Array<Number>;
        for (var i = 0; i < old.size(); i++) {
            var entry = old[i];
            if (StoredBusData.isStoredInteger(entry)) {
                var id = StoredBusData.toStoredNumber(entry as Object);
                if (id != stopId && keys.indexOf(id) < 0) {
                    keys.add(id);
                }
            }
        }
        keys.add(stopId);
        var evicted = [] as Array<Number>;
        while (keys.size() > limit) {
            evicted.add(keys[0]);
            keys = keys.slice(1, null) as Array<Number>;
        }
        var changed = keys.size() != old.size() ||
            !StoredBusData.isStoredInteger(old[old.size() - 1]) ||
            StoredBusData.toStoredNumber(old[old.size() - 1] as Object) != stopId;
        return {"keys" => keys, "evicted" => evicted, "changed" => changed};
    }
}
