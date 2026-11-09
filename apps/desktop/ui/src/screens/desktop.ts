import { api, onRdpClosed, onRdpFrame, type DirtyRectUpdate } from "../api";
import { SCANCODES } from "../scancodes";

const DEFAULT_WIDTH = 1920;
const DEFAULT_HEIGHT = 1080;

export function renderDesktop(root: HTMLElement) {
  const container = document.createElement("div");
  container.innerHTML = `
    <div id="desktop-toolbar">
      <span id="desktop-status">Connecting…</span>
      <button id="open-system-rdp">Open in system RDP client</button>
    </div>
    <canvas id="desktop-canvas" tabindex="0"></canvas>
  `;
  root.appendChild(container);

  const canvas = container.querySelector<HTMLCanvasElement>("#desktop-canvas")!;
  const status = container.querySelector<HTMLSpanElement>("#desktop-status")!;
  const ctx = canvas.getContext("2d");

  let unlistenFrame: (() => void) | undefined;
  let unlistenClosed: (() => void) | undefined;
  let profileId: string | undefined;
  let pendingRects: DirtyRectUpdate[] = [];
  let rafHandle: number | undefined;
  let connected = false;
  let resizeTimeout: ReturnType<typeof setTimeout> | undefined;

  function flushPendingRects() {
    rafHandle = undefined;
    if (!ctx) return;
    for (const rect of pendingRects) {
      const bytes = new Uint8ClampedArray(rect.rgba);
      const imageData = new ImageData(bytes, rect.width, rect.height);
      ctx.putImageData(imageData, rect.x, rect.y);
    }
    pendingRects = [];
  }

  function queueRect(rect: DirtyRectUpdate) {
    pendingRects.push(rect);
    if (rafHandle === undefined) {
      rafHandle = requestAnimationFrame(flushPendingRects);
    }
  }

  async function connect(width: number, height: number) {
    const profiles = await api.listProfiles();
    if (profiles.length === 0) {
      status.textContent = "Pair a machine first.";
      return;
    }
    profileId = profiles[0].id;

    canvas.width = width;
    canvas.height = height;

    const preparation = await api.prepareNotDesk(profileId, width, height);
    let connectWidth = width;
    let connectHeight = height;
    if (preparation.kind === "windowsPrimaryMirror") {
      connectWidth = preparation.streamWidth;
      connectHeight = preparation.streamHeight;
      canvas.width = connectWidth;
      canvas.height = connectHeight;
    } else if (preparation.kind === "nativeFallback") {
      status.textContent = `Connecting (fallback: ${preparation.message})`;
    }

    await api.rdpConnect(profileId, connectWidth, connectHeight);
    connected = true;
    status.textContent = "Connected";
    canvas.focus();
  }

  // Window resizes trigger a reconnect at the new size (v1 scope: no live
  // Display Control DVC renegotiation yet).
  function scheduleReconnect() {
    if (!connected) return;
    clearTimeout(resizeTimeout);
    resizeTimeout = setTimeout(async () => {
      await api.rdpDisconnect();
      await connect(canvas.clientWidth || DEFAULT_WIDTH, canvas.clientHeight || DEFAULT_HEIGHT);
    }, 300);
  }
  window.addEventListener("resize", scheduleReconnect);

  let buttonState = { left: false, right: false, middle: false };
  function buttonsFromEvent(e: MouseEvent): Partial<typeof buttonState> {
    return {
      left: (e.buttons & 1) !== 0,
      right: (e.buttons & 2) !== 0,
      middle: (e.buttons & 4) !== 0,
    };
  }

  function canvasPoint(e: MouseEvent): [number, number] {
    const rect = canvas.getBoundingClientRect();
    const scaleX = canvas.width / rect.width;
    const scaleY = canvas.height / rect.height;
    return [Math.round((e.clientX - rect.left) * scaleX), Math.round((e.clientY - rect.top) * scaleY)];
  }

  canvas.addEventListener("mousemove", (e) => {
    if (!profileId) return;
    const [x, y] = canvasPoint(e);
    void api.rdpMouseInput(x, y);
  });

  canvas.addEventListener("mousedown", (e) => {
    if (!profileId) return;
    const [x, y] = canvasPoint(e);
    const next = { ...buttonState, ...buttonsFromEvent(e) };
    const changed: Partial<Record<"left" | "right" | "middle", boolean>> = {};
    for (const key of ["left", "right", "middle"] as const) {
      if (next[key] !== buttonState[key]) changed[key] = next[key];
    }
    buttonState = next;
    void api.rdpMouseInput(x, y, changed.left, changed.right, changed.middle);
    e.preventDefault();
  });

  canvas.addEventListener("mouseup", (e) => {
    if (!profileId) return;
    const [x, y] = canvasPoint(e);
    const next = { ...buttonState, ...buttonsFromEvent(e) };
    const changed: Partial<Record<"left" | "right" | "middle", boolean>> = {};
    for (const key of ["left", "right", "middle"] as const) {
      if (next[key] !== buttonState[key]) changed[key] = next[key];
    }
    buttonState = next;
    void api.rdpMouseInput(x, y, changed.left, changed.right, changed.middle);
    e.preventDefault();
  });

  canvas.addEventListener(
    "wheel",
    (e) => {
      if (!profileId) return;
      const [x, y] = canvasPoint(e);
      void api.rdpMouseWheel(x, y, Math.sign(e.deltaY) * -120);
      e.preventDefault();
    },
    { passive: false }
  );

  canvas.addEventListener("contextmenu", (e) => e.preventDefault());

  canvas.addEventListener("keydown", (e) => {
    if (!profileId) return;
    const mapping = SCANCODES[e.code];
    if (!mapping) return;
    void api.rdpKeyInput(mapping.code, mapping.extended ?? false, true);
    e.preventDefault();
  });

  canvas.addEventListener("keyup", (e) => {
    if (!profileId) return;
    const mapping = SCANCODES[e.code];
    if (!mapping) return;
    void api.rdpKeyInput(mapping.code, mapping.extended ?? false, false);
    e.preventDefault();
  });

  container.querySelector<HTMLButtonElement>("#open-system-rdp")!.addEventListener("click", async () => {
    if (!profileId) {
      const profiles = await api.listProfiles();
      if (profiles.length === 0) return;
      profileId = profiles[0].id;
    }
    await api.openSystemRdpClient(profileId);
  });

  (async () => {
    unlistenFrame = await onRdpFrame(queueRect);
    unlistenClosed = await onRdpClosed(() => {
      connected = false;
      status.textContent = "Disconnected";
    });
    await connect(DEFAULT_WIDTH, DEFAULT_HEIGHT);
  })();

  return () => {
    window.removeEventListener("resize", scheduleReconnect);
    unlistenFrame?.();
    unlistenClosed?.();
    if (connected) {
      api.rdpDisconnect().catch(() => {});
    }
  };
}
