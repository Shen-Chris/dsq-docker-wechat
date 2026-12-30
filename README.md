# dsq-docker-wechat (v1.3)

在 Docker 中运行官方 Linux 版微信（保留完整 **XFCE4** 桌面环境，可自行通过 `sudo dpkg -i *.deb` 扩展安装 QQ / Telegram 等应用），通过浏览器访问。

v1.3 基于 [LinuxServer Selkies (`ghcr.io/linuxserver/webtop:debian-xfce`)](https://docs.linuxserver.io/images/docker-baseimage-selkies/) 重构，解决此前 `consol/debian-xfce-vnc`（TigerVNC + noVNC）方案的核心痛点。

## v1.3 新功能 / 修复

| 此前问题 | v1.3 解决方案 |
| --- | --- |
| **1. 声音无法输出 / 无法使用麦克风** | 由 Selkies 内置 `pcmflux` + PulseAudio 接管，经 WebSocket 原生提供**浏览器双向音频（扬声器输出 + 麦克风输入）**。不再使用 `module-null-sink` 空虚拟声卡。 |
| **2. RealVNC 客户端中文复制粘贴乱码** | 弃用协议受限的 TigerVNC / 5901 端口，改用 Selkies Web 客户端，原生支持 **UTF-8 中文与图片双向剪贴板**，并支持浏览器侧输入法。 |
| **3. 雾凇拼音每次重启都要手动初始化并调优先级** | 构建阶段锁定 `rime-ice` 具体 commit 并用 `rime_deployer --build` **预编译词库**到 `/defaults/rime-ice/build`；写入匹配的 `user.yaml` / `installation.yaml` 避免首次启动重复编译；预置 `fcitx5/profile`（`DefaultIM=rime`）与 `config`；首次启动 `cp -a` 初始化到 `/config/.local/share/fcitx5/rime`，重启容器不丢失词库与配置。 |
| **4. 直接映射微信目录导致 `root` 权限冲突（Issue #4 / #7）** | 遵循 LinuxServer `PUID`/`PGID` 规范（不再在 Compose 中写死 `user: "1000:1000"`）；新增防符号链接的 `init-wechat-perms` 服务，按需修正核心配置及挂载目录属主（大目录默认只修顶层，可通过 `FIX_PERMS=all` 全量修复），并检测提示旧版残留悬空软链。 |
| **5. 安全加固 & 自定义 `sudo` 密码** | 支持 `SUDO_PASSWORD` / `SUDO_PASSWORD_FILE` / `SUDO_PASSWORD_HASH` 为 `abc` 设置自定义 `sudo` 密码（启动后立即从 s6 环境变量清除），也支持 `DISABLE_SUDO=true` 完全禁用 `sudo`；默认仅监听 `127.0.0.1:3000` 供本机 Nginx HTTPS 反代，并支持 `SELKIES_ALLOWED_ORIGINS` 防跨站 WebSocket 劫持。 |

> **说明**：v1.3 起不再暴露 `5901`（VNC）和 `6901`（noVNC）端口，统一使用 **`3000`（HTTP，供 Nginx 反代）** 与 **`3001`（HTTPS，自签名直连）**。如需继续使用旧版 VNC 客户端，请使用 `v1.1` / `main` 分支镜像。

---

## 快速启动

### 1. 拉取镜像（推荐）

GitHub Actions 会自动为 `v1.3` 分支构建并推送镜像到 GHCR，每月 1 号自动禁用缓存刷新最新微信版本；也可在仓库 **Actions → Docker → Run workflow** 手动触发更新：

```bash
docker pull ghcr.io/shen-chris/dsq-docker-wechat:v1.3
```

### 2. 自构建镜像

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

### 3. `docker-compose.yml`

> **注意**：
> - 请勿设置 `user: "1000:1000"`，否则会跳过容器内的 `PUID`/`PGID` 映射、自定义 `sudo` 密码配置与目录权限修复。
> - 若未设置 `SUDO_PASSWORD` / `SUDO_PASSWORD_FILE` / `SUDO_PASSWORD_HASH` 且未设置 `DISABLE_SUDO=true`，`abc` 将保持镜像默认的免密 `sudo`。

```yaml
services:
  wechat:
    image: ghcr.io/shen-chris/dsq-docker-wechat:v1.3 # 自构建请改为 dsq-docker-wechat:v1.3
    container_name: dsq-docker-wechat
    hostname: wechat
    # 默认启用 Docker seccomp 隔离；仅在个别旧内核/异常环境下按需取消注释
    # security_opt:
    #   - seccomp:unconfined
    environment:
      - PUID=1000                          # 改为宿主机用户 UID（执行 id -u 查看）
      - PGID=1000                          # 改为宿主机用户 GID（执行 id -g 查看）
      - TZ=Asia/Shanghai
      - LC_ALL=zh_CN.UTF-8
      # --- 网页登录认证（强烈建议设置强密码）---
      - CUSTOM_USER=wechat
      - PASSWORD=your_strong_web_password
      # 更推荐用 Docker Secret 文件替代明文环境变量：
      # - SELKIES_BASIC_AUTH_PASSWORD_FILE=/run/secrets/web_password
      # --- 自定义 sudo 密码（优先级：DISABLE_SUDO > SUDO_PASSWORD_FILE > SUDO_PASSWORD > SUDO_PASSWORD_HASH）---
      - SUDO_PASSWORD=your_strong_sudo_password
      # - SUDO_PASSWORD_FILE=/run/secrets/sudo_password
      # - SUDO_PASSWORD_HASH=$$y$$...      # 已加密的 shadow 哈希（Compose 中 $ 需写成 $$）
      # - DISABLE_SUDO=true                # 取消注释可彻底禁用 sudo
      # --- 安全与功能开关 ---
      - SELKIES_ALLOWED_ORIGINS=https://wechat.example.com # 改为你的 HTTPS 反代域名，防止跨站 WebSocket 劫持
      - START_DOCKER=false                 # 关闭容器内 Docker-in-Docker
      - NO_GAMEPAD=true                    # 禁用不需要的虚拟手柄
      - AUTO_START_WECHAT=true             # 设为 false 可仅启动 XFCE 桌面
      # - FIX_PERMS=all                    # 仅在迁移后大目录内部存在大量权限错乱时临时开启一次
    volumes:
      # 推荐：统一持久化 /config（包含微信数据、桌面配置、雾凇拼音词库与配置）
      - /path/to/config:/config
      # 可选：单独直接映射微信数据/文件/下载目录（注意 LC_ALL=zh_CN.UTF-8 时实际目录为 /config/文档/xwechat_files）
      # - /path/to/xwechat:/config/.xwechat
      # - /path/to/xwechat_files:/config/文档/xwechat_files
      # - /path/to/downloads:/config/下载
    ports:
      # 推荐仅绑定本机回环给 Nginx HTTPS 反代使用，避免绕过 TLS 明文暴露
      - "127.0.0.1:3000:3000"
      # 如仅在内网直连测试，可改为：
      # - "3000:3000"
      # - "3001:3001" # HTTPS（自签名证书）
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

    location / {
        proxy_pass http://127.0.0.1:3000; # 修改为容器实际 IP/主机名与端口
        proxy_http_version 1.1;

        # WebSocket 支持（Selkies 音视频流、输入与剪贴板均复用此连接）
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;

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
- 容器已预装并预编译雾凇拼音（锁定 commit 构建），默认启用 `rime` 作为中文输入法，**无需任何手动初始化**。
- 在微信或任意应用内按 **`Ctrl + Space`** 切换中英文输入；按 **`F4`** 或 `` Ctrl + ` `` 打开 Rime 方案菜单。
- 若需调整候选词或主题，可直接在桌面菜单打开 **Fcitx5 配置**（`fcitx5-config-qt`）。所有自定义与词库均保存在 `/config/.local/share/fcitx5/rime` 与 `/config/.config/fcitx5`，重启容器自动保留。

### 3. 扩展安装 QQ / Telegram 等软件
在桌面打开终端执行（若设置了 `SUDO_PASSWORD`，输入对应密码；若设置了 `DISABLE_SUDO=true`，需在宿主机使用 `docker exec -u 0` 安装）：

```bash
sudo dpkg -i xxx.deb
sudo apt-get install -f -y
```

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

## 常见问题

- **访问网页黑屏或无法连接**：检查 Nginx 是否配置了 `map $http_upgrade $connection_upgrade` 正确透传 WebSocket，确认关闭了 `proxy_buffering`，并检查 `SELKIES_ALLOWED_ORIGINS` 是否与实际访问的 `https://域名` 完全一致（含协议与端口）。
- **无法使用麦克风或剪贴板**：确认是通过 `https://`（或 `http://localhost`）访问，且浏览器未拒绝麦克风/剪贴板权限。
- **微信未自启或需手动重启**：检查桌面是否有“微信”快捷方式，或在终端执行 `/usr/local/bin/wechat-launch`。
- **安全提醒**：请务必同时设置网页密码（`PASSWORD` 或 `SELKIES_BASIC_AUTH_PASSWORD_FILE`）与自定义 `SUDO_PASSWORD`（或 `DISABLE_SUDO=true`），并通过 HTTPS 反代（建议配合 Authelia / Authentik / VPN）访问，勿将未加密 HTTP `3000` 直接暴露到公网。
