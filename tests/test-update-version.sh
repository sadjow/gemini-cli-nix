#!/usr/bin/env bash
# Run with: bash tests/test-update-version.sh [path/to/update-version.sh]
# Every network and Nix command is replaced by a local stand-in; no network is used.
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT=${1:-"$ROOT_DIR/scripts/update-version.sh"}
if [[ ! -f "$SCRIPT" ]]; then
    printf 'Missing script under test: %s\n' "$SCRIPT" >&2
    exit 1
fi
SCRIPT=$(cd -- "$(dirname -- "$SCRIPT")" && pwd)/$(basename -- "$SCRIPT")
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/update-version-tests.XXXXXX")
trap 'rm -rf -- "$TEST_ROOT"' EXIT

readonly PACKAGED_VERSION=1.0.0
readonly NEWER_VERSION=1.1.0
readonly PACKAGED_NIGHTLY=1.2.0-nightly.20260101.gaaaaaaaaa
readonly NEWER_NIGHTLY=1.2.0-nightly.20260102.gbbbbbbbbb
readonly UP_TO_DATE_STATUS=0
readonly ERROR_STATUS=1
readonly UPDATE_AVAILABLE_STATUS=2

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    if [[ -f "${RUN_LOG:-}" ]]; then
        printf '\nScript output:\n' >&2
        cat "$RUN_LOG" >&2
    fi
    exit 1
}

assert_equal() {
    [[ "$1" == "$2" ]] || fail "$3 (expected '$1', got '$2')"
}

make_fixture() {
    FIXTURE=$(mktemp -d "$TEST_ROOT/case.XXXXXX")
    RUN_LOG="$FIXTURE/script.log"
    CURL_ARGUMENTS_LOG="$FIXTURE/curl-arguments.log"
    : > "$CURL_ARGUMENTS_LOG"
    NIX_CALLS="$FIXTURE/nix-calls.log"
    : > "$NIX_CALLS"

    mkdir "$FIXTURE/repository" "$FIXTURE/bin"
    : > "$FIXTURE/repository/flake.nix"
    : > "$FIXTURE/repository/package.nix"
    printf '{"version": "%s"}\n' "$PACKAGED_VERSION" > "$FIXTURE/repository/release.json"
    printf '{"version": "%s"}\n' "$PACKAGED_NIGHTLY" > "$FIXTURE/repository/nightly.json"
    printf 'packaged lock\n' > "$FIXTURE/repository/flake.lock"

    cat > "$FIXTURE/bin/curl" <<'STAND_IN'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$CURL_ARGUMENTS_LOG"
if [[ -n "${REJECTED_WITH_HTTP_STATUS:-}" ]]; then
    # Like curl, stay quiet about the failure when --silent is given without
    # --show-error.
    if [[ " $* " != *' --silent '* || " $* " == *' --show-error '* ]]; then
        printf 'curl: (22) The requested URL returned error: %s\n' "$REJECTED_WITH_HTTP_STATUS" >&2
    fi
    exit 22
fi
if [[ " $* " == *codeload* ]]; then
    source_dir=$(mktemp -d "$(dirname -- "$CURL_ARGUMENTS_LOG")/source.XXXXXX")
    mkdir "$source_dir/gemini-cli"
    printf '{}\n' > "$source_dir/gemini-cli/package-lock.json"
    tar -czf - -C "$source_dir" gemini-cli
    exit 0
fi
if [[ " $* " == *dist-tags* ]]; then
    printf '{"latest":"%s","nightly":"%s"}\n' "$RELEASED_VERSION" "$RELEASED_NIGHTLY"
    exit 0
fi
printf '{\n  "tag_name": "v%s",\n  "name": "Release v%s"\n}\n' "$RELEASED_VERSION" "$RELEASED_VERSION"
STAND_IN

    cat > "$FIXTURE/bin/nix" <<'STAND_IN'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$NIX_CALLS"
case "$1 $2" in
    'hash to-sri') echo sha256-source ;;
    'flake update') printf 'updated lock\n' > flake.lock ;;
    'build '*)
        if [[ -n "${BUILD_ERROR:-}" ]]; then
            printf '%s\n' "$BUILD_ERROR" >&2
            exit 1
        fi
        mkdir -p result/bin
        for command in gemini gemini-nightly; do
            printf '#!/usr/bin/env bash\necho 1.1.0\n' > "result/bin/$command"
            chmod +x "result/bin/$command"
        done
        ;;
esac
STAND_IN
    printf '#!/usr/bin/env bash\necho source-hash\n' > "$FIXTURE/bin/nix-prefetch-url"
    printf '#!/usr/bin/env bash\necho sha256-npm-deps\n' > "$FIXTURE/bin/prefetch-npm-deps"
    # The retry delays add nothing to what is asserted here.
    printf '#!/usr/bin/env bash\n' > "$FIXTURE/bin/sleep"
    chmod +x "$FIXTURE/bin/"*
}

exit_status_of_script() {
    local status=0
    (
        cd -- "$FIXTURE/repository"
        PATH="$FIXTURE/bin:$PATH" CURL_ARGUMENTS_LOG="$CURL_ARGUMENTS_LOG" NIX_CALLS="$NIX_CALLS" \
            bash "$SCRIPT" "$@"
    ) > "$RUN_LOG" 2>&1 || status=$?
    printf '%s' "$status"
}

check_for_update() {
    exit_status_of_script --check
}

test_help_only_prints_usage() {
    make_fixture
    assert_equal 0 "$(exit_status_of_script --help)" 'asking for help did not succeed'
    grep -q '^Usage:' "$RUN_LOG" || fail 'asking for help did not print the usage'
    [[ ! -s "$CURL_ARGUMENTS_LOG" ]] || fail 'asking for help started an update'
}

test_up_to_date() {
    make_fixture
    unset GITHUB_TOKEN
    assert_equal "$UP_TO_DATE_STATUS" "$(RELEASED_VERSION=$PACKAGED_VERSION check_for_update)" \
        'a packaged version equal to the latest release was not reported as up to date'
}

test_update_available() {
    make_fixture
    unset GITHUB_TOKEN
    assert_equal "$UPDATE_AVAILABLE_STATUS" "$(RELEASED_VERSION=$NEWER_VERSION check_for_update)" \
        'a newer release was not reported with the update-available status'
}

test_rejected_lookup_is_an_error() {
    make_fixture
    unset GITHUB_TOKEN
    assert_equal "$ERROR_STATUS" "$(REJECTED_WITH_HTTP_STATUS=403 check_for_update)" \
        'a rejected release lookup was not reported as an error'
    grep -q 'returned error: 403' "$RUN_LOG" || fail 'the reason the lookup was rejected is missing from the output'
}

test_token_authenticates_the_lookup() {
    make_fixture
    assert_equal "$UP_TO_DATE_STATUS" \
        "$(GITHUB_TOKEN=test-token RELEASED_VERSION=$PACKAGED_VERSION check_for_update)" \
        'the authenticated lookup did not succeed'
    grep -qx 'Authorization: Bearer test-token' "$CURL_ARGUMENTS_LOG" \
        || fail 'the release lookup did not send the token'
}

test_lookup_without_token_is_anonymous() {
    make_fixture
    unset GITHUB_TOKEN
    assert_equal "$UP_TO_DATE_STATUS" "$(RELEASED_VERSION=$PACKAGED_VERSION check_for_update)" \
        'the anonymous lookup did not succeed'
    if grep -q 'Authorization' "$CURL_ARGUMENTS_LOG"; then
        fail 'the release lookup sent an Authorization header without a token'
    fi
}

check_for_nightly() {
    exit_status_of_script --channel nightly --check
}

test_channel_check_follows_its_own_version() {
    make_fixture
    export RELEASED_VERSION=$NEWER_VERSION
    assert_equal "$UP_TO_DATE_STATUS" "$(RELEASED_NIGHTLY=$PACKAGED_NIGHTLY check_for_nightly)" \
        'a packaged nightly equal to the latest one was not reported as up to date'
    assert_equal "$UPDATE_AVAILABLE_STATUS" "$(RELEASED_NIGHTLY=$NEWER_NIGHTLY check_for_nightly)" \
        'a newer nightly was not reported with the update-available status'
    grep -q "$NEWER_NIGHTLY" "$RUN_LOG" || fail 'the newer nightly is missing from the output'
}

test_unusable_channel_version_is_an_error() {
    make_fixture
    export RELEASED_VERSION=$NEWER_VERSION
    local version
    for version in '' "$NEWER_VERSION" '1.2.0-nightly.1"; rm -rf'; do
        assert_equal "$ERROR_STATUS" "$(RELEASED_NIGHTLY=$version check_for_nightly)" \
            "the unusable nightly version '$version' was not reported as an error"
    done
    assert_equal "$ERROR_STATUS" "$(REJECTED_WITH_HTTP_STATUS=503 check_for_nightly)" \
        'a rejected nightly lookup was not reported as an error'
}

test_unknown_channel_is_an_error() {
    make_fixture
    assert_equal "$ERROR_STATUS" "$(exit_status_of_script --channel stable --check)" \
        'an unknown channel was accepted'
    grep -q 'preview nightly' "$RUN_LOG" || fail 'the known channels are missing from the output'
}

packaged_version() {
    jq -r .version "$FIXTURE/repository/$1.json"
}

lock_updates_and_builds() {
    grep -E '^(flake update|build)' "$NIX_CALLS" | cut -d' ' -f1-2
}

# A lock updated after the build would reach main without any build.
test_builds_with_the_lock_that_is_published() {
    make_fixture
    assert_equal 0 "$(exit_status_of_script --version "$NEWER_VERSION")" 'the release was not packaged'
    assert_equal "$NEWER_VERSION" "$(packaged_version release)" 'the wrong version is packaged'
    assert_equal $'flake update\nbuild .#gemini-cli' "$(lock_updates_and_builds)" 'the wrong Nix commands ran'
}

# The test packages share flake.lock with the stable one.
test_channel_update_keeps_the_lock() {
    make_fixture
    assert_equal 0 "$(exit_status_of_script --channel nightly --version "$NEWER_NIGHTLY")" 'the nightly was not packaged'
    assert_equal "$NEWER_NIGHTLY" "$(packaged_version nightly)" 'the wrong nightly is packaged'
    assert_equal 'build .#gemini-cli-nightly' "$(lock_updates_and_builds)" 'the wrong Nix commands ran'
    assert_equal 'packaged lock' "$(cat "$FIXTURE/repository/flake.lock")" 'updating a nightly changed the lock'
}

test_failed_build_changes_nothing() {
    make_fixture
    assert_equal "$ERROR_STATUS" "$(BUILD_ERROR="error: attribute 'libz' missing" exit_status_of_script --version "$NEWER_VERSION")" \
        'a release that does not build was packaged'
    grep -q "error: attribute 'libz' missing" "$RUN_LOG" || fail 'the reason the build failed is missing from the output'
    assert_equal "$PACKAGED_VERSION" "$(packaged_version release)" 'a failed update changed release.json'
    assert_equal 'packaged lock' "$(cat "$FIXTURE/repository/flake.lock")" 'a failed update changed flake.lock'
}

run_test() {
    local label=$1
    shift
    printf 'TEST: %s\n' "$label"
    ("$@")
    printf 'PASS: %s\n' "$label"
}

run_test 'reports up to date when the packaged version is the latest release' test_up_to_date
run_test 'reports a newer release with its own exit status' test_update_available
run_test 'reports a rejected release lookup as an error, with the reason' test_rejected_lookup_is_an_error
run_test 'sends GITHUB_TOKEN with the release lookup' test_token_authenticates_the_lookup
run_test 'sends no Authorization header without GITHUB_TOKEN' test_lookup_without_token_is_anonymous
run_test 'compares a test channel with its own packaged version' test_channel_check_follows_its_own_version
run_test 'reports a missing or malformed channel version as an error' test_unusable_channel_version_is_an_error
run_test 'reports an unknown channel as an error' test_unknown_channel_is_an_error
run_test 'builds with the lock that is published' test_builds_with_the_lock_that_is_published
run_test 'keeps the lock when it updates a test channel' test_channel_update_keeps_the_lock
run_test 'changes nothing when the build fails' test_failed_build_changes_nothing
run_test 'prints the usage for --help and does nothing else' test_help_only_prints_usage
printf '\nAll update-version regression tests passed.\n'
