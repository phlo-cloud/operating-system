(function () {
  "use strict";

  const rootNode = document.getElementById("app");
  if (!rootNode || !window.Elm || !window.Elm.Main) {
    return;
  }

  const nowMs = Date.now();
  const tzOffsetMinutes = -new Date().getTimezoneOffset();

  const app = window.Elm.Main.init({
    node: rootNode,
    flags: {
      nowMs,
      tzOffsetMinutes,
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

  setupEventListeners();
})();
