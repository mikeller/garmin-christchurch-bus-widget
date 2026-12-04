import Toybox.Lang;
import Toybox.Test;

(:test)
function testParseIsoDateRejectsMalformedExternalValues(logger as Logger) as Boolean {
    Test.assertMessage(Utils.parseIsoDate("2026-11-20T12:34:56Z") != null,
        "valid UTC time");
    Test.assertMessage(Utils.parseIsoDate("2024-02-29T23:59:59+14:00") != null,
        "valid leap day and maximum offset");
    var malformed = [
        "2026-11-20T12:34:56",
        "xxxx-11-20T12:34:56Z",
        "2026-13-20T12:34:56Z",
        "2026-11-40T12:34:56Z",
        "2025-02-29T12:34:56Z",
        "2026-04-31T12:34:56Z",
        "2026-11-20T24:34:56Z",
        "2026-11-20T12:60:56Z",
        "2026-11-20T12:34:60Z",
        "2026-11-20T12:34:56?",
        "2026-11-20T12:34:56+xx:00",
        "2026-11-20T12:34:56+14:01",
        "2026-11-20T12:34:56+15:00",
        "2026-11-20T12:34:56.000",
        "2026-11-20T12:34:56-00:00"
    ] as Array<String>;
    for (var i = 0; i < malformed.size(); i++) {
        Test.assertMessage(Utils.parseIsoDate(malformed[i]) == null,
            "reject malformed time " + i);
    }
    return true;
}
