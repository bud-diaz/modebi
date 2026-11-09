import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";

export interface HealthResponse {
  status: string;
  service: string;
  version: string;
  authRequired: boolean;
  platform: string;
  desktopServer: string;
}

export interface PairDesktopServerResponse {
  port: number;
  username: string;
  password: string;
  certFingerprint: string;
}

export interface PairResponse {
  token: string;
  tokenType: string;
  desktopServer?: PairDesktopServerResponse;
}

export interface CapabilitiesResponse {
  platform: string;
  desktopServer: string;
  appDiscovery: boolean;
  appLaunch: string;
  files: string;
  terminal: string;
  sessionControl: string;
  displayMode: string;
  displayRotate: string;
  secureDesktopActive: boolean;
}

export interface DesktopApp {
  id: string;
  name: string;
  genericName?: string;
  icon?: string;
  categories: string[];
  launchable: boolean;
}

export interface LaunchResponse {
  status: string;
  appId: string;
}

export interface FileEntry {
  name: string;
  path: string;
  kind: string;
  size?: number;
}

export interface DirectoryListing {
  path: string;
  entries: FileEntry[];
}

export interface TextFile {
  path: string;
  content: string;
  size: number;
}

export type HostPlatform = "linux" | "windows";
export type RdpSecurity = "automatic" | "rdp" | "tls" | "nla";

export interface HostProfile {
  id: string;
  displayName: string;
  host: string;
  hostPlatform?: HostPlatform;
  bridgePort?: number;
  rdpPort: number;
  username: string;
  security: RdpSecurity;
}

export interface TerminalSession {
  id: string;
  streamPath: string;
}

export type NotDeskPreparation =
  | { kind: "native" }
  | { kind: "nativeFallback"; message: string }
  | {
      kind: "windowsPrimaryMirror";
      sourceWidth: number;
      sourceHeight: number;
      streamWidth: number;
      streamHeight: number;
    };

export interface DirtyRectUpdate {
  x: number;
  y: number;
  width: number;
  height: number;
  /// Tightly packed RGBA bytes for exactly this rect.
  rgba: number[];
}

export const api = {
  health: (baseUrl: string) => invoke<HealthResponse>("cmd_health", { baseUrl }),
  pair: (profileId: string, code: string) =>
    invoke<PairResponse>("cmd_pair", { profileId, code }),
  capabilities: (profileId: string) =>
    invoke<CapabilitiesResponse>("cmd_capabilities", { profileId }),
  listApps: (profileId: string) => invoke<DesktopApp[]>("cmd_list_apps", { profileId }),
  launchApp: (profileId: string, id: string) =>
    invoke<LaunchResponse>("cmd_launch_app", { profileId, id }),
  listFiles: (profileId: string, path?: string) =>
    invoke<DirectoryListing>("cmd_list_files", { profileId, path }),
  readFile: (profileId: string, path: string) =>
    invoke<TextFile>("cmd_read_file", { profileId, path }),
  listProfiles: () => invoke<HostProfile[]>("cmd_list_profiles"),
  saveProfile: (profile: HostProfile) => invoke<void>("cmd_save_profile", { profile }),
  deleteProfile: (profileId: string) => invoke<void>("cmd_delete_profile", { profileId }),
  createTerminalSession: (profileId: string, acknowledgeHostControl: boolean) =>
    invoke<TerminalSession>("cmd_create_terminal_session", {
      profileId,
      acknowledgeHostControl,
    }),
  terminalSend: (data: Uint8Array) => invoke<void>("cmd_terminal_send", { data: Array.from(data) }),
  terminalDisconnect: () => invoke<void>("cmd_terminal_disconnect"),
  prepareNotDesk: (profileId: string, width: number, height: number) =>
    invoke<NotDeskPreparation>("cmd_prepare_not_desk", { profileId, width, height }),
  rdpConnect: (profileId: string, width: number, height: number) =>
    invoke<void>("cmd_rdp_connect", { profileId, width, height }),
  rdpDisconnect: () => invoke<void>("cmd_rdp_disconnect"),
  rdpMouseInput: (x: number, y: number, left?: boolean, right?: boolean, middle?: boolean) =>
    invoke<void>("cmd_rdp_mouse_input", { x, y, left, right, middle }),
  rdpMouseWheel: (x: number, y: number, rotation: number) =>
    invoke<void>("cmd_rdp_mouse_wheel", { x, y, rotation }),
  rdpKeyInput: (scancode: number, extended: boolean, pressed: boolean) =>
    invoke<void>("cmd_rdp_key_input", { scancode, extended, pressed }),
  openSystemRdpClient: (profileId: string) =>
    invoke<void>("cmd_open_system_rdp_client", { profileId }),
};

export function onTerminalData(callback: (bytes: Uint8Array) => void): Promise<UnlistenFn> {
  return listen<number[]>("terminal:data", (event) => callback(new Uint8Array(event.payload)));
}

export function onTerminalClosed(callback: () => void): Promise<UnlistenFn> {
  return listen("terminal:closed", () => callback());
}

export function onRdpFrame(callback: (rect: DirtyRectUpdate) => void): Promise<UnlistenFn> {
  return listen<DirtyRectUpdate>("rdp:frame", (event) => callback(event.payload));
}

export function onRdpClosed(callback: () => void): Promise<UnlistenFn> {
  return listen("rdp:closed", () => callback());
}
