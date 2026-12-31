#!/bin/sh
set -eu
umask 077

DATA_DIR="/data"
USERS_FILE="${DATA_DIR}/users.txt"
TOTP_FILE="${DATA_DIR}/totp-setup.txt"

# 1. 校验并归一化 PUID / PGID（仅允许纯数字，默认 1000）
TARGET_UID="${PUID:-1000}"
TARGET_GID="${PGID:-1000}"
case "${TARGET_UID}" in
  ''|*[!0-9]*) TARGET_UID="1000" ;;
esac
case "${TARGET_GID}" in
  ''|*[!0-9]*) TARGET_GID="1000" ;;
esac

# 2. 防符号链接劫持与非常规文件校验
if [ -L "${DATA_DIR}" ] || [ -L "${USERS_FILE}" ] || [ -L "${TOTP_FILE}" ]; then
  echo "[tinyauth-init] ERROR: 检测到符号链接（/data、users.txt 或 totp-setup.txt），出于安全考虑中止启动。" >&2
  exit 1
fi
if [ -e "${USERS_FILE}" ] && [ ! -f "${USERS_FILE}" ]; then
  echo "[tinyauth-init] ERROR: ${USERS_FILE} 不是普通文件，中止启动。" >&2
  exit 1
fi
if [ -e "${TOTP_FILE}" ] && [ ! -f "${TOTP_FILE}" ]; then
  echo "[tinyauth-init] ERROR: ${TOTP_FILE} 不是普通文件，中止启动。" >&2
  exit 1
fi

mkdir -p "${DATA_DIR}"
chmod 0700 "${DATA_DIR}"
chown "${TARGET_UID}:${TARGET_GID}" "${DATA_DIR}"

# 3. 幂等快速路径：users.txt 已存在且非空则仅校准权限并直接退出
if [ -s "${USERS_FILE}" ]; then
  chmod 0600 "${USERS_FILE}"
  chown "${TARGET_UID}:${TARGET_GID}" "${USERS_FILE}"
  if [ -f "${TOTP_FILE}" ] && [ ! -L "${TOTP_FILE}" ]; then
    chmod 0600 "${TOTP_FILE}"
    chown "${TARGET_UID}:${TARGET_GID}" "${TOTP_FILE}"
    echo "[tinyauth-init] WARNING: 检测到 /data/totp-setup.txt 仍存在，扫码绑定 2FA 后请立即删除该文件（rm -f ./tinyauth/totp-setup.txt）。" >&2
  fi
  for db_file in "${DATA_DIR}/tinyauth.db" "${DATA_DIR}/tinyauth.db-wal" "${DATA_DIR}/tinyauth.db-shm"; do
    if [ -f "${db_file}" ] && [ ! -L "${db_file}" ]; then
      chmod 0600 "${db_file}"
      chown "${TARGET_UID}:${TARGET_GID}" "${db_file}"
    fi
  done
  if [ -n "${AUTH_PASSWORD:-}" ]; then
    echo "[tinyauth-init] WARNING: 账号已初始化，但环境变量 AUTH_PASSWORD 仍非空，建议清空 .env 中的 AUTH_PASSWORD= 并重新执行 docker compose up -d。" >&2
  fi
  echo "[tinyauth-init] 检测到已有 /data/users.txt，跳过初始化（已校验权限）。"
  exit 0
fi

# 4. 首次初始化：校验用户名与密码（绝不打印密码、哈希或 TOTP 密钥到日志）
USERNAME="${AUTH_USER:-wechat}"
if ! printf '%s' "${USERNAME}" | grep -qE '^[A-Za-z0-9._-]+$'; then
  echo "[tinyauth-init] ERROR: AUTH_USER 仅允许字母、数字、点、下划线和连字符。" >&2
  exit 1
fi

PASS_VAL=""
if [ -n "${AUTH_PASSWORD_FILE:-}" ]; then
  if [ -L "${AUTH_PASSWORD_FILE}" ] || [ ! -f "${AUTH_PASSWORD_FILE}" ] || [ ! -r "${AUTH_PASSWORD_FILE}" ]; then
    echo "[tinyauth-init] ERROR: AUTH_PASSWORD_FILE 不可读或不是普通文件。" >&2
    exit 1
  fi
  IFS= read -r PASS_VAL < "${AUTH_PASSWORD_FILE}" || true
  PASS_VAL="$(printf '%s' "${PASS_VAL}" | tr -d '\r')"
else
  PASS_VAL="${AUTH_PASSWORD:-}"
fi

if [ -z "${PASS_VAL}" ]; then
  echo "[tinyauth-init] ERROR: 未找到 /data/users.txt 且未设置 AUTH_PASSWORD，无法初始化 Tinyauth 账号。" >&2
  echo "[tinyauth-init] 请在 .env 中设置 AUTH_PASSWORD 后重新执行 docker compose up -d，或手动运行 ./deploy/nginx-tinyauth/init-user.sh。" >&2
  exit 1
fi

ORIG_LEN="$(printf '%s' "${PASS_VAL}" | wc -c)"
CLEAN_LEN="$(printf '%s' "${PASS_VAL}" | tr -d '\r\n' | wc -c)"
if [ "${ORIG_LEN}" -ne "${CLEAN_LEN}" ]; then
  echo "[tinyauth-init] ERROR: AUTH_PASSWORD 不能包含换行符。" >&2
  exit 1
fi

PASS_BYTES="$(printf '%s' "${PASS_VAL}" | wc -c | tr -d ' ')"
if [ "${PASS_BYTES}" -lt 8 ]; then
  echo "[tinyauth-init] ERROR: AUTH_PASSWORD 长度不能少于 8 字节（公网暴露请使用强密码）。" >&2
  exit 1
fi
if [ "${PASS_BYTES}" -gt 72 ]; then
  echo "[tinyauth-init] ERROR: AUTH_PASSWORD 长度不能超过 72 字节（bcrypt 算法上限）。" >&2
  exit 1
fi

TMP_USER="$(mktemp /tmp/ta-user.XXXXXX)"
TMP_TOTP="$(mktemp /tmp/ta-totp.XXXXXX)"
USERS_TMP="$(mktemp "${DATA_DIR}/.users.tmp.XXXXXX")"
TOTP_TMP="$(mktemp "${DATA_DIR}/.totp.tmp.XXXXXX")"
cleanup() {
  rm -f "${TMP_USER}" "${TMP_TOTP}" "${USERS_TMP}" "${TOTP_TMP}"
}
trap cleanup EXIT

# 5. 生成 bcrypt 用户哈希（使用 --flag=value 避免以 '-' 开头的密码被误解析为参数）
if ! tinyauth user create --username="${USERNAME}" --password="${PASS_VAL}" > "${TMP_USER}" 2>&1; then
  echo "[tinyauth-init] ERROR: tinyauth user create 执行失败。" >&2
  exit 1
fi
unset PASS_VAL

ESC="$(printf '\033')"
RAW_USER="$(sed -E "s/${ESC}\[[0-9;]*m//g" "${TMP_USER}" | sed -n 's/^TINYAUTH_AUTH_USERS=//p' | head -n 1 | tr -d '\r')"
case "${RAW_USER}" in
  "${USERNAME}:"*) ;;
  *)
    echo "[tinyauth-init] ERROR: 未能从 Tinyauth 输出中解析到有效 user:hash。" >&2
    exit 1
    ;;
esac

# 6. 可选生成 TOTP 2FA（默认开启；二维码仅写入 0600 文件，不输出到 docker logs）
ENABLE_TOTP_NORM="$(printf '%s' "${AUTH_ENABLE_TOTP:-true}" | tr '[:upper:]' '[:lower:]')"
ENABLE_TOTP="true"
case "${ENABLE_TOTP_NORM}" in
  0|false|no|off|none) ENABLE_TOTP="false" ;;
esac

FINAL_USER="${RAW_USER}"
if [ "${ENABLE_TOTP}" = "true" ]; then
  if ! tinyauth totp generate --user="${RAW_USER}" > "${TMP_TOTP}" 2>&1; then
    echo "[tinyauth-init] ERROR: tinyauth totp generate 执行失败。" >&2
    exit 1
  fi
  TOTP_USER="$(sed -E "s/${ESC}\[[0-9;]*m//g" "${TMP_TOTP}" | sed -n "s/^Finally, add your user '.*' back to your configuration:[[:space:]]*//p" | head -n 1 | tr -d '\r')"
  case "${TOTP_USER}" in
    "${USERNAME}:"*:*)
      FINAL_USER="${TOTP_USER}"
      ;;
    *)
      echo "[tinyauth-init] ERROR: 未能从 Tinyauth 输出中解析到有效 TOTP 密钥。" >&2
      exit 1
      ;;
  esac

  # 保留 ANSI 配色以便终端扫码，同时剔除末尾含 bcrypt 哈希的回写提示行
  if ! grep -v "Finally, add your user" "${TMP_TOTP}" > "${TOTP_TMP}"; then
    echo "[tinyauth-init] ERROR: 写入 /data/totp-setup.txt 失败。" >&2
    exit 1
  fi
  chmod 0600 "${TOTP_TMP}"
  chown "${TARGET_UID}:${TARGET_GID}" "${TOTP_TMP}"
  mv "${TOTP_TMP}" "${TOTP_FILE}"
fi

# 7. 原子写入 users.txt
printf '%s\n' "${FINAL_USER}" > "${USERS_TMP}"
chmod 0600 "${USERS_TMP}"
chown "${TARGET_UID}:${TARGET_GID}" "${USERS_TMP}"
mv "${USERS_TMP}" "${USERS_FILE}"

echo "[tinyauth-init] 已为用户 '${USERNAME}' 自动生成 /data/users.txt（0600，属主 ${TARGET_UID}:${TARGET_GID}）。"
if [ "${ENABLE_TOTP}" = "true" ]; then
  echo "[tinyauth-init] 已开启 2FA：请执行 cat ./tinyauth/totp-setup.txt 扫码绑定手机验证器，绑定后请立即删除 ./tinyauth/totp-setup.txt。"
fi
echo "[tinyauth-init] 安全建议：初始化完成后建议删除 .env 中的明文 AUTH_PASSWORD 并重新执行 docker compose up -d，避免明文密码残留在配置或初始化容器元数据中。"
