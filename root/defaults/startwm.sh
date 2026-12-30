#!/bin/bash

# the desktop owns its cursor and Qt theme, not the base defaults
unset XCURSOR_THEME QT_QPA_PLATFORMTHEME

# Locale and Fcitx5 input method environment
export LANG="${LC_ALL:-zh_CN.UTF-8}"
export LANGUAGE="${LANGUAGE:-zh_CN:zh}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export QT_IM_MODULES="fcitx;ibus"
export XMODIFIERS="@im=fcitx"
export SDL_IM_MODULE=fcitx
export INPUT_METHOD=fcitx

# Default XFCE settings
if [ ! -d "${HOME}/.config/xfce4/xfconf/xfce-perchannel-xml" ]; then
  mkdir -p "${HOME}/.config/xfce4/xfconf/xfce-perchannel-xml"
  cp /defaults/xfce/* "${HOME}/.config/xfce4/xfconf/xfce-perchannel-xml/"
fi

# Seed pre-compiled Rime-ice (雾凇拼音) on first start without overwriting user data
RIME_USER_DIR="${HOME}/.local/share/fcitx5/rime"
if [ -d /defaults/rime-ice ] && [ ! -f "${RIME_USER_DIR}/rime_ice.schema.yaml" ]; then
  mkdir -p "${RIME_USER_DIR}"
  cp -rn /defaults/rime-ice/. "${RIME_USER_DIR}/"
fi

# Seed Fcitx5 config and profile on first start
FCITX5_CONF_DIR="${HOME}/.config/fcitx5"
mkdir -p "${FCITX5_CONF_DIR}"
if [ ! -f "${FCITX5_CONF_DIR}/profile" ]; then
  cp /defaults/fcitx5/profile "${FCITX5_CONF_DIR}/profile"
fi
if [ ! -f "${FCITX5_CONF_DIR}/config" ]; then
  cp /defaults/fcitx5/config "${FCITX5_CONF_DIR}/config"
fi

# Ensure localized XDG user directories exist (桌面 / 文档 / 下载)
if command -v xdg-user-dirs-update >/dev/null 2>&1; then
  xdg-user-dirs-update || true
fi

# Autostart entries
AUTOSTART_DIR="${HOME}/.config/autostart"
mkdir -p "${AUTOSTART_DIR}"
if [ ! -f "${AUTOSTART_DIR}/fcitx5.desktop" ]; then
  cp /defaults/xdg-autostart/fcitx5.desktop "${AUTOSTART_DIR}/fcitx5.desktop"
fi

if [ "${AUTO_START_WECHAT,,}" != "false" ]; then
  if [ ! -f "${AUTOSTART_DIR}/wechat.desktop" ]; then
    cp /defaults/xdg-autostart/wechat.desktop "${AUTOSTART_DIR}/wechat.desktop"
  fi
else
  rm -f "${AUTOSTART_DIR}/wechat.desktop"
fi

# Desktop shortcut for WeChat
DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || echo "${HOME}/Desktop")"
mkdir -p "${DESKTOP_DIR}"
if [ ! -f "${DESKTOP_DIR}/wechat.desktop" ]; then
  cp /defaults/xdg-autostart/wechat.desktop "${DESKTOP_DIR}/wechat.desktop"
  chmod +x "${DESKTOP_DIR}/wechat.desktop"
fi

# Start XFCE desktop session (PulseAudio is managed by Selkies for bidirectional audio/mic)
exec dbus-launch --exit-with-session /usr/bin/xfce4-session > /dev/null 2>&1
