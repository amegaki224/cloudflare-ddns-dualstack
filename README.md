# Cloudflare DDNS Dual-Stack

一个安装一次就能自动更新 Cloudflare IPv4/IPv6 DNS 的小工具。

One install keeps your Cloudflare IPv4/IPv6 DNS records up to date.

一度のインストールで Cloudflare の IPv4/IPv6 DNS を自動更新します。

[中文](#中文) · [English](#english) · [日本語](#日本語)

---

## 中文

### 你只要准备两样东西

1. 一个已经接入 Cloudflare 的域名，例如 `example.com`。
2. 一个 Cloudflare API Token。

创建 Token 时选择 **Edit zone DNS** 模板，并确认有以下权限：

- `Zone / DNS / Edit`
- `Zone / Zone / Read`

不需要提前创建 A 或 AAAA 记录。脚本找不到记录时会自动创建。

### 一键安装

OpenWrt（直接用 `root` 登录后复制整行）：

```sh
wget -O cloudflare-ddns-install.sh https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/install.sh && chmod +x cloudflare-ddns-install.sh && ./cloudflare-ddns-install.sh
```

Debian / Ubuntu（复制整行）：

```sh
wget -O cloudflare-ddns-install.sh https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/install.sh && chmod +x cloudflare-ddns-install.sh && sudo ./cloudflare-ddns-install.sh
```

安装器会自动完成：

- 识别 OpenWrt、Debian 或 Ubuntu；
- 使用 `apk`、`opkg` 或 `apt` 安装所需软件；
- 下载 DDNS 主脚本；
- 打开中文、English、日本語配置向导；
- 设置每 5 分钟自动运行。

运行后先选择语言，再选择：

```text
1) 智能安装或更新（推荐，保留已有配置）
2) 安装或更新，并重新配置
0) 退出
```

第一次安装选 `1`。以后想修改 Token、域名或 IPv4/IPv6 设置时，重新运行命令并选 `2`。

### 屏幕提问怎么填

| 屏幕提问 | 建议填写 |
|---|---|
| 显示语言 | 输入 `1` 选择中文 |
| API Token | 粘贴 Token，输入时不会显示 |
| 根域名 Zone | 例如 `example.com`，不要填 `home.example.com` |
| IPv4 / IPv6 菜单 | `1` 双栈、`2` 仅 IPv4、`3` 仅 IPv6；不确定选 `2` |
| A / AAAA 记录名 | 例如 `home.example.com`；两种记录可以同名 |
| Cloudflare 代理菜单 | `1` 灰云、`2` 橙云；不确定选 `1` |
| IP 检测网址 | 直接回车，默认使用 `https://api.ip.sb/ip` |

看到“所有已启用记录均已处理完成”，就安装成功了。以后无需手动运行。

### 常用操作

重新配置：

```sh
# OpenWrt
/usr/bin/cloudflare-ddns-dualstack.sh --configure

# Debian / Ubuntu
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure
```

立即运行一次：

```sh
# OpenWrt
/usr/bin/cloudflare-ddns-dualstack.sh

# Debian / Ubuntu
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh
```

Debian / Ubuntu 查看最近日志：

```sh
journalctl -u cloudflare-ddns-dualstack.service -n 50 --no-pager
```

### 它会自动做什么

- 同时支持 IPv4 `A` 和 IPv6 `AAAA`，也可以只启用其中一个。
- 使用 `curl -4` / `curl -6` 从 ip.sb 获取对应公网 IP。
- 可为 IPv4 和 IPv6 分别填写自定义 IP 检测网址。
- 自动查询 Zone ID 和 Record ID。
- 记录不存在时自动创建；已有记录保留原来的橙云/灰云状态和其他设置。
- IP 没变化时跳过更新。
- Cloudflare 出错时显示 HTTP 状态、错误代码和原因。
- API Token 保存在 `/etc/cloudflare-ddns-dualstack.conf`，文件权限为 `600`。

### 遇到问题

- `Invalid access token`：Token 填错、过期或权限不足，请重新配置。
- `No active Zone was found`：Zone 应填根域名，例如 `example.com`。
- IPv6 获取失败：设备可能没有公网 IPv6；重新配置并关闭 IPv6。
- 想再次安装：重复运行一键命令即可；已有配置默认会保留。

---

## English

### Prepare only two things

1. A domain already using Cloudflare, such as `example.com`.
2. A Cloudflare API Token.

Create the token from the **Edit zone DNS** template and make sure it has:

- `Zone / DNS / Edit`
- `Zone / Zone / Read`

You do not need to create A or AAAA records first. Missing records are created automatically.

### One-command install

OpenWrt (log in as `root`, then copy the whole line):

```sh
wget -O cloudflare-ddns-install.sh https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/install.sh && chmod +x cloudflare-ddns-install.sh && ./cloudflare-ddns-install.sh
```

Debian / Ubuntu (copy the whole line):

```sh
wget -O cloudflare-ddns-install.sh https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/install.sh && chmod +x cloudflare-ddns-install.sh && sudo ./cloudflare-ddns-install.sh
```

The installer detects the system, installs dependencies, downloads the updater, starts the Chinese/English/Japanese wizard, and schedules it every five minutes.

After choosing a language, select:

```text
1) Smart install or update (recommended; keep existing settings)
2) Install or update, then reconfigure
0) Exit
```

Choose `1` for the first installation. Run the same command later and choose `2` to change the token, domains, or IP settings.

### What to enter

| Question | Recommended answer |
|---|---|
| Display language | Enter `2` for English |
| API Token | Paste the token; it stays hidden |
| Root Zone | For example `example.com`, not `home.example.com` |
| IPv4 / IPv6 menu | `1` dual stack, `2` IPv4 only, `3` IPv6 only |
| A / AAAA record name | For example `home.example.com`; both may use the same name |
| Cloudflare proxy menu | `1` DNS only, `2` proxied; choose `1` if unsure |
| IP discovery URL | Press Enter to use `https://api.ip.sb/ip` |

When “All enabled records were processed successfully” appears, setup is complete.

### Common commands

Reconfigure:

```sh
# OpenWrt
/usr/bin/cloudflare-ddns-dualstack.sh --configure

# Debian / Ubuntu
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure
```

Run now:

```sh
# OpenWrt
/usr/bin/cloudflare-ddns-dualstack.sh

# Debian / Ubuntu
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh
```

The updater supports A and AAAA independently, custom discovery URLs, automatic Zone/Record ID lookup, automatic creation of missing records, preserved proxy state for existing records, unchanged-IP skipping, and detailed Cloudflare errors.

If IPv6 discovery fails, the device probably has no public IPv6 connection. Run the wizard again and disable IPv6. Re-running the installer is safe and preserves an existing configuration by default.

---

## 日本語

### 用意するものは 2 つだけ

1. Cloudflare で管理しているドメイン（例: `example.com`）。
2. Cloudflare API Token。

Token は **Edit zone DNS** テンプレートで作成し、次の権限を確認してください。

- `Zone / DNS / Edit`
- `Zone / Zone / Read`

A / AAAA レコードを先に作る必要はありません。見つからないレコードは自動作成されます。

### ワンコマンドでインストール

OpenWrt（`root` でログインし、1 行すべてをコピー）：

```sh
wget -O cloudflare-ddns-install.sh https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/install.sh && chmod +x cloudflare-ddns-install.sh && ./cloudflare-ddns-install.sh
```

Debian / Ubuntu（1 行すべてをコピー）：

```sh
wget -O cloudflare-ddns-install.sh https://raw.githubusercontent.com/amegaki224/cloudflare-ddns-dualstack/main/install.sh && chmod +x cloudflare-ddns-install.sh && sudo ./cloudflare-ddns-install.sh
```

インストーラーは OS の判定、必要ソフトの導入、スクリプトのダウンロード、3 言語の設定ウィザード、5 分ごとの自動実行をまとめて行います。

言語を選択した後、次のメニューが表示されます。

```text
1) 自動インストールまたは更新（推奨、既存設定を保持）
2) インストールまたは更新後に再設定
0) 終了
```

初回は `1` を選択します。Token、ドメイン、IPv4/IPv6 設定を変更するときは同じコマンドを再実行し、`2` を選択します。

### 質問への入力例

| 質問 | おすすめの入力 |
|---|---|
| 表示言語 | 日本語は `3` |
| API Token | Token を貼り付けます。入力内容は表示されません |
| ルート Zone | `home.example.com` ではなく `example.com` |
| IPv4 / IPv6 メニュー | `1` デュアルスタック、`2` IPv4 のみ、`3` IPv6 のみ |
| A / AAAA レコード名 | 例: `home.example.com`。同じ名前でも構いません |
| Cloudflare プロキシ | `1` DNS のみ、`2` プロキシあり。不明なら `1` |
| IP 確認 URL | Enter で `https://api.ip.sb/ip` を使用します |

「有効なレコードをすべて処理しました」と表示されれば完了です。

### よく使う操作

再設定：

```sh
# OpenWrt
/usr/bin/cloudflare-ddns-dualstack.sh --configure

# Debian / Ubuntu
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh --configure
```

今すぐ 1 回実行：

```sh
# OpenWrt
/usr/bin/cloudflare-ddns-dualstack.sh

# Debian / Ubuntu
sudo /usr/local/bin/cloudflare-ddns-dualstack.sh
```

IPv4 A / IPv6 AAAA の個別利用、確認 URL の変更、Zone ID / Record ID の自動検索、レコードの自動作成、既存レコードのプロキシ状態維持、IP 未変更時の省略、Cloudflare エラーの詳細表示に対応しています。

IPv6 の取得に失敗する場合は、公開 IPv6 がない可能性があります。再設定して IPv6 を無効にしてください。インストーラーを再実行しても、既存設定は標準で保持されます。

---

## Advanced / 高级 / 詳細

Installer options:

```text
--reconfigure    Install and run the wizard again
--no-configure   Install without opening the wizard
--no-schedule    Install without cron/systemd scheduling
--system NAME    Force openwrt or debian detection
```

Updater options:

```text
--configure          Run the wizard again
--ipv4-only          Update only A
--ipv6-only          Update only AAAA
--force              Update even if the IP is unchanged
--language zh|en|ja  Override the saved display language
--ipv4-endpoint URL  Override the IPv4 discovery URL
--ipv6-endpoint URL  Override the IPv6 discovery URL
```

Tests are offline and never contact Cloudflare:

```sh
./tests/run.sh
./tests/install-run.sh
```

API references: [Cloudflare API Tokens](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/) · [List Zones](https://developers.cloudflare.com/api/resources/zones/methods/list/) · [List DNS Records](https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/list/) · [Create DNS Record](https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/create/) · [Update DNS Record](https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/update/) · [IP.SB API](https://ip.sb/api/)

## License

MIT
