#!/usr/bin/env bash
# Recreate the local, compile-only Connect IQ test environment without secrets.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
expected_sdk_name="connectiq-sdk-lin-9.3.0-2026-10-20-95888f262"
expected_sdk_version="Connect IQ Compiler version: 9.3.0"
sdk="${CONNECT_IQ_SDK:-$HOME/.Garmin/ConnectIQ/Sdks/$expected_sdk_name}"
install_packages=false
provision_empty_secrets=false

usage() {
    cat <<EOF
Usage: $(basename "$0") [--sdk PATH] [--install-ubuntu-packages] [--provision-empty-secrets]

Validate the pinned Connect IQ compile-only environment and run the established
compile-only checks. The SDK and official device definitions are never
downloaded, modified, or created by this script.

Options:
  --sdk PATH                  SDK root (default: \$CONNECT_IQ_SDK or the pinned SDK path)
  --install-ubuntu-packages   Install missing Ubuntu command-line prerequisites with apt
  --provision-empty-secrets   Create the ignored empty local SubscriptionKey file if absent
  -h, --help                  Show this help
EOF
}

while (($#)); do
    case "$1" in
        --sdk)
            (($# >= 2)) || { echo "missing value for --sdk" >&2; exit 2; }
            sdk=$2
            shift 2
            ;;
        --install-ubuntu-packages) install_packages=true; shift ;;
        --provision-empty-secrets) provision_empty_secrets=true; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

missing=()
for command in bash git python3 openssl timeout flock nc java shellcheck; do
    command -v "$command" >/dev/null || missing+=("$command")
done

if ((${#missing[@]})) && [[ $install_packages == true ]]; then
    command -v apt-get >/dev/null || {
        echo "cannot install prerequisites automatically: apt-get is unavailable" >&2
        exit 2
    }
    echo "Installing Ubuntu packages: git python3 openssl coreutils util-linux netcat-openbsd default-jre-headless shellcheck"
    if (( EUID == 0 )); then
        apt-get update
        apt-get install --yes git python3 openssl coreutils util-linux netcat-openbsd default-jre-headless shellcheck
    else
        command -v sudo >/dev/null || {
            echo "sudo is required for --install-ubuntu-packages" >&2
            exit 2
        }
        sudo apt-get update
        sudo apt-get install --yes git python3 openssl coreutils util-linux netcat-openbsd default-jre-headless shellcheck
    fi
    missing=()
    for command in bash git python3 openssl timeout flock nc java shellcheck; do
        command -v "$command" >/dev/null || missing+=("$command")
    done
fi
if ((${#missing[@]})); then
    printf 'missing prerequisites: %s\n' "${missing[*]}" >&2
    echo "On Ubuntu: sudo apt-get update && sudo apt-get install git python3 openssl coreutils util-linux netcat-openbsd default-jre-headless shellcheck" >&2
    echo "Or rerun with --install-ubuntu-packages." >&2
    exit 2
fi

sdk="$(cd -- "$sdk" 2>/dev/null && pwd -P)" || {
    cat >&2 <<EOF
SDK directory not found. Install the Garmin Linux SDK distribution named
$expected_sdk_name using Garmin's official Connect IQ developer download,
including its official device definitions, then rerun with --sdk PATH.
EOF
    exit 2
}
[[ ${sdk##*/} == "$expected_sdk_name" ]] || {
    printf 'unexpected SDK distribution directory: %s\nexpected: %s\n' \
        "$sdk" "$expected_sdk_name" >&2
    exit 2
}
[[ -x $sdk/bin/monkeyc && -x $sdk/bin/monkeydo ]] || {
    echo "SDK is incomplete: expected executable monkeyc and monkeydo in $sdk/bin" >&2
    exit 2
}
version="$("$sdk/bin/monkeyc" -v)"
[[ $version == "$expected_sdk_version" ]] || {
    printf 'unexpected compiler identity: expected "%s", got "%s"\n' \
        "$expected_sdk_version" "$version" >&2
    exit 2
}

if [[ $provision_empty_secrets == true ]]; then
    local_secret="$root/resources/strings/secrets.xml"
    if [[ -e $local_secret ]]; then
        echo "Local secrets.xml already exists; leaving it unchanged."
    else
        python3 "$root/tools/monkeyc-tests/stage.py" --validate-template \
            "$root/resources/strings/secrets.xml.template"
        install -m 600 "$root/resources/strings/secrets.xml.template" "$local_secret"
        echo "Created an ignored empty local SubscriptionKey file for offline/beta builds."
    fi
fi

echo "SDK identity verified: $expected_sdk_name ($expected_sdk_version)"
echo "Running the existing compile-only test runner. No simulator, network request, or credential is used."
CONNECT_IQ_SDK="$sdk" bash "$root/tools/monkeyc-tests/run.sh" --sdk "$sdk" --compile-only
