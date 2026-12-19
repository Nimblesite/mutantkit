//! Generic AST walker, splice parser verification, filtering, and deterministic emission
//! (`[GENERATOR-CONTRACT]`, `[GENERATOR-CAPS]`, `[SAFETY-INPUT]`, `[MODEL-MUTANT-ID]`).

use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::path::Path;

use mutantkit_model::plugin::{
    CandidateEdit, GeneratorPlugin, emit_candidates, read_verified_source, run_generate_job,
};
use mutantkit_model::suppress::{ensure_all_matched, parse_suppressions};
use mutantkit_model::{
    GenerateJob, GeneratorInfo, GeneratorReply, MODEL_VERSION, Mutant, SkipReason, Skipped,
    SourceFile, Twin,
};
use streaming_iterator::StreamingIterator;
use tree_sitter::{Parser, Query, QueryCursor, Tree};

use crate::pack::{CompiledOperator, CompiledRule, LoadedPack};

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

impl GeneratorPlugin for GeneratorEngine {
    fn name(&self) -> &str {
        GENERATOR_NAME
    }

    fn describe(&self) -> GeneratorInfo {
        self.describe()
    }

    fn generate(&self, job: &GenerateJob) -> GeneratorReply {
        self.generate(job)
    }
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
        run_generate_job(job, |root, file, enabled, mutants, skipped| {
            self.process_file(root, file, enabled, mutants, skipped)
        })
    }

    fn pack_for_file(&self, file: &SourceFile) -> Result<&LoadedPack, String> {
        self.packs
            .iter()
            .find(|p| {
                p.language == file.language || p.suffixes.iter().any(|s| file.path.ends_with(s))
            })
            .ok_or_else(|| format!("no loaded pack claims '{}' ({})", file.path, file.language))
    }

    fn process_file(
        &self,
        root: &Path,
        file: &SourceFile,
        enabled: &BTreeSet<&str>,
        mutants: &mut Vec<Mutant>,
        skipped: &mut Vec<Skipped>,
    ) -> Result<(), String> {
        let pack = self.pack_for_file(file)?;
        let (_, source) = read_verified_source(root, file)?;
        let tree = parse_clean(&pack.grammar, &source)
            .ok_or_else(|| format!("syntax error in '{}'", file.path))?;
        let is_comment = |byte: usize| is_extra_at(&tree, byte);
        let mut directives = parse_suppressions(&source, &pack.comment_prefix, is_comment)?;
        let ranges = FileRanges {
            enclosing: collect_spans(&pack.enclosing_query, &tree, &source),
            arid: collect_rule_ranges(&pack.arid_rules, &tree, &source),
            equiv: collect_rule_ranges(&pack.equiv_rules, &tree, &source),
        };
        let candidates = collect_candidates(pack, &tree, &source, enabled);
        emit_candidates(
            &file.path,
            GENERATOR_NAME,
            &source,
            &ranges.enclosing,
            &mut directives,
            candidates,
            |start, end| classify_range_skip(&ranges, start, end),
            mutants,
            skipped,
        );
        ensure_all_matched(&file.path, &directives)
    }
}

fn parse_clean(grammar: &tree_sitter::Language, source: &str) -> Option<Tree> {
    let mut parser = Parser::new();
    parser.set_language(grammar).ok()?;
    parser.parse(source, None).filter(|t| !t.root_node().has_error())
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

fn collect_spans(query: &Query, tree: &Tree, source: &str) -> Vec<(usize, usize)> {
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
            out.extend(
                caps.iter()
                    .max_by_key(|c| c.node.end_byte().saturating_sub(c.node.start_byte()))
                    .map(|outer| RangeRule {
                        start: outer.node.start_byte(),
                        end: outer.node.end_byte(),
                        name: rule.name.clone(),
                    }),
            );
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
    enabled: &BTreeSet<&str>,
) -> Vec<CandidateEdit> {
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

fn separate_token_boundaries(source: &str, start: usize, end: usize, mut raw: String) -> String {
    if source.get(..start).unwrap_or("").chars().next_back().is_some_and(is_word_char)
        && raw.chars().next().is_some_and(is_word_char)
    {
        raw.insert(0, ' ');
    }
    if raw.chars().next_back().is_some_and(is_word_char)
        && source.get(end..).unwrap_or("").chars().next().is_some_and(is_word_char)
    {
        raw.push(' ');
    }
    raw
}

fn is_excluded(excluded: &[(usize, usize)], target: (usize, usize), outer: (usize, usize)) -> bool {
    excluded
        .iter()
        .any(|&(es, ee)| (es <= target.0 && target.1 <= ee) || (outer.0 <= es && ee <= outer.1))
}

fn collect_operator_candidates(
    pack: &LoadedPack,
    op: &CompiledOperator,
    tree: &Tree,
    source: &str,
    seen_edits: &mut HashSet<(usize, usize, String)>,
    out: &mut Vec<CandidateEdit>,
) {
    let capture_names = op.query.capture_names();
    let excluded = op
        .exclude_query
        .as_ref()
        .map_or_else(Vec::new, |q| collect_spans(q, tree, source));
    let included = op
        .include_query
        .as_ref()
        .map(|q| collect_spans(q, tree, source));
    for_each_match(&op.query, tree, source, |caps| {
        let outer = caps
            .iter()
            .map(|c| (c.node.start_byte(), c.node.end_byte()))
            .max_by_key(|&(s, e)| e.saturating_sub(s));
        for target in caps.iter().filter(|c| c.index == op.capture_index) {
            let (start, end) = (target.node.start_byte(), target.node.end_byte());
            let missing_include = included
                .as_ref()
                .is_some_and(|inc| !inc.iter().any(|&(is, ie)| start <= is && ie <= end));
            if is_excluded(&excluded, (start, end), outer.unwrap_or((start, end)))
                || missing_include
            {
                continue;
            }
            let original = source.get(start..end).unwrap_or("");
            let cap_map: BTreeMap<&str, &str> = caps
                .iter()
                .filter_map(|cap| {
                    let name = *capture_names.get(cap.index as usize)?;
                    Some((name, source.get(cap.node.start_byte()..cap.node.end_byte())?))
                })
                .collect();
            for raw_replacement in expand_replacements(op, original, &cap_map) {
                let replacement = separate_token_boundaries(source, start, end, raw_replacement);
                if !seen_edits.insert((start, end, replacement.clone())) {
                    continue;
                }
                let mutated = format!(
                    "{}{replacement}{}",
                    source.get(..start).unwrap_or(""),
                    source.get(end..).unwrap_or(""),
                );
                if parse_clean(&pack.grammar, &mutated).is_none() {
                    continue;
                }
                out.push(CandidateEdit {
                    start,
                    end,
                    original: original.to_owned(),
                    replacement: replacement.clone(),
                    operator_id: op.meta.id.clone(),
                    category: op.meta.category.clone(),
                    description: format!("`{original}` becomes `{replacement}`"),
                });
            }
        }
    });
}

fn find_covering_rule(rules: &[RangeRule], start: usize, end: usize) -> Option<&str> {
    rules
        .iter()
        .find(|r| r.start <= start && end <= r.end)
        .map(|r| r.name.as_str())
}

fn classify_range_skip(ranges: &FileRanges, start: usize, end: usize) -> Option<SkipReason> {
    if let Some(rule) = find_covering_rule(&ranges.arid, start, end) {
        Some(SkipReason::Arid(rule.to_owned()))
    } else if find_covering_rule(&ranges.equiv, start, end).is_some() {
        Some(SkipReason::Equivalent(Twin { mutant_id: None }))
    } else {
        None
    }
}
