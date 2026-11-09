#!/usr/bin/env python3
from __future__ import annotations

import json
import plistlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ERRORS: list[str] = []
WARNINGS: list[str] = []


def require(condition: bool, message: str) -> None:
    if not condition:
        ERRORS.append(message)


def warn(condition: bool, message: str) -> None:
    if not condition:
        WARNINGS.append(message)


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def parse_project_yml(path: Path) -> None:
    text = read(path)
    require("name: Gnomad" in text, "project.yml must name the project Gnomad")
    require("type: application" in text, "project.yml must define an application target")
    require("GnomadTests" in text, "project.yml must define GnomadTests")
    require("GENERATE_INFOPLIST_FILE: NO" in text, "project.yml must preserve handcrafted Info.plist")
    require("INFOPLIST_FILE: Gnomad/Info.plist" in text, "project.yml must reference Gnomad/Info.plist")
    require("TARGETED_DEVICE_FAMILY: \"1\"" in text, "project.yml must target iPhone device family")
    require("info:\n      path: Gnomad/Info.plist" not in text, "project.yml must not use destructive target.info plist generation")
    require("SWIFT_OBJC_BRIDGING_HEADER: Gnomad/Gnomad-Bridging-Header.h" in text, "project.yml must wire the FreeRDP Objective-C bridge header")
    require("freerdp3.framework" in text and "winpr3.framework" in text, "project.yml must link staged FreeRDP/iFreeRDP frameworks for launcher spike")
    try:
        import yaml  # type: ignore
    except Exception:
        WARNINGS.append("PyYAML unavailable; project.yml checked textually only")
    else:
        data = yaml.safe_load(text)
        require(data.get("targets", {}).get("Gnomad", {}).get("type") == "application", "YAML parse: Gnomad target must be application")
        require(data.get("targets", {}).get("GnomadTests", {}).get("type") == "bundle.unit-test", "YAML parse: GnomadTests must be unit-test bundle")


def parse_plist(path: Path, required_keys: list[str]) -> dict:
    with path.open("rb") as fh:
        value = plistlib.load(fh)
    require(isinstance(value, dict), f"{path} must parse as plist dict")
    for key in required_keys:
        require(key in value, f"{path} missing {key}")
    return value


def parse_asset_jsons(asset_root: Path) -> None:
    for path in asset_root.rglob("Contents.json"):
        with path.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        require(data.get("info", {}).get("version") == 1, f"{path} missing info.version=1")


def check_swift_seams() -> None:
    checks = {
        # Xcode app target: composition root + FreeRDP bridge only. Portable
        # logic lives in the local GnomadCore/GnomadUI SwiftPM packages (see
        # HANDOFF.md's 2026-10-14 pivot entry for why).
        "apps/ios/Gnomad/App/GnomadApp.swift": ["@main", "GnomadAppState", "FreeRDPAdapter", "GnomadFreeRDPSessionLauncher"],
        "apps/ios/Gnomad/RDP/GnomadFreeRDPSessionLauncher.swift": ["GnomadFreeRDPSessionLauncher", "GnomadRDPSpike", "GnomadFreeRDPLauncher.present"],
        "apps/ios/Gnomad/RDP/Bridge/GnomadFreeRDPLauncher.h": ["@interface GnomadFreeRDPLauncher", "presentFromViewController", "displayName", "password", "security"],
        "apps/ios/Gnomad/RDP/Bridge/GnomadFreeRDPLauncher.m": ["ComputerBookmark", "RDPSession", "GnomadFreeRDPDiagnosticSessionViewController", "GnomadRDPSpike", "security"],
        "apps/ios/Gnomad/RDP/Bridge/GnomadFreeRDPDiagnosticSessionViewController.h": ["GnomadFreeRDPDiagnosticSessionViewController", "RDPSessionViewController"],
        "apps/ios/Gnomad/RDP/Bridge/GnomadFreeRDPDiagnosticSessionViewController.m": ["GnomadRDPDebug", "sessionBitmapContextDidChange", "needsRedrawInRect", "didFailToConnect", "gnomadSendShortcut"],
        # GnomadCore: FreeRDP-bridge-independent logic, testable natively on Linux.
        "apps/ios/GnomadCore/Package.swift": ["GnomadCore"],
        "apps/ios/GnomadCore/Sources/GnomadCore/RDP/RDPClient.swift": ["protocol RDPClient", "connect", "resize", "toggleKeyboard"],
        "apps/ios/GnomadCore/Sources/GnomadCore/RDP/RDPModels.swift": ["RDPConnectionProfile", "RDPConnectionState", "RDPKeyboardShortcut", "RDPConnectionSecurity", "nla"],
        "apps/ios/GnomadCore/Sources/GnomadCore/RDP/FakeRDPClient.swift": ["final class FakeRDPClient", "sentShortcuts", "requestedViewportSize", "failNextConnect"],
        "apps/ios/GnomadCore/Sources/GnomadCore/RDP/FreeRDPBookmarkDraft.swift": ["struct FreeRDPBookmarkDraft", "CertificatePolicy", "isLocalNetworkOnly", "allowUnverifiedForLocalSpikeOnly", "security"],
        "apps/ios/GnomadCore/Sources/GnomadCore/RDP/FreeRDPAdapter.swift": ["final class FreeRDPAdapter", "SessionLauncher", "lastBookmarkDraft", "engineUnavailable", "nonLocalHostRequiresExplicitTrust", "sendShortcut", "dismissSession"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/ConnectionCoordinator.swift": ["@MainActor", "final class ConnectionCoordinator", "connect", "handleScenePhase", "forceDisconnect", "sendKeyboardShortcut"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/AppLifecyclePhase.swift": ["enum AppLifecyclePhase", "active", "background"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/HostProfileStore.swift": ["final class HostProfileStore", "func load", "func save", "invalidHost", "invalidPort", "corruptData"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/KeychainAccessing.swift": ["protocol KeychainAccessing"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/KeychainCredentialStore.swift": ["final class KeychainCredentialStore", "savePassword", "readPassword", "deletePassword", "missingCredential"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/SecurityKeychainAccess.swift": ["canImport(Security)", "kSecClassGenericPassword", "kSecAttrAccessibleWhenUnlockedThisDeviceOnly"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/CompanionTokenStore.swift": ["final class CompanionTokenStore", "saveToken", "readToken", "deleteToken", "missingToken"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/CompanionCoordinator.swift": ["@MainActor", "final class CompanionCoordinator", "isPaired", "hostApps", "func pair", "func refreshApps", "func launchApp", "restoreSavedPairing", "GnomadBridgeError.wrapping", "func unpair", "handleFailure"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/FilesCoordinator.swift": ["@MainActor", "final class FilesCoordinator", "func listFiles", "func readFile"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/TerminalCoordinator.swift": ["@MainActor", "final class TerminalCoordinator", "enum ConnectionState", "func start", "func send", "func stop", "acknowledgeHostControl"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Terminal/TerminalTransport.swift": ["protocol TerminalTransport", "onReceive", "onClose", "func connect", "func send", "func disconnect"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Terminal/URLSessionTerminalTransport.swift": ["final class URLSessionTerminalTransport", "webSocketTask", "Authorization"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Terminal/FakeTerminalTransport.swift": ["final class FakeTerminalTransport", "connectCallCount", "sentData", "simulateReceive", "simulateClose"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Models/HostProfile.swift": ["struct HostProfile", "username", "security", "companionBaseURL"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Models/HostApp.swift": ["struct HostApp", "genericName", "launchable"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeModels.swift": ["struct PairRequest", "struct PairResponse", "struct CapabilitiesResponse", "struct LaunchResponse", "struct DirectoryListing", "struct FileEntry", "struct TextFileResponse", "struct TerminalSession", "struct CreateTerminalRequest"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeError.swift": ["enum GnomadBridgeError", "case unauthorized", "case network", "case decoding", "case server", "userMessage", "static func wrapping"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Bridge/GnomadBridgeClient.swift": ["protocol GnomadBridgeClient", "func health", "func pair", "func capabilities", "func listApps", "func launchApp", "func listFiles", "func readFile", "func createTerminalSession"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Bridge/URLSessionGnomadBridgeClient.swift": ["final class URLSessionGnomadBridgeClient", "Authorization", "Bearer", "serverError", "func listFiles", "func readFile", "func createTerminalSession"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Bridge/FakeGnomadBridgeClient.swift": ["final class FakeGnomadBridgeClient", "pairedCodes", "launchedAppIDs", "capturedTokens", "listedPaths", "readPaths", "terminalAcknowledgements"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/RDPClientContractTests.swift": ["@Test", "fakeClientConnectsAndDisconnects", "fakeClientRecordsKeyboardShortcutsAndResizeRequests", "freeRDPAdapterBuildsBookmarkDraftBeforeLaunch", "freeRDPAdapterFailsClosedWhenEngineIsNotLinked"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/ConnectionCoordinatorTests.swift": ["@Test", "connectMovesThroughConnectedState", "foregroundReconnectsAfterTransientFailure", "forceDisconnectClearsUserIntent", "boundedRetriesGiveUpAndSetRetryExhausted", "noSimultaneousSessionPresentationsWhenConnectCalledTwiceConcurrently", "boundedRetriesCountAsyncFailuresReportedAfterLaunchSessionReturns", "coordinatorForwardsKeyboardShortcutToClient"],
        "apps/ios/GnomadCore/Sources/GnomadCore/Services/SessionHistoryStore.swift": ["final class SessionHistoryStore", "struct SessionHistoryEntry", "gnomad.sessionHistory.v1", "capacity"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/SessionHistoryStoreTests.swift": ["@Test", "recordInsertsNewestFirst", "historyIsCappedAtCapacity", "corruptPayloadReadsAsEmpty"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/HostProfileStoreTests.swift": ["@Test", "loadingEmptyStoreReturnsAnEmptySnapshot", "saveThenLoadReturnsTheSameSnapshot", "savingAnInvalidPortThrowsAndDoesNotPersist"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/KeychainCredentialStoreTests.swift": ["@Test", "savedPasswordCanBeReadBack", "replacingTheProfileIdentityDeletesTheOldCredential", "inaccessibleKeychainPropagatesAsAFailureDistinctFromMissing"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/CompanionTokenStoreTests.swift": ["@Test", "savedTokenCanBeReadBack", "rdpPasswordAndCompanionTokenForTheSameProfileDoNotCollide"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/GnomadBridgeClientTests.swift": ["@Test", "healthSucceedsWithoutAnAuthorizationHeader", "pairSendsCodeAndDecodesToken", "missingOrInvalidTokenBothSurfaceAsUnauthorized", "launchAppPercentEncodesTheIDInThePathAndDecodesTheResponse", "listFilesWithPathEncodesItAsAQueryItem", "createTerminalSessionSendsAcknowledgementAndDecodesSession"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/FilesCoordinatorTests.swift": ["@Test", "listFilesReturnsTheDecodedListing", "listFilesWithoutPairingFailsWithoutCallingTheClient", "readFileUnsupportedTypeSurfacesTheServerError"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/TerminalCoordinatorTests.swift": ["@Test", "startWithoutAcknowledgementFailsWithoutCallingTheClient", "startSucceedsAndConnectsTheTransport", "receivedBytesRenderOntoTheScreenBuffer", "transportCloseWithErrorMarksFailed"],
        "apps/ios/GnomadCore/Tests/GnomadCoreTests/CompanionCoordinatorTests.swift": ["@Test", "pairSuccessStoresTokenAndRefreshesApps", "restoreSavedPairingReflectsAPreviouslyStoredToken", "launchAppWithoutPairingFailsWithoutCallingTheClient", "unauthorizedLaunchFailureClearsPairing", "unpairClearsStoredTokenAndDiscoveredState"],
        # GnomadUI: SwiftUI views, Apple-only, depends on GnomadCore.
        "apps/ios/GnomadUI/Package.swift": ["GnomadUI", "GnomadCore"],
        "apps/ios/GnomadUI/Sources/GnomadUI/App/GnomadAppState.swift": ["@Observable", "func beginConnection", "func cancelConnection", "connectionFlow", "SessionHistoryStore", "final class GnomadAppState", "inputMode", "connectionCoordinator", "companionCoordinator", "filesCoordinator", "terminalCoordinator", "savedProfiles", "func saveProfile", "func selectProfile", "func deleteProfile", "connectToSavedHostIfNeeded", "HostProfileStore", "KeychainCredentialStore"],
        "apps/ios/GnomadUI/Sources/GnomadUI/App/RootView.swift": ["GnomadTabBar", "GnomadTab", "MachinesScreen", "ActivityScreen", "SetupScreen", "ConnectingScreen", "connectionStateDidChange", "OnboardingView", "hostProfile == nil", "GNOMAD_RDP_AUTOLAUNCH_HOST", "onChange(of: scenePhase)", "handleScenePhase", "refreshCompanionAppsIfPaired"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Onboarding/OnboardingView.swift": ["struct OnboardingView", "HostSetupView"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Hosts/HostSetupView.swift": ["struct HostSetupView", "saveProfile", "ConnectionTestView", "HostProfileStoreError", "sensoryFeedback"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Hosts/ConnectionTestView.swift": ["enum ConnectionTestResult", "case idle", "case valid", "case invalid"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Hosts/PairHostView.swift": ["struct PairHostView", "companionCoordinator.pair", "CompanionCapabilitiesView", "sensoryFeedback"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Machines/MachinesScreen.swift": ["struct MachinesScreen", "MachineListView", "AppGridView", "isPresentingPairHost", "PairHostView", "companionCoordinator.launchApp", "connectToSavedHostIfNeeded", "beginConnection", "LaunchErrorBanner", "isPresentingTerminal", "isPresentingFiles", "TerminalView", "FilesBrowserView", "Your Machines"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Machines/MachineListView.swift": ["struct MachineListView", "MachineCard", "onConnect", "onEdit", "onDelete", "AddMachineRow", "scrollTargetBehavior", "confirmingDeleteProfile", "ConnectionStatusBadge"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Setup/SetupScreen.swift": ["struct SetupScreen", "companionCoordinator.isPaired", "CompanionCapabilitiesView", "Unpair", "companionCoordinator.unpair", "setPhoneDisplayEnabled", "Reset Node position", "About GNOMAD"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Shared/CompanionCapabilitiesView.swift": ["struct CompanionCapabilitiesView", "CapabilitiesResponse", "LabeledContent"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Machines/AppGridView.swift": ["struct AppGridView", "isCompanionPaired", "hostApps", "Pair GNOMAD Host to unlock", "onSelectTerminal", "onSelectFiles"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Terminal/TerminalView.swift": ["struct TerminalView", "terminalCoordinator", "hasAcknowledgedWarning", "This controls your host's shell"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Files/FilesBrowserView.swift": ["struct FilesBrowserView", "struct FilePreviewView", "filesCoordinator", "NavigationLink", "Can't preview this file"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Machines/GnomadAppIcon.swift": ["struct GnomadAppIcon", "isEnabled", "PressScaleButtonStyle"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Activity/ActivityScreen.swift": ["struct ActivityScreen", "sessionHistory", "clearSessionHistory", "confirmationDialog"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Connection/ConnectingScreen.swift": ["struct ConnectingScreen", "ConnectionTimeline", "cancelConnection", "AdaptingIllustration", "StatusIllustration"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Connection/ConnectionFlow.swift": ["struct ConnectionFlow", "case locating", "case adapting", "case negotiating", "generation", "sanitizedHostName"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Connection/ConnectionStageCopy.swift": ["enum ConnectionStageCopy", "Locating machine...", "Negotiating session...", "You're not at your desk."],
        "apps/ios/GnomadUI/Sources/GnomadUI/Branding/GnomadMascot.swift": ["struct GnomadMascot", "enum GnomadExpression", "hoodPath", "facePath"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Components/GnomadTabBar.swift": ["struct GnomadTabBar", "enum GnomadRootTab", "Machines", "Activity", "Settings"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Components/StatusIllustration.swift": ["struct StatusIllustration", "Your desk is looking a little empty.", "Looks like your desktop stayed behind."],
        "apps/ios/GnomadUI/Sources/GnomadUI/DesignSystem/GnomadTypography.swift": ["GnomadFonts", "CTFontManagerRegisterFontsForURL", "Geist-Regular", "IBMPlexMono"],
        "apps/ios/GnomadUI/Sources/GnomadUI/Features/Shared/PressScaleButtonStyle.swift": ["struct PressScaleButtonStyle", "accessibilityReduceMotion"],
        "apps/ios/GnomadTests/AppTargetPackageWiringTests.swift": ["@Test", "appTargetWiresGnomadCoreAndUI"],
    }
    for rel, needles in checks.items():
        path = ROOT / rel
        require(path.exists(), f"missing {rel}")
        if path.exists():
            text = read(path)
            for needle in needles:
                require(needle in text, f"{rel} missing {needle}")
            require("fatalError(" not in text, f"{rel} must not contain fatalError")
            require("try!" not in text, f"{rel} must not contain try!")


def check_docs() -> None:
    for rel in [
        "README.md",
        "HANDOFF.md",
        "docs/architecture.md",
        "docs/security.md",
        "docs/test-plan.md",
        "docs/host-compatibility-matrix.md",
        "docs/rdp-spike.md",
        "docs/ios-device-build.md",
        "shared/api/gnomad-openapi.yaml",
        "scripts/validate_freerdp_spike.py",
        "scripts/t640/stage-freerdp-ios-spike-runbook.py",
    ]:
        path = ROOT / rel
        require(path.exists(), f"missing {rel}")
        if path.exists():
            require(path.stat().st_size > 100, f"{rel} looks too small")


def check_host_companion_scaffold() -> None:
    checks = {
        "host/Cargo.toml": ["[workspace]", "gnomadd", "gnomad-cli", "axum", "tokio", "uuid"],
        "host/gnomadd/Cargo.toml": ["name = \"gnomadd\"", "tower-http", "tempfile"],
        # main.rs is now just process wiring (control socket + HTTP server); the
        # router/endpoints/state live in lib.rs so they're testable from
        # host/gnomadd/tests/*.rs without a running process (Task 3.3 replaced
        # the GNOMAD_DEV_TOKEN stub with real pairing.rs-backed tokens).
        "host/gnomadd/src/main.rs": ["GNOMAD_BIND", "bind_control_socket", "PairingManager", "router"],
        "host/gnomadd/src/lib.rs": [
            "/v1/health", "/v1/capabilities", "/v1/apps", "/v1/pair",
            "/v1/apps/:id/launch", "/v1/files", "/v1/terminal/sessions",
            "/v1/session/terminate", "SessionControlSupport",
            "require_bearer", "struct AppState",
        ],
        "host/gnomadd/src/auth.rs": ["missing_token", "invalid_token", "Bearer ", "require_bearer", "PairingManager"],
        "host/gnomadd/src/apps.rs": ["DesktopApp", "parse_desktop_entry", "NoDisplay", "Terminal", "/usr/share/applications"],
        "host/gnomadd/src/pairing.rs": ["PairingManager", "CREATE_PAIRING_CODE", "verify_token", "expires_in_seconds"],
        "host/gnomadd/src/launch.rs": ["LaunchService", "GtkLaunchBackend", "gtk-launch"],
        "host/gnomadd/src/files.rs": ["FileService", "DirectoryListing", "TextFile"],
        "host/gnomadd/src/terminal.rs": ["TerminalManager", "TerminalSession"],
        "host/gnomadd/src/session.rs": ["enum SessionControlSupport", "Unsupported", "fn detect", "fn status", "fn reason"],
        "host/gnomadd/tests/pairing.rs": ["expired_pairing_code_is_rejected", "pairing_code_is_single_use_and_token_authenticates"],
        "host/gnomadd/tests/launch.rs": ["launches_only_an_exact_discovered_desktop_id", "rejects_unsafe_and_non_launchable_discovered_entries"],
        "host/gnomadd/tests/files.rs": ["rejects_traversal_hidden_paths_and_symlink_escape", "lists_visible_entries_and_reads_bounded_text"],
        "host/gnomadd/tests/terminal.rs": ["terminal_manager_enforces_one_attachment_and_releases_cleanly", "websocket_runs_commands_and_releases_session_after_exit"],
        "host/gnomadd/tests/session.rs": ["terminate_session_reports_unsupported_with_a_reason", "terminate_session_requires_authentication", "capabilities_reports_session_control_as_unsupported"],
        "host/gnomad-cli/Cargo.toml": ["name = \"gnomad-cli\"", "name = \"gnomad\""],
        "host/gnomad-cli/src/main.rs": ["gnomad pair", "CREATE_PAIRING_CODE", "host_url="],
        "host/packaging/debian/control": ["Package: gnomad-host", "Architecture:", "Description:"],
        "host/packaging/debian/postinst": ["systemctl --global enable gnomad.service", "gnomad pair"],
        "host/packaging/debian/gnomad.service": ["ExecStart=/usr/bin/gnomadd", "WantedBy=graphical-session.target"],
        "scripts/ubuntu/setup-test-host.sh": ["cargo build --release", "dpkg-deb", "apt-get install", "/v1/health"],
        "shared/api/gnomad-openapi.yaml": [
            "/v1/health", "/v1/capabilities", "/v1/apps", "/v1/pair",
            "/v1/apps/{id}/launch", "/v1/files", "/v1/terminal/sessions", "bearerAuth",
        ],
    }
    for rel, needles in checks.items():
        path = ROOT / rel
        require(path.exists(), f"missing {rel}")
        if path.exists():
            text = read(path)
            for needle in needles:
                require(needle in text, f"{rel} missing {needle}")
            require("TODO" not in text, f"{rel} must not contain TODO")


def check_desktop_scaffold() -> None:
    checks = {
        "apps/desktop/src-tauri/Cargo.toml": ["[workspace]", "ironrdp-connector", "keyring", "tauri"],
        "apps/desktop/src-tauri/src/api.rs": ["pub struct ApiClient", "pub async fn pair", "pub async fn health"],
        "apps/desktop/src-tauri/src/store.rs": [
            "struct HostProfileStore", "struct CompanionTokenStore",
            "struct KeychainCredentialStore", "struct CompanionCertificatePinStore",
        ],
        "apps/desktop/src-tauri/src/coordinator.rs": ["fn pair", "prepare_not_desk", "NotDeskPreparation"],
        "apps/desktop/src-tauri/src/terminal.rs": ["TerminalTransport", "TerminalSender", "TerminalReceiver"],
        "apps/desktop/src-tauri/src/rdp/mod.rs": ["pub mod input", "pub mod session"],
        "apps/desktop/src-tauri/src/rdp/session.rs": ["struct RdpSession", "ActiveStage", "DirtyRectUpdate"],
        "apps/desktop/src-tauri/src/rdp/input.rs": ["fn mouse_event", "fn key_event"],
        "apps/desktop/src-tauri/src/main.rs": ["cmd_pair", "cmd_rdp_connect", "cmd_create_terminal_session"],
        "apps/desktop/src-tauri/tests/api_client.rs": ["health_reports_ok_without_auth"],
        "apps/desktop/src-tauri/tests/terminal.rs": ["terminal_round_trips_commands_over_binary_frames"],
        "apps/desktop/src-tauri/tests/not_desk.rs": ["not_desk_falls_back_to_native_when_unpaired"],
        "apps/desktop/README.md": ["cargo tauri build", "personal build"],
        "apps/desktop/ui/package.json": ["@tauri-apps/api", "vite"],
        "apps/desktop/ui/src/api.ts": ["cmd_pair", "cmd_rdp_connect"],
        "apps/desktop/ui/src/screens/desktop.ts": ["prepareNotDesk", "onRdpFrame"],
        "apps/desktop/ui/src/screens/terminal.ts": ["createTerminalSession"],
    }
    for rel, needles in checks.items():
        path = ROOT / rel
        require(path.exists(), f"missing {rel}")
        if path.exists():
            text = read(path)
            for needle in needles:
                require(needle in text, f"{rel} missing {needle}")
            require("TODO" not in text, f"{rel} must not contain TODO")


def check_no_generated_xcodeproj() -> None:
    generated = list((ROOT / "apps/ios").glob("*.xcodeproj"))
    require(not generated, "generated .xcodeproj should not be checked in yet")


def main() -> int:
    check_docs()
    check_host_companion_scaffold()
    check_desktop_scaffold()
    parse_project_yml(ROOT / "apps/ios/project.yml")
    info = parse_plist(ROOT / "apps/ios/Gnomad/Info.plist", ["CFBundleDisplayName", "CFBundleIdentifier", "UILaunchScreen"])
    require(info.get("CFBundleDisplayName") == "GNOMAD", "Info.plist display name must be GNOMAD")
    privacy = parse_plist(ROOT / "apps/ios/Gnomad/PrivacyInfo.xcprivacy", ["NSPrivacyCollectedDataTypes", "NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyAccessedAPITypes"])
    require(privacy.get("NSPrivacyTracking") is False, "PrivacyInfo must declare no tracking")
    parse_asset_jsons(ROOT / "apps/ios/Gnomad/Assets.xcassets")
    check_swift_seams()
    check_no_generated_xcodeproj()
    guard = subprocess.run(
        [sys.executable, str(ROOT / "scripts/tests/test_gnomad_no_legacy.py")],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    require(guard.returncode == 0, f"legacy-name guard failed: {guard.stdout}{guard.stderr}")

    for warning in WARNINGS:
        print(f"WARNING: {warning}")
    if ERRORS:
        for error in ERRORS:
            print(f"ERROR: {error}")
        print(f"VALIDATION_FAILED errors={len(ERRORS)} warnings={len(WARNINGS)}")
        return 1
    print(f"VALIDATION_OK warnings={len(WARNINGS)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
