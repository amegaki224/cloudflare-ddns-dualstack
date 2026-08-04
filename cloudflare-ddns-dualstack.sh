#!/bin/sh

# Cloudflare dual-stack DDNS updater
# POSIX-style shell script for OpenWrt, Debian, Ubuntu, and similar systems.

set -u

PROGRAM_NAME='cloudflare-ddns-dualstack'
PROGRAM_VERSION='1.2.0'
CF_API_BASE='https://api.cloudflare.com/client/v4'
DEFAULT_CONFIG_FILE='/etc/cloudflare-ddns-dualstack.conf'

CONFIG_FILE=${CF_DDNS_CONFIG:-$DEFAULT_CONFIG_FILE}
UI_LANGUAGE=''
CF_API_TOKEN=''
CF_ZONE_NAME=''
ENABLE_IPV4='true'
ENABLE_IPV6='true'
CREATE_MISSING_RECORDS='true'
PROXIED_IPV4='false'
PROXIED_IPV6='false'
CF_RECORD_NAME_IPV4=''
CF_RECORD_NAME_IPV6=''
IPV4_ENDPOINT='https://api.ip.sb/ip'
IPV6_ENDPOINT='https://api.ip.sb/ip'
CURL_CONNECT_TIMEOUT='10'
CURL_MAX_TIME='20'
FORCE_UPDATE='false'

CONFIGURE_MODE='false'
IPV4_ONLY_MODE='false'
IPV6_ONLY_MODE='false'
FORCE_MODE='false'
LANGUAGE_OVERRIDE=''
IPV4_ENDPOINT_OVERRIDE=''
IPV6_ENDPOINT_OVERRIDE=''
RESPONSE_FILE=''
CONFIG_TEMP_FILE=''
TTY_STATE=''
CF_RESPONSE=''
CF_HTTP_CODE=''
ZONE_ID=''

cleanup()
{
    if [ -n "$TTY_STATE" ]; then
        stty "$TTY_STATE" 2>/dev/null || true
        TTY_STATE=''
    fi

    if [ -n "$RESPONSE_FILE" ] && [ -f "$RESPONSE_FILE" ]; then
        rm -f -- "$RESPONSE_FILE"
    fi

    if [ -n "$CONFIG_TEMP_FILE" ] && [ -f "$CONFIG_TEMP_FILE" ]; then
        rm -f -- "$CONFIG_TEMP_FILE"
    fi
}

trap cleanup 0
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage()
{
    cat <<'EOF'
Cloudflare Dual-Stack DDNS

中文：首次运行会选择语言并引导创建配置。
English: The first run asks for a language and guides you through setup.
日本語：初回実行時に言語を選択し、設定を対話形式で作成します。

Usage / 用法 / 使用方法:
  cloudflare-ddns-dualstack.sh [options]

Options:
  --configure       Run the setup wizard again / 重新配置 / 再設定
  --config FILE     Use another config file / 指定配置文件 / 設定ファイルを指定
  --ipv4-only       Update only the A record / 仅更新 IPv4 / IPv4 のみ更新
  --ipv6-only       Update only the AAAA record / 仅更新 IPv6 / IPv6 のみ更新
  --force           Update even when the IP is unchanged / 强制更新 / 強制更新
  --language LANG   Override UI language: zh, en, or ja
  --ipv4-endpoint URL  Override the IPv4 discovery URL
  --ipv6-endpoint URL  Override the IPv6 discovery URL
  -h, --help        Show this help
  -V, --version     Show version
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --configure)
            CONFIGURE_MODE='true'
            ;;
        --config)
            shift
            if [ "$#" -eq 0 ]; then
                printf '%s\n' 'Error: --config requires a file path.' >&2
                exit 2
            fi
            CONFIG_FILE=$1
            ;;
        --ipv4-only)
            IPV4_ONLY_MODE='true'
            ;;
        --ipv6-only)
            IPV6_ONLY_MODE='true'
            ;;
        --force)
            FORCE_MODE='true'
            ;;
        --language)
            shift
            if [ "$#" -eq 0 ]; then
                printf '%s\n' 'Error: --language requires zh, en, or ja.' >&2
                exit 2
            fi
            LANGUAGE_OVERRIDE=$1
            ;;
        --ipv4-endpoint)
            shift
            if [ "$#" -eq 0 ]; then
                printf '%s\n' 'Error: --ipv4-endpoint requires a URL.' >&2
                exit 2
            fi
            IPV4_ENDPOINT_OVERRIDE=$1
            ;;
        --ipv6-endpoint)
            shift
            if [ "$#" -eq 0 ]; then
                printf '%s\n' 'Error: --ipv6-endpoint requires a URL.' >&2
                exit 2
            fi
            IPV6_ENDPOINT_OVERRIDE=$1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -V|--version)
            printf '%s %s\n' "$PROGRAM_NAME" "$PROGRAM_VERSION"
            exit 0
            ;;
        *)
            printf 'Unknown option: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

if [ "$IPV4_ONLY_MODE" = 'true' ] && [ "$IPV6_ONLY_MODE" = 'true' ]; then
    printf '%s\n' 'Error: --ipv4-only and --ipv6-only cannot be used together.' >&2
    exit 2
fi

case "$LANGUAGE_OVERRIDE" in
    ''|zh|en|ja) ;;
    *)
        printf '%s\n' 'Error: --language must be zh, en, or ja.' >&2
        exit 2
        ;;
esac

msg()
{
    msg_key=${1-}
    case "${UI_LANGUAGE:-en}:$msg_key" in
        zh:wizard_title) printf '%s' 'Cloudflare 双栈 DDNS 首次运行配置' ;;
        zh:token_prompt) printf '%s' '请输入 Cloudflare API Token（输入内容不会显示）' ;;
        zh:zone_prompt) printf '%s' '请输入根域名 Zone（例如 example.com）' ;;
        zh:ip_mode_prompt) printf '%s' '请选择需要自动更新的网络类型' ;;
        zh:dual_stack_option) printf '%s' 'IPv4 + IPv6（推荐）' ;;
        zh:ipv4_only_option) printf '%s' '仅 IPv4' ;;
        zh:ipv6_only_option) printf '%s' '仅 IPv6' ;;
        zh:record_ipv4_prompt) printf '%s' '请输入 A 记录完整域名（例如 home.example.com）' ;;
        zh:record_ipv6_prompt) printf '%s' '请输入 AAAA 记录完整域名' ;;
        zh:proxied_ipv4_prompt) printf '%s' '如果 A 记录不存在，创建时是否启用 Cloudflare 代理（橙云）？' ;;
        zh:proxied_ipv6_prompt) printf '%s' '如果 AAAA 记录不存在，创建时是否启用 Cloudflare 代理（橙云）？' ;;
        zh:dns_only_option) printf '%s' '关闭代理（灰云，推荐）' ;;
        zh:proxied_option) printf '%s' '启用代理（橙云）' ;;
        zh:menu_invalid) printf '%s' '请输入菜单中的数字。' ;;
        zh:ipv4_endpoint_prompt) printf '%s' '请输入 IPv4 检测网址（直接回车使用 ip.sb）' ;;
        zh:ipv6_endpoint_prompt) printf '%s' '请输入 IPv6 检测网址（直接回车使用 ip.sb）' ;;
        zh:invalid_url) printf '%s' '检测网址必须是有效的 http:// 或 https:// 地址。' ;;
        zh:required) printf '%s' '输入不能为空，请重试。' ;;
        zh:invalid_dns) printf '%s' '域名格式无效，请重试。' ;;
        zh:outside_zone) printf '%s' '记录名必须属于所填写的 Zone。' ;;
        zh:config_saved) printf '%s' '配置已安全保存到' ;;
        zh:missing_config) printf '%s' '配置文件不存在，且当前不是交互式终端。请先运行 --configure。' ;;
        zh:config_dir_missing) printf '%s' '配置文件所在目录不存在' ;;
        zh:config_symlink) printf '%s' '为安全起见，拒绝覆盖符号链接配置文件' ;;
        zh:config_write_failed) printf '%s' '无法写入配置文件' ;;
        zh:missing_command) printf '%s' '缺少必要命令' ;;
        zh:invalid_boolean) printf '%s' '配置中的布尔值无效' ;;
        zh:invalid_config) printf '%s' '配置不完整或无效，请运行 --configure。' ;;
        zh:start) printf '%s' '开始 Cloudflare 双栈 DDNS 更新。' ;;
        zh:query_zone) printf '%s' '正在查询 Zone ID' ;;
        zh:zone_not_found) printf '%s' '找不到活动 Zone；请检查域名和 Token 的 Zone Read 权限。' ;;
        zh:multiple_zones) printf '%s' '查询到多个同名 Zone，无法安全选择。' ;;
        zh:fetch_ipv4) printf '%s' '正在获取公网 IPv4 地址。' ;;
        zh:fetch_ipv6) printf '%s' '正在获取公网 IPv6 地址。' ;;
        zh:ip_fetch_failed) printf '%s' '无法获取公网 IP 地址' ;;
        zh:invalid_ip) printf '%s' 'IP 查询服务返回了无效地址' ;;
        zh:query_record) printf '%s' '正在查询 DNS 记录' ;;
        zh:record_not_found) printf '%s' '找不到对应记录，且配置已禁止自动创建。' ;;
        zh:create) printf '%s' '记录不存在，正在自动创建' ;;
        zh:created) printf '%s' '记录创建成功' ;;
        zh:create_verify_failed) printf '%s' 'API 返回成功，但新记录结果校验失败。' ;;
        zh:multiple_records) printf '%s' '找到多个完全匹配的记录，拒绝自动选择。' ;;
        zh:unchanged) printf '%s' 'IP 未变化，跳过更新' ;;
        zh:update) printf '%s' '正在更新记录' ;;
        zh:updated) printf '%s' '记录更新成功' ;;
        zh:transport_error) printf '%s' '连接 Cloudflare API 失败' ;;
        zh:invalid_json) printf '%s' 'Cloudflare API 返回的不是有效 JSON。' ;;
        zh:api_error) printf '%s' 'Cloudflare API 请求失败' ;;
        zh:update_verify_failed) printf '%s' 'API 返回成功，但更新结果校验失败。' ;;
        zh:proxied_changed) printf '%s' '检测到 proxied 状态意外改变。' ;;
        zh:complete) printf '%s' '所有已启用记录均已处理完成。' ;;
        zh:partial_failure) printf '%s' '一个或多个记录处理失败。' ;;

        ja:wizard_title) printf '%s' 'Cloudflare デュアルスタック DDNS 初回設定' ;;
        ja:token_prompt) printf '%s' 'Cloudflare API Token を入力してください（入力内容は表示されません）' ;;
        ja:zone_prompt) printf '%s' 'ルート Zone を入力してください（例: example.com）' ;;
        ja:ip_mode_prompt) printf '%s' '自動更新するネットワークを選択してください' ;;
        ja:dual_stack_option) printf '%s' 'IPv4 + IPv6（推奨）' ;;
        ja:ipv4_only_option) printf '%s' 'IPv4 のみ' ;;
        ja:ipv6_only_option) printf '%s' 'IPv6 のみ' ;;
        ja:record_ipv4_prompt) printf '%s' 'A レコードの完全修飾ドメイン名を入力してください（例: home.example.com）' ;;
        ja:record_ipv6_prompt) printf '%s' 'AAAA レコードの完全修飾ドメイン名を入力してください' ;;
        ja:proxied_ipv4_prompt) printf '%s' 'A レコードがない場合、作成時に Cloudflare プロキシ（オレンジ雲）を有効にしますか？' ;;
        ja:proxied_ipv6_prompt) printf '%s' 'AAAA レコードがない場合、作成時に Cloudflare プロキシ（オレンジ雲）を有効にしますか？' ;;
        ja:dns_only_option) printf '%s' 'プロキシなし（DNS のみ、推奨）' ;;
        ja:proxied_option) printf '%s' 'プロキシあり（オレンジ雲）' ;;
        ja:menu_invalid) printf '%s' 'メニューの番号を入力してください。' ;;
        ja:ipv4_endpoint_prompt) printf '%s' 'IPv4 確認 URL を入力してください（Enter で ip.sb）' ;;
        ja:ipv6_endpoint_prompt) printf '%s' 'IPv6 確認 URL を入力してください（Enter で ip.sb）' ;;
        ja:invalid_url) printf '%s' '確認 URL は有効な http:// または https:// URL である必要があります。' ;;
        ja:required) printf '%s' '入力は必須です。もう一度入力してください。' ;;
        ja:invalid_dns) printf '%s' 'ドメイン名の形式が正しくありません。' ;;
        ja:outside_zone) printf '%s' 'レコード名は指定した Zone 内である必要があります。' ;;
        ja:config_saved) printf '%s' '設定を安全に保存しました:' ;;
        ja:missing_config) printf '%s' '設定ファイルがなく、対話端末でもありません。先に --configure を実行してください。' ;;
        ja:config_dir_missing) printf '%s' '設定ファイルの親ディレクトリが存在しません' ;;
        ja:config_symlink) printf '%s' '安全のため、シンボリックリンクの設定ファイルは上書きしません' ;;
        ja:config_write_failed) printf '%s' '設定ファイルを書き込めません' ;;
        ja:missing_command) printf '%s' '必要なコマンドがありません' ;;
        ja:invalid_boolean) printf '%s' '設定内の真偽値が無効です' ;;
        ja:invalid_config) printf '%s' '設定が不完全または無効です。--configure を実行してください。' ;;
        ja:start) printf '%s' 'Cloudflare デュアルスタック DDNS 更新を開始します。' ;;
        ja:query_zone) printf '%s' 'Zone ID を検索しています' ;;
        ja:zone_not_found) printf '%s' '有効な Zone が見つかりません。Zone 名と Token の Zone Read 権限を確認してください。' ;;
        ja:multiple_zones) printf '%s' '同名の Zone が複数見つかったため、安全に選択できません。' ;;
        ja:fetch_ipv4) printf '%s' 'グローバル IPv4 アドレスを取得しています。' ;;
        ja:fetch_ipv6) printf '%s' 'グローバル IPv6 アドレスを取得しています。' ;;
        ja:ip_fetch_failed) printf '%s' 'グローバル IP アドレスを取得できません' ;;
        ja:invalid_ip) printf '%s' 'IP 確認サービスから無効なアドレスが返されました' ;;
        ja:query_record) printf '%s' 'DNS レコードを検索しています' ;;
        ja:record_not_found) printf '%s' '対象レコードがなく、自動作成は設定で無効になっています。' ;;
        ja:create) printf '%s' 'レコードがないため、自動作成しています' ;;
        ja:created) printf '%s' 'レコードを作成しました' ;;
        ja:create_verify_failed) printf '%s' 'API は成功を返しましたが、新規レコードの結果を検証できません。' ;;
        ja:multiple_records) printf '%s' '完全一致するレコードが複数あるため、自動選択を中止します。' ;;
        ja:unchanged) printf '%s' 'IP は変更されていないため、更新を省略します' ;;
        ja:update) printf '%s' 'レコードを更新しています' ;;
        ja:updated) printf '%s' 'レコードを更新しました' ;;
        ja:transport_error) printf '%s' 'Cloudflare API に接続できません' ;;
        ja:invalid_json) printf '%s' 'Cloudflare API から有効な JSON が返されませんでした。' ;;
        ja:api_error) printf '%s' 'Cloudflare API リクエストが失敗しました' ;;
        ja:update_verify_failed) printf '%s' 'API は成功を返しましたが、更新結果を検証できません。' ;;
        ja:proxied_changed) printf '%s' 'proxied 状態が予期せず変更されました。' ;;
        ja:complete) printf '%s' '有効なレコードをすべて処理しました。' ;;
        ja:partial_failure) printf '%s' '1 件以上のレコード処理に失敗しました。' ;;

        en:wizard_title) printf '%s' 'Cloudflare dual-stack DDNS first-run setup' ;;
        en:token_prompt) printf '%s' 'Enter the Cloudflare API Token (input is hidden)' ;;
        en:zone_prompt) printf '%s' 'Enter the root Zone (for example, example.com)' ;;
        en:ip_mode_prompt) printf '%s' 'Choose which network type to update automatically' ;;
        en:dual_stack_option) printf '%s' 'IPv4 + IPv6 (recommended)' ;;
        en:ipv4_only_option) printf '%s' 'IPv4 only' ;;
        en:ipv6_only_option) printf '%s' 'IPv6 only' ;;
        en:record_ipv4_prompt) printf '%s' 'Enter the fully qualified A record name (for example, home.example.com)' ;;
        en:record_ipv6_prompt) printf '%s' 'Enter the fully qualified AAAA record name' ;;
        en:proxied_ipv4_prompt) printf '%s' 'If the A record is missing, enable Cloudflare proxy (orange cloud) when creating it?' ;;
        en:proxied_ipv6_prompt) printf '%s' 'If the AAAA record is missing, enable Cloudflare proxy (orange cloud) when creating it?' ;;
        en:dns_only_option) printf '%s' 'DNS only (recommended)' ;;
        en:proxied_option) printf '%s' 'Proxied (orange cloud)' ;;
        en:menu_invalid) printf '%s' 'Enter a number shown in the menu.' ;;
        en:ipv4_endpoint_prompt) printf '%s' 'Enter the IPv4 discovery URL (press Enter for ip.sb)' ;;
        en:ipv6_endpoint_prompt) printf '%s' 'Enter the IPv6 discovery URL (press Enter for ip.sb)' ;;
        en:invalid_url) printf '%s' 'The discovery URL must be a valid http:// or https:// URL.' ;;
        en:required) printf '%s' 'A value is required. Please try again.' ;;
        en:invalid_dns) printf '%s' 'The domain name is invalid. Please try again.' ;;
        en:outside_zone) printf '%s' 'The record name must be inside the configured Zone.' ;;
        en:config_saved) printf '%s' 'Configuration was saved securely to' ;;
        en:missing_config) printf '%s' 'The config file is missing and this is not an interactive terminal. Run --configure first.' ;;
        en:config_dir_missing) printf '%s' 'The config file parent directory does not exist' ;;
        en:config_symlink) printf '%s' 'Refusing to overwrite a symlinked config file for safety' ;;
        en:config_write_failed) printf '%s' 'Cannot write the config file' ;;
        en:missing_command) printf '%s' 'Required command is missing' ;;
        en:invalid_boolean) printf '%s' 'Invalid boolean value in the config' ;;
        en:invalid_config) printf '%s' 'The configuration is incomplete or invalid. Run --configure.' ;;
        en:start) printf '%s' 'Starting Cloudflare dual-stack DDNS update.' ;;
        en:query_zone) printf '%s' 'Looking up the Zone ID' ;;
        en:zone_not_found) printf '%s' 'No active Zone was found. Check the Zone name and the Token Zone Read permission.' ;;
        en:multiple_zones) printf '%s' 'Multiple Zones matched; refusing to choose one automatically.' ;;
        en:fetch_ipv4) printf '%s' 'Discovering the public IPv4 address.' ;;
        en:fetch_ipv6) printf '%s' 'Discovering the public IPv6 address.' ;;
        en:ip_fetch_failed) printf '%s' 'Could not discover the public IP address' ;;
        en:invalid_ip) printf '%s' 'The IP discovery service returned an invalid address' ;;
        en:query_record) printf '%s' 'Looking up the DNS record' ;;
        en:record_not_found) printf '%s' 'The record was not found, and automatic creation is disabled in the config.' ;;
        en:create) printf '%s' 'The record is missing; creating it automatically' ;;
        en:created) printf '%s' 'Record created successfully' ;;
        en:create_verify_failed) printf '%s' 'The API returned success, but the new record could not be verified.' ;;
        en:multiple_records) printf '%s' 'Multiple exact records matched; refusing to choose automatically.' ;;
        en:unchanged) printf '%s' 'The IP is unchanged; skipping the update' ;;
        en:update) printf '%s' 'Updating the record' ;;
        en:updated) printf '%s' 'Record updated successfully' ;;
        en:transport_error) printf '%s' 'Could not connect to the Cloudflare API' ;;
        en:invalid_json) printf '%s' 'The Cloudflare API returned invalid JSON.' ;;
        en:api_error) printf '%s' 'The Cloudflare API request failed' ;;
        en:update_verify_failed) printf '%s' 'The API returned success, but result verification failed.' ;;
        en:proxied_changed) printf '%s' 'The proxied state changed unexpectedly.' ;;
        en:complete) printf '%s' 'All enabled records were processed successfully.' ;;
        en:partial_failure) printf '%s' 'One or more record updates failed.' ;;
        *) printf '%s' "$msg_key" ;;
    esac
}

log()
{
    log_level=$1
    shift
    printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$log_level" "$*" >&2
}

choose_language()
{
    while :; do
        printf '\n请选择显示语言 / Select display language / 表示言語を選択してください\n' >&2
        printf '  1) 中文\n  2) English\n  3) 日本語\n> ' >&2
        IFS= read -r language_choice || exit 1
        case "$language_choice" in
            1|zh|ZH|中文) UI_LANGUAGE='zh'; return 0 ;;
            2|en|EN|English|english) UI_LANGUAGE='en'; return 0 ;;
            3|ja|JA|日本語) UI_LANGUAGE='ja'; return 0 ;;
            *) printf '%s\n' '请输入 1、2 或 3 / Enter 1, 2, or 3 / 1、2、3 のいずれかを入力してください' >&2 ;;
        esac
    done
}

prompt_value()
{
    prompt_text=$1
    prompt_default=${2-}
    prompt_secret=${3-false}

    if [ -n "$prompt_default" ]; then
        printf '%s [%s]: ' "$prompt_text" "$prompt_default" >&2
    else
        printf '%s: ' "$prompt_text" >&2
    fi

    if [ "$prompt_secret" = 'true' ] && [ -t 0 ] && command -v stty >/dev/null 2>&1; then
        TTY_STATE=$(stty -g 2>/dev/null || true)
        stty -echo 2>/dev/null || true
        IFS= read -r PROMPT_RESULT || {
            if [ -n "$TTY_STATE" ]; then stty "$TTY_STATE" 2>/dev/null || true; fi
            TTY_STATE=''
            return 1
        }
        if [ -n "$TTY_STATE" ]; then stty "$TTY_STATE" 2>/dev/null || true; fi
        TTY_STATE=''
        printf '\n' >&2
    else
        IFS= read -r PROMPT_RESULT || return 1
    fi

    if [ -z "$PROMPT_RESULT" ] && [ -n "$prompt_default" ]; then
        PROMPT_RESULT=$prompt_default
    fi
    return 0
}

choose_ip_mode()
{
    while :; do
        printf '\n%s\n' "$(msg ip_mode_prompt)" >&2
        printf '  1) %s\n  2) %s\n  3) %s\n> ' \
            "$(msg dual_stack_option)" \
            "$(msg ipv4_only_option)" \
            "$(msg ipv6_only_option)" >&2
        IFS= read -r ip_mode_choice || return 1
        case "$ip_mode_choice" in
            ''|1) ENABLE_IPV4='true'; ENABLE_IPV6='true'; return 0 ;;
            2) ENABLE_IPV4='true'; ENABLE_IPV6='false'; return 0 ;;
            3) ENABLE_IPV4='false'; ENABLE_IPV6='true'; return 0 ;;
            *) log WARN "$(msg menu_invalid)" ;;
        esac
    done
}

choose_proxy_mode()
{
    proxy_prompt=$1
    while :; do
        printf '\n%s\n' "$proxy_prompt" >&2
        printf '  1) %s\n  2) %s\n> ' \
            "$(msg dns_only_option)" \
            "$(msg proxied_option)" >&2
        IFS= read -r proxy_mode_choice || return 1
        case "$proxy_mode_choice" in
            ''|1) PROXY_MENU_RESULT='false'; return 0 ;;
            2) PROXY_MENU_RESULT='true'; return 0 ;;
            *) log WARN "$(msg menu_invalid)" ;;
        esac
    done
}

valid_dns_name()
{
    dns_name=$1
    case "$dns_name" in
        ''|.*|*.|*..*|*[!A-Za-z0-9._-]*) return 1 ;;
    esac
    [ "${#dns_name}" -le 253 ] || return 1

    old_ifs=$IFS
    IFS='.'
    for dns_label in $dns_name; do
        case "$dns_label" in
            ''|-*|*-) IFS=$old_ifs; return 1 ;;
        esac
        [ "${#dns_label}" -le 63 ] || { IFS=$old_ifs; return 1; }
    done
    IFS=$old_ifs
    return 0
}

record_is_in_zone()
{
    record_lower=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    zone_lower=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')
    [ "$record_lower" = "$zone_lower" ] && return 0
    case "$record_lower" in
        *."$zone_lower") return 0 ;;
        *) return 1 ;;
    esac
}

valid_http_url()
{
    case "$1" in
        http://*|https://*) ;;
        *) return 1 ;;
    esac
    case "$1" in
        *[[:space:]]*) return 1 ;;
    esac
    return 0
}

write_config()
{
    case "$CONFIG_FILE" in
        */*) config_dir=${CONFIG_FILE%/*} ;;
        *) config_dir='.' ;;
    esac

    if [ ! -d "$config_dir" ]; then
        log ERROR "$(msg config_dir_missing): $config_dir"
        return 1
    fi
    if [ -L "$CONFIG_FILE" ]; then
        log ERROR "$(msg config_symlink): $CONFIG_FILE"
        return 1
    fi

    umask 077
    CONFIG_TEMP_FILE=$(mktemp "${CONFIG_FILE}.tmp.XXXXXX") || {
        log ERROR "$(msg config_write_failed): $CONFIG_FILE"
        return 1
    }

    {
        printf '# Generated by %s %s\n' "$PROGRAM_NAME" "$PROGRAM_VERSION"
        printf 'UI_LANGUAGE=%s\n' "$UI_LANGUAGE"
        printf 'CF_API_TOKEN=%s\n' "$CF_API_TOKEN"
        printf 'CF_ZONE_NAME=%s\n' "$CF_ZONE_NAME"
        printf 'ENABLE_IPV4=%s\n' "$ENABLE_IPV4"
        printf 'ENABLE_IPV6=%s\n' "$ENABLE_IPV6"
        printf 'CREATE_MISSING_RECORDS=%s\n' "$CREATE_MISSING_RECORDS"
        printf 'PROXIED_IPV4=%s\n' "$PROXIED_IPV4"
        printf 'PROXIED_IPV6=%s\n' "$PROXIED_IPV6"
        printf 'CF_RECORD_NAME_IPV4=%s\n' "$CF_RECORD_NAME_IPV4"
        printf 'CF_RECORD_NAME_IPV6=%s\n' "$CF_RECORD_NAME_IPV6"
        printf 'IPV4_ENDPOINT=%s\n' "$IPV4_ENDPOINT"
        printf 'IPV6_ENDPOINT=%s\n' "$IPV6_ENDPOINT"
        printf 'CURL_CONNECT_TIMEOUT=%s\n' "$CURL_CONNECT_TIMEOUT"
        printf 'CURL_MAX_TIME=%s\n' "$CURL_MAX_TIME"
        printf 'FORCE_UPDATE=%s\n' "$FORCE_UPDATE"
    } > "$CONFIG_TEMP_FILE" || {
        log ERROR "$(msg config_write_failed): $CONFIG_FILE"
        return 1
    }

    chmod 600 "$CONFIG_TEMP_FILE" || return 1
    mv -f -- "$CONFIG_TEMP_FILE" "$CONFIG_FILE" || {
        log ERROR "$(msg config_write_failed): $CONFIG_FILE"
        return 1
    }
    CONFIG_TEMP_FILE=''
    log INFO "$(msg config_saved) $CONFIG_FILE"
}

run_wizard()
{
    if [ -n "$LANGUAGE_OVERRIDE" ]; then
        UI_LANGUAGE=$LANGUAGE_OVERRIDE
    else
        choose_language
    fi
    printf '\n=== %s ===\n\n' "$(msg wizard_title)" >&2

    while :; do
        prompt_value "$(msg token_prompt)" '' 'true' || exit 1
        CF_API_TOKEN=$PROMPT_RESULT
        if [ -n "$CF_API_TOKEN" ]; then break; fi
        log WARN "$(msg required)"
    done

    while :; do
        prompt_value "$(msg zone_prompt)" '' 'false' || exit 1
        CF_ZONE_NAME=$PROMPT_RESULT
        if ! valid_dns_name "$CF_ZONE_NAME"; then
            log WARN "$(msg invalid_dns)"
            continue
        fi
        break
    done

    choose_ip_mode || exit 1

    CF_RECORD_NAME_IPV4=''
    if [ "$ENABLE_IPV4" = 'true' ]; then
        while :; do
            prompt_value "$(msg record_ipv4_prompt)" '' 'false' || exit 1
            CF_RECORD_NAME_IPV4=$PROMPT_RESULT
            if ! valid_dns_name "$CF_RECORD_NAME_IPV4"; then
                log WARN "$(msg invalid_dns)"
                continue
            fi
            if ! record_is_in_zone "$CF_RECORD_NAME_IPV4" "$CF_ZONE_NAME"; then
                log WARN "$(msg outside_zone)"
                continue
            fi
            break
        done
    fi

    CF_RECORD_NAME_IPV6=''
    if [ "$ENABLE_IPV6" = 'true' ]; then
        while :; do
            prompt_value "$(msg record_ipv6_prompt)" "$CF_RECORD_NAME_IPV4" 'false' || exit 1
            CF_RECORD_NAME_IPV6=$PROMPT_RESULT
            if ! valid_dns_name "$CF_RECORD_NAME_IPV6"; then
                log WARN "$(msg invalid_dns)"
                continue
            fi
            if ! record_is_in_zone "$CF_RECORD_NAME_IPV6" "$CF_ZONE_NAME"; then
                log WARN "$(msg outside_zone)"
                continue
            fi
            break
        done
    fi

    PROXIED_IPV4='false'
    if [ "$ENABLE_IPV4" = 'true' ]; then
        choose_proxy_mode "$(msg proxied_ipv4_prompt)" || exit 1
        PROXIED_IPV4=$PROXY_MENU_RESULT
    fi

    PROXIED_IPV6='false'
    if [ "$ENABLE_IPV6" = 'true' ]; then
        choose_proxy_mode "$(msg proxied_ipv6_prompt)" || exit 1
        PROXIED_IPV6=$PROXY_MENU_RESULT
    fi

    if [ "$ENABLE_IPV4" = 'true' ]; then
        while :; do
            prompt_value "$(msg ipv4_endpoint_prompt)" "$IPV4_ENDPOINT" 'false' || exit 1
            IPV4_ENDPOINT=$PROMPT_RESULT
            if valid_http_url "$IPV4_ENDPOINT"; then break; fi
            log WARN "$(msg invalid_url)"
        done
    fi

    if [ "$ENABLE_IPV6" = 'true' ]; then
        while :; do
            prompt_value "$(msg ipv6_endpoint_prompt)" "$IPV6_ENDPOINT" 'false' || exit 1
            IPV6_ENDPOINT=$PROMPT_RESULT
            if valid_http_url "$IPV6_ENDPOINT"; then break; fi
            log WARN "$(msg invalid_url)"
        done
    fi

    write_config
}

load_config()
{
    while IFS= read -r config_line || [ -n "$config_line" ]; do
        config_line=$(printf '%s' "$config_line" | tr -d '\r')
        case "$config_line" in
            ''|'#'*) continue ;;
            *=*) ;;
            *) continue ;;
        esac
        config_key=${config_line%%=*}
        config_value=${config_line#*=}
        case "$config_key" in
            UI_LANGUAGE) UI_LANGUAGE=$config_value ;;
            CF_API_TOKEN) CF_API_TOKEN=$config_value ;;
            CF_ZONE_NAME) CF_ZONE_NAME=$config_value ;;
            ENABLE_IPV4) ENABLE_IPV4=$config_value ;;
            ENABLE_IPV6) ENABLE_IPV6=$config_value ;;
            CREATE_MISSING_RECORDS) CREATE_MISSING_RECORDS=$config_value ;;
            PROXIED_IPV4) PROXIED_IPV4=$config_value ;;
            PROXIED_IPV6) PROXIED_IPV6=$config_value ;;
            CF_RECORD_NAME_IPV4) CF_RECORD_NAME_IPV4=$config_value ;;
            CF_RECORD_NAME_IPV6) CF_RECORD_NAME_IPV6=$config_value ;;
            IPV4_ENDPOINT) IPV4_ENDPOINT=$config_value ;;
            IPV6_ENDPOINT) IPV6_ENDPOINT=$config_value ;;
            CURL_CONNECT_TIMEOUT) CURL_CONNECT_TIMEOUT=$config_value ;;
            CURL_MAX_TIME) CURL_MAX_TIME=$config_value ;;
            FORCE_UPDATE) FORCE_UPDATE=$config_value ;;
        esac
    done < "$CONFIG_FILE"
}

if [ "$CONFIGURE_MODE" = 'true' ] || [ ! -f "$CONFIG_FILE" ]; then
    if [ ! -t 0 ]; then
        UI_LANGUAGE=${LANGUAGE_OVERRIDE:-en}
        [ -n "$UI_LANGUAGE" ] || UI_LANGUAGE='en'
        log ERROR "$(msg missing_config) [$CONFIG_FILE]"
        exit 1
    fi
    run_wizard || exit 1
else
    load_config
fi

if [ -n "$LANGUAGE_OVERRIDE" ]; then UI_LANGUAGE=$LANGUAGE_OVERRIDE; fi
if [ -n "$IPV4_ENDPOINT_OVERRIDE" ]; then IPV4_ENDPOINT=$IPV4_ENDPOINT_OVERRIDE; fi
if [ -n "$IPV6_ENDPOINT_OVERRIDE" ]; then IPV6_ENDPOINT=$IPV6_ENDPOINT_OVERRIDE; fi
case "$UI_LANGUAGE" in zh|en|ja) ;; *) UI_LANGUAGE='en' ;; esac

normalize_boolean()
{
    boolean_value=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$boolean_value" in
        true|yes|y|1) printf '%s' 'true' ;;
        false|no|n|0) printf '%s' 'false' ;;
        *) return 1 ;;
    esac
}

ENABLE_IPV4=$(normalize_boolean "$ENABLE_IPV4") || {
    log ERROR "$(msg invalid_boolean): ENABLE_IPV4"
    exit 1
}
ENABLE_IPV6=$(normalize_boolean "$ENABLE_IPV6") || {
    log ERROR "$(msg invalid_boolean): ENABLE_IPV6"
    exit 1
}
CREATE_MISSING_RECORDS=$(normalize_boolean "$CREATE_MISSING_RECORDS") || {
    log ERROR "$(msg invalid_boolean): CREATE_MISSING_RECORDS"
    exit 1
}
PROXIED_IPV4=$(normalize_boolean "$PROXIED_IPV4") || {
    log ERROR "$(msg invalid_boolean): PROXIED_IPV4"
    exit 1
}
PROXIED_IPV6=$(normalize_boolean "$PROXIED_IPV6") || {
    log ERROR "$(msg invalid_boolean): PROXIED_IPV6"
    exit 1
}
FORCE_UPDATE=$(normalize_boolean "$FORCE_UPDATE") || {
    log ERROR "$(msg invalid_boolean): FORCE_UPDATE"
    exit 1
}

if [ "$IPV4_ONLY_MODE" = 'true' ]; then
    ENABLE_IPV4='true'
    ENABLE_IPV6='false'
fi
if [ "$IPV6_ONLY_MODE" = 'true' ]; then
    ENABLE_IPV4='false'
    ENABLE_IPV6='true'
fi
if [ "$FORCE_MODE" = 'true' ]; then FORCE_UPDATE='true'; fi

validate_runtime_config()
{
    [ -n "$CF_API_TOKEN" ] || return 1
    valid_dns_name "$CF_ZONE_NAME" || return 1
    if [ "$ENABLE_IPV4" = 'true' ]; then
        valid_dns_name "$CF_RECORD_NAME_IPV4" || return 1
        record_is_in_zone "$CF_RECORD_NAME_IPV4" "$CF_ZONE_NAME" || return 1
        valid_http_url "$IPV4_ENDPOINT" || return 1
    fi
    if [ "$ENABLE_IPV6" = 'true' ]; then
        valid_dns_name "$CF_RECORD_NAME_IPV6" || return 1
        record_is_in_zone "$CF_RECORD_NAME_IPV6" "$CF_ZONE_NAME" || return 1
        valid_http_url "$IPV6_ENDPOINT" || return 1
    fi
    [ "$ENABLE_IPV4" = 'true' ] || [ "$ENABLE_IPV6" = 'true' ] || return 1
    return 0
}

if ! validate_runtime_config; then
    log ERROR "$(msg invalid_config)"
    exit 1
fi

for required_command in curl jq mktemp awk grep tr date; do
    if ! command -v "$required_command" >/dev/null 2>&1; then
        log ERROR "$(msg missing_command): $required_command"
        exit 1
    fi
done

RESPONSE_FILE=$(mktemp "${TMPDIR:-/tmp}/cloudflare-ddns-response.XXXXXX") || exit 1

show_api_error()
{
    api_details=$(printf '%s' "$CF_RESPONSE" | jq -r '
        if ((.errors // []) | length) > 0 then
            .errors[] | "[\(.code // "unknown")] \(.message // "unknown error")"
        else
            empty
        end
    ' 2>/dev/null || true)
    if [ -n "$api_details" ]; then
        printf '%s\n' "$api_details" >&2
    fi
}

validate_api_response()
{
    case "$CF_HTTP_CODE" in
        2??) ;;
        *)
            log ERROR "$(msg api_error) (HTTP $CF_HTTP_CODE)"
            show_api_error
            return 1
            ;;
    esac

    if ! printf '%s' "$CF_RESPONSE" | jq -e . >/dev/null 2>&1; then
        log ERROR "$(msg invalid_json)"
        return 1
    fi
    if ! printf '%s' "$CF_RESPONSE" | jq -e '.success == true' >/dev/null 2>&1; then
        log ERROR "$(msg api_error) (HTTP $CF_HTTP_CODE)"
        show_api_error
        return 1
    fi
    return 0
}

cf_get()
{
    cf_get_url=$1
    shift
    : > "$RESPONSE_FILE"
    CF_HTTP_CODE=$(curl -sS \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        --request GET \
        --get "$cf_get_url" \
        --header "Authorization: Bearer $CF_API_TOKEN" \
        --header 'Accept: application/json' \
        --output "$RESPONSE_FILE" \
        --write-out '%{http_code}' \
        "$@") || {
            log ERROR "$(msg transport_error)"
            return 1
        }
    CF_RESPONSE=$(cat "$RESPONSE_FILE")
    validate_api_response
}

cf_patch()
{
    cf_patch_url=$1
    cf_patch_data=$2
    : > "$RESPONSE_FILE"
    CF_HTTP_CODE=$(curl -sS \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        --request PATCH \
        "$cf_patch_url" \
        --header "Authorization: Bearer $CF_API_TOKEN" \
        --header 'Accept: application/json' \
        --header 'Content-Type: application/json' \
        --data "$cf_patch_data" \
        --output "$RESPONSE_FILE" \
        --write-out '%{http_code}') || {
            log ERROR "$(msg transport_error)"
            return 1
        }
    CF_RESPONSE=$(cat "$RESPONSE_FILE")
    validate_api_response
}

cf_post()
{
    cf_post_url=$1
    cf_post_data=$2
    : > "$RESPONSE_FILE"
    CF_HTTP_CODE=$(curl -sS \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        --request POST \
        "$cf_post_url" \
        --header "Authorization: Bearer $CF_API_TOKEN" \
        --header 'Accept: application/json' \
        --header 'Content-Type: application/json' \
        --data "$cf_post_data" \
        --output "$RESPONSE_FILE" \
        --write-out '%{http_code}') || {
            log ERROR "$(msg transport_error)"
            return 1
        }
    CF_RESPONSE=$(cat "$RESPONSE_FILE")
    validate_api_response
}

find_zone_id()
{
    log INFO "$(msg query_zone): $CF_ZONE_NAME"
    if ! cf_get "$CF_API_BASE/zones" \
        --data-urlencode "name=$CF_ZONE_NAME" \
        --data-urlencode 'status=active' \
        --data-urlencode 'per_page=50'; then
        return 1
    fi

    zone_count=$(printf '%s' "$CF_RESPONSE" | jq -r --arg name "$CF_ZONE_NAME" \
        '[.result[] | select((.name | ascii_downcase) == ($name | ascii_downcase) and .status == "active")] | length') || return 1
    case "$zone_count" in
        0) log ERROR "$(msg zone_not_found)"; return 1 ;;
        1) ;;
        *) log ERROR "$(msg multiple_zones)"; return 1 ;;
    esac
    ZONE_ID=$(printf '%s' "$CF_RESPONSE" | jq -r --arg name "$CF_ZONE_NAME" \
        '.result[] | select((.name | ascii_downcase) == ($name | ascii_downcase) and .status == "active") | .id') || return 1
    [ -n "$ZONE_ID" ] && [ "$ZONE_ID" != 'null' ]
}

valid_ipv4()
{
    printf '%s\n' "$1" | awk -F. '
        BEGIN { valid = 1 }
        NF != 4 { valid = 0 }
        {
            for (i = 1; i <= 4; i++) {
                if ($i !~ /^[0-9]+$/ || $i < 0 || $i > 255) valid = 0
            }
        }
        END { exit valid ? 0 : 1 }
    '
}

valid_ipv6()
{
    case "$1" in
        *:*) ;;
        *) return 1 ;;
    esac
    printf '%s\n' "$1" | grep -Eq '^[0-9A-Fa-f:.]+$'
}

discover_ip()
{
    ip_type=$1
    ip_endpoint=$2
    if [ "$ip_type" = 'A' ]; then
        ip_family_flag='-4'
        log INFO "$(msg fetch_ipv4)"
    else
        ip_family_flag='-6'
        log INFO "$(msg fetch_ipv6)"
    fi

    discovered_ip=$(curl "$ip_family_flag" -sS \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        --user-agent "$PROGRAM_NAME/$PROGRAM_VERSION" \
        "$ip_endpoint") || {
            log ERROR "$(msg ip_fetch_failed): $ip_endpoint"
            return 1
        }
    discovered_ip=$(printf '%s' "$discovered_ip" | tr -d '[:space:]')

    if [ "$ip_type" = 'A' ]; then
        valid_ipv4 "$discovered_ip" || {
            log ERROR "$(msg invalid_ip): $discovered_ip"
            return 1
        }
    else
        valid_ipv6 "$discovered_ip" || {
            log ERROR "$(msg invalid_ip): $discovered_ip"
            return 1
        }
    fi
    printf '%s' "$discovered_ip"
}

create_record()
{
    create_type=$1
    create_name=$2
    create_ip=$3
    create_proxied=$4

    create_payload=$(jq -cn \
        --arg type "$create_type" \
        --arg name "$create_name" \
        --arg content "$create_ip" \
        --argjson proxied "$create_proxied" \
        '{type: $type, name: $name, content: $content, ttl: 1, proxied: $proxied}') || return 1

    log INFO "$(msg create): $create_type $create_name ($create_ip, proxied=$create_proxied)"
    if ! cf_post "$CF_API_BASE/zones/$ZONE_ID/dns_records" "$create_payload"; then
        return 1
    fi

    if ! printf '%s' "$CF_RESPONSE" | jq -e \
        --arg type "$create_type" \
        --arg name "$create_name" \
        --arg content "$create_ip" \
        --argjson proxied "$create_proxied" \
        '.result.type == $type and
         ((.result.name | ascii_downcase) == ($name | ascii_downcase)) and
         .result.content == $content and
         .result.proxied == $proxied' >/dev/null 2>&1; then
        log ERROR "$create_type $create_name: $(msg create_verify_failed)"
        return 1
    fi

    log INFO "$(msg created): $create_type $create_name -> $create_ip (proxied=$create_proxied)"
    return 0
}

update_record()
{
    record_type=$1
    record_name=$2
    ip_endpoint=$3
    create_proxied=$4

    if ! new_ip=$(discover_ip "$record_type" "$ip_endpoint"); then
        return 1
    fi

    log INFO "$(msg query_record): $record_type $record_name"
    if ! cf_get "$CF_API_BASE/zones/$ZONE_ID/dns_records" \
        --data-urlencode "type=$record_type" \
        --data-urlencode "name=$record_name" \
        --data-urlencode 'per_page=100'; then
        return 1
    fi

    record_count=$(printf '%s' "$CF_RESPONSE" | jq -r \
        --arg type "$record_type" --arg name "$record_name" \
        '[.result[] | select(.type == $type and ((.name | ascii_downcase) == ($name | ascii_downcase)))] | length') || return 1
    case "$record_count" in
        0)
            if [ "$CREATE_MISSING_RECORDS" = 'true' ]; then
                create_record "$record_type" "$record_name" "$new_ip" "$create_proxied"
                return $?
            fi
            log ERROR "$record_type $record_name: $(msg record_not_found)"
            return 1
            ;;
        1) ;;
        *) log ERROR "$record_type $record_name: $(msg multiple_records)"; return 1 ;;
    esac

    record_data=$(printf '%s' "$CF_RESPONSE" | jq -c \
        --arg type "$record_type" --arg name "$record_name" \
        '.result[] | select(.type == $type and ((.name | ascii_downcase) == ($name | ascii_downcase)))') || return 1
    record_id=$(printf '%s' "$record_data" | jq -r '.id') || return 1
    old_ip=$(printf '%s' "$record_data" | jq -r '.content') || return 1
    old_proxied=$(printf '%s' "$record_data" | jq -r '.proxied | tostring') || return 1

    if [ "$old_ip" = "$new_ip" ] && [ "$FORCE_UPDATE" != 'true' ]; then
        log INFO "$record_type $record_name: $(msg unchanged) ($new_ip, proxied=$old_proxied)"
        return 0
    fi

    update_payload=$(jq -cn --arg content "$new_ip" '{content: $content}') || return 1
    log INFO "$(msg update): $record_type $record_name ($old_ip -> $new_ip, proxied=$old_proxied)"
    if ! cf_patch "$CF_API_BASE/zones/$ZONE_ID/dns_records/$record_id" "$update_payload"; then
        return 1
    fi

    updated_ip=$(printf '%s' "$CF_RESPONSE" | jq -r '.result.content') || return 1
    updated_proxied=$(printf '%s' "$CF_RESPONSE" | jq -r '.result.proxied | tostring') || return 1
    if [ "$updated_ip" != "$new_ip" ]; then
        log ERROR "$record_type $record_name: $(msg update_verify_failed)"
        return 1
    fi
    if [ "$updated_proxied" != "$old_proxied" ]; then
        log ERROR "$record_type $record_name: $(msg proxied_changed)"
        return 1
    fi

    log INFO "$(msg updated): $record_type $record_name -> $updated_ip (proxied=$updated_proxied)"
    return 0
}

log INFO "$(msg start)"
if ! find_zone_id; then
    exit 1
fi

failure_count=0
if [ "$ENABLE_IPV4" = 'true' ]; then
    update_record 'A' "$CF_RECORD_NAME_IPV4" "$IPV4_ENDPOINT" "$PROXIED_IPV4" || failure_count=$((failure_count + 1))
fi
if [ "$ENABLE_IPV6" = 'true' ]; then
    update_record 'AAAA' "$CF_RECORD_NAME_IPV6" "$IPV6_ENDPOINT" "$PROXIED_IPV6" || failure_count=$((failure_count + 1))
fi

if [ "$failure_count" -gt 0 ]; then
    log ERROR "$(msg partial_failure)"
    exit 1
fi

log INFO "$(msg complete)"
exit 0
