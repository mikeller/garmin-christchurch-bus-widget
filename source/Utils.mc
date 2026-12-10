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
    static function parseIsoDate(date as String?) as Moment? {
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

    private static function validDateTime(year as Number, month as Number, day as Number,
                                          hour as Number, minute as Number,
                                          second as Number) as Boolean {
        // Gregorian.moment() ends the app with an uncatchable "Invalid Value"
        // error outside the years of a 32 bit Moment (the Connect IQ simulator
        // for the Descent Mk1 does for 1969 and for 2107). A catch cannot
        // contain that, so the range is checked here. A departure is never
        // that far from now.
        if (year < MIN_YEAR || year > MAX_YEAR || month < 1 || month > 12 || day < 1 ||
            hour > 23 || minute > 59 || second > 59) {
            return false;
        }
        var days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
        if (month == 2 && (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0))) {
            return day <= 29;
        }
        return day <= days[month - 1];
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
