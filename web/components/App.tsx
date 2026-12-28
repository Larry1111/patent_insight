import { useEffect, useState } from "react";

type InstallPrompt = Event & { prompt: () => Promise<unknown>; userChoice: Promise<{ outcome: string }> };
let waiting: InstallPrompt | null = null;
const RELOAD_AFTER_MS = 6 * 60 * 60 * 1000;

/** Everything the installed app needs beyond the page: offline use, and fresh numbers after a long time in the background. */
export function startApp() {
  addEventListener("beforeinstallprompt", (event) => {
    event.preventDefault();
    waiting = event as InstallPrompt;
    dispatchEvent(new Event("installready"));
  });
  navigator.serviceWorker?.register("/sw.js").catch((error) => console.warn("Offline use is not available:", error));
  const opened = Date.now();
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible" && navigator.onLine && Date.now() - opened > RELOAD_AFTER_MS) location.reload();
  });
}

/** A button where the browser can install the page itself. */
export function InstallButton() {
  const [ready, setReady] = useState(false);
  useEffect(() => {
    const update = () => setReady(waiting !== null);
    const done = () => { waiting = null; update(); };
    update();
    addEventListener("installready", update);
    addEventListener("appinstalled", done);
    return () => { removeEventListener("installready", update); removeEventListener("appinstalled", done); };
  }, []);
  if (!ready) return null;
  return <button type="button" className="install" onClick={async () => {
    const prompt = waiting;
    waiting = null;
    setReady(false);
    await prompt?.prompt();
  }}>Install app</button>;
}

/** iPhones and iPads have no install button, so say where it is. */
export function InstallHint() {
  const [show, setShow] = useState(false);
  useEffect(() => {
    const apple = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
    setShow(apple && !matchMedia("(display-mode: standalone)").matches);
  }, []);
  return show ? <p className="hint">To keep this as an app, open it in Safari, tap Share, then Add to Home Screen.</p> : null;
}

export function OfflineNote() {
  const [offline, setOffline] = useState(false);
  useEffect(() => {
    const update = () => setOffline(!navigator.onLine);
    update();
    addEventListener("online", update);
    addEventListener("offline", update);
    return () => { removeEventListener("online", update); removeEventListener("offline", update); };
  }, []);
  return offline ? <p className="hint" role="status">You're offline. These are the last numbers saved on this device.</p> : null;
}
