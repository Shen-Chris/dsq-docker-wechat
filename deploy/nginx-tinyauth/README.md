# Nginx SSL + Tinyauth v5 + dsq-docker-wechat 一键部署

> **快捷导航**：[两种部署模式](#两种部署模式) · [2 步一键启动](#2-步一键启动) · [`.env.example` 配置模板](.env.example) · [`docker-compose.yml`](docker-compose.yml) · [常用验证与排错](#常用验证与排错) · [返回主 README](../../README.md)

本目录提供一套单 `docker-compose.yml`（配合可选叠加文件）部署栈，改完 `.env` 后直接执行 **`docker compose up -d`** 即可自动完成初始化并启动全部服务：
- **`tinyauth-init`（一次性初始化，无网络）**：首次启动自动读取 `.env` 中的 `AUTH_USER`、`AUTH_PASSWORD`（强制 8–72 字节校验）与 `AUTH_ENABLE_TOTP` 生成 bcrypt 哈希（默认同时开启 TOTP 2FA），自动校准 `./tinyauth` 与 `tinyauth.db` 权限（`0700`/`0600`，属主 `PUID:PGID`），并在残留 `totp-setup.txt` 或明文 `AUTH_PASSWORD` 时告警，不向日志输出任何敏感信息；
- **Nginx (`nginx:1.27-alpine`)**：唯一对外暴露 HTTPS 端口，`read_only` 只读根文件系统运行，支持 `SSL_CERTS_DIR` 直接只读挂载宿主机现有证书目录；固定 ECDHE-only TLS 1.2/1.3 加密套件、登录门户 `64k` 请求体上限、`Permissions-Policy` 安全响应头、WebSocket 透传、`$http_host` 端口保留、登录限流（HTTP `429`）、未知 SNI 握手拒收、TLS session ticket 禁用，并在 `auth_request` 剥离 `Authorization`/`X-Api-Key`（防止针对 `WECHAT_DOMAIN` 的 Basic Auth 绕过限流）；
- **Tinyauth v5 (`ghcr.io/tinyauthapp/tinyauth:v5`)**：超轻量认证网关（约 15–30MB 内存），非 root 只读运行并仅接入隔离内网 **`auth_net`**（`internal: true`，无外网出口且 `wechat` 容器不可达），支持 bcrypt 密码、**TOTP 2FA 双因素认证**、登录失败锁定与会话最大生命周期上限，不暴露宿主机端口；
- **微信容器 (`dsq-docker-wechat:v1.3`)**：仅接入业务网络 **`wechat_net`**，默认**不向宿主机映射 `3000/3001`**，且不接收 `AUTH_PASSWORD` / Selkies `PASSWORD`（避免与 Tinyauth 产生双重登录弹窗）；如需保留 SSH 隧道可叠加 `docker-compose.ssh.yml`（严格仅绑定 `127.0.0.1`）。

## 两种部署模式

| 模式 | 所需域名与证书 | 启用方式（`.env` 中 `COMPOSE_FILE`） | Cookie 范围 |
| --- | --- | --- | --- |
| **模式 1（默认）：同端口不同子域** | `wechat.example.com` + `auth.example.com`（泛域名或两张证书） | 默认（无需设置 `COMPOSE_FILE`） | 父域共享（`TINYAUTH_AUTH_SUBDOMAINSENABLED=true`） |
| **模式 2：同域名不同端口** | 单域名（如 `wechat.example.com:8443` + `:8444`，只需一张普通单域名证书） | `COMPOSE_FILE=docker-compose.yml:docker-compose.same-domain.yml` | **严格 Host-Only**（`TINYAUTH_AUTH_SUBDOMAINSENABLED=false`，不泄露给其他子域，且兼容根级 DDNS） |

> **内外网同时访问（单套账号密码，无需配 `CUSTOM_USER` / `PASSWORD`）**：  
> 在 `.env` 的 `COMPOSE_FILE` 末尾追加 `:docker-compose.ssh.yml`（例如模式 2 + SSH 为 `COMPOSE_FILE=docker-compose.yml:docker-compose.same-domain.yml:docker-compose.ssh.yml`），即可在**同一套容器栈**里同时使用：
> - **外网（Nginx SSL）**：经 Tinyauth + 2FA 保护，使用 `AUTH_USER` / `AUTH_PASSWORD` 登录，**不会出现双重密码弹窗**；
> - **内网（SSH 隧道）**：仅在 `127.0.0.1:${SSH_LOCAL_PORT:-3000}` 暴露 HTTP 端口，由 **SSH 本身提供强认证**，连接后访问 `http://localhost:3000` 直接进入微信（因此**依然不用配 `CUSTOM_USER` / `PASSWORD`**）。若跳板机无法 ProxyJump 必须绑定宿主机局域网 IP，请务必用防火墙仅放行跳板机 IP。

> **模式 1 域名提示**：模式 1 依赖父域名共享 Cookie，因此 `AUTH_DOMAIN` 与 `WECHAT_DOMAIN` **必须处于同一父域名下**，不要直接使用根级动态域名（如 `xxx.duckdns.org`）；若只有单域名或根级 DDNS，请选用**模式 2**。

## 2 步一键启动

1. **编辑 `.env`**
   ```bash
   cp .env.example .env
   chmod 600 .env
   vim .env
   ```
   - **必填 / 必改项**：
     - **域名与地址**：
       - 模式 1：填 `WECHAT_DOMAIN`、`AUTH_DOMAIN`、`HTTPS_PORT`（默认 `443`）与 `TINYAUTH_APPURL`（非 `443` 须带端口）。
       - 模式 2：取消注释 `COMPOSE_FILE=docker-compose.yml:docker-compose.same-domain.yml`，填 `WECHAT_DOMAIN`、`HTTPS_PORT`（如 `8443`）、`AUTH_HTTPS_PORT`（如 `8444`）与 `TINYAUTH_APPURL=https://你的域名:8444`。
     - **登录账号（全局唯一一套）**：`AUTH_USER`、`AUTH_PASSWORD`（强制 8–72 字节强密码；若含 `$` 请用单引号包裹；**不要再配置 `CUSTOM_USER` / `PASSWORD`**）。
     - **SSL 证书目录**：`SSL_CERTS_DIR=/宿主机现有证书目录`（免手动 `cp`，兼容自动续签；若使用 Certbot 且存在软链，建议填 `SSL_CERTS_DIR=/etc/letsencrypt` 并指定 `WECHAT_SSL_CERT=/etc/nginx/certs/live/你的域名/fullchain.pem`、`WECHAT_SSL_KEY=/etc/nginx/certs/live/你的域名/privkey.pem`）。
     - **微信数据目录**：`WECHAT_CONFIG_DIR=/你原来的宿主机config路径`。
   - **按需可选项**：
     - `COMPOSE_FILE`：如需同时使用内网 SSH 隧道，在末尾追加 `:docker-compose.ssh.yml`（可配合 `SSH_LOCAL_PORT=3000`）。
     - `AUTH_ENABLE_TOTP`：默认 `true` 开启 2FA；不需要可改为 `false`。
     - `DISABLE_SUDO` / `SUDO_PASSWORD`：默认 `DISABLE_SUDO=true` 最安全；如需在容器内用 `sudo` 装软件，设 `DISABLE_SUDO=false` 并填写 `SUDO_PASSWORD`。
     - `NOTIFY_*`：浏览器弹窗默认开启；如需手机 Bark 或 Webhook 推送，取消注释填写即可。

2. **一条命令启动**
   ```bash
   docker compose up -d
   ```
   若开启了 2FA（默认开启），首次启动后在终端扫码绑定并清理临时文件：
   ```bash
   cat ./tinyauth/totp-setup.txt
   # 用手机验证器扫码绑定后，立即删除二维码文件：
   rm -f ./tinyauth/totp-setup.txt
   ```
   > **初始化后安全收尾（推荐）**：账号写入 `./tinyauth/users.txt` 后，后续启动会自动跳过初始化。建议将 `.env` 中的明文 `AUTH_PASSWORD=` 留空后再执行一次 `docker compose up -d`，避免明文密码残留在 `.env` 或初始化容器元数据中。
   > 若希望**全程不在 `.env` 写明文密码**（或以后想交互式重置密码/追加用户），仍可继续使用 `./init-user.sh`。

## 常用验证与排错

- 检查合并后的 Compose 配置：`docker compose config`
- 查看初始化日志（不含任何密码/哈希/密钥）：`docker logs dsq-wechat-tinyauth-init`
- 检查 Nginx 配置语法：`docker exec dsq-wechat-nginx nginx -t`
- 查看 Tinyauth 日志：`docker logs -f dsq-wechat-tinyauth`
- 验证端口隔离：
  - `docker port dsq-wechat-tinyauth` 应为空；
  - `docker port dsq-docker-wechat` 默认应为空（叠加 `docker-compose.ssh.yml` 时仅应显示 `127.0.0.1:3000`）；
  - `docker port dsq-wechat-nginx` 模式 1 仅暴露 `HTTPS_PORT`，模式 2 暴露 `HTTPS_PORT` 与 `AUTH_HTTPS_PORT`。
- 若登录重定向无限循环：确认 `TINYAUTH_APPURL` 的协议、域名和端口与浏览器地址栏完全一致；模式 1 需确保两域名共享同一父域名，模式 2 请确认已启用 `docker-compose.same-domain.yml`。
