# Vendored `ironrdp-server` 0.13.0 (patched)

This is an unmodified copy of `ironrdp-server` 0.13.0 from crates.io (MIT OR Apache-2.0; the licence files are included), with one addition. The spike uses it through `[patch.crates-io]`.

**Why:** the stock crate hard-codes its dynamic virtual channels (AInput, DisplayControl, Echo, and EGFX behind a feature) in `RdpServer::attach_channels`, with no way for an embedder to add another. GNOMAD needs to serve the MS-RDPEI touch channel (`Microsoft::Windows::RDS::Input`).

**The patch:** every change in `src/server.rs` is marked `GNOMAD patch`.
- A public `DvcChannelFactory` trait with `fn build(&self) -> Box<dyn DvcProcessor>`, called once per connection.
- `RdpServer::add_dvc_factory(Arc<dyn DvcChannelFactory>)`.
- A private `BoxedDvc` wrapper, so a boxed processor fits `DrdynvcServer::with_dynamic_channel`.
- `lib.rs` re-exports `DvcChannelFactory`.

**Before shipping:** offer this upstream to Devolutions/IronRDP, either as a builder method or as this hook, and drop the vendored copy once a release has it.
