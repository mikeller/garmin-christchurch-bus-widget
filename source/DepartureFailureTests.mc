import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;
import Toybox.Application.Storage;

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
