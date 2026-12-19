//! Generic data-driven tree-sitter mutation generator plugin (`[GENERATOR-TREESITTER]`).
//!
//! Loads language operator packs from disk (`operators.toml` + `.scm` queries), applies arid,
//! suppression, and equivalence filters, and speaks `GeneratorRequest`/`GeneratorReply` over
//! JSON lines or length-prefixed tdbin frames (`[GENERATOR-CONTRACT]`, `[PROTOCOL-FRAMING]`).

pub mod generate;
pub mod pack;
pub mod protocol_io;
pub mod suppress;

pub use generate::GeneratorEngine;
pub use pack::{LoadedPack, PackError, load_pack};
pub use protocol_io::{WireProtocol, serve_stream};
