import Toybox.Lang;
import Toybox.Test;
import Toybox.Application.Storage;

// A substitute store whose first `failures` writes throw `error`.
(:debug)
class FailingStorageOps extends StorageOps {
    var failures as Number;
    var full as Boolean;
    var clearFails as Boolean = false;
    var writes as Number = 0;
    var clears as Number = 0;
    var stored as Object? = null;

    function initialize(failures as Number, full as Boolean) {
        StorageOps.initialize();
        self.failures = failures;
        self.full = full;
    }

    function write(key as Storage.KeyType, value as Storage.ValueType) as Void {
        writes++;
        if (failures > 0) {
            failures--;
            if (full) {
                throw new Lang.StorageFullException("full");
            }
            throw new Lang.UnexpectedTypeException("type", null, null);
        }
        stored = value;
    }

    function clear() as Void {
        clears++;
        if (clearFails) {
            throw new Lang.Exception();
        }
    }
}

(:test)
function testSafeStorageWritesWithoutClearing(logger as Logger) as Boolean {
    var ops = new FailingStorageOps(0, true);
    Test.assertMessage(SafeStorage.setVia(ops, "k", 7), "stored");
    Test.assertEqualMessage(1, ops.writes, "one write");
    Test.assertEqualMessage(0, ops.clears, "nothing cleared");
    Test.assertEqualMessage(7, ops.stored, "value");
    return true;
}

(:test)
function testSafeStorageRecoversFromFullStore(logger as Logger) as Boolean {
    var ops = new FailingStorageOps(1, true);
    Test.assertMessage(SafeStorage.setVia(ops, "k", 7), "stored after clearing");
    Test.assertEqualMessage(2, ops.writes, "retried once");
    Test.assertEqualMessage(1, ops.clears, "cleared once");
    Test.assertEqualMessage(7, ops.stored, "value");
    return true;
}

(:test)
function testSafeStorageNeverThrowsWhenStillFull(logger as Logger) as Boolean {
    var ops = new FailingStorageOps(5, true);
    Test.assertMessage(!SafeStorage.setVia(ops, "k", 7), "reported failure");
    Test.assertEqualMessage(2, ops.writes, "no further retries");
    Test.assertEqualMessage(1, ops.clears, "cleared once");

    ops = new FailingStorageOps(1, true);
    ops.clearFails = true;
    Test.assertMessage(!SafeStorage.setVia(ops, "k", 7), "clear failure contained");
    Test.assertEqualMessage(1, ops.writes, "no write after a failed clear");
    return true;
}

(:test)
function testSafeStorageKeepsDataOnOtherErrors(logger as Logger) as Boolean {
    var ops = new FailingStorageOps(1, false);
    Test.assertMessage(!SafeStorage.setVia(ops, "k", 7), "reported failure");
    Test.assertEqualMessage(0, ops.clears, "unrelated error must not wipe the store");
    Test.assertEqualMessage(1, ops.writes, "no retry");
    return true;
}
