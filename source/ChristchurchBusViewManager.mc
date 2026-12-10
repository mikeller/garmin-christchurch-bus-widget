import Toybox.Lang;
import Toybox.Application;
import Toybox.WatchUi;
import Toybox.Time;
import Toybox.Timer;
import Toybox.System;

(:nearby)
class ChristchurchBusViewManager {
    private static const DEPARTURE_TIMEOUT_S = 15;
    private var reader as ChristchurchBusDataReader;
    private var behaviourDelegate as WatchUi.BehaviorDelegate;
    private var currentView as WatchUi.View;
    private var currentPageTitle as String = Constants.NO_STOPS_STRING;
    private var currentTitleFromTile as Boolean = false;
    private var currentDistance as String?;
    private var favourites as Array<Dictionary> = [] as Array<Dictionary>;
    private var pages as Array<Dictionary> = [] as Array<Dictionary>;
    private var currentStopIndex as Number = 0;
    private var savedStopId as Number?;
    private var initialPagesBuilt as Boolean = false;
    private var lastRequestAt as Dictionary<Number, Number> = {} as Dictionary<Number, Number>;
    private var updateFailed as Dictionary<Number, Boolean> = {} as Dictionary<Number, Boolean>;
    private var requestsThisCycle as Number = 0;
    private var cycleStartedAt as Number = -1;
    private var started as Boolean = false;
    private var visible as Boolean = true;
    private var nearbyLocation as NearbyLocation?;
    (:nearby) private var tileReader as ChristchurchBusTileReader = new ChristchurchBusTileReader();
    (:nearby) private var nearbyEntries as Array = [] as Array;
    (:nearby) private var favouriteEntries as Array = [] as Array;
    (:nearby) private var departureCandidates as Array = [] as Array;
    (:nearby) private var departureFavourites as Array = [] as Array;
    // Candidate rows of stops that left the shortlist inside one tile session,
    // newest last and bounded, so a stop that returns keeps what was observed.
    (:nearby) private var departureHistory as Array = [] as Array;
    (:nearby) private static const MAX_HISTORY = 8;
    (:nearby) private var seedCursor as Number = 0;
    (:nearby) private var seedPending as Boolean = false;
    (:nearby) private var candidateInFlight as Number?;
    (:nearby) private var candidateAttempted as Dictionary<Number, Boolean> =
        {} as Dictionary<Number, Boolean>;
    (:nearby) private var departureDropped as Dictionary<Number, Boolean> =
        {} as Dictionary<Number, Boolean>;
    (:nearby) private var recheckAt as Dictionary<Number, Number> = {} as Dictionary<Number, Number>;
    (:nearby) private var recheckInFlight as Number?;
    (:nearby) private var recheckCursor as Number = 0;
    (:nearby) private static const RECHECK_ENABLED = true;
    (:nearby) private var fixAt as Number = 0;
    private var dataLat as Number?;
    private var dataLon as Number?;
    private var selectedLat as Number?;
    private var selectedLon as Number?;
    private var selectedAt as Number = -1;
    private var dataFixStale as Boolean = false;
    private var dataPending as Boolean = false;
    (:nearby) private var nearbyStatus as String?;
    (:nearby) private var slotState as Number = NearbyPageOrder.LOCATING;
    (:nearby) private var slotReason as Number = NearbyUnavailableReason.NO_FIX;
    (:nearby) private var slotCode as Number = 0;
    (:nearby) private var tileRetryAt as Number = 0;
    (:nearby) private var tileLat as Number?;
    (:nearby) private var tileLon as Number?;
    (:nearby) private var lastTileRequestAt as Number = -1;
    private var retryTimer as Timer.Timer = new Timer.Timer();
    private var retryIndex as Number = -1;
    private var refreshTimer as Timer.Timer = new Timer.Timer();
    private var delayedRefreshRequested as Boolean = false;
    private var displayRevision as Number = 0;
    private var navigationPending as Boolean = false;
    // True once the pending Select has been written because the view hid
    // before the coalesced navigation ran. Reset by the next Select.
    (:nearby) private var pendingSelectionSaved as Boolean = false;
    // True while the refresh timer is armed to start the departure requests
    // soon after a page rebuild (see requestRefreshSoon()).
    (:nearby) private var refreshSoon as Boolean = false;
    // True while a refresh tick runs. It requests the departures itself, so a
    // rebuild inside it must not arm another tick (see requestRefreshSoon()).
    (:nearby) private var ticking as Boolean = false;
    (:nearby) private static const REFRESH_SOON_MS = 100;
    // A callback may run only so many operations before the system ends the
    // widget (a "Watchdog Tripped Error"; the SDK's device definition gives the
    // Descent Mk1 a watchdog count of 120000).
    // True once the running tick has applied a tile, moved the distances to a
    // new fix, or read and parsed a stored departure record. Each can use a
    // large part of that allowance.
    (:nearby) private var heavyThisTick as Boolean = false;
    // True after such a tick: the next one only requests departures.
    (:nearby) private var requestsOwed as Boolean = false;
    (:debug, :nearby) private var commitFault as Boolean = false;
    (:nearby) private var titleStopId as Number?;
    (:nearby) private var titleRows as Array?;

    (:debug, :nearby)
    function benchSetup(favs as Array<Dictionary>, loc as NearbyLocation) as Void {
        favourites = favs;
        pages = favs;
        nearbyLocation = loc;
        tileLat = -4350000;
        tileLon = 17260000;
        fixAt = Time.now().value();
        started = false;
        initialPagesBuilt = true;
        savedStopId = null;
        reader = new BenchDataReader();
    }

    // Make a location in another tile the pending tile, as a real tile
    // request for that location would.
    (:debug, :nearby)
    function benchSetTile(latE5 as Number, lonE5 as Number) as Void {
        tileLat = latE5;
        tileLon = lonE5;
    }

    (:debug, :nearby)
    function benchNearbyCount() as Number { return nearbyEntries.size(); }

    (:debug, :nearby)
    function benchCandidateCount() as Number { return departureCandidates.size(); }

    (:debug, :nearby)
    function benchSeedCursor() as Number { return seedCursor; }

    (:debug, :nearby)
    function benchDepartureEntryCount() as Number {
        return departureCandidates.size() + departureFavourites.size();
    }

    // Seed the coverage again from the start, as a new tile session does.
    (:debug, :nearby)
    function benchResetSeed() as Void {
        seedCursor = 0;
        seedPending = true;
        for (var i = 0; i < departureCandidates.size(); i++) {
            var candidate = departureCandidates[i] as Array;
            candidate[8] = false;
        }
        for (var i = 0; i < departureFavourites.size(); i++) {
            var favourite = departureFavourites[i] as Array;
            favourite[8] = false;
        }
    }

    (:debug, :nearby)
    function benchCurrentTitle() as String { return currentPageTitle; }

    (:debug, :nearby)
    function benchReader() as BenchDataReader { return reader as BenchDataReader; }

    (:debug, :nearby)
    function benchSelectedStop() as Number? {
        return pages.size() == 0 ? null : pages[currentStopIndex]["stopId"] as Number?;
    }

    (:debug, :nearby)
    function benchPageIds() as Array<Number?> {
        var ids = [] as Array<Number?>;
        for (var i = 0; i < pages.size(); i++) {
            ids.add(pages[i]["stopId"] as Number?);
        }
        return ids;
    }

    (:debug, :nearby)
    function benchPageMetres(id as Number) as Number? {
        for (var i = 0; i < pages.size(); i++) {
            if (pages[i]["stopId"] == id) {
                return pages[i]["metres"] as Number?;
            }
        }
        return null;
    }

    (:debug, :nearby)
    function benchRequestPage(index as Number) as Void {
        requestPage(index, Time.now().value());
    }

    (:debug, :nearby)
    function benchIsDropped(id as Number) as Boolean { return departureDropped[id] == true; }

    (:debug, :nearby)
    function benchCandidateState(id as Number) as Array? {
        for (var i = 0; i < departureCandidates.size(); i++) {
            if ((departureCandidates[i] as Array)[0] == id) {
                return departureCandidates[i] as Array;
            }
        }
        return null;
    }

    (:debug, :nearby)
    function benchSetRecheckAge(id as Number, seconds as Number) as Void {
        recheckAt[id] = Time.now().value() - seconds;
    }

    (:debug, :nearby)
    function benchStartNewRequestCycle() as Void {
        requestsThisCycle = 0;
        cycleStartedAt = Time.now().value();
    }

    (:debug, :nearby)
    function benchHideCurrentView() as Void { viewHidden(currentView); }

    (:debug, :nearby)
    function benchReserve(candidate as Number?, recheck as Number?) as Void {
        candidateInFlight = candidate;
        recheckInFlight = recheck;
    }

    (:debug, :nearby)
    function benchReservations() as Array<Number?> {
        return [candidateInFlight, recheckInFlight] as Array<Number?>;
    }

    (:debug, :nearby)
    function benchRefreshDistances(rows as Array, lat as Number, lon as Number) as Void {
        refreshDistances(rows, lat, lon);
    }

    (:debug, :nearby)
    function benchFavouriteState(id as Number) as Array? {
        for (var i = 0; i < departureFavourites.size(); i++) {
            if ((departureFavourites[i] as Array)[0] == id) {
                return departureFavourites[i] as Array;
            }
        }
        return null;
    }

    (:debug, :nearby)
    function benchView() as WatchUi.View { return currentView; }

    (:debug, :nearby)
    function benchIsVisible() as Boolean { return visible; }

    (:debug, :nearby)
    function benchSetStarted() as Void { started = true; }

    function initialize(stops as Array<Dictionary>?) {
        if (stops != null) {
            favourites = stops;
        }
        for (var i = 0; i < favourites.size(); i++) { NearbyWorkCount.iteration();
            pages.add(favourites[i]);
        }
        savedStopId = ChristchurchBusDataCache.getLastFavouriteForWidget(favourites);
        reader = new ChristchurchBusDataReader();
        // Nearby Select queues its own refresh; no second callback is needed.
        // Avoid resolving an otherwise unused method symbol during startup.
        behaviourDelegate = new ChristchurchBusBehaviorDelegate(null, method(:nextStop));
        currentView = new BaseChristchurchBusView(currentPageTitle, false, null, null);
        if (ChristchurchBusAppProperties.nearbyEnabled()) {
            setNearbyStatus(WatchUi.loadResource(Rez.Strings.Locating) as String);
            nearbyLocation = new NearbyLocation();
            // Load the stored/getInfo fix before the first nearby page build.
            (nearbyLocation as NearbyLocation).start(method(:onNearbyLocation));
            initializeNearbyPages();
        } else {
            // There is no rebuild when nearby is off, and rebuildPages() is
            // the only code that applies the remembered favourite, so apply
            // it here. Index 0 stays the fallback when it is no longer valid.
            if (savedStopId != null) {
                currentStopIndex = NearbyPageOrder.preserve(
                    {"stopId" => savedStopId} as Dictionary, pages, 0);
            }
            savedStopId = null;
            // Log the single-page decision too, so debug runs can distinguish
            // a disabled setting.
            logPageDecision();
        }
        if (pages.size() > 0 && !ChristchurchBusAppProperties.nearbyEnabled()) {
            displayBusesForCurrentStop();
        } else if (!ChristchurchBusAppProperties.nearbyEnabled()) {
            showDisabledState();
        }
        started = true;
    }

    (:nearby)
    private function initializeNearbyPages() as Void {
        ChristchurchBusDataCache.discardInvalidNearbyResult();
        rebuildPages();
    }

    (:noNearby)
    private function initializeNearbyPages() as Void {}

    function getInitialView() as [ Views ] or [ Views, InputDelegates ] {
        return [currentView, behaviourDelegate] as [Views, InputDelegates];
    }

    function stop() as Void {
        visible = false;
        retryTimer.stop();
        refreshTimer.stop();
        clearRefreshSoon();
        requestsOwed = false;
        if (nearbyLocation != null) {
            (nearbyLocation as NearbyLocation).stop();
            nearbyLocation = null;
        }
    }

    function viewHidden(view as WatchUi.View) as Void {
        // Page switches replace currentView before the previous page hides.
        // Only hiding the current page means that the widget left the screen.
        if (view == currentView) {
            visible = false;
            refreshTimer.stop();
            retryTimer.stop();
            delayedRefreshRequested = false;
            clearRefreshSoon();
            requestsOwed = false;
            retryIndex = -1;
        }
        if (view == currentView) {
            commitPendingSelection();
        }
        if (view == currentView && nearbyLocation != null) {
            traceLifecycle("hide");
            (nearbyLocation as NearbyLocation).stop();
        }
    }

    // Select only advances the index and leaves the Storage write to the 100 ms
    // refresh timer, which hiding the view cancels. If the view hides while a
    // Select is still pending, write that one remembered favourite now, so a
    // quick Select then Back does not restore the previous favourite on the
    // next launch. This is the only Storage access on the dismissal path: it
    // happens at most once per Select, does nothing when no Select is pending
    // (the usual case), reads no Position or Storage, and never throws.
    // navigationPending stays set: showing the view again still rebuilds the
    // page for the new index. A nearby-only page leaves the saved favourite
    // alone, as the navigation does.
    (:nearby)
    private function commitPendingSelection() as Void {
        if (!navigationPending || pendingSelectionSaved || pages.size() == 0 ||
            currentStopIndex >= pages.size()) {
            return;
        }
        pendingSelectionSaved = true;
        try {
            injectCommitFault();
            ChristchurchBusDataCache.rememberFavouritePage(pages[currentStopIndex], favourites);
        } catch (e) {
            Utils.log("Unable to save the selected favourite.");
        }
    }

    // Lets a test prove that a failing write is contained.
    (:debug, :nearby)
    private function injectCommitFault() as Void {
        if (commitFault) {
            throw new Lang.Exception();
        }
    }

    (:release, :nearby)
    private function injectCommitFault() as Void {}

    (:debug, :nearby)
    function benchFailNextCommit() as Void { commitFault = true; }

    function viewShown(view as WatchUi.View) as Void {
        if (view == currentView && !visible) {
            visible = true;
            requestDelayedRefresh();
        }
        if (view == currentView && nearbyLocation != null &&
            (nearbyLocation as NearbyLocation).getState() == NearbyLocation.IDLE) {
            traceLifecycle("show");
            (nearbyLocation as NearbyLocation).start(method(:onNearbyLocation));
        }
    }

    private function switchView() as Void {
        if (started && visible) {
            WatchUi.switchToView(currentView, behaviourDelegate, WatchUi.SLIDE_IMMEDIATE);
        }
    }

    private function showEmptyState(title as String, hint as String?) as Void {
        if (pages.size() == 0) {
            currentView = newEmptyState(title, hint);
            switchView();
        } else {
            Utils.log(title + (hint == null ? "" : ": " + hint));
            displayBusesForCurrentStop();
        }
    }

    (:nearby)
    private function newEmptyState(title as String, hint as String?) as WatchUi.View {
        return new NearbyStatusView(title, hint);
    }

    (:noNearby)
    private function newEmptyState(title as String, hint as String?) as WatchUi.View {
        // Excluded devices keep their original No stops! page and layout.
        return new BaseChristchurchBusView(title, false, hint, null);
    }

    (:nearby)
    private function showDisabledState() as Void {
        showEmptyState(Constants.NO_STOPS_STRING,
            WatchUi.loadResource(Rez.Strings.ConfigureStopsHint) as String);
    }

    (:nearby)
    private function setNearbyStatus(status as String?) as Void {
        nearbyStatus = status;
    }

    (:noNearby)
    private function setNearbyStatus(status as String?) as Void {}

    (:noNearby)
    private function showDisabledState() as Void {
        showEmptyState(Constants.NO_STOPS_STRING, null);
    }

    function nextStop() as Void {
        if (pages.size() == 0) {
            return;
        }
        var oldIndex = currentStopIndex;
        currentStopIndex = nextPageIndex(currentStopIndex, pages.size());
        logSelectDecision(oldIndex, currentStopIndex, pages.size());
        // Avoid Storage reads, network callbacks and view construction inside
        // the input callback. Coalesce rapid Select presses on the existing
        // refresh timer; do not start another timer on older watches.
        navigationPending = true;
        pendingSelectionSaved = false;
        refreshTimer.stop();
        delayedRefreshRequested = false;
        refreshTimer.start(method(:onDelayedRefresh), 100, false);
        delayedRefreshRequested = true;
    }

    (:nearby)
    private function recheckAfterSelect(before as Dictionary, after as Dictionary) as Void {
        if (!RECHECK_ENABLED || after["nearby"] != true ||
            recheckInFlight != null || departureCandidates.size() == 0) {
            return;
        }
        var now = Time.now().value();
        if (cycleStartedAt < 0 || now < cycleStartedAt ||
            now - cycleStartedAt >= Constants.REFRESH_DELAY_S) {
            cycleStartedAt = now;
            requestsThisCycle = 0;
        }
        if (requestsThisCycle >= 8) {
            return;
        }
        for (var offset = 0; offset < departureCandidates.size(); offset++) { NearbyWorkCount.iteration();
            var index = (recheckCursor + offset) % departureCandidates.size();
            var row = departureCandidates[index] as Array;
            var id = row[0] as Number;
            if (departureDropped[id] != true) {
                continue;
            }
            var visible = false;
            for (var j = 0; j < nearbyEntries.size(); j++) { NearbyWorkCount.iteration();
                if ((nearbyEntries[j] as Array)[0] == id) {
                    visible = true;
                    break;
                }
            }
            var at = recheckAt[id] as Number?;
            if (!NearbyRecheckPolicy.eligible(true, RECHECK_ENABLED,
                recheckInFlight != null, requestsThisCycle, visible,
                reader.isRunning(id), at, now)) {
                continue;
            }
            recheckInFlight = id;
            if (reader.recheckBusData(id, id, method(:onBusDataReady))) {
                requestsThisCycle++;
                recheckAt[id] = now;
                recheckCursor = (index + 1) % departureCandidates.size();
            } else {
                recheckInFlight = null;
            }
            return;
        }
    }

    (:noNearby)
    private function recheckAfterSelect(before as Dictionary, after as Dictionary) as Void {}

    (:nearby)
    private function nextPageIndex(index as Number, count as Number) as Number {
        return NearbyPageOrder.nextIndex(index, count);
    }

    (:noNearby)
    private function nextPageIndex(index as Number, count as Number) as Number {
        return (index + 1) % count;
    }

    (:nearby, :debug)
    private function logSelectDecision(oldIndex as Number, newIndex as Number,
                                       count as Number) as Void {
        System.println("Nearby select: old=" + oldIndex + ", new=" + newIndex +
            ", pages=" + count);
    }

    (:nearby, :release)
    private function logSelectDecision(oldIndex as Number, newIndex as Number,
                                       count as Number) as Void {}

    (:noNearby)
    private function logSelectDecision(oldIndex as Number, newIndex as Number,
                                       count as Number) as Void {}

    (:nearby, :debug)
    private function logPageDecision() as Void {
        System.println("Nearby pages: favourites=" + favourites.size() +
            ", enabled=" + ChristchurchBusAppProperties.nearbyEnabled() +
            ", count=" + ChristchurchBusAppProperties.nearbyStopsToShow() +
            ", slot=" + slotState + ", pages=" + pages.size() +
            ", index=" + currentStopIndex);
    }

    (:nearby, :release)
    private function logPageDecision() as Void {}

    (:noNearby)
    private function logPageDecision() as Void {}

    function manualRefresh() as Void {
        navigationPending = false;
        traceWorkStart();
        var before = displayRevision;
        refreshNearby(true);
        // A synchronous cached-tile callback already rebuilt and displayed
        // this page. Do not repeat Storage/title reads and departure scheduling.
        if (displayRevision == before) {
            displayBusesForCurrentStop();
        }
        traceWorkEnd();
    }

    (:debug)
    private function traceLifecycle(event as String) as Void {
        System.println("Nearby lifecycle: " + event + " ms=" + System.getTimer());
    }

    (:release)
    private function traceLifecycle(event as String) as Void {}

    (:nearby)
    private function traceWorkStart() as Void { NearbyWorkBudget.begin(); }
    (:noNearby)
    private function traceWorkStart() as Void {}
    (:nearby)
    private function traceWorkEnd() as Void { NearbyWorkBudget.report(); }
    (:noNearby)
    private function traceWorkEnd() as Void {}
    (:nearby)
    private function traceDisplayBuild() as Void { NearbyWorkCount.display(); }
    (:noNearby)
    private function traceDisplayBuild() as Void {}
    (:nearby)
    private function traceDepartureRead() as Void { NearbyWorkCount.read(); }
    (:noNearby)
    private function traceDepartureRead() as Void {}

    (:noNearby)
    private function refreshNearby(force as Boolean) as Void {}

    (:nearby)
    private function refreshNearby(force as Boolean) as Void {
        if (nearbyLocation == null) {
            return;
        }
        (nearbyLocation as NearbyLocation).refresh();
        var coords = (nearbyLocation as NearbyLocation).getCoordinates();
        if (coords == null) {
            return;
        }
        var lat = coords[0];
        var lon = coords[1];
        var tile = NearbyStopMaths.tileId(lat, lon);
        var oldTile = tileLat == null || tileLon == null ? null :
            NearbyStopMaths.tileId(tileLat as Number, tileLon as Number);
        var sameTile = oldTile != null && tile[0] == (oldTile as Array)[0] &&
            tile[1] == (oldTile as Array)[1];
        if (tileReader.isPending()) {
            dataPending = true;
            if (pages.size() > 0) {
                showThenRefreshSoon();
            }
            requestDelayedRefresh();
            return;
        }
        if (sameTile && fixAt != 0) {
            // Read the validated tile once per accepted
            // fix, not onUpdate, to refresh distances without a network call.
            var cached = tileReader.readCache(tile[0].toString() + "," +
                tile[1].toString(), false);
            if (cached != null) {
                var rows = (cached as Dictionary)["s"] as Array;
                if (force || NearbyRefreshPolicy.shouldRefresh(lat, lon, selectedLat,
                    selectedLon, selectedAt, Time.now().value())) {
                    onTile(ChristchurchBusTileReader.READY,
                        cached as Dictionary, false);
                } else if (NearbyRefreshPolicy.shouldUpdateDistances(lat, lon,
                    (nearbyLocation as NearbyLocation).getFixTime(), dataLat, dataLon,
                    fixAt, dataPending)) {
                    refreshDistances(rows, lat, lon);
                }
                return;
            }
        }
        dataPending = fixAt != 0;
        if (pages.size() > 0 && dataPending) {
            showThenRefreshSoon();
        }
        if (!force && Time.now().value() < tileRetryAt) {
            return;
        }
        tileLat = lat;
        tileLon = lon;
        if (tileReader.getTile(tile[0], tile[1], method(:onTile))) {
            lastTileRequestAt = Time.now().value();
        } else {
            requestDelayedRefresh();
        }
    }

    // Update existing distances from the same validated tile. Selection is
    // unchanged until the movement/time policy requests a full nearest split.
    private function refreshDistances(rows as Array, lat as Number, lon as Number) as Void {
        heavyThisTick = true;
        dataPending = false;
        for (var i = 0; i < pages.size(); i++) { NearbyWorkCount.iteration();
            var page = pages[i];
            if (page["metres"] == null) {
                continue;
            }
            var id = page["stopId"] as Number?;
            var metres = NearbyStopMaths.metresForCode(rows, id as Number, lat, lon);
            if (metres == null) {
                dataPending = true; // Retained stop is outside this tile.
            } else {
                page["metres"] = metres;
            }
        }
        // Every list that a later page rebuild reads must move together, or a
        // coverage-driven rebuild would present an old distance against the
        // new fix time. Ranking (the squared distance) is deliberately left
        // alone so a distance-only update cannot reorder pages.
        var wanted = {} as Dictionary<Number, Boolean>;
        collectCodes(wanted, nearbyEntries);
        collectCodes(wanted, favouriteEntries);
        collectCodes(wanted, departureCandidates);
        var metresByCode = {} as Dictionary<Number, Number>;
        for (var j = 0; j < rows.size(); j++) { NearbyWorkCount.iteration();
            var row = rows[j] as Array;
            var code = row[NearbyStopMaths.STOP_CODE] as Number;
            if (wanted.hasKey(code)) {
                metresByCode[code] = NearbyStopMaths.approxMetres(
                    row[NearbyStopMaths.STOP_LAT_E5] as Number,
                    row[NearbyStopMaths.STOP_LON_E5] as Number, lat, lon);
            }
        }
        applyMetres(nearbyEntries, NearbyStopMaths.ENTRY_METRES, metresByCode);
        applyMetres(favouriteEntries, NearbyStopMaths.ENTRY_METRES, metresByCode);
        applyMetres(departureCandidates, 5, metresByCode);
        dataLat = lat;
        dataLon = lon;
        fixAt = (nearbyLocation as NearbyLocation).getFixTime();
        dataFixStale = (nearbyLocation as NearbyLocation).isStale();
        if (pages.size() > 0) {
            showThenRefreshSoon();
        }
    }

    // Entries of all three lists keep the stop code at index 0.
    (:nearby)
    private function collectCodes(wanted as Dictionary<Number, Boolean>, entries as Array) as Void {
        for (var n = 0; n < entries.size(); n++) { NearbyWorkCount.iteration();
            wanted[(entries[n] as Array)[0] as Number] = true;
        }
    }

    (:nearby)
    private function applyMetres(entries as Array, metresIndex as Number,
                                 metresByCode as Dictionary<Number, Number>) as Void {
        for (var n = 0; n < entries.size(); n++) { NearbyWorkCount.iteration();
            var entry = entries[n] as Array;
            if (metresByCode.hasKey(entry[0] as Number)) {
                entry[metresIndex] = metresByCode[entry[0] as Number];
            }
        }
    }

    (:nearby)
    function onNearbyLocation() as Void {
        if (started && !visible) {
            return;
        }
        if (nearbyLocation != null && (nearbyLocation as NearbyLocation).getState() == NearbyLocation.FIX) {
            if (slotState == NearbyPageOrder.LOCATING ||
                slotState == NearbyPageOrder.UNAVAILABLE ||
                slotState == NearbyPageOrder.EMPTY) {
                slotState = NearbyPageOrder.WAITING_TILE;
                rebuildPages();
            }
            if (!started) {
                // initialize() reaches this through NearbyLocation.start()
                // when a stored fix is applied. Leave the tile to the first
                // timer tick: a cached tile would otherwise be applied, and
                // its departures read, at the bottom of that call chain.
                requestRefreshSoon();
                return;
            }
            refreshNearby(fixAt == 0);
            if (started) {
                // The current view reads fix age while drawing. A fix within
                // the same 100 m area need not recreate any pages or rows.
                WatchUi.requestUpdate();
            }
        } else {
            clearNearby();
            slotState = NearbyPageOrder.UNAVAILABLE;
            slotReason = (nearbyLocation as NearbyLocation).getFailureReason();
            setNearbyStatus(WatchUi.loadResource(Rez.Strings.NearbyUnavailable) as String);
            rebuildPages();
        }
    }

    (:noNearby)
    function onNearbyLocation() as Void {}

    (:nearby)
    private function clearNearby() as Void {
        nearbyEntries = [];
        favouriteEntries = [];
        departureCandidates = [];
        departureFavourites = [];
        departureHistory = [];
        seedCursor = 0;
        seedPending = false;
        titleStopId = null;
        titleRows = null;
        candidateInFlight = null;
        candidateAttempted = {} as Dictionary<Number, Boolean>;
        departureDropped = {} as Dictionary<Number, Boolean>;
        recheckAt = {} as Dictionary<Number, Number>;
        recheckInFlight = null;
        recheckCursor = 0;
        fixAt = 0;
        dataLat = null;
        dataLon = null;
        selectedLat = null;
        selectedLon = null;
        selectedAt = -1;
        dataPending = false;
    }

    (:nearby)
    function onTile(result as Number, context as Dictionary?, stale as Boolean) as Void {
        if (started && !visible) {
            return;
        }
        NearbyWorkBudget.beginIfIdle();
        NearbyWorkCount.tile();
        var stops = context == null ? null : context["s"] as Array;
        if (nearbyLocation == null || (nearbyLocation as NearbyLocation).getState() != NearbyLocation.FIX) {
            return;
        }
        var latest = (nearbyLocation as NearbyLocation).getCoordinates();
        var latestTile = latest == null ? null : NearbyStopMaths.tileId(latest[0], latest[1]);
        var pendingTile = tileLat == null || tileLon == null ? null :
            NearbyStopMaths.tileId(tileLat as Number, tileLon as Number);
        if (latest == null || pendingTile == null ||
            (latestTile as Array)[0] != (pendingTile as Array)[0] ||
            (latestTile as Array)[1] != (pendingTile as Array)[1]) {
            dataPending = true;
            if (pages.size() > 0) {
                showThenRefreshSoon();
            }
            requestDelayedRefresh();
            return;
        }
        if (result != ChristchurchBusTileReader.READY || stops == null) {
            tileLat = null;
            tileLon = null;
            clearNearby();
            if (result == ChristchurchBusTileReader.NO_STOPS) {
                slotState = NearbyPageOrder.EMPTY;
                slotCode = tileReader.getFailureCode();
            } else {
                slotState = NearbyPageOrder.UNAVAILABLE;
                slotCode = tileReader.getFailureCode();
                slotReason = NearbyUnavailableReason.forTile(slotCode);
            }
            tileRetryAt = Time.now().value() + 30;
            rebuildPages();
            requestDelayedRefresh();
            return;
        }
        if (stops.size() == 0) {
            clearNearby();
            slotState = NearbyPageOrder.EMPTY;
            slotCode = 0;
            rebuildPages();
            return;
        }
        var codes = [] as Array<Number>;
        var favouriteCodes = {} as Dictionary<Number, Boolean>;
        for (var i = 0; i < favourites.size(); i++) { NearbyWorkCount.iteration();
            var code = favourites[i]["stopId"] as Number;
            codes.add(code);
            favouriteCodes[code] = true;
        }
        var count = ChristchurchBusAppProperties.nearbyStopsToShow();
        heavyThisTick = true;
        var split = NearbyStopMaths.nearestSplit(stops, latest[0], latest[1], codes, count + 3);
        var previousCandidates = departureCandidates;
        var previousFavourites = departureFavourites;
        var sameSessionTile = false;
        if (dataLat != null && dataLon != null) {
            var oldTileId = NearbyStopMaths.tileId(dataLat as Number, dataLon as Number);
            sameSessionTile = oldTileId[0] == (latestTile as Array)[0] &&
                oldTileId[1] == (latestTile as Array)[1];
        }
        var keepHistory = NearbyRefreshPolicy.keepDepartureHistory(sameSessionTile,
            selectedLat, selectedLon);
        var moved = selectedLat != null && selectedLon != null &&
            NearbyStopMaths.movedMoreThan(latest[0], latest[1],
                selectedLat as Number, selectedLon as Number,
                NearbyRefreshPolicy.MOVING_METRES);
        if (!keepHistory) {
            recheckAt = {} as Dictionary<Number, Number>;
            candidateAttempted = {} as Dictionary<Number, Boolean>;
            departureHistory = [];
        }
        titleStopId = null;
        titleRows = null;
        departureCandidates = [];
        var nearbyCandidates = split[0] as Array;
        for (var i = 0; i < nearbyCandidates.size(); i++) { NearbyWorkCount.iteration();
            var candidate = nearbyCandidates[i] as Array;
            var id = candidate[NearbyStopMaths.ENTRY_CODE] as Number;
            for (var j = 0; j < stops.size(); j++) { NearbyWorkCount.iteration();
                var row = stops[j] as Array;
                if (row[NearbyStopMaths.STOP_CODE] == id) {
                    var prior = keepHistory ? previousDepartureEntry(previousCandidates, id) : null;
                    if (prior == null && keepHistory) {
                        prior = previousDepartureEntry(departureHistory, id);
                    }
                    var candidateEntry = [id, NearbyStopMaths.distanceSquared(
                        row[NearbyStopMaths.STOP_LAT_E5] as Number,
                        row[NearbyStopMaths.STOP_LON_E5] as Number, latest[0], latest[1]),
                        prior == null ? null : (prior as Array)[2], false,
                        candidate[NearbyStopMaths.ENTRY_NAME],
                        candidate[NearbyStopMaths.ENTRY_METRES],
                        prior == null ? {} as Dictionary<String, Boolean> : (prior as Array)[6],
                        prior == null ? false : (prior as Array)[7],
                        moved || (prior != null && (prior as Array)[8] == true)] as Array;
                    departureCandidates.add(candidateEntry);
                    break;
                }
            }
        }
        if (keepHistory) {
            rememberDeparted(previousCandidates);
        }
        departureFavourites = [];
        for (var i = 0; i < stops.size(); i++) { NearbyWorkCount.iteration();
            var row = stops[i] as Array;
            var id = row[NearbyStopMaths.STOP_CODE] as Number;
            if (favouriteCodes.hasKey(id)) {
                var prior = keepHistory ? previousDepartureEntry(previousFavourites, id) : null;
                var favouriteEntry = [id, NearbyStopMaths.distanceSquared(
                    row[NearbyStopMaths.STOP_LAT_E5] as Number,
                    row[NearbyStopMaths.STOP_LON_E5] as Number, latest[0], latest[1]),
                    prior == null ? null : (prior as Array)[2], true, null, null,
                    prior == null ? {} as Dictionary<String, Boolean> : (prior as Array)[6],
                    prior == null ? false : (prior as Array)[7],
                    moved || (prior != null && (prior as Array)[8] == true)] as Array;
                departureFavourites.add(favouriteEntry);
            }
        }
        seedCursor = 0;
        seedPending = !moved && (departureCandidates.size() + departureFavourites.size() > 0);
        selectDeparturePages(count);
        slotState = nearbyEntries.size() == 0 ? NearbyPageOrder.EMPTY : NearbyPageOrder.READY;
        slotCode = 0;
        tileRetryAt = 0;
        setNearbyStatus(null);
        favouriteEntries = stale ? [] as Array : split[1] as Array;
        fixAt = (nearbyLocation as NearbyLocation).getFixTime();
        dataLat = latest[0];
        dataLon = latest[1];
        selectedLat = latest[0];
        selectedLon = latest[1];
        selectedAt = Time.now().value();
        dataFixStale = (nearbyLocation as NearbyLocation).isStale();
        dataPending = false;
        if (pages.size() > currentStopIndex &&
            pages[currentStopIndex]["nearby"] == true) {
            var selectedPage = pages[currentStopIndex];
            var stillNearby = false;
            for (var n = 0; n < nearbyEntries.size(); n++) { NearbyWorkCount.iteration();
                if ((nearbyEntries[n] as Array)[NearbyStopMaths.ENTRY_CODE] ==
                    selectedPage["stopId"]) {
                    stillNearby = true;
                    break;
                }
            }
            if (!stillNearby) {
                var retainedMetres = NearbyStopMaths.metresForCode(stops,
                    selectedPage["stopId"] as Number, latest[0], latest[1]);
                if (retainedMetres == null) {
                    dataPending = true; // Old stop is absent from the new tile.
                } else {
                    selectedPage["metres"] = retainedMetres;
                }
            }
        }
        var saved = [] as Array;
        for (var i = 0; i < nearbyEntries.size(); i++) { NearbyWorkCount.iteration();
            var entry = nearbyEntries[i] as Array;
            saved.add([entry[0], NearbyPageNames.displayName(entry, nearbyEntries), entry[2]]);
        }
        ChristchurchBusDataCache.setNearbyStops(saved, fixAt);
        rebuildPages();
        if (seedPending && !refreshSoon) {
            // Reuse the manager's refresh timer, rather than adding a fourth
            // active timer on devices that only allow three. A timer already
            // armed by the rebuild runs sooner and then continues the seeding.
            refreshTimer.stop();
            delayedRefreshRequested = false;
            requestDelayedRefresh();
        }
        NearbyWorkBudget.report();
    }

    (:nearby)
    private function seedOneDeparture() as Void {
        var count = departureCandidates.size() + departureFavourites.size();
        while (seedCursor < count) {
            var entry = seedCursor < departureCandidates.size() ?
                departureCandidates[seedCursor] as Array :
                departureFavourites[seedCursor - departureCandidates.size()] as Array;
            seedCursor++;
            if (entry[8] == true) {
                continue;
            }
            entry[8] = true;
            var id = entry[0] as Number;
            NearbyWorkCount.read();
            var cached = ChristchurchBusDataCache.tryGetCachedData(id, false);
            heavyThisTick = heavyThisTick || cached != null;
            NearbyDepartureCoverage.observe(entry, cached);
            if (cached != null && entry[3] == false && recheckAt[id] == null) {
                recheckAt[id] = Time.now().value();
            }
            break; // At most one Storage read and one 32-visit parse per tick.
        }
        seedPending = seedCursor < count;
    }

    // Keep the rows of stops that have just left the shortlist, drop those
    // that are back in it, and bound the total, oldest first.
    (:nearby)
    private function rememberDeparted(previous as Array) as Void {
        var kept = [] as Array;
        for (var h = 0; h < departureHistory.size(); h++) { NearbyWorkCount.iteration();
            var old = departureHistory[h] as Array;
            if (previousDepartureEntry(departureCandidates, old[0] as Number) == null) {
                kept.add(old);
            }
        }
        for (var p = 0; p < previous.size(); p++) { NearbyWorkCount.iteration();
            var row = previous[p] as Array;
            if (previousDepartureEntry(departureCandidates, row[0] as Number) == null &&
                previousDepartureEntry(kept, row[0] as Number) == null) {
                kept.add(row);
            }
        }
        while (kept.size() > MAX_HISTORY) {
            kept = kept.slice(1, null) as Array;
        }
        departureHistory = kept;
    }

    (:nearby)
    private function previousDepartureEntry(entries as Array, id as Number) as Array? {
        for (var i = 0; i < entries.size(); i++) { NearbyWorkCount.iteration();
            var row = entries[i] as Array;
            if (row[0] == id) {
                return row;
            }
        }
        return null;
    }

    (:nearby)
    private function selectDeparturePages(count as Number) as Void {
        var split = NearbyDepartureCoverage.split(departureCandidates, departureFavourites, count);
        var selected = split[0] as Array;
        var dropped = split[1] as Array;
        var droppedCodes = {} as Dictionary<Number, Boolean>;
        for (var j = 0; j < dropped.size(); j++) { NearbyWorkCount.iteration();
            droppedCodes[(dropped[j] as Array)[0] as Number] = true;
        }
        departureDropped = droppedCodes;
        var entries = [] as Array;
        for (var i = 0; i < selected.size(); i++) { NearbyWorkCount.iteration();
            var row = selected[i] as Array;
            entries.add([row[0], row[4], row[5]]);
        }
        nearbyEntries = entries;
    }

    (:nearby)
    private function updateDepartureSelection(data as Dictionary<String, String or Array>?,
                                              handle as Number, completed as Boolean,
                                              stale as Boolean) as Void {
        if (completed && !stale && reader.isRunning(handle)) {
            recheckAt[handle] = Time.now().value();
        }
        if (completed && recheckInFlight == handle) {
            recheckInFlight = null;
        }
        if (completed && candidateInFlight == handle) {
            candidateInFlight = null;
        }
        // A stop that has left the shortlist keeps its observed keys in the
        // history. A completed response for it, including a failure that
        // invalidates the keys, must reach that row too, or the stop would
        // come back with its old keys and be skipped by the cache seed.
        NearbyDepartureCoverage.observeResponse(departureHistory, [] as Array,
            handle, data, completed, stale, reader.isRunning(handle));
        if (!NearbyDepartureCoverage.observeResponse(departureCandidates,
            departureFavourites, handle, data, completed, stale,
            reader.isRunning(handle))) {
            return;
        }
        var previous = nearbyEntries;
        selectDeparturePages(ChristchurchBusAppProperties.nearbyStopsToShow());
        if (!sameNearbyCodes(previous, nearbyEntries)) {
            slotState = nearbyEntries.size() == 0 ? NearbyPageOrder.EMPTY : NearbyPageOrder.READY;
            rebuildPages();
        }
    }

    (:nearby)
    private function sameNearbyCodes(before as Array, after as Array) as Boolean {
        if (before.size() != after.size()) {
            return false;
        }
        for (var i = 0; i < before.size(); i++) {
            if ((before[i] as Array)[0] != (after[i] as Array)[0]) {
                return false;
            }
        }
        return true;
    }

    (:noNearby)
    private function updateDepartureSelection(data as Dictionary<String, String or Array>?,
                                              handle as Number, completed as Boolean,
                                              stale as Boolean) as Void {}

    (:nearby)
    private function rebuildPages() as Void {
        NearbyWorkCount.rebuild();
        var oldIndex = currentStopIndex;
        var oldPage = initialPagesBuilt && pages.size() > oldIndex ? pages[oldIndex] : null;
        // The persisted favourite is used exactly once at startup, never to
        // choose the current page after a live location or tile update.
        var selected = savedStopId;
        savedStopId = null;
        var codes = [] as Array<Number>;
        for (var i = 0; i < favourites.size(); i++) { NearbyWorkCount.iteration();
            codes.add(favourites[i]["stopId"] as Number);
        }
        var before = ChristchurchBusAppProperties.favouritesBeforeNearby();
        var ordered = NearbyPageOrder.build(codes, nearbyEntries, favouriteEntries, before, slotState);
        var newPages = [] as Array<Dictionary>;
        for (var i = 0; i < ordered.size(); i++) { NearbyWorkCount.iteration();
            var row = ordered[i] as Array;
            var code = row[NearbyStopMaths.PAGE_CODE] as Number?;
            if (code == null) {
                newPages.add({"nearbySlot" => true});
                continue;
            }
            if (row[NearbyStopMaths.PAGE_IS_FAVOURITE] as Boolean) {
                for (var j = 0; j < favourites.size(); j++) { NearbyWorkCount.iteration();
                    if (favourites[j]["stopId"] == code) {
                        newPages.add({"stopId" => code, "displayName" => favourites[j]["displayName"],
                            "metres" => row[NearbyStopMaths.PAGE_METRES]});
                        break;
                    }
                }
            } else {
                var entry = null;
                for (var j = 0; j < nearbyEntries.size(); j++) { NearbyWorkCount.iteration();
                    if ((nearbyEntries[j] as Array)[0] == code) {
                        entry = nearbyEntries[j] as Array;
                        break;
                    }
                }
                newPages.add({"stopId" => code,
                    "displayName" => NearbyPageNames.displayName(entry as Array, nearbyEntries),
                    "metres" => row[NearbyStopMaths.PAGE_METRES], "nearby" => true});
            }
        }
        var fallback = NearbyPageOrder.initialIndex(ordered, favourites.size(), before);
        if (!initialPagesBuilt && selected != null) {
            // Startup only: locate the favourite before accepting live fixes.
            oldPage = {"stopId" => selected};
        }
        var chosenIndex = NearbyPageOrder.preserve(oldPage, newPages, fallback);
        pages = newPages;
        currentStopIndex = chosenIndex;
        initialPagesBuilt = true;
        logPageChange(oldPage, oldIndex, pages.size() > 0 ? pages[currentStopIndex] : null,
            currentStopIndex);
        logPageDecision();
        if (pages.size() > 0) {
            showThenRefreshSoon();
        } else if (slotState == NearbyPageOrder.WAITING_TILE) {
            currentView = new NearbyStatusView(
                WatchUi.loadResource(Rez.Strings.LoadingNearbyStops) as String, null);
            switchView();
        }
    }

    (:debug)
    private function logPageChange(before as Dictionary?, beforeIndex as Number,
                                   after as Dictionary?, afterIndex as Number) as Void {
        System.println("Nearby list change: from=" +
            (before == null ? "none" : before["nearbySlot"] == true ? "slot" :
                before["stopId"]) + "@" + beforeIndex + " to=" +
            (after == null ? "none" : after["nearbySlot"] == true ? "slot" :
                after["stopId"]) + "@" + afterIndex);
    }

    (:release)
    private function logPageChange(before as Dictionary?, beforeIndex as Number,
                                   after as Dictionary?, afterIndex as Number) as Void {}

    function displayBusesForCurrentStop() as Void {
        if (showCurrentStop()) {
            refreshBusStopCache(currentStopIndex);
        }
    }

    // Shows the current page and any cached departures for it. Returns true
    // when a departure page is shown, whose departures should then be
    // refreshed; a status page and an empty page list need no request.
    private function showCurrentStop() as Boolean {
        traceDisplayBuild();
        if (pages.size() == 0) {
            return false;
        }
        displayRevision++;
        var stop = pages[currentStopIndex];
        if (isSlot(stop)) {
            showSlot();
            return false;
        }
        var id = stop["stopId"] as Number;
        var name = stop["displayName"] as String?;
        var cachedRows = isNearbyStop(stop) ? null : cachedTitleRows(id);
        currentTitleFromTile = !isNearbyStop(stop) && cachedRows != null &&
            !NearbyPageNames.hasConfiguredName(name);
        currentPageTitle = isNearbyStop(stop) ? name as String :
            NearbyPageNames.favouriteTitle(name, id, cachedRows,
                WatchUi.loadResource(Rez.Strings.StopCodeFallback) as String);
        currentDistance = distanceForStop(stop);
        var view = new BaseChristchurchBusView(currentPageTitle, updateFailed[id] == true, codeSubtitle(stop),
            pageDistanceSuffix(stop));
        view.setStaleNearbyPosition(stalePosition());
        view.setFixSource(nearbyLocation);
        if (currentDistance != null) {
            view.setDistanceFix(fixAt, dataFixStale || dataPending);
        }
        if (isFavourite(id)) {
            view.setFavouritePage();
        }
        if (isNearbyPage(stop) || currentTitleFromTile) {
            view.setNearbyPage();
        }
        currentView = view;
        switchView();
        // Display a validated cache entry immediately, including an expired
        // entry marked stale, before any network slot or cycle budget is used.
        traceDepartureRead();
        var fresh = ChristchurchBusDataCache.tryGetCachedData(id, false);
        var cached = fresh;
        if (cached == null) {
            traceDepartureRead();
            cached = ChristchurchBusDataCache.tryGetCachedData(id, true);
        }
        // An expired record is only a preview of what the refresh will
        // replace, so show it only if it still has a departure to draw. Left
        // alone, the empty page above is the loading state; showing the record
        // would claim that there are no more buses before the refresh answers.
        if (cached != null && (fresh != null || ChristchurchBusView.hasDrawnDeparture(
                cached["MonitoredStopVisit"] as Array?, Time.now()))) {
            onBusDataReady(cached, id, false, fresh == null);
        }
        return true;
    }

    (:nearby)
    private function cachedTitleRows(id as Number) as Array? {
        if (titleStopId != id) {
            titleRows = tileReader.cachedRowsFor(id);
            titleStopId = id;
        }
        return titleRows;
    }

    (:noNearby)
    private function cachedTitleRows(id as Number) as Array? {
        return null;
    }

    (:nearby)
    private function stalePosition() as Boolean {
        return ChristchurchBusAppProperties.nearbyEnabled() && nearbyLocation != null &&
            (nearbyLocation as NearbyLocation).isStale();
    }

    (:noNearby)
    private function stalePosition() as Boolean {
        return false;
    }

    (:nearby)
    private function isNearbyStop(stop as Dictionary) as Boolean {
        return stop["nearby"] == true;
    }

    (:noNearby)
    private function isNearbyStop(stop as Dictionary) as Boolean {
        return false;
    }

    (:nearby)
    private function isSlot(stop as Dictionary) as Boolean {
        return stop["nearbySlot"] == true;
    }

    (:noNearby)
    private function isSlot(stop as Dictionary) as Boolean {
        return false;
    }

    (:nearby)
    private function showSlot() as Void {
        var title = slotState == NearbyPageOrder.LOCATING ? Rez.Strings.Locating :
            slotState == NearbyPageOrder.WAITING_TILE ? Rez.Strings.LoadingNearbyStops :
            slotState == NearbyPageOrder.EMPTY ? Rez.Strings.NoStopsNearby : Rez.Strings.NearbyUnavailable;
        var hint = slotState == NearbyPageOrder.UNAVAILABLE ?
            NearbyUnavailableReason.hint(slotReason) :
            slotState == NearbyPageOrder.LOCATING ?
                WatchUi.loadResource(Rez.Strings.NearbyWaitingHint) as String :
            slotState == NearbyPageOrder.EMPTY && slotCode == -400 ?
                NearbyUnavailableReason.hint(NearbyUnavailableReason.OUTSIDE_COVERAGE) : null;
        var status = new NearbyStatusView(WatchUi.loadResource(title) as String, hint);
        status.setStaleNearbyPosition(stalePosition());
        status.setFixSource(nearbyLocation);
        currentView = status;
        switchView();
    }

    (:noNearby)
    private function showSlot() as Void {}

    (:noNearby)
    private function distanceForStop(stop as Dictionary) as String? {
        return null;
    }

    (:noNearby)
    private function codeSubtitle(stop as Dictionary) as String? {
        return null;
    }

    (:noNearby)
    private function pageDistanceSuffix(stop as Dictionary) as String? {
        return null;
    }

    (:nearby)
    private function pageDistanceSuffix(stop as Dictionary) as String? {
        return isNearbyPage(stop) ? currentDistance : null;
    }

    (:noNearby)
    private function isNearbyPage(stop as Dictionary) as Boolean {
        return false;
    }

    (:nearby)
    private function isNearbyPage(stop as Dictionary) as Boolean {
        return stop["nearby"] == true || (stop["metres"] != null && currentDistance != null);
    }

    (:nearby)
    private function codeSubtitle(stop as Dictionary) as String? {
        return null;
    }

    (:nearby)
    private function distanceForStop(stop as Dictionary) as String? {
        var metres = stop["metres"] as Number?;
        if (metres == null || fixAt == 0 || nearbyLocation == null ||
            (nearbyLocation as NearbyLocation).getState() != NearbyLocation.FIX) {
            return null;
        }
        NearbyWorkCount.displayDistance();
        return NearbyPageNames.distance(metres as Number);
    }

    private function refreshBusStopCache(startIndex as Number) as Void {
        if (pages.size() == 0) {
            return;
        }
        var now = Time.now().value();
        if (cycleStartedAt < 0 || now < cycleStartedAt ||
            now - cycleStartedAt >= Constants.REFRESH_DELAY_S) {
            cycleStartedAt = now;
            requestsThisCycle = 0;
        }
        var entries = [] as Array;
        var inFlight = [] as Array<Number>;
        for (var i = 0; i < pages.size(); i++) { NearbyWorkCount.iteration();
            var id = pages[i]["stopId"] as Number?;
            entries.add([id, isFavourite(id), id == null ? 0 :
                (lastRequestAt[id] as Number?) == null ? 0 : lastRequestAt[id] as Number]);
            if (id != null && reader.isRunning(id as Number)) {
                inFlight.add(id as Number);
            }
        }
        var visible = pages[startIndex]["stopId"] as Number?;
        if (visible != null) {
            traceDepartureRead();
        }
        var stale = visible != null &&
            ChristchurchBusDataCache.tryGetCachedData(visible as Number, false) == null;
        var selected = NearbyDepartureSchedule.choose(entries, startIndex,
            8 - requestsThisCycle, inFlight, stale);
        for (var j = 0; j < selected.size(); j++) { NearbyWorkCount.iteration();
            requestPage(selected[j], now);
        }
        requestUnobservedCandidate(now);
        Utils.log("Departure requests this cycle: " + requestsThisCycle);
        requestDelayedRefresh();
    }

    (:nearby)
    private function requestUnobservedCandidate(now as Number) as Void {
        if (requestsThisCycle >= 8 || candidateInFlight != null) {
            return;
        }
        for (var i = 0; i < departureCandidates.size(); i++) { NearbyWorkCount.iteration();
            var row = departureCandidates[i] as Array;
            var id = row[0] as Number;
            var onPage = false;
            for (var j = 0; j < pages.size(); j++) { NearbyWorkCount.iteration();
                if (pages[j]["stopId"] == id) {
                    onPage = true;
                    break;
                }
            }
            if (!NearbyCandidatePolicy.shouldRequest(row[2] as Array?, row[7] == true,
                candidateAttempted[id] == true, onPage, reader.isRunning(id),
                candidateInFlight != null, requestsThisCycle)) {
                continue;
            }
            // An unseen stop beyond the displayed n needs one initial
            // response to establish its keys. This is NOT a recheck of a
            // coverage-dropped stop and uses the existing cycle/HTTP slots.
            candidateAttempted[id] = true;
            candidateInFlight = id;
            if (reader.getBusData(id, id, method(:onBusDataReady))) {
                requestsThisCycle++;
                lastRequestAt[id] = now;
            } else {
                candidateInFlight = null;
                candidateAttempted.remove(id);
            }
            return;
        }
    }

    (:noNearby)
    private function requestUnobservedCandidate(now as Number) as Void {}

    private function isFavourite(id as Number?) as Boolean {
        if (id != null) {
            for (var i = 0; i < favourites.size(); i++) { NearbyWorkCount.iteration();
                if (favourites[i]["stopId"] == id) {
                    return true;
                }
            }
        }
        return false;
    }

    private function requestPage(index as Number, now as Number) as Void {
        // The indexes were chosen from the page list as it was. A callback
        // that a request delivers at once can rebuild the list into a shorter
        // one before the next index is used.
        if (requestsThisCycle >= 8 || index < 0 || index >= pages.size()) {
            return;
        }
        var id = pages[index]["stopId"] as Number?;
        if (id == null) {
            return;
        }
        if (reader.getBusData(id as Number, id as Number, method(:onBusDataReady))) {
            requestsThisCycle++;
            lastRequestAt[id as Number] = now;
        } else if (retryIndex == -1) {
            retryIndex = index;
            retryTimer.start(method(:onRetryRequest), 1000, false);
        }
    }

    function onRetryRequest() as Void {
        var index = retryIndex;
        retryIndex = -1;
        if (index >= 0 && index < pages.size()) {
            refreshBusStopCache(index);
        }
    }

    function onBusDataReady(data as Dictionary<String, String or Array>?, handle as Number,
                             requestIsCompleted as Boolean, dataIsStale as Boolean) as Void {
        // A terminal answer ends the request even when the page is hidden:
        // the in-flight reservations are released here, because the early
        // return below skips updateDepartureSelection(), and a widget that is
        // shown again without stop() would otherwise never start another
        // extra-candidate or recheck request.
        if (requestIsCompleted) {
            if (candidateInFlight == handle) {
                candidateInFlight = null;
            }
            if (recheckInFlight == handle) {
                recheckInFlight = null;
            }
        }
        // A late HTTP callback must not replace a page after Back has hidden
        // the widget. The platform owns dismissal of its base widget view.
        if (started && !visible) {
            return;
        }
        updateDepartureSelection(data, handle, requestIsCompleted, dataIsStale);
        updateFailed[handle] = NearbyDepartureState.failed(updateFailed[handle] == true,
            requestIsCompleted, dataIsStale, false);
        // Select moves currentStopIndex at once, but the title and distance
        // are rebuilt only when the coalesced navigation runs. Until then a
        // response for the new stop must not be drawn under the old stop's
        // title and distance; the navigation redraws the page from the cache.
        if (pages.size() > 0 && handle == pages[currentStopIndex]["stopId"] &&
            !navigationPending) {
            var stop = pages[currentStopIndex];
            var subtitle = codeSubtitle(stop);
            var suffix = pageDistanceSuffix(stop);
            if (data == null) {
                var base = new BaseChristchurchBusView(currentPageTitle,
                    updateFailed[handle] == true, subtitle, suffix);
                base.setStaleNearbyPosition(stalePosition());
                base.setFixSource(nearbyLocation);
                if (currentDistance != null) {
                    base.setDistanceFix(fixAt, dataFixStale || dataPending);
                }
                if (isFavourite(handle)) {
                    base.setFavouritePage();
                }
                if (isNearbyPage(stop) || currentTitleFromTile) {
                    base.setNearbyPage();
                }
                currentView = base;
            } else {
                var departures = new ChristchurchBusView(data as Dictionary<String, String or Array>,
                    currentPageTitle, updateFailed[handle] == true, subtitle, suffix);
                // A stale record is cached, not current: it is drawn only as
                // departures (see ChristchurchBusView.emptyText()).
                departures.setCachedOnly(dataIsStale);
                departures.setStaleNearbyPosition(stalePosition());
                departures.setFixSource(nearbyLocation);
                if (currentDistance != null) {
                    departures.setDistanceFix(fixAt, dataFixStale || dataPending);
                }
                if (isFavourite(handle)) {
                    departures.setFavouritePage();
                }
                if (isNearbyPage(stop) || currentTitleFromTile) {
                    departures.setNearbyPage();
                }
                currentView = departures;
            }
            switchView();
        }
        if (requestIsCompleted) {
            requestDelayedRefresh();
        }
    }

    // Show the current page now and start its departure requests from the
    // refresh timer. This is for the callers that run from a location, tile or
    // response callback, see requestRefreshSoon().
    (:nearby)
    private function showThenRefreshSoon() as Void {
        if (showCurrentStop()) {
            requestRefreshSoon();
        }
    }

    // A page rebuild can run at the bottom of a long synchronous chain, for
    // example at startup (initialize, start, notify, onNearbyLocation,
    // refreshNearby, getTile, deliver, onTile). Requesting departures from
    // there added the request, cache read, validation and date parse calls to
    // that chain, which overflowed the stack on the Descent Mk1 (and in its
    // simulator) when the stop already had a stored departure record. Arm the
    // refresh timer instead, so that the requests start from a shallow timer
    // callback, as the periodic refresh does. A tick that is already running
    // requests the departures itself.
    (:nearby)
    private function requestRefreshSoon() as Void {
        if (ticking) {
            return;
        }
        refreshTimer.stop();
        refreshSoon = true;
        delayedRefreshRequested = true;
        refreshTimer.start(method(:onDelayedRefresh), REFRESH_SOON_MS, false);
    }

    (:nearby)
    private function clearRefreshSoon() as Void {
        refreshSoon = false;
        ticking = false;
    }

    private function requestDelayedRefresh() as Void {
        if (!delayedRefreshRequested) {
            delayedRefreshRequested = true;
            var visible = pages.size() > 0 ? pages[currentStopIndex]["stopId"] as Number? : null;
            var delay = seedPending ? 1000 :
                visible != null && reader.isRunning(visible as Number) ?
                5000 : Constants.REFRESH_DELAY_S * 1000;
            refreshTimer.start(method(:onDelayedRefresh), delay, false);
        }
    }

    function onDelayedRefresh() as Void {
        if (started && !visible) {
            return;
        }
        delayedRefreshRequested = false;
        clearRefreshSoon();
        traceLifecycle("refresh");
        if (navigationPending) {
            navigationPending = false;
            if (pages.size() > 0) {
                ChristchurchBusDataCache.rememberFavouritePage(
                    pages[currentStopIndex], favourites);
                displayBusesForCurrentStop();
                recheckAfterSelect(pages[currentStopIndex], pages[currentStopIndex]);
            }
            requestDelayedRefresh();
            return;
        }
        ticking = true;
        heavyThisTick = false;
        if (pages.size() > 0) {
            var id = pages[currentStopIndex]["stopId"] as Number?;
            if (id != null && reader.isRunning(id as Number)) {
                var sent = lastRequestAt[id as Number] as Number?;
                if (sent != null && Time.now().value() >= sent as Number &&
                    Time.now().value() - (sent as Number) >= DEPARTURE_TIMEOUT_S &&
                    updateFailed[id as Number] != true) {
                    updateFailed[id as Number] = true;
                    traceDepartureRead();
                    onBusDataReady(ChristchurchBusDataCache.tryGetCachedData(id as Number, true),
                        id as Number, false, true);
                }
            }
        }
        runTickWork();
        ticking = false;
    }

    // Applying a tile, moving the distances to a new fix, parsing a stored
    // record for the coverage seed and scheduling the departure requests (a
    // stored record read, validated and date parsed for each page) each use a
    // large part of what one callback may run, and together they used all of it
    // with twenty pages. Run at most one of the first three in a tick, and not
    // with the requests: after one of them the requests start from a tick of
    // their own a moment later, which seeds nothing.
    (:nearby)
    private function runTickWork() as Void {
        if (requestsOwed) {
            requestsOwed = false;
            refreshBusStopCache(currentStopIndex);
            return;
        }
        refreshNearby(false);
        if (!heavyThisTick) {
            seedDepartureOnTick();
        }
        if (heavyThisTick && pages.size() > 0) {
            requestsOwed = true;
            // Not ticking: this arms the timer, as a page rebuild does.
            ticking = false;
            requestRefreshSoon();
            return;
        }
        refreshBusStopCache(currentStopIndex);
    }

    (:nearby)
    private function seedDepartureOnTick() as Void {
        // Select on every tick, not only while seeding: coverage can lapse
        // with the passage of time alone, with no response to trigger it. It
        // is a split over at most eight candidates and reads no Storage.
        if (departureCandidates.size() == 0) {
            return;
        }
        var previous = nearbyEntries;
        if (seedPending) {
            seedOneDeparture();
        }
        selectDeparturePages(ChristchurchBusAppProperties.nearbyStopsToShow());
        if (!sameNearbyCodes(previous, nearbyEntries)) {
            slotState = nearbyEntries.size() == 0 ? NearbyPageOrder.EMPTY : NearbyPageOrder.READY;
            rebuildPages();
        }
    }

    (:noNearby)
    private function seedDepartureOnTick() as Void {}
}
