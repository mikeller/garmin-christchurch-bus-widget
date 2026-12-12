import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;
import Toybox.Time.Gregorian;

// The parser as it was before it decoded the UTF-8 bytes, kept verbatim as the
// reference (only parseIsoDate() is renamed, and the year limits written out).
// Utils.parseIsoDate() must return the same moment, or null where this returns
// null, for every text. Debug builds only; not shipped.
(:debug)
class UtilsParseReference {
    // converts rfc3339 formatted timestamp to Time::Moment (null on error)
    // from https://forums.garmin.com/developer/connect-iq/f/discussion/2124/parsing-a-date-string-to-moment
    static function parse(date as String?) as Moment? {
        if (date == null) {
            return null;
        }
        try {
            // 0123456789012345678901234
            // 2011-10-17T13:00:00-07:00
            // 2011-10-17T16:30:55.000Z
            // 2011-10-17T16:30:55Z
            if ((date as String).length() < 20) {
                return null;
            }
            if (!"-".equals(date.substring(4, 5)) ||
                !"-".equals(date.substring(7, 8)) ||
                !"T".equals(date.substring(10, 11)) ||
                !":".equals(date.substring(13, 14)) ||
                !":".equals(date.substring(16, 17))) {
                return null;
            }
            for (var i = 0; i < 19; i++) {
                if (i != 4 && i != 7 && i != 10 && i != 13 && i != 16 &&
                    "0123456789".find(date.substring(i, i + 1)) == null) {
                    return null;
                }
            }
            var year = (date.substring(0, 4) as String).toNumber() as Number;
            var month = (date.substring(5, 7) as String).toNumber() as Number;
            var day = (date.substring(8, 10) as String).toNumber() as Number;
            var hour = (date.substring(11, 13) as String).toNumber() as Number;
            var minute = (date.substring(14, 16) as String).toNumber() as Number;
            var second = (date.substring(17, 19) as String).toNumber() as Number;
            if (!validDateTime(year, month, day, hour, minute, second)) {
                return null;
            }

            var moment = Gregorian.moment({
                :year => year,
                :month => month,
                :day => day,
                :hour => hour,
                :minute => minute,
                :second => second,
            });
            var suffix = date.substring(19, date.length()) as String;

            // skip over to time zone
            var tz = 0;
            if (".".equals(suffix.substring(tz, tz + 1))) {
                // Step over the decimal point, then require at least one
                // fractional digit before the time zone.
                tz++;
                var digits = 0;
                while (tz < suffix.length()) {
                    var first = suffix.substring(tz, tz + 1) as String;
                    if ("-+Z".find(first) != null) {
                        break;
                    }
                    if ("0123456789".find(first) == null) {
                        return null;
                    }
                    tz++;
                    digits++;
                }
                if (digits == 0) {
                    return null;
                }
            }

            if (tz >= suffix.length()) {
                // no timezone given
                return null;
            }

            var tzOffset = 0;
            if ("Z".equals(suffix.substring(tz, tz + 1))) {
                if (suffix.length() != tz + 1) {
                    return null;
                }
            } else {
                // +HH:MM
                if (suffix.length() - tz != 6 ||
                    !":".equals(suffix.substring(tz + 3, tz + 4)) ||
                    "+-".find(suffix.substring(tz, tz + 1)) == null ||
                    "0123456789".find(suffix.substring(tz + 1, tz + 2)) == null ||
                    "0123456789".find(suffix.substring(tz + 2, tz + 3)) == null ||
                    "0123456789".find(suffix.substring(tz + 4, tz + 5)) == null ||
                    "0123456789".find(suffix.substring(tz + 5, tz + 6)) == null) {
                    return null;
                }
                var offsetHour = (suffix.substring(tz + 1, tz + 3) as String).toNumber() as Number;
                var offsetMinute = (suffix.substring(tz + 4, tz + 6) as String).toNumber() as Number;
                // ISO 8601 offsets extend to 14:00, but not beyond it.
                if (offsetHour > 14 || offsetMinute > 59 ||
                    (offsetHour == 14 && offsetMinute != 0)) {
                    return null;
                }
                tzOffset = offsetHour * Gregorian.SECONDS_PER_HOUR;
                tzOffset += offsetMinute * Gregorian.SECONDS_PER_MINUTE;

                var sign = suffix.substring(tz, tz + 1);
                if ("+".equals(sign)) {
                    tzOffset = -tzOffset;
                } else if ("-".equals(sign) && tzOffset == 0) {
                    // -00:00 denotes unknown timezone
                    return null;
                }
            }

            return moment.add(new Time.Duration(tzOffset));
        } catch (e) {
            // Transit data is external input. A malformed timestamp must not
            // abort an onUpdate callback on a constrained watch.
            return null;
        }
    }

    static function validDateTime(year as Number, month as Number, day as Number,
                                          hour as Number, minute as Number,
                                          second as Number) as Boolean {
        // Gregorian.moment() ends the app with an uncatchable "Invalid Value"
        // error outside the years of a 32 bit Moment (the Connect IQ simulator
        // for the Descent Mk1 does for 1969 and for 2107). A catch cannot
        // contain that, so the range is checked here. A departure is never
        // that far from now.
        if (year < 1970 || year > 2105 || month < 1 || month > 12 || day < 1 ||
            hour > 23 || minute > 59 || second > 59) {
            return false;
        }
        var days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
        if (month == 2 && (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0))) {
            return day <= 29;
        }
        return day <= days[month - 1];
    }

    static var compared as Number = 0;
    static var accepted as Number = 0;
    static var different as Number = 0;
    static var firstDifference as String = "";

    static function reset() as Void {
        compared = 0;
        accepted = 0;
        different = 0;
        firstDifference = "";
    }

    // Both must reject, or both accept with the same epoch seconds.
    static function check(text as Object?) as Void {
        var before = UtilsParseReference.parse(text as String?);
        var after = Utils.parseIsoDate(text as String?);
        compared++;
        if (before != null) {
            accepted++;
        }
        var same = before == null ? after == null :
            after != null && (before as Time.Moment).value() == (after as Time.Moment).value();
        if (!same) {
            different++;
            if (firstDifference.length() == 0) {
                firstDifference = text instanceof String ? text as String : "(not a string)";
            }
        }
    }

    static function assertSame(logger as Logger, name as String, minimumAccepted as Number) as Void {
        logger.debug(name + ": compared=" + compared + " accepted=" + accepted +
            " different=" + different);
        Test.assertEqualMessage("", firstDifference, name + ": first difference");
        Test.assertEqualMessage(0, different, name + ": texts that differ");
        Test.assertMessage(accepted >= minimumAccepted, name + ": the corpus accepts enough texts");
        Test.assertMessage(compared - accepted >= minimumAccepted, name + ": the corpus rejects enough texts");
    }

    static function pad(value as Number, width as Number) as String {
        return value.format("%0" + width + "d");
    }

    // Small deterministic generator (the Numerical Recipes constants), so a
    // difference can be reproduced from the same run.
    static var seed as Number = 12345;
    static function next(limit as Number) as Number {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return (seed >> 8) % limit;
    }

    // Every calendar field around its limits, with Z; the years just outside
    // the accepted range; the leap year rule in every year of the range (2000
    // is a leap year and 2100 is not); and the other months' day limits in a
    // leap and a common year.
    static function calendarFields(logger as Logger) as Void {
        reset();
        var years = [0, 1, 4, 99, 100, 399, 400, 1600, 1900, 1969, 1970, 1971, 1999, 2000, 2024, 2025,
            2026, 2037, 2038, 2099, 2100, 2104, 2105, 2106, 2107, 2400, 9996, 9999] as Array<Number>;
        var days = [0, 1, 2, 9, 10, 27, 28, 29, 30, 31, 32, 99] as Array<Number>;
        for (var y = 0; y < years.size(); y++) {
            for (var month = 0; month <= 13; month++) {
                for (var d = 0; d < days.size(); d++) {
                    check(pad(years[y], 4) + "-" +
                        pad(month, 2) + "-" + pad(days[d], 2) +
                        "T12:34:56Z");
                }
            }
        }
        for (var year = 1970; year <= 2105; year++) {
            for (var day = 28; day <= 30; day++) {
                check(pad(year, 4) + "-02-" +
                    pad(day, 2) + "T00:00:00Z");
            }
        }
        var months = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 99] as Array<Number>;
        for (var year = 2024; year <= 2025; year++) {
            for (var m = 0; m < months.size(); m++) {
                for (var day = 0; day <= 32; day++) {
                    check(pad(year, 4) + "-" +
                        pad(months[m], 2) + "-" + pad(day, 2) +
                        "T23:59:59+13:00");
                }
            }
        }
        var hours = [0, 1, 9, 10, 12, 19, 20, 23, 24, 25, 29, 30, 99] as Array<Number>;
        var minutes = [0, 1, 9, 10, 59, 60, 61, 99] as Array<Number>;
        var seconds = [0, 1, 9, 10, 59, 60, 61, 99] as Array<Number>;
        for (var h = 0; h < hours.size(); h++) {
            for (var i = 0; i < minutes.size(); i++) {
                for (var s = 0; s < seconds.size(); s++) {
                    check("2026-11-20T" + pad(hours[h], 2) + ":" +
                        pad(minutes[i], 2) + ":" + pad(seconds[s], 2) + "Z");
                }
            }
        }
        assertSame(logger, "calendar fields", 500);
    }

    // The text after the seconds: fractions of 0..12 digits, Z or an offset, signs,
    // spaces, lowercase letters, missing or extra characters.
    static function zoneSuffixes(logger as Logger) as Void {
        reset();
        var zones = ["", "Z", "z", "ZZ", "Z ", " Z", "Z0", "ZZ", "+00:00", "-00:00", "+00:01", "-00:01",
            "+00:59", "-00:59", "+00:60", "+01:00", "-01:00", "+09:59", "+13:00", "-13:00",
            "+13:59", "-13:59", "+14:00", "-14:00", "+14:01", "-14:01", "+14:59", "+15:00",
            "-15:00", "+99:99", "+1:00", "+01:0", "+01:000", "+001:00", "+0100", "+01.00", "+01-00",
            "+01:00Z", "+01:00 ", " +01:00", "+ 1:00", "+0 :00", "++1:00", "+-1:00", "-+1:00",
            "+01:+0", "+01:-0", "+01:0-", "+0a:00", "+00:0a", "a1:00", "Z1:00", "+", "-", "+:", ":", "T",
            "UTC", "GMT", "z+00:00", "+00:00z", "+\u0660\u0661:00", "+01:\u0660\u0661", "\u2212" + "01:00",
            "+\uff10\uff11:00", "Z\u00e9", "\u00e9", "\u00e9Z", "+01:00\u00e9", "+01:0\u00e9"] as Array<String>;
        var fractions = ["", ".", ".0", ".5", ".00", ".123", ".000000000", ".9254277", ".1234567890",
            ".123456789012", ".x", ".0x0", ".0 ", ". 0", ".+5", ".-5", ".0.0", "..0", ".0,0", ",0",
            "\u00e9", ".\u00e90", ".0\u00e9", ".\u0660", ".\uff11", "0", "5", "x"] as Array<String>;
        var bases = ["2026-11-20T12:34:56", "2024-02-29T23:59:59", "0001-01-01T00:00:00",
            "9999-12-31T23:59:59"] as Array<String>;
        for (var b = 0; b < bases.size(); b++) {
            for (var f = 0; f < fractions.size(); f++) {
                for (var z = 0; z < zones.size(); z++) {
                    check(bases[b] + fractions[f] + zones[z]);
                }
            }
        }
        // Every fraction length 0..12 with every zone form that is accepted.
        var digits = "";
        for (var length = 0; length <= 12; length++) {
            var fraction = length == 0 ? "" : "." + digits;
            var tails = ["Z", "+00:00", "-00:00", "+05:30", "-05:30", "+14:00", "-14:00", "+14:01"] as Array<String>;
            for (var t = 0; t < tails.size(); t++) {
                check("2026-11-20T12:34:56" + fraction + tails[t]);
                check("2026-11-20T12:34:56" + fraction);
            }
            digits += (length % 10).toString();
        }
        assertSame(logger, "zone suffixes", 200);
    }

    // One character replaced, inserted or deleted at every position of valid
    // timestamps: signs, spaces, plus and minus in digit positions, lowercase
    // separators, and characters that are not ASCII, including digits of other
    // scripts. Also every prefix and some trailing characters.
    static function singleCharacterEdits(logger as Logger) as Void {
        reset();
        var bases = ["2026-11-20T12:34:56Z", "2024-02-29T23:59:59+14:00",
            "2026-11-20T12:34:56.250-05:30", "2026-11-20T12:34:56.9254277Z",
            "2026-11-20T12:34:56+00:00"] as Array<String>;
        var chars = ["0", "1", "9", "a", "x", " ", "+", "-", "T", "t", ":", "Z", "z", ".", "/", ",",
            "\t", "\n", "\u00a0", "\u00e9", "\u0663", "\uff10", "\u2212", "\u3000", "\u20ac"] as Array<String>;
        for (var b = 0; b < bases.size(); b++) {
            var base = bases[b];
            var size = base.length();
            for (var length = 0; length <= size; length++) {
                check(base.substring(0, length));
            }
            for (var p = 0; p <= size; p++) {
                var head = base.substring(0, p) as String;
                var tail = p < size ? base.substring(p, size) as String : "";
                var rest = p + 1 <= size ? base.substring(p + 1, size) as String : "";
                check(head + rest);
                for (var c = 0; c < chars.size(); c++) {
                    check(head + chars[c] + tail);
                    if (p < size) {
                        check(head + chars[c] + rest);
                    }
                }
            }
        }
        assertSame(logger, "single character edits", 100);
    }

    // Random texts: structured ones with up to four substituted or inserted
    // characters, and unstructured ones of 0..32 characters from the alphabet that
    // matters to the grammar.
    static function randomTexts(logger as Logger) as Void {
        reset();
        seed = 20261211;
        var alphabet = ["0", "1", "2", "5", "9", "-", "-", ":", ":", "T", "t", "Z", "z", ".", "+", " ",
            "\u00e9", "\u0663", "a"] as Array<String>;
        var bases = ["2026-11-20T12:34:56Z", "2024-02-29T23:59:59+14:00", "2026-11-20T12:34:56.250-05:30",
            "2026-11-20T12:34:56.9254277Z"] as Array<String>;
        for (var n = 0; n < 1500; n++) {
            var text = bases[next(bases.size())];
            var edits = 1 + next(4);
            for (var e = 0; e < edits; e++) {
                var at = next(text.length() + 1);
                var c = alphabet[next(alphabet.size())];
                var kind = next(3);
                var head = text.substring(0, at) as String;
                if (kind == 0 && at < text.length()) {
                    text = head + c + text.substring(at + 1, text.length());
                } else if (kind == 1) {
                    text = head + c + text.substring(at, text.length());
                } else if (at < text.length()) {
                    text = head + text.substring(at + 1, text.length());
                }
            }
            check(text);
        }
        for (var n = 0; n < 1500; n++) {
            var text = "";
            var length = next(33);
            for (var i = 0; i < length; i++) {
                text += alphabet[next(alphabet.size())];
            }
            check(text);
        }
        // Digits random, everything else as a valid timestamp: mostly rejected by
        // the calendar, sometimes accepted.
        for (var n = 0; n < 1500; n++) {
            var text = pad(1960 + next(151), 4) + "-" +
                pad(next(14), 2) + "-" +
                pad(next(33), 2) + "T" +
                pad(next(26), 2) + ":" +
                pad(next(62), 2) + ":" +
                pad(next(62), 2) +
                (next(2) == 0 ? "" : "." + next(1000)) +
                (next(3) == 0 ? "Z" : (next(2) == 0 ? "+" : "-") +
                    pad(next(16), 2) + ":" +
                    pad(next(62), 2));
            check(text);
        }
        // A value that is not a String is outside the contract: the call of a
        // missing method on it ends the app, which no catch contains, in the
        // reference and in the parser alike. Only null and short texts here.
        var others = [null, "", " ", "Z", "0", "2026"] as Array<Object?>;
        for (var i = 0; i < others.size(); i++) {
            check(others[i]);
        }
        assertSame(logger, "random texts", 100);
    }
}
