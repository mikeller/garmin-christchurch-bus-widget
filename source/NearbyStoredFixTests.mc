import Toybox.Lang;
import Toybox.Test;

(:test, :nearby)
function testNearbyStoredFixPolicy(logger as Logger) as Boolean {
    var now = 10000;
    var old = {"v" => 1, "lat" => -4353100, "lon" => 17263700,
               "at" => 9300, "savedAt" => 9400};
    var latest = {"v" => 1, "lat" => -4353100, "lon" => 17263700, "at" => 9900};
    Test.assertMessage(NearbyStoredFix.valid(old, now), "valid E5");
    Test.assertMessage(!NearbyStoredFix.valid(null, now), "missing");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => "bad",
        "lon" => 17263700, "at" => now}, now), "garbage latitude");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => -9100000,
        "lon" => 17263700, "at" => now}, now), "latitude range");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => -4353100,
        "lon" => 18100000, "at" => now}, now), "longitude range");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 2, "lat" => -4353100,
        "lon" => 17263700, "at" => now}, now), "version");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => -4353100,
        "lon" => 17263700, "at" => -1}, now), "negative time");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => -4353100,
        "lon" => 17263700, "at" => now + 86401}, now), "future time");
    Test.assertMessage(NearbyStoredFix.choose(old, latest, now) == latest, "new device fix");
    Test.assertMessage(NearbyStoredFix.choose(latest, old, now) == latest, "new stored fix");
    Test.assertMessage(NearbyStoredFix.choose(null, old, now) == old, "only stored");
    Test.assertMessage(NearbyStoredFix.choose(latest, null, now) == latest, "only device");
    Test.assertMessage(NearbyStoredFix.choose(null, null, now) == null, "both missing");
    var stale = {"v" => 1, "lat" => -4353100, "lon" => 17263700, "at" => 100};
    Test.assertMessage(NearbyStoredFix.choose(stale, old, now) == old, "both stale");
    var unknown = {"v" => 1, "lat" => -4353100, "lon" => 17263700,
                   "at" => now, "unknown" => true} as Dictionary;
    Test.assertMessage(NearbyStoredFix.choose(unknown, old, now) == old,
        "unknown age cannot override known older timestamp");
    Test.assertMessage(NearbyStoredFix.choose(old, unknown, now) == old,
        "known system fix beats unknown stored timestamp");
    Test.assertMessage(!NearbyStoredFix.shouldWrite(old, unknown, now),
        "unknown age cannot overwrite known fix");
    Test.assertMessage(NearbyStoredFix.choose(latest, old, now) == latest,
        "newer system fix wins over older stored fix");
    Test.assertMessage(!NearbyStoredFix.shouldWrite(old, latest, 9459), "minute limit");
    Test.assertMessage(NearbyStoredFix.shouldWriteNewer(old, latest, 9459),
        "first fresh callback bypasses previous session throttle");
    Test.assertMessage(!NearbyStoredFix.shouldWriteNewer(latest, old, now),
        "older last-known fix cannot overwrite new stored fix");
    Test.assertMessage(!NearbyStoredFix.shouldWriteNewer(old, unknown, now),
        "unknown age cannot replace known fix at exit");
    Test.assertMessage(NearbyStoredFix.shouldWriteNewer(unknown, latest, now),
        "known timestamp replaces unknown stored fix");
    Test.assertMessage(!NearbyStoredFix.shouldWriteNewer(latest, latest, now),
        "repeated short launch does not rewrite identical fix");
    Test.assertMessage(NearbyStoredFix.shouldWrite(old, latest, now), "older than ten minutes");
    var moved = {"v" => 1, "lat" => -4352000, "lon" => 17263700, "at" => 9900};
    Test.assertMessage(NearbyStoredFix.shouldWrite(old, moved, now), "moved over 100 m");
    old["at"] = 9700;
    Test.assertMessage(!NearbyStoredFix.shouldWrite(old, latest, now), "same place recent fix");
    Test.assertMessage(!NearbyStoredFix.shouldWrite(old, old, now), "do not rewrite same fix");
    Test.assertEqualMessage(-4353100, NearbyStopMaths.toE5(
        (-4353100).toDouble() / 100000.0d), "E5 latitude round trip");
    Test.assertEqualMessage(17263700, NearbyStopMaths.toE5(
        17263700.toDouble() / 100000.0d), "E5 longitude round trip");
    return true;
}

(:test, :nearby)
function testNearbyStoredFixAcceptsLongIntegers(logger as Logger) as Boolean {
    var now = 10000;
    var stored = {"v" => 1l, "lat" => -4353100l, "lon" => 17263700l, "at" => 9900l,
                  "savedAt" => 9950l, "quality" => 3l, "unknown" => false} as Dictionary;
    Test.assertMessage(NearbyStoredFix.valid(stored, now), "Long fields are valid");
    var fix = NearbyStoredFix.normalise(stored);
    Test.assertMessage(NearbyStoredFix.valid(fix, now), "normalised fix is valid");
    var keys = ["v", "lat", "lon", "at", "savedAt", "quality"] as Array<String>;
    for (var i = 0; i < keys.size(); i++) {
        Test.assertMessage(fix[keys[i]] instanceof Number, "Number " + keys[i]);
    }
    Test.assertEqualMessage(-4353100, fix["lat"], "latitude value kept");
    Test.assertEqualMessage(false, fix["unknown"], "other values kept");
    Test.assertMessage(stored["lat"] instanceof Long, "source is not modified");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => -4353100l + 4294967296l,
        "lon" => 17263700, "at" => now}, now), "a huge Long is out of range");
    Test.assertMessage(!NearbyStoredFix.valid({"v" => 1, "lat" => -4353100.0,
        "lon" => 17263700, "at" => now}, now), "a Float is not an integer");
    return true;
}

(:test, :nearby)
function testNearbyLiveFixPrecedence(logger as Logger) as Boolean {
    Test.assertMessage(NearbyStoredFix.replaces(false, false, 0, true, 500),
        "any fix is accepted when none is in use");
    Test.assertMessage(!NearbyStoredFix.replaces(true, false, 100, true, 500),
        "an unknown-age fix stamped later cannot replace a known one");
    Test.assertMessage(NearbyStoredFix.replaces(true, true, 500, false, 100),
        "a known-age fix replaces an unknown one even with an earlier stamp");
    Test.assertMessage(NearbyStoredFix.replaces(true, false, 100, false, 100),
        "an equal timestamp is accepted");
    Test.assertMessage(!NearbyStoredFix.replaces(true, false, 100, false, 99),
        "an older known fix is rejected");
    Test.assertMessage(NearbyStoredFix.replaces(true, true, 100, true, 500),
        "two unknown-age fixes compare their stamps");
    return true;
}
