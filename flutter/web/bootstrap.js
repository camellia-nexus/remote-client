// Camellia Web Client Bootstrap
// Extracted for strict Content Security Policy (CSP-001) compliance.

window.__CAMELLIA_REMOTE_WEB__ = window.__CAMELLIA_REMOTE_WEB__ || {
  appName: "Camellia Remote",
  version: "",
  buildDate: "",
  apiServer: "",
  isPublicServer: true
};

var startupTimer;
var loadingLabel = document.querySelector("#loading .label");
var retryButton = document.querySelector("#loading .retry");
var useChinese = (navigator.language || "").toLowerCase().startsWith("zh");
if (loadingLabel) {
  loadingLabel.textContent = useChinese ? "正在准备 Camellia Remote…" : "Preparing Camellia Remote…";
}
if (retryButton) {
  retryButton.textContent = useChinese ? "重新加载" : "Reload";
  retryButton.addEventListener("click", function () { window.location.reload(); });
}

function removeLoading() {
  window.clearTimeout(startupTimer);
  var loader = document.getElementById("loading");
  if (loader) {
    loader.remove();
  }
}

function showLoadingDelay() {
  if (!document.getElementById("loading")) return;
  if (loadingLabel) {
    loadingLabel.textContent = useChinese
      ? "加载时间较长，请检查网络，或重新加载。"
      : "Loading is taking longer than expected. Check your connection or reload.";
  }
  if (retryButton) retryButton.hidden = false;
}

window.addEventListener("flutter-first-frame", removeLoading, { once: true });
window.addEventListener("error", function (event) {
  if (event.target && event.target.tagName === "SCRIPT") showLoadingDelay();
}, true);
startupTimer = window.setTimeout(showLoadingDelay, 30000);
