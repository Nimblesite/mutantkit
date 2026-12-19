//! Pack manifest (`operators.toml`) and tree-sitter query loading (`[GENERATOR-TREESITTER]`,
//! `[FILTER-ARID]`, `[FILTER-EQUIV-RULES]`).

use std::collections::{BTreeMap, HashSet};
use std::fmt;
use std::fs;
use std::path::Path;

use mutantkit_model::plugin::safe_join;
use mutantkit_model::{Operator, OperatorClass};
use serde::Deserialize;
use tree_sitter::{Language, Query};

/// Error returned when a pack directory or its queries are invalid.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PackError(pub String);

impl fmt::Display for PackError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for PackError {}

#[derive(Debug, Deserialize)]
struct RawPackFile {
    pack: RawPackMeta,
    #[serde(default)]
    arid: Vec<RawNamedQuery>,
    #[serde(default)]
    equivalent: Vec<RawNamedQuery>,
    #[serde(default)]
    operator: Vec<RawOperator>,
}

#[derive(Debug, Deserialize)]
struct RawPackMeta {
    language: String,
    grammar: String,
    suffixes: Vec<String>,
    comment_prefix: String,
    enclosing_query: String,
}

#[derive(Debug, Deserialize)]
struct RawNamedQuery {
    name: String,
    query: String,
}

#[derive(Debug, Deserialize)]
struct RawOperator {
    id: String,
    category: OperatorClass,
    report_name: String,
    summary: String,
    #[serde(default)]
    in_default_set: bool,
    query: String,
    capture: String,
    #[serde(default)]
    replacements: BTreeMap<String, Vec<String>>,
    #[serde(default)]
    replace_with: Vec<String>,
    #[serde(default)]
    template: Option<String>,
    #[serde(default)]
    exclude_query: Option<String>,
    #[serde(default)]
    include_query: Option<String>,
}

/// Compiled named query for arid or equivalence rules.
pub struct CompiledRule {
    /// Stable rule name reported in `SkipReason`.
    pub name: String,
    /// Compiled tree-sitter query.
    pub query: Query,
}

/// Compiled operator definition ready to match AST nodes.
pub struct CompiledOperator {
    /// Model metadata reported in `GeneratorInfo`.
    pub meta: Operator,
    /// Compiled tree-sitter query.
    pub query: Query,
    /// Capture index for the node to replace.
    pub capture_index: u32,
    /// Lookup table from original token text to replacement strings.
    pub replacements: BTreeMap<String, Vec<String>>,
    /// Unconditional replacements applied to any matched node text.
    pub replace_with: Vec<String>,
    /// Optional template interpolating `{capture_name}` placeholders.
    pub template: Option<String>,
    /// Optional query matching AST spans that exclude a candidate when enclosing or contained by it.
    pub exclude_query: Option<Query>,
    /// Optional query matching AST spans that must appear within a candidate's target node.
    pub include_query: Option<Query>,
}

/// One loaded language operator pack.
pub struct LoadedPack {
    /// Declared language name (e.g. from `operators.toml`).
    pub language: String,
    /// Claimed file suffixes, including leading dot.
    pub suffixes: Vec<String>,
    /// Line-comment prefix for suppression directives.
    pub comment_prefix: String,
    /// Linked tree-sitter grammar.
    pub grammar: Language,
    /// Query identifying enclosing declarations for `[MODEL-MUTANT-ID]`.
    pub enclosing_query: Query,
    /// Arid code rules (`[FILTER-ARID]`).
    pub arid_rules: Vec<CompiledRule>,
    /// Sound syntactic equivalence rules (`[FILTER-EQUIV-RULES]`).
    pub equiv_rules: Vec<CompiledRule>,
    /// Compiled mutation operators.
    pub operators: Vec<CompiledOperator>,
}

fn grammar_by_name(name: &str) -> Result<Language, PackError> {
    match name {
        "dart" => Ok(tree_sitter_dart::LANGUAGE.into()),
        "python" => Ok(tree_sitter_python::LANGUAGE.into()),
        other => Err(PackError(format!("unknown tree-sitter grammar '{other}'"))),
    }
}

fn read_regular_text(path: &Path, label: &str) -> Result<String, PackError> {
    fs::symlink_metadata(path)
        .ok()
        .filter(fs::Metadata::is_file)
        .and_then(|_| fs::read_to_string(path).ok())
        .ok_or_else(|| PackError(format!("cannot read {label}: not a readable regular file")))
}

fn read_query(pack_root: &Path, rel: &str, grammar: &Language) -> Result<Query, PackError> {
    let full = safe_join(pack_root, rel).map_err(PackError)?;
    let source = read_regular_text(&full, &format!("query {}", full.display()))?;
    Query::new(grammar, &source)
        .map_err(|err| PackError(format!("invalid query {}: {err}", full.display())))
}

fn compile_rules(
    dir: &Path,
    raw: Vec<RawNamedQuery>,
    grammar: &Language,
) -> Result<Vec<CompiledRule>, PackError> {
    raw.into_iter()
        .map(|entry| {
            Ok(CompiledRule {
                name: entry.name,
                query: read_query(dir, &entry.query, grammar)?,
            })
        })
        .collect()
}

fn read_optional_query(
    dir: &Path,
    rel: Option<&str>,
    grammar: &Language,
) -> Result<Option<Query>, PackError> {
    rel.map(|p| read_query(dir, p, grammar)).transpose()
}

fn compile_operator(
    dir: &Path,
    raw: RawOperator,
    grammar: &Language,
) -> Result<CompiledOperator, PackError> {
    let query = read_query(dir, &raw.query, grammar)?;
    let capture_index = query.capture_index_for_name(&raw.capture).ok_or_else(|| {
        PackError(format!(
            "operator '{}' capture '@{}' missing from {}",
            raw.id, raw.capture, raw.query
        ))
    })?;
    let exclude_query = read_optional_query(dir, raw.exclude_query.as_deref(), grammar)?;
    let include_query = read_optional_query(dir, raw.include_query.as_deref(), grammar)?;
    Ok(CompiledOperator {
        meta: Operator {
            id: raw.id,
            category: raw.category,
            report_name: raw.report_name,
            summary: raw.summary,
            in_default_set: raw.in_default_set,
        },
        query,
        capture_index,
        replacements: raw.replacements,
        replace_with: raw.replace_with,
        template: raw.template,
        exclude_query,
        include_query,
    })
}

/// Load and validate a pack directory containing `operators.toml` and its `.scm` queries.
///
/// # Errors
/// Returns [`PackError`] if the manifest, grammar, or any query is missing or invalid.
pub fn load_pack(dir: &Path) -> Result<LoadedPack, PackError> {
    let pack_root = fs::canonicalize(dir)
        .map_err(|err| PackError(format!("cannot open pack dir {}: {err}", dir.display())))?;
    let manifest_path = safe_join(&pack_root, "operators.toml").map_err(PackError)?;
    let raw_text = read_regular_text(&manifest_path, &manifest_path.display().to_string())?;
    let raw: RawPackFile = toml::from_str(&raw_text)
        .map_err(|err| PackError(format!("invalid {}: {err}", manifest_path.display())))?;
    if raw.pack.suffixes.is_empty() || raw.pack.suffixes.iter().any(|s| !s.starts_with('.')) {
        return Err(PackError("pack.suffixes must be non-empty dot-prefixed extensions".to_owned()));
    }
    let grammar = grammar_by_name(&raw.pack.grammar)?;
    let enclosing_query = read_query(&pack_root, &raw.pack.enclosing_query, &grammar)?;
    let arid_rules = compile_rules(&pack_root, raw.arid, &grammar)?;
    let equiv_rules = compile_rules(&pack_root, raw.equivalent, &grammar)?;

    let mut seen_ids = HashSet::new();
    let mut operators = Vec::with_capacity(raw.operator.len());
    for entry in raw.operator {
        if !seen_ids.insert(entry.id.clone()) {
            return Err(PackError(format!("duplicate operator id '{}'", entry.id)));
        }
        operators.push(compile_operator(&pack_root, entry, &grammar)?);
    }

    Ok(LoadedPack {
        language: raw.pack.language,
        suffixes: raw.pack.suffixes,
        comment_prefix: raw.pack.comment_prefix,
        grammar,
        enclosing_query,
        arid_rules,
        equiv_rules,
        operators,
    })
}
