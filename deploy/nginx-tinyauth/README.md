# Nginx SSL + Tinyauth v5 网关资源目录

> **快捷导航**：[返回主 README](../../README.md) · [根目录 `docker-compose.yml`](../../docker-compose.yml) · [根目录 `.env.example`](../../.env.example)

本目录存放 **Nginx 安全反向代理模板** 与 **Tinyauth 初始化脚本**，由仓库根目录**唯一一份 [`docker-compose.yml`](../../docker-compose.yml) + [`.env.example`](../../.env.example)** 直接驱动，无需再单独进入子目录或维护第二份配置。

## 直接在仓库根目录一键启动

```bash
cp .env.example .env
chmod 600 .env
vim .env
docker compose up -d
```

在根目录 `.env` 中只需修改 `COMPOSE_PROFILES`（**所有模式共用 `AUTH_USER` / `AUTH_PASSWORD`，无需配置 `CUSTOM_USER` / `PASSWORD`**）：

| `COMPOSE_PROFILES` | 模式说明 | 域名 / 证书 | Cookie 范围 | SSH 本地隧道 |
| --- | --- | --- | --- | --- |
| `standalone`（默认） | 仅启动微信单容器 | 无需域名/证书 | — | `127.0.0.1:3000` |
| **`gateway`（公网推荐）** | Nginx SSL + Tinyauth 2FA（同域名双端口）+ 微信 | 单域名 + 一张普通证书 | 严格 Host-Only | 同时开启（`127.0.0.1:3000`） |
| `gateway-subdomain` | Nginx SSL + Tinyauth 2FA（双子域 443）+ 微信 | 双子域（同父域）+ 泛域名/两张证书 | 父域共享 | 同时开启（`127.0.0.1:3000`） |

> 切换模式前请先执行：`docker compose --profile '*' down`。

## 安全加固一览

- **`tinyauth-init`（无网络一次性初始化）**：读取 `AUTH_USER` / `AUTH_PASSWORD`（强制 8–72 字节校验）/ `AUTH_ENABLE_TOTP`，生成 bcrypt 哈希与 TOTP 2FA；自动收紧 `./tinyauth` 与 `tinyauth.db` 权限（`0700`/`0600`），残留 `totp-setup.txt` 或明文 `AUTH_PASSWORD` 时输出告警，绝不打印任何密码/哈希/密钥。
- **Nginx (`nginx:1.27-alpine`)**：`read_only` 只读根文件系统运行；固定 ECDHE-only TLS 1.2/1.3 加密套件、登录门户 `64k` 请求体上限、`Permissions-Policy` 安全响应头、登录限流（HTTP `429`）、未知 SNI 握手拒收、TLS session ticket 禁用，并在 `auth_request` 剥离 `Authorization`/`X-Api-Key`（阻止针对 `WECHAT_DOMAIN` 的 Basic Auth 绕过限流）。
- **网络隔离**：`tinyauth` 仅接入 `auth_net`（`internal: true`，无外网出口且 `wechat` 不可达）；`wechat` 仅接入 `wechat_net`，且故意不接收 `PASSWORD`/`AUTH_PASSWORD`（避免双重弹窗）。

## 2FA 绑定与安全收尾

若 `AUTH_ENABLE_TOTP=true`（默认开启），首次启动后在终端扫码绑定并立即删除二维码文件：

```bash
cat ./tinyauth/totp-setup.txt
rm -f ./tinyauth/totp-setup.txt
```

随后建议将根目录 `.env` 中的明文 `AUTH_PASSWORD=` 留空，再执行一次 `docker compose up -d`（账号已保存在 `./tinyauth/users.txt`，不会重复初始化）。如需全程不在 `.env` 写明文密码或重置密码，可直接运行 `./deploy/nginx-tinyauth/init-user.sh`。

## 常用验证与排错

- 检查合并配置：`docker compose config`
- 查看初始化日志（不含敏感信息）：`docker logs dsq-wechat-tinyauth-init`
- 检查 Nginx 配置语法：`docker exec dsq-wechat-nginx nginx -t`
- 验证端口隔离：`docker port dsq-wechat-tinyauth` 应为空；`docker port dsq-docker-wechat` 仅应显示 `127.0.0.1:3000`。
- 若登录重定向循环：确认 `TINYAUTH_APPURL` 的协议、域名和端口与浏览器地址栏完全一致；`gateway-subdomain` 模式下 `AUTH_DOMAIN` 与 `WECHAT_DOMAIN` 须共享同一父域名。
