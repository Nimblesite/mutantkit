//! `MutantKit` contract types, mutant identity, and wire codecs (`[MODEL-SOURCE]`).
//!
//! All data types crossing role boundaries live in [`generated`], produced from
//! `docs/models/mutation.td`. Nothing in this crate names a programming language
//! or a test tool.

/// Types and tdbin codecs generated from `docs/models/mutation.td` (`[MODEL-SOURCE]`).
pub mod generated;
pub mod mutant_id;
pub mod plugin;
pub mod protocol;
pub mod suppress;

pub use generated::*;
pub use mutant_id::{MutantIdInput, collapse_whitespace, mutant_id};
pub use protocol::{
    ProtocolError, check_model_version, decode_json_line, decode_tdbin,
    encode_json_line, encode_tdbin, validate_generator_reply, validate_runner_reply,
};
