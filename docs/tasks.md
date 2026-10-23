# Session rules and lessons

A living list of rules learned while working in this repo. Read it at the start of each session and add to it at the end.

## Windows host work (`host/gnomad-desktop-spike`, later `modebid` on Windows)

- `rcgen` can't generate RSA keys with its default `ring` backend. Use `default-features = false, features = ["aws_lc_rs", "pem"]`. rustls already pulls in aws-lc-rs, so this costs nothing extra.
- `windows` crate 0.62: `IDXGIOutput::GetDesc` only exists with the `Win32_Graphics_Gdi` feature enabled, because `DXGI_OUTPUT_DESC` holds an `HMONITOR`. If a method seems to be missing, look for a missing feature first.
- DXGI `B8G8R8A8` maps to IronRDP `PixelFormat::BgrX32` (memory order B, G, R, then ignored alpha).
- To test an RDP server headlessly, copy the `ironrdp` crate's `examples/screenshot.rs` package from the cargo registry into the scratchpad. Remove the `opus2` dev-dependency (it won't build on Windows without libopus) and `examples/server.rs`. Add a time cap to its read loop, because a live desktop never goes idle long enough for the 3 s read timeout to end it.
- A spike crate nested under `host/` needs its own empty `[workspace]` table; otherwise cargo tries to attach it to `host/Cargo.toml`.
- The phone's Direct Touch mode needs the MS-RDPEI touch channel on the host. Any RDP server without it (such as the IronRDP spike) gets the app's mouse fallback, where a one-finger drag selects text. When touch input misbehaves on a new host, check RDPEI before suspecting the coordinate mapping.
- `ironrdp-server` 0.13 has no hook for custom DVCs; the spike vendors a patched copy (`vendor/GNOMAD-PATCH.md`). To exercise a custom DVC end to end, attach `DrdynvcClient::new().with_dynamic_channel(..)` to the scratch screenshot client's `ClientConnector` (build with the `dvc,core` features).
- Windows `InjectTouchInput` must list every contact that's still down in every call, may list each pointer id only once, and refuses DOWN on an id that's already down. RDPEI frames only carry the contacts that changed, so keep a full contact table and expand each frame (see `touch.rs`).
- For local touch tests on Bud's live desktop, inject a cancelled gesture (down, move, then up with the canceled flag) so nothing gets clicked.
- In Windows PowerShell 5.1, a `git commit -m` message containing double quotes is split into extra arguments (git then reports "pathspec did not match"). Write the message to a scratchpad file and use `git commit -F <file>`.
- User-facing names are always "gnomad", never "modebi" (Bud, 2026-10-23). Internal renames follow `docs/2026-10-23-modebi-scrub-plan.md` only once Bud decides.
- Give Bud each shell command in its own code block on a single line. Commands pasted back to back run together (`-Action AllowNew-NetFirewallRule`).
- Creating firewall rules needs admin rights and changes security settings, so it's Bud's step. Give the exact command; don't run it.
