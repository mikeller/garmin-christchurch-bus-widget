# Offline departure fixtures

This is a development-only, standard-library Python 3 server. It avoids
language and library features newer than Python 3.8, but has been run only on a
newer Python 3. It makes no outbound requests, needs no API key and
does not read app secrets. Its request log prints only the HTTP method, URL
**path** and status, never headers or query parameters. It ignores the
subscription-key header the widget sends. It serves plain HTTP only. Do not
expose it to the internet. Real watches require HTTPS.

Use it to provoke the widget's error, size and slow-response paths and its
back-off on demand, and to get repeatable departure data for screenshots,
without calling the real service.

## Before you point a build at it

The widget sends its packaged `Ocp-Apim-Subscription-Key` header to whichever
`customUrl` is set, exactly as it does to the real service. The server ignores
the header and never logs it, but that does not stop a build that contains a
real key from putting the key on the wire to this server. Use a build with an
empty key (`bash tools/monkeyc-tests/bootstrap.sh --provision-empty-secrets`
creates the empty local file). The loopback default keeps the request on the
local host; a non-loopback `--host` extends it to the network path.

Use a separate, disposable simulator profile, because fixture data outlives
the server:

- Departures are cached by stop code only, so a fixture response stays in the
  cache after you switch `customUrl` back to the real service. It can be shown
  as fresh until it expires, or as stale if a live request fails.
- A fixture response with visits can fill in the saved display name of a stop
  that has none. A later live response does not replace it, and clearing the
  departure cache does not undo it. Reset the name, or restore the original
  settings.

Switching `customUrl` back, or stopping the server, does not clear either.
Reopen the widget after changing the URL, and reset the simulator profile or
its storage and settings.

## Run with the Connect IQ simulator

```sh
python3 tools/fakedepartures/serve.py --list-scenarios
python3 tools/fakedepartures/serve.py
# In another terminal, inspect a fixture:
curl 'http://127.0.0.1:8765/rti/siri/v1/sm?stopcode=90000'
```

The server listens on `127.0.0.1:8765` by default, so only processes on the
same host can reach it. Run the Connect IQ simulator directly on that host (as
`tools/monkeyc-tests/README.md` describes) and use `http://127.0.0.1:8765/`.
Choose a different bind address or port with `--host` and `--port`. A client in
a container or another machine cannot reach the loopback default. If you must
serve one, bind a specific address that only that client can reach, for example
the host's address on a private interface, and note that anyone who can reach
that address can query the server. Such setups are not tested or supported
here.

In the simulator's properties editor, set **Custom Server URL** (`customUrl`)
to **`http://127.0.0.1:8765/`**, with the final slash. The app appends the
literal `rti/siri/v1/sm` to this base, then passes `stopcode` as a separate
request parameter. Thus the actual request is
`GET /rti/siri/v1/sm?stopcode=90000`, not `/sm?stopcode=90000`.
The server accepts `/sm` too for manual testing. Do not put `?scenario=...`
in `customUrl`: concatenation would put `rti/siri/v1/sm` inside the query
instead of the URL path. To force a scenario for *all* stop codes, restart the
server with `--scenario busy`; query overrides work for manual curl requests
(`?stopcode=90000&scenario=busy`).

On Linux, if the simulator settings do not persist, the known workaround is
to pass a settings file to `monkeydo`:

```sh
monkeydo <prg> <device> -a "<build>-settings.json:GARMIN/Settings/<PRG-BASENAME-UPPERCASE>-settings.json"
```

Replace the placeholders with your `.prg` path, simulator device, local settings
JSON path and uppercased `.prg` basename. Configure `customUrl` and the desired
stop codes in that simulator settings file via the properties editor.

The server speaks plain HTTP on the address above. Whether the simulator, or a
device, accepts a plain `http://` URL for `customUrl` depends on its own
settings, and that is not verified here: check the simulator documentation and
settings for your SDK version.

| Stop code | Scenario |
| --- | --- |
| 90100-90104 | Observed departure coverage across stops: the same services, opposite direction, short turn, and one new service among shared ones. Other stop codes get HTTP 400 when `coverage` is forced with `--scenario` or `?scenario=` |
| 90000-90009 (and other unlisted codes) | Normal, five visits, short and long destinations, `Rāpaki` and parentheses |
| 90010 | Busy, 32 visits, approximately 43 KB |
| 90011 | Medium, 12 visits, approximately 16 KB |
| 90020 | Empty, 324-byte JSON body with `OtherError.ErrorText = "No trips on stop."` |
| 90031, 90033 | HTTP 401, HTTP 403 |
| 90042 | HTTP 429 |
| 90050, 90053 | HTTP 500, HTTP 503 |
| 90060, 90061 | HTTP 200 non-JSON, truncated JSON |
| 90070 | Slow normal response, `--delay` seconds (default 5) |
| 90080 | Malformed visits missing destination, route and departure time |

Fixture times are regenerated on every request, with departures beginning
three minutes from now and four-minute intervals thereafter. `ValidUntil` is
two minutes from now. All timestamps are UTC ISO 8601 with a `Z` suffix.
The larger responses contain ancillary synthetic SIRI journey data, not a
byte-for-byte capture of the real API. The empty body is padded with legal JSON
whitespace to 324 bytes; the exact real response's ancillary fields are not
claimed to be reproduced. A cached response may hide a newly selected
scenario until `ValidUntil` expires or the app's cache is cleared.

## Optional nearby-stop tiles

With `--tiles-dir /path/to/generated/tiles`, the same server serves files
from that directory at `/t/<ty>/<tx>.json` and `/meta.json`. Set
`customTilesUrl` to `http://127.0.0.1:8765` for a nearby-feature build:
that reader appends `/t/<ty>/<tx>.json` to its base. Either coordinate can be
negative. Missing tiles return 404, including when a scenario is selected: a
scenario replaces the answer for a tile that exists in `--tiles-dir`.
For manual tests, add `?scenario=empty`, `?scenario=http500`,
`?scenario=malformed` or `?scenario=slow` to a tile URL (slow uses `--delay`).
The tile `empty` fixture is `{"v":1,"g":"<today, UTC>","s":[]}`, a valid tile
with no stops; the `malformed` fixture is truncated
JSON. For an app-driven failure scenario, use `--scenario` instead of adding
a query to the base URL. Without `--tiles-dir`, tile endpoints are disabled.

The widget's back-off grows after a 401, 403, 429 or 5xx answer, so
`--scenario http429` (or stop code 90042) is a way to watch the wait lengthen.
The server is stateless: every request gets the same answer for the same
stop code and scenario, so it cannot show the widget recovering after a
failure. Restart it with a different `--scenario` to change the answer.

## Test

```sh
python3 -m unittest discover -s tools/fakedepartures -v
```

These tests are not run in CI (the `stoptiles-tests` workflow runs only
`tools/stoptiles`). They have not been run against the simulator.
