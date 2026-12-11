import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;
import Toybox.Time.Gregorian;

(:debug, :nearby)
class NearbyDepartureCoverageTestData {
    static function data(line as String, destination as String) as Dictionary {
        return {"ValidUntil" => "2030-11-20T12:00:00Z", "MonitoredStopVisit" => [
            {"PublishedLineName" => line, "DestinationName" => destination,
             "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"}
        ]} as Dictionary;
    }

    // An ISO time in UTC with a Z suffix. Utils.dateToIsoString() formats
    // local fields, so labelling its output Z would shift the time by the
    // watch's zone offset.
    static function utcIso(moment as Time.Moment) as String {
        var info = Gregorian.utcInfo(moment, Time.FORMAT_SHORT);
        return Lang.format("$1$-$2$-$3$T$4$:$5$:$6$Z", [
            info.year.format("%04d"), (info.month as Number).format("%02d"),
            info.day.format("%02d"), info.hour.format("%02d"),
            info.min.format("%02d"), info.sec.format("%02d")]);
    }

    static function prepare(raw as Array) as Array {
        var result = [] as Array;
        for (var i = 0; i < raw.size(); i++) {
            var row = raw[i] as Array;
            var entry = [row[0], row[1], null, row[3], null, null,
                {} as Dictionary<String, Boolean>, false] as Array;
            NearbyDepartureCoverage.mergeInto(entry,
                NearbyDepartureCoverage.keys(row[2] as Dictionary?));
            result.add(entry);
        }
        return result;
    }
}

(:test, :nearby)
function testNearbyDepartureCoverage(logger as Logger) as Boolean {
    var shared = NearbyDepartureCoverageTestData.data("8", "City");
    var opposite = NearbyDepartureCoverageTestData.data("8", "Airport");
    var shortTurn = NearbyDepartureCoverageTestData.data("8", "City");
    var entries = [[1001, 1l, shared, false], [1002, 4l, shared, false],
                   [1003, 9l, opposite, false], [1004, 16l, shortTurn, false],
                   [1005, 25l, null, false]] as Array;
    var prepared = NearbyDepartureCoverageTestData.prepare(entries);
    var selected = NearbyDepartureCoverage.select(prepared, [] as Array, 3);
    Test.assertEqualMessage(3, selected.size(), "three visible pages");
    Test.assertEqualMessage(1001, (selected[0] as Array)[0], "nearest retained");
    Test.assertEqualMessage(1003, (selected[1] as Array)[0], "different destination retained");
    Test.assertEqualMessage(1005, (selected[2] as Array)[0], "unknown retained");
    var split = NearbyDepartureCoverage.split(prepared, [] as Array, 3);
    var dropped = split[1] as Array;
    Test.assertEqualMessage(2, dropped.size(), "only examined, covered stops dropped");
    Test.assertEqualMessage(1002, (dropped[0] as Array)[0], "shared departure dropped");
    Test.assertEqualMessage(1004, (dropped[1] as Array)[0], "later covered stop dropped");
    split = NearbyDepartureCoverage.split(NearbyDepartureCoverageTestData.prepare(
        [[1001, 1l, shared, false], [1003, 4l, opposite, false],
         [1002, 9l, shared, false], [1005, 16l, null, false]] as Array),
        [] as Array, 2);
    Test.assertEqualMessage(2, (split[0] as Array).size(), "page limit reached");
    Test.assertEqualMessage(0, (split[1] as Array).size(),
        "unexamined stops beyond page limit are not coverage-dropped");
    split = NearbyDepartureCoverage.split(NearbyDepartureCoverageTestData.prepare(
        [[1001, 1l, shared, false], [1002, 4l, shared, false],
         [1003, 9l, null, false]] as Array), [] as Array, 2);
    Test.assertEqualMessage(1002, ((split[1] as Array)[0] as Array)[0],
        "covered stop before page limit is eligible for recheck");
    Test.assertEqualMessage(1003, ((split[0] as Array)[1] as Array)[0],
        "pending stop stays visible and is not dropped");
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(
        NearbyDepartureCoverageTestData.prepare([[1002, 4l, shared, false]] as Array),
        NearbyDepartureCoverageTestData.prepare([[2001, 4l, shared, true]] as Array),
        3).size(), "equal-distance favourite does not cover");
    Test.assertEqualMessage(0, NearbyDepartureCoverage.select(
        NearbyDepartureCoverageTestData.prepare([[1002, 4l, shared, false]] as Array),
        NearbyDepartureCoverageTestData.prepare([[2001, 1l, shared, true]] as Array),
        3).size(), "strictly closer favourite covers");
    var validVisits = shared["MonitoredStopVisit"] as Array;
    Test.assertMessage(NearbyDepartureCoverage.keys(
        {"MonitoredStopVisit" => validVisits} as Dictionary) != null,
        "the same valid visits establish coverage without an error");
    Test.assertMessage(NearbyDepartureCoverage.keys(
        {"ErrorCondition" => "No trips on stop.", "MonitoredStopVisit" => validVisits}
            as Dictionary) == null,
        "errors cannot establish coverage");
    Test.assertMessage(NearbyDepartureCoverage.keys(
        {"MonitoredStopVisit" => [] as Array} as Dictionary) == null,
        "no departures cannot establish coverage");
    return true;
}

(:test, :nearby)
function testNearbyBoundedKeysAndMonotonicCoverage(logger as Logger) as Boolean {
    var visits = [] as Array;
    for (var i = 0; i < NearbyDepartureCoverage.MAX_VISITS; i++) {
        visits.add({"PublishedLineName" => "8", "DestinationName" => "Place " + i,
            "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"});
    }
    var data = {"MonitoredStopVisit" => visits} as Dictionary;
    NearbyWorkBudget.begin();
    var first = NearbyDepartureCoverage.keys(data);
    Test.assertEqualMessage(32, (first as Array).size(), "32 unique keys");
    Test.assertEqualMessage(32, NearbyWorkBudget.visits, "bounded first parse");
    visits.add({"PublishedLineName" => "8", "DestinationName" => "Extra",
        "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"});
    Test.assertMessage(NearbyDepartureCoverage.keys(data) == null, "33 visits unknown");
    Test.assertEqualMessage(32, NearbyWorkBudget.visits,
        "oversized response examined no visits");
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    NearbyDepartureCoverage.mergeInto(provider,
        NearbyDepartureCoverage.keys(NearbyDepartureCoverageTestData.data("8", "City")));
    Test.assertMessage(NearbyDepartureCoverage.observe(provider, null),
        "unknown response revokes unverified history");
    Test.assertMessage(provider[2] == null, "unknown provider cannot hide another stop");
    NearbyDepartureCoverage.observe(provider,
        NearbyDepartureCoverageTestData.data("8", "City"));
    NearbyDepartureCoverage.mergeInto(provider,
        NearbyDepartureCoverage.keys(NearbyDepartureCoverageTestData.data("8", "Airport")));
    Test.assertEqualMessage(2, (provider[2] as Array).size(), "old and new keys accumulated");
    var candidates = NearbyDepartureCoverageTestData.prepare(
        [[1001, 4l, NearbyDepartureCoverageTestData.data("8", "City"), false],
         [1002, 9l, NearbyDepartureCoverageTestData.data("8", "Airport"), false]] as Array);
    Test.assertEqualMessage(0, (NearbyDepartureCoverage.split(candidates, [provider], 2)[0] as Array).size(),
        "later response does not restore previously covered stop");
    var colliding = NearbyDepartureCoverageTestData.prepare(
        [[1003, 16l, NearbyDepartureCoverageTestData.data("8C", "ity"), false]] as Array);
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(colliding, [provider], 2).size(),
        "length prefix distinguishes joined fields");
    return true;
}

(:test, :nearby)
function testNearbyCoverageIgnoresDepartedVisits(logger as Logger) as Boolean {
    var future = NearbyDepartureCoverageTestData.utcIso(Time.now().add(new Time.Duration(120)));
    var past = NearbyDepartureCoverageTestData.utcIso(
        Time.now().subtract(new Time.Duration(120)));
    var closer = {"MonitoredStopVisit" => [
        {"PublishedLineName" => "8", "DestinationName" => "City",
         "ExpectedDepartureTime" => future}
    ]} as Dictionary;
    var redundant = {"MonitoredStopVisit" => [
        {"PublishedLineName" => "8", "DestinationName" => "City",
         "ExpectedDepartureTime" => future},
        {"PublishedLineName" => "9", "DestinationName" => "Past only",
         "ExpectedDepartureTime" => past}
    ]} as Dictionary;
    var entries = NearbyDepartureCoverageTestData.prepare(
        [[1001, 1l, closer, false], [1002, 4l, redundant, false]] as Array);
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(entries, [] as Array, 2).size(),
        "departed unique visit cannot retain an otherwise redundant stop");
    var redundantVisits = redundant["MonitoredStopVisit"] as Array;
    Test.assertMessage(NearbyDepartureCoverage.keys(
        {"MonitoredStopVisit" => [redundantVisits[1]]} as Dictionary) == null,
        "past-only response provides no coverage");
    var departed = {"MonitoredStopVisit" => [
        {"PublishedLineName" => "8", "DestinationName" => "City",
         "ExpectedDepartureTime" => future},
        {"PublishedLineName" => "  ", "DestinationName" => "Past only",
         "ExpectedDepartureTime" => past}
    ]} as Dictionary;
    Test.assertMessage(NearbyDepartureCoverage.keys(departed) == null,
        "a departed visit with a blank line makes the response unusable");
    departed = {"MonitoredStopVisit" => [
        {"PublishedLineName" => "8", "DestinationName" => "City",
         "ExpectedDepartureTime" => future},
        {"PublishedLineName" => "9", "DestinationName" => "Past only",
         "ExpectedDepartureTime" => past}
    ]} as Dictionary;
    Test.assertEqualMessage(1, (NearbyDepartureCoverage.keys(departed) as Array).size(),
        "a well-formed departed visit still contributes no key");
    return true;
}

(:test, :nearby)
function testNearbySyntheticSelectionWorkBudget(logger as Logger) as Boolean {
    var rows = [] as Array;
    var favourites = [] as Array<Number>;
    var visits = [] as Array;
    for (var i = 0; i < 32; i++) {
        visits.add({"PublishedLineName" => "8", "DestinationName" => "Stop " + i,
            "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"});
    }
    var data = {"MonitoredStopVisit" => visits} as Dictionary;
    for (var i = 0; i < 56; i++) {
        rows.add([1001 + i, 0, i + 1, "S"]);
        if (i >= 8 && i < 24) {
            favourites.add(1001 + i);
        }
    }
    NearbyWorkBudget.begin();
    var split = NearbyStopMaths.nearestSplit(rows, 0, 0, favourites, 8);
    var candidates = [] as Array;
    var providers = [] as Array;
    var nearest = split[0] as Array;
    for (var i = 0; i < nearest.size(); i++) {
        var entry = nearest[i] as Array;
        var provider = [entry[0], (i + 1).toLong(), null, false,
            entry[1], entry[2], {} as Dictionary<String, Boolean>, false] as Array;
        NearbyDepartureCoverage.mergeInto(provider, NearbyDepartureCoverage.keys(data));
        candidates.add(provider);
    }
    for (var i = 0; i < favourites.size(); i++) {
        var provider = [favourites[i], (i + 9).toLong(), null, true,
            null, null, {} as Dictionary<String, Boolean>, false] as Array;
        NearbyDepartureCoverage.mergeInto(provider, NearbyDepartureCoverage.keys(data));
        providers.add(provider);
    }
    NearbyDepartureCoverage.split(candidates, providers, 5);
    Test.assertMessage(NearbyWorkBudget.visits <= 24 * 32,
        "eight candidates and sixteen favourites parse at most 32 visits each");
    // This test deliberately parses and merges all 24 x 32 responses in a
    // single call. The earlier 2048 bound counted coverage loops only; the
    // instrumentation now also counts both nearest-selection passes.
    // The actual manualRefresh callback has a separate strict 2000 budget
    // and must parse zero visits.
    Test.assertMessage(NearbyWorkBudget.iterations <= 3072,
        "bounded synthetic selection, key parsing and merging iterations");
    Test.assertMessage(NearbyWorkBudget.distances <= 2 * 56,
        "nearest split calculates no more than two distances per row");
    Test.assertEqualMessage(0, NearbyWorkBudget.reads, "pure test performs no Storage reads");
    Test.assertEqualMessage(0, NearbyWorkBudget.validates, "pure test validates no tile");
    Test.assertEqualMessage(0, NearbyWorkBudget.titles, "pure test performs no title lookup");
    return true;
}

(:test, :nearby)
function testNearbySessionKeyOverflowRestoresStops(logger as Logger) as Boolean {
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    var candidate = NearbyDepartureCoverageTestData.prepare(
        [[1002, 4l, NearbyDepartureCoverageTestData.data("8", "City"), false]] as Array);
    var initial = NearbyDepartureCoverageTestData.data("8", "City");
    Test.assertMessage(NearbyDepartureCoverage.observe(provider, initial),
        "initial provider key");
    for (var i = 1; i < NearbyDepartureCoverage.MAX_SESSION_KEYS; i++) {
        NearbyDepartureCoverage.observe(provider,
            NearbyDepartureCoverageTestData.data("Line " + i, "Destination " + i));
    }
    Test.assertEqualMessage(32, (provider[2] as Array).size(), "exactly at cap usable");
    Test.assertEqualMessage(0,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "proven shared candidate initially dropped");
    Test.assertMessage(NearbyDepartureCoverage.observe(provider,
        NearbyDepartureCoverageTestData.data("New", "Terminus")), "33rd distinct key overflows");
    Test.assertMessage(provider[7] == true && provider[2] == null,
        "overflow is unknown, not a truncated covering set");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "coverage no longer provable, dropped stop restored");
    Test.assertEqualMessage(0, NearbyPageOrder.preserve(
        {"stopId" => 1002, "nearby" => true},
        [{"stopId" => 1002, "nearby" => true}] as Array<Dictionary>, 0),
        "restoring coverage does not move the viewed nearby page");
    Test.assertEqualMessage(0, (provider[6] as Dictionary).size(), "old keys released");
    Test.assertMessage(!NearbyDepartureCoverage.observe(provider, initial),
        "overflow stays unknown until a new tile session starts");
    var moved = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    Test.assertMessage(NearbyDepartureCoverage.observe(moved, initial),
        "new tile session accepts fresh bounded keys");
    Test.assertEqualMessage(0,
        (NearbyDepartureCoverage.split(candidate, [moved], 1)[0] as Array).size(),
        "new session may prove coverage again");
    var large = [] as Array;
    for (var i = 0; i <= NearbyDepartureCoverage.MAX_VISITS; i++) {
        large.add({"PublishedLineName" => "8", "DestinationName" => "City",
            "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"});
    }
    Test.assertMessage(NearbyDepartureCoverage.observe(moved,
        {"MonitoredStopVisit" => large} as Dictionary), "oversized response overflows");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [moved], 1)[0] as Array).size(),
        "oversized response cannot suppress with previously cached keys");
    Test.assertMessage(moved[2] == null && moved[7] == true,
        "oversized response invalidates even previously observed provider keys");
    var malformed = [2002, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    Test.assertMessage(!NearbyDepartureCoverage.observe(malformed,
        {"MonitoredStopVisit" => [
            {"PublishedLineName" => "8", "DestinationName" => 12,
             "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"}
        ]} as Dictionary), "malformed visit cannot establish a key");
    Test.assertMessage(malformed[2] == null,
        "malformed response remains unknown, never an empty covering set");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [malformed], 1)[0] as Array).size(),
        "malformed provider cannot suppress the matching stop");
    NearbyDepartureCoverage.observe(malformed, initial);
    Test.assertEqualMessage(0,
        (NearbyDepartureCoverage.split(candidate, [malformed], 1)[0] as Array).size(),
        "valid provider can establish coverage");
    Test.assertMessage(NearbyDepartureCoverage.observe(malformed,
        {"MonitoredStopVisit" => [
            {"PublishedLineName" => "8", "DestinationName" => null,
             "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"}
        ]} as Dictionary), "invalid new payload clears old provider keys");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [malformed], 1)[0] as Array).size(),
        "invalid replacement response restores hidden stop");
    NearbyDepartureCoverage.observe(malformed, initial);
    Test.assertMessage(NearbyDepartureCoverage.observe(malformed,
        {"MonitoredStopVisit" => [] as Array} as Dictionary),
        "empty successful response revokes older keys");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [malformed], 1)[0] as Array).size(),
        "no-departure provider cannot suppress a stop");
    var onlyOversized = [2003, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    Test.assertMessage(NearbyDepartureCoverage.observe(onlyOversized,
        {"MonitoredStopVisit" => large} as Dictionary), "oversized fresh provider invalidated");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [onlyOversized], 1)[0] as Array).size(),
        "33-visit provider cannot suppress without any earlier keys");
    return true;
}

(:test, :nearby)
function testCoverageDroppedRecheckAndPageIdentity(logger as Logger) as Boolean {
    var shared = NearbyDepartureCoverageTestData.data("8", "City");
    var unique = NearbyDepartureCoverageTestData.data("9", "Airport");
    var entries = NearbyDepartureCoverageTestData.prepare(
        [[1001, 1l, shared, false], [1002, 4l, shared, false],
         [1003, 9l, unique, false], [1004, 16l, shared, false]] as Array);
    var split = NearbyDepartureCoverage.split(entries, [] as Array, 2);
    var selected = split[0] as Array;
    var dropped = split[1] as Array;
    Test.assertEqualMessage(2, selected.size(), "two pages fill the limit");
    Test.assertEqualMessage(1001, (selected[0] as Array)[0], "first page");
    Test.assertEqualMessage(1003, (selected[1] as Array)[0], "second page");
    Test.assertEqualMessage(1, dropped.size(), "only examined covered stop");
    Test.assertEqualMessage(1002, (dropped[0] as Array)[0],
        "unexamined fourth stop must not enter recheck set");
    var oldPage = {"stopId" => 1003, "nearby" => true};
    var pages = [{"stopId" => 1001, "nearby" => true},
                 {"stopId" => 1003, "nearby" => true}] as Array<Dictionary>;
    Test.assertEqualMessage(1, NearbyPageOrder.preserve(oldPage, pages, 0),
        "selected page initially second");
    Test.assertMessage(!NearbyRecheckPolicy.eligible(false, true, false, 0,
        false, false, null, 200), "timer/update cannot recheck a dropped stop");
    Test.assertMessage(NearbyRecheckPolicy.eligible(true, true, false, 0,
        false, false, 70, 200), "navigation may recheck an eligible dropped stop");
    Test.assertMessage(!NearbyRecheckPolicy.eligible(true, true, false, 0,
        false, false, 100, 200), "recently checked dropped stop is not eligible");
    // Once that dropped stop has new unique departures, its page is inserted
    // ahead of the selected page. Selection remains tied to the stop code.
    Test.assertMessage(NearbyDepartureCoverage.observe(entries[1] as Array,
        NearbyDepartureCoverageTestData.data("10", "Harbour")),
        "rechecked stop gains a distinct departure");
    split = NearbyDepartureCoverage.split(entries, [] as Array, 3);
    selected = split[0] as Array;
    Test.assertEqualMessage(3, selected.size(), "restored page joins the list");
    Test.assertEqualMessage(1002, (selected[1] as Array)[0], "restored before selected");
    pages = [{"stopId" => 1001, "nearby" => true},
             {"stopId" => 1002, "nearby" => true},
             {"stopId" => 1003, "nearby" => true}] as Array<Dictionary>;
    var index = NearbyPageOrder.preserve(oldPage, pages, 0);
    Test.assertEqualMessage(2, index, "selected index follows its stop");
    Test.assertEqualMessage(1003, pages[index]["stopId"], "selected stop unchanged");
    return true;
}

(:test, :nearby)
function testTrimmedResponseKeysAndNavigationCoverage(logger as Logger) as Boolean {
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    var candidate = NearbyDepartureCoverageTestData.prepare(
        [[1001, 4l, NearbyDepartureCoverageTestData.data("8", "City"), false],
         [1002, 9l, NearbyDepartureCoverageTestData.data("8", "Airport"), false]] as Array);
    Test.assertMessage(NearbyDepartureCoverage.observe(provider,
        NearbyDepartureCoverageTestData.data(" \t8 ", " City\r\n")),
        "response trims both fields before observing");
    Test.assertEqualMessage(0, (NearbyDepartureCoverage.split(
        [candidate[0]] as Array, [provider], 1)[0] as Array).size(),
        "trimmed live response covers the matching candidate");
    Test.assertEqualMessage(1, (NearbyDepartureCoverage.split(
        [candidate[1]] as Array, [provider], 1)[0] as Array).size(),
        "different destination remains visible");
    Test.assertMessage(NearbyDepartureCoverage.observe(provider,
        NearbyDepartureCoverageTestData.data("8", "Airport")),
        "later response adds a new key without revoking the old one");
    Test.assertEqualMessage(0, (NearbyDepartureCoverage.split(
        candidate, [provider], 2)[0] as Array).size(),
        "both candidate keys remain covered after the later response");
    Test.assertEqualMessage(2, (provider[2] as Array).size(),
        "session holds one key per distinct trimmed line and destination");
    Test.assertMessage(NearbyDepartureCoverage.keys(
        NearbyDepartureCoverageTestData.data("  ", "City")) == null,
        "whitespace-only line is unknown");
    Test.assertMessage(NearbyDepartureCoverage.keys(
        NearbyDepartureCoverageTestData.data("8", "\t ")) == null,
        "whitespace-only destination is unknown");
    Test.assertMessage(NearbyDepartureCoverage.keys(
        {"MonitoredStopVisit" => [{"PublishedLineName" => "8",
            "DestinationName" => "City"}]} as Dictionary) == null,
        "missing departure time cannot establish coverage");
    Test.assertMessage(NearbyDepartureCoverage.keys(
        {"MonitoredStopVisit" => [{"PublishedLineName" => "8",
            "DestinationName" => "City", "ExpectedDepartureTime" => "invalid"}]} as Dictionary) == null,
        "invalid departure time cannot establish coverage");
    var caseSensitive = NearbyDepartureCoverageTestData.prepare(
        [[1003, 16l, NearbyDepartureCoverageTestData.data("8", "city"), false]] as Array);
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(caseSensitive,
        [provider], 1).size(), "case is not folded");
    var sameDistance = NearbyDepartureCoverageTestData.prepare(
        [[1004, 1l, NearbyDepartureCoverageTestData.data("8", "City"), false]] as Array);
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(sameDistance,
        [provider], 1).size(), "equal-distance favourite cannot cover");
    var moved = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false] as Array;
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(
        [candidate[0]] as Array, [moved], 1).size(),
        "a provider with unknown keys cannot cover");
    Test.assertMessage(!NearbyRecheckPolicy.eligible(true, true, false, 0,
        false, false, 80, 200), "navigation at exactly 120 seconds cannot recheck");
    Test.assertMessage(NearbyRecheckPolicy.eligible(true, true, false, 0,
        false, false, 79, 200), "navigation after 120 seconds can recheck");
    Test.assertMessage(!NearbyRecheckPolicy.eligible(true, true, true, 0,
        false, false, 79, 200), "one inflight recheck at a time");
    return true;
}

(:test, :nearby)
function testNearbyResponseWiringDefersCachedKeys(logger as Logger) as Boolean {
    var candidate = [1001, 4l, null, false, "Stop", 3,
        {} as Dictionary<String, Boolean>, false, false] as Array;
    var favourite = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Boolean>, false, false] as Array;
    var candidates = [candidate] as Array;
    var favourites = [favourite] as Array;
    var data = NearbyDepartureCoverageTestData.data(" 8 ", " City ");
    NearbyWorkBudget.begin();
    Test.assertMessage(!NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 1001, data, true, false, false),
        "synchronous cache callback defers parsing until timer tick");
    Test.assertEqualMessage(0, NearbyWorkBudget.visits,
        "cached callback in tile/display path parses no departures");
    Test.assertMessage(candidate[8] == false && candidate[2] == null,
        "candidate remains unknown pending cache seed");
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 1001, data, true, false, true),
        "completed live response is observed once");
    Test.assertEqualMessage(1, NearbyWorkBudget.visits, "one visit parsed per response");
    Test.assertMessage(candidate[8] == true, "live response supersedes pending seed");
    Test.assertMessage(!NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, data, true, true, true),
        "stale response with no previous keys cannot establish coverage");
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, data, true, false, true),
        "favourite-only response is wired to its entry");
    Test.assertEqualMessage(2, NearbyWorkBudget.visits,
        "one visit per completed response, no candidate reparse");
    Test.assertEqualMessage(0, (NearbyDepartureCoverage.split(candidates,
        favourites, 1)[0] as Array).size(),
        "closer favourite suppresses the trimmed candidate");
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, data, true, true, true),
        "stale update revokes previously observed favourite keys");
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(candidates,
        favourites, 1).size(), "stale provider cannot keep suppressing candidate");
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, data, true, false, true),
        "valid new provider response restores coverage");
    var expiredResponse = NearbyDepartureCoverageTestData.data("9", "Airport");
    expiredResponse["ValidUntil"] = "2020-11-20T12:00:00Z";
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, expiredResponse, true, false, true),
        "an expired response revokes the favourite's keys like a stale one");
    Test.assertMessage(favourite[2] == null, "an expired response establishes no coverage");
    var undated = NearbyDepartureCoverageTestData.data("8", "City");
    undated.remove("ValidUntil");
    Test.assertMessage(!NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, undated, true, false, true),
        "a response without ValidUntil establishes no coverage");
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, data, true, false, true),
        "an unexpired response is eligible again");
    var oversized = [] as Array;
    for (var i = 0; i <= NearbyDepartureCoverage.MAX_VISITS; i++) {
        oversized.add({"PublishedLineName" => "8", "DestinationName" => "City",
            "ExpectedDepartureTime" => "2030-11-20T12:00:00Z"});
    }
    Test.assertMessage(NearbyDepartureCoverage.observeResponse(candidates,
        favourites, 2001, {"ValidUntil" => "2030-11-20T12:00:00Z",
            "MonitoredStopVisit" => oversized} as Dictionary,
        true, false, true), "oversized live response invalidates favourite coverage");
    Test.assertMessage(favourite[7] == true && favourite[2] == null,
        "overflow leaves favourite unknown for this session");
    Test.assertEqualMessage(1, NearbyDepartureCoverage.select(candidates,
        favourites, 1).size(), "overflow restores formerly suppressed stop");
    return true;
}

(:test, :nearby)
function testNearbyCoverageLapsesWhenTheDepartureHasLeft(logger as Logger) as Boolean {
    var now = Time.now().value();
    var city = NearbyDepartureCoverage.keys(NearbyDepartureCoverageTestData.data("8", "City"))
        as Array;
    var airport = NearbyDepartureCoverage.keys(
        NearbyDepartureCoverageTestData.data("9", "Airport")) as Array;
    var candidate = NearbyDepartureCoverageTestData.prepare(
        [[1002, 4l, NearbyDepartureCoverageTestData.data("8", "City"), false]] as Array);
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Number>, false] as Array;

    var times = {city[0] => now + 120} as Dictionary;
    Test.assertMessage(NearbyDepartureCoverage.mergeKeys(provider, city, times), "key observed");
    Test.assertEqualMessage(0,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "a key whose departure is still ahead covers");

    // The provider later reports only another service. Its earlier departure
    // has now left, so it can no longer hide a stop that still offers it.
    var providerIndex = provider[6] as Dictionary;
    providerIndex[city[0]] = now - 1;
    Test.assertMessage(NearbyDepartureCoverage.mergeKeys(provider, airport,
        {airport[0] => now + 300} as Dictionary), "a new service is observed");
    Test.assertEqualMessage(1, (provider[2] as Array).size(),
        "the departed key is dropped, not accumulated");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "a departed key cannot hide a farther stop with a live departure");

    // Keys that have not left are still accumulated, so a service that drops
    // out of the latest window while its departure is ahead keeps covering.
    Test.assertMessage(NearbyDepartureCoverage.mergeKeys(provider, city,
        {city[0] => now + 60} as Dictionary), "service seen again");
    Test.assertMessage(NearbyDepartureCoverage.mergeKeys(provider, [] as Array, null) == false,
        "an empty set of keys changes nothing");
    Test.assertEqualMessage(2, (provider[2] as Array).size(), "live keys are accumulated");
    Test.assertEqualMessage(0,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "a live accumulated key covers");

    // A candidate whose own departure has left offers nothing to cover.
    var leaving = [1003, 9l, null, false, null, null,
        {} as Dictionary<String, Number>, false] as Array;
    NearbyDepartureCoverage.mergeKeys(leaving, city, {city[0] => now - 5} as Dictionary);
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split([leaving] as Array, [provider], 1)[0] as Array).size(),
        "a candidate with no live key stays visible");
    return true;
}

(:test, :nearby)
function testNearbyDepartedKeysDoNotCountTowardsTheSessionCap(logger as Logger) as Boolean {
    var now = Time.now().value();
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Number>, false] as Array;
    var old = [] as Array;
    var times = {} as Dictionary;
    for (var i = 0; i < NearbyDepartureCoverage.MAX_SESSION_KEYS; i++) {
        old.add("old" + i);
        times["old" + i] = now - 10;
    }
    // Direct set-up: keys that have all left, filling the cap.
    provider[2] = old;
    provider[6] = times;
    Test.assertMessage(NearbyDepartureCoverage.mergeKeys(provider, ["new"] as Array,
        {"new" => now + 60} as Dictionary), "a new key replaces departed ones");
    Test.assertMessage(provider[7] != true, "no overflow from departed keys");
    Test.assertEqualMessage(1, (provider[2] as Array).size(), "only the live key remains");
    return true;
}

(:test, :nearby)
function testNearbyEqualDistanceStopsDoNotCoverEachOther(logger as Logger) as Boolean {
    var shared = NearbyDepartureCoverageTestData.data("8", "City");
    var tied = NearbyDepartureCoverageTestData.prepare(
        [[1001, 4l, shared, false], [1002, 4l, shared, false],
         [1003, 9l, shared, false]] as Array);
    var split = NearbyDepartureCoverage.split(tied, [] as Array, 3);
    var selected = split[0] as Array;
    Test.assertEqualMessage(2, selected.size(), "both equal-distance stops are shown");
    Test.assertEqualMessage(1001, (selected[0] as Array)[0], "stop-code order kept");
    Test.assertEqualMessage(1002, (selected[1] as Array)[0], "tie is not a coverage order");
    Test.assertEqualMessage(1003, ((split[1] as Array)[0] as Array)[0],
        "a strictly farther stop is covered by either");
    return true;
}

(:test, :nearby)
function testNearbyLapsingKeyIsReportedAsAChange(logger as Logger) as Boolean {
    var now = Time.now().value();
    var city = NearbyDepartureCoverage.keys(NearbyDepartureCoverageTestData.data("8", "City"))
        as Array;
    var airport = NearbyDepartureCoverage.keys(
        NearbyDepartureCoverageTestData.data("9", "Airport")) as Array;
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Number>, false] as Array;
    NearbyDepartureCoverage.mergeKeys(provider, [city[0], airport[0]] as Array,
        {city[0] => now + 100, airport[0] => now + 1000} as Dictionary);
    Test.assertMessage(!NearbyDepartureCoverage.mergeKeys(provider, airport,
        {airport[0] => now + 1000} as Dictionary), "nothing lapsed, nothing new");
    var index = provider[6] as Dictionary;
    index[city[0]] = now - 1;
    Test.assertMessage(NearbyDepartureCoverage.mergeKeys(provider, airport,
        {airport[0] => now + 1000} as Dictionary),
        "an Airport-only response after City has left reports the lapse so pages are reselected");
    Test.assertEqualMessage(1, (provider[2] as Array).size(), "only the live key remains");
    return true;
}

(:debug, :nearby)
class LapseFixture {
    // A one-visit response for the given line and destination.
    static function response(validUntil as String?, line as String, destination as String,
                             departure as String) as Dictionary {
        var data = {"MonitoredStopVisit" => [
            {"PublishedLineName" => line, "DestinationName" => destination,
             "ExpectedDepartureTime" => departure}
        ]} as Dictionary;
        if (validUntil != null) {
            data["ValidUntil"] = validUntil;
        }
        return data;
    }

    static function epoch(text as String) as Number {
        return (Utils.parseIsoDate(text) as Time.Moment).value();
    }
}

(:test, :nearby)
function testNearbyKeyLapsesAtValidUntilPlusGrace(logger as Logger) as Boolean {
    var now = Time.now();
    var validUntil = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(30)));
    var far = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(3600)));
    var data = LapseFixture.response(validUntil, "8", "City", far);
    var key = (NearbyDepartureCoverage.keys(data) as Array)[0] as String;
    var times = NearbyDepartureCoverage.lapseTimes(data) as Dictionary;
    Test.assertEqualMessage(LapseFixture.epoch(validUntil) + NearbyDepartureCoverage.LAPSE_GRACE_S,
        times[key], "a far departure is bounded by ValidUntil plus the grace");
    Test.assertEqualMessage(90, NearbyDepartureCoverage.LAPSE_GRACE_S, "the grace is 90 s");

    var soon = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(40)));
    times = NearbyDepartureCoverage.lapseTimes(
        LapseFixture.response(validUntil, "8", "City", soon)) as Dictionary;
    Test.assertEqualMessage(LapseFixture.epoch(soon), times[key],
        "a departure earlier than ValidUntil plus the grace lapses at the departure");
    return true;
}

(:test, :nearby)
function testNearbyLapseFallsBackToTheDepartureWithoutAUsableValidUntil(logger as Logger) as Boolean {
    var far = NearbyDepartureCoverageTestData.utcIso(Time.now().add(new Time.Duration(3600)));
    var expected = LapseFixture.epoch(far);
    var inputs = [null, "soon", "2026-13-40T99:99:99Z", ""] as Array;
    for (var i = 0; i < inputs.size(); i++) {
        var data = LapseFixture.response(inputs[i] as String?, "8", "City", far);
        var key = (NearbyDepartureCoverage.keys(data) as Array)[0] as String;
        var times = NearbyDepartureCoverage.lapseTimes(data) as Dictionary;
        Test.assertEqualMessage(expected, times[key],
            "no usable ValidUntil leaves the departure bound, as before: " + i);
    }
    var numeric = LapseFixture.response(null, "8", "City", far);
    numeric["ValidUntil"] = 12345;
    var key = (NearbyDepartureCoverage.keys(numeric) as Array)[0] as String;
    Test.assertEqualMessage(expected,
        (NearbyDepartureCoverage.lapseTimes(numeric) as Dictionary)[key],
        "a ValidUntil that is not text leaves the departure bound");
    // A ValidUntil at the end of the 32-bit epoch must not wrap when the grace
    // is added: the key must not lapse early or late because of it.
    var edge = LapseFixture.response("2038-01-19T03:14:07Z", "8", "City", far);
    Test.assertEqualMessage(expected,
        (NearbyDepartureCoverage.lapseTimes(edge) as Dictionary)[key],
        "the grace cannot wrap the epoch");
    return true;
}

(:test, :nearby)
function testNearbyReobservedKeyTakesTheLatestLapseTime(logger as Logger) as Boolean {
    var now = Time.now().value();
    var city = NearbyDepartureCoverage.keys(NearbyDepartureCoverageTestData.data("8", "City"))
        as Array;
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Number>, false] as Array;
    NearbyDepartureCoverage.mergeKeys(provider, city, {city[0] => now + 1000} as Dictionary);
    NearbyDepartureCoverage.mergeKeys(provider, city, {city[0] => now + 100} as Dictionary);
    Test.assertEqualMessage(now + 100, (provider[6] as Dictionary)[city[0]],
        "a later response replaces the lapse time, even with an earlier one");
    NearbyDepartureCoverage.mergeKeys(provider, city, {city[0] => now + 500} as Dictionary);
    Test.assertEqualMessage(now + 500, (provider[6] as Dictionary)[city[0]],
        "and re-observation extends it again");
    return true;
}

(:test, :nearby)
function testNearbyAbsentKeyKeepsItsLapseTimeAndNothingFlickers(logger as Logger) as Boolean {
    var now = Time.now();
    var validUntil = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(60)));
    var departure = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(1800)));
    var cityResponse = LapseFixture.response(validUntil, "8", "City", departure);
    var airportResponse = LapseFixture.response(validUntil, "9", "Airport", departure);
    var both = {"ValidUntil" => validUntil, "MonitoredStopVisit" => [
        (cityResponse["MonitoredStopVisit"] as Array)[0],
        (airportResponse["MonitoredStopVisit"] as Array)[0]]} as Dictionary;
    var airportKey = (NearbyDepartureCoverage.keys(airportResponse) as Array)[0] as String;
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Number>, false] as Array;
    Test.assertMessage(NearbyDepartureCoverage.observe(provider, both), "first response");
    var lapse = LapseFixture.epoch(validUntil) + NearbyDepartureCoverage.LAPSE_GRACE_S;
    Test.assertEqualMessage(lapse, (provider[6] as Dictionary)[airportKey], "bounded by the grace");
    // The next normal response omits the Airport service for a moment.
    Test.assertMessage(!NearbyDepartureCoverage.observe(provider, cityResponse),
        "nothing lapsed, so nothing to reselect");
    Test.assertEqualMessage(2, (provider[2] as Array).size(),
        "the Airport key is still held: one response that omits it does not flicker");
    Test.assertEqualMessage(lapse, (provider[6] as Dictionary)[airportKey],
        "and keeps the lapse time of the response that last listed it");
    var candidate = NearbyDepartureCoverageTestData.prepare(
        [[1002, 4l, airportResponse, false]] as Array);
    Test.assertEqualMessage(0,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "so it still covers a farther Airport-only stop");
    // Once its lapse time has passed without being listed again, it stops.
    var index = provider[6] as Dictionary;
    index[airportKey] = now.value() - 1;
    Test.assertMessage(NearbyDepartureCoverage.observe(provider, cityResponse),
        "the lapse is reported for reselection");
    Test.assertEqualMessage(1,
        (NearbyDepartureCoverage.split(candidate, [provider], 1)[0] as Array).size(),
        "and the farther stop is back");
    return true;
}

(:test, :nearby)
function testNearbyLapseTimeDoesNotChangeTheFailSafeCases(logger as Logger) as Boolean {
    var now = Time.now();
    var validUntil = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(60)));
    var departure = NearbyDepartureCoverageTestData.utcIso(now.add(new Time.Duration(1800)));
    var good = LapseFixture.response(validUntil, "8", "City", departure);
    var provider = [2001, 1l, null, true, null, null,
        {} as Dictionary<String, Number>, false, false] as Array;
    NearbyDepartureCoverage.observe(provider, good);
    Test.assertMessage(provider[2] != null, "coverage established");
    Test.assertMessage(NearbyDepartureCoverage.observe(provider, null), "a stale or invalid answer");
    Test.assertMessage(provider[2] == null, "revokes every key, whatever its lapse time");
    NearbyDepartureCoverage.observe(provider, good);
    var errored = {"ErrorCondition" => "No trips on stop.", "ValidUntil" => validUntil,
        "MonitoredStopVisit" => good["MonitoredStopVisit"]} as Dictionary;
    Test.assertMessage(NearbyDepartureCoverage.lapseTimes(errored) == null, "no times from an error");
    Test.assertMessage(NearbyDepartureCoverage.observe(provider, errored), "an error revokes");
    Test.assertMessage(provider[2] == null, "keys cleared");
    var undated = LapseFixture.response(null, "8", "City", departure);
    Test.assertMessage(!NearbyDepartureCoverage.observeResponse([provider] as Array, [] as Array,
        2001, undated, true, false, true), "a live response without ValidUntil still gives no coverage");
    return true;
}
