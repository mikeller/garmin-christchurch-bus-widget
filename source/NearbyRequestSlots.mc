import Toybox.Lang;

// Shared by departures and tiles, so together they use at most three HTTP slots.
(:glance)
class NearbyRequestSlots {
    private static var active as Number = 0;

    static function acquire() as Boolean {
        if (active >= Constants.MAX_CONCURRENT_REQUESTS) {
            return false;
        }
        active++;
        return true;
    }

    static function release() as Void {
        // A platform callback may arrive after a synchronous request-creation
        // failure. Never let a duplicate release make the shared limit
        // negative, otherwise subsequent requests bypass the cap.
        if (active > 0) {
            active--;
        }
    }
}
