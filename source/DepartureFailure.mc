import Toybox.Lang;
import Toybox.WatchUi;

// Classifies a failed departure request. Connect IQ reports an HTTP status as
// a positive code and a transport failure as a negative code. Only a failure
// to reach the service is a connection problem; an answer from the service
// (for example 401 for a rejected subscription key) is not, and must not be
// presented as a network failure. Raw codes are never shown to the user.
class DepartureFailure {
    static function isConnection(responseCode as Number) as Boolean {
        return responseCode == 0 ||
            (responseCode <= -1 && responseCode >= -5) ||
            responseCode == -101 || responseCode == -103 ||
            responseCode == -104 || responseCode == -300 ||
            responseCode == -1003 || responseCode == -1004;
    }

    static function isAccessDenied(responseCode as Number) as Boolean {
        return responseCode == 401 || responseCode == 403;
    }

    static function message(responseCode as Number) as String {
        return WatchUi.loadResource(isAccessDenied(responseCode) ?
            Rez.Strings.AccessDenied : Rez.Strings.ServiceError) as String;
    }

    // A response the renderer already understands: a description with no
    // departures. It carries no coverage information for nearby selection.
    static function errorData(responseCode as Number) as Dictionary<String, String or Array> {
        return {
            "ErrorCondition" => {"Description" => message(responseCode)},
        } as Dictionary<String, String or Array>;
    }
}
