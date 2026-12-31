# dsq-docker-wechat (v1.3新版本无VNC)

- [旧版本v1.2](https://github.com/Shen-Chris/dsq-docker-wechat/tree/v1.2)包含vnc和nginx网页访问
- 新版本v1.3起只有网页访问，包含 **ssh隧道转发** 和 **公网 Nginx SSL + Tinyauth 2FA 授权登录** 跳转访问网页 两种方式

在 Docker 中运行官方 Linux 版微信（保留完整 **XFCE4** 桌面环境，可自行通过 `sudo dpkg -i *.deb` 扩展安装 QQ / Telegram 等应用），通过浏览器访问。

v1.3 基于 [LinuxServer Selkies (`ghcr.io/linuxserver/webtop:debian-xfce`)](https://docs.linuxserver.io/images/docker-baseimage-selkies/) 重构，解决此前 `consol/debian-xfce-vnc`（TigerVNC + noVNC）方案的核心痛点。

## 快捷导航

- **版本亮点**：[v1.3 新功能 / 修复](#v13-新功能--修复)
- **快速启动**：
  - [1. 获取镜像（拉取推荐）](#1-获取镜像) · [自构建镜像](#自构建镜像)
  - [2. 配置文件（唯一一套 `.env` + `docker-compose.yml`）](#2-配置文件) · [查看 `docker-compose.yml`](docker-compose.yml) · [查看 `.env.example`](.env.example)
  - [3. Nginx HTTPS 反向代理（重要）](#3-nginx-https-反向代理重要)
- **连接方式**：
  - [两种主要访问方式与内外网同时访问](#连接方式)
  - [1. 内网加密访问（SSH 隧道免证书）](#1-内网加密访问ssh-隧道免证书)
  - [2. 公网访问安全登录方案推荐](#2-公网访问安全登录方案推荐) · [网关安全与 2FA 说明](deploy/nginx-tinyauth/README.md)
- **使用说明**：
  - [音频与麦克风](#1-开启音频与麦克风) · [控制台分辨率与预设](#2-控制台一键屏幕适配预设pc--手机-h5--平板--车机) · [大图标大顶栏预设](#3-桌面大图标--大顶栏预设display_presetpad)
  - [雾凇拼音（Rime-ice）](#4-使用雾凇拼音rime-ice) · [扩展安装软件](#5-扩展安装-qq--telegram-等软件) · [微信外部消息提醒](#6-微信通知转发到外部浏览器弹窗--bark--webhook)
- **迁移、排错与预览**：[从 v1.1 / v1.2 迁移数据](#从-v11--v12-迁移数据) · [自构建镜像](#自构建镜像) · [常见问题](#常见问题) · [效果预览](#效果预览)

## v1.3 新功能 / 修复

| 此前问题 | v1.3 解决方案 |
| --- | --- |
| **1. 声音无法输出 / 无法使用麦克风** | 由 Selkies 内置 `pcmflux` + PulseAudio 接管，经 WebSocket 原生提供**浏览器双向音频（扬声器输出 + 按需麦克风输入）**。镜像已默认开启 `SELKIES_MICROPHONE_ENABLED=true` 与 `SELKIES_MICROPHONE_ON_START=demand`，不再使用 `module-null-sink` 空虚拟声卡。 |
| **2. RealVNC 客户端中文复制粘贴乱码** | 弃用协议受限的 TigerVNC / 5901 端口，改用 Selkies Web 客户端，原生支持 **UTF-8 中文与图片双向剪贴板**，并支持浏览器侧输入法与手机虚拟键盘。 |
| **3. 多端显示适配与控制面板体验** | 默认顶部悬浮工具栏（`SELKIES_UI_LAYOUT=wish,default,edge`），内置**一键屏幕适配预设按钮**（`PC 自适应` / `手机/Pad 宽屏 1366×768` / `小屏微信预览 1024×640` / `大屏幕 1920×1080`，可通过 `DISPLAY_PRESETS` 自定义）；默认安全 DPI 范围 `96,120,144` 防止 iPhone 3x 屏将桌面拉到 `288 DPI`；默认光标尺寸 `20` 且关闭浏览器 CSS 光标防偏移；支持 `DISPLAY_PRESET=pad` 大图标大顶栏外观预设。 |
| **4. 雾凇拼音每次重启都要手动初始化并调优先级** | 构建阶段锁定 `rime-ice` 具体 commit 并用 `rime_deployer --build` **预编译词库**到 `/defaults/rime-ice/build`；写入匹配的 `user.yaml` / `installation.yaml` 避免首次启动重复编译；预置 `fcitx5/profile`（`DefaultIM=rime`）与 `config`；首次启动 `cp -a` 初始化到 `/config/.local/share/fcitx5/rime`，重启容器不丢失词库与配置。 |
| **5. 直接映射微信目录导致 `root` 权限冲突（Issue #4 / #7）** | 遵循 LinuxServer `PUID`/`PGID` 规范（不再在 Compose 中写死 `user: "1000:1000"`）；新增防符号链接的 `init-wechat-perms` 服务，按需修正核心配置及挂载目录属主（大目录默认只修顶层，可通过 `FIX_PERMS=all` 全量修复），并检测提示旧版残留悬空软链。 |
| **6. 安全加固 & 自定义 `sudo` 密码** | 镜像默认启用**严格同源 WebSocket 校验**（`SELKIES_ALLOWED_ORIGINS=""`）并**关闭远程命令通道**（`SELKIES_COMMAND_ENABLED=false`），修复 `SELKIES_BASIC_AUTH_PASSWORD_FILE` 自动启用认证；支持 `SUDO_PASSWORD` / `SUDO_PASSWORD_FILE` / `SUDO_PASSWORD_HASH` 自定义 `sudo` 密码（启动后立即从 s6 环境变量清除），支持 `DISABLE_SUDO=true` 或 `HARDEN_DESKTOP=true` 禁用 `sudo`；推荐仅绑定 `127.0.0.1:3000` 供本机 Nginx HTTPS 反代或 SSH 隧道使用。 |
| **7. 微信通知转发到外部** | 新增被动 D-Bus 监听桥接 `dsq-notify-bridge`（零 Hook 无封号风险），默认开启**浏览器系统弹窗 + 后台标签页标题闪烁**，同时可选接入 **Bark（iOS API V2）** 与 **Webhook（`json` / `wecom` / `feishu` / `dingtalk` / `ntfy`）**，支持隐私脱敏（`NOTIFY_HIDE_CONTENT=true`）。 |

> **说明**：v1.3 起不再暴露 `5901`（VNC）和 `6901`（noVNC）端口，统一使用 **`3000`（HTTP，供 Nginx 反代 / SSH 隧道）** 与 **`3001`（HTTPS，自签名直连）**。如需继续使用旧版 VNC 客户端，请使用 `v1.1` / `main` 分支镜像。

---

## 快速启动

### 1. 获取镜像

**拉取镜像（推荐）**

GitHub Actions 会自动为 `v1.3` 分支构建并推送镜像到 GHCR，每月 1 号自动禁用缓存刷新最新微信版本；也可在仓库 **Actions → Docker → Run workflow** 手动触发更新：

```bash
docker pull ghcr.io/shen-chris/dsq-docker-wechat:v1.3
```

> 需要从源码自构建（支持国内源加速或代理构建）请跳转至 [自构建镜像](#自构建镜像)。

### 2. 配置文件

整个仓库现在只有**唯一一套**根目录 [`docker-compose.yml`](docker-compose.yml) + [`.env.example`](.env.example)，**所有模式统一只配 `AUTH_USER`、`AUTH_PASSWORD`（以及可选的 `AUTH_ENABLE_TOTP`、`SUDO_PASSWORD`），无需再配 `CUSTOM_USER` / `PASSWORD`**，只需一条 `docker compose up -d` 启动。

| `COMPOSE_PROFILES` | 启动的服务 | 适用场景 | 登录与加密 |
| --- | --- | --- | --- |
| `standalone`（默认） | `wechat` | 纯内网 SSH 隧道 / 自备宿主机 Nginx | 自动将 `AUTH_USER` / `AUTH_PASSWORD` 映射给 Selkies Basic Auth |
| **`gateway`（公网推荐）** | `nginx` + `tinyauth` + `wechat` | **公网 HTTPS + 内网 SSH 同时访问**（单域名双端口，只需一张单域名证书） | 外网走 Tinyauth + 2FA（Host-Only Cookie，无双重弹窗）；内网 SSH 走 `127.0.0.1:3000` |
| `gateway-subdomain` | `nginx` + `tinyauth` + `wechat` | 双子域 `443` 端口（需泛域名证书或两张证书）+ 内网 SSH | 同上，Cookie 在父域名下共享 |

> **下载配置并启动**（`gateway` 模式会挂载 `deploy/nginx-tinyauth/` 里的 Nginx 模板和初始化脚本，直接克隆仓库即可）：
> ```bash
> git clone -b v1.3 --depth 1 https://github.com/Shen-Chris/dsq-docker-wechat.git
> cd dsq-docker-wechat
> cp .env.example .env
> chmod 600 .env
> vim .env
> ```
> **复制 `.env` 后必改的变量**：
> 1. `COMPOSE_PROFILES`：只用内网/自备 Nginx 保持 `standalone`；要 Docker 一键管公网 SSL + 2FA + 内网 SSH 改为 **`gateway`**（双子域 `443` 改 `gateway-subdomain`）。
> 2. `AUTH_USER`、`AUTH_PASSWORD`：`.env.example` 内置了初始体验密码 `WeChat_Init_2026!`，**正式使用前务必改为 8–72 字节强密码**（含 `$` 请用单引号包裹）；`gateway` 模式首次扫码绑定 2FA 后建议留空 `AUTH_PASSWORD=` 再 `up -d`。
> 3. `WECHAT_CONFIG_DIR`（宿主机持久化路径）及 `PUID` / `PGID`（宿主机 `id -u` / `id -g`）。
> 4. 仅 `gateway` / `gateway-subdomain` 需改：`WECHAT_DOMAIN`、`TINYAUTH_APPURL`、`SSL_CERTS_DIR`（宿主机证书目录）；按需改 `HTTPS_PORT` / `AUTH_HTTPS_PORT`（或 `AUTH_DOMAIN`）。
> 5. **可选**：`AUTH_ENABLE_TOTP`（默认 `true`）；如需在容器内用 `sudo` 装软件，设 `DISABLE_SUDO=false` 并填 `SUDO_PASSWORD`。
>
> **完整配置模板请直接查看**：[`.env.example`](.env.example) 与 [`docker-compose.yml`](docker-compose.yml)。

常用 `.env` 核心字段预览：

```dotenv
COMPOSE_PROFILES=standalone               # 改为 gateway 可一键启用 Nginx SSL + Tinyauth 2FA + SSH 回环
AUTH_USER=wechat
AUTH_PASSWORD='WeChat_Init_2026!'         # 【请修改】8–72 字节强密码；含 $ 用单引号包裹
AUTH_ENABLE_TOTP=true                     # 仅 gateway* 模式生效
DISABLE_SUDO=true                         # 如需容器内 sudo，改 false 并填 SUDO_PASSWORD
SUDO_PASSWORD=

WECHAT_CONFIG_DIR=./wechat_config         # 【请修改】宿主机持久化目录
PUID=1000
PGID=1000
BIND_ADDR=127.0.0.1                       # 保持 127.0.0.1（gateway 模式下改为 0.0.0.0 会绕过 2FA）
HTTP_PORT=3000

# 仅 gateway / gateway-subdomain 模式使用：
WECHAT_DOMAIN=wechat.example.com
HTTPS_PORT=8443
AUTH_HTTPS_PORT=8444
TINYAUTH_APPURL=https://wechat.example.com:8444
SSL_CERTS_DIR=./certs
```

启动容器（以及切换模式）：

```bash
# 首次启动或修改 .env 后
docker compose up -d

# 如需切换 COMPOSE_PROFILES 模式
docker compose --profile '*' down && docker compose up -d
```

若开启了 `gateway` / `gateway-subdomain` 且 `AUTH_ENABLE_TOTP=true`，首次启动后 **扫码绑定 2FA** 并删除临时文件：

```bash
cat ./tinyauth/totp-setup.txt
rm -f ./tinyauth/totp-setup.txt
```

### 3. Nginx HTTPS 反向代理（重要）

> **浏览器安全上下文要求**：现代浏览器仅在 **HTTPS**（或 `localhost`）下开放 **麦克风采集（`getUserMedia`）** 与 **系统剪贴板 API**。通过域名访问时请务必在 Nginx 上启用 SSL，并将流量反代至容器的 **HTTP `3000` 端口**（避免双重 TLS）。
>
> 若使用 `COMPOSE_PROFILES=gateway`（见上文），Nginx + Tinyauth 2FA 已自动内置，**无需手动配置**。以下片段仅供**宿主机已有 Nginx** 的 `standalone` 用户参考：

```nginx
# 放在 http {} 块内，确保仅对 WebSocket 升级请求设置 Connection: upgrade
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 443 ssl;
    http2 on;
    server_name wechat.example.com;

    ssl_certificate     /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;
    ssl_protocols       TLSv1.2 TLSv1.3;

    # 基础安全响应头
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header Referrer-Policy "no-referrer" always;

    location / {
        proxy_pass http://127.0.0.1:3000; # 修改为容器实际 IP/主机名与端口
        proxy_http_version 1.1;

        # WebSocket 支持（Selkies 音视频流、输入与剪贴板均复用此连接）
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;

        # 使用 $http_host 保留非 443 端口（如 :8443），避免触发严格同源校验拦截
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # 长连接与无缓冲上传（支持大文件拖入传输）
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
    }
}
```

如需挂载在子路径（如 `https://example.com/wechat/`），请在容器环境变量中加入 `SUBFOLDER: /wechat/`，并将 Nginx 改为 `location /wechat/ { proxy_pass http://127.0.0.1:3000/wechat/; ... }`。

---

## 连接方式

本项目主要有**两种使用方式**，且只需根目录同一套 [`docker-compose.yml`](docker-compose.yml) 即可同时开启：

| 连接方式 | 适用场景 | 加密与认证 | 访问地址 | `COMPOSE_PROFILES` |
| --- | --- | --- | --- | --- |
| **1. 内网加密访问（SSH 隧道）** | 公司/家庭内网电脑办公，防监听且免自签证书警告 | SSH 强认证 + 仅绑定 `127.0.0.1:3000` | `http://localhost:3000` | `standalone`（或与公网模式共用） |
| **2. 公网 HTTPS 访问（Nginx SSL + Tinyauth 2FA）** | 手机 H5 / 平板 / 车机 / 外出公网访问 | TLS 1.2/1.3 + Tinyauth bcrypt + TOTP 2FA + 防爆破限流 + `auth_net` 隔离 | `https://你的域名[:端口]` | `gateway` / `gateway-subdomain` |
| **3. 内外网同时访问（推荐）** | 电脑内网走 SSH、外出/手机走公网 HTTPS | 同一套配置、**只配 `AUTH_USER` / `AUTH_PASSWORD` 这一对** | 外网 `https://你的域名[:端口]` + 内网 `http://localhost:3000` | `gateway` / `gateway-subdomain`（默认已同时开放 `127.0.0.1:3000`） |

### 1. 内网加密访问（SSH 隧道免证书）

容器默认仅映射 `127.0.0.1:3000:3000`，可在公司电脑终端建立 SSH 加密隧道（防内网监听、免自签名证书警告）：

```bash
# 直连微信宿主机（容器保持 127.0.0.1:3000:3000）
ssh -N -L 3000:127.0.0.1:3000 root@你的服务器IP
```

**经内网跳板机转发：**
- **方式 A（推荐，全程加密）**：跳板机可 SSH 到微信宿主机时使用 `-J`（ProxyJump），容器保持 `127.0.0.1:3000:3000` 无需改端口暴露：
  ```bash
  ssh -N -J user@跳板机IP -L 3000:127.0.0.1:3000 user@微信宿主机IP
  ```
- **方式 B（仅登录跳板机直接转发）**：无法二次 SSH 时，目标地址必须填**微信宿主机的局域网 IP**（不能写 `127.0.0.1`）：
  ```bash
  ssh -N -L 3000:微信宿主机局域网IP:3000 user@跳板机IP
  ```
  此时需将 `.env` 中的 `BIND_ADDR` 改为该宿主机局域网 IP（如 `192.168.1.10`），并用宿主机防火墙（`ufw` / `firewalld` / `iptables`）**仅放行跳板机 IP** 访问 `3000` 端口（跳板机至宿主机段为内网明文 HTTP，安全性低于方式 A）。

随后浏览器访问 `http://localhost:3000` 即可完整使用音频、麦克风和中文剪贴板。

> **内外网共用说明**：在 `gateway` / `gateway-subdomain` 模式下，`wechat-gateway` 故意不注入 Basic Auth 密码，避免外网经 Tinyauth 登录后再次弹出密码框；SSH 本身已提供强认证，请保持 `BIND_ADDR=127.0.0.1` 仅限本机访问（切勿无防火墙绑到 `0.0.0.0`）。

> **提示**：修改 `docker-compose.yml` 或 `.env` 后，请务必执行 **`docker compose up -d`**（`docker restart` 不会重新读取新配置）。

### 2. 公网访问安全登录方案推荐

仅靠容器内置 Basic Auth 暴露公网缺少 2FA 与防爆破保护。按安全性由高到低推荐：

1. **零公网暴露（最安全）**：通过 **WireGuard / Tailscale / SSH 隧道**连入内网后再访问 `127.0.0.1:3000`，公网完全不开放登录入口。
2. **公网浏览器直连推荐（本仓库内置 `COMPOSE_PROFILES=gateway`）**：根目录 [`docker-compose.yml`](docker-compose.yml) 已集成 **Nginx SSL + Tinyauth v5 + TOTP 2FA + `auth_net` 内网隔离**，改完 `.env` 一条 `docker compose up -d` 即可启动，详见 [deploy/nginx-tinyauth/README.md](deploy/nginx-tinyauth/README.md)。
3. **Cloudflare Access（Zero Trust）+ Tunnel**：无需暴露服务器公网端口和真实 IP，支持邮箱 OTP / SSO 登录，适合个人轻量化部署。
4. **Nginx 双向 TLS（mTLS）**：校验客户端证书，适合固定 PC 办公设备（手机 iOS 安装/管理证书相对繁琐）。
5. **仅用 Basic Auth 的最低加固底线**：必须启用 HTTPS + 独立强密码（或 `SELKIES_BASIC_AUTH_PASSWORD_FILE`）+ Nginx `limit_req` 限流 + Fail2Ban 自动封禁连续 `401` 的 IP + 容器开启 `DISABLE_SUDO=true`。

---

## 使用说明

### 1. 开启音频与麦克风
镜像已默认开启 `SELKIES_MICROPHONE_ENABLED=true` 与 `SELKIES_MICROPHONE_ON_START=demand`（微信语音/通话需要录音时自动请求麦克风权限）：
- 首次打开网页时若无声音，展开顶部 **`v` 工具栏**（默认顶部悬浮布局，也可切回左侧边栏）开启 **Audio** 开关即可听到容器内微信声音/语音消息；
- 在微信内发起语音消息或语音/视频通话时，浏览器会弹出麦克风权限请求，点击允许即可使用（亦可在工具栏手动点亮 **Microphone**）。
- **注意**：现代浏览器仅在 **`https://`** 或 **`http://localhost`** 下开放麦克风与自动剪贴板权限。

### 2. 控制台一键屏幕适配预设（PC / 手机 H5 / 平板 / 车机）
展开顶部 **`v` 工具栏 → 屏幕设置**，即可看到内置的 4 个一键适配按钮（各设备浏览器独立保存，互不干扰）：
- **PC 自适应**（跟随窗口）：原生 1:1 高清自适应，关闭 CSS 拉伸；
- **手机/Pad 宽屏**（`1366×768`）：固定宽屏并开启本地缩放对齐屏幕宽度，避免手机 3x 高分屏切出竖长条；
- **小屏微信预览**（`1024×640`）：适合小窗或低带宽快速浏览消息；
- **大屏幕**（`1920×1080`）：大屏高清固定比例输出。

如需自定义预设按钮，可在 `docker-compose.yml` 的 `x-wechat-env` 中添加 `DISPLAY_PRESETS`（格式：`名称:auto[:DPI]` 或 `名称:宽x高[:DPI[:scale|exact]]`，多项用英文逗号分隔；设为 `off` 可关闭预设按钮并回退内置前端）：

```yaml
DISPLAY_PRESETS: "PC自适应:auto:96,手机/Pad宽屏:1366x768:96:scale,小屏微信预览:1024x640:96:scale,大屏幕:1920x1080:96:scale"
```

### 3. 桌面大图标 / 大顶栏预设（`DISPLAY_PRESET=pad`）
新容器默认已将顶栏高度调整为 `32px`（图标 `20px`）以避免高 DPI 下时间文字重叠。如需类似 PadOS 的大图标/大顶栏桌面，可在 `docker-compose.yml` 的 `x-wechat-env` 中添加：

```yaml
DISPLAY_PRESET: pad # 桌面图标 76px、顶栏 38px、顶栏图标 24px
```

也可通过 `DESKTOP_ICON_SIZE`、`PANEL_SIZE`、`PANEL_ICON_SIZE` 单独覆盖。**未设置这些变量时不会覆盖你在桌面里手动修改过的配置。**

### 4. 使用雾凇拼音（Rime-ice）
- 容器已预装并预编译雾凇拼音（锁定 commit 构建），默认启用 `rime` 作为中文输入法，**无需任何手动初始化**。
- 在微信或任意应用内按 **`Ctrl + Space`** 切换中英文输入；按 **`F4`** 或 `` Ctrl + ` `` 打开 Rime 方案菜单。
- 若需调整候选词或主题，可直接在桌面菜单打开 **Fcitx5 配置**（`fcitx5-config-qt`）。所有自定义与词库均保存在 `/config/.local/share/fcitx5/rime` 与 `/config/.config/fcitx5`，重启容器自动保留。

### 5. 扩展安装 QQ / Telegram 等软件
在桌面打开终端执行（若设置了 `DISABLE_SUDO=false` 与 `SUDO_PASSWORD`，输入对应密码；若保持 `DISABLE_SUDO=true`，需在宿主机使用 `docker exec -u 0` 安装）：

```bash
sudo dpkg -i xxx.deb
sudo apt-get install -f -y
```

### 6. 微信通知转发到外部（浏览器弹窗 / Bark / Webhook）
容器内置轻量被动监听服务 `dsq-notify-bridge`（**零 Hook、不修改微信客户端、无封号风险**），同时兼容三种纯系统层信号，**默认开启浏览器系统弹窗与后台标签页标题闪烁**：
- **D-Bus 桌面横幅**（`org.freedesktop.Notifications.Notify`）：若客户端支持原生横幅通知，直接透传标题与摘要；
- **D-Bus 托盘闪烁**（`org.kde.StatusNotifierItem`）：监听微信托盘闪烁，即使微信静音也可触发；
- **PulseAudio 提示音**（`NOTIFY_AUDIO_TRIGGER`）：精确匹配 `wechat` 进程播放提示音（不误报小程序与视频播放），在浏览器切后台、微信保持窗口打开/聚焦时同样可靠触发。

- **浏览器弹窗**：首次在 **HTTPS**（或 `http://localhost`）下打开网页时，点击右下角「**开启微信弹窗**」或顶部 **`v` 工具栏 → 屏幕设置 → 消息通知** 授权即可；切走标签页时会同步闪烁 `【新消息(N)】` 标题。
- **Bark（iOS 原生推送）/ Webhook**：按需在 `.env` 中配置以下环境变量（敏感值也支持 `*_FILE` Docker Secret 挂载）：

| 环境变量 | 默认值 | 说明 |
| --- | --- | --- |
| `NOTIFY_ENABLED` | `true` | 总开关；设为 `false` 彻底关闭监听与浏览器轮询 |
| `NOTIFY_BROWSER` | `true` | 是否向网页前端推送浏览器系统弹窗与标题闪烁事件 |
| `NOTIFY_AUDIO_TRIGGER` | `true` | 监听微信 `wechat` 进程播放提示音（兼容浏览器切后台 / 微信保持聚焦场景及连续新消息；精确匹配 `wechat` 进程，不误报小程序与视频播放） |
| `NOTIFY_TRAY_FLASH` | `true` | 监听微信 D-Bus `StatusNotifierItem` 托盘闪烁，即使微信静音也可触发 |
| `NOTIFY_APPS` | `wechat,微信` | 按应用名/图标/desktop-entry 匹配过滤（逗号分隔，`*` 表示全部；音频与托盘信号按进程名精确匹配） |
| `NOTIFY_HIDE_CONTENT` | `false` | 设为 `true` 时脱敏为 `"微信 / 你收到一条新消息"`，防止锁屏或第三方通道泄露聊天内容 |
| `NOTIFY_COOLDOWN` | `2` | 相同标题+正文去重冷却秒数（`0`–`300`） |
| `NOTIFY_BARK_URL` | 空 | Bark 地址（如 `https://api.day.app/<device_key>` 或自建地址，自动转为 API V2 `POST /push` JSON 发送；也支持填 `https://.../push` 并配合 `NOTIFY_BARK_KEY`） |
| `NOTIFY_BARK_GROUP` / `SOUND` / `LEVEL` | `WeChat` / 空 / `active` | Bark 分组、提示音与级别（`active` / `timeSensitive` / `passive` / `critical`） |
| `NOTIFY_BARK_ICON` / `NOTIFY_BARK_CLICK_URL` | 空 | 可选：Bark 通知图标 URL 与点击跳转 URL |
| `NOTIFY_WEBHOOK_URL` | 空 | 通用 Webhook 地址（支持 `http://` 与 `https://`） |
| `NOTIFY_WEBHOOK_FORMAT` | `json` | 支持 `json` / `wecom`（企微）/ `feishu`（飞书）/ `dingtalk`（钉钉）/ `ntfy` |
| `NOTIFY_WEBHOOK_TOKEN` | 空 | 可选：发送 `Authorization: Bearer <token>` |

> **说明**：官方 Linux 微信 `4.1.13` 目前仅在 Wayland 下启用原生 `org.freedesktop.Notifications`「消息横幅」，因此在默认 X11 桌面下会通过**托盘闪烁 + 提示音**被动检测并转发 `"微信 / 你收到一条新消息"`（建议保持微信内「**新消息通知声音**」开启以获得完整覆盖；若平时经常收听大量语音消息且不想用声音触发，可设 `NOTIFY_AUDIO_TRIGGER=false`）。若原生桌面通知可用，实际内容摘要仍取决于微信客户端隐私设置及 `NOTIFY_HIDE_CONTENT`。

---

## 从 v1.1 / v1.2 迁移数据

> **重要提醒**：
> 1. 迁移前**务必先备份**宿主机旧数据目录（例如 `cp -a` 或 `tar` 备份），微信 4.1 升级本地数据库后无法降级。
> 2. **不要**把旧容器的整个 `/headless` 目录直接挂载到 `/config`：里面残留旧 `.vnc/`、旧 XFCE 配置和旧 `fcitx5/profile`（只有 `pinyin` 没有 `rime`），会跳过 `v1.3` 雾凇拼音自动初始化并可能引起桌面冲突。
> 3. 首次启动 `v1.3` 大概率需要手机扫码重新确认登录一次（**不会清空原有聊天记录**）；保持相同 `hostname: wechat` 有助于减少设备变化提示。

### 场景 A：旧版用的是「直接映射」
（旧挂载：`- /path/xwechat:/headless/.xwechat`、`- /path/xwechat_files:/headless/文档/xwechat_files`、`- /path/downloads:/headless/下载`）

1. 先检查并清理旧版 `entrypoint.sh` 遗留在 `/path/xwechat` 下的悬空软链（`All Users -> /wechat_data`、`xwechat_files -> /wechat_files`，启动时 `init-wechat-perms` 也会自动检测并告警）：
   ```bash
   ls -la /path/xwechat
   # 若为指向不存在路径的软链，按需删除（不要误删真实目录）
   ```
2. 为 `v1.3` 新建一个**空的** `/path/new_config` 挂载到 `/config`，同时在 `docker-compose.yml` 的 `x-wechat-base.volumes` 保留原微信子目录直接映射：
   ```yaml
   volumes:
     - /path/new_config:/config
     - /path/xwechat:/config/.xwechat
     - /path/xwechat_files:/config/文档/xwechat_files # 注意必须包含“文档”且 LC_ALL=zh_CN.UTF-8
     - /path/downloads:/config/下载
   ```

### 场景 B：旧版用的是「间接映射」
（旧挂载：`- /path/wechat_data:/wechat_data`、`- /path/wechat_files:/wechat_files`，并在微信设置里把存储位置改成了 `/wechat_data/xwechat_files`）

- 若旧容器未挂载 `/headless/.xwechat`：只需备份后将宿主机原 `xwechat_files` 目录挂载到 `/config/文档/xwechat_files` 即可（`/config` 用全新空目录）。
- 若同时带出了旧 `.xwechat`（其加密的 `global_config` 记录了 `/wechat_data/...` 绝对路径）：请在新 Compose 中**保留原 `/path/wechat_data:/wechat_data` 挂载**，或在重新登录后手动修改存储位置。

若迁移后宿主机旧目录内存在历史 `root` 属主子文件导致读写失败，可临时添加 `FIX_PERMS: all` 启动一次完成递归修复，随后移除该变量。

---

## 自构建镜像

如需自行修改或离线构建镜像：

```bash
chmod +x buildImagesLocal.sh
./buildImagesLocal.sh
```

国内网络环境可开启阿里云 Debian 镜像源加速：

```bash
USE_CN_MIRROR=true ./buildImagesLocal.sh
```

或使用代理构建（`buildImagesWithProxy.sh`）：

```bash
chmod +x buildImagesWithProxy.sh
PROXY_URL=http://127.0.0.1:7890 ./buildImagesWithProxy.sh
```

> 使用自构建镜像时，请将 `.env` 中的 `WECHAT_IMAGE` 改为 `dsq-docker-wechat:v1.3`。

---

## 常见问题

- **访问网页黑屏或无法连接**：检查 Nginx 是否配置了 `map $http_upgrade $connection_upgrade` 正确透传 WebSocket，确认关闭了 `proxy_buffering`，并检查 `SELKIES_ALLOWED_ORIGINS` 是否与实际访问的 `https://域名` 完全一致（含协议与端口）。
- **无法使用麦克风或剪贴板**：确认是通过 `https://`（或 `http://localhost`）访问，且浏览器未拒绝麦克风/剪贴板权限。
- **微信未自启或需手动重启**：检查桌面是否有“微信”快捷方式，或在终端执行 `/usr/local/bin/wechat-launch`。
- **安全提醒**：请务必修改 `.env` 中的 `AUTH_PASSWORD` 为强密码（公网推荐 `COMPOSE_PROFILES=gateway` 开启 2FA）并保持 `DISABLE_SUDO=true`（或设置自定义 `SUDO_PASSWORD`），勿将未加密 HTTP `3000` 直接暴露到公网。

---

## 效果预览

> 截图持续补充中：将对应截图上传至 `docs/images/` 目录并取消下方图片注释即可在首页展示。

### 1. 登录页面（Tinyauth 2FA / 认证入口）
<img width="1075" height="689" alt="20261231-180628-SH" src="https://github.com/user-attachments/assets/9ca1c07a-217e-43a8-bb56-fb8b5958d662" />

### 2. 桌面与主界面（控制台设置分辨率与一键预设）
<img width="1215" height="775" alt="20261231-171426-4a" src="https://github.com/user-attachments/assets/8025e6eb-24d1-4463-9178-59315e9db2a0" />


### 3. 打开微信 + 语音
<img width="1215" height="775" alt="image" src="https://github.com/user-attachments/assets/ba1b7634-ae71-4721-bf2d-05d6a3c67a68" />

### 4. 语音与麦克风
<img width="1075" height="689" alt="image" src="https://github.com/user-attachments/assets/c84c81ca-76ef-4322-b113-7b027a8834d1" />


### 5. 微信外部提醒（浏览器弹窗 / Bark / Webhook）
<img width="485" height="175" alt="4d9e557b-11f2-4d5e-a50d-51f1b708261d" src="https://github.com/user-attachments/assets/1aa53119-5fd0-44d0-879b-ab77121bd520" />
