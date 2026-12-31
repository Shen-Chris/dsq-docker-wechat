# Nginx SSL + Tinyauth v5 + dsq-docker-wechat 一键部署

本目录提供一套单 `docker-compose.yml`（配合可选叠加文件）部署栈：
- **Nginx (`nginx:1.27-alpine`)**：唯一对外暴露 HTTPS 端口，内置 WebSocket 透传、`$http_host` 端口保留、登录限流（HTTP `429`）、未知 SNI 握手拒收、TLS session ticket 禁用与安全响应头；
- **Tinyauth v5 (`ghcr.io/tinyauthapp/tinyauth:v5`)**：超轻量认证网关（约 15–30MB 内存），支持 bcrypt 密码、**TOTP 2FA 双因素认证**、登录失败锁定与会话最大生命周期上限，不暴露宿主机端口；
- **微信容器 (`dsq-docker-wechat:v1.3`)**：默认仅在内部 Docker 网络运行，**不向宿主机映射 `3000/3001`**，避免绕过认证网关，也无需再设置容器内 `PASSWORD` 造成双重弹窗；如需保留 SSH 隧道可叠加 `docker-compose.ssh.yml`（严格仅绑定 `127.0.0.1`）。

## 两种部署模式

| 模式 | 所需域名与证书 | 启用方式（`.env` 中 `COMPOSE_FILE`） | Cookie 范围 |
| --- | --- | --- | --- |
| **模式 1（默认）：同端口不同子域** | `wechat.example.com` + `auth.example.com`（泛域名或两张证书） | 默认（无需设置 `COMPOSE_FILE`） | 父域共享（`TINYAUTH_AUTH_SUBDOMAINSENABLED=true`） |
| **模式 2：同域名不同端口** | 单域名（如 `wechat.example.com:8443` + `:8444`，只需一张普通单域名证书） | `COMPOSE_FILE=docker-compose.yml:docker-compose.same-domain.yml` | **严格 Host-Only**（`TINYAUTH_AUTH_SUBDOMAINSENABLED=false`，不泄露给其他子域，且兼容根级 DDNS） |

> **可选叠加 SSH 隧道**：在 `.env` 的 `COMPOSE_FILE` 末尾追加 `:docker-compose.ssh.yml`（模式 1 为 `COMPOSE_FILE=docker-compose.yml:docker-compose.ssh.yml`），即可仅在 `127.0.0.1:${SSH_LOCAL_PORT:-3000}` 暴露 HTTP 端口供 SSH 隧道免证书访问，同时公网依旧强制经过 Nginx SSL + Tinyauth 2FA。

> **模式 1 域名提示**：模式 1 依赖父域名共享 Cookie，因此 `AUTH_DOMAIN` 与 `WECHAT_DOMAIN` **必须处于同一父域名下**，不要直接使用根级动态域名（如 `xxx.duckdns.org`）；若只有单域名或根级 DDNS，请选用**模式 2**。

## 4 步快速启动

1. **复制环境变量模板并按模式填写**
   ```bash
   cp .env.example .env
   chmod 600 .env
   vim .env
   ```
   - **模式 1**：填写 `WECHAT_DOMAIN`、`AUTH_DOMAIN`、`HTTPS_PORT`（默认 `443`）与 `TINYAUTH_APPURL`（非 `443` 时必须带上端口，如 `https://auth.example.com:8443`）。
   - **模式 2**：取消注释 `COMPOSE_FILE=docker-compose.yml:docker-compose.same-domain.yml`，填写 `WECHAT_DOMAIN`、`HTTPS_PORT`（如 `8443`）、`AUTH_HTTPS_PORT`（如 `8444`）与 `TINYAUTH_APPURL=https://你的域名:8444`（`AUTH_DOMAIN` 自动复用 `WECHAT_DOMAIN`）。

2. **放入 SSL 证书**
   ```bash
   mkdir -p certs
   cp /你的证书路径/fullchain.pem certs/fullchain.pem
   cp /你的证书路径/privkey.pem   certs/privkey.pem
   chmod 600 certs/privkey.pem
   ```
   模式 1 如两子域证书分开存放，可在 `.env` 中分别指定 `WECHAT_SSL_CERT` / `AUTH_SSL_CERT`。

3. **创建 Tinyauth 登录账号（可选开启 TOTP 2FA）**
   ```bash
   chmod +x init-user.sh
   ./init-user.sh
   ```
   > `tinyauth` 容器已加固为非 root（`${PUID}:${PGID}`）+ 只读根文件系统 + `cap_drop: ALL`；脚本会自动将 `./tinyauth` 设为 `0700`、`users.txt` 设为 `0600`（如用 `root` 运行脚本，会按 `.env` 中的 `PUID`/`PGID` 自动设置属主）。如需手动写入 `./tinyauth/users.txt`，格式为 `用户名:bcrypt哈希` 或 `用户名:bcrypt哈希:TOTP密钥`（**写入文件时不要把 `$` 写成 `$$`**，只有直接写在 Compose 环境变量里才需要转义 `$$`）。

4. **一键启动**
   ```bash
   docker compose up -d
   ```
   浏览器打开 `https://你的域名`（或 `:8443`）即可自动跳转至 Tinyauth 登录页，登录成功后进入微信桌面。

## 常用验证与排错

- 检查合并后的 Compose 配置：`docker compose config`
- 检查 Nginx 配置语法：`docker exec dsq-wechat-nginx nginx -t`
- 查看 Tinyauth 日志：`docker logs -f dsq-wechat-tinyauth`
- 验证端口隔离：
  - `docker port dsq-wechat-tinyauth` 应为空；
  - `docker port dsq-docker-wechat` 默认应为空（叠加 `docker-compose.ssh.yml` 时仅应显示 `127.0.0.1:3000`）；
  - `docker port dsq-wechat-nginx` 模式 1 仅暴露 `HTTPS_PORT`，模式 2 暴露 `HTTPS_PORT` 与 `AUTH_HTTPS_PORT`。
- 若登录重定向无限循环：确认 `TINYAUTH_APPURL` 的协议、域名和端口与浏览器地址栏完全一致；模式 1 需确保两域名共享同一父域名，模式 2 请确认已启用 `docker-compose.same-domain.yml`。
