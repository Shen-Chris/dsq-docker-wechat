# dsq-docker-wechat (v1.3)

在 Docker 中运行官方 Linux 版微信（保留完整 **XFCE4** 桌面环境，可自行通过 `sudo dpkg -i *.deb` 扩展安装 QQ / Telegram 等应用），通过浏览器访问。

v1.3 基于 [LinuxServer Selkies (`ghcr.io/linuxserver/webtop:debian-xfce`)](https://docs.linuxserver.io/images/docker-baseimage-selkies/) 重构，彻底解决此前 `consol/debian-xfce-vnc`（TigerVNC + noVNC）方案的核心痛点。

## v1.3 新功能 / 修复

| 此前问题 | v1.3 解决方案 |
| --- | --- |
| **1. 声音无法输出 / 无法使用麦克风** | 由 Selkies 内置 `pcmflux` + PulseAudio 接管，经 WebSocket 原生提供**浏览器双向音频（扬声器输出 + 麦克风输入）**。不再使用 `module-null-sink` 空虚拟声卡。 |
| **2. RealVNC 客户端中文复制粘贴乱码** | 弃用协议受限的 TigerVNC / 5901 端口，改用 Selkies Web 客户端，原生支持 **UTF-8 中文与图片双向剪贴板**，并支持浏览器侧输入法。 |
| **3. 雾凇拼音每次重启都要手动初始化并调优先级** | 构建阶段预装 `fcitx5-rime` 与 `rime-ice`，并通过 `rime_deployer --build` **预编译词库**到 `/defaults/rime-ice/build`；预置 `fcitx5/profile`（`DefaultIM=rime`）与 `config`；首次启动自动初始化到 `/config/.local/share/fcitx5/rime`，重启容器不丢失词库与配置。 |
| **4. 直接映射微信目录导致 `root` 权限冲突（Issue #4 / #7）** | 遵循 LinuxServer `PUID`/`PGID` 规范（不再在 Compose 中写死 `user: "1000:1000"`），统一持久化 `/config` 目录；新增 `init-wechat-perms` 启动脚本，仅在直接挂载目录为 `0:0`（Docker 自动创建）或 `abc` 不可写时自动修正属主，不再创建易冲突的 `/wechat_data` 软链接。 |

> **说明**：v1.3 起不再暴露 `5901`（VNC）和 `6901`（noVNC）端口，统一使用 **`3000`（HTTP，供 Nginx 反代）** 与 **`3001`（HTTPS，自签名直连）**。如需继续使用旧版 VNC 客户端，请使用 `v1.1` / `main` 分支镜像。

---

## 快速启动

### 1. 自构建镜像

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
PROXY_URL=http://192.168.1.254:7890 ./buildImagesWithProxy.sh
```

### 2. `docker-compose.yml`

> **注意**：请勿再设置 `user: "1000:1000"`，否则会跳过容器内的 `PUID`/`PGID` 映射和目录权限修复。

```yaml
services:
  wechat:
    image: dsq-docker-wechat:v1.3 # 或推送到 GHCR 后的镜像地址
    container_name: dsq-docker-wechat
    hostname: wechat
    security_opt:
      - seccomp:unconfined # 推荐，避免部分桌面/浏览器组件沙箱受限
    environment:
      - PUID=1000           # 改为宿主机用户 UID（执行 id -u 查看）
      - PGID=1000           # 改为宿主机用户 GID（执行 id -g 查看）
      - TZ=Asia/Shanghai
      - LC_ALL=zh_CN.UTF-8
      - CUSTOM_USER=wechat  # 登录用户名
      - PASSWORD=your_strong_password # 登录密码（不设置则无认证，请务必设置）
      - AUTO_START_WECHAT=true        # 设为 false 可仅启动 XFCE 桌面
    volumes:
      # 推荐：统一持久化 /config（包含微信数据、桌面配置、雾凇拼音词库与配置）
      - /path/to/config:/config
      # 可选：单独直接映射微信数据/文件/下载目录（init-wechat-perms 会自动兼容权限）
      # - /path/to/xwechat:/config/.xwechat
      # - /path/to/xwechat_files:/config/xwechat_files
      # - /path/to/downloads:/config/下载
    ports:
      - "3000:3000" # HTTP（推荐只给 Nginx 反代使用）
      - "3001:3001" # HTTPS（自签名证书，供内网直连）
    shm_size: "4g"
    restart: unless-stopped
```

启动容器：

```bash
docker compose up -d
```

---

## Nginx HTTPS 反向代理（重要）

> **浏览器安全上下文要求**：现代浏览器仅在 **HTTPS**（或 `localhost`）下开放 **麦克风采集（`getUserMedia`）** 与 **系统剪贴板 API**。通过域名访问时请务必在 Nginx 上启用 SSL，并将流量反代至容器的 **HTTP `3000` 端口**（避免双重 TLS）。

```nginx
server {
    listen 443 ssl;
    http2 on;
    server_name wechat.example.com;

    ssl_certificate     /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;
    ssl_protocols       TLSv1.2 TLSv1.3;

    location / {
        proxy_pass http://127.0.0.1:3000; # 修改为容器实际 IP/主机名与端口
        proxy_http_version 1.1;

        # WebSocket 支持（Selkies 音视频流、输入与剪贴板均复用此连接）
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";

        proxy_set_header Host $host;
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

## 使用说明

### 1. 开启音频与麦克风
打开网页后，展开左侧 **Selkies 侧边栏**：
- 打开 **Audio** 开关即可听到容器内微信声音/语音消息；
- 打开 **Microphone** 开关并在浏览器弹窗中允许麦克风权限，即可在微信语音/视频通话中传入麦克风声音。

### 2. 使用雾凇拼音（Rime-ice）
- 容器已预装并预编译雾凇拼音，默认启用 `rime` 作为中文输入法，**无需任何手动初始化**。
- 在微信或任意应用内按 **`Ctrl + Space`** 切换中英文输入；按 **`F4`** 或 `` Ctrl + ` `` 打开 Rime 方案菜单。
- 若需调整候选词或主题，可直接在桌面菜单打开 **Fcitx5 配置**（`fcitx5-config-qt`）。所有自定义与词库均保存在 `/config/.local/share/fcitx5/rime` 与 `/config/.config/fcitx5`，重启容器自动保留。

### 3. 扩展安装 QQ / Telegram 等软件
容器保留完整 XFCE4 桌面并内置免密 `sudo`，可在桌面打开终端执行：

```bash
sudo dpkg -i xxx.deb
sudo apt-get install -f -y
```

### 4. 从 v1.1 / v1.2 迁移数据
将旧版本中的微信数据目录直接挂载或复制到新的 `/config` 对应位置即可：
- 旧 `/headless/.xwechat`（或 `/wechat_data`）→ 新 `/config/.xwechat`
- 旧 `/headless/文档/xwechat_files`（或 `/wechat_files`）→ 新 `/config/xwechat_files`
- 旧 `/headless/下载` → 新 `/config/下载`

（如果宿主机旧目录是 `root` 属主且 `PUID`/`PGID` 设为宿主机普通用户，`init-wechat-perms` 会在启动时自动调整权限。）

---

## 常见问题

- **访问网页黑屏或无法连接**：检查 Nginx 是否正确透传 `Upgrade` / `Connection: upgrade`，并确认关闭了 `proxy_buffering`。
- **无法使用麦克风或剪贴板**：确认是通过 `https://`（或 `http://localhost`）访问，且浏览器未拒绝麦克风/剪贴板权限。
- **微信未自启或需手动重启**：检查桌面是否有 WeChat 快捷方式，或在终端执行 `/usr/local/bin/wechat-launch`。
- **安全提醒**：网页终端内默认具备容器内免密 `sudo`，请务必配置强密码并置于 HTTPS 反代（建议配合 Authelia / Authentik / VPN）之后，勿直接无认证暴露到公网。
