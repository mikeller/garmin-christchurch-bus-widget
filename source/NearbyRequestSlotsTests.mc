import Toybox.Lang;
import Toybox.Test;

(:test, :nearby)
function testNearbyRequestSlotsRemainBoundedAfterExtraRelease(logger as Logger) as Boolean {
    Test.assertMessage(NearbyRequestSlots.acquire(), "first slot");
    Test.assertMessage(NearbyRequestSlots.acquire(), "second slot");
    Test.assertMessage(NearbyRequestSlots.acquire(), "third slot");
    Test.assertMessage(!NearbyRequestSlots.acquire(), "shared request cap");
    NearbyRequestSlots.release();
    NearbyRequestSlots.release();
    NearbyRequestSlots.release();
    // An extra completion must not make active negative and bypass the cap.
    NearbyRequestSlots.release();
    Test.assertMessage(NearbyRequestSlots.acquire(), "first slot after cleanup");
    Test.assertMessage(NearbyRequestSlots.acquire(), "second slot after cleanup");
    Test.assertMessage(NearbyRequestSlots.acquire(), "third slot after cleanup");
    Test.assertMessage(!NearbyRequestSlots.acquire(), "cap remains after extra release");
    NearbyRequestSlots.release();
    NearbyRequestSlots.release();
    NearbyRequestSlots.release();
    return true;
}
