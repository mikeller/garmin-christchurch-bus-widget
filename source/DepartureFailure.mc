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

    // A rejected key, an exhausted quota or a failing service: asking again at
    // once cannot help and adds load, so the next request waits (see Backoff).
    // Other answers (for example 404 or an unusable body) and every transport
    // failure do not.
    static function growsBackoff(responseCode as Number) as Boolean {
        return responseCode == 401 || responseCode == 403 || responseCode == 429 ||
            (responseCode >= 500 && responseCode <= 599);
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

    // One shared wait between departure requests to the Metro API after the
    // service rejects them, so that a rejected key or an exhausted quota is
    // not asked again for every stop at every refresh tick for as long as it
    // lasts.
    //
    // Only an answer from the service counts, see growsBackoff(). Each failure
    // that follows a wait that has ended doubles the next wait, from the
    // refresh tick (10 s) to a cap of 300 s: 10, 20, 40, 80, 160, 300, 300 ...
    // s. A failure that arrives inside a running wait comes from a request
    // that was sent before the wait began (up to three run at once) and does
    // not grow it. Neither does one that arrives after the wait has ended but
    // was sent before the wait last started, grew or ended: each request
    // carries generation() as it was when it was sent, and only a request sent
    // since the last change is a new attempt. The first valid response ends
    // the wait. A transport failure (no phone, no connection, a timeout) says
    // nothing about the key: it neither starts, extends nor ends a wait, and
    // none is imposed for it, so a request goes out at the next tick once the
    // link is back.
    //
    // The state is four numbers in the reader that owns it, so it is lost
    // when the widget is closed and reopened. Time is System.getTimer(), a
    // monotonic count of milliseconds. It wraps after about 24 days; an
    // elapsed time that is negative is treated as the end of the wait rather
    // than as a very long one.
    //
    // A nested class: the test build is at its limit of 253 global members.
    class Backoff {
        // The first wait is one refresh tick, the cap is five minutes.
        private static const FIRST_WAIT_MS = 10000;
        private static const CAP_WAIT_MS = 300000;

        // The current wait in milliseconds; 0 while no request has been
        // rejected.
        private var waitMs as Number = 0;
        private var failedAt as Number = 0;
        private var failureCode as Number = 0;
        // How many times the wait has started, grown or ended. A request
        // records it when it is sent, see onFailure().
        private var changes as Number = 0;

        // True when a request may be sent at time now (milliseconds).
        function allow(now as Number) as Boolean {
            if (waitMs == 0) {
                return true;
            }
            var elapsed = now - failedAt;
            return elapsed < 0 || elapsed >= waitMs;
        }

        // The code of the latest rejected request, for the answer given while
        // a wait is running.
        function code() as Number {
            return failureCode;
        }

        (:debug)
        function wait() as Number {
            return waitMs;
        }

        // What a request is given when it is sent, and hands back to
        // onFailure() with its answer.
        function generation() as Number {
            return changes;
        }

        function onSuccess() as Void {
            if (waitMs != 0) {
                waitMs = 0;
                changes++;
            }
        }

        // Records the end of a failed request at time now (milliseconds).
        // sentGeneration is generation() when that request was sent, or null
        // when not known. A request sent before the wait last started, grew or
        // ended is not a new attempt, however late its answer comes, so it
        // changes nothing.
        function onFailure(responseCode as Number, now as Number, sentGeneration as Number?) as Void {
            if (!DepartureFailure.growsBackoff(responseCode) ||
                (sentGeneration != null && sentGeneration != changes)) {
                return;
            }
            failureCode = responseCode;
            if (waitMs == 0) {
                waitMs = FIRST_WAIT_MS;
            } else if (allow(now)) {
                waitMs = waitMs >= CAP_WAIT_MS / 2 ? CAP_WAIT_MS : waitMs * 2;
            } else {
                // Inside the running wait: not a new attempt.
                return;
            }
            failedAt = now;
            changes++;
        }
    }
}
