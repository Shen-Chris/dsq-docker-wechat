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
export XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-XFCE}"
export DESKTOP_SESSION="${DESKTOP_SESSION:-xfce}"

# Default XFCE settings
FRESH_XFCE=false
XFCE_XML_DIR="${HOME}/.config/xfce4/xfconf/xfce-perchannel-xml"
if [ ! -d "${XFCE_XML_DIR}" ]; then
  mkdir -p "${XFCE_XML_DIR}"
  cp /defaults/xfce/* "${XFCE_XML_DIR}/"
  FRESH_XFCE=true
fi

# Seed pre-compiled Rime-ice (雾凇拼音) on first start without overwriting user data
RIME_USER_DIR="${HOME}/.local/share/fcitx5/rime"
if [ -d /defaults/rime-ice ] && [ ! -f "${RIME_USER_DIR}/rime_ice.schema.yaml" ]; then
  mkdir -p "${RIME_USER_DIR}"
  cp -a /defaults/rime-ice/. "${RIME_USER_DIR}/"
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

if [[ "${NOTIFY_ENABLED,,}" != "false" && "${NOTIFY_ENABLED,,}" != "0" && "${NOTIFY_ENABLED,,}" != "off" && "${NOTIFY_ENABLED,,}" != "no" ]]; then
  if [ -f /defaults/xdg-autostart/dsq-notify.desktop ] && [ ! -f "${AUTOSTART_DIR}/dsq-notify.desktop" ]; then
    cp /defaults/xdg-autostart/dsq-notify.desktop "${AUTOSTART_DIR}/dsq-notify.desktop"
  fi
else
  rm -f "${AUTOSTART_DIR}/dsq-notify.desktop"
fi

# Desktop shortcut for WeChat
DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || echo "${HOME}/Desktop")"
mkdir -p "${DESKTOP_DIR}"
if [ ! -f "${DESKTOP_DIR}/wechat.desktop" ]; then
  cp /defaults/xdg-autostart/wechat.desktop "${DESKTOP_DIR}/wechat.desktop"
  chmod +x "${DESKTOP_DIR}/wechat.desktop"
fi

# Apply optional desktop appearance preset / overrides before xfce4-session starts (zero race with xfconfd)
target_icon_size=""
target_panel_size=""
target_panel_icon_size=""

if [[ "${DISPLAY_PRESET,,}" == "pad" ]]; then
  target_icon_size="76"
  target_panel_size="38"
  target_panel_icon_size="24"
elif [[ "${FRESH_XFCE}" == "true" ]]; then
  # Slightly taller default panel prevents 2-line clock overlap at 120-144 DPI on fresh /config
  target_panel_size="32"
  target_panel_icon_size="20"
fi

if [[ "${DESKTOP_ICON_SIZE:-}" =~ ^[0-9]+$ ]] && [ "${DESKTOP_ICON_SIZE}" -ge 16 ] && [ "${DESKTOP_ICON_SIZE}" -le 192 ]; then
  target_icon_size="${DESKTOP_ICON_SIZE}"
fi
if [[ "${PANEL_SIZE:-}" =~ ^[0-9]+$ ]] && [ "${PANEL_SIZE}" -ge 16 ] && [ "${PANEL_SIZE}" -le 128 ]; then
  target_panel_size="${PANEL_SIZE}"
fi
if [[ "${PANEL_ICON_SIZE:-}" =~ ^[0-9]+$ ]] && [ "${PANEL_ICON_SIZE}" -ge 0 ] && [ "${PANEL_ICON_SIZE}" -le 128 ]; then
  target_panel_icon_size="${PANEL_ICON_SIZE}"
fi

if [ -n "${target_icon_size}" ] || [ -n "${target_panel_size}" ] || [ -n "${target_panel_icon_size}" ]; then
  mkdir -p "${XFCE_XML_DIR}"
  python3 - "${XFCE_XML_DIR}" "${target_icon_size}" "${target_panel_size}" "${target_panel_icon_size}" <<'PY' || true
import os
import re
import sys
import xml.etree.ElementTree as ET

xml_dir, icon_size, panel_size, panel_icon_size = sys.argv[1:5]

def load_channel(path, channel_name):
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read()
        # Upstream XFCE 4.20 writes XML 1.1 headers which Python Expat rejects.
        raw = re.sub(r'<\?xml\s+version="1\.1"', '<?xml version="1.0"', raw, count=1)
        return ET.fromstring(raw)
    return ET.Element("channel", {"name": channel_name, "version": "1.0"})

def ensure_prop(parent, name, prop_type="empty", value=None):
    for child in parent.findall("property"):
        if child.get("name") == name:
            child.set("type", prop_type)
            if value is not None:
                child.set("value", str(value))
            elif "value" in child.attrib:
                del child.attrib["value"]
            return child
    attrs = {"name": name, "type": prop_type}
    if value is not None:
        attrs["value"] = str(value)
    return ET.SubElement(parent, "property", attrs)

def save_channel(root, path):
    ET.indent(root, space="  ")
    data = '<?xml version="1.0" encoding="UTF-8"?>\n\n' + ET.tostring(root, encoding="unicode") + "\n"
    tmp_path = path + ".tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        f.write(data)
    os.replace(tmp_path, path)

if icon_size:
    desktop_path = os.path.join(xml_dir, "xfce4-desktop.xml")
    root = load_channel(desktop_path, "xfce4-desktop")
    di = ensure_prop(root, "desktop-icons", "empty")
    ensure_prop(di, "icon-size", "uint", icon_size)
    save_channel(root, desktop_path)

if panel_size or panel_icon_size:
    panel_path = os.path.join(xml_dir, "xfce4-panel.xml")
    if os.path.isfile(panel_path):
        root = load_channel(panel_path, "xfce4-panel")
        panels = root.find("property[@name='panels']")
        if panels is None:
            panels = ensure_prop(root, "panels", "array")
        panel1 = panels.find("property[@name='panel-1']")
        if panel1 is None:
            panel1 = ensure_prop(panels, "panel-1", "empty")
        if panel_size:
            ensure_prop(panel1, "size", "uint", panel_size)
        if panel_icon_size:
            ensure_prop(panel1, "icon-size", "uint", panel_icon_size)
        save_channel(root, panel_path)
PY
fi

# Start XFCE desktop session (PulseAudio is managed by Selkies for bidirectional audio/mic)
exec dbus-launch --exit-with-session /usr/bin/xfce4-session > /dev/null 2>&1
