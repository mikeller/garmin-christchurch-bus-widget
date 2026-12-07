import Toybox.Lang;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.WatchUi;
import Toybox.Time;
import Toybox.Time.Gregorian;

class ChristchurchBusView extends BaseChristchurchBusView {
    var data as Dictionary<String, String or Array> = {} as Dictionary<String, String or Array>;
    // One bounded entry shared across view instances (a cache hit recreates the view).
    private static var fittedRows as Array = [];
    private static var fittedSecond as Number = -1;
    private static var fittedWidth as Number = -1;
    private static var fittedHeight as Number = -1;
    private static var fittedStartY as Number = -1;
    private static var fittedVisits as Array?;
    private static var fittedX as Number = 0;
    // True while the data is a cached record that is no longer valid, shown
    // before the request for it has answered or after it failed. Such a record
    // may only be drawn as departures: with none left to draw it must not say
    // anything, least of all that there are no more buses.
    private var cachedOnly as Boolean = false;
        
    function initialize(data as Dictionary<String, String or Array>, displayName as String, dataIsStale as Boolean, subtitle as String?, distanceSuffix as String?) {
        BaseChristchurchBusView.initialize(displayName, dataIsStale, subtitle, distanceSuffix);

        self.data = data;
    }

    function setCachedOnly(cachedOnly as Boolean) as Void {
        self.cachedOnly = cachedOnly;
    }

    // The text for a page with no departure to draw, or null for none.
    function emptyPageText(now as Time.Moment) as String? {
        return emptyText(data, cachedOnly, now);
    }

    function onUpdate(dc as Dc) as Void {
        BaseChristchurchBusView.onUpdate(dc);

        var screenWidth = dc.getWidth();
        var screenHeight = dc.getHeight();
        var rowHeight = dc.getFontHeight(Graphics.FONT_XTINY);

        // Each title variant supplies its actual bottom in cursorY; only
        // nearby titles may reserve fewer departure rows when they wrap.
        var linesToShow = departureRowsToShow(dc, rowHeight);

        var now = Time.now();
        var second = now.value();
        var visitsToFit = data["MonitoredStopVisit"] as Array<Dictionary>?;
        // The displayed countdown includes seconds. A new second changes the row
        // text and must refit; a redraw within that second reuses the measured rows.
        if (second != fittedSecond ||
            !DepartureRowsKey.same(visitsToFit, fittedVisits, screenWidth, fittedWidth,
                                   screenHeight, fittedHeight, cursorY, fittedStartY)) {
            fittedRows = [];
            fittedSecond = second;
            fittedWidth = screenWidth;
            fittedHeight = screenHeight;
            fittedStartY = cursorY;
            fittedVisits = visitsToFit;
            var index = 0;
            var rows = [] as Array;
            if (visitsToFit != null) {
                while (rows.size() < linesToShow && index < visitsToFit.size()) {
                    var visitToFit = visitsToFit[index];
                    var departure = departureOf(visitToFit);
                    if (isDrawn(departure, now)) {
                        var difference = (departure as Time.Moment).compare(now);
                        var wait = (difference / 60).format("%02d") + ":" + (difference % 60).format("%02d");
                        rows.add([wait, visitToFit["PublishedLineName"],
                                  visitToFit["DestinationName"], visitToFit["VehicleAtStop"] == true]);
                    }
                    index++;
                }
            }
            var step = rowHeight + Constants.VERTICAL_SPACE;
            fittedX = calculateViewPortBoundaryX(cursorY, rowHeight, screenWidth, screenHeight, false);
            var bottomLeft = calculateViewPortBoundaryX(
                cursorY + (linesToShow - 1) * step, rowHeight,
                screenWidth, screenHeight, false);
            if (bottomLeft > fittedX) {
                fittedX = bottomLeft;
            }
            for (var i = 0; i < rows.size(); i++) {
                var row = rows[i] as Array;
                var rowY = cursorY + i * step;
                if (rowY + rowHeight > screenHeight - Constants.VERTICAL_SPACE) {
                    break;
                }
                var right = calculateViewPortBoundaryX(rowY, rowHeight, screenWidth, screenHeight, true);
                var width = right - fittedX - Constants.HORIZONTAL_SPACE;
                fittedRows.add([DepartureRowFit.fit(row[0] as String, row[1] as String?,
                    row[2] as String?, width, dc), row[3]]);
            }
        }

        var lineCount = 0;
        var visits = data["MonitoredStopVisit"] as Array<Dictionary>?;
        if (visits != null && visits.size() > 0 && fittedRows.size() > 0) {
            while (lineCount < fittedRows.size()) {
                var row = fittedRows[lineCount] as Array;
                if (row[1] as Boolean) {
                    dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_WHITE);
                } else {
                    dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
                }
                dc.drawText(fittedX, cursorY, Graphics.FONT_XTINY,
                            row[0] as String, Graphics.TEXT_JUSTIFY_LEFT);
                cursorY += rowHeight + Constants.VERTICAL_SPACE;
                lineCount++;
            }
        } else {
            var errorMessage = emptyText(data, cachedOnly, now);
            if (errorMessage == null) {
                return;
            }

            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
            dc.drawText(calculateViewPortBoundaryX(cursorY,
                rowHeight, screenWidth, screenHeight, false),
                cursorY, Graphics.FONT_XTINY, errorMessage, Graphics.TEXT_JUSTIFY_LEFT);
        }
    }

    // The text for a page that has no departure to draw. A cached-only record
    // says nothing: it is not an answer, so neither "no more buses" nor an
    // error from an earlier response may be presented as current. The page
    // then reads as loading (or as offline, when the offline icon is shown).
    static function emptyText(data as Dictionary<String, String or Array>, cachedOnly as Boolean,
                              now as Time.Moment) as String? {
        if (cachedOnly) {
            return null;
        }
        var visits = data["MonitoredStopVisit"] as Array<Dictionary>?;
        var errorMessage = "";
        var errorCondition = data["ErrorCondition"] as Dictionary<String, String or Dictionary>?;
        if (errorCondition != null) {
            errorMessage = Constants.UNKNOWN_ERROR_STRING;
            var errorKeys = errorCondition.keys();
            var error = null;
            for (var i = 0; i < errorKeys.size(); i++) {
                if (!"Description".equals(errorKeys[i])) {
                    error = errorKeys[i];

                    break;
                }
            }
            if (error != null) {
                var errorText = (errorCondition[error] as Dictionary<String, String>)["ErrorText"];
                if ("OtherError".equals(error) && "No trips on stop.".equals(errorText)) {
                    errorMessage = Constants.NO_BUSES_STRING;
                } else {
                    errorMessage = error + ": " + errorText;
                }
            } else {
                var errorDescription = errorCondition["Description"] as String?;
                if (errorDescription != null) {
                    errorMessage = errorDescription;
                }
            }
        } else {
            errorMessage = noDepartureMessage(visits, now);
        }
        return errorMessage;
    }

    // The visit's departure time, or null when the visit or its time is unusable.
    static function departureOf(visit as Object?) as Time.Moment? {
        if (!(visit instanceof Dictionary)) {
            return null;
        }
        var text = (visit as Dictionary)["ExpectedDepartureTime"];
        return text instanceof String ? Utils.parseIsoDate(text as String) : null;
    }

    // The one rule for what is drawn: a departure now or in the future. A
    // departure that is exactly now still shows 00:00. The row builder, the
    // no-more-buses message and the cached-only decision all use it.
    static function isDrawn(departure as Time.Moment?, now as Time.Moment) as Boolean {
        return departure != null && (departure as Time.Moment).compare(now) >= 0;
    }

    // True when at least one visit would be drawn at now.
    static function hasDrawnDeparture(visits as Array?, now as Time.Moment) as Boolean {
        if (visits == null) {
            return false;
        }
        for (var i = 0; i < (visits as Array).size(); i++) {
            if (isDrawn(departureOf((visits as Array)[i]), now)) {
                return true;
            }
        }
        return false;
    }

    // An empty successful payload, or one whose every visit has a valid time
    // that has passed, has no more buses. A payload that holds anything else
    // but could not be rendered (an unusable visit or time, or a live visit
    // that did not fit) is uncertain, not proof that buses have stopped.
    static function noDepartureMessage(visits as Array?, now as Time.Moment) as String {
        if (visits == null || (visits as Array).size() == 0) {
            return Constants.NO_BUSES_STRING;
        }
        for (var i = 0; i < (visits as Array).size(); i++) {
            var departure = departureOf((visits as Array)[i]);
            if (departure == null || isDrawn(departure, now)) {
                return Constants.NO_INFORMATION_STRING;
            }
        }
        return Constants.NO_BUSES_STRING;
    }

   (:roundScreen)
    private function calculateViewPortBoundaryX(y as Number, fontHeight as Number, screenWidth as Number, screenHeight as Number, rightSide as Boolean) as Number {
        var circleOriginX = screenWidth / 2;
        var circleOriginY = screenHeight / 2;

        if (y > circleOriginY) {
            y += fontHeight;
        }
        // Keep the chord calculation defined if the last row falls beyond the circle.
        if (y < 0) { y = 0; }
        if (y > screenHeight) { y = screenHeight; }
        var normalisedY = 1.0f * (circleOriginY - y) / circleOriginY;
        var angle = Math.asin(normalisedY);
        if (rightSide) {
            angle += Math.PI;
        }
        var normalisedX = Math.cos(angle);
        return Math.round(circleOriginX - (normalisedX * circleOriginX)).toNumber();
    }

    (:semioctagonalScreen)
    private function calculateViewPortBoundaryX(y as Number, fontHeight as Number, screenWidth as Number, screenHeight as Number, rightSide as Boolean) as Number {        
        if (y > screenHeight / 2) {
            y += fontHeight;
        }

        var x;
        if (y < Constants.SEMIOCTAGONAL_CORNER_HEIGHT) {
            x = Constants.SEMIOCTAGONAL_CORNER_HEIGHT - y;
        } else if (y < screenHeight - Constants.SEMIOCTAGONAL_CORNER_HEIGHT) {
            x = 0;
        } else {
            x = y - (screenHeight - Constants.SEMIOCTAGONAL_CORNER_HEIGHT);
        }

        if (rightSide) {
            x = screenWidth - x;
        }

        return x;
    }
}
