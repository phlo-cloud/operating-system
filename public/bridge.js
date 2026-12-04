(function () {
  "use strict";

  const rootNode = document.getElementById("app");
  if (!rootNode || !window.Elm || !window.Elm.Main) {
    return;
  }

  const nowMs = Date.now();
  const tzOffsetMinutes = -new Date().getTimezoneOffset();
  const darkQuery = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;
  const systemPrefersDark = Boolean(darkQuery && darkQuery.matches);

  let savedThemePreference = "system";
  let checklistDismissed = false;
  try {
    const raw = localStorage.getItem("phlo.theme");
    if (raw === "light" || raw === "dark" || raw === "system") {
      savedThemePreference = raw;
    }
    checklistDismissed = localStorage.getItem("phlo.checklistDismissed") === "1";
  } catch (_) {
    savedThemePreference = "system";
    checklistDismissed = false;
  }

  let transitionTimer = null;

  function applyThemeToDocument(preference, resolved, animate) {
    try {
      localStorage.setItem("phlo.theme", preference);
    } catch (_) {
      // Ignore storage failures in restricted contexts
    }

    const root = document.documentElement;
    const nextTheme = resolved === "light" ? "light" : "dark";
    const changed = root.dataset.theme !== nextTheme;

    if (animate && changed) {
      root.classList.add("theme-transitioning");
      if (transitionTimer !== null) {
        clearTimeout(transitionTimer);
      }
      transitionTimer = window.setTimeout(function () {
        root.classList.remove("theme-transitioning");
        transitionTimer = null;
      }, 640);
    }

    root.dataset.theme = nextTheme;
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) {
      meta.setAttribute("content", nextTheme === "light" ? "#f4f7f5" : "#030404");
    }
  }

  const app = window.Elm.Main.init({
    node: rootNode,
    flags: {
      nowMs,
      tzOffsetMinutes,
      themePreference: savedThemePreference,
      systemPrefersDark,
      checklistDismissed,
    },
  });

  function sendToElm(kind, payload) {
    if (app.ports && app.ports.onBackendMessage) {
      app.ports.onBackendMessage.send({ kind, payload });
    }
  }

  function getTauriCore() {
    return window.__TAURI__ && window.__TAURI__.core ? window.__TAURI__.core : null;
  }

  function getTauriEvent() {
    return window.__TAURI__ && window.__TAURI__.event ? window.__TAURI__.event : null;
  }

  async function invokeCommand(command, args, replyKind, requestId) {
    const core = getTauriCore();
    if (!core) {
      sendToElm("commandError", {
        requestId,
        replyKind,
        message: "Tauri runtime bridge is unavailable.",
      });
      return;
    }

    try {
      const data = await core.invoke(command, args || {});
      sendToElm(replyKind, { requestId, data });
    } catch (err) {
      const message = typeof err === "string" ? err : err && err.message ? err.message : String(err);
      sendToElm("commandError", { requestId, replyKind, message });
    }
  }

  if (app.ports && app.ports.applyTheme) {
    app.ports.applyTheme.subscribe(function (msg) {
      if (!msg || typeof msg.resolved !== "string") {
        return;
      }
      applyThemeToDocument(msg.preference || "system", msg.resolved, true);
    });
  }

  if (app.ports && app.ports.saveChecklistDismissed) {
    app.ports.saveChecklistDismissed.subscribe(function (dismissed) {
      try {
        localStorage.setItem("phlo.checklistDismissed", dismissed ? "1" : "0");
      } catch (_) {
        // Ignore storage failures in restricted contexts
      }
    });
  }

  if (darkQuery) {
    const onSystemThemeChange = function (event) {
      sendToElm("systemThemeChanged", { isDark: Boolean(event.matches) });
    };
    if (typeof darkQuery.addEventListener === "function") {
      darkQuery.addEventListener("change", onSystemThemeChange);
    } else if (typeof darkQuery.addListener === "function") {
      darkQuery.addListener(onSystemThemeChange);
    }
  }

  if (app.ports && app.ports.sendCommand) {
    app.ports.sendCommand.subscribe(function (msg) {
      if (!msg || typeof msg.command !== "string") {
        return;
      }
      invokeCommand(msg.command, msg.args || {}, msg.replyKind || "ack", msg.requestId || "");
    });
  }

  async function setupEventListeners() {
    const eventApi = getTauriEvent();
    if (eventApi && typeof eventApi.listen === "function") {
      try {
        await eventApi.listen("phlo://download-progress", function (event) {
          sendToElm("downloadProgress", event.payload);
        });
      } catch (_) {
        // Ignore if event API is unavailable outside Tauri
      }
    }

    const core = getTauriCore();
    if (core && typeof core.addPluginListener === "function") {
      try {
        await core.addPluginListener("phlo-launcher", "packagesChanged", function (payload) {
          sendToElm("packagesChanged", payload);
        });
      } catch (_) {
        // Desktop mode does not emit Android package broadcasts
      }
    }

    document.addEventListener("visibilitychange", function () {
      if (document.visibilityState === "visible") {
        sendToElm("appResumed", {});
      }
    });

    window.addEventListener("focus", function () {
      sendToElm("appResumed", {});
    });
  }

  function setupLongPressGesture() {
    const HOLD_MS = 420;
    const MOVE_TOLERANCE_PX = 10;
    let timerId = null;
    let startX = 0;
    let startY = 0;
    let suppressClickUntil = 0;

    function clearHold() {
      if (timerId !== null) {
        window.clearTimeout(timerId);
        timerId = null;
      }
    }

    function findRepoTarget(node) {
      if (!node || typeof node.closest !== "function") {
        return null;
      }
      return node.closest("[data-longpress-repo]");
    }

    function triggerLongPress(repo) {
      suppressClickUntil = Date.now() + 650;
      if (navigator.vibrate) {
        try {
          navigator.vibrate(14);
        } catch (_) {
          // Ignore vibration restrictions
        }
      }
      sendToElm("appLongPressed", { repo });
    }

    document.addEventListener(
      "pointerdown",
      function (event) {
        if (event.button !== undefined && event.button !== 0) {
          return;
        }
        const target = findRepoTarget(event.target);
        if (!target) {
          return;
        }
        const repo = target.getAttribute("data-longpress-repo");
        if (!repo) {
          return;
        }
        clearHold();
        startX = event.clientX;
        startY = event.clientY;
        timerId = window.setTimeout(function () {
          timerId = null;
          triggerLongPress(repo);
        }, HOLD_MS);
      },
      { passive: true }
    );

    document.addEventListener(
      "pointermove",
      function (event) {
        if (timerId === null) {
          return;
        }
        const dx = event.clientX - startX;
        const dy = event.clientY - startY;
        if (dx * dx + dy * dy > MOVE_TOLERANCE_PX * MOVE_TOLERANCE_PX) {
          clearHold();
        }
      },
      { passive: true }
    );

    document.addEventListener("pointerup", clearHold, { passive: true });
    document.addEventListener("pointercancel", clearHold, { passive: true });

    document.addEventListener(
      "click",
      function (event) {
        if (Date.now() < suppressClickUntil && findRepoTarget(event.target)) {
          event.preventDefault();
          event.stopPropagation();
        }
      },
      true
    );

    document.addEventListener("contextmenu", function (event) {
      const target = findRepoTarget(event.target);
      if (!target) {
        return;
      }
      const repo = target.getAttribute("data-longpress-repo");
      if (!repo) {
        return;
      }
      event.preventDefault();
      clearHold();
      triggerLongPress(repo);
    });
  }

  function loadFontsDeferred() {
    window.setTimeout(function () {
      const link = document.createElement("link");
      link.rel = "stylesheet";
      link.href =
        "https://fonts.googleapis.com/css2?family=JetBrains+Mono:wght@300;400;500&family=Space+Grotesk:wght@300;400;500;600&display=swap";
      document.head.appendChild(link);
    }, 0);
  }

  setupLongPressGesture();
  setupEventListeners();
  loadFontsDeferred();
})();
