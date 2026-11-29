# Local Connect IQ tests (Linux)

Run these commands on a workstation with the locally installed Connect IQ SDK.
This is not hosted CI and does not install or redistribute an SDK or device
definitions.
Requirements: installed Garmin Connect IQ SDK and official device files in
`~/.Garmin/ConnectIQ/Devices`, Bash, Git, Python 3, OpenSSL, `timeout`,
`flock`, `nc`, and a working simulator display and libraries. The runner
preflights **all** device-qualified lines in the checkout's `monkey.jungle`,
including devices not selected on the command line. There are no credentials:
the staged SubscriptionKey is empty and successful Metro requests are not
required for the pure unit tests.

```sh
python3 -m unittest discover -s tools/monkeyc-tests -v
bash -n tools/monkeyc-tests/run.sh
shellcheck tools/monkeyc-tests/run.sh
SDK="${CONNECT_IQ_SDK:-$HOME/.Garmin/ConnectIQ/Sdks/connectiq-sdk-lin-9.3.0-2026-10-20-95888f262}"
bash tools/monkeyc-tests/run.sh --sdk "$SDK" --compile-only
bash tools/monkeyc-tests/run.sh --sdk "$SDK" --output "$HOME/ciq-test-results"
bash tools/monkeyc-tests/run.sh --sdk "$SDK" --startup-timeout 60 \
  --run-timeout 240 descentmk1 fenix5
```

Commands work from any directory when the script path is absolute. The default
order is `descentmk1 fr645m fenix5plus fenix5`. `--sdk` accepts the SDK root,
not its `bin` directory; alternatively, place `monkeyc` and `monkeydo` from
one SDK on PATH. The runner requires `monkeyc -v` to report exactly `Connect IQ
Compiler version: 9.3.0`; it fails before staging or compiling when another
version is found. The documented path identifies the established local SDK
build `connectiq-sdk-lin-9.3.0-2026-10-20-95888f262`. This is a working-build
compatibility check, not a reproducible-build claim, and does not need the SDK
Manager. Both timeouts are positive integer seconds. `--compile-only` prints
`tests=NOT RUN`; it does not establish simulator coverage. Without `--output`,
logs, PRGs and the disposable signing key are removed on exit.
With `--output`, only diagnostic logs persist (not keys or PRGs). The script
copies tracked files from the checked-out working tree into a temporary stage;
untracked edits are not included. It excludes `resources/strings/secrets.xml`
**before copying**, checks the empty template and creates only that empty
resource in the stage. It never opens the source secrets file or uses an
existing developer key. The single per-invocation RSA key is PKCS#8 DER,
mode 0600, removed on exit/signals. The source checkout, build outputs,
Garmin preferences and installed SDK are not modified. Do not put the output
directory inside the checkout.

Tests are built with `monkeyc -t -w` for each selected device, then `monkeydo
<test.prg> <device> -t` runs sequentially. The last non-empty summary line
must be exactly `PASSED (passed=N, failed=0, errors=0)` with N positive.
Inspect per-device compile/test logs if any build or test fails. A non-zero
monkeydo exit after a valid pass is reported separately, not silently equated
with a failed test; timeout and launch errors always fail. Zero tests,
including tests excluded by device feature annotations, are a coverage gap,
not success. Changing app tests or feature exclusions is outside this work.
The runner takes an exclusive per-user local lock, checks the local simulator
TCP endpoint at `127.0.0.1:1234` (the port reported in Garmin simulator
troubleshooting discussions), reuses an already listening simulator, and
stops only a simulator it started. On failure check the simulator log for
missing display or libraries. The TCP check confirms connectivity only, not
that the listener is the expected simulator. `--simulator-port` overrides 1234
for fake-runner tests; normal `monkeydo` uses the SDK's own port.

The simulator is optional for this smoke test. If its GUI cannot run on the
local workstation, use `--compile-only`; no container, host-policy or SDK
installation changes are required.

## Separate Descent Mk1 physical smoke check (human only)

Build a **normal**, non-`-t` PRG with the same isolated staged source and a
fresh disposable key; retain only the PRG. Run from the checkout:

```sh
SDK="${CONNECT_IQ_SDK:-$HOME/.Garmin/ConnectIQ/Sdks/connectiq-sdk-lin-9.3.0-2026-10-20-95888f262}"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
umask 077
mkdir -p "$WORK/stage" "$HOME/ciq-sideload"
python3 tools/monkeyc-tests/stage.py "$PWD" "$WORK/stage"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 2>"$WORK/openssl.log" |
  openssl pkcs8 -topk8 -nocrypt -outform DER -out "$WORK/key.der"
(cd "$WORK/stage" && "$SDK/bin/monkeyc" -d descentmk1 -f monkey.jungle \
  -o "$WORK/descentmk1.prg" -y "$WORK/key.der" -w)
cp "$WORK/descentmk1.prg" "$HOME/ciq-sideload/descentmk1.prg"
```

Preserve the existing installation/settings before manually sideloading with
your established Garmin procedure; there are **no automated device writes**.
Check installation, startup and safe behaviour without a Metro key. Live
departures are not required. Simulator tests are not a physical-device
result; do not assume unit tests run on the watch. Report the SDK version,
all four device summaries, whether tests work without Metro credentials, and
the distinct physical smoke-check outcome. Human simulator runs of this script,
startup/reuse/timeout checks and the physical sideload remain pending.
