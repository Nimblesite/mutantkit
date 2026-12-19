//! Stable mutant identity computation (`[MODEL-MUTANT-ID]`).

use std::fmt::Write as _;

use sha2::{Digest, Sha256};

/// Inputs that uniquely and stably identify one first-order mutant (`[MODEL-MUTANT-ID]`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MutantIdInput<'a> {
    /// Project-relative path using `/` separators.
    pub file: &'a str,
    /// Stable namespaced operator identifier.
    pub operator_id: &'a str,
    /// Exact source bytes replaced.
    pub original: &'a str,
    /// Replacement source bytes.
    pub replacement: &'a str,
    /// Source text of the enclosing declaration before whitespace collapse.
    pub enclosing_declaration: &'a str,
    /// 0-based index of this occurrence within the enclosing declaration.
    pub occurrence: usize,
}

/// Collapse runs of ASCII whitespace to a single space and trim ends.
#[must_use]
pub fn collapse_whitespace(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut in_space = false;
    for ch in text.chars() {
        if matches!(ch, ' ' | '\t' | '\n' | '\r') {
            in_space = !out.is_empty();
            continue;
        }
        if in_space {
            out.push(' ');
            in_space = false;
        }
        out.push(ch);
    }
    out
}

fn append_field(buf: &mut Vec<u8>, value: &[u8]) {
    let header = format!("{}:", value.len());
    buf.extend_from_slice(header.as_bytes());
    buf.extend_from_slice(value);
    buf.push(b'\n');
}

/// Compute the 16-hex-character mutant id from its canonical preimage (`[MODEL-MUTANT-ID]`).
#[must_use]
pub fn mutant_id(input: &MutantIdInput<'_>) -> String {
    let collapsed = collapse_whitespace(input.enclosing_declaration);
    let occurrence = input.occurrence.to_string();
    let mut preimage = Vec::new();
    append_field(&mut preimage, input.file.as_bytes());
    append_field(&mut preimage, input.operator_id.as_bytes());
    append_field(&mut preimage, input.original.as_bytes());
    append_field(&mut preimage, input.replacement.as_bytes());
    append_field(&mut preimage, collapsed.as_bytes());
    append_field(&mut preimage, occurrence.as_bytes());
    let digest = Sha256::digest(&preimage);
    let mut hex = String::with_capacity(16);
    for byte in &digest[..8] {
        let _ = write!(hex, "{byte:02x}");
    }
    hex
}
