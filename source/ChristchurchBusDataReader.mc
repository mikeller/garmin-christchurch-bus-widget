import Toybox.Lang;
import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Communications;
import Toybox.System;
import Toybox.Time;

class ChristchurchBusDataReader {
    private const DATA_PATH as String = "rti/siri/v1/sm";

    private var baseUrl as String = "https://apis.metroinfo.co.nz/";

    private var connectionProblem as Boolean = false;

    // One wait for every stop, see DepartureFailure.Backoff. It lives as long
    // as this reader, so closing and reopening the widget starts without one.
    private var backoff as DepartureFailure.Backoff = new DepartureFailure.Backoff();

    private var concurrentRequestCount as Number = 0;
    private var requestIsRunning as Dictionary<Number, Boolean> = {} as Dictionary<Number, Boolean>;

    function initialize() {
        var customUrl = ChristchurchBusAppProperties.getCustomUrl();
        if (customUrl != null) {
            baseUrl = customUrl;
        }
    }

    function getBusData(stopId as Number, handle as Number, callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void) as Boolean {
        return fetch(stopId, handle, callback, false);
    }

    (:nearby)
    function recheckBusData(stopId as Number, handle as Number, callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void) as Boolean {
        return fetch(stopId, handle, callback, true);
    }

    private function fetch(stopId as Number, handle as Number, callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void, bypassCache as Boolean) as Boolean {
        if (concurrentRequestCount >= Constants.MAX_CONCURRENT_REQUESTS) {
            Utils.log("Concurrent request limit reached for handle: " + handle);

            return false;
        } else {
            concurrentRequestCount++;
        }

        // The service has been rejecting requests: do not send another yet.
        // Do what the rest of this function does, in the same order, so that
        // the page, the stale and offline marks and the refresh that a
        // completion arms are as for a request that had been sent and failed.
        // No slot is taken and nothing is sent. The stored record is read
        // once, since an expired one is the answer here and reading it twice
        // used a large part of what a refresh tick may run when several pages
        // have one. This is not a function of its own, to keep the stack as
        // shallow as the cache read below. Like completeUnsentRequest(), the
        // terminal callback runs while the request is still marked running.
        if (!backoff.allow(System.getTimer())) {
            var record = readWithExpiry(stopId);
            var kept = record == null ? null : record[0];
            if (!bypassCache && record != null && !(record[1] as Boolean)) {
                invokeCallback(kept, handle, true, false, callback);
            } else if (requestIsRunning[handle] != true) {
                Utils.log("Request deferred by back-off for handle: " + handle);
                requestIsRunning[handle] = true;
                if (kept != null || connectionProblem) {
                    invokeCallback(kept, handle, true, true, callback);
                } else {
                    invokeCallback(DepartureFailure.errorData(backoff.code()), handle, true, false, callback);
                }
                requestIsRunning[handle] = false;
            }
            concurrentRequestCount--;
            return true;
        }

        var cache = bypassCache ? null : ChristchurchBusDataCache.tryGetCachedData(stopId, false);
        if (cache != null) {
            invokeCallback(cache as Dictionary<String, String or Array>, handle, true, false, callback);

            concurrentRequestCount--;
            return true;
        }

        var existingConnectionProblem = connectionProblem;
        if (existingConnectionProblem) {
            showStaleData(stopId, handle, false, callback);
        }

        if (requestIsRunning[handle]) {
            Utils.log("Request already running for handle: " + handle);

            concurrentRequestCount--;
            return true;
        }

        var params = {
            "stopcode" => stopId,
        };

        var headers = {
            "Ocp-Apim-Subscription-Key" => WatchUi.loadResource(Rez.Strings.SubscriptionKey) as String,
        };

        // The request context is held by the response callback's receiver,
        // not passed as :context. When makeWebRequest fails at the system
        // level (for example no phone connection) the platform calls the
        // callback with only two arguments, and a callback that needs a third
        // fails with "Not Enough Arguments" and ends the widget.
        var request = new DepartureRequest(self, {
            "callback" => callback,
            "stopId" => stopId,
            "handle" => handle,
            "generation" => backoff.generation(),
        } as Dictionary<String, String or Method or Number or Boolean>);

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => headers,
        };

        if (!NearbyRequestSlots.acquire()) {
            concurrentRequestCount--;
            return false;
        }
        requestIsRunning[handle] = true;
        try {
            // connectionAvailable is only a snapshot and can be false while
            // the platform can still establish the request transport. Let
            // makeWebRequest determine availability and report its result in
            // the callback, rather than turning that stale preflight state
            // into a permanent user-facing network failure.
            Communications.makeWebRequest(baseUrl + DATA_PATH, params, options, request.method(:onReceive));
        } catch (e) {
            if (!request.abandon()) {
                // The platform already delivered the response (and released
                // this request's slot) before the call threw.
                return true;
            }
            // Request creation can fail synchronously on a watch when the
            // phone link changes. Do not let that escape the timer/input
            // path and terminate the widget; complete with the normal
            // stale-data fallback instead.
            completeUnsentRequest(stopId, handle, callback);
            return true;
        }

        Utils.log("Sent request for handle: " + handle + ", " + stopId);
        return true;
    }

    // Mirrors onReceiveData(): the terminal callback runs while the request is
    // still marked running, so a listener can tell this answer to a request
    // from a cache hit, and only then are the slot and counters released.
    // The terminal notification is always sent, whether or not a stale
    // preview was shown first (see fetch()).
    function completeUnsentRequest(stopId as Number, handle as Number,
                                   callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void) as Void {
        connectionProblem = true;
        Utils.log("Unable to send request for handle: " + handle);
        showStaleData(stopId, handle, true, callback);
        NearbyRequestSlots.release();
        requestIsRunning[handle] = false;
        concurrentRequestCount--;
    }

    // The stored record of a stop, expired or not, and whether it has expired:
    // what tryGetCachedData() answers for both of its arguments, from one read
    // and one validation instead of two. As there, validDeparture() parses
    // ValidUntil and the expiry is parsed again below; sharing the one parse
    // would change validDeparture(), which the glance carries. This function
    // is here and not there so that the glance does not carry it.
    private function readWithExpiry(stopId as Number) as [Dictionary<String, String or Array>, Boolean]? {
        var stored = Storage.getValue(stopId);
        if (stored == null) {
            return null;
        }
        if (!StoredBusData.validDeparture(stored)) {
            Storage.deleteValue(stopId);
            return null;
        }
        var data = stored as Dictionary<String, String or Array>;
        var expires = null;
        try {
            expires = Utils.parseIsoDate(data["ValidUntil"] as String?);
        } catch (e) {
            Storage.deleteValue(stopId);
            return null;
        }
        return [data, expires == null || (expires as Moment).lessThan(Time.now())];
    }

    (:debug)
    function backoffForTest() as DepartureFailure.Backoff {
        return backoff;
    }

    (:debug)
    function markRunningForTest(handle as Number) as Void {
        requestIsRunning[handle] = true;
    }

    (:nearby)
    function isRunning(handle as Number) as Boolean {
        return requestIsRunning[handle] == true;
    }

    private function persistStopName(stopId as Number, data as Dictionary<String, String or Array>) as Void {
        var visits = data["MonitoredStopVisit"] as Array<Dictionary>?;
        if (hasVisits(visits)) {
            var visit = visits[0];
            var journey = visit["MonitoredVehicleJourney"] as Dictionary<String, String or Number or Boolean or Dictionary>;
            var stopName = (journey["MonitoredCall"] as Dictionary<String, String or Boolean or Dictionary>)["StopPointName"] as String;
            
            ChristchurchBusAppProperties.setStopNameIfEmpty(stopId, SharedStopName.clean(stopName));
        }
    }

    static function hasVisits(visits as Array?) as Boolean {
        return visits != null && (visits as Array).size() > 0;
    }

    function compressData(data as Dictionary<String, String or Array>) as Dictionary<String, String or Array> {
        var compressedData = {
            "ValidUntil" => data["ValidUntil"],
            "ErrorCondition" => data["ErrorCondition"],
        } as Dictionary<String, String or Array>;

        var visits = data["MonitoredStopVisit"] as Array<Dictionary>?;
        if (visits != null) {
            var index = 0;
            var compressedVisits = [];
            while (index < visits.size()) {
                var visit = visits[index];
                var journey = visit["MonitoredVehicleJourney"] as Dictionary<String, String or Number or Boolean or Dictionary>;
                var call = (journey["MonitoredCall"] as Dictionary<String, String or Number or Boolean or Dictionary>);
                var expectedDepartureTimeString = call["ExpectedDepartureTime"] as String;

                var compressedVisit = {
                    "ExpectedDepartureTime" => expectedDepartureTimeString,
                    "VehicleAtStop" => call["VehicleAtStop"],
                    "PublishedLineName" => journey["PublishedLineName"],
                    "DestinationName" => journey["DestinationName"],
                };

                compressedVisits.add(compressedVisit);

                index++;
            }

            compressedData["MonitoredStopVisit"] = compressedVisits;
        }

        compressedData["ErrorCondition"] = data["ErrorCondition"];

        return compressedData;
    }

    function onReceiveData(responseCode as Number, data as Dictionary?, context as Dictionary<String, String or Method or Number or Boolean>) as Void {
        var callback = context["callback"] as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void;
        var handle = context["handle"] as Number;
        var stopId = context["stopId"] as Number;

        var done = false;
        if (responseCode >= 200 && responseCode < 300 && data != null) {
            try {
                var deliveries = ((data["Siri"] as Dictionary<String, Dictionary>)["ServiceDelivery"] as Dictionary<String, String or Dictionary or Array>)["StopMonitoringDelivery"] as Array<Dictionary>;
                var delivery = {} as Dictionary<String, String or Array>;
                if (deliveries.size() > 0) {
                    delivery = deliveries[0] as Dictionary<String, String or Array>;

                    persistStopName(stopId, delivery);
                }

                var compressedData = compressData(delivery);

                // Compression only retains fields used by the renderer.
                // Validate it before it reaches Storage or an onUpdate path:
                // service responses are external input and malformed nested
                // data must be treated as a failed request.
                if (StoredBusData.validDeparture(compressedData)) {
                    ChristchurchBusDataCache.setCachedData(stopId, compressedData);

                    connectionProblem = false;
                    done = true;
                    backoff.onSuccess();

                    Utils.log("Received data for handle: " + handle + ", " + stopId);

                    // The response is accepted whatever the display does with
                    // it. A failing callback is contained and logged, but is
                    // neither a connection failure nor replayed with stale data.
                    invokeCallback(compressedData, handle, true, false, callback);
                }
            } catch (e) {
                // A malformed response must not terminate the asynchronous
                // callback. The failure path below provides the normal
                // fail-safe response without exposing transport diagnostics.
                Utils.log("Received data format problem for handle: " + handle);
            }
        } else {
            Utils.log("Received data nok for handle: " + handle + ", " + responseCode);
        }

        if (!done) {
            backoff.onFailure(responseCode, System.getTimer(), context["generation"] as Number?);
            if (DepartureFailure.isConnection(responseCode)) {
                connectionProblem = true;

                // Terminal notification even if a stale preview was already
                // shown for this request (see fetch()).
                showStaleData(stopId, handle, true, callback);
            } else {
                // The service answered (HTTP status or an unusable body), so
                // the link works. Report a service problem, not a network
                // problem, and do not make the next request look offline.
                connectionProblem = false;
                showServiceFailure(stopId, handle, responseCode, callback);
            }
        }

        requestIsRunning[handle] = false;
        concurrentRequestCount--;
        NearbyRequestSlots.release();
    }

    private function showStaleData(stopId as Number, handle as Number, requestIsCompleted as Boolean, callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void) as Void {
        var cache = ChristchurchBusDataCache.tryGetCachedData(stopId, true);
        invokeCallback(cache, handle, requestIsCompleted, true, callback);
    }

    // Retained departures are still the most useful answer, marked stale.
    // Without any, show a plain service message rather than the offline icon.
    private function showServiceFailure(stopId as Number, handle as Number, responseCode as Number, callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void) as Void {
        var cache = ChristchurchBusDataCache.tryGetCachedData(stopId, true);
        if (cache != null) {
            invokeCallback(cache, handle, true, true, callback);
        } else {
            invokeCallback(DepartureFailure.errorData(responseCode), handle, true, false, callback);
        }
    }

    // A callback can synchronously switch views and schedule a refresh. On the
    // Descent Mk1 this path has thrown after a response before the first
    // departure page was rendered. Do not let a callback failure escape the
    // communications or startup path and terminate the widget.
    private function invokeCallback(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean, callback as Method(data as Dictionary<String, String or Array>?, handle as Number, requestIsCompleted as Boolean, dataIsStale as Boolean) as Void) as Boolean {
        try {
            callback.invoke(data, handle, requestIsCompleted, dataIsStale);
            return true;
        } catch (e) {
            Utils.log("Unable to display data for handle: " + handle);
            return false;
        }
    }
}

// Receives a web response with the two arguments the platform always passes
// and hands it to the reader together with the context of its request.
class DepartureRequest {
    private var reader as ChristchurchBusDataReader;
    private var context as Dictionary<String, String or Method or Number or Boolean>;
    // True until the response arrives or the request is abandoned. A late or
    // repeated platform callback must not release a slot it does not own.
    private var active as Boolean = true;

    function initialize(reader as ChristchurchBusDataReader,
                        context as Dictionary<String, String or Method or Number or Boolean>) {
        self.reader = reader;
        self.context = context;
    }

    // Returns true when the request was still active.
    function abandon() as Boolean {
        var wasActive = active;
        active = false;
        return wasActive;
    }

    function onReceive(responseCode as Number, data as Dictionary?) as Void {
        if (!active) {
            Utils.log("Ignoring a late response for handle: " + context["handle"]);
            return;
        }
        active = false;
        reader.onReceiveData(responseCode, data, context);
    }
}
