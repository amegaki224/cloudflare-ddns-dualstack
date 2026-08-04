#!/bin/sh

set -u

TEST_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH= cd -- "$TEST_DIR/.." && pwd)
SCRIPT="$PROJECT_DIR/cloudflare-ddns-dualstack.sh"
MOCK_BIN="$TEST_DIR/mock-bin"
TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/cloudflare-ddns-tests.XXXXXX") || exit 1

cleanup_tests()
{
    case "$TEST_TMP" in
        "${TMPDIR:-/tmp}"/cloudflare-ddns-tests.*)
            rm -rf -- "$TEST_TMP"
            ;;
        *)
            printf 'Refusing to remove unexpected test path: %s\n' "$TEST_TMP" >&2
            ;;
    esac
}
trap cleanup_tests 0

pass_count=0
fail_count=0

pass()
{
    pass_count=$((pass_count + 1))
    printf 'ok %s - %s\n' "$pass_count" "$1"
}

fail()
{
    fail_count=$((fail_count + 1))
    printf 'not ok - %s\n' "$1" >&2
}

assert_contains()
{
    file=$1
    expected=$2
    label=$3
    if grep -Fq -- "$expected" "$file"; then
        pass "$label"
    else
        fail "$label"
        printf 'Expected to find: %s\n' "$expected" >&2
    fi
}

assert_empty()
{
    file=$1
    label=$2
    if [ ! -s "$file" ]; then
        pass "$label"
    else
        fail "$label"
        sed -n '1,20p' "$file" >&2
    fi
}

write_config()
{
    config_path=$1
    language=$2
    create_missing=${3-true}
    cat > "$config_path" <<EOF
UI_LANGUAGE=$language
CF_API_TOKEN=test-token-never-sent
CF_ZONE_NAME=example.com
ENABLE_IPV4=true
ENABLE_IPV6=true
CREATE_MISSING_RECORDS=$create_missing
PROXIED_IPV4=false
PROXIED_IPV6=true
CF_RECORD_NAME_IPV4=home.example.com
CF_RECORD_NAME_IPV6=home.example.com
IPV4_ENDPOINT=https://v4.test
IPV6_ENDPOINT=https://v6.test
CURL_CONNECT_TIMEOUT=2
CURL_MAX_TIME=5
FORCE_UPDATE=false
EOF
}

export PATH="$MOCK_BIN:$PATH"
export MOCK_LOG="$TEST_TMP/curl.log"

config_dual="$TEST_TMP/dual.conf"
output_dual="$TEST_TMP/dual.out"
write_config "$config_dual" zh
: > "$MOCK_LOG"
if "$SCRIPT" --config "$config_dual" > "$output_dual" 2>&1; then
    pass 'dual-stack update exits successfully'
else
    fail 'dual-stack update exits successfully'
fi
assert_contains "$MOCK_LOG" 'PATCH A 203.0.113.10 proxied=true' 'A record updates and preserves proxied=true'
assert_contains "$MOCK_LOG" 'PATCH AAAA 2001:db8::10 proxied=false' 'AAAA record updates and preserves proxied=false'
assert_contains "$output_dual" '记录更新成功' 'Chinese runtime messages are selected from config'

output_unchanged="$TEST_TMP/unchanged.out"
: > "$MOCK_LOG"
MOCK_OLD_IPV4='203.0.113.10' MOCK_OLD_IPV6='2001:db8::10' \
    "$SCRIPT" --config "$config_dual" > "$output_unchanged" 2>&1
unchanged_status=$?
if [ "$unchanged_status" -eq 0 ]; then
    pass 'unchanged addresses exit successfully'
else
    fail 'unchanged addresses exit successfully'
fi
assert_empty "$MOCK_LOG" 'unchanged addresses do not call PATCH'
assert_contains "$output_unchanged" 'IP 未变化' 'unchanged decision is logged'

output_v4="$TEST_TMP/v4-only.out"
: > "$MOCK_LOG"
if "$SCRIPT" --config "$config_dual" --ipv4-only > "$output_v4" 2>&1; then
    pass '--ipv4-only exits successfully'
else
    fail '--ipv4-only exits successfully'
fi
assert_contains "$MOCK_LOG" 'PATCH A ' '--ipv4-only updates A'
if grep -Fq 'PATCH AAAA ' "$MOCK_LOG"; then
    fail '--ipv4-only does not update AAAA'
else
    pass '--ipv4-only does not update AAAA'
fi

config_error="$TEST_TMP/error.conf"
output_error="$TEST_TMP/error.out"
write_config "$config_error" en
: > "$MOCK_LOG"
if MOCK_API_ERROR='true' "$SCRIPT" --config "$config_error" > "$output_error" 2>&1; then
    fail 'Cloudflare API errors return a non-zero status'
else
    pass 'Cloudflare API errors return a non-zero status'
fi
assert_contains "$output_error" '[9109] Invalid access token' 'Cloudflare error code and message are shown'
assert_empty "$MOCK_LOG" 'API failure does not attempt updates'

output_missing="$TEST_TMP/missing-record.out"
: > "$MOCK_LOG"
if MOCK_RECORD_MISSING='true' "$SCRIPT" --config "$config_error" > "$output_missing" 2>&1; then
    pass 'missing DNS records are created automatically'
else
    fail 'missing DNS records are created automatically'
fi
assert_contains "$MOCK_LOG" 'POST A home.example.com 203.0.113.10 proxied=false' 'missing A record is created with its configured proxy state'
assert_contains "$MOCK_LOG" 'POST AAAA home.example.com 2001:db8::10 proxied=true' 'missing AAAA record is created with its configured proxy state'
assert_contains "$output_missing" 'Record created successfully' 'record creation success is logged'

output_create_error="$TEST_TMP/create-error.out"
: > "$MOCK_LOG"
if MOCK_RECORD_MISSING='true' MOCK_CREATE_ERROR='true' \
    "$SCRIPT" --config "$config_error" > "$output_create_error" 2>&1; then
    fail 'record creation API errors return a non-zero status'
else
    pass 'record creation API errors return a non-zero status'
fi
assert_contains "$output_create_error" '[81053] An A, AAAA, or CNAME record with that host already exists.' 'record creation error code and message are shown'

config_no_create="$TEST_TMP/no-create.conf"
output_no_create="$TEST_TMP/no-create.out"
write_config "$config_no_create" en false
: > "$MOCK_LOG"
if MOCK_RECORD_MISSING='true' "$SCRIPT" --config "$config_no_create" > "$output_no_create" 2>&1; then
    fail 'disabled automatic creation returns a non-zero status'
else
    pass 'disabled automatic creation returns a non-zero status'
fi
assert_contains "$output_no_create" 'automatic creation is disabled' 'disabled creation explains why no record was created'
assert_empty "$MOCK_LOG" 'disabled creation makes no POST request'

printf '1..%s\n' "$((pass_count + fail_count))"
if [ "$fail_count" -gt 0 ]; then
    exit 1
fi
