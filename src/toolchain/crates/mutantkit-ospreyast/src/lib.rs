//! Osprey AST mutation generator program plugin (`[GENERATOR-OSPREY]`).
//!
//! Invokes the Osprey compiler with `--ast-json`, walks the emitted AST, verifies exact source
//! byte spans before emitting any mutant, and speaks `GeneratorRequest`/`GeneratorReply` over
//! JSON lines or length-prefixed tdbin frames (`[GENERATOR-CONTRACT]`, `[PROTOCOL-FRAMING]`).

pub mod ast;
pub mod generate;
pub mod operators;

pub use generate::{OspreyAstEngine, parse_flavor};
pub use mutantkit_model::plugin::{WireProtocol, serve_stream};
