# Privacy policy: Christchurch Bus Departures

Christchurch Bus Departures is a Garmin Connect IQ widget that shows bus
departures for Christchurch, New Zealand. I (Michael Keller) wrote it and
publish it as open source. This page says what the widget does with your data.

The widget does not send anything to me or to any server that I run. I do not
run a server for it.

Last updated: 13 December 2026

## What the widget stores on your watch

- Your favourite stops, which you enter in the widget settings.
- The last departures downloaded, for up to 32 stops (the most recently
  downloaded ones).
- Your last stop, only if you set "Time to remember the last stop" to
  something other than 0. The default is 0.
- If "Show nearby stops" is or has been on: your last known position, rounded to five
  decimal places (about one metre), with the time and accuracy of the fix; the
  last nearby stops found (at most five, with their distances); and the stop
  lists downloaded for the map square you are in and for one earlier square
  (see below).

This data stays in the widget's storage on the watch until the widget replaces
it. When the watch storage is full, the widget clears the downloaded departures,
the last stop and the nearby data (position, nearby stops and stop lists) to
make room. Your favourite stops and other settings are kept separately and are
not cleared. I have not checked what uninstalling the widget does to it.

Settings you enter are stored and synced by Garmin's apps and services, under
Garmin's privacy policy.

## When the widget reads your position

The widget reads your position only while it is open, and only if "Show nearby
stops" is on. The setting is on by default. The small preview (glance) never
reads your position. Some watch models, those with the least memory, do not
include the nearby feature at all, and on them the widget never reads your
position.

Your position is used on the watch to find the nearest stops. It is never sent
anywhere as coordinates.

## What is sent, and to whom

1. **Departures.** For each stop shown, the widget asks the Metro Christchurch
   real-time service (apis.metroinfo.co.nz) for departures. The request
   contains the stop number and the widget's own access key, and the widget
   adds nothing else. With "Show nearby stops" on, the stops
   are the ones near you, so the stop numbers can show roughly where you are.
   Metro's own terms and privacy policy apply to this service.
2. **Nearby stop lists.** The widget downloads a small file from this
   project's GitHub Pages site (mikeller.github.io/garmin-christchurch-bus-widget)
   for the map square you are in. A square is 0.01 degrees on each side, which
   is about 1.1 km by 0.8 km in Christchurch. The file name holds the square's
   two numbers (for example `t/-4353/17263.json`), so the request shows roughly
   where you are. Your exact position is not sent. GitHub processes these
   requests under its own privacy statement. As with any website request,
   GitHub can see the network address the request comes from.

Requests are carried between the watch and the internet by Garmin's software
and your phone or Wi-Fi connection. I have not checked what those record, and
their own policies apply.

If you enter a custom server URL or a custom stop tiles URL in the settings,
the same requests go to that address instead, and the departures request
includes the same access key. I do not control those addresses and this policy
does not cover them.

## What the widget does not do

- It has no accounts.
- It has no analytics, advertising or tracking.
- It does not share data with anyone other than the services above and any
  custom address that you enter in the settings.
- With "Show nearby stops" off, it reads no position and downloads no stop
  lists.

The widget asks for the Connect IQ Positioning and Communications permissions.
Positioning is used only as described above, and Communications only for the
two kinds of request above.

Garmin is not the publisher of this widget.

## Data sources

Stop names, numbers and positions come from Environment Canterbury (Metro),
licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Departures come
from the Metro Christchurch real-time service. This is an independent project.
It is not made or endorsed by Metro, Environment Canterbury or Garmin.

## Changes and contact

If this policy changes, I will update this page and the store listing. For
questions, email garmin@ike.ch or open an issue at
<https://github.com/mikeller/garmin-christchurch-bus-widget/issues>.
