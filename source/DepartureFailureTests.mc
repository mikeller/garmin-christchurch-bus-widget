import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;
import Toybox.Application.Storage;
import Toybox.System;
import Toybox.Time;

(:debug)
class DepartureReaderProbe {
    var calls as Number = 0;
    var data as Dictionary<String, String or Array>? = null;
    var completed as Boolean = false;
    var stale as Boolean = false;

    function onData(data as Dictionary<String, String or Array>?, handle as Number,
                    requestIsCompleted as Boolean, dataIsStale as Boolean) as Void {
        calls++;
        self.data = data;
        completed = requestIsCompleted;
        stale = dataIsStale;
    }

    function description() as String? {
        if (data == null) {
            return null;
        }
        var condition = (data as Dictionary)["ErrorCondition"] as Dictionary?;
        return condition == null ? null : condition["Description"] as String?;
    }
}

(:debug)
class DepartureReaderHarness {
    static const STOP = 99998;

    static function receive(code as Number, body as Dictionary?,
                            probe as DepartureReaderProbe) as Void {
        var reader = new ChristchurchBusDataReader();
        reader.onReceiveData(code, body, {
            "callback" => probe.method(:onData),
            "stopId" => STOP,
            "handle" => STOP,
        } as Dictionary<String, String or Method or Number or Boolean>);
    }

    static function failure(reader as ChristchurchBusDataReader, code as Number,
                            probe as DepartureReaderProbe) as Void {
        reader.onReceiveData(code, code == -104 ? null : {"message" => "x"} as Dictionary, {
            "callback" => probe.method(:onData),
            "stopId" => STOP,
            "handle" => STOP,
        } as Dictionary<String, String or Method or Number or Boolean>);
    }

    // How many request slots are free, leaving them as they were.
    static function freeSlots() as Number {
        var taken = 0;
        while (taken < 10 && NearbyRequestSlots.acquire()) {
            taken++;
        }
        for (var i = 0; i < taken; i++) {
            NearbyRequestSlots.release();
        }
        return taken;
    }

    static function validCache() as Dictionary<String, String or Array> {
        return {
            "ValidUntil" => "2099-01-01T00:00:00+13:00",
            "ErrorCondition" => {"Description" => "No trips on stop."},
        } as Dictionary<String, String or Array>;
    }
}

(:test)
function testDepartureFailureClassification(logger as Logger) as Boolean {
    var connection = [0, -1, -2, -3, -4, -5, -101, -103, -104, -300, -1003, -1004];
    for (var i = 0; i < connection.size(); i++) {
        Test.assertMessage(DepartureFailure.isConnection(connection[i]), "connection " + connection[i]);
    }
    // An HTTP status or an unusable response means the service answered.
    var service = [200, 204, 401, 403, 404, 429, 500, 503, -102, -200, -201, -202,
        -400, -401, -402, -403, -1000, -1001, -1002];
    for (var i = 0; i < service.size(); i++) {
        Test.assertMessage(!DepartureFailure.isConnection(service[i]), "service " + service[i]);
    }
    Test.assertMessage(DepartureFailure.isAccessDenied(401), "401");
    Test.assertMessage(DepartureFailure.isAccessDenied(403), "403");
    Test.assertMessage(!DepartureFailure.isAccessDenied(404), "404");
    Test.assertEqualMessage(WatchUi.loadResource(Rez.Strings.AccessDenied),
        DepartureFailure.message(401), "401 text");
    Test.assertEqualMessage(WatchUi.loadResource(Rez.Strings.ServiceError),
        DepartureFailure.message(500), "500 text");
    Test.assertMessage(DepartureFailure.message(401).find("401") == null, "no raw code in text");

    // Only a rejection by the service grows the wait between requests.
    var grows = [401, 403, 429, 500, 502, 503, 599];
    for (var i = 0; i < grows.size(); i++) {
        Test.assertMessage(DepartureFailure.growsBackoff(grows[i]), "back-off " + grows[i]);
    }
    var neutral = [200, 204, 301, 400, 404, 499, 600, 0, -1, -104, -300, -400, -1001];
    for (var i = 0; i < neutral.size(); i++) {
        Test.assertMessage(!DepartureFailure.growsBackoff(neutral[i]), "no back-off " + neutral[i]);
    }

    // Growth and cap: 10 s, doubling, to 300 s. Each wait is exact, and the
    // next failure comes from the request sent when the previous one ended.
    var backoff = new DepartureFailure.Backoff();
    var times = [10000, 20000, 40000, 80000, 160000, 300000, 300000, 300000];
    var at = 5000;
    Test.assertMessage(backoff.allow(at), "no wait before any failure");
    for (var i = 0; i < times.size(); i++) {
        backoff.onFailure(i % 2 == 0 ? 503 : 429, at, backoff.generation());
        Test.assertEqualMessage(times[i], backoff.wait(), "wait after failure " + (i + 1));
        Test.assertMessage(!backoff.allow(at), "no request at once after failure " + (i + 1));
        Test.assertMessage(!backoff.allow(at + times[i] - 1), "none just before the end of wait " + (i + 1));
        Test.assertMessage(backoff.allow(at + times[i]), "one at the end of wait " + (i + 1));
        at += times[i];
    }
    // A failure that arrives inside a running wait belongs to a request sent
    // before it began: up to three run at once, and they must not grow it.
    backoff.onFailure(401, at, backoff.generation());
    backoff.onFailure(401, at + 100, backoff.generation());
    backoff.onFailure(403, at + 200, backoff.generation());
    Test.assertEqualMessage(300000, backoff.wait(), "a burst of failures counts once at the cap");
    var burst = new DepartureFailure.Backoff();
    burst.onFailure(401, 0, burst.generation());
    burst.onFailure(401, 100, burst.generation());
    burst.onFailure(401, 9999, burst.generation());
    Test.assertEqualMessage(10000, burst.wait(), "a burst of three is one failure");
    burst.onFailure(401, 10000, burst.generation());
    Test.assertEqualMessage(20000, burst.wait(), "the next attempt grows it");
    // The clock never runs backwards; if it wraps, the wait ends at once.
    Test.assertMessage(burst.allow(-2000000000), "a negative elapsed time ends the wait");
    // Two requests go out together. One is rejected at once and starts the
    // wait; the other is rejected only after that wait has ended. It was sent
    // before the wait began, so it is not a new attempt and does not grow it.
    var late = new DepartureFailure.Backoff();
    var together = late.generation();
    late.onFailure(503, 1000, together);
    late.onFailure(503, 12000, together);
    Test.assertEqualMessage(10000, late.wait(), "a late answer to an earlier request does not grow the wait");
    Test.assertMessage(!late.allow(10999) && late.allow(11000), "and does not move its end");
    late.onFailure(503, 12000, late.generation());
    Test.assertEqualMessage(20000, late.wait(), "a request sent after the wait ended grows it");
    late.onFailure(503, 32000, null);
    Test.assertEqualMessage(40000, late.wait(), "an answer without its generation counts as a new attempt");
    // Two requests go out when a wait has ended. One is answered with a valid
    // response, which ends the wait; the other is rejected afterwards. It was
    // sent before the wait ended, so it does not start another.
    var ended = new DepartureFailure.Backoff();
    ended.onFailure(503, 0, ended.generation());
    var sentTogether = ended.generation();
    ended.onSuccess();
    ended.onFailure(503, 10500, sentTogether);
    Test.assertEqualMessage(0, ended.wait(), "a rejection of a request sent before the wait ended starts none");
    ended.onFailure(503, 11000, ended.generation());
    Test.assertEqualMessage(10000, ended.wait(), "one for a request sent after does");
    ended.onSuccess();
    var idle = ended.generation();
    ended.onSuccess();
    Test.assertEqualMessage(idle, ended.generation(), "a valid response with no wait running changes nothing");
    return true;
}

(:test)
function testRejectedKeyIsNotANetworkFailure(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var body = {"statusCode" => 401, "message" => "Access denied due to missing subscription key."};
    for (var repeat = 0; repeat < 2; repeat++) {
        var probe = new DepartureReaderProbe();
        DepartureReaderHarness.receive(401, body as Dictionary, probe);
        Test.assertEqualMessage(1, probe.calls, "one callback");
        Test.assertMessage(probe.completed, "completed");
        Test.assertMessage(!probe.stale, "no offline icon");
        Test.assertEqualMessage(DepartureFailure.message(401), probe.description(), "access text");
        Test.assertMessage((probe.data as Dictionary)["MonitoredStopVisit"] == null, "no departures claimed");
    }

    // While the wait runs no request is sent for any stop, however many ask
    // (more than the concurrent limit, so a request that were not given back
    // would be refused), and every one is answered as the failure was.
    var reader = new ChristchurchBusDataReader();
    var first = new DepartureReaderProbe();
    DepartureReaderHarness.failure(reader, 401, first);
    Test.assertEqualMessage(10000, reader.backoffForTest().wait(), "the first rejection starts the wait");
    var slots = DepartureReaderHarness.freeSlots();
    var deferred = new DepartureReaderProbe();
    for (var i = 0; i < 5; i++) {
        Test.assertMessage(reader.getBusData(DepartureReaderHarness.STOP + i, DepartureReaderHarness.STOP,
            deferred.method(:onData)), "request " + i + " is handled");
    }
    Test.assertEqualMessage(5, deferred.calls, "each request completes");
    Test.assertMessage(deferred.completed && !deferred.stale, "completed, no offline icon");
    Test.assertEqualMessage(DepartureFailure.message(401), deferred.description(), "access text again");
    Test.assertEqualMessage(slots, DepartureReaderHarness.freeSlots(), "no request slot taken or lost");
    Test.assertEqualMessage(10000, reader.backoffForTest().wait(), "a deferred request is not a failure");

    // Reopening the widget makes a new reader, which starts without a wait.
    var reopened = new ChristchurchBusDataReader();
    Test.assertEqualMessage(0, reopened.backoffForTest().wait(), "no wait after reopening");
    Test.assertMessage(reopened.backoffForTest().allow(System.getTimer()), "request allowed after reopening");
    return true;
}

(:test)
function testTransportFailureStaysOffline(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var probe = new DepartureReaderProbe();
    DepartureReaderHarness.receive(-104, null, probe);
    Test.assertEqualMessage(1, probe.calls, "one callback");
    Test.assertMessage(probe.data == null, "no data");
    Test.assertMessage(probe.stale, "offline icon");
    Test.assertMessage(probe.completed, "terminal notification");

    // A transport failure is not a rejection: it never starts a wait, so the
    // request after the link is back goes out at the next tick, and a run of
    // them (an unreachable phone) does not grow anything.
    var reader = new ChristchurchBusDataReader();
    for (var i = 0; i < 20; i++) {
        DepartureReaderHarness.failure(reader, -104, new DepartureReaderProbe());
    }
    Test.assertEqualMessage(0, reader.backoffForTest().wait(), "no wait for transport failures");
    Test.assertMessage(reader.backoffForTest().allow(System.getTimer()), "request allowed at once");
    var policy = new DepartureFailure.Backoff();
    var codes = [0, -1, -5, -101, -103, -104, -300, -1003, -1004];
    for (var i = 0; i < codes.size(); i++) {
        policy.onFailure(codes[i], i * 10000, policy.generation());
        Test.assertEqualMessage(0, policy.wait(), "no wait for " + codes[i]);
        Test.assertMessage(policy.allow(i * 10000), "allowed after " + codes[i]);
    }
    return true;
}

(:test)
function testServiceFailureKeepsStaleDepartures(logger as Logger) as Boolean {
    ChristchurchBusDataCache.setCachedData(DepartureReaderHarness.STOP,
        DepartureReaderHarness.validCache());
    var probe = new DepartureReaderProbe();
    DepartureReaderHarness.receive(500, {"message" => "x"} as Dictionary, probe);
    Storage.deleteValue(DepartureReaderHarness.STOP);
    Test.assertEqualMessage(1, probe.calls, "one callback");
    Test.assertMessage(probe.data != null, "cached data retained");
    Test.assertMessage(probe.stale, "marked stale");
    Test.assertEqualMessage("No trips on stop.", probe.description(), "cached payload");

    // While the wait runs, an expired record is still delivered, marked stale,
    // and none at all is not claimed to be an offline phone.
    var now = Time.now();
    CachedPreviewFixture.store(CachedPreviewFixture.expiredWithFuture(now));
    var reader = new ChristchurchBusDataReader();
    DepartureReaderHarness.failure(reader, 503, new DepartureReaderProbe());
    var deferred = new DepartureReaderProbe();
    Test.assertMessage(reader.getBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP,
        deferred.method(:onData)), "handled");
    Test.assertEqualMessage(1, deferred.calls, "one callback");
    Test.assertMessage(deferred.completed && deferred.stale, "terminal and stale");
    Test.assertMessage(deferred.data != null, "the retained departures are delivered");
    Test.assertMessage(ChristchurchBusView.hasDrawnDeparture(
        (deferred.data as Dictionary)["MonitoredStopVisit"] as Array, now), "and can be drawn");
    Storage.deleteValue(DepartureReaderHarness.STOP);
    deferred = new DepartureReaderProbe();
    reader.getBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP, deferred.method(:onData));
    Test.assertMessage(deferred.completed && !deferred.stale, "no record: the service message, not offline");
    Test.assertEqualMessage(DepartureFailure.message(503), deferred.description(), "service text");
    // A record that is still valid is not affected: it is delivered as current
    // and the wait is not involved.
    CachedPreviewFixture.store(CachedPreviewFixture.record(CachedPreviewFixture.at(now, 600),
        [CachedPreviewFixture.visit(CachedPreviewFixture.at(now, 300))] as Array));
    deferred = new DepartureReaderProbe();
    Test.assertMessage(reader.getBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP,
        deferred.method(:onData)), "handled");
    Storage.deleteValue(DepartureReaderHarness.STOP);
    Test.assertEqualMessage(1, deferred.calls, "one callback for a valid record");
    Test.assertMessage(deferred.completed && !deferred.stale && deferred.data != null,
        "a valid record is delivered as current during the wait");
    return true;
}

(:test)
function testMalformedSuccessIsServiceFailure(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var probe = new DepartureReaderProbe();
    DepartureReaderHarness.receive(200, {"unexpected" => 1} as Dictionary, probe);
    Test.assertEqualMessage(1, probe.calls, "one callback");
    Test.assertMessage(!probe.stale, "not offline");
    Test.assertEqualMessage(DepartureFailure.message(200), probe.description(), "service text");
    probe = new DepartureReaderProbe();
    DepartureReaderHarness.receive(200, null, probe);
    Test.assertMessage(!probe.stale, "empty body is not offline");
    Test.assertEqualMessage(DepartureFailure.message(200), probe.description(), "empty body text");
    return true;
}

(:test)
function testValidResponseIsFresh(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var delivery = {
        "ValidUntil" => "2099-01-01T00:00:00+13:00",
        "ErrorCondition" => {"OtherError" => {"ErrorText" => "No trips on stop."},
            "Description" => "No trips on stop."},
    };
    var body = {"Siri" => {"ServiceDelivery" => {"StopMonitoringDelivery" => [delivery]}}};
    var probe = new DepartureReaderProbe();
    DepartureReaderHarness.receive(200, body as Dictionary, probe);
    Storage.deleteValue(DepartureReaderHarness.STOP);
    Test.assertEqualMessage(1, probe.calls, "one callback");
    Test.assertMessage(probe.completed && !probe.stale, "fresh");
    Test.assertEqualMessage("No trips on stop.", probe.description(), "payload");

    // The first valid response ends a wait, whichever stop it is for.
    var reader = new ChristchurchBusDataReader();
    for (var i = 0; i < 3; i++) {
        DepartureReaderHarness.failure(reader, 500, new DepartureReaderProbe());
    }
    Test.assertEqualMessage(10000, reader.backoffForTest().wait(), "a wait is running");
    reader.onReceiveData(200, body as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Storage.deleteValue(DepartureReaderHarness.STOP);
    Test.assertEqualMessage(0, reader.backoffForTest().wait(), "reset by a valid response");
    Test.assertMessage(reader.backoffForTest().allow(System.getTimer()), "request allowed again");
    // A response with an unusable body is neither a rejection nor a success.
    DepartureReaderHarness.failure(reader, 503, new DepartureReaderProbe());
    reader.onReceiveData(200, {"unexpected" => 1} as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Test.assertEqualMessage(10000, reader.backoffForTest().wait(), "an unusable body changes nothing");
    // A request is sent, then another one is rejected and starts a wait, then
    // a valid response ends it. The first request's rejection, which arrives
    // last, is not a new attempt and starts no wait; one for a request sent
    // since does.
    reader.backoffForTest().onSuccess();
    var older = reader.backoffForTest().generation();
    DepartureReaderHarness.failure(reader, 503, new DepartureReaderProbe());
    Test.assertEqualMessage(10000, reader.backoffForTest().wait(), "a wait is running again");
    reader.onReceiveData(200, body as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Storage.deleteValue(DepartureReaderHarness.STOP);
    Test.assertEqualMessage(0, reader.backoffForTest().wait(), "reset again");
    reader.onReceiveData(503, {"message" => "x"} as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
        "generation" => older,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Test.assertEqualMessage(0, reader.backoffForTest().wait(), "a rejection of an older request starts no wait");
    reader.onReceiveData(503, {"message" => "x"} as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
        "generation" => reader.backoffForTest().generation(),
    } as Dictionary<String, String or Method or Number or Boolean>);
    Test.assertEqualMessage(10000, reader.backoffForTest().wait(), "a rejection of a current request does");
    // Two requests go out together when that wait has ended. One is answered
    // with departures, which ends it; the other is rejected after that.
    var together = reader.backoffForTest().generation();
    reader.onReceiveData(200, body as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Storage.deleteValue(DepartureReaderHarness.STOP);
    reader.onReceiveData(503, {"message" => "x"} as Dictionary, {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
        "generation" => together,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Test.assertEqualMessage(0, reader.backoffForTest().wait(), "a rejection that follows the reset does not undo it");
    return true;
}

(:test)
function testResponseCallbackAcceptsTheTwoArgumentFailureCall(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var probe = new DepartureReaderProbe();
    var request = new DepartureRequest(new ChristchurchBusDataReader(), {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    // On a system-level failure (no phone connection) the platform invokes
    // the response callback with exactly these two arguments, whatever the
    // request options were. A callback needing a third raises "Not Enough
    // Arguments" there.
    request.method(:onReceive).invoke(-104, null);
    Test.assertEqualMessage(1, probe.calls, "one callback");
    Test.assertMessage(probe.data == null, "no data");
    Test.assertMessage(probe.stale, "offline icon");
    return true;
}

(:test)
function testAbandonedOrRepeatedCallbackIsIgnored(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var probe = new DepartureReaderProbe();
    var request = new DepartureRequest(new ChristchurchBusDataReader(), {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Test.assertMessage(request.abandon(), "first abandon owns the request");
    Test.assertMessage(!request.abandon(), "second abandon does not");
    request.onReceive(-104, null);
    Test.assertEqualMessage(0, probe.calls, "a late callback for an abandoned request is ignored");

    request = new DepartureRequest(new ChristchurchBusDataReader(), {
        "callback" => probe.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    request.onReceive(-104, null);
    request.onReceive(-104, null);
    Test.assertEqualMessage(1, probe.calls, "a repeated callback is delivered once");
    Test.assertMessage(!request.abandon(), "a completed request cannot be abandoned");
    return true;
}

(:test)
function testEveryFailedRequestCompletes(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var probe = new DepartureReaderProbe();
    var reader = new ChristchurchBusDataReader();
    // The second failure on one reader happens while the link is already
    // known to be down. It must still end the request, or a manager that
    // re-arms its refresh on completion stops retrying for good.
    for (var cycle = 0; cycle < 3; cycle++) {
        reader.onReceiveData(-104, null, {
            "callback" => probe.method(:onData),
            "stopId" => DepartureReaderHarness.STOP,
            "handle" => DepartureReaderHarness.STOP,
        } as Dictionary<String, String or Method or Number or Boolean>);
        Test.assertEqualMessage(cycle + 1, probe.calls, "callback in cycle " + cycle);
        Test.assertMessage(probe.completed && probe.stale, "terminal and stale in cycle " + cycle);
    }

    // Service, then transport, then service again, with explicit times. A
    // transport failure neither extends nor ends the wait: the request that
    // failed was sent because the wait had ended, so the next one goes out at
    // the next tick (within 10 s), and the growth carries on from where it was.
    var policy = new DepartureFailure.Backoff();
    policy.onFailure(503, 0, policy.generation());
    policy.onFailure(503, 10000, policy.generation());
    Test.assertEqualMessage(20000, policy.wait(), "two rejections");
    policy.onFailure(-104, 30000, policy.generation());
    policy.onFailure(-300, 30000, policy.generation());
    Test.assertEqualMessage(20000, policy.wait(), "transport failures leave the wait as it was");
    Test.assertMessage(policy.allow(30000), "and the request is not held back");
    policy.onFailure(401, 40000, policy.generation());
    Test.assertEqualMessage(40000, policy.wait(), "the next rejection grows it from where it was");
    policy.onFailure(-104, 50000, policy.generation());
    Test.assertMessage(!policy.allow(50000) && policy.allow(80000),
        "a transport failure inside a wait does not lengthen it");
    policy.onSuccess();
    Test.assertEqualMessage(0, policy.wait(), "reset");

    // The same through a reader: what a request answers while the wait runs is
    // what the latest failure was, the offline mark after a transport failure
    // and the service message after a rejection.
    var mixed = new ChristchurchBusDataReader();
    Storage.deleteValue(DepartureReaderHarness.STOP);
    DepartureReaderHarness.failure(mixed, 401, new DepartureReaderProbe());
    DepartureReaderHarness.failure(mixed, -104, new DepartureReaderProbe());
    var offline = new DepartureReaderProbe();
    mixed.getBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP, offline.method(:onData));
    Test.assertMessage(offline.completed && offline.stale && offline.data == null,
        "offline after a transport failure");
    DepartureReaderHarness.failure(mixed, 401, new DepartureReaderProbe());
    var denied = new DepartureReaderProbe();
    mixed.getBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP, denied.method(:onData));
    Test.assertMessage(denied.completed && !denied.stale, "not offline after a rejection");
    Test.assertEqualMessage(DepartureFailure.message(401), denied.description(), "service text");
    return true;
}

(:debug, :nearby)
class RunningAtCallbackProbe {
    var reader as ChristchurchBusDataReader;
    var runningAtCallback as Boolean = false;
    var calls as Number = 0;

    function initialize(reader as ChristchurchBusDataReader) {
        self.reader = reader;
    }

    function onData(data as Dictionary<String, String or Array>?, handle as Number,
                    requestIsCompleted as Boolean, dataIsStale as Boolean) as Void {
        calls++;
        runningAtCallback = reader.isRunning(handle);
    }
}

(:test, :nearby)
function testUnsentRequestCompletesWhileStillRunning(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var reader = new ChristchurchBusDataReader();
    var probe = new RunningAtCallbackProbe(reader);
    reader.markRunningForTest(DepartureReaderHarness.STOP);
    reader.completeUnsentRequest(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP,
        probe.method(:onData));
    Test.assertEqualMessage(1, probe.calls, "terminal callback");
    Test.assertMessage(probe.runningAtCallback,
        "the answer is seen as a response to a running request, like an asynchronous failure");
    Test.assertMessage(!reader.isRunning(DepartureReaderHarness.STOP), "released afterwards");

    // A request deferred by the wait is answered the same way, so the
    // selection logic treats it as the response to a request.
    var waiting = new ChristchurchBusDataReader();
    waiting.backoffForTest().onFailure(503, System.getTimer(), null);
    var deferred = new RunningAtCallbackProbe(waiting);
    Test.assertMessage(waiting.getBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP,
        deferred.method(:onData)), "a deferred request is handled");
    Test.assertEqualMessage(1, deferred.calls, "terminal callback");
    Test.assertMessage(deferred.runningAtCallback, "seen as a response to a running request");
    Test.assertMessage(!waiting.isRunning(DepartureReaderHarness.STOP), "released afterwards");
    // A recheck, which ignores a valid record, fails like a sent one would:
    // the record is delivered, marked stale.
    var now = Time.now();
    CachedPreviewFixture.store(CachedPreviewFixture.record(CachedPreviewFixture.at(now, 600),
        [CachedPreviewFixture.visit(CachedPreviewFixture.at(now, 300))] as Array));
    var recheck = new DepartureReaderProbe();
    Test.assertMessage(waiting.recheckBusData(DepartureReaderHarness.STOP, DepartureReaderHarness.STOP,
        recheck.method(:onData)), "a deferred recheck is handled");
    Storage.deleteValue(DepartureReaderHarness.STOP);
    Test.assertMessage(recheck.completed && recheck.stale && recheck.data != null,
        "the recheck answers with the retained record, marked stale");
    return true;
}

(:debug)
class ThrowingCallbackProbe {
    var calls as Number = 0;

    function onData(data as Dictionary<String, String or Array>?, handle as Number,
                    requestIsCompleted as Boolean, dataIsStale as Boolean) as Void {
        calls++;
        throw new Lang.Exception();
    }
}

(:test)
function testDisplayFailureIsContainedAndNotReplayed(logger as Logger) as Boolean {
    Storage.deleteValue(DepartureReaderHarness.STOP);
    var delivery = {
        "ValidUntil" => "2099-01-01T00:00:00+13:00",
        "ErrorCondition" => {"OtherError" => {"ErrorText" => "No trips on stop."},
            "Description" => "No trips on stop."},
    };
    var body = {"Siri" => {"ServiceDelivery" => {"StopMonitoringDelivery" => [delivery]}}};
    var thrower = new ThrowingCallbackProbe();
    var reader = new ChristchurchBusDataReader();
    reader.onReceiveData(200, body as Dictionary, {
        "callback" => thrower.method(:onData),
        "stopId" => DepartureReaderHarness.STOP,
        "handle" => DepartureReaderHarness.STOP,
    } as Dictionary<String, String or Method or Number or Boolean>);
    Test.assertEqualMessage(1, thrower.calls, "the failing callback is not replayed");
    Test.assertMessage(Storage.getValue(DepartureReaderHarness.STOP) != null,
        "the accepted response stays cached");
    Storage.deleteValue(DepartureReaderHarness.STOP);
    return true;
}
