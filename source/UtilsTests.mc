import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

(:test)
function testParseIsoDate(logger as Logger) as Boolean {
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
        "2026-11-20T12:34:56.Z",
        "2026-11-20T12:34:56.+13:00",
        "2026-11-20T12:34:56.0x0Z",
        "2026-11-20T12:34:56-00:00",
        // Gregorian.moment() ends the app for these years in the simulator,
        // and a catch cannot stop it, so they must be rejected first.
        "1969-12-31T23:59:59Z",
        "0001-01-01T00:00:00Z",
        "0000-01-01T00:00:00Z",
        "2107-01-01T00:00:00Z",
        "9999-12-31T23:59:59Z"
    ] as Array<String>;
    for (var i = 0; i < malformed.size(); i++) {
        Test.assertMessage(Utils.parseIsoDate(malformed[i]) == null,
            "reject malformed time " + i);
    }
    var first = Utils.parseIsoDate("1970-01-01T00:00:00Z");
    Test.assertMessage(first != null, "the first accepted instant");
    Test.assertEqualMessage(0, (first as Time.Moment).value(), "the epoch");
    Test.assertMessage(Utils.parseIsoDate("2105-12-31T23:59:59Z") != null,
        "the last accepted year");
    // Fractional seconds are accepted and ignored, with Z or an offset.
    var whole = Utils.parseIsoDate("2026-11-20T12:34:56Z");
    Test.assertMessage(whole != null, "reference time");
    var zones = ["Z", "+00:00"] as Array<String>;
    var fractions = [".0", ".000", ".9254277"] as Array<String>;
    for (var i = 0; i < fractions.size(); i++) {
        for (var j = 0; j < zones.size(); j++) {
            var parsed = Utils.parseIsoDate("2026-11-20T12:34:56" + fractions[i] + zones[j]);
            Test.assertMessage(parsed != null, "fractional " + fractions[i] + zones[j]);
            Test.assertEqualMessage((whole as Time.Moment).value(), (parsed as Time.Moment).value(),
                "fraction is ignored for " + fractions[i] + zones[j]);
        }
    }
    var offset = Utils.parseIsoDate("2026-11-20T12:34:56.250+13:00");
    Test.assertMessage(offset != null, "fractional second with an offset");
    Test.assertEqualMessage((whole as Time.Moment).value() - 13 * 3600,
        (offset as Time.Moment).value(), "offset applies after the fraction");
    // The decoding of the text is also held to the parser it replaced over a
    // few thousand generated texts. The two parser tests are one function,
    // so that the reference class adds no member to the test build's
    // globals: the compiler allows 253, and the glance devices were at it.
    UtilsParseReference.calendarFields(logger);
    UtilsParseReference.zoneSuffixes(logger);
    UtilsParseReference.singleCharacterEdits(logger);
    UtilsParseReference.randomTexts(logger);
    return true;
}
