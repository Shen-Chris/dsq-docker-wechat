#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/tinyauth"
USERS_FILE="${DATA_DIR}/users.txt"
TMP_OUT="$(mktemp)"
USERS_TMP=""
chmod 0600 "${TMP_OUT}"
trap 'rm -f "${TMP_OUT}" "${USERS_TMP}"' EXIT

umask 077
if [[ -L "${DATA_DIR}" || -L "${USERS_FILE}" ]]; then
  echo "ERROR: 检测到符号链接（${DATA_DIR} 或 ${USERS_FILE}），出于安全考虑中止。" >&2
  exit 1
fi
if [[ -e "${USERS_FILE}" && ! -f "${USERS_FILE}" ]]; then
  echo "ERROR: ${USERS_FILE} 不是普通文件，中止。" >&2
  exit 1
fi
mkdir -p "${DATA_DIR}"
chmod 0700 "${DATA_DIR}"

read -r -p "请输入 Tinyauth 登录用户名 [wechat]: " username
username="${username:-wechat}"
if [[ ! "${username}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "ERROR: 用户名仅允许字母、数字、点、下划线和连字符。" >&2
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
pass_bytes="$(printf '%s' "${password}" | wc -c | tr -d ' ')"
if (( pass_bytes < 8 || pass_bytes > 72 )); then
  echo "ERROR: 密码长度需在 8 到 72 字节之间（公网强密码与 bcrypt 上限要求）。" >&2
  exit 1
fi

echo "=== 1. 生成 bcrypt 用户哈希（通过 stdin 传递，不暴露在宿主机进程参数中）==="
printf '%s\n' "${password}" | docker run -i --rm \
  --network none \
  --read-only \
  --tmpfs /tmp:noexec,nosuid,size=16m \
  --security-opt no-new-privileges:true \
  --cap-drop ALL \
  --entrypoint sh ghcr.io/tinyauthapp/tinyauth:v5 -c '
  IFS= read -r pw
  exec tinyauth user create --username="$1" --password="$pw"
' -- "${username}" > "${TMP_OUT}" 2>&1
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
  printf '%s\n' "${RAW_USER}" | docker run -i --rm \
    --network none \
    --read-only \
    --tmpfs /tmp:noexec,nosuid,size=16m \
    --security-opt no-new-privileges:true \
    --cap-drop ALL \
    --entrypoint sh ghcr.io/tinyauthapp/tinyauth:v5 -c '
    IFS= read -r u
    exec tinyauth totp generate --user="$u"
  ' > "${TMP_OUT}" 2>&1
  # 仅向终端展示二维码与绑定说明，过滤掉末尾含 bcrypt 哈希的回写提示行
  grep -v "Finally, add your user" "${TMP_OUT}" || true
  TOTP_USER="$(sed -E 's/\x1b\[[0-9;]*m//g' "${TMP_OUT}" | sed -n "s/^Finally, add your user '.*' back to your configuration:[[:space:]]*//p" | head -n 1 | tr -d '\r')"
  if [[ -n "${TOTP_USER}" && "${TOTP_USER}" == "${username}:"*:* ]]; then
    FINAL_USER="${TOTP_USER}"
  else
    echo "WARNING: 未能自动解析 TOTP 密钥，已保留无 2FA 的 user:hash，请手动确认。" >&2
  fi
fi

USERS_TMP="$(mktemp "${DATA_DIR}/.users.tmp.XXXXXX")"
printf '%s\n' "${FINAL_USER}" > "${USERS_TMP}"
chmod 0600 "${USERS_TMP}"

if [[ "$(id -u)" -eq 0 ]]; then
  target_uid="1000"
  target_gid="1000"
  if [[ -f "${SCRIPT_DIR}/.env" ]]; then
    env_uid="$(sed -n "s/^PUID=['\"]*\([0-9][0-9]*\)['\"]*.*/\1/p" "${SCRIPT_DIR}/.env" | head -n 1)"
    env_gid="$(sed -n "s/^PGID=['\"]*\([0-9][0-9]*\)['\"]*.*/\1/p" "${SCRIPT_DIR}/.env" | head -n 1)"
    [[ -n "${env_uid}" ]] && target_uid="${env_uid}"
    [[ -n "${env_gid}" ]] && target_gid="${env_gid}"
  fi
  chown "${target_uid}:${target_gid}" "${DATA_DIR}" "${USERS_TMP}"
  echo "已设置 ${DATA_DIR} 与 ${USERS_FILE} 属主为 ${target_uid}:${target_gid}（适配非 root Tinyauth 容器）。"
fi

mv "${USERS_TMP}" "${USERS_FILE}"
USERS_TMP=""

echo
echo '已写入 '"${USERS_FILE}"'（目录 0700、文件 0600；文件格式无需 $$ 转义）。'
echo "下一步：docker compose up -d"
