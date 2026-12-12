import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

(:glance)
class Utils {
    // The years Gregorian.moment() accepts, with a year to spare at the end.
    private static const MIN_YEAR as Number = 1970;
    private static const MAX_YEAR as Number = 2105;

    // converts rfc3339 formatted timestamp to Time::Moment (null on error)
    // from https://forums.garmin.com/developer/connect-iq/f/discussion/2124/parsing-a-date-string-to-moment
    //
    // This runs for every departure of every stored response, so it reads the
    // UTF-8 bytes once and decodes the digits by arithmetic: a per-character
    // substring() and find() loop cost about 60% of the whole call. The
    // accepted text is unchanged. Every character of a valid timestamp is
    // ASCII, so a byte of any other value can never match, and a string with
    // a multi-byte character is rejected as before.
    static function parseIsoDate(date as String?) as Moment? {
        if (date == null) {
            return null;
        }
        try {
            // 0123456789012345678901234
            // 2011-10-17T13:00:00-07:00
            // 2011-10-17T16:30:55.000Z
            // 2011-10-17T16:30:55Z
            var bytes = (date as String).toUtf8Array();
            var size = bytes.size();
            // '-', '-', 'T', ':', ':' at 4, 7, 10, 13 and 16
            if (size < 20 || bytes[4] != 45 || bytes[7] != 45 || bytes[10] != 84 ||
                bytes[13] != 58 || bytes[16] != 58) {
                return null;
            }
            var year = twoDigits(bytes, 0);
            var low = twoDigits(bytes, 2);
            var month = twoDigits(bytes, 5);
            var day = twoDigits(bytes, 8);
            var hour = twoDigits(bytes, 11);
            var minute = twoDigits(bytes, 14);
            var second = twoDigits(bytes, 17);
            if (year < 0 || low < 0 || month < 0 || day < 0 || hour < 0 || minute < 0 ||
                second < 0) {
                return null;
            }
            year = year * 100 + low;
            if (!validDateTime(year, month, day, hour, minute, second)) {
                return null;
            }

            var tzOffset = timeZoneOffset(bytes, size);
            if (tzOffset == null) {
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
            return tzOffset == 0 ? moment : moment.add(new Time.Duration(tzOffset as Number));
        } catch (e) {
            // Transit data is external input. A malformed timestamp must not
            // abort an onUpdate callback on a constrained watch.
            return null;
        }
    }

    // The two ASCII digits at bytes[at] and bytes[at + 1] as 0..99, else -1.
    private static function twoDigits(bytes as Array<Number>, at as Number) as Number {
        var tens = bytes[at] - 48;
        var ones = bytes[at + 1] - 48;
        if (tens < 0 || tens > 9 || ones < 0 || ones > 9) {
            return -1;
        }
        return tens * 10 + ones;
    }

    // Checks what follows the seconds: an optional fraction of at least one
    // digit, then Z or +HH:MM / -HH:MM. Returns the seconds to add to the
    // moment (the offset, negated for '+'), or null when the text is not valid.
    private static function timeZoneOffset(bytes as Array<Number>, size as Number) as Number? {
        var at = 19;
        if (bytes[at] == 46) {
            // Step over the decimal point, then require at least one
            // fractional digit before the time zone.
            at++;
            var first = at;
            while (at < size && bytes[at] != 45 && bytes[at] != 43 && bytes[at] != 90) {
                if (bytes[at] < 48 || bytes[at] > 57) {
                    return null;
                }
                at++;
            }
            if (at == first) {
                return null;
            }
        }
        if (at >= size) {
            // no timezone given
            return null;
        }
        if (bytes[at] == 90) {
            return size == at + 1 ? 0 : null;
        }
        // +HH:MM
        if (size - at != 6 || bytes[at + 3] != 58 || (bytes[at] != 43 && bytes[at] != 45)) {
            return null;
        }
        var offsetHour = twoDigits(bytes, at + 1);
        var offsetMinute = twoDigits(bytes, at + 4);
        // ISO 8601 offsets extend to 14:00, but not beyond it.
        if (offsetHour < 0 || offsetMinute < 0 || offsetHour > 14 || offsetMinute > 59 ||
            (offsetHour == 14 && offsetMinute != 0)) {
            return null;
        }
        var tzOffset = offsetHour * Gregorian.SECONDS_PER_HOUR +
            offsetMinute * Gregorian.SECONDS_PER_MINUTE;
        if (bytes[at] == 43) {
            return -tzOffset;
        }
        // -00:00 denotes unknown timezone
        return tzOffset == 0 ? null : tzOffset;
    }

    private static function validDateTime(year as Number, month as Number, day as Number,
                                          hour as Number, minute as Number,
                                          second as Number) as Boolean {
        // Gregorian.moment() ends the app for a year outside this range, and
        // a catch cannot stop that.
        if (year < MIN_YEAR || year > MAX_YEAR || month < 1 || month > 12 || day < 1 ||
            hour > 23 || minute > 59 || second > 59) {
            return false;
        }
        if (month == 2) {
            return day <= ((year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) ? 29 : 28);
        }
        return day <= (month == 4 || month == 6 || month == 9 || month == 11 ? 30 : 31);
    }

    // Unfortunately this is not the inverse of parseIsoDate, as Moment does not keep track of the timezone
    static function dateToIsoString(date as Moment) as String {
        var dateInfo = Gregorian.info(date as Moment, Time.FORMAT_SHORT);
        return Lang.format("$1$-$2$-$3$T$4$:$5$:$6$-00:00", [
            dateInfo.year.format("%04d"),
            (dateInfo.month as Number).format("%02d"),
            dateInfo.day.format("%02d"),
            dateInfo.hour.format("%02d"),
            dateInfo.min.format("%02d"),
            dateInfo.sec.format("%02d"),
        ]);
    }

    static function locationToString(latitude as Float, longitude as Float) as String {
        return latitude.format("%.3f") + " " + longitude.format("%.3f");
    }

    static function log(message as String) as Void {
        System.println(Utils.dateToIsoString(Time.now()) + ": " + message);
    }
}
