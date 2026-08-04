#!/bin/sh

set -u

TEST_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH= cd -- "$TEST_DIR/.." && pwd)
INSTALLER="$PROJECT_DIR/install.sh"
TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/cloudflare-ddns-installer-tests.XXXXXX") || exit 1

cleanup_tests()
{
    case "$TEST_TMP" in
        "${TMPDIR:-/tmp}"/cloudflare-ddns-installer-tests.*)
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

assert_file()
{
    if [ -f "$1" ]; then pass "$2"; else fail "$2"; fi
}

assert_contains()
{
    if grep -Fq -- "$2" "$1"; then
        pass "$3"
    else
        fail "$3"
        printf 'Expected to find: %s\n' "$2" >&2
    fi
}

base_path=$PATH

opkg_root="$TEST_TMP/openwrt-opkg"
opkg_log="$TEST_TMP/openwrt-opkg.log"
mkdir -p "$opkg_root/etc"
printf '%s\n' "DISTRIB_ID='OpenWrt'" > "$opkg_root/etc/openwrt_release"
: > "$opkg_root/etc/cloudflare-ddns-dualstack.conf"
: > "$opkg_log"
if CF_DDNS_INSTALL_ROOT="$opkg_root" CF_DDNS_SOURCE_DIR="$PROJECT_DIR" INSTALL_MOCK_LOG="$opkg_log" \
    PATH="$TEST_DIR/installer-mocks/opkg:$base_path" \
    /bin/sh "$INSTALLER" --no-configure > "$TEST_TMP/openwrt-opkg.out" 2>&1; then
    pass 'OpenWrt opkg installation exits successfully'
else
    fail 'OpenWrt opkg installation exits successfully'
fi
assert_file "$opkg_root/usr/bin/cloudflare-ddns-dualstack.sh" 'OpenWrt installs the updater in /usr/bin'
assert_contains "$opkg_log" 'opkg update' 'OpenWrt refreshes the opkg index'
assert_contains "$opkg_log" 'opkg install curl jq ca-bundle flock' 'OpenWrt installs all opkg dependencies'
assert_contains "$opkg_root/etc/crontabs/root" '*/5 * * * *' 'OpenWrt installs a five-minute cron schedule'
assert_contains "$TEST_TMP/openwrt-opkg.out" 'Detected system family: openwrt' 'OpenWrt is detected automatically'

apk_root="$TEST_TMP/openwrt-apk"
apk_log="$TEST_TMP/openwrt-apk.log"
mkdir -p "$apk_root"
: > "$apk_log"
if CF_DDNS_INSTALL_ROOT="$apk_root" CF_DDNS_SOURCE_DIR="$PROJECT_DIR" INSTALL_MOCK_LOG="$apk_log" \
    PATH="$TEST_DIR/installer-mocks/apk:$base_path" \
    /bin/sh "$INSTALLER" --system openwrt --no-configure --no-schedule > "$TEST_TMP/openwrt-apk.out" 2>&1; then
    pass 'OpenWrt apk installation exits successfully'
else
    fail 'OpenWrt apk installation exits successfully'
fi
assert_contains "$apk_log" 'apk -U add curl jq ca-bundle flock' 'OpenWrt 25.12+ uses apk with all dependencies'

debian_root="$TEST_TMP/debian"
debian_log="$TEST_TMP/debian.log"
mkdir -p "$debian_root/etc"
printf '%s\n' 'ID=ubuntu' 'ID_LIKE=debian' > "$debian_root/etc/os-release"
: > "$debian_root/etc/cloudflare-ddns-dualstack.conf"
: > "$debian_log"
if CF_DDNS_INSTALL_ROOT="$debian_root" CF_DDNS_SOURCE_DIR="$PROJECT_DIR" INSTALL_MOCK_LOG="$debian_log" \
    PATH="$TEST_DIR/installer-mocks/apt:$base_path" \
    /bin/sh "$INSTALLER" --no-configure > "$TEST_TMP/debian.out" 2>&1; then
    pass 'Debian/Ubuntu installation exits successfully'
else
    fail 'Debian/Ubuntu installation exits successfully'
fi
assert_file "$debian_root/usr/local/bin/cloudflare-ddns-dualstack.sh" 'Debian installs the updater in /usr/local/bin'
assert_contains "$debian_log" 'apt-get update' 'Debian refreshes the apt index'
assert_contains "$debian_log" 'apt-get install -y curl jq ca-certificates wget' 'Debian installs all apt dependencies'
assert_file "$debian_root/etc/systemd/system/cloudflare-ddns-dualstack.service" 'Debian installs the systemd service'
assert_file "$debian_root/etc/systemd/system/cloudflare-ddns-dualstack.timer" 'Debian installs the systemd timer'
assert_contains "$TEST_TMP/debian.out" 'Detected system family: debian' 'Debian/Ubuntu is detected automatically'

menu_root="$TEST_TMP/menu"
menu_log="$TEST_TMP/menu.log"
mkdir -p "$menu_root/etc"
: > "$menu_root/etc/cloudflare-ddns-dualstack.conf"
: > "$menu_log"
if printf '1\n1\n' | CF_DDNS_INSTALL_ROOT="$menu_root" CF_DDNS_SOURCE_DIR="$PROJECT_DIR" INSTALL_MOCK_LOG="$menu_log" \
    PATH="$TEST_DIR/installer-mocks/apt:$base_path" \
    /bin/sh "$INSTALLER" --menu --system debian --no-configure --no-schedule > "$TEST_TMP/menu.out" 2>&1; then
    pass 'interactive installer menu completes successfully'
else
    fail 'interactive installer menu completes successfully'
fi
assert_contains "$TEST_TMP/menu.out" '智能安装或更新' 'installer menu is shown in the selected language'
assert_file "$menu_root/usr/local/bin/cloudflare-ddns-dualstack.sh" 'installer menu starts the selected installation action'

printf '1..%s\n' "$((pass_count + fail_count))"
if [ "$fail_count" -gt 0 ]; then
    exit 1
fi
