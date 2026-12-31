(function () {
  "use strict";

  const EVENTS_URL = "./dsq-notify-events.json";
  const POLL_MS = 2000;
  const MAX_POPUPS_PER_TICK = 5;
  const STYLE_ID = "dsq-notify-style";
  const CARD_ATTR = "data-dsq-notify";
  const BANNER_ID = "dsq-notify-banner";
  const MUTED_KEY = "dsq.notify.muted";
  const BANNER_DISMISSED_KEY = "dsq.notify.bannerDismissed";

  let enabled = true;
  let initialized = false;
  let lastSeq = 0;
  let lastEtag = "";
  let pollTimer = null;
  let flashTimer = null;
  let unreadCount = 0;
  let baseTitle = document.title || "dsq-docker-wechat";
  let observer = null;
  let rafScheduled = false;
  let inFlight = false;
  let authPaused = false;

  function storageGet(key) {
    try {
      return window.localStorage.getItem(key) || "";
    } catch (_) {
      return "";
    }
  }

  function storageSet(key, val) {
    try {
      window.localStorage.setItem(key, val);
    } catch (_) {
      // Ignore restricted storage errors
    }
  }

  function hasNotificationApi() {
    return typeof window.Notification === "function";
  }

  function getPermState() {
    if (!window.isSecureContext) return "insecure";
    if (!hasNotificationApi()) return "unsupported";
    return window.Notification.permission || "default";
  }

  function isMuted() {
    return storageGet(MUTED_KEY) === "1";
  }

  function injectStyles() {
    if (document.getElementById(STYLE_ID)) return;
    const style = document.createElement("style");
    style.id = STYLE_ID;
    style.textContent = [
      ".dsq-notify-box {",
      "  display: flex;",
      "  flex-direction: column;",
      "  gap: 6px;",
      "  margin: 4px 0 8px 0;",
      "  padding-bottom: 8px;",
      "  border-bottom: 1px solid var(--border, rgba(128, 128, 128, 0.28));",
      "}",
      ".dsq-notify-title {",
      "  font-size: 11px;",
      "  font-weight: 600;",
      "  letter-spacing: 0.02em;",
      "  opacity: 0.85;",
      "  color: var(--foreground, inherit);",
      "}",
      ".dsq-notify-btn {",
      "  appearance: none;",
      "  display: inline-flex;",
      "  align-items: center;",
      "  justify-content: center;",
      "  width: 100%;",
      "  min-height: 32px;",
      "  padding: 5px 8px;",
      "  border-radius: 6px;",
      "  border: 1px solid var(--border, rgba(128, 128, 128, 0.35));",
      "  background: var(--muted, rgba(128, 128, 128, 0.14));",
      "  color: var(--foreground, inherit);",
      "  font-size: 12px;",
      "  font-weight: 600;",
      "  cursor: pointer;",
      "  transition: background-color 120ms ease, border-color 120ms ease, opacity 120ms ease;",
      "  touch-action: manipulation;",
      "}",
      ".dsq-notify-btn:hover {",
      "  opacity: 0.92;",
      "  border-color: var(--primary, #07c160);",
      "}",
      ".dsq-notify-btn[data-active='1'] {",
      "  background: var(--primary, #07c160);",
      "  border-color: var(--primary, #07c160);",
      "  color: var(--primary-foreground, #ffffff);",
      "}",
      ".dsq-notify-note {",
      "  font-size: 11px;",
      "  line-height: 1.35;",
      "  opacity: 0.8;",
      "  color: var(--foreground, inherit);",
      "}",
      ".dsq-notify-banner {",
      "  position: fixed;",
      "  right: 14px;",
      "  bottom: 14px;",
      "  z-index: 2147483000;",
      "  display: flex;",
      "  align-items: center;",
      "  gap: 8px;",
      "  padding: 8px 10px;",
      "  border-radius: 8px;",
      "  border: 1px solid rgba(128, 128, 128, 0.35);",
      "  background: rgba(24, 24, 27, 0.92);",
      "  color: #f4f4f5;",
      "  font-size: 12px;",
      "  box-shadow: 0 4px 16px rgba(0, 0, 0, 0.35);",
      "  backdrop-filter: blur(8px);",
      "  max-width: calc(100vw - 28px);",
      "}",
      ".dsq-notify-banner-btn {",
      "  appearance: none;",
      "  border: 1px solid transparent;",
      "  border-radius: 6px;",
      "  padding: 4px 9px;",
      "  font-size: 12px;",
      "  font-weight: 600;",
      "  cursor: pointer;",
      "  white-space: nowrap;",
      "}",
      ".dsq-notify-banner-enable {",
      "  background: #07c160;",
      "  color: #ffffff;",
      "}",
      ".dsq-notify-banner-skip {",
      "  background: rgba(255, 255, 255, 0.12);",
      "  color: #e4e4e7;",
      "}",
    ].join("\n");
    (document.head || document.documentElement).appendChild(style);
  }

  function removeBanner() {
    const el = document.getElementById(BANNER_ID);
    if (el && el.parentElement) el.parentElement.removeChild(el);
  }

  function refreshAllCards() {
    const perm = getPermState();
    const muted = isMuted();
    document.querySelectorAll("[" + CARD_ATTR + "='1']").forEach(function (box) {
      while (box.firstChild) box.removeChild(box.firstChild);
      fillCard(box, perm, muted);
    });
    if (perm !== "default") removeBanner();
  }

  function requestPermissionFromGesture() {
    if (!window.isSecureContext || !hasNotificationApi()) return;
    try {
      const res = window.Notification.requestPermission();
      if (res && typeof res.then === "function") {
        res.then(function (state) {
          if (state === "granted") {
            storageSet(MUTED_KEY, "0");
          }
          storageSet(BANNER_DISMISSED_KEY, "1");
          refreshAllCards();
        }).catch(function () {
          refreshAllCards();
        });
      } else {
        refreshAllCards();
      }
    } catch (_) {
      refreshAllCards();
    }
  }

  function stopBubble(ev) {
    ev.stopPropagation();
  }

  function fillCard(box, perm, muted) {
    const title = document.createElement("div");
    title.className = "dsq-notify-title";
    title.textContent = "消息通知";
    box.appendChild(title);

    if (perm === "default") {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "dsq-notify-btn";
      btn.textContent = "开启浏览器弹窗通知";
      btn.addEventListener("click", function (ev) {
        ev.preventDefault();
        ev.stopPropagation();
        requestPermissionFromGesture();
      });
      box.appendChild(btn);
    } else if (perm === "granted") {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "dsq-notify-btn";
      btn.setAttribute("data-active", muted ? "0" : "1");
      btn.setAttribute("aria-pressed", muted ? "false" : "true");
      btn.textContent = muted ? "浏览器弹窗：已静音" : "浏览器弹窗：已开启";
      btn.addEventListener("click", function (ev) {
        ev.preventDefault();
        ev.stopPropagation();
        storageSet(MUTED_KEY, isMuted() ? "0" : "1");
        refreshAllCards();
      });
      box.appendChild(btn);
    } else if (perm === "denied") {
      const note = document.createElement("div");
      note.className = "dsq-notify-note";
      note.textContent = "浏览器已拦截通知（请在地址栏权限中重新允许）";
      box.appendChild(note);
    } else if (perm === "insecure") {
      const note = document.createElement("div");
      note.className = "dsq-notify-note";
      note.textContent = "仅标签页提醒（浏览器弹窗需 HTTPS 或 localhost）";
      box.appendChild(note);
    } else {
      const note = document.createElement("div");
      note.className = "dsq-notify-note";
      note.textContent = "当前浏览器不支持系统弹窗通知";
      box.appendChild(note);
    }
  }

  function buildCard() {
    const box = document.createElement("div");
    box.className = "dsq-notify-box";
    box.setAttribute(CARD_ATTR, "1");
    ["pointerdown", "mousedown", "touchstart"].forEach(function (evt) {
      box.addEventListener(evt, stopBubble, { passive: true });
    });
    box.addEventListener("click", stopBubble);
    fillCard(box, getPermState(), isMuted());
    return box;
  }

  function maybeShowBanner() {
    if (!enabled) return;
    if (getPermState() !== "default") return;
    if (storageGet(BANNER_DISMISSED_KEY) === "1") return;
    if (document.getElementById(BANNER_ID)) return;
    if (!document.body) return;

    injectStyles();
    const banner = document.createElement("div");
    banner.id = BANNER_ID;
    banner.className = "dsq-notify-banner";
    banner.setAttribute("role", "status");
    ["pointerdown", "mousedown", "touchstart"].forEach(function (evt) {
      banner.addEventListener(evt, stopBubble, { passive: true });
    });
    banner.addEventListener("click", stopBubble);

    const enableBtn = document.createElement("button");
    enableBtn.type = "button";
    enableBtn.className = "dsq-notify-banner-btn dsq-notify-banner-enable";
    enableBtn.textContent = "开启微信弹窗";
    enableBtn.addEventListener("click", function (ev) {
      ev.preventDefault();
      ev.stopPropagation();
      requestPermissionFromGesture();
    });

    const skipBtn = document.createElement("button");
    skipBtn.type = "button";
    skipBtn.className = "dsq-notify-banner-btn dsq-notify-banner-skip";
    skipBtn.textContent = "暂不";
    skipBtn.addEventListener("click", function (ev) {
      ev.preventDefault();
      ev.stopPropagation();
      storageSet(BANNER_DISMISSED_KEY, "1");
      removeBanner();
    });

    banner.appendChild(enableBtn);
    banner.appendChild(skipBtn);
    document.body.appendChild(banner);
  }

  function tryInjectCard() {
    if (!enabled) return;
    const presetBox = document.querySelector("[data-dsq-presets='1']");
    let wrapper = null;
    let afterNode = null;
    let beforeNode = null;

    if (presetBox && presetBox.parentElement) {
      wrapper = presetBox.parentElement;
      afterNode = presetBox;
    } else {
      const resSize =
        document.querySelector(".resolution-size") ||
        (function () {
          const input = document.getElementById("manualWidthInput");
          return input ? input.closest(".resolution-size") || input.parentElement : null;
        })();
      if (resSize && resSize.parentElement) {
        wrapper = resSize.parentElement;
        beforeNode = resSize;
      }
    }

    if (!wrapper) return;
    if (wrapper.querySelector("[" + CARD_ATTR + "='1']")) return;

    injectStyles();
    const card = buildCard();
    if (afterNode) {
      wrapper.insertBefore(card, afterNode.nextSibling);
    } else {
      wrapper.insertBefore(card, beforeNode);
    }
  }

  function scheduleInject() {
    if (rafScheduled) return;
    rafScheduled = true;
    window.requestAnimationFrame(function () {
      rafScheduled = false;
      tryInjectCard();
    });
  }

  function startObserver() {
    if (!document.body) {
      document.addEventListener("DOMContentLoaded", startObserver, { once: true });
      return;
    }
    tryInjectCard();
    maybeShowBanner();
    if (observer) return;
    observer = new MutationObserver(scheduleInject);
    observer.observe(document.body, { childList: true, subtree: true });
  }

  function stopTitleFlash() {
    unreadCount = 0;
    if (flashTimer) {
      clearInterval(flashTimer);
      flashTimer = null;
    }
    if (document.title !== baseTitle) {
      document.title = baseTitle;
    }
  }

  function triggerTitleFlash() {
    if (!document.hidden) return;
    unreadCount += 1;
    if (flashTimer) return;
    let showAlert = true;
    document.title = "【新消息(" + unreadCount + ")】" + baseTitle;
    flashTimer = setInterval(function () {
      if (!document.hidden) {
        stopTitleFlash();
        return;
      }
      showAlert = !showAlert;
      document.title = showAlert
        ? "【新消息(" + unreadCount + ")】" + baseTitle
        : baseTitle;
    }, 1000);
  }

  function fireBrowserPopup(ev) {
    if (!window.isSecureContext || !hasNotificationApi()) return;
    if (window.Notification.permission !== "granted") return;
    if (isMuted()) return;
    try {
      const title =
        typeof ev.title === "string" && ev.title
          ? ev.title.slice(0, 128)
          : "微信新消息";
      const body = typeof ev.body === "string" ? ev.body.slice(0, 500) : "";
      const n = new window.Notification(title, {
        body: body,
        icon: "./icon.png",
        tag: "dsq-wechat-" + String(ev.seq || Date.now()),
      });
      n.onclick = function () {
        try {
          window.focus();
          n.close();
        } catch (_) {
          // Ignore focus restrictions
        }
      };
    } catch (_) {
      // Ignore Notification constructor errors
    }
  }

  function stopAll() {
    enabled = false;
    if (pollTimer) {
      clearInterval(pollTimer);
      pollTimer = null;
    }
    stopTitleFlash();
    removeBanner();
    document.querySelectorAll("[" + CARD_ATTR + "='1']").forEach(function (box) {
      if (box.parentElement) box.parentElement.removeChild(box);
    });
    if (observer) {
      observer.disconnect();
      observer = null;
    }
  }

  function pollEvents() {
    if (!enabled || inFlight || authPaused) return;
    inFlight = true;
    const headers = {};
    if (lastEtag) {
      headers["If-None-Match"] = lastEtag;
    }
    fetch(EVENTS_URL, {
      cache: "no-store",
      credentials: "same-origin",
      redirect: "manual",
      headers: headers,
    })
      .then(function (resp) {
        if (
          resp.type === "opaqueredirect" ||
          resp.status === 401 ||
          resp.status === 403
        ) {
          // Pause polling until user returns to the tab to avoid spamming auth/fail2ban.
          authPaused = true;
          return null;
        }
        if (resp.status === 304) return null;
        if (!resp.ok) return null;
        const etag = resp.headers.get("ETag");
        if (etag) lastEtag = etag;
        return resp.json();
      })
      .then(function (data) {
        if (!data || typeof data !== "object") return;
        if (data.enabled === false) {
          stopAll();
          return;
        }
        const seq = Number.isInteger(data.seq) ? data.seq : 0;
        if (!initialized) {
          initialized = true;
          lastSeq = seq;
          if (!baseTitle && document.title) baseTitle = document.title;
          return;
        }
        if (seq < lastSeq) {
          // Container restarted and reset monotonic seq
          lastSeq = seq;
          return;
        }
        if (seq === lastSeq) return;

        const list = Array.isArray(data.events) ? data.events : [];
        const fresh = list
          .filter(function (ev) {
            return ev && Number.isInteger(ev.seq) && ev.seq > lastSeq;
          })
          .sort(function (a, b) {
            return a.seq - b.seq;
          })
          .slice(-MAX_POPUPS_PER_TICK);

        lastSeq = seq;
        fresh.forEach(function (ev) {
          fireBrowserPopup(ev);
          triggerTitleFlash();
        });
      })
      .catch(function () {
        // Silently ignore transient network errors
      })
      .finally(function () {
        inFlight = false;
      });
  }

  function resumeAndPoll() {
    stopTitleFlash();
    if (authPaused) {
      authPaused = false;
      pollEvents();
    }
  }

  function init() {
    if (document.title) baseTitle = document.title;
    document.addEventListener("visibilitychange", function () {
      if (!document.hidden) resumeAndPoll();
    });
    window.addEventListener("focus", resumeAndPoll);

    startObserver();
    pollEvents();
    pollTimer = setInterval(pollEvents, POLL_MS);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init, { once: true });
  } else {
    init();
  }
})();
