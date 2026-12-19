//! Osprey AST mutation generator engine (`[GENERATOR-OSPREY]`, `[GENERATOR-CONTRACT]`,
//! `[SAFETY-INPUT]`, `[MODEL-MUTANT-ID]`, `[FILTER-SUPPRESS]`).

use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};

use mutantkit_model::plugin::{
    CandidateEdit, GeneratorPlugin, emit_candidates, read_verified_source, sort_generation,
};
use mutantkit_model::suppress::{ensure_all_matched, parse_suppressions};
use mutantkit_model::{
    GenerateJob, Generation, GeneratorInfo, GeneratorReply, MODEL_VERSION, Mutant, Skipped,
    SourceFile,
};

use crate::ast::{BinarySite, line_start_offsets, parse_file_ast, position_to_byte};
use crate::operators::{SPECS, describe_operators, is_enabled, replacements_for};

const GENERATOR_NAME: &str = "mutantkit-ospreyast";
const GENERATOR_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Validate a `--flavor` argument accepted by the Osprey compiler.
///
/// # Errors
/// Returns a message naming the unrecognized flavor.
pub fn parse_flavor(value: &str) -> Result<String, String> {
    match value {
        "default" | "ml" | "python" | "typescript" | "dart" => Ok(value.to_owned()),
        other => Err(format!(
            "unknown flavor '{other}' (use default, ml, python, typescript, or dart)"
        )),
    }
}

/// Osprey AST generator backed by a pinned `osprey` compiler executable.
pub struct OspreyAstEngine {
    compiler: PathBuf,
    flavor: Option<String>,
}

impl GeneratorPlugin for OspreyAstEngine {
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

impl OspreyAstEngine {
    /// Construct a generator invoking `compiler` with an optional `--flavor` override.
    #[must_use]
    pub fn new(compiler: PathBuf, flavor: Option<String>) -> Self {
        Self { compiler, flavor }
    }

    /// Build the `DescribeGenerator` capability payload (`[GENERATOR-CAPS]`).
    #[must_use]
    pub fn describe(&self) -> GeneratorInfo {
        GeneratorInfo {
            name: GENERATOR_NAME.to_owned(),
            version: GENERATOR_VERSION.to_owned(),
            model_version: MODEL_VERSION,
            languages: vec![
                "osprey".to_owned(),
                "osprey-ml".to_owned(),
                "python".to_owned(),
                "typescript".to_owned(),
                "dart".to_owned(),
            ],
            suffixes: vec![
                ".osp".to_owned(),
                ".ospml".to_owned(),
                ".py".to_owned(),
                ".ts".to_owned(),
                ".dart".to_owned(),
            ],
            operators: describe_operators(),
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
        let enabled: BTreeSet<&str> = job.operator_ids.iter().map(String::as_str).collect();
        let mut mutants = Vec::new();
        let mut skipped = Vec::new();
        for source_file in &job.files {
            self.process_file(&root, source_file, &enabled, &mut mutants, &mut skipped)?;
        }
        Ok(sort_generation(mutants, skipped))
    }

    fn process_file(
        &self,
        root: &Path,
        file: &SourceFile,
        enabled: &BTreeSet<&str>,
        mutants: &mut Vec<Mutant>,
        skipped: &mut Vec<Skipped>,
    ) -> Result<(), String> {
        let (abs_path, source) = read_verified_source(root, file)?;
        let line_starts = line_start_offsets(source.as_bytes());
        let flavor = effective_flavor(self.flavor.as_deref(), file);
        let parsed = parse_file_ast(
            &self.compiler,
            &abs_path,
            &file.path,
            flavor,
            &source,
            &line_starts,
        )?;
        let prefix = comment_prefix(flavor, &file.path);
        let is_comment = |byte: usize| parsed.comment_ranges.iter().any(|&(s, e)| s <= byte && byte < e);
        let mut directives = parse_suppressions(&source, prefix, is_comment)?;
        let candidates = collect_candidates(&source, &line_starts, &parsed.binaries, enabled);
        emit_candidates(
            &file.path,
            GENERATOR_NAME,
            &source,
            &parsed.enclosing,
            &mut directives,
            candidates,
            |_, _| None,
            mutants,
            skipped,
        );
        ensure_all_matched(&file.path, &directives)
    }
}

fn effective_flavor<'a>(cli_flavor: Option<&'a str>, file: &SourceFile) -> Option<&'a str> {
    if cli_flavor.is_some() {
        return cli_flavor;
    }
    match file.language.as_str() {
        "python" => Some("python"),
        "typescript" => Some("typescript"),
        "dart" => Some("dart"),
        _ => None,
    }
}

fn comment_prefix(flavor: Option<&str>, path: &str) -> &'static str {
    let is_py = Path::new(path)
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("py"));
    if flavor == Some("python") || is_py { "#" } else { "//" }
}

fn collect_candidates(
    source: &str,
    line_starts: &[usize],
    binaries: &[BinarySite],
    enabled: &BTreeSet<&str>,
) -> Vec<CandidateEdit> {
    let raw = source.as_bytes();
    let mut out = Vec::new();
    for site in binaries {
        let Some(start) = position_to_byte(line_starts, site.line, site.column) else {
            continue;
        };
        let end = start + site.op.len();
        if raw.get(start..end) != Some(site.op.as_bytes()) {
            continue;
        }
        push_site_candidates(site, start, end, enabled, &mut out);
    }
    out
}

fn push_site_candidates(
    site: &BinarySite,
    start: usize,
    end: usize,
    enabled: &BTreeSet<&str>,
    out: &mut Vec<CandidateEdit>,
) {
    for spec in SPECS {
        if !is_enabled(spec, enabled) {
            continue;
        }
        for &replacement in replacements_for(spec, &site.op) {
            out.push(CandidateEdit {
                start,
                end,
                original: site.op.clone(),
                replacement: replacement.to_owned(),
                operator_id: spec.id.to_owned(),
                category: (spec.category)(),
                description: format!("`{}` becomes `{replacement}`", site.op),
            });
        }
    }
}
