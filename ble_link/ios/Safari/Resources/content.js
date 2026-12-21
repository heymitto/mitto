// On a listed site: "open" while the page is on screen, "closed" when it leaves the screen.
const tell = (state) => browser.runtime.sendMessage({ state }).catch(() => {});
document.addEventListener("visibilitychange", () =>
  tell(document.visibilityState === "visible" ? "open" : "closed"));
window.addEventListener("pagehide", () => tell("closed"));
// A tab loading out of sight says nothing: another listed site may be the one on screen.
if (document.visibilityState === "visible") tell("open");
