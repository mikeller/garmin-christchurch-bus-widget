# Local Connect IQ build and tests (Linux)

## Bootstrap a clean machine

The supported pragmatic baseline is the Garmin Linux SDK distribution
`connectiq-sdk-lin-9.3.0-2026-10-20-95888f262`. Its compiler must report
exactly `Connect IQ Compiler version: 9.3.0`. This is a working-build
compatibility baseline, not a claim of a reproducible build from arbitrary
SDK 9.3.0 releases.

1. Install that exact SDK distribution and its official device definitions
   using Garmin's Connect IQ developer download under its licence. Install them
   in the normal per-user location:
   `~/.Garmin/ConnectIQ/Sdks/connectiq-sdk-lin-9.3.0-2026-10-20-95888f262`
   and `~/.Garmin/ConnectIQ/Devices`. Do not create device definitions by
   copying them from another checkout.
2. From the repository checkout, install Ubuntu command-line prerequisites and
   validate the complete compile-only baseline:

   ```sh
   bash tools/monkeyc-tests/bootstrap.sh --install-ubuntu-packages
   ```

   The optional package installation is the only network or privileged action.
   It uses `sudo apt-get` interactively and installs only `git`, `python3`,
   `openssl`, `coreutils`, `util-linux`, `netcat-openbsd`,
   `default-jre-headless`, and `shellcheck`. Without that option, the script
   fails with the exact manual `apt-get` command instead.
   The script does not download, install, update, or modify the SDK or device
   definitions.

   For a non-standard SDK location, pass `--sdk /path/to/sdk`. The resolved
   directory must still have the exact distribution name above and its
   `monkeyc -v` output must match exactly. This prevents silently compiling
   with a different SDK.

The bootstrap runs the existing `run.sh --compile-only` suite. It confirms the
device definitions needed by all `monkey.jungle` qualifiers and compiles the
four established targets. It makes no simulator launch, outbound application
request, or device write.

### Local beta inputs

`manifest_beta.xml` is tracked and contains the beta app identity. The only
untracked local input needed to compile a normal or beta build is
`resources/strings/secrets.xml`. It contains the Metro subscription key in a
maintainer setup, but it is ignored and must never be committed or copied into
another environment. For an offline build with no live departures, create a
restricted, empty file from the tracked template:

```sh
bash tools/monkeyc-tests/bootstrap.sh --provision-empty-secrets
```

The command creates it only when absent, mode `0600`, and never reads or
overwrites an existing local file. The test runner is safer still: it stages
tracked sources into a temporary directory, excludes the local file before
copying, and writes an empty value from the template. A Metro key is not
required for compile-only or unit tests.

## Compile-only tests

Run these commands on a workstation with the installed baseline above.
Requirements: Bash, Git, Python 3, OpenSSL, Java 11 or later, `timeout`,
`flock`, `nc`, `shellcheck`, and official device files in
`~/.Garmin/ConnectIQ/Devices`. The runner preflights
**all** device-qualified lines in the checkout's `monkey.jungle`, including
devices not selected on the command line.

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

## Simulator and host ABI limits

Runtime simulator testing needs a graphical host whose display and native
library ABI are compatible with the Garmin simulator. `run.sh` starts the
installed simulator only when `DISPLAY` is available, or reuses a local
listener at `127.0.0.1:1234`. A GUI launch or ABI/library failure is not fixed
by this repository. On a headless, incompatible, or container host, use
`--compile-only`; that is build coverage, not runtime coverage.

Do not solve simulator GUI access by mounting a whole home directory, the host
X11 socket, or mutable host configuration into a container. Those mounts
weaken host isolation and are not part of this supported setup. Run simulator
tests directly on a suitable desktop host instead. No simulator outcome
establishes physical-device behaviour.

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

## Beta package

`SubscriptionKey` is intentionally absent from tracked resources. A direct
beta build must stage the ignored `secrets.xml`, otherwise
`Rez.Strings.SubscriptionKey` is undefined for every target. Package it with
a temporary staged copy instead of adding a key to the checkout:

```sh
bash tools/package-beta.sh \
  --key "$HOME/Documents/garmin_developer.key" \
  --secret "$HOME/path/to/secrets.xml" \
  --output "$HOME/ciq-beta/christchurch-bus-widget-beta.iq"
```

The secret file has the same `<strings><string id="SubscriptionKey">…` shape
as `resources/strings/secrets.xml.template`, but the key must be filled in:
the script refuses an empty, blank or padded `SubscriptionKey`, because the
service answers every request from such a build with HTTP 401 (the widget then
shows "Access denied!"). The script accepts `--sdk` or
`CONNECT_IQ_SDK` when the established SDK path is not suitable. It copies only
tracked working-tree files plus the supplied secret into a private temporary
directory, changes the manifest there, and requires output outside the
checkout. Neither the key nor the secret is logged or retained by the script.
