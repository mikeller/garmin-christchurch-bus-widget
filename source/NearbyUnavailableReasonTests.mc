import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;

(:test, :nearby)
function testNearbyUnavailableReasons(logger as Logger) as Boolean {
    Test.assertEqualMessage(NearbyUnavailableReason.SERVICE_ERROR,
        NearbyUnavailableReason.forTile(200), "malformed 200");
    Test.assertEqualMessage(NearbyUnavailableReason.SERVICE_ERROR,
        NearbyUnavailableReason.forTile(-300), "timeout code");
    Test.assertEqualMessage(NearbyUnavailableReason.OUTSIDE_COVERAGE,
        NearbyUnavailableReason.forTile(-400), "404 mapping");
    Test.assertEqualMessage(NearbyUnavailableReason.OUTSIDE_COVERAGE,
        NearbyUnavailableReason.forTile(404), "404 with a JSON body");
    Test.assertEqualMessage(NearbyUnavailableReason.SERVICE_ERROR,
        NearbyUnavailableReason.forTile(503), "HTTP status");
    Test.assertEqualMessage(NearbyUnavailableReason.NETWORK_ERROR,
        NearbyUnavailableReason.forTile(-104), "connection unavailable");
    Test.assertEqualMessage(WatchUi.loadResource(Rez.Strings.NearbyOutsideCoverageHint),
        NearbyUnavailableReason.hint(NearbyUnavailableReason.OUTSIDE_COVERAGE),
        "coverage has no transport code");
    Test.assertEqualMessage(WatchUi.loadResource(Rez.Strings.NearbyNetworkHint),
        NearbyUnavailableReason.hint(NearbyUnavailableReason.NETWORK_ERROR),
        "network has an actionable hint");
    return true;
}
