(function () {
  "use strict";

  const STORAGE_KEY = "dsq_active_preset";
  const CONFIG_URL = "./dsq-presets.json";
  const STYLE_ID = "dsq-presets-style";
  const CONTAINER_ATTR = "data-dsq-presets";

  const DEFAULT_PRESETS = [
    {
      id: "pc-auto",
      label: "PC 自适应",
      desc: "跟随窗口",
      mode: "auto",
      dpi: 96,
      cssScaling: false,
      scaleLocally: true,
    },
    {
      id: "pad-wide",
      label: "手机/Pad 宽屏",
      desc: "1366×768",
      mode: "manual",
      width: 1366,
      height: 768,
      dpi: 96,
      cssScaling: false,
      scaleLocally: true,
    },
    {
      id: "small-wechat",
      label: "小屏微信预览",
      desc: "1024×640",
      mode: "manual",
      width: 1024,
      height: 640,
      dpi: 96,
      cssScaling: false,
      scaleLocally: true,
    },
    {
      id: "large-screen",
      label: "大屏幕",
      desc: "1920×1080",
      mode: "manual",
      width: 1920,
      height: 1080,
      dpi: 96,
      cssScaling: false,
      scaleLocally: true,
    },
  ];

  let presets = null;
  let statusMessage = "";
  let statusTimer = null;
  let observer = null;
  let rafScheduled = false;

  function readActiveId() {
    try {
      return window.localStorage.getItem(STORAGE_KEY) || "";
    } catch (_) {
      return "";
    }
  }

  function writeActiveId(id) {
    try {
      window.localStorage.setItem(STORAGE_KEY, id);
    } catch (_) {
      // Ignore storage errors (private mode / restricted quota)
    }
  }

  function injectStyles() {
    if (document.getElementById(STYLE_ID)) return;
    const style = document.createElement("style");
    style.id = STYLE_ID;
    style.textContent = [
      ".dsq-presets-box {",
      "  display: flex;",
      "  flex-direction: column;",
      "  gap: 6px;",
      "  margin: 4px 0 8px 0;",
      "  padding-bottom: 8px;",
      "  border-bottom: 1px solid var(--border, rgba(128, 128, 128, 0.28));",
      "}",
      ".dsq-presets-title {",
      "  font-size: 11px;",
      "  font-weight: 600;",
      "  letter-spacing: 0.02em;",
      "  opacity: 0.85;",
      "  color: var(--foreground, inherit);",
      "}",
      ".dsq-presets-grid {",
      "  display: grid;",
      "  grid-template-columns: repeat(2, minmax(0, 1fr));",
      "  gap: 6px;",
      "}",
      ".dsq-presets-btn {",
      "  appearance: none;",
      "  display: flex;",
      "  flex-direction: column;",
      "  align-items: center;",
      "  justify-content: center;",
      "  gap: 2px;",
      "  width: 100%;",
      "  min-height: 40px;",
      "  padding: 5px 6px;",
      "  border-radius: 6px;",
      "  border: 1px solid var(--border, rgba(128, 128, 128, 0.35));",
      "  background: var(--muted, rgba(128, 128, 128, 0.14));",
      "  color: var(--foreground, inherit);",
      "  cursor: pointer;",
      "  text-align: center;",
      "  line-height: 1.2;",
      "  transition: background-color 120ms ease, border-color 120ms ease, opacity 120ms ease;",
      "  touch-action: manipulation;",
      "  -webkit-tap-highlight-color: transparent;",
      "}",
      ".dsq-presets-btn:hover {",
      "  opacity: 0.92;",
      "  border-color: var(--primary, #07c160);",
      "}",
      ".dsq-presets-btn[data-active='1'] {",
      "  background: var(--primary, #07c160);",
      "  border-color: var(--primary, #07c160);",
      "  color: var(--primary-foreground, #ffffff);",
      "}",
      ".dsq-presets-label {",
      "  font-size: 12px;",
      "  font-weight: 600;",
      "  white-space: nowrap;",
      "  overflow: hidden;",
      "  text-overflow: ellipsis;",
      "  max-width: 100%;",
      "}",
      ".dsq-presets-desc {",
      "  font-size: 10px;",
      "  opacity: 0.78;",
      "  white-space: nowrap;",
      "}",
      ".dsq-presets-status {",
      "  font-size: 11px;",
      "  line-height: 1.3;",
      "  color: var(--primary, #07c160);",
      "  min-height: 0;",
      "}",
      ".dsq-presets-status:empty {",
      "  display: none;",
      "}",
    ].join("\n");
    (document.head || document.documentElement).appendChild(style);
  }

  function updateHighlights(statusText) {
    const activeId = readActiveId();
    const boxes = document.querySelectorAll("[" + CONTAINER_ATTR + "='1']");
    boxes.forEach(function (box) {
      box.querySelectorAll(".dsq-presets-btn").forEach(function (btn) {
        const isActive = activeId && btn.getAttribute("data-preset-id") === activeId;
        btn.setAttribute("data-active", isActive ? "1" : "0");
        btn.setAttribute("aria-pressed", isActive ? "true" : "false");
      });
      const statusEl = box.querySelector(".dsq-presets-status");
      if (statusEl && typeof statusText === "string") {
        statusEl.textContent = statusText;
      }
    });
  }

  function applyPreset(preset) {
    if (!preset) return;
    const origin = window.location.origin;
    writeActiveId(preset.id);

    // Order matters: set scaling flags and DPI before setManualResolution so Selkies
    // uses the updated scaleLocallyManual flag when laying out the canvas.
    if (typeof preset.cssScaling === "boolean") {
      window.postMessage(
        { type: "setUseCssScaling", value: preset.cssScaling },
        origin
      );
    }
    if (Number.isInteger(preset.dpi)) {
      window.postMessage(
        { type: "settings", settings: { scaling_dpi: preset.dpi } },
        origin
      );
    }
    if (preset.mode === "auto") {
      window.postMessage({ type: "resetResolutionToWindow" }, origin);
    } else if (
      preset.mode === "manual" &&
      Number.isInteger(preset.width) &&
      preset.width > 0 &&
      Number.isInteger(preset.height) &&
      preset.height > 0
    ) {
      window.postMessage(
        { type: "setScaleLocally", value: preset.scaleLocally !== false },
        origin
      );
      window.postMessage(
        {
          type: "setManualResolution",
          width: preset.width,
          height: preset.height,
        },
        origin
      );
    }

    const detail = preset.desc ? " (" + preset.desc + ")" : "";
    statusMessage = "已应用：" + preset.label + detail;
    updateHighlights(statusMessage);

    if (statusTimer) clearTimeout(statusTimer);
    statusTimer = setTimeout(function () {
      statusMessage = "";
      updateHighlights("");
    }, 3500);
  }

  function stopBubble(ev) {
    ev.stopPropagation();
  }

  function buildPresetBox() {
    const box = document.createElement("div");
    box.className = "dsq-presets-box";
    box.setAttribute(CONTAINER_ATTR, "1");

    ["pointerdown", "mousedown", "touchstart"].forEach(function (evt) {
      box.addEventListener(evt, stopBubble, { passive: true });
    });
    box.addEventListener("click", stopBubble);

    const title = document.createElement("div");
    title.className = "dsq-presets-title";
    title.textContent = "一键适配预设";
    box.appendChild(title);

    const grid = document.createElement("div");
    grid.className = "dsq-presets-grid";

    const activeId = readActiveId();
    presets.forEach(function (preset) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "dsq-presets-btn";
      btn.setAttribute("data-preset-id", preset.id);
      const isActive = activeId && activeId === preset.id;
      btn.setAttribute("data-active", isActive ? "1" : "0");
      btn.setAttribute("aria-pressed", isActive ? "true" : "false");
      btn.title = preset.desc ? preset.label + " (" + preset.desc + ")" : preset.label;

      const labelEl = document.createElement("span");
      labelEl.className = "dsq-presets-label";
      labelEl.textContent = preset.label;
      btn.appendChild(labelEl);

      if (preset.desc) {
        const descEl = document.createElement("span");
        descEl.className = "dsq-presets-desc";
        descEl.textContent = preset.desc;
        btn.appendChild(descEl);
      }

      btn.addEventListener("click", function (ev) {
        ev.preventDefault();
        ev.stopPropagation();
        applyPreset(preset);
      });

      grid.appendChild(btn);
    });

    box.appendChild(grid);

    const status = document.createElement("div");
    status.className = "dsq-presets-status";
    status.setAttribute("role", "status");
    status.setAttribute("aria-live", "polite");
    status.textContent = statusMessage;
    box.appendChild(status);

    return box;
  }

  function findInsertTarget() {
    const resSize =
      document.querySelector(".resolution-size") ||
      (function () {
        const input = document.getElementById("manualWidthInput");
        return input ? input.closest(".resolution-size") || input.parentElement : null;
      })();

    if (!resSize || !resSize.parentElement) return null;
    const wrapper = resSize.parentElement;
    if (wrapper.querySelector("[" + CONTAINER_ATTR + "='1']")) return null;

    // Insert right before the preset select wrapper if it is a direct sibling,
    // otherwise directly before .resolution-size.
    let beforeNode = resSize;
    const presetSelect = wrapper.querySelector("#resolutionPresetSelect");
    if (presetSelect) {
      let cur = presetSelect;
      while (cur && cur.parentElement !== wrapper) {
        cur = cur.parentElement;
      }
      if (cur && cur.parentElement === wrapper) {
        beforeNode = cur;
      }
    }
    return { wrapper: wrapper, beforeNode: beforeNode };
  }

  function tryInject() {
    if (!presets || presets.length === 0) return;
    const target = findInsertTarget();
    if (!target) return;
    injectStyles();
    const box = buildPresetBox();
    target.wrapper.insertBefore(box, target.beforeNode);
  }

  function scheduleInject() {
    if (rafScheduled) return;
    rafScheduled = true;
    window.requestAnimationFrame(function () {
      rafScheduled = false;
      tryInject();
    });
  }

  function startObserver() {
    if (!document.body) {
      document.addEventListener("DOMContentLoaded", startObserver, { once: true });
      return;
    }
    tryInject();
    if (observer) return;
    observer = new MutationObserver(scheduleInject);
    // Observe document.body because base-ui portals popovers for wish/edge layouts onto body.
    observer.observe(document.body, { childList: true, subtree: true });
  }

  function sanitizePresets(list) {
    if (!Array.isArray(list)) return null;
    const cleaned = [];
    for (let i = 0; i < list.length; i++) {
      const p = list[i];
      if (!p || typeof p !== "object") continue;
      if (typeof p.label !== "string" || !p.label.trim()) continue;
      const mode = p.mode === "manual" ? "manual" : "auto";
      const item = {
        id: typeof p.id === "string" && p.id.trim() ? p.id.trim() : "preset-" + i,
        label: p.label.trim(),
        desc: typeof p.desc === "string" ? p.desc.trim() : "",
        mode: mode,
        dpi: Number.isInteger(p.dpi) ? p.dpi : 96,
        cssScaling: typeof p.cssScaling === "boolean" ? p.cssScaling : false,
        scaleLocally: typeof p.scaleLocally === "boolean" ? p.scaleLocally : true,
      };
      if (mode === "manual") {
        const w = Number.parseInt(String(p.width), 10);
        const h = Number.parseInt(String(p.height), 10);
        if (!Number.isFinite(w) || !Number.isFinite(h) || w < 320 || h < 320) continue;
        item.width = w;
        item.height = h;
      }
      cleaned.push(item);
    }
    return cleaned.length > 0 ? cleaned : null;
  }

  function init() {
    fetch(CONFIG_URL, { cache: "no-store" })
      .then(function (resp) {
        if (!resp.ok) throw new Error("HTTP " + resp.status);
        return resp.json();
      })
      .then(function (data) {
        if (data && data.enabled === false) {
          return;
        }
        presets = sanitizePresets(data && data.presets) || DEFAULT_PRESETS;
        startObserver();
      })
      .catch(function () {
        presets = DEFAULT_PRESETS;
        startObserver();
      });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init, { once: true });
  } else {
    init();
  }
})();
