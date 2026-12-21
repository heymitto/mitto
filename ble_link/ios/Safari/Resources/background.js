// Content scripts cannot reach the app; this hands each state to SafariWebExtensionHandler.swift.
browser.runtime.onMessage.addListener((msg) => {
  if (msg && (msg.state === "open" || msg.state === "closed"))
    return browser.runtime.sendNativeMessage("dev.nailguard.link", { state: msg.state });
});
