//! Protocol framing, version checking, and failure refusal (`[PROTOCOL-MESSAGES]`,
//! `[PROTOCOL-FRAMING]`, `[PROTOCOL-VERSION]`, `[PROTOCOL-FAILURE]`).

use std::fmt;

use serde::{Serialize, de::DeserializeOwned};
use tdbin::TdBin;

use crate::generated::{GeneratorReply, RunnerReply};

/// Current integer wire version of `docs/models/mutation.td` (`[PROTOCOL-VERSION]`).
pub const MODEL_VERSION: i64 = 1;

/// Named error returned when a peer disagrees on model version, sends malformed data,
/// or refuses a request (`[PROTOCOL-VERSION]`, `[PROTOCOL-FAILURE]`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtocolError {
    /// A peer reported a different `modelVersion` than [`MODEL_VERSION`].
    VersionMismatch {
        /// Peer name reported in its `Describe` reply.
        peer: String,
        /// Version expected by this side.
        expected: i64,
        /// Version advertised by the peer.
        actual: i64,
    },
    /// A JSON line could not be encoded or decoded.
    MalformedJson {
        /// Message type being decoded or encoded.
        context: &'static str,
        /// Underlying parser or serializer detail.
        detail: String,
    },
    /// A tdbin frame could not be encoded or decoded.
    MalformedTdbin {
        /// Message type being decoded or encoded.
        context: &'static str,
        /// Underlying codec detail.
        detail: String,
    },
    /// A plugin replied with an explicit refusal rather than a valid result.
    PeerRefused {
        /// Plugin role (`generator` or `runner`).
        role: &'static str,
        /// Reason text supplied by the plugin.
        reason: String,
    },
}

impl fmt::Display for ProtocolError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::VersionMismatch {
                peer,
                expected,
                actual,
            } => write!(
                f,
                "model version mismatch for {peer}: expected {expected}, got {actual}"
            ),
            Self::MalformedJson { context, detail } => {
                write!(f, "malformed JSON for {context}: {detail}")
            }
            Self::MalformedTdbin { context, detail } => {
                write!(f, "malformed tdbin frame for {context}: {detail}")
            }
            Self::PeerRefused { role, reason } => write!(f, "{role} refused request: {reason}"),
        }
    }
}

impl std::error::Error for ProtocolError {}

/// Verify that a peer's advertised `modelVersion` matches [`MODEL_VERSION`] (`[PROTOCOL-VERSION]`).
///
/// # Errors
/// Returns [`ProtocolError::VersionMismatch`] naming both versions when they differ.
pub fn check_model_version(peer: &str, actual: i64) -> Result<(), ProtocolError> {
    if actual == MODEL_VERSION {
        Ok(())
    } else {
        Err(ProtocolError::VersionMismatch {
            peer: peer.to_owned(),
            expected: MODEL_VERSION,
            actual,
        })
    }
}

fn malformed_json(context: &'static str, err: &serde_json::Error) -> ProtocolError {
    ProtocolError::MalformedJson {
        context,
        detail: err.to_string(),
    }
}

fn malformed_tdbin(context: &'static str, err: impl fmt::Display) -> ProtocolError {
    ProtocolError::MalformedTdbin {
        context,
        detail: err.to_string(),
    }
}

/// Serialize one message to a single-line JSON frame (`--protocol json`, `[PROTOCOL-FRAMING]`).
///
/// # Errors
/// Returns [`ProtocolError::MalformedJson`] if serialization fails.
pub fn encode_json_line<T: Serialize>(
    context: &'static str,
    value: &T,
) -> Result<String, ProtocolError> {
    serde_json::to_string(value).map_err(|err| malformed_json(context, &err))
}

/// Deserialize one message from a single-line JSON frame (`[PROTOCOL-FRAMING]`).
///
/// # Errors
/// Returns [`ProtocolError::MalformedJson`] on invalid JSON or schema mismatch.
pub fn decode_json_line<T: DeserializeOwned>(
    context: &'static str,
    line: &str,
) -> Result<T, ProtocolError> {
    serde_json::from_str(line).map_err(|err| malformed_json(context, &err))
}

/// Encode one message as a tdbin frame (`[PROTOCOL-FRAMING]`).
///
/// # Errors
/// Returns [`ProtocolError::MalformedTdbin`] when encoding fails.
pub fn encode_tdbin<T: TdBin>(context: &'static str, value: &T) -> Result<Vec<u8>, ProtocolError> {
    value
        .to_bytes()
        .map_err(|err| malformed_tdbin(context, err))
}

/// Decode one message from a tdbin frame (`[PROTOCOL-FRAMING]`).
///
/// # Errors
/// Returns [`ProtocolError::MalformedTdbin`] on truncated, corrupt, or invalid bytes.
pub fn decode_tdbin<T: TdBin>(context: &'static str, bytes: &[u8]) -> Result<T, ProtocolError> {
    T::from_bytes(bytes).map_err(|err| malformed_tdbin(context, err))
}

/// Validate a generator reply, refusing version mismatches and explicit refusals
/// (`[PROTOCOL-VERSION]`, `[PROTOCOL-FAILURE]`).
///
/// # Errors
/// Returns [`ProtocolError::VersionMismatch`] or [`ProtocolError::PeerRefused`].
pub fn validate_generator_reply(reply: &GeneratorReply) -> Result<(), ProtocolError> {
    match reply {
        GeneratorReply::GeneratorDescribed(info) => {
            check_model_version(&info.name, info.model_version)
        }
        GeneratorReply::GeneratorRefused(reason) => Err(ProtocolError::PeerRefused {
            role: "generator",
            reason: reason.clone(),
        }),
        GeneratorReply::Generated(_) | GeneratorReply::Woven(_) => Ok(()),
    }
}

/// Validate a runner reply, refusing version mismatches and explicit refusals
/// (`[PROTOCOL-VERSION]`, `[PROTOCOL-FAILURE]`).
///
/// # Errors
/// Returns [`ProtocolError::VersionMismatch`] or [`ProtocolError::PeerRefused`].
pub fn validate_runner_reply(reply: &RunnerReply) -> Result<(), ProtocolError> {
    match reply {
        RunnerReply::RunnerDescribed(info) => check_model_version(&info.name, info.model_version),
        RunnerReply::RunnerRefused(reason) => Err(ProtocolError::PeerRefused {
            role: "runner",
            reason: reason.clone(),
        }),
        RunnerReply::BaselineDone(_)
        | RunnerReply::BaselineRed(_)
        | RunnerReply::RunDone(_) => Ok(()),
    }
}
