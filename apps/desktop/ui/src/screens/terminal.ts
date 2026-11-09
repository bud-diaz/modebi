import { Terminal } from "@xterm/xterm";
import "@xterm/xterm/css/xterm.css";
import { api, onTerminalClosed, onTerminalData } from "../api";

/// One-time-per-view-open acknowledgement gate, mirroring
/// apps/ios/GnomadUI/Sources/GnomadUI/Features/Terminal/TerminalView.swift:
/// show a warning ("This controls your host's shell") before any session is
/// created; re-shown every time this screen is (re)opened, not persisted.
export function renderTerminal(root: HTMLElement) {
  const container = document.createElement("div");
  container.innerHTML = `
    <div id="terminal-warning">
      <h1>This controls your host's shell</h1>
      <p>
        Commands you run here execute directly on the paired machine with your user's
        permissions. Anything you type is visible to anyone who can see this screen.
      </p>
      <button id="terminal-continue">Continue</button>
    </div>
    <div id="terminal-host" style="display:none"></div>
  `;
  root.appendChild(container);

  let unlistenData: (() => void) | undefined;
  let unlistenClosed: (() => void) | undefined;

  async function start() {
    const profiles = await api.listProfiles();
    if (profiles.length === 0) {
      container.querySelector<HTMLDivElement>("#terminal-host")!.textContent =
        "Pair a machine first.";
      return;
    }
    const profileId = profiles[0].id;

    const warning = container.querySelector<HTMLDivElement>("#terminal-warning")!;
    const host = container.querySelector<HTMLDivElement>("#terminal-host")!;
    warning.style.display = "none";
    host.style.display = "block";

    const term = new Terminal({ convertEol: true });
    term.open(host);

    await api.createTerminalSession(profileId, true);

    unlistenData = await onTerminalData((bytes) => {
      term.write(bytes);
    });
    unlistenClosed = await onTerminalClosed(() => {
      term.writeln("\r\n[session closed]");
    });

    term.onData((data) => {
      api.terminalSend(new TextEncoder().encode(data));
    });
  }

  container
    .querySelector<HTMLButtonElement>("#terminal-continue")!
    .addEventListener("click", () => start());

  return () => {
    unlistenData?.();
    unlistenClosed?.();
    api.terminalDisconnect().catch(() => {});
  };
}
