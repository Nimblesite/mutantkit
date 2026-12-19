//! Inline comment suppression parsing and matching re-exported from `mutantkit-model`
//! (`[FILTER-SUPPRESS]`).

pub use mutantkit_model::suppress::{
    Directive, ensure_all_matched, match_suppression, parse_suppressions,
};
