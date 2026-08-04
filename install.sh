#!/bin/sh

# One-command installer for Cloudflare DDNS Dual-Stack.
# Supported systems: OpenWrt, Debian, Ubuntu, and Debian derivatives.

set -u

INSTALLER_NAME='cloudflare-ddns-dualstack-installer'
INSTALLER_VERSION='1.1.0'
RAW_BASE_URL='https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main'

SYSTEM_OVERRIDE='auto'
NO_CONFIGURE='false'
RECONFIGURE='false'
NO_SCHEDULE='false'
INSTALL_LANGUAGE=''
MENU_MODE='auto'

if [ "$#" -gt 0 ]; then
    MENU_MODE='off'
fi

# These two variables are used by the offline test suite. Normal users should
# leave them unset.
INSTALL_ROOT=${CF_DDNS_INSTALL_ROOT:-}
LOCAL_SOURCE_DIR=${CF_DDNS_SOURCE_DIR:-}

DETECTED_SYSTEM=''
INSTALL_PATH=''
TEMP_DIR=''
TEMP_SCRIPT=''
TEMP_SERVICE=''
TEMP_TIMER=''

log()
{
    printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" >&2
}

die()
{
    log ERROR "$1"
    exit 1
}

usage()
{
    cat <<'EOF'
Cloudflare DDNS Dual-Stack one-command installer

Usage:
  install.sh [options]

Options:
  --system auto|openwrt|debian  Auto-detect or force a supported system family
  --reconfigure                 Run the configuration wizard even if config exists
  --no-configure                Install files without running the configuration wizard
  --no-schedule                 Do not install or enable cron/systemd scheduling
  --menu                        Show the interactive language and action menu
  -h, --help                    Show this help
  -V, --version                 Show installer version
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --system)
            shift
            [ "$#" -gt 0 ] || die '--system requires auto, openwrt, or debian.'
            SYSTEM_OVERRIDE=$1
            ;;
        --reconfigure)
            RECONFIGURE='true'
            ;;
        --no-configure)
            NO_CONFIGURE='true'
            ;;
        --no-schedule)
            NO_SCHEDULE='true'
            ;;
        --menu)
            MENU_MODE='on'
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -V|--version)
            printf '%s %s\n' "$INSTALLER_NAME" "$INSTALLER_VERSION"
            exit 0
            ;;
        *)
            die "Unknown option: $1"
            ;;
    esac
    shift
done

case "$SYSTEM_OVERRIDE" in
    auto|openwrt|debian) ;;
    *) die '--system must be auto, openwrt, or debian.' ;;
esac

if [ "$NO_CONFIGURE" = 'true' ] && [ "$RECONFIGURE" = 'true' ]; then
    die '--no-configure and --reconfigure cannot be used together.'
fi

choose_installer_language()
{
    while :; do
        printf '\n请选择显示语言 / Select display language / 表示言語を選択してください\n' >&2
        printf '  1) 中文\n  2) English\n  3) 日本語\n> ' >&2
        IFS= read -r language_choice || exit 1
        case "$language_choice" in
            1|zh|ZH|中文) INSTALL_LANGUAGE='zh'; return 0 ;;
            2|en|EN|English|english) INSTALL_LANGUAGE='en'; return 0 ;;
            3|ja|JA|日本語) INSTALL_LANGUAGE='ja'; return 0 ;;
            *) printf '%s\n' '请输入 1、2 或 3 / Enter 1, 2, or 3 / 1、2、3 のいずれかを入力してください' >&2 ;;
        esac
    done
}

show_installer_menu()
{
    while :; do
        case "$INSTALL_LANGUAGE" in
            zh)
                printf '\n=== Cloudflare 双栈 DDNS ===\n' >&2
                printf '  1) 智能安装或更新（推荐，保留已有配置）\n' >&2
                printf '  2) 安装或更新，并重新配置\n' >&2
                printf '  0) 退出\n> ' >&2
                ;;
            ja)
                printf '\n=== Cloudflare デュアルスタック DDNS ===\n' >&2
                printf '  1) 自動インストールまたは更新（推奨、既存設定を保持）\n' >&2
                printf '  2) インストールまたは更新後に再設定\n' >&2
                printf '  0) 終了\n> ' >&2
                ;;
            *)
                printf '\n=== Cloudflare Dual-Stack DDNS ===\n' >&2
                printf '  1) Smart install or update (recommended; keep existing settings)\n' >&2
                printf '  2) Install or update, then reconfigure\n' >&2
                printf '  0) Exit\n> ' >&2
                ;;
        esac

        IFS= read -r menu_choice || exit 1
        case "$menu_choice" in
            ''|1) return 0 ;;
            2) RECONFIGURE='true'; NO_CONFIGURE='false'; return 0 ;;
            0) exit 0 ;;
            *)
                case "$INSTALL_LANGUAGE" in
                    zh) printf '%s\n' '请输入 0、1 或 2。' >&2 ;;
                    ja) printf '%s\n' '0、1、2 のいずれかを入力してください。' >&2 ;;
                    *) printf '%s\n' 'Enter 0, 1, or 2.' >&2 ;;
                esac
                ;;
        esac
    done
}

if [ "$MENU_MODE" = 'on' ] || { [ "$MENU_MODE" = 'auto' ] && [ -t 0 ]; }; then
    choose_installer_language
    show_installer_menu
fi

root_path()
{
    printf '%s%s' "$INSTALL_ROOT" "$1"
}

cleanup()
{
    if [ -n "$TEMP_SCRIPT" ] && [ -f "$TEMP_SCRIPT" ]; then rm -f -- "$TEMP_SCRIPT"; fi
    if [ -n "$TEMP_SERVICE" ] && [ -f "$TEMP_SERVICE" ]; then rm -f -- "$TEMP_SERVICE"; fi
    if [ -n "$TEMP_TIMER" ] && [ -f "$TEMP_TIMER" ]; then rm -f -- "$TEMP_TIMER"; fi
    if [ -n "$TEMP_DIR" ] && [ -d "$TEMP_DIR" ]; then rmdir -- "$TEMP_DIR" 2>/dev/null || true; fi
}

trap cleanup 0
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if [ -z "$INSTALL_ROOT" ] && [ "$(id -u)" -ne 0 ]; then
    die 'Run this installer as root (use sudo on Debian/Ubuntu). / 请使用 root 权限运行。 / root 権限で実行してください。'
fi

detect_system()
{
    if [ "$SYSTEM_OVERRIDE" != 'auto' ]; then
        DETECTED_SYSTEM=$SYSTEM_OVERRIDE
        return 0
    fi

    openwrt_release=$(root_path '/etc/openwrt_release')
    os_release=$(root_path '/etc/os-release')

    if [ -f "$openwrt_release" ]; then
        DETECTED_SYSTEM='openwrt'
        return 0
    fi

    if [ -f "$os_release" ]; then
        os_id=$(sed -n 's/^ID=//p' "$os_release" | tr -d '"' | tr '[:upper:]' '[:lower:]')
        os_like=$(sed -n 's/^ID_LIKE=//p' "$os_release" | tr -d '"' | tr '[:upper:]' '[:lower:]')
        case "$os_id" in
            openwrt) DETECTED_SYSTEM='openwrt'; return 0 ;;
            debian|ubuntu) DETECTED_SYSTEM='debian'; return 0 ;;
        esac
        case " $os_like " in
            *' debian '*) DETECTED_SYSTEM='debian'; return 0 ;;
        esac
    fi

    return 1
}

install_dependencies()
{
    case "$DETECTED_SYSTEM" in
        openwrt)
            if command -v apk >/dev/null 2>&1; then
                log INFO 'Installing dependencies with apk (OpenWrt 25.12+).'
                apk -U add curl jq ca-bundle flock || die 'apk could not install required packages.'
            elif command -v opkg >/dev/null 2>&1; then
                log INFO 'Installing dependencies with opkg (OpenWrt 24.10 or older).'
                opkg update || die 'opkg update failed.'
                opkg install curl jq ca-bundle flock || die 'opkg could not install required packages.'
            else
                die 'OpenWrt was detected, but neither apk nor opkg is available.'
            fi
            ;;
        debian)
            command -v apt-get >/dev/null 2>&1 || die 'Debian/Ubuntu was detected, but apt-get is unavailable.'
            log INFO 'Installing dependencies with apt-get.'
            apt-get update || die 'apt-get update failed.'
            DEBIAN_FRONTEND=noninteractive apt-get install -y curl jq ca-certificates wget ||
                die 'apt-get could not install required packages.'
            ;;
    esac
}

download_file()
{
    relative_path=$1
    destination=$2

    if [ -n "$LOCAL_SOURCE_DIR" ]; then
        cp "$LOCAL_SOURCE_DIR/$relative_path" "$destination" || return 1
        return 0
    fi

    file_url="$RAW_BASE_URL/$relative_path"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 15 --max-time 60 "$file_url" -o "$destination"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$destination" "$file_url"
    else
        return 1
    fi
}

install_main_script()
{
    case "$DETECTED_SYSTEM" in
        openwrt) INSTALL_PATH=$(root_path '/usr/bin/cloudflare-ddns-dualstack.sh') ;;
        debian) INSTALL_PATH=$(root_path '/usr/local/bin/cloudflare-ddns-dualstack.sh') ;;
    esac

    install_dir=${INSTALL_PATH%/*}
    [ -d "$install_dir" ] || mkdir -p -- "$install_dir" || die "Cannot create $install_dir"

    TEMP_SCRIPT="$TEMP_DIR/cloudflare-ddns-dualstack.sh"
    log INFO 'Downloading the DDNS updater.'
    download_file 'cloudflare-ddns-dualstack.sh' "$TEMP_SCRIPT" || die 'Could not download the DDNS updater.'
    /bin/sh -n "$TEMP_SCRIPT" || die 'The downloaded DDNS updater failed its shell syntax check.'
    cp "$TEMP_SCRIPT" "$INSTALL_PATH" || die "Cannot install $INSTALL_PATH"
    chmod 755 "$INSTALL_PATH" || die "Cannot set executable permissions on $INSTALL_PATH"
    log INFO "Installed: $INSTALL_PATH"
}

configure_ddns()
{
    config_path=$(root_path '/etc/cloudflare-ddns-dualstack.conf')

    if [ "$NO_CONFIGURE" = 'true' ]; then
        if [ ! -f "$config_path" ]; then
            log WARN 'Configuration was skipped; scheduling will not be enabled until configuration exists.'
            NO_SCHEDULE='true'
        fi
        return 0
    fi

    if [ -f "$config_path" ] && [ "$RECONFIGURE" != 'true' ]; then
        log INFO "Existing configuration preserved: $config_path"
        return 0
    fi

    if [ -n "$INSTALL_ROOT" ]; then
        log INFO 'Configuration wizard skipped inside the test installation root.'
        NO_SCHEDULE='true'
        return 0
    fi

    if [ ! -t 0 ]; then
        die "An interactive terminal is required for first-time setup. Run: $INSTALL_PATH --configure"
    fi

    log INFO 'Starting the language and configuration wizard.'
    if [ -n "$INSTALL_LANGUAGE" ]; then
        "$INSTALL_PATH" --configure --language "$INSTALL_LANGUAGE" ||
            die 'Configuration or the first DDNS update failed; scheduling was not enabled.'
    else
        "$INSTALL_PATH" --configure ||
            die 'Configuration or the first DDNS update failed; scheduling was not enabled.'
    fi
}

install_openwrt_schedule()
{
    cron_file=$(root_path '/etc/crontabs/root')
    cron_dir=${cron_file%/*}
    [ -d "$cron_dir" ] || mkdir -p -- "$cron_dir" || die "Cannot create $cron_dir"
    [ -f "$cron_file" ] || : > "$cron_file" || die "Cannot create $cron_file"

    if grep -Fq "$INSTALL_PATH" "$cron_file"; then
        log INFO 'An existing DDNS cron entry was preserved.'
    else
        flock_path=$(command -v flock || true)
        [ -n "$flock_path" ] || die 'flock was installed but cannot be found.'
        cron_line="*/5 * * * * $flock_path -n /var/run/cloudflare-ddns-dualstack.lock $INSTALL_PATH 2>&1 | logger -t cloudflare-ddns"
        printf '%s\n' "$cron_line" >> "$cron_file" || die "Cannot update $cron_file"
        log INFO 'Installed an OpenWrt cron task that runs every five minutes.'
    fi

    if [ -z "$INSTALL_ROOT" ]; then
        if [ -x /etc/init.d/cron ]; then
            /etc/init.d/cron restart || die 'Could not restart the OpenWrt cron service.'
        elif command -v service >/dev/null 2>&1; then
            service cron restart || die 'Could not restart the cron service.'
        else
            die 'Cron was configured, but its service could not be restarted.'
        fi
    fi
}

install_systemd_schedule()
{
    systemd_dir=$(root_path '/etc/systemd/system')
    [ -d "$systemd_dir" ] || mkdir -p -- "$systemd_dir" || die "Cannot create $systemd_dir"

    TEMP_SERVICE="$TEMP_DIR/cloudflare-ddns-dualstack.service"
    TEMP_TIMER="$TEMP_DIR/cloudflare-ddns-dualstack.timer"
    download_file 'systemd/cloudflare-ddns-dualstack.service' "$TEMP_SERVICE" || die 'Could not download the systemd service.'
    download_file 'systemd/cloudflare-ddns-dualstack.timer' "$TEMP_TIMER" || die 'Could not download the systemd timer.'
    grep -Fq 'ExecStart=/usr/local/bin/cloudflare-ddns-dualstack.sh' "$TEMP_SERVICE" || die 'The downloaded systemd service is invalid.'
    grep -Fq 'OnUnitActiveSec=5min' "$TEMP_TIMER" || die 'The downloaded systemd timer is invalid.'

    cp "$TEMP_SERVICE" "$systemd_dir/cloudflare-ddns-dualstack.service" || die 'Cannot install the systemd service.'
    cp "$TEMP_TIMER" "$systemd_dir/cloudflare-ddns-dualstack.timer" || die 'Cannot install the systemd timer.'
    chmod 644 "$systemd_dir/cloudflare-ddns-dualstack.service" "$systemd_dir/cloudflare-ddns-dualstack.timer" ||
        die 'Cannot set systemd unit permissions.'

    if [ -n "$INSTALL_ROOT" ]; then
        return 0
    fi

    if ! command -v systemctl >/dev/null 2>&1 || [ ! -d /run/systemd/system ]; then
        log WARN 'systemd is not running; files were installed, but the timer was not enabled.'
        return 0
    fi

    systemctl daemon-reload || die 'systemctl daemon-reload failed.'
    systemctl enable --now cloudflare-ddns-dualstack.timer || die 'Could not enable the systemd timer.'
    log INFO 'Enabled the systemd timer (every five minutes).'
}

install_schedule()
{
    if [ "$NO_SCHEDULE" = 'true' ]; then
        log INFO 'Scheduled execution was skipped.'
        return 0
    fi

    case "$DETECTED_SYSTEM" in
        openwrt) install_openwrt_schedule ;;
        debian) install_systemd_schedule ;;
    esac
}

detect_system || die 'Unsupported system. Supported: OpenWrt, Debian, Ubuntu, and Debian derivatives.'
log INFO "Detected system family: $DETECTED_SYSTEM"

TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/cloudflare-ddns-install.XXXXXX") || die 'Could not create a temporary directory.'

install_dependencies
install_main_script
configure_ddns
install_schedule

log INFO 'Installation completed successfully.'
if [ "$DETECTED_SYSTEM" = 'openwrt' ]; then
    log INFO 'Reconfigure with: /usr/bin/cloudflare-ddns-dualstack.sh --configure'
else
    log INFO 'Reconfigure with: sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure'
fi

exit 0
