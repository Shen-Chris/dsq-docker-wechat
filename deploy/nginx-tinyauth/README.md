# Nginx SSL + Tinyauth v5 + dsq-docker-wechat 一键部署

本目录提供一套单 `docker-compose.yml` 一键部署栈：
- **Nginx (`nginx:1.27-alpine`)**：唯一对外暴露 HTTPS 端口，内置 WebSocket 透传、`$http_host` 端口保留、登录限流（`limit_req`）与安全响应头；
- **Tinyauth v5 (`ghcr.io/tinyauthapp/tinyauth:v5`)**：超轻量认证网关（约 15–30MB 内存），支持 bcrypt 密码、**TOTP 2FA 双因素认证**与登录失败锁定，不暴露宿主机端口；
- **微信容器 (`dsq-docker-wechat:v1.3`)**：仅在内部 Docker 网络运行，**不向宿主机映射 `3000/3001`**，避免绕过认证网关，也无需再设置容器内 `PASSWORD` 造成双重弹窗。

> **域名要求**：Tinyauth 通过父域名共享 Cookie，因此 `AUTH_DOMAIN` 与 `WECHAT_DOMAIN` **必须处于同一父域名下**（例如 `auth.example.com` 与 `wechat.example.com`），不要使用 `duckdns.org` 等根级动态域名直挂（需使用 `auth.你的子域.duckdns.org` 与 `wechat.你的子域.duckdns.org`）。

## 4 步快速启动

1. **复制环境变量模板并修改域名**
   ```bash
   cp .env.example .env
   chmod 600 .env
   vim .env
   ```
   > 若 `HTTPS_PORT` 不是 `443`（例如 `8443`），`TINYAUTH_APPURL` 必须同步带上端口：`https://auth.example.com:8443`。

2. **放入 SSL 证书（建议泛域名证书 `*.example.com`）**
   ```bash
   mkdir -p certs
   cp /你的证书路径/fullchain.pem certs/fullchain.pem
   cp /你的证书路径/privkey.pem   certs/privkey.pem
   chmod 600 certs/privkey.pem
   ```
   如果两个子域证书分开存放，可在 `.env` 中分别指定 `WECHAT_SSL_CERT` / `AUTH_SSL_CERT`。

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
   访问 `https://wechat.example.com`（或自定义端口）即可自动跳转至 Tinyauth 登录页，登录成功后进入微信桌面。

## 常用验证与排错

- 检查 Nginx 配置语法：`docker exec dsq-wechat-nginx nginx -t`
- 查看 Tinyauth 日志：`docker logs -f dsq-wechat-tinyauth`
- 验证端口隔离：`docker port dsq-docker-wechat` 与 `docker port dsq-wechat-tinyauth` 均应为空（只有 `nginx` 对外映射 `443`）。
- 若登录重定向无限循环：确认 `TINYAUTH_APPURL` 的协议、域名和端口与浏览器地址栏完全一致，且两域名共享同一父域名。
