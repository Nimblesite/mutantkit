//! Generic AST walker, splice parser verification, filtering, and deterministic emission
//! (`[GENERATOR-CONTRACT]`, `[GENERATOR-CAPS]`, `[SAFETY-INPUT]`, `[MODEL-MUTANT-ID]`).

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fmt::Write as _;
use std::fs;
use std::path::{Component, Path, PathBuf};

use mutantkit_model::{
    GenerateJob, Generation, GeneratorInfo, GeneratorReply, MODEL_VERSION, Mutant, MutantIdInput,
    SkipReason, Skipped, SourceFile, Span, Twin, collapse_whitespace, mutant_id,
};
use sha2::{Digest, Sha256};
use streaming_iterator::StreamingIterator;
use tree_sitter::{Parser, Query, QueryCursor, Tree};

use crate::pack::{CompiledOperator, CompiledRule, LoadedPack};
use crate::suppress::{ensure_all_matched, match_suppression, parse_suppressions};

const GENERATOR_NAME: &str = "mutantkit-treesitter";
const GENERATOR_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Generic tree-sitter mutation generator backed by one or more loaded packs.
pub struct GeneratorEngine {
    packs: Vec<LoadedPack>,
}

struct RangeRule {
    start: usize,
    end: usize,
    name: String,
}

struct FileRanges {
    enclosing: Vec<(usize, usize)>,
    arid: Vec<RangeRule>,
    equiv: Vec<RangeRule>,
}

struct RawCandidate {
    start: usize,
    end: usize,
    original: String,
    replacement: String,
    operator_id: String,
    category: mutantkit_model::OperatorClass,
    description: String,
}

impl GeneratorEngine {
    /// Construct a generator from loaded language packs.
    #[must_use]
    pub fn new(packs: Vec<LoadedPack>) -> Self {
        Self { packs }
    }

    /// Build the `DescribeGenerator` capability payload (`[GENERATOR-CAPS]`).
    #[must_use]
    pub fn describe(&self) -> GeneratorInfo {
        let mut languages = Vec::new();
        let mut suffixes = Vec::new();
        let mut operators = Vec::new();
        for pack in &self.packs {
            languages.push(pack.language.clone());
            suffixes.extend(pack.suffixes.iter().cloned());
            operators.extend(pack.operators.iter().map(|op| op.meta.clone()));
        }
        GeneratorInfo {
            name: GENERATOR_NAME.to_owned(),
            version: GENERATOR_VERSION.to_owned(),
            model_version: MODEL_VERSION,
            languages,
            suffixes,
            operators,
            schemata: false,
        }
    }

    /// Generate active and skipped mutants for every file in `job` (`[GENERATOR-CONTRACT]`).
    #[must_use]
    pub fn generate(&self, job: &GenerateJob) -> GeneratorReply {
        match self.generate_checked(job) {
            Ok(generation) => GeneratorReply::Generated(generation),
            Err(reason) => GeneratorReply::GeneratorRefused(reason),
        }
    }

    fn generate_checked(&self, job: &GenerateJob) -> Result<Generation, String> {
        let root = fs::canonicalize(&job.root)
            .map_err(|err| format!("invalid project root '{}': {err}", job.root))?;
        let enabled: HashSet<&str> = job.operator_ids.iter().map(String::as_str).collect();
        let mut mutants = Vec::new();
        let mut skipped = Vec::new();
        for source_file in &job.files {
            self.process_file(&root, source_file, &enabled, &mut mutants, &mut skipped)?;
        }
        mutants.sort_by(mutant_sort_key);
        skipped.sort_by(|a, b| mutant_sort_key(&a.mutant, &b.mutant));
        Ok(Generation { mutants, skipped })
    }

    fn pack_for_file(&self, file: &SourceFile) -> Result<&LoadedPack, String> {
        self.packs
            .iter()
            .find(|p| p.language == file.language || p.suffixes.iter().any(|s| file.path.ends_with(s)))
            .ok_or_else(|| format!("no loaded pack claims '{}' ({})", file.path, file.language))
    }

    fn process_file(
        &self,
        root: &Path,
        file: &SourceFile,
        enabled: &HashSet<&str>,
        mutants: &mut Vec<Mutant>,
        skipped: &mut Vec<Skipped>,
    ) -> Result<(), String> {
        let pack = self.pack_for_file(file)?;
        let source = read_verified_source(root, file)?;
        let tree = parse_source(&pack.grammar, &source)?;
        if tree.root_node().has_error() {
            return Err(format!("syntax error in '{}'", file.path));
        }
        let is_comment = |byte: usize| is_extra_at(&tree, byte);
        let mut directives = parse_suppressions(&source, &pack.comment_prefix, is_comment)?;
        let ranges = FileRanges {
            enclosing: collect_enclosing(&pack.enclosing_query, &tree, &source),
            arid: collect_rule_ranges(&pack.arid_rules, &tree, &source),
            equiv: collect_rule_ranges(&pack.equiv_rules, &tree, &source),
        };
        let candidates = collect_candidates(pack, &tree, &source, enabled);
        emit_file_mutants(&file.path, &source, &ranges, &mut directives, candidates, mutants, skipped);
        ensure_all_matched(&file.path, &directives)
    }
}

fn mutant_sort_key(a: &Mutant, b: &Mutant) -> std::cmp::Ordering {
    (
        &a.file,
        a.span.start_byte,
        a.span.end_byte,
        &a.operator_id,
        &a.replacement,
    )
        .cmp(&(
            &b.file,
            b.span.start_byte,
            b.span.end_byte,
            &b.operator_id,
            &b.replacement,
        ))
}

pub(crate) fn safe_join(root: &Path, rel: &str) -> Result<PathBuf, String> {
    let rel_path = Path::new(rel);
    if rel_path.is_absolute()
        || rel_path
            .components()
            .any(|c| matches!(c, Component::ParentDir | Component::RootDir | Component::Prefix(_)))
    {
        return Err(format!("path '{rel}' escapes project root"));
    }
    let joined = root.join(rel_path);
    let canonical =
        fs::canonicalize(&joined).map_err(|err| format!("cannot open '{rel}': {err}"))?;
    if !canonical.starts_with(root) {
        return Err(format!("path '{rel}' escapes project root via symlink"));
    }
    Ok(canonical)
}

fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        let _ = write!(out, "{b:02x}");
    }
    out
}

fn read_verified_source(root: &Path, file: &SourceFile) -> Result<String, String> {
    let path = safe_join(root, &file.path)?;
    let bytes = fs::read(&path).map_err(|err| format!("cannot read '{}': {err}", file.path))?;
    let actual_hash = sha256_hex(&bytes);
    if actual_hash != file.content_hash {
        return Err(format!(
            "content hash mismatch for '{}': expected {}, got {actual_hash}",
            file.path, file.content_hash
        ));
    }
    String::from_utf8(bytes).map_err(|err| format!("'{}' is not valid UTF-8: {err}", file.path))
}

fn parse_source(grammar: &tree_sitter::Language, source: &str) -> Result<Tree, String> {
    let mut parser = Parser::new();
    parser
        .set_language(grammar)
        .map_err(|err| format!("failed to configure parser: {err}"))?;
    parser
        .parse(source, None)
        .ok_or_else(|| "tree-sitter failed to parse source".to_owned())
}

fn is_extra_at(tree: &Tree, byte: usize) -> bool {
    let mut cur = tree.root_node().descendant_for_byte_range(byte, byte + 1);
    while let Some(node) = cur {
        if node.is_extra() {
            return true;
        }
        cur = node.parent();
    }
    false
}

fn parses_cleanly(grammar: &tree_sitter::Language, source: &str) -> bool {
    parse_source(grammar, source).is_ok_and(|tree| !tree.root_node().has_error())
}

fn for_each_match(
    query: &Query,
    tree: &Tree,
    source: &str,
    mut on_match: impl FnMut(&[tree_sitter::QueryCapture<'_>]),
) {
    let mut cursor = QueryCursor::new();
    let mut matches = cursor.matches(query, tree.root_node(), source.as_bytes());
    while let Some(m) = matches.next() {
        on_match(m.captures());
    }
}

fn collect_enclosing(query: &Query, tree: &Tree, source: &str) -> Vec<(usize, usize)> {
    let mut ranges = Vec::new();
    for_each_match(query, tree, source, |caps| {
        ranges.extend(caps.iter().map(|c| (c.node.start_byte(), c.node.end_byte())));
    });
    ranges
}

fn collect_rule_ranges(rules: &[CompiledRule], tree: &Tree, source: &str) -> Vec<RangeRule> {
    let mut out = Vec::new();
    for rule in rules {
        for_each_match(&rule.query, tree, source, |caps| {
            if let Some(outer) = caps
                .iter()
                .max_by_key(|c| c.node.end_byte().saturating_sub(c.node.start_byte()))
            {
                out.push(RangeRule {
                    start: outer.node.start_byte(),
                    end: outer.node.end_byte(),
                    name: rule.name.clone(),
                });
            }
        });
    }
    out
}

fn render_template(tmpl: &str, captures: &BTreeMap<&str, &str>) -> String {
    let mut out = String::with_capacity(tmpl.len());
    let mut rest = tmpl;
    while let Some(open) = rest.find('{') {
        out.push_str(&rest[..open]);
        let after = &rest[open + 1..];
        if let Some(close) = after.find('}')
            && let Some(val) = captures.get(&after[..close])
        {
            out.push_str(val);
            rest = &after[close + 1..];
            continue;
        }
        out.push('{');
        rest = after;
    }
    out.push_str(rest);
    out
}

fn expand_replacements(
    op: &CompiledOperator,
    original: &str,
    captures: &BTreeMap<&str, &str>,
) -> Vec<String> {
    let mut out = Vec::new();
    if let Some(mapped) = op.replacements.get(original) {
        out.extend(mapped.iter().cloned());
    }
    for fixed in &op.replace_with {
        if fixed != original {
            out.push(fixed.clone());
        }
    }
    if let Some(tmpl) = &op.template {
        let rendered = render_template(tmpl, captures);
        if rendered != original {
            out.push(rendered);
        }
    }
    out
}

fn collect_candidates(
    pack: &LoadedPack,
    tree: &Tree,
    source: &str,
    enabled: &HashSet<&str>,
) -> Vec<RawCandidate> {
    let mut out = Vec::new();
    let mut seen_edits = HashSet::new();
    for op in &pack.operators {
        let allowed = if enabled.is_empty() {
            op.meta.in_default_set
        } else {
            enabled.contains(op.meta.id.as_str())
        };
        if !allowed {
            continue;
        }
        collect_operator_candidates(pack, op, tree, source, &mut seen_edits, &mut out);
    }
    out
}

fn is_word_char(ch: char) -> bool {
    ch.is_alphanumeric() || ch == '_' || ch == '$'
}

fn separate_token_boundaries(source: &str, start: usize, end: usize, raw: String) -> String {
    let need_left = source[..start].chars().next_back().is_some_and(is_word_char)
        && raw.chars().next().is_some_and(is_word_char);
    let need_right = raw.chars().next_back().is_some_and(is_word_char)
        && source[end..].chars().next().is_some_and(is_word_char);
    match (need_left, need_right) {
        (true, true) => format!(" {raw} "),
        (true, false) => format!(" {raw}"),
        (false, true) => format!("{raw} "),
        (false, false) => raw,
    }
}

fn collect_operator_candidates(
    pack: &LoadedPack,
    op: &CompiledOperator,
    tree: &Tree,
    source: &str,
    seen_edits: &mut HashSet<(usize, usize, String)>,
    out: &mut Vec<RawCandidate>,
) {
    let capture_names = op.query.capture_names();
    for_each_match(&op.query, tree, source, |caps| {
        let Some(target) = caps.iter().find(|c| c.index == op.capture_index) else {
            return;
        };
        let start = target.node.start_byte();
        let end = target.node.end_byte();
        let Some(original) = source.get(start..end) else {
            return;
        };
        let mut cap_map = BTreeMap::new();
        for cap in caps {
            if let Some(name) = capture_names.get(cap.index as usize)
                && let Some(text) = source.get(cap.node.start_byte()..cap.node.end_byte())
            {
                cap_map.insert(*name, text);
            }
        }
        for raw_replacement in expand_replacements(op, original, &cap_map) {
            let replacement = separate_token_boundaries(source, start, end, raw_replacement);
            if !seen_edits.insert((start, end, replacement.clone())) {
                continue;
            }
            let mutated = format!("{}{replacement}{}", &source[..start], &source[end..]);
            if !parses_cleanly(&pack.grammar, &mutated) {
                continue;
            }
            out.push(RawCandidate {
                start,
                end,
                original: original.to_owned(),
                replacement: replacement.clone(),
                operator_id: op.meta.id.clone(),
                category: op.meta.category.clone(),
                description: format!("`{original}` becomes `{replacement}`"),
            });
        }
    });
}

fn byte_to_line_col(source: &str, byte_offset: usize) -> (i64, i64) {
    let prefix = source.get(..byte_offset).unwrap_or("");
    let line = prefix.bytes().filter(|&b| b == b'\n').count() + 1;
    let line_start = prefix.rfind('\n').map_or(0, |i| i + 1);
    let col = prefix[line_start..].chars().count() + 1;
    (
        i64::try_from(line).unwrap_or(i64::MAX),
        i64::try_from(col).unwrap_or(i64::MAX),
    )
}

fn enclosing_text<'a>(source: &'a str, ranges: &[(usize, usize)], start: usize, end: usize) -> &'a str {
    ranges
        .iter()
        .filter(|&&(s, e)| s <= start && end <= e)
        .min_by_key(|&&(s, e)| e.saturating_sub(s))
        .and_then(|&(s, e)| source.get(s..e))
        .unwrap_or(source)
}

fn find_covering_rule(rules: &[RangeRule], start: usize, end: usize) -> Option<&str> {
    rules
        .iter()
        .find(|r| r.start <= start && end <= r.end)
        .map(|r| r.name.as_str())
}

fn emit_file_mutants(
    file_path: &str,
    source: &str,
    ranges: &FileRanges,
    directives: &mut [crate::suppress::Directive],
    mut candidates: Vec<RawCandidate>,
    mutants: &mut Vec<Mutant>,
    skipped: &mut Vec<Skipped>,
) {
    candidates.sort_by(|a, b| (a.start, a.end, &a.operator_id, &a.replacement).cmp(&(b.start, b.end, &b.operator_id, &b.replacement)));
    let mut occ_counts: HashMap<(String, String, String, String), usize> = HashMap::new();
    for cand in candidates {
        let (start_line, start_col) = byte_to_line_col(source, cand.start);
        let (end_line, end_col) = byte_to_line_col(source, cand.end);
        let decl = enclosing_text(source, &ranges.enclosing, cand.start, cand.end);
        let collapsed_decl = collapse_whitespace(decl);
        let occ_key = (
            cand.operator_id.clone(),
            cand.original.clone(),
            cand.replacement.clone(),
            collapsed_decl,
        );
        let occurrence = *occ_counts.entry(occ_key).and_modify(|n| *n += 1).or_insert(0);
        let id = mutant_id(&MutantIdInput {
            file: file_path,
            operator_id: &cand.operator_id,
            original: &cand.original,
            replacement: &cand.replacement,
            enclosing_declaration: decl,
            occurrence,
        });
        let mutant = Mutant {
            id,
            file: file_path.to_owned(),
            span: Span {
                start_byte: i64::try_from(cand.start).unwrap_or(i64::MAX),
                end_byte: i64::try_from(cand.end).unwrap_or(i64::MAX),
                start_line,
                start_column: start_col,
                end_line,
                end_column: end_col,
            },
            original: cand.original,
            replacement: cand.replacement,
            operator_id: cand.operator_id.clone(),
            generator: GENERATOR_NAME.to_owned(),
            description: cand.description,
            confidence: None,
        };
        let start_line_usize = usize::try_from(start_line).unwrap_or(0);
        let end_line_usize = usize::try_from(end_line).unwrap_or(0);
        if let Some(suppression) = match_suppression(
            directives,
            start_line_usize,
            end_line_usize,
            &cand.operator_id,
            &cand.category,
        ) {
            skipped.push(Skipped { mutant, reason: SkipReason::Suppressed(suppression) });
        } else if let Some(rule) = find_covering_rule(&ranges.arid, cand.start, cand.end) {
            skipped.push(Skipped { mutant, reason: SkipReason::Arid(rule.to_owned()) });
        } else if find_covering_rule(&ranges.equiv, cand.start, cand.end).is_some() {
            skipped.push(Skipped { mutant, reason: SkipReason::Equivalent(Twin { mutant_id: None }) });
        } else {
            mutants.push(mutant);
        }
    }
}
