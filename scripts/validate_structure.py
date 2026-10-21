#!/usr/bin/env python3
from __future__ import annotations

import json
import plistlib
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
    require("name: Modebi" in text, "project.yml must name the project Modebi")
    require("type: application" in text, "project.yml must define an application target")
    require("ModebiTests" in text, "project.yml must define ModebiTests")
    require("GENERATE_INFOPLIST_FILE: NO" in text, "project.yml must preserve handcrafted Info.plist")
    require("INFOPLIST_FILE: Modebi/Info.plist" in text, "project.yml must reference Modebi/Info.plist")
    require("TARGETED_DEVICE_FAMILY: \"1\"" in text, "project.yml must target iPhone device family")
    require("info:\n      path: Modebi/Info.plist" not in text, "project.yml must not use destructive target.info plist generation")
    require("SWIFT_OBJC_BRIDGING_HEADER: Modebi/Modebi-Bridging-Header.h" in text, "project.yml must wire the FreeRDP Objective-C bridge header")
    require("freerdp3.framework" in text and "winpr3.framework" in text, "project.yml must link staged FreeRDP/iFreeRDP frameworks for launcher spike")
    try:
        import yaml  # type: ignore
    except Exception:
        WARNINGS.append("PyYAML unavailable; project.yml checked textually only")
    else:
        data = yaml.safe_load(text)
        require(data.get("targets", {}).get("Modebi", {}).get("type") == "application", "YAML parse: Modebi target must be application")
        require(data.get("targets", {}).get("ModebiTests", {}).get("type") == "bundle.unit-test", "YAML parse: ModebiTests must be unit-test bundle")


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
        # logic lives in the local ModebiCore/ModebiUI SwiftPM packages (see
        # HANDOFF.md's 2026-10-14 pivot entry for why).
        "apps/ios/Modebi/App/ModebiApp.swift": ["@main", "ModebiAppState", "FreeRDPAdapter", "ModebiFreeRDPSessionLauncher"],
        "apps/ios/Modebi/RDP/ModebiFreeRDPSessionLauncher.swift": ["ModebiFreeRDPSessionLauncher", "ModebiRDPSpike", "ModebiFreeRDPLauncher.present"],
        "apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.h": ["@interface ModebiFreeRDPLauncher", "presentFromViewController", "displayName", "password", "security"],
        "apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m": ["ComputerBookmark", "RDPSession", "ModebiFreeRDPDiagnosticSessionViewController", "ModebiRDPSpike", "security"],
        "apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.h": ["ModebiFreeRDPDiagnosticSessionViewController", "RDPSessionViewController"],
        "apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m": ["ModebiRDPDebug", "sessionBitmapContextDidChange", "needsRedrawInRect", "didFailToConnect", "modebiSendShortcut"],
        # ModebiCore: FreeRDP-bridge-independent logic, testable natively on Linux.
        "apps/ios/ModebiCore/Package.swift": ["ModebiCore"],
        "apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPClient.swift": ["protocol RDPClient", "connect", "resize", "toggleKeyboard"],
        "apps/ios/ModebiCore/Sources/ModebiCore/RDP/RDPModels.swift": ["RDPConnectionProfile", "RDPConnectionState", "RDPKeyboardShortcut", "RDPConnectionSecurity", "nla"],
        "apps/ios/ModebiCore/Sources/ModebiCore/RDP/FakeRDPClient.swift": ["final class FakeRDPClient", "sentShortcuts", "requestedViewportSize", "failNextConnect"],
        "apps/ios/ModebiCore/Sources/ModebiCore/RDP/FreeRDPBookmarkDraft.swift": ["struct FreeRDPBookmarkDraft", "CertificatePolicy", "isLocalNetworkOnly", "allowUnverifiedForLocalSpikeOnly", "security"],
        "apps/ios/ModebiCore/Sources/ModebiCore/RDP/FreeRDPAdapter.swift": ["final class FreeRDPAdapter", "SessionLauncher", "lastBookmarkDraft", "engineUnavailable", "nonLocalHostRequiresExplicitTrust", "sendShortcut", "dismissSession"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/ConnectionCoordinator.swift": ["@MainActor", "final class ConnectionCoordinator", "connect", "handleScenePhase", "forceDisconnect", "sendKeyboardShortcut"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/AppLifecyclePhase.swift": ["enum AppLifecyclePhase", "active", "background"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/HostProfileStore.swift": ["final class HostProfileStore", "func load", "func save", "invalidHost", "invalidPort", "corruptData"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/KeychainAccessing.swift": ["protocol KeychainAccessing"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/KeychainCredentialStore.swift": ["final class KeychainCredentialStore", "savePassword", "readPassword", "deletePassword", "missingCredential"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/SecurityKeychainAccess.swift": ["canImport(Security)", "kSecClassGenericPassword", "kSecAttrAccessibleWhenUnlockedThisDeviceOnly"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/CompanionTokenStore.swift": ["final class CompanionTokenStore", "saveToken", "readToken", "deleteToken", "missingToken"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/CompanionCoordinator.swift": ["@MainActor", "final class CompanionCoordinator", "isPaired", "hostApps", "func pair", "func refreshApps", "func launchApp", "restoreSavedPairing", "ModebiBridgeError.wrapping", "func unpair", "handleFailure"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/FilesCoordinator.swift": ["@MainActor", "final class FilesCoordinator", "func listFiles", "func readFile"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/TerminalCoordinator.swift": ["@MainActor", "final class TerminalCoordinator", "enum ConnectionState", "func start", "func send", "func stop", "acknowledgeHostControl"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Terminal/TerminalTransport.swift": ["protocol TerminalTransport", "onReceive", "onClose", "func connect", "func send", "func disconnect"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Terminal/URLSessionTerminalTransport.swift": ["final class URLSessionTerminalTransport", "webSocketTask", "Authorization"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Terminal/FakeTerminalTransport.swift": ["final class FakeTerminalTransport", "connectCallCount", "sentData", "simulateReceive", "simulateClose"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Models/HostProfile.swift": ["struct HostProfile", "username", "security", "companionBaseURL"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Models/HostApp.swift": ["struct HostApp", "genericName", "launchable"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Bridge/ModebiBridgeModels.swift": ["struct PairRequest", "struct PairResponse", "struct CapabilitiesResponse", "struct LaunchResponse", "struct DirectoryListing", "struct FileEntry", "struct TextFileResponse", "struct TerminalSession", "struct CreateTerminalRequest"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Bridge/ModebiBridgeError.swift": ["enum ModebiBridgeError", "case unauthorized", "case network", "case decoding", "case server", "userMessage", "static func wrapping"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Bridge/ModebiBridgeClient.swift": ["protocol ModebiBridgeClient", "func health", "func pair", "func capabilities", "func listApps", "func launchApp", "func listFiles", "func readFile", "func createTerminalSession"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Bridge/URLSessionModebiBridgeClient.swift": ["final class URLSessionModebiBridgeClient", "Authorization", "Bearer", "serverError", "func listFiles", "func readFile", "func createTerminalSession"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Bridge/FakeModebiBridgeClient.swift": ["final class FakeModebiBridgeClient", "pairedCodes", "launchedAppIDs", "capturedTokens", "listedPaths", "readPaths", "terminalAcknowledgements"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/RDPClientContractTests.swift": ["@Test", "fakeClientConnectsAndDisconnects", "fakeClientRecordsKeyboardShortcutsAndResizeRequests", "freeRDPAdapterBuildsBookmarkDraftBeforeLaunch", "freeRDPAdapterFailsClosedWhenEngineIsNotLinked"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/ConnectionCoordinatorTests.swift": ["@Test", "connectMovesThroughConnectedState", "foregroundReconnectsAfterTransientFailure", "forceDisconnectClearsUserIntent", "boundedRetriesGiveUpAndSetRetryExhausted", "noSimultaneousSessionPresentationsWhenConnectCalledTwiceConcurrently", "boundedRetriesCountAsyncFailuresReportedAfterLaunchSessionReturns", "coordinatorForwardsKeyboardShortcutToClient"],
        "apps/ios/ModebiCore/Sources/ModebiCore/Services/SessionHistoryStore.swift": ["final class SessionHistoryStore", "struct SessionHistoryEntry", "gnomad.sessionHistory.v1", "capacity"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/SessionHistoryStoreTests.swift": ["@Test", "recordInsertsNewestFirst", "historyIsCappedAtCapacity", "corruptPayloadReadsAsEmpty"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/HostProfileStoreTests.swift": ["@Test", "loadingEmptyStoreReturnsAnEmptySnapshot", "saveThenLoadReturnsTheSameSnapshot", "savingAnInvalidPortThrowsAndDoesNotPersist"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/KeychainCredentialStoreTests.swift": ["@Test", "savedPasswordCanBeReadBack", "replacingTheProfileIdentityDeletesTheOldCredential", "inaccessibleKeychainPropagatesAsAFailureDistinctFromMissing"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/CompanionTokenStoreTests.swift": ["@Test", "savedTokenCanBeReadBack", "rdpPasswordAndCompanionTokenForTheSameProfileDoNotCollide"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/ModebiBridgeClientTests.swift": ["@Test", "healthSucceedsWithoutAnAuthorizationHeader", "pairSendsCodeAndDecodesToken", "missingOrInvalidTokenBothSurfaceAsUnauthorized", "launchAppPercentEncodesTheIDInThePathAndDecodesTheResponse", "listFilesWithPathEncodesItAsAQueryItem", "createTerminalSessionSendsAcknowledgementAndDecodesSession"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/FilesCoordinatorTests.swift": ["@Test", "listFilesReturnsTheDecodedListing", "listFilesWithoutPairingFailsWithoutCallingTheClient", "readFileUnsupportedTypeSurfacesTheServerError"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/TerminalCoordinatorTests.swift": ["@Test", "startWithoutAcknowledgementFailsWithoutCallingTheClient", "startSucceedsAndConnectsTheTransport", "receivedBytesAppendToOutputAsUTF8", "transportCloseWithErrorMarksFailed"],
        "apps/ios/ModebiCore/Tests/ModebiCoreTests/CompanionCoordinatorTests.swift": ["@Test", "pairSuccessStoresTokenAndRefreshesApps", "restoreSavedPairingReflectsAPreviouslyStoredToken", "launchAppWithoutPairingFailsWithoutCallingTheClient", "unauthorizedLaunchFailureClearsPairing", "unpairClearsStoredTokenAndDiscoveredState"],
        # ModebiUI: SwiftUI views, Apple-only, depends on ModebiCore.
        "apps/ios/ModebiUI/Package.swift": ["ModebiUI", "ModebiCore"],
        "apps/ios/ModebiUI/Sources/ModebiUI/App/ModebiAppState.swift": ["@Observable", "func beginConnection", "func cancelConnection", "connectionFlow", "SessionHistoryStore", "final class ModebiAppState", "inputMode", "connectionCoordinator", "companionCoordinator", "filesCoordinator", "terminalCoordinator", "savedProfiles", "func saveProfile", "func selectProfile", "func deleteProfile", "connectToSavedHostIfNeeded", "HostProfileStore", "KeychainCredentialStore"],
        "apps/ios/ModebiUI/Sources/ModebiUI/App/RootView.swift": ["GnomadTabBar", "ModebiTab", "MachinesScreen", "ActivityScreen", "SetupScreen", "ConnectingScreen", "connectionStateDidChange", "OnboardingView", "hostProfile == nil", "MODEBI_RDP_AUTOLAUNCH_HOST", "onChange(of: scenePhase)", "handleScenePhase", "refreshCompanionAppsIfPaired"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Onboarding/OnboardingView.swift": ["struct OnboardingView", "HostSetupView"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/HostSetupView.swift": ["struct HostSetupView", "saveProfile", "ConnectionTestView", "HostProfileStoreError", "sensoryFeedback"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/ConnectionTestView.swift": ["enum ConnectionTestResult", "case idle", "case valid", "case invalid"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Hosts/PairHostView.swift": ["struct PairHostView", "companionCoordinator.pair", "CompanionCapabilitiesView", "sensoryFeedback"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/MachinesScreen.swift": ["struct MachinesScreen", "MachineListView", "AppGridView", "isPresentingPairHost", "PairHostView", "companionCoordinator.launchApp", "connectToSavedHostIfNeeded", "beginConnection", "LaunchErrorBanner", "isPresentingTerminal", "isPresentingFiles", "TerminalView", "FilesBrowserView", "Your Machines"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/MachineListView.swift": ["struct MachineListView", "MachineCard", "onConnect", "onEdit", "onDelete", "AddMachineRow", "SwipeToDeleteRow", "ConnectionStatusBadge"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Setup/SetupScreen.swift": ["struct SetupScreen", "companionCoordinator.isPaired", "CompanionCapabilitiesView", "Unpair", "companionCoordinator.unpair", "setPhoneDisplayEnabled", "Reset Node position", "About GNOMAD"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Shared/CompanionCapabilitiesView.swift": ["struct CompanionCapabilitiesView", "CapabilitiesResponse", "LabeledContent"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/AppGridView.swift": ["struct AppGridView", "isCompanionPaired", "hostApps", "Pair GNOMAD Host to unlock", "onSelectTerminal", "onSelectFiles"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Terminal/TerminalView.swift": ["struct TerminalView", "terminalCoordinator", "hasAcknowledgedWarning", "This controls your host's shell"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Files/FilesBrowserView.swift": ["struct FilesBrowserView", "struct FilePreviewView", "filesCoordinator", "NavigationLink", "Can't preview this file"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/ModebiAppIcon.swift": ["struct ModebiAppIcon", "isEnabled", "PressScaleButtonStyle"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Activity/ActivityScreen.swift": ["struct ActivityScreen", "sessionHistory", "clearSessionHistory", "confirmationDialog"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Connection/ConnectingScreen.swift": ["struct ConnectingScreen", "ConnectionTimeline", "cancelConnection", "AdaptingIllustration", "StatusIllustration"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Connection/ConnectionFlow.swift": ["struct ConnectionFlow", "case locating", "case adapting", "case negotiating", "generation", "sanitizedHostName"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Connection/ConnectionStageCopy.swift": ["enum ConnectionStageCopy", "Locating machine...", "Negotiating session...", "You're not at your desk."],
        "apps/ios/ModebiUI/Sources/ModebiUI/Branding/GnomadMascot.swift": ["struct GnomadMascot", "enum GnomadExpression", "hoodPath", "facePath"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Components/GnomadTabBar.swift": ["struct GnomadTabBar", "enum GnomadRootTab", "Machines", "Activity", "Settings"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Components/StatusIllustration.swift": ["struct StatusIllustration", "Your desk is looking a little empty.", "Looks like your desktop stayed behind."],
        "apps/ios/ModebiUI/Sources/ModebiUI/DesignSystem/GnomadTypography.swift": ["GnomadFonts", "CTFontManagerRegisterFontsForURL", "Geist-Regular", "IBMPlexMono"],
        "apps/ios/ModebiUI/Sources/ModebiUI/Features/Shared/PressScaleButtonStyle.swift": ["struct PressScaleButtonStyle", "accessibilityReduceMotion"],
        "apps/ios/ModebiTests/AppTargetPackageWiringTests.swift": ["@Test", "appTargetWiresModebiCoreAndUI"],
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
        "shared/api/modebi-openapi.yaml",
        "scripts/validate_freerdp_spike.py",
        "scripts/t640/stage-freerdp-ios-spike-runbook.py",
    ]:
        path = ROOT / rel
        require(path.exists(), f"missing {rel}")
        if path.exists():
            require(path.stat().st_size > 100, f"{rel} looks too small")


def check_host_companion_scaffold() -> None:
    checks = {
        "host/Cargo.toml": ["[workspace]", "modebid", "modebi-cli", "axum", "tokio", "uuid"],
        "host/modebid/Cargo.toml": ["name = \"modebid\"", "tower-http", "tempfile"],
        # main.rs is now just process wiring (control socket + HTTP server); the
        # router/endpoints/state live in lib.rs so they're testable from
        # host/modebid/tests/*.rs without a running process (Task 3.3 replaced
        # the MODEBI_DEV_TOKEN stub with real pairing.rs-backed tokens).
        "host/modebid/src/main.rs": ["MODEBID_BIND", "bind_control_socket", "PairingManager", "router"],
        "host/modebid/src/lib.rs": [
            "/v1/health", "/v1/capabilities", "/v1/apps", "/v1/pair",
            "/v1/apps/:id/launch", "/v1/files", "/v1/terminal/sessions",
            "/v1/session/terminate", "SessionControlSupport",
            "require_bearer", "struct AppState",
        ],
        "host/modebid/src/auth.rs": ["missing_token", "invalid_token", "Bearer ", "require_bearer", "PairingManager"],
        "host/modebid/src/apps.rs": ["DesktopApp", "parse_desktop_entry", "NoDisplay", "Terminal", "/usr/share/applications"],
        "host/modebid/src/pairing.rs": ["PairingManager", "CREATE_PAIRING_CODE", "verify_token", "expires_in_seconds"],
        "host/modebid/src/launch.rs": ["LaunchService", "GtkLaunchBackend", "gtk-launch"],
        "host/modebid/src/files.rs": ["FileService", "DirectoryListing", "TextFile"],
        "host/modebid/src/terminal.rs": ["TerminalManager", "TerminalSession"],
        "host/modebid/src/session.rs": ["enum SessionControlSupport", "Unsupported", "fn detect", "fn status", "fn reason"],
        "host/modebid/tests/pairing.rs": ["expired_pairing_code_is_rejected", "pairing_code_is_single_use_and_token_authenticates"],
        "host/modebid/tests/launch.rs": ["launches_only_an_exact_discovered_desktop_id", "rejects_unsafe_and_non_launchable_discovered_entries"],
        "host/modebid/tests/files.rs": ["rejects_traversal_hidden_paths_and_symlink_escape", "lists_visible_entries_and_reads_bounded_text"],
        "host/modebid/tests/terminal.rs": ["terminal_manager_enforces_one_attachment_and_releases_cleanly", "websocket_runs_commands_and_releases_session_after_exit"],
        "host/modebid/tests/session.rs": ["terminate_session_reports_unsupported_with_a_reason", "terminate_session_requires_authentication", "capabilities_reports_session_control_as_unsupported"],
        "host/modebi-cli/Cargo.toml": ["name = \"modebi-cli\"", "name = \"modebi\""],
        "host/modebi-cli/src/main.rs": ["modebi pair", "CREATE_PAIRING_CODE", "host_url="],
        "host/packaging/debian/control": ["Package: modebi-host", "Architecture:", "Description:"],
        "host/packaging/debian/postinst": ["systemctl --global enable modebid.service", "modebi pair"],
        "host/packaging/debian/modebid.service": ["ExecStart=/usr/bin/modebid", "WantedBy=graphical-session.target"],
        "scripts/ubuntu/setup-test-host.sh": ["cargo build --release", "dpkg-deb", "apt-get install", "/v1/health"],
        "shared/api/modebi-openapi.yaml": [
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


def check_no_generated_xcodeproj() -> None:
    generated = list((ROOT / "apps/ios").glob("*.xcodeproj"))
    require(not generated, "generated .xcodeproj should not be checked in yet")


def main() -> int:
    check_docs()
    check_host_companion_scaffold()
    parse_project_yml(ROOT / "apps/ios/project.yml")
    info = parse_plist(ROOT / "apps/ios/Modebi/Info.plist", ["CFBundleDisplayName", "CFBundleIdentifier", "UILaunchScreen"])
    require(info.get("CFBundleDisplayName") == "GNOMAD", "Info.plist display name must be GNOMAD")
    privacy = parse_plist(ROOT / "apps/ios/Modebi/PrivacyInfo.xcprivacy", ["NSPrivacyCollectedDataTypes", "NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyAccessedAPITypes"])
    require(privacy.get("NSPrivacyTracking") is False, "PrivacyInfo must declare no tracking")
    parse_asset_jsons(ROOT / "apps/ios/Modebi/Assets.xcassets")
    check_swift_seams()
    check_no_generated_xcodeproj()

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
