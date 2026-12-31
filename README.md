# dsq-docker-wechat (v1.3)

在 Docker 中运行官方 Linux 版微信（保留完整 **XFCE4** 桌面环境，可自行通过 `sudo dpkg -i *.deb` 扩展安装 QQ / Telegram 等应用），通过浏览器访问。

v1.3 基于 [LinuxServer Selkies (`ghcr.io/linuxserver/webtop:debian-xfce`)](https://docs.linuxserver.io/images/docker-baseimage-selkies/) 重构，解决此前 `consol/debian-xfce-vnc`（TigerVNC + noVNC）方案的核心痛点。

## 快捷导航

- **版本亮点**：[v1.3 新功能 / 修复](#v13-新功能--修复)
- **快速启动**：
  - [1. 获取镜像（拉取推荐）](#1-获取镜像) · [自构建镜像](#自构建镜像)
  - [2. 配置文件（`docker-compose.yml` + `.env`）](#2-配置文件) · [公网一键栈 `.env.example`](deploy/nginx-tinyauth/.env.example)
  - [3. Nginx HTTPS 反向代理（重要）](#3-nginx-https-反向代理重要)
- **连接方式**：
  - [两种主要访问方式与内外网同时访问](#连接方式)
  - [1. 内网加密访问（SSH 隧道免证书）](#1-内网加密访问ssh-隧道免证书)
  - [2. 公网访问安全登录方案推荐](#2-公网访问安全登录方案推荐) · [Nginx SSL + Tinyauth 2FA 一键部署页](deploy/nginx-tinyauth/README.md)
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

> **重要：账号变量二选一，不要两套一起配！复制配置后请先确认以下必改项：**
>
> - **方案 A：公网 HTTPS 或「公网 + 内网 SSH 同时访问」（推荐）**  
>   直接使用 [deploy/nginx-tinyauth/](deploy/nginx-tinyauth/README.md) 一键栈（内含 Nginx SSL + Tinyauth 2FA，可叠加 `docker-compose.ssh.yml`），**只需配置 `AUTH_USER` 与 `AUTH_PASSWORD`**（默认开启 `AUTH_ENABLE_TOTP=true`），**不要配 `CUSTOM_USER` / `PASSWORD`**（避免外网出现双重弹窗；内网 SSH 走 `127.0.0.1:3000` 由 SSH 本身提供强认证）。复制 [deploy/nginx-tinyauth/.env.example](deploy/nginx-tinyauth/.env.example) 为 `.env` 后必改：
>   - `WECHAT_DOMAIN`、`TINYAUTH_APPURL`（模式 1 另填 `AUTH_DOMAIN`；模式 2 另取消注释 `COMPOSE_FILE` 并填 `HTTPS_PORT` / `AUTH_HTTPS_PORT`）；
>   - `AUTH_USER`、`AUTH_PASSWORD`（**须 8–72 字节强密码**，初始化扫码绑定 2FA 后建议将 `.env` 中的 `AUTH_PASSWORD=` 留空）；
>   - `SSL_CERTS_DIR`（宿主机证书目录）与 `WECHAT_CONFIG_DIR`（微信数据持久化目录）；
>   - 如需同时用内网 SSH 隧道，在 `COMPOSE_FILE` 末尾追加 `:docker-compose.ssh.yml`；如需在容器内用 `sudo`，设 `DISABLE_SUDO=false` 并填 `SUDO_PASSWORD`。
> - **方案 B：单容器模式（纯内网 / 纯 SSH 隧道 / 自备外部 Nginx 反代）**  
>   复制下方推荐的 `.env` 和 `docker-compose.yml` 到同一目录即可。**只需配置 `CUSTOM_USER` 与 `PASSWORD`**（LinuxServer Selkies 原生变量），**不用配 `AUTH_USER` / `AUTH_PASSWORD` / `AUTH_ENABLE_TOTP`**。复制后建议优先修改：
>   - `WECHAT_CONFIG_DIR`（宿主机持久化目录路径）、`PUID` / `PGID`（宿主机 `id -u` / `id -g`）；
>   - `CUSTOM_USER` 与 `PASSWORD`（下方给出初始体验密码 `WeChat_Init_2026!` 方便直接启动验证，**正式使用前务必修改为自己的强密码**；若前置 Authelia/Authentik 等 SSO 可将 `PASSWORD=` 留空）；
>   - `DISABLE_SUDO` / `SUDO_PASSWORD`（默认 `DISABLE_SUDO=true` 禁用 `sudo` 最安全；如需在容器内用 `sudo` 装软件，改为 `DISABLE_SUDO=false` 并修改 `SUDO_PASSWORD`）。
>
> **其他注意**：
> - 请勿设置 `user: "1000:1000"`，否则会跳过容器内的 `PUID`/`PGID` 映射、自定义 `sudo` 密码配置与目录权限修复。
> - 若未设置 `SUDO_PASSWORD` / `SUDO_PASSWORD_FILE` / `SUDO_PASSWORD_HASH` 且未设置 `DISABLE_SUDO=true`，`abc` 将保持镜像默认的免密 `sudo`。

#### 推荐 `.env` 配置（单容器模式）

```dotenv
# 复制保存为 .env 并执行 chmod 600 .env
# 以下带【请修改】标记的变量建议先改为自己的配置；初始密码仅供首次启动体验，正式使用前务必更换！

# 镜像与数据目录
WECHAT_IMAGE=ghcr.io/shen-chris/dsq-docker-wechat:v1.3   # 自构建请改为 dsq-docker-wechat:v1.3
WECHAT_CONFIG_DIR=./wechat_config                         # 【请修改】宿主机持久化目录路径
PUID=1000                                                 # 改为宿主机 id -u
PGID=1000                                                 # 改为宿主机 id -g
TZ=Asia/Shanghai

# 网页登录认证（仅单容器模式使用；公网 Nginx+Tinyauth 一键栈请勿使用这两个变量）
CUSTOM_USER=wechat
PASSWORD='WeChat_Init_2026!'                              # 【请修改】初始体验密码（含 $ 请用单引号包裹）；前置外部 SSO 时留空

# 容器内 sudo 权限（默认禁用最安全；如需 sudo 装软件请改 DISABLE_SUDO=false 并修改 SUDO_PASSWORD）
DISABLE_SUDO=true
SUDO_PASSWORD='Sudo_Init_2026!'                           # 【请修改】仅在 DISABLE_SUDO=false 时生效

# 端口映射与资源配置
BIND_ADDR=127.0.0.1                                       # 默认仅本机回环（供 SSH 隧道或本机 Nginx 反代）
HTTP_PORT=3000
SHM_SIZE=4g

# 微信通知转发（浏览器弹窗默认开启；Bark / Webhook 按需取消注释）
NOTIFY_ENABLED=true
NOTIFY_BROWSER=true
NOTIFY_AUDIO_TRIGGER=true
NOTIFY_TRAY_FLASH=true
NOTIFY_HIDE_CONTENT=false
# NOTIFY_BARK_URL=https://api.day.app/your_device_key
# NOTIFY_BARK_GROUP=WeChat
# NOTIFY_WEBHOOK_URL=https://example.com/webhook
# NOTIFY_WEBHOOK_FORMAT=json
# NOTIFY_WEBHOOK_TOKEN=
```

#### 推荐 `docker-compose.yml`（单容器模式）

```yaml
services:
  wechat:
    image: ${WECHAT_IMAGE:-ghcr.io/shen-chris/dsq-docker-wechat:v1.3} # 自构建请改为 dsq-docker-wechat:v1.3
    container_name: dsq-docker-wechat
    hostname: wechat
    # 默认启用 Docker seccomp 隔离；仅在个别旧内核/异常环境下按需取消注释
    # security_opt:
    #   - seccomp:unconfined
    environment:
      - PUID=${PUID:-1000}                          # 改为宿主机用户 UID（执行 id -u 查看）
      - PGID=${PGID:-1000}                          # 改为宿主机用户 GID（执行 id -g 查看）
      - TZ=${TZ:-Asia/Shanghai}
      - LC_ALL=zh_CN.UTF-8
      # --- 网页登录认证（来自 .env；若前置 Authelia/Authentik 等 SSO 可将 PASSWORD 留空）---
      - CUSTOM_USER=${CUSTOM_USER:-wechat}
      - PASSWORD=${PASSWORD:-}
      # 更推荐用 Docker Secret 文件替代明文环境变量（镜像会自动开启 Basic Auth 并配合 CUSTOM_USER；
      # 请确保挂载文件对 PUID/PGID 可读，如 Compose secrets 或 chmod 0440 并设置对应属组）：
      # - SELKIES_BASIC_AUTH_PASSWORD_FILE=/run/secrets/web_password
      # --- 自定义 sudo 密码（优先级：DISABLE_SUDO/HARDEN_DESKTOP > SUDO_PASSWORD_FILE > SUDO_PASSWORD > SUDO_PASSWORD_HASH）---
      - DISABLE_SUDO=${DISABLE_SUDO:-true}          # 默认禁用 sudo（日常仅跑微信推荐开启）
      - SUDO_PASSWORD=${SUDO_PASSWORD:-}            # 仅在 DISABLE_SUDO=false 时生效（启动后自动从 s6 环境变量清除）
      # - SUDO_PASSWORD_FILE=/run/secrets/sudo_password
      # - SUDO_PASSWORD_HASH=$$y$$...               # 已加密的 shadow 哈希（Compose 中 $ 需写成 $$）
      # --- 安全与功能开关 ---
      # 镜像默认 SELKIES_ALLOWED_ORIGINS=""（严格同源校验）并关闭 SELKIES_COMMAND_ENABLED=false（禁用 WS 远程命令）；
      # 生产环境切勿设为 "*"！仅在跨域嵌入或特殊反代场景下按逗号分隔显式指定允许来源：
      # - SELKIES_ALLOWED_ORIGINS=https://wechat.example.com,http://localhost:3000
      - START_DOCKER=false                          # 关闭容器内 Docker-in-Docker
      - NO_GAMEPAD=true                             # 禁用不需要的虚拟手柄
      - AUTO_START_WECHAT=true                      # 设为 false 可仅启动 XFCE 桌面
      # --- 微信通知转发（来自 .env）---
      - NOTIFY_ENABLED=${NOTIFY_ENABLED:-true}
      - NOTIFY_BROWSER=${NOTIFY_BROWSER:-true}
      - NOTIFY_AUDIO_TRIGGER=${NOTIFY_AUDIO_TRIGGER:-true}
      - NOTIFY_TRAY_FLASH=${NOTIFY_TRAY_FLASH:-true}
      - NOTIFY_HIDE_CONTENT=${NOTIFY_HIDE_CONTENT:-false}
      - NOTIFY_BARK_URL=${NOTIFY_BARK_URL:-}
      - NOTIFY_BARK_GROUP=${NOTIFY_BARK_GROUP:-WeChat}
      - NOTIFY_WEBHOOK_URL=${NOTIFY_WEBHOOK_URL:-}
      - NOTIFY_WEBHOOK_FORMAT=${NOTIFY_WEBHOOK_FORMAT:-json}
      - NOTIFY_WEBHOOK_TOKEN=${NOTIFY_WEBHOOK_TOKEN:-}
      # --- 可选攻击面裁剪（按需取消注释）---
      # - NO_WEBCAM=true                            # 禁用虚拟摄像头
      # - SELKIES_PRINTING_ENABLED=false            # 禁用虚拟打印队列
      # - SELKIES_UI_SIDEBAR_SHOW_APPS=false        # 隐藏菜单里的“安装和管理应用程序”入口
      # - SELKIES_ENABLE_SHARING=false              # 关闭多端并存（新设备打开时直接接管主画面）
      # --- 显示与控制台预设（均已内置合理默认值，按需取消注释覆盖）---
      # - DISPLAY_PRESET=pad                        # 设为 pad 启用大桌面图标(76px)与大顶栏(38px)外观预设
      # - DESKTOP_ICON_SIZE=76                      # 可选：单独覆盖桌面图标大小（16-192）
      # - PANEL_SIZE=38                             # 可选：单独覆盖顶栏高度（16-128）
      # - PANEL_ICON_SIZE=24                        # 可选：单独覆盖顶栏图标大小（0-128）
      # - DISPLAY_PRESETS=PC自适应:auto:96,手机/Pad宽屏:1366x768:96:scale,小屏微信预览:1024x640:96:scale,大屏幕:1920x1080:96:scale
      # - DISPLAY_PRESETS=off                       # 设为 off 可关闭控制台一键预设按钮并回退内置前端
      # - SELKIES_MICROPHONE_ENABLED=true           # 镜像已默认开启，如需彻底关闭请改为 false
      # - SELKIES_MICROPHONE_ON_START=demand        # 镜像已默认按需唤起（录音时自动请求权限）
      # - FIX_PERMS=all                             # 仅在迁移后大目录内部存在大量权限错乱时临时开启一次
    volumes:
      # 推荐：统一持久化 /config（包含微信数据、桌面配置、雾凇拼音词库与配置）
      - ${WECHAT_CONFIG_DIR:-./wechat_config}:/config
      # 可选：单独直接映射微信数据/文件/下载目录（注意 LC_ALL=zh_CN.UTF-8 时实际目录为 /config/文档/xwechat_files）
      # - /path/to/xwechat:/config/.xwechat
      # - /path/to/xwechat_files:/config/文档/xwechat_files
      # - /path/to/downloads:/config/下载
    ports:
      # 推荐仅绑定本机回环给 Nginx HTTPS 反代或直连/ProxyJump SSH 隧道使用，避免绕过 TLS 明文暴露
      - "${BIND_ADDR:-127.0.0.1}:${HTTP_PORT:-3000}:3000"
      # 若通过内网跳板机直接转发（不使用 ssh -J ProxyJump），请将 .env 中 BIND_ADDR 改为宿主机局域网 IP，
      # 并配合宿主机防火墙仅放行跳板机 IP。
      # 如仅在内网直连测试，可改为：
      # - "3000:3000"
      # - "3001:3001" # HTTPS（自签名证书）
    shm_size: "${SHM_SIZE:-4g}"
    restart: unless-stopped
```

启动容器：

```bash
chmod 600 .env
docker compose up -d
```

### 3. Nginx HTTPS 反向代理（重要）

> **浏览器安全上下文要求**：现代浏览器仅在 **HTTPS**（或 `localhost`）下开放 **麦克风采集（`getUserMedia`）** 与 **系统剪贴板 API**。通过域名访问时请务必在 Nginx 上启用 SSL，并将流量反代至容器的 **HTTP `3000` 端口**（避免双重 TLS）。
>
> 如需开箱即用的 Nginx SSL + Tinyauth 2FA 一键栈（无需手写 Nginx 配置），请见下方 [连接方式](#连接方式) 或 [deploy/nginx-tinyauth/](deploy/nginx-tinyauth/README.md)。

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

如需挂载在子路径（如 `https://example.com/wechat/`），请在容器环境变量中加入 `- SUBFOLDER=/wechat/`，并将 Nginx 改为 `location /wechat/ { proxy_pass http://127.0.0.1:3000/wechat/; ... }`。

---

## 连接方式

本项目主要有**两种使用方式**，也支持在**同一套容器栈**里同时开启：

| 连接方式 | 适用场景 | 加密与认证 | 访问地址 | 需要配置的账号变量 |
| --- | --- | --- | --- | --- |
| **1. 内网加密访问（SSH 隧道）** | 公司/家庭内网电脑办公，防监听且免自签证书警告 | SSH 强认证 + 仅绑定 `127.0.0.1:3000` | `http://localhost:3000` | 单容器模式配 `CUSTOM_USER` / `PASSWORD`；与公网一键栈共用时**免重复配** |
| **2. 公网 HTTPS 访问（Nginx SSL + Tinyauth 2FA）** | 手机 H5 / 平板 / 车机 / 外出公网访问 | TLS 1.2/1.3 + Tinyauth bcrypt + TOTP 2FA + 防爆破限流 + `auth_net` 内网隔离 | `https://你的域名[:端口]` | 仅配 `AUTH_USER` / `AUTH_PASSWORD`（默认 `AUTH_ENABLE_TOTP=true`） |
| **3. 内外网同时访问（推荐组合）** | 电脑内网走 SSH、外出/手机走公网 HTTPS | 同一套 [deploy/nginx-tinyauth/](deploy/nginx-tinyauth/README.md) 栈叠加 `docker-compose.ssh.yml` | 外网 `https://你的域名[:端口]` + 内网 `http://localhost:3000` | **全局只配 `AUTH_USER` / `AUTH_PASSWORD`**（不配 `CUSTOM_USER` / `PASSWORD`，无双重弹窗） |

### 1. 内网加密访问（SSH 隧道免证书）

若服务器仅在 `docker-compose.yml` 中映射了 `127.0.0.1:3000:3000`（或在 `deploy/nginx-tinyauth/.env` 中叠加了 `:docker-compose.ssh.yml`），可在公司电脑终端建立 SSH 加密隧道（防内网监听、免自签名证书警告）：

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
  此时 `docker-compose.yml` 的 `ports`（或单容器 `.env` 中的 `BIND_ADDR`）需改为绑定该宿主机局域网 IP（如 `"192.168.1.10:3000:3000"`），并用宿主机防火墙（`ufw` / `firewalld` / `iptables`）**仅放行跳板机 IP** 访问 `3000` 端口（跳板机至宿主机段为内网明文 HTTP，安全性低于方式 A）。

随后浏览器访问 `http://localhost:3000` 即可完整使用音频、麦克风和中文剪贴板。

> **内外网共用说明**：使用 `deploy/nginx-tinyauth/` 叠加 `docker-compose.ssh.yml` 时，`wechat` 容器故意不设置 `CUSTOM_USER` / `PASSWORD`，避免外网经 Tinyauth 登录后再次弹出 Basic Auth 密码框；SSH 本身已提供强认证，请保持 `127.0.0.1:3000:3000` 仅限本机访问（切勿无防火墙直接绑到 `0.0.0.0` 或整个局域网）。

> **提示**：修改 `docker-compose.yml` 或 `.env` 里的环境变量与 `ports` 后，请务必执行 **`docker compose up -d`**（`docker restart` 不会重新读取新配置）。

### 2. 公网访问安全登录方案推荐

仅靠容器内置 Basic Auth 暴露公网缺少 2FA 与防爆破保护。按安全性由高到低推荐：

1. **零公网暴露（最安全）**：通过 **WireGuard / Tailscale / SSH 隧道**连入内网后再访问 `127.0.0.1:3000`，公网完全不开放登录入口。
2. **公网浏览器直连推荐（Nginx `auth_request` + Tinyauth v5 / Authelia）**：提供现代登录页、TOTP 2FA、会话超时与防爆破；当容器仅在内部网络且流量只能经过 Nginx 时，可不设 `PASSWORD` / `SELKIES_BASIC_AUTH_PASSWORD_FILE` 以免双重弹窗。**本仓库已内置一键部署模板：[deploy/nginx-tinyauth/](deploy/nginx-tinyauth/README.md)**（`Nginx SSL + Tinyauth v5 + dsq-docker-wechat`，改完 `.env` 后一条 `docker compose up -d` 自动根据 `AUTH_USER`/`AUTH_PASSWORD`/`AUTH_ENABLE_TOTP` 初始化账号与 2FA，支持 `SSL_CERTS_DIR` 直挂宿主机证书目录、**同端口不同子域**与**同域名不同端口**双模式，并可叠加 `docker-compose.ssh.yml` 仅在 `127.0.0.1` 保留 SSH 隧道）。
3. **Cloudflare Access（Zero Trust）+ Tunnel**：无需暴露服务器公网端口和真实 IP，支持邮箱 OTP / SSO 登录，适合个人轻量化部署。
4. **Nginx 双向 TLS（mTLS）**：校验客户端证书，适合固定 PC 办公设备（手机 iOS 安装/管理证书相对繁琐）。
5. **仅用 Basic Auth 的最低加固底线**：必须启用 HTTPS + `SELKIES_BASIC_AUTH_PASSWORD_FILE` 独立强密码 + Nginx `limit_req` 限流 + Fail2Ban 自动封禁连续 `401` 的 IP + 容器开启 `DISABLE_SUDO=true`。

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

如需自定义预设按钮，可在 `docker-compose.yml` 设置 `DISPLAY_PRESETS`（格式：`名称:auto[:DPI]` 或 `名称:宽x高[:DPI[:scale|exact]]`，多项用英文逗号分隔；设为 `off` 可关闭预设按钮并回退内置前端）：

```yaml
- "DISPLAY_PRESETS=PC自适应:auto:96,手机/Pad宽屏:1366x768:96:scale,小屏微信预览:1024x640:96:scale,大屏幕:1920x1080:96:scale"
```

### 3. 桌面大图标 / 大顶栏预设（`DISPLAY_PRESET=pad`）
新容器默认已将顶栏高度调整为 `32px`（图标 `20px`）以避免高 DPI 下时间文字重叠。如需类似 PadOS 的大图标/大顶栏桌面，可在 `docker-compose.yml` 中添加：

```yaml
- "DISPLAY_PRESET=pad" # 桌面图标 76px、顶栏 38px、顶栏图标 24px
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
- **Bark（iOS 原生推送）/ Webhook**：按需在 `.env` / `docker-compose.yml` 中配置以下环境变量（敏感值也支持 `*_FILE` Docker Secret 挂载）：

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
2. 为 `v1.3` 新建一个**空的** `/path/new_config` 挂载到 `/config`，同时保留原微信子目录直接映射：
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

若迁移后宿主机旧目录内存在历史 `root` 属主子文件导致读写失败，可临时添加 `- FIX_PERMS=all` 启动一次完成递归修复，随后移除该变量。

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
- **安全提醒**：请务必设置强登录密码（公网一键栈用 `AUTH_PASSWORD` + 2FA，单容器模式用 `PASSWORD` 或 `SELKIES_BASIC_AUTH_PASSWORD_FILE`）并保持 `DISABLE_SUDO=true`（或设置自定义 `SUDO_PASSWORD`），并通过 HTTPS 反代（建议配合 Tinyauth / Authelia / VPN）访问，勿将未加密 HTTP `3000` 直接暴露到公网。

---

## 效果预览

> 截图持续补充中：将对应截图上传至 `docs/images/` 目录并取消下方图片注释即可在首页展示。

### 1. 登录页面（Tinyauth 2FA / 认证入口）
<!-- ![登录页面](docs/images/01-login.png) -->
_待补充截图：`docs/images/01-login.png`_

### 2. 打开微信（桌面与主界面）
<!-- ![打开微信](docs/images/02-wechat-main.png) -->
_待补充截图：`docs/images/02-wechat-main.png`_

### 3. 控制台设置分辨率与一键预设
<!-- ![控制台设置分辨率与预设](docs/images/03-display-presets.png) -->
_待补充截图：`docs/images/03-display-presets.png`_

### 4. 语音与麦克风
<!-- ![语音与麦克风](docs/images/04-audio-mic.png) -->
_待补充截图：`docs/images/04-audio-mic.png`_

### 5. 微信外部提醒（浏览器弹窗 / Bark / Webhook）
<!-- ![微信外部提醒](docs/images/05-external-notify.png) -->
_待补充截图：`docs/images/05-external-notify.png`_
