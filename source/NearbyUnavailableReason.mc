import Toybox.Lang;
import Toybox.WatchUi;

(:nearby)
class NearbyUnavailableReason {
    static const NO_FIX = 0;
    static const LOCATION_ERROR = 1;
    static const OUTSIDE_COVERAGE = 2;
    static const NETWORK_ERROR = 3;
    static const SERVICE_ERROR = 4;

    static function forTile(responseCode as Number) as Number {
        // Connect IQ represents an HTTP 404 as -400. The tile publisher
        // creates a file for every covered area, including empty tiles, so a
        // missing tile is coverage rather than "no departures".
        // A server that answers with valid JSON passes its status through, so a
        // custom tile server's 404 arrives as 404 rather than -400.
        if (responseCode == -400 || responseCode == 404) {
            return OUTSIDE_COVERAGE;
        }
        if (responseCode == -104) {
            return NETWORK_ERROR;
        }
        return SERVICE_ERROR;
    }

    static function hint(reason as Number) as String {
        if (reason == LOCATION_ERROR) {
            return WatchUi.loadResource(Rez.Strings.NearbyLocationErrorHint) as String;
        }
        if (reason == NO_FIX) {
            return WatchUi.loadResource(Rez.Strings.NearbyNoFixHint) as String;
        }
        if (reason == OUTSIDE_COVERAGE) {
            return WatchUi.loadResource(Rez.Strings.NearbyOutsideCoverageHint) as String;
        }
        if (reason == NETWORK_ERROR) {
            return WatchUi.loadResource(Rez.Strings.NearbyNetworkHint) as String;
        }
        return WatchUi.loadResource(Rez.Strings.NearbyServiceHint) as String;
    }
}
