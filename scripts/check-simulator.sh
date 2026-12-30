#!/bin/bash
# Exercise the packaged XCTest host without pairing a phone or reading the screen.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 1 || ! $1 =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]]; then
    echo "Usage: $0 SIMULATOR-UDID" >&2
    exit 64
fi

umask 077
work=$(mktemp -d "${TMPDIR:-/tmp}/vasistas-check.XXXXXXXX")
runner_pid=
cleanup() {
    if [[ -n $runner_pid ]]; then
        kill "$runner_pid" 2>/dev/null || true
        wait "$runner_pid" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
export VASISTAS_HOME="$work/home"
mkdir "$VASISTAS_HOME"

xcodebuild -quiet build-for-testing -project Runner/VasistasRunner.xcodeproj \
    -scheme VasistasRunner -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$work/build" VASISTAS_BUNDLE_ID=dev.vasistas.simcheck
products="$work/build/Build/Products"
VASISTAS_TEST_HOST="$products/Debug-iphonesimulator/VasistasRunner-Runner.app" swift test
swift build --product vasistas
cli="$(swift build --show-bin-path)/vasistas"

# Only the disposable home and the process running this test receive the key.
token=$(openssl rand -hex 32)
printf '{"token":"%s","address":"127.0.0.1"}\n' "$token" > "$VASISTAS_HOME/session.json"
TEST_RUNNER_VASISTAS_TOKEN="$token" TEST_RUNNER_VASISTAS_PORT=27183 \
    TEST_RUNNER_VASISTAS_IDLE_SECONDS=6 xcodebuild test-without-building \
    -xctestrun "$products"/*.xctestrun -destination "platform=iOS Simulator,id=$1" \
    -parallel-testing-enabled NO -resultBundlePath "$work/session.xcresult" > "$work/test.log" 2>&1 &
runner_pid=$!

# A probe authenticates even if the simulator's access switch is off.
# Keep polling past the idle deadline to catch accidental keep-alives.
started=$SECONDS
connected=
previous=
while kill -0 "$runner_pid" 2>/dev/null; do
    state=$("$cli" status --json | plutil -extract runner raw -o - -)
    if [[ $state != "$previous" ]]; then
        echo "Simulator runner: $state"
        previous=$state
    fi
    case "$state" in
        ready|blocked) if [[ -z $connected ]]; then connected=$SECONDS; fi ;;
        offline|unreachable) ;;
        *) echo "Unexpected status: $state" >&2; exit 1 ;;
    esac
    if (( SECONDS - started > 120 )) || [[ -n $connected && $((SECONDS - connected)) -gt 25 ]]; then
        echo "Timed out waiting for the runner to start and expire while polling." >&2
        tail -n 12 "$work/test.log" >&2
        exit 1
    fi
    sleep 1
done
result=0
wait "$runner_pid" || result=$?
runner_pid=
# Nothing sent a stop: a passing test that ended within the limit above expired
# on its own while being polled. xcodebuild can exit too soon to observe that.
if [[ $result != 0 || -z $connected ]] || ! grep -q VASISTAS_READY "$work/test.log"; then
    echo "Could not verify an authenticated session and automatic shutdown." >&2
    tail -n 16 "$work/test.log" >&2
    exit 1
fi
# Nothing listens any more. That must read as an ended session, and stopping it must work.
state=$("$cli" status --json | plutil -extract runner raw -o - -)
if [[ $state != offline ]] || ! "$cli" stop > /dev/null; then
    echo "An expired session was not recognised: $state" >&2
    exit 1
fi
echo "Simulator session passed. Status checks did not prevent idle shutdown."
