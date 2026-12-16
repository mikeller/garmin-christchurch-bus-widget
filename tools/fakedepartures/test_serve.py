"""Offline generator and HTTP contract tests."""

from datetime import datetime, timedelta, timezone
from http.server import ThreadingHTTPServer
import json
from pathlib import Path
import tempfile
import threading
import unittest
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import serve


NOW = datetime(2026, 11, 16, 23, 59, tzinfo=timezone.utc)


class GeneratorTests(unittest.TestCase):
    def delivery(self, scenario="normal"):
        body = serve.response(scenario, "90000", NOW)[2]
        return json.loads(body)["Siri"]["ServiceDelivery"]["StopMonitoringDelivery"][0]

    def test_required_fields_and_relative_times(self):
        delivery = self.delivery()
        self.assertEqual(delivery["ValidUntil"], serve.iso(NOW + timedelta(minutes=2)))
        visits = delivery["MonitoredStopVisit"]
        self.assertEqual(len(visits), 5)
        for index, visit in enumerate(visits):
            journey = visit["MonitoredVehicleJourney"]
            self.assertIsInstance(journey["PublishedLineName"], str)
            self.assertIsInstance(journey["DestinationName"], str)
            call = journey["MonitoredCall"]
            self.assertIsInstance(call["StopPointName"], str)
            self.assertIsInstance(call["VehicleAtStop"], bool)
            self.assertEqual(call["ExpectedDepartureTime"],
                             serve.iso(NOW + timedelta(minutes=3 + index * 4)))
        self.assertIn("Rāpaki", visits[2]["MonitoredVehicleJourney"]["DestinationName"])

    def test_busy_and_medium_sizes(self):
        for scenario, count, target in (("busy", 32, 43000), ("medium", 12, 16000)):
            body = serve.response(scenario, "90010", NOW)[2]
            self.assertEqual(len(json.loads(body)["Siri"]["ServiceDelivery"]
                                 ["StopMonitoringDelivery"][0]["MonitoredStopVisit"]), count)
            self.assertLessEqual(abs(len(body) - target), target * .10)

    def test_empty_body_and_error_shape(self):
        status, mime, body = serve.response("empty", "90020", NOW)
        self.assertEqual(status, 200)
        self.assertEqual(len(body), 324)
        self.assertEqual(json.loads(body)["Siri"]["ServiceDelivery"]
                         ["StopMonitoringDelivery"][0]["ErrorCondition"]
                         ["OtherError"]["ErrorText"], "No trips on stop.")

    def test_http_and_invalid_body_scenarios(self):
        for scenario, status in (("http401", 401), ("http403", 403),
                                 ("http429", 429), ("http500", 500),
                                 ("http503", 503)):
            self.assertEqual(serve.response(scenario, "90000", NOW)[0], status)
        for scenario in ("nonjson", "truncated"):
            with self.assertRaises(json.JSONDecodeError):
                json.loads(serve.response(scenario, "90000", NOW)[2])

    def test_empty_tile_has_generation_date(self):
        self.assertEqual(json.loads(serve.empty_tile(NOW)),
                         {"v": 1, "g": "2026-11-16", "s": []})

    def test_binds_to_loopback_by_default(self):
        self.assertEqual(serve.build_parser().parse_args([]).host, "127.0.0.1")

    def test_malformed_fields(self):
        journeys = [v["MonitoredVehicleJourney"] for v in
                    self.delivery("malformed")["MonitoredStopVisit"]]
        self.assertNotIn("DestinationName", journeys[0])
        self.assertNotIn("PublishedLineName", journeys[1])
        self.assertNotIn("ExpectedDepartureTime", journeys[2]["MonitoredCall"])

    def test_stop_rules(self):
        self.assertEqual(serve.scenario_for("90103"), "coverage")
        self.assertEqual(serve.scenario_for("90010"), "busy")
        self.assertEqual(serve.scenario_for("90042"), "http429")
        self.assertEqual(serve.scenario_for("90000"), "normal")
        self.assertEqual(serve.scenario_for("90010", "empty"), "empty")

    def test_multiple_stop_coverage(self):
        def keys(code):
            body = serve.response("coverage", code, NOW)[2]
            visits = json.loads(body)["Siri"]["ServiceDelivery"][
                "StopMonitoringDelivery"][0]["MonitoredStopVisit"]
            return {(v["MonitoredVehicleJourney"]["PublishedLineName"],
                     v["MonitoredVehicleJourney"]["DestinationName"]) for v in visits}

        near = keys("90100")
        self.assertEqual(near, keys("90101"))
        self.assertFalse(keys("90102") <= near, "opposite direction")
        self.assertFalse(keys("90103") <= near, "short turn")
        self.assertFalse(keys("90104") <= near, "new line among shared departures")


# A minimal tile in the shape tools/stoptiles generates, which the widget's
# ChristchurchBusTileReader.validTile() accepts: version 1, a YYYY-MM-DD
# generation date and rows of [code 1000-99999, latE5, lonE5, name].
TILE = '{"v":1,"g":"2026-11-12","s":[[2107,-4353100,17263700,"Synthetic Stop One"]]}'


def assert_reader_tile(test, body):
    """Check the fields validTile() requires, so a served tile is consumable."""
    tile = json.loads(body)
    test.assertEqual(tile["v"], 1)
    test.assertRegex(tile["g"], r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
    test.assertIsInstance(tile["s"], list)
    previous = 0
    for code, lat, lon, name in tile["s"]:
        test.assertTrue(1000 <= code <= 99999 and code > previous)
        previous = code
        test.assertIsInstance(lat, int)
        test.assertIsInstance(lon, int)
        test.assertIsInstance(name, str)


class HttpTests(unittest.TestCase):
    def setUp(self):
        self.tiles = tempfile.TemporaryDirectory()
        root = Path(self.tiles.name)
        (root / "t" / "100").mkdir(parents=True)
        (root / "t" / "100" / "200.json").write_text(TILE)
        # Generated Christchurch tiles have a negative latitude index.
        (root / "t" / "-4354").mkdir(parents=True)
        (root / "t" / "-4354" / "17263.json").write_text(TILE)
        (root / "meta.json").write_text('{"v":1}')
        self.server = ThreadingHTTPServer(("127.0.0.1", 0),
                                          serve.make_handler(tiles_dir=root, delay=0))
        self.thread = threading.Thread(target=self.server.serve_forever)
        self.thread.start()
        self.base = "http://127.0.0.1:%d" % self.server.server_port

    def tearDown(self):
        self.server.shutdown()
        self.thread.join()
        self.server.server_close()
        self.tiles.cleanup()

    def fetch(self, path):
        req = Request(self.base + path, headers={"Ocp-Apim-Subscription-Key": "must-not-log"})
        try:
            with urlopen(req) as reply:
                return reply.status, reply.read()
        except HTTPError as error:
            with error:
                return error.code, error.read()

    def test_real_path_and_alias(self):
        for path in ("/rti/siri/v1/sm?stopcode=90000", "/sm?stopcode=90000"):
            status, body = self.fetch(path)
            self.assertEqual(status, 200)
            self.assertEqual(len(json.loads(body)["Siri"]["ServiceDelivery"]
                                  ["StopMonitoringDelivery"][0]["MonitoredStopVisit"]), 5)

    def test_multiple_stops_and_failure_shapes(self):
        for code in ("90100", "90101", "90102", "90103", "90104"):
            self.assertEqual(self.fetch("/sm?stopcode=" + code)[0], 200)
        for code in ("90020", "90070", "90080"):
            self.assertEqual(self.fetch("/sm?stopcode=" + code)[0], 200)
        self.assertEqual(self.fetch("/sm?stopcode=90061")[0], 200)

    def test_override_and_errors(self):
        self.assertEqual(len(self.fetch("/sm?stopcode=90000&scenario=empty")[1]), 324)
        self.assertEqual(self.fetch("/sm?stopcode=90031")[0], 401)
        self.assertEqual(self.fetch("/sm?stopcode=90042")[0], 429)
        self.assertEqual(self.fetch("/sm?stopcode=90000&scenario=bad")[0], 400)
        # Coverage data exists only for 90100-90104: other stops get a
        # controlled 400, not a dropped connection.
        self.assertEqual(self.fetch("/sm?stopcode=90000&scenario=coverage")[0], 400)
        self.assertEqual(self.fetch("/sm?stopcode=90102&scenario=coverage")[0], 200)
        self.assertEqual(self.fetch("/sm")[0], 400)

    def test_tile_static_and_failures(self):
        for path in ("/meta.json", "/t/100/200.json"):
            self.assertEqual(self.fetch(path)[0], 200)
        assert_reader_tile(self, self.fetch("/t/100/200.json")[1])
        self.assertEqual(self.fetch("/t/-4354/17263.json")[0], 200)
        assert_reader_tile(self, self.fetch("/t/-4354/17263.json")[1])
        self.assertEqual(self.fetch("/t/-4354/17264.json")[0], 404)
        for path in ("/t/../meta.json", "/t/-/1.json", "/t/1/--2.json", "/t/1/2.json/x",
                     "/t/%2e%2e/meta.json"):
            self.assertEqual(self.fetch(path)[0], 404, path)
        empty = self.fetch("/t/100/200.json?scenario=empty")[1]
        self.assertEqual(json.loads(empty)["s"], [])
        assert_reader_tile(self, empty)
        self.assertEqual(self.fetch("/t/100/201.json")[0], 404)
        self.assertEqual(self.fetch("/t/100/200.json?scenario=http500")[0], 500)
        with self.assertRaises(json.JSONDecodeError):
            json.loads(self.fetch("/t/100/200.json?scenario=malformed")[1])
        self.assertEqual(self.fetch("/t/100/200.json?scenario=slow")[0], 200)
        # A missing tile stays 404 whichever scenario is selected.
        for scenario in ("empty", "malformed", "http500", "slow"):
            self.assertEqual(self.fetch("/t/100/201.json?scenario=" + scenario)[0], 404, scenario)
            self.assertEqual(self.fetch("/t/-9/9.json?scenario=" + scenario)[0], 404, scenario)

    def test_forced_scenario_keeps_missing_tiles_404(self):
        server = ThreadingHTTPServer(
            ("127.0.0.1", 0),
            serve.make_handler(default_scenario="http500", tiles_dir=Path(self.tiles.name), delay=0))
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            base = "http://127.0.0.1:%d" % server.server_port
            for path, code in (("/t/100/200.json", 500), ("/t/100/201.json", 404)):
                try:
                    urlopen(base + path)
                    self.fail("expected an HTTP error")
                except HTTPError as error:
                    with error:
                        self.assertEqual(error.code, code, path)
        finally:
            server.shutdown()
            thread.join()
            server.server_close()

    def test_forced_coverage_scenario_rejects_other_stops(self):
        server = ThreadingHTTPServer(
            ("127.0.0.1", 0), serve.make_handler(default_scenario="coverage", delay=0))
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            base = "http://127.0.0.1:%d" % server.server_port
            with urlopen(base + "/sm?stopcode=90104") as reply:
                self.assertEqual(reply.status, 200)
            with self.assertRaises(HTTPError) as caught:
                urlopen(base + "/sm?stopcode=90000")
            with caught.exception:
                self.assertEqual(caught.exception.code, 400)
        finally:
            server.shutdown()
            thread.join()
            server.server_close()

    def test_unlisted_path(self):
        self.assertEqual(self.fetch("/secret")[0], 404)


if __name__ == "__main__":
    unittest.main()
