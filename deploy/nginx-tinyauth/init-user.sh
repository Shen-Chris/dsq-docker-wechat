#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/tinyauth"
USERS_FILE="${DATA_DIR}/users.txt"
TMP_OUT="$(mktemp)"
chmod 0600 "${TMP_OUT}"
trap 'rm -f "${TMP_OUT}"' EXIT

mkdir -p "${DATA_DIR}"

read -r -p "请输入 Tinyauth 登录用户名 [wechat]: " username
username="${username:-wechat}"
if [[ "${username}" == *:* ]]; then
  echo "ERROR: 用户名不能包含冒号 ':'。" >&2
  exit 1
fi

read -r -s -p "请输入登录密码（输入不回显）: " password
echo
read -r -s -p "请再次确认密码: " password_confirm
echo
if [[ -z "${password}" || "${password}" != "${password_confirm}" ]]; then
  echo "ERROR: 密码为空或两次输入不一致。" >&2
  exit 1
fi

echo "=== 1. 生成 bcrypt 用户哈希 ==="
docker run --rm ghcr.io/tinyauthapp/tinyauth:v5 \
  user create --username "${username}" --password "${password}" > "${TMP_OUT}" 2>&1
unset password password_confirm

RAW_USER="$(sed -E 's/\x1b\[[0-9;]*m//g' "${TMP_OUT}" | sed -n 's/^TINYAUTH_AUTH_USERS=//p' | head -n 1 | tr -d '\r')"
if [[ -z "${RAW_USER}" || "${RAW_USER}" != "${username}:"* ]]; then
  echo "ERROR: 未能从 Tinyauth 输出中解析到 user:hash。" >&2
  exit 1
fi

FINAL_USER="${RAW_USER}"
read -r -p "是否同时启用 TOTP 双因素认证 (2FA)? [Y/n]: " enable_totp
if [[ "${enable_totp,,}" != "n" && "${enable_totp,,}" != "no" ]]; then
  echo "=== 2. 请使用手机验证器（Google Authenticator / 1Password / iOS 密码）扫描二维码 ==="
  docker run --rm ghcr.io/tinyauthapp/tinyauth:v5 \
    totp generate --user "${RAW_USER}" | tee "${TMP_OUT}"
  TOTP_USER="$(sed -E 's/\x1b\[[0-9;]*m//g' "${TMP_OUT}" | sed -n "s/^Finally, add your user '.*' back to your configuration:[[:space:]]*//p" | head -n 1 | tr -d '\r')"
  if [[ -n "${TOTP_USER}" && "${TOTP_USER}" == "${username}:"*:* ]]; then
    FINAL_USER="${TOTP_USER}"
  else
    echo "WARNING: 未能自动解析 TOTP 密钥，已保留无 2FA 的 user:hash，请手动确认。" >&2
  fi
fi

umask 077
printf '%s\n' "${FINAL_USER}" > "${USERS_FILE}"
chmod 0640 "${USERS_FILE}"
echo
echo "已写入 ${USERS_FILE}（权限 0640；文件格式无需 $$ 转义）。"
echo "下一步：docker compose up -d"
