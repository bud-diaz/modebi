# GNOMAD Desktop (personal build)

A Tauri (Rust + web UI) companion client for Windows and Linux desktops, talking to the
same `gnomadd` companion API the iPhone app uses. See `docs/GNOMADesktop.md` for the
full design and phasing.

This is a **personal build**, not a distributed/signed release: no auto-update, no app
store, no installer-signing pipeline. Build it yourself.

## Build

```sh
cd apps/desktop/ui && npm install
cd apps/desktop/src-tauri
cargo tauri dev     # dev build, hot reload
cargo tauri build   # release build -> target/release/bundle/{deb,msi,appimage}/...
```

### Linux system dependencies

Tauri 2's webview needs these `-dev` packages (Ubuntu/Debian):

```sh
sudo apt install libwebkit2gtk-4.1-dev libgtk-3-dev libsoup-3.0-dev \
  libayatana-appindicator3-dev librsvg2-dev
```

Without them, `cargo build` fails at the `tauri`/`wry` link step. The pure business-logic
crate (API client, profile/secret stores) builds and tests fine without these -- see below.

### Running just the core logic (no windowing)

`tauri` is gated behind the `app` Cargo feature (on by default). To build/test the API
client and stores without pulling in Tauri/webkit2gtk at all:

```sh
cd apps/desktop/src-tauri
cargo test --no-default-features
```

## Layout

```
apps/desktop/
  src-tauri/   Rust: Tauri 2 app, API client (api.rs), profile/secret stores (store.rs),
               pairing business logic (coordinator.rs), terminal (terminal.rs, Phase B),
               embedded RDP (rdp/, Phase C)
  ui/          Vite + TypeScript, no framework; xterm.js for the terminal (Phase B)
```

Own Cargo workspace (`[workspace]` in `src-tauri/Cargo.toml`), **not** a member of
`host/Cargo.toml` -- it can never break the Linux host build, same as
`host/gnomad-desktop-spike/` is excluded.

## Icons

`icons/icon.png` is a placeholder copy of `assets/gnomad/app-icon-1024.png`. Run
`cargo tauri icon assets/gnomad/app-icon-1024.png` on a machine with the Tauri CLI
installed to generate the full per-platform icon set before shipping a real build.
