# Cloudflare DDNS Dual-Stack

A small `/bin/sh` Cloudflare DDNS updater for IPv4 `A` and IPv6 `AAAA` records, with an interactive setup wizard in Chinese, English, and Japanese.

[中文](#中文) · [English](#english) · [日本語](#日本語)

---

## 中文

### 功能

- 同一脚本更新 IPv4 `A` 与 IPv6 `AAAA` 记录。
- 首次交互运行时先选择中文、English 或日本語，再依次引导填写 Cloudflare API Token、Zone、启用的协议和记录名。
- API Token 使用 `Authorization: Bearer` 认证，不使用 Global API Key。
- 自动查询 Zone ID 和 DNS Record ID，不需要手动复制 ID。
- 使用 `curl -4 https://api.ip.sb/ip` 与 `curl -6 https://api.ip.sb/ip` 获取公网地址。
- 只用 `PATCH` 修改记录的 `content`，保留原来的 `proxied`、TTL、注释、标签和其他设置，并在更新后校验 `proxied` 没有变化。
- 当前 IP 与 DNS 记录一致时跳过更新。
- IPv4、IPv6 可分别启用，也可使用不同的记录名。
- 一个协议更新失败时仍会尝试另一个协议，最后以非零状态报告部分失败。
- Cloudflare 返回错误时显示 HTTP 状态、错误代码和消息。
- 适配 OpenWrt、Debian、Ubuntu 等提供 POSIX 风格 `/bin/sh` 的系统。

### 准备 Cloudflare

1. 在 Cloudflare 控制台创建 API Token。建议从 **Edit zone DNS** 模板开始，并限制到目标 Zone。
2. Token 至少需要：
   - `Zone / Zone / Read`
   - `Zone / DNS / Edit`
3. 在 Cloudflare DNS 页面预先创建需要更新的 `A` 和/或 `AAAA` 记录。脚本只更新已有记录，不会自动创建记录。

### OpenWrt 安装

```sh
opkg update
opkg install curl jq ca-bundle
wget -O /usr/bin/cloudflare-ddns-dualstack.sh \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/cloudflare-ddns-dualstack.sh
chmod 755 /usr/bin/cloudflare-ddns-dualstack.sh
/usr/bin/cloudflare-ddns-dualstack.sh --configure
```

首次运行会询问：

1. 显示语言；
2. Cloudflare API Token（终端中隐藏输入）；
3. 根 Zone，例如 `example.com`；
4. 是否启用 IPv4 和 IPv6；
5. 对应的完整记录名，例如 `home.example.com`；
6. IPv4 与 IPv6 检测网址，默认均为 `https://api.ip.sb/ip`，可直接回车或分别自定义。

向导把配置保存到 `/etc/cloudflare-ddns-dualstack.conf`，权限设置为 `600`，随后立即运行一次更新。之后的 cron 或 systemd 运行直接读取已保存的语言和配置，不会等待输入。重新配置请执行：

```sh
/usr/bin/cloudflare-ddns-dualstack.sh --configure
```

### OpenWrt 定时运行

建议安装 `flock`，防止两次任务重叠：

```sh
opkg install flock
```

在 `/etc/crontabs/root` 添加：

```cron
*/5 * * * * /usr/bin/flock -n /var/run/cloudflare-ddns-dualstack.lock /usr/bin/cloudflare-ddns-dualstack.sh 2>&1 | logger -t cloudflare-ddns
```

然后重启 cron：

```sh
/etc/init.d/cron restart
```

### Debian / Ubuntu 安装和 systemd 定时器

```sh
sudo apt-get update
sudo apt-get install -y curl jq ca-certificates wget
sudo wget -O /usr/local/bin/cloudflare-ddns-dualstack.sh \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/cloudflare-ddns-dualstack.sh
sudo chmod 755 /usr/local/bin/cloudflare-ddns-dualstack.sh
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure
sudo wget -O /etc/systemd/system/cloudflare-ddns-dualstack.service \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/systemd/cloudflare-ddns-dualstack.service
sudo wget -O /etc/systemd/system/cloudflare-ddns-dualstack.timer \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/systemd/cloudflare-ddns-dualstack.timer
sudo systemctl daemon-reload
sudo systemctl enable --now cloudflare-ddns-dualstack.timer
```

查看状态与日志：

```sh
systemctl list-timers cloudflare-ddns-dualstack.timer
journalctl -u cloudflare-ddns-dualstack.service
```

### 命令行参数

```text
--configure       重新运行配置向导
--config FILE     使用其他配置文件
--ipv4-only       本次只更新 A 记录
--ipv6-only       本次只更新 AAAA 记录
--force           即使 IP 未变化也更新
--language LANG   本次覆盖显示语言：zh、en 或 ja
--ipv4-endpoint URL  本次覆盖 IPv4 检测网址
--ipv6-endpoint URL  本次覆盖 IPv6 检测网址
-h, --help        显示帮助
-V, --version     显示版本
```

真实配置文件包含 API Token，请勿提交到 GitHub。仓库中的 `cloudflare-ddns-dualstack.conf.example` 仅为不含真实凭据的示例。

---

## English

### Features

- Updates IPv4 `A` and IPv6 `AAAA` records from one script.
- On the first interactive run, asks for Chinese, English, or Japanese, then guides the user through the API Token, Zone, enabled address families, and record names.
- Authenticates with an API Token through `Authorization: Bearer`; no Global API Key is used.
- Looks up the Zone ID and DNS Record ID automatically.
- Discovers public addresses with `curl -4 https://api.ip.sb/ip` and `curl -6 https://api.ip.sb/ip`.
- Uses `PATCH` to change only record `content`, preserving `proxied`, TTL, comments, tags, and other settings. The returned `proxied` state is verified after an update.
- Skips an update when the current DNS content already matches the public IP.
- IPv4 and IPv6 can be enabled independently and can use different record names.
- If one family fails, the other is still attempted; the final exit status reports partial failure.
- Shows Cloudflare HTTP status, error code, and error message on API failures.
- Runs on OpenWrt, Debian, Ubuntu, and similar systems with a POSIX-style `/bin/sh`.

### Prepare Cloudflare

1. Create a Cloudflare API Token. The **Edit zone DNS** template is a good starting point; restrict it to the intended Zone.
2. The token needs at least:
   - `Zone / Zone / Read`
   - `Zone / DNS / Edit`
3. Create the `A` and/or `AAAA` records in Cloudflare DNS before running the script. This updater modifies existing records and does not create missing records.

### Install on OpenWrt

```sh
opkg update
opkg install curl jq ca-bundle
wget -O /usr/bin/cloudflare-ddns-dualstack.sh \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/cloudflare-ddns-dualstack.sh
chmod 755 /usr/bin/cloudflare-ddns-dualstack.sh
/usr/bin/cloudflare-ddns-dualstack.sh --configure
```

The first-run wizard asks for:

1. Display language;
2. Cloudflare API Token (hidden while typing);
3. Root Zone, such as `example.com`;
4. Whether IPv4 and IPv6 are enabled;
5. Fully qualified record names, such as `home.example.com`;
6. IPv4 and IPv6 discovery URLs. Both default to `https://api.ip.sb/ip`; press Enter to keep them or enter custom URLs independently.

The wizard saves `/etc/cloudflare-ddns-dualstack.conf` with mode `600` and immediately performs one update. Later cron or systemd runs read the saved language and settings without prompting. To change the setup, run:

```sh
/usr/bin/cloudflare-ddns-dualstack.sh --configure
```

### Schedule on OpenWrt

Install `flock` to prevent overlapping runs:

```sh
opkg install flock
```

Add this line to `/etc/crontabs/root`:

```cron
*/5 * * * * /usr/bin/flock -n /var/run/cloudflare-ddns-dualstack.lock /usr/bin/cloudflare-ddns-dualstack.sh 2>&1 | logger -t cloudflare-ddns
```

Restart cron:

```sh
/etc/init.d/cron restart
```

### Debian / Ubuntu and the systemd timer

```sh
sudo apt-get update
sudo apt-get install -y curl jq ca-certificates wget
sudo wget -O /usr/local/bin/cloudflare-ddns-dualstack.sh \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/cloudflare-ddns-dualstack.sh
sudo chmod 755 /usr/local/bin/cloudflare-ddns-dualstack.sh
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure
sudo wget -O /etc/systemd/system/cloudflare-ddns-dualstack.service \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/systemd/cloudflare-ddns-dualstack.service
sudo wget -O /etc/systemd/system/cloudflare-ddns-dualstack.timer \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/systemd/cloudflare-ddns-dualstack.timer
sudo systemctl daemon-reload
sudo systemctl enable --now cloudflare-ddns-dualstack.timer
```

Check the timer and logs:

```sh
systemctl list-timers cloudflare-ddns-dualstack.timer
journalctl -u cloudflare-ddns-dualstack.service
```

### Command-line options

```text
--configure       Run the setup wizard again
--config FILE     Use another config file
--ipv4-only       Update only the A record for this run
--ipv6-only       Update only the AAAA record for this run
--force           Update even when the IP is unchanged
--language LANG   Override display language: zh, en, or ja
--ipv4-endpoint URL  Override the IPv4 discovery URL for this run
--ipv6-endpoint URL  Override the IPv6 discovery URL for this run
-h, --help        Show help
-V, --version     Show version
```

The real config file contains the API Token and must never be committed. `cloudflare-ddns-dualstack.conf.example` contains placeholders only.

---

## 日本語

### 機能

- 1 本のスクリプトで IPv4 `A` と IPv6 `AAAA` レコードを更新します。
- 初回の対話実行時に中文、English、日本語から表示言語を選び、API Token、Zone、有効にするアドレスファミリー、レコード名を順番に設定できます。
- Global API Key ではなく、`Authorization: Bearer` の API Token 認証を使用します。
- Zone ID と DNS Record ID を自動検索します。
- `curl -4 https://api.ip.sb/ip` と `curl -6 https://api.ip.sb/ip` でグローバルアドレスを取得します。
- `PATCH` でレコードの `content` だけを変更するため、`proxied`、TTL、コメント、タグ、その他の設定を保持します。更新後に `proxied` が変わっていないことも検証します。
- DNS の内容が現在のグローバル IP と同じ場合は更新を省略します。
- IPv4 と IPv6 は個別に有効化でき、異なるレコード名も指定できます。
- 一方の更新に失敗しても、もう一方を試行し、最後に非ゼロの終了ステータスで部分失敗を通知します。
- API エラー時に Cloudflare の HTTP ステータス、エラーコード、メッセージを表示します。
- POSIX 形式の `/bin/sh` を備えた OpenWrt、Debian、Ubuntu などで動作します。

### Cloudflare の準備

1. Cloudflare API Token を作成します。**Edit zone DNS** テンプレートを利用し、対象 Zone のみに制限することを推奨します。
2. Token には最低限、次の権限が必要です。
   - `Zone / Zone / Read`
   - `Zone / DNS / Edit`
3. 実行前に Cloudflare DNS で対象の `A` または `AAAA` レコードを作成してください。このスクリプトは既存レコードを更新しますが、新規作成はしません。

### OpenWrt へのインストール

```sh
opkg update
opkg install curl jq ca-bundle
wget -O /usr/bin/cloudflare-ddns-dualstack.sh \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/cloudflare-ddns-dualstack.sh
chmod 755 /usr/bin/cloudflare-ddns-dualstack.sh
/usr/bin/cloudflare-ddns-dualstack.sh --configure
```

初回ウィザードでは次の項目を設定します。

1. 表示言語
2. Cloudflare API Token（入力中は非表示）
3. `example.com` のようなルート Zone
4. IPv4 と IPv6 を有効にするか
5. `home.example.com` のような完全修飾レコード名
6. IPv4 / IPv6 の確認 URL。初期値は両方とも `https://api.ip.sb/ip` で、Enter でそのまま使用するか個別に変更できます。

ウィザードは設定を `/etc/cloudflare-ddns-dualstack.conf` にモード `600` で保存し、そのまま 1 回更新します。以降の cron / systemd 実行では保存した言語と設定を読み込み、入力待ちになりません。再設定するには次を実行します。

```sh
/usr/bin/cloudflare-ddns-dualstack.sh --configure
```

### OpenWrt での定期実行

実行の重複を防ぐため `flock` をインストールします。

```sh
opkg install flock
```

`/etc/crontabs/root` に次の行を追加します。

```cron
*/5 * * * * /usr/bin/flock -n /var/run/cloudflare-ddns-dualstack.lock /usr/bin/cloudflare-ddns-dualstack.sh 2>&1 | logger -t cloudflare-ddns
```

cron を再起動します。

```sh
/etc/init.d/cron restart
```

### Debian / Ubuntu と systemd タイマー

```sh
sudo apt-get update
sudo apt-get install -y curl jq ca-certificates wget
sudo wget -O /usr/local/bin/cloudflare-ddns-dualstack.sh \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/cloudflare-ddns-dualstack.sh
sudo chmod 755 /usr/local/bin/cloudflare-ddns-dualstack.sh
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure
sudo wget -O /etc/systemd/system/cloudflare-ddns-dualstack.service \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/systemd/cloudflare-ddns-dualstack.service
sudo wget -O /etc/systemd/system/cloudflare-ddns-dualstack.timer \
  https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/systemd/cloudflare-ddns-dualstack.timer
sudo systemctl daemon-reload
sudo systemctl enable --now cloudflare-ddns-dualstack.timer
```

タイマーとログの確認：

```sh
systemctl list-timers cloudflare-ddns-dualstack.timer
journalctl -u cloudflare-ddns-dualstack.service
```

### コマンドラインオプション

```text
--configure       設定ウィザードを再実行
--config FILE     別の設定ファイルを使用
--ipv4-only       今回は A レコードのみ更新
--ipv6-only       今回は AAAA レコードのみ更新
--force           IP が同じでも強制更新
--language LANG   表示言語を zh、en、ja で一時指定
--ipv4-endpoint URL  今回だけ IPv4 確認 URL を変更
--ipv6-endpoint URL  今回だけ IPv6 確認 URL を変更
-h, --help        ヘルプを表示
-V, --version     バージョンを表示
```

実際の設定ファイルには API Token が含まれるため、GitHub にコミットしないでください。`cloudflare-ddns-dualstack.conf.example` はプレースホルダーだけを含む例です。

---

## Tests

The test suite uses a local curl mock and never contacts Cloudflare or IP.SB:

```sh
./tests/run.sh
```

It covers dual-stack updates, unchanged-IP skipping, per-family selection, API error reporting, missing records, and preservation of both `proxied=true` and `proxied=false`.

## API references

- [Cloudflare: List Zones](https://developers.cloudflare.com/api/resources/zones/methods/list/)
- [Cloudflare: List DNS Records](https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/list/)
- [Cloudflare: Update DNS Record](https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/edit/)
- [IP.SB API](https://ip.sb/api/)
