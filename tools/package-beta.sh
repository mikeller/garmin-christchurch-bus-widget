#!/usr/bin/env bash
# Package the beta manifest without placing credentials in the checkout.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: tools/package-beta.sh --key PATH --secret PATH --output PATH [--sdk PATH]

--key     Garmin developer key used only by monkeyc.
--secret  Local secrets.xml containing SubscriptionKey. It is copied only to a
          private temporary staging directory and is never read from git.
--output  Destination .iq outside the checkout.
--sdk     Connect IQ SDK root. Defaults to CONNECT_IQ_SDK or the established SDK.
USAGE
}

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
sdk=${CONNECT_IQ_SDK:-"$HOME/.Garmin/ConnectIQ/Sdks/connectiq-sdk-lin-9.3.0-2026-10-20-95888f262"}
key=''
secret=''
output=''
while (($#)); do
    case $1 in
        --sdk|--key|--secret|--output)
            (($# >= 2)) || { usage >&2; exit 2; }
            case $1 in
                --sdk) sdk=$2 ;;
                --key) key=$2 ;;
                --secret) secret=$2 ;;
                --output) output=$2 ;;
            esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

[[ -x "$sdk/bin/monkeyc" ]] || { echo "monkeyc not executable: $sdk/bin/monkeyc" >&2; exit 2; }
[[ -r $key ]] || { echo 'developer key is not readable' >&2; exit 2; }
[[ -r $secret ]] || { echo 'SubscriptionKey resource is not readable' >&2; exit 2; }
[[ -n $output ]] || { usage >&2; exit 2; }
output=$(realpath -m -- "$output")
case $output in "$repo"/*) echo 'output must be outside the checkout' >&2; exit 2;; esac

stage=$(mktemp -d "${TMPDIR:-/tmp}/christchurch-beta.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
umask 077
# Use tracked paths, but their current working-tree contents. That excludes
# ignored credentials and avoids accidentally packaging editor artefacts.
(
    cd "$repo"
    git ls-files -z | tar --null --files-from=- -cf - | tar -xf - -C "$stage"
)
cp -- "$stage/manifest_beta.xml" "$stage/manifest.xml"
mkdir -p "$stage/resources/strings" "$(dirname -- "$output")"
cp -- "$secret" "$stage/resources/strings/secrets.xml"
(
    cd "$stage"
    "$sdk/bin/monkeyc" -e -r -w -f monkey.jungle -o "$output" -y "$key"
)
