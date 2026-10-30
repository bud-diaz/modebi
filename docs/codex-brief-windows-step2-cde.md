# Codex brief: Windows Step 2, parts C, D and E

Repo: modebi (GNOMAD). Base branch: `claude/gnomad-windows-support-7a0obw`. Create your own branch `codex/windows-step2-cde` from it. Don't push to `main` or open a PR unless Bud asks.

Read `HANDOFF-windows.md` (the "Step 2" table) and `docs/architecture.md` first. Goal: make `host/modebid` build and work on Windows behind `cfg` gates, without changing the HTTP API or router in `host/modebid/src/lib.rs` and without breaking Linux.

Your scope covers parts C, D and E below. Don't touch `pairing.rs`, the state and socket paths in `main.rs`, `modebi-cli`, or anything to do with the desktop server or RDP; Claude owns those (parts A, B and F).

## C. Apps

- `apps.rs`: Windows discovery of Start Menu `.lnk` files in `%ProgramData%` and `%APPDATA%\Microsoft\Windows\Start Menu\Programs`, plus Store apps via `shell:AppsFolder`. Keep the `DesktopApp` struct; `id` = AppUserModelID, validated by an allowlist like `is_safe_desktop_id`.
- `launch.rs`: a `ShellLaunchBackend` implementing the existing `LaunchBackend` trait that runs `explorer.exe shell:AppsFolder\<AUMID>`, only for IDs that came out of discovery.
- Tests: discovery via an injected source or fixtures; launch via a fake backend, as the existing tests do.

## D. Terminal and files

- `terminal.rs`: the same portable-pty (ConPTY) code. Shell = `pwsh.exe` if it's on `PATH`, else `powershell.exe`. Keep the host-control acknowledgement.
- `files.rs`: root at `%USERPROFILE%`. Skip entries with the hidden or system attribute. Re-check the traversal guards against `\`, drive letters, UNC paths and `\\?\` paths, and add tests for each.

## E. Linux-only gating and API

- `display.rs`, `geometry.rs`, `dock_placement.rs` and the dock-placement task in `main.rs`: `#[cfg(unix)]` only. On Windows, `capabilities` reports `displayMode: unsupported` with an honest reason (copy the `session.rs` pattern).
- `/v1/health`, `/v1/capabilities` and `shared/api/modebi-openapi.yaml`: add optional `platform: "linux" | "windows"` and `desktopServer: supported | unsupported`. Report `unsupported` for now; Claude wires it up later.

## Rules

- Windows-only dependencies go only under `[target.'cfg(windows)'.dependencies]` in `host/modebid/Cargo.toml`. Claude edits this file too, so keep your changes to your own lines.
- Existing tests that use Unix sockets or file permissions get `#[cfg(unix)]`.
- Must pass: `cargo test --workspace` in `host/` on Windows. You can't run the Linux tests here, so keep `cfg` gates tight and say in your report that Linux needs re-running on potna or in CI.
- Never claim support in `docs/host-compatibility-matrix.md` without a tested row.
- Finish with a short report: what changed in each file, the test results, and anything untested.
