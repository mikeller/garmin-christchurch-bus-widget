import Toybox.Lang;
import Toybox.Application.Storage;

// Thin wrapper over the object store so a test can substitute a failing one.
class StorageOps {
    function initialize() {
    }

    function write(key as Storage.KeyType, value as Storage.ValueType) as Void {
        Storage.setValue(key, value);
    }

    function clear() as Void {
        Storage.clearValues();
    }
}

// Storage.setValue() throws once the object store is full (128 KB on the
// Descent Mk1) and a throw out of a page-change or timer callback ends the
// widget. Everything kept in Storage is a cache or a convenience that can be
// rebuilt, so a failed write must never be fatal.
class SafeStorage {
    // Stores the value and returns true, or returns false. Never throws.
    static function set(key as Storage.KeyType, value as Storage.ValueType) as Boolean {
        return setVia(new StorageOps(), key, value);
    }

    static function setVia(ops as StorageOps, key as Storage.KeyType,
                           value as Storage.ValueType) as Boolean {
        try {
            ops.write(key, value);
            return true;
        } catch (e) {
            if (!(e instanceof Lang.StorageFullException)) {
                return false;
            }
        }
        // The store is full. Every entry is rebuildable (departure and tile
        // caches, the remembered stop and the last fix), so free all of it
        // and retry once rather than leave the widget unable to save anything.
        try {
            ops.clear();
            ops.write(key, value);
            return true;
        } catch (e) {
            return false;
        }
    }
}
