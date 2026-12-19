//! Osprey AST mutation generator engine (`[GENERATOR-OSPREY]`, `[GENERATOR-CONTRACT]`,
//! `[SAFETY-INPUT]`, `[MODEL-MUTANT-ID]`, `[FILTER-SUPPRESS]`).

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

use mutantkit_model::plugin::{
    CandidateEdit, GeneratorPlugin, emit_candidates, read_verified_source, run_generate_job,
};
use mutantkit_model::suppress::{ensure_all_matched, parse_suppressions};
use mutantkit_model::{
    GenerateJob, GeneratorInfo, GeneratorReply, MODEL_VERSION, Mutant, Skipped, SourceFile,
};

use crate::ast::{
    BinarySite, ColumnUnit, binary_column_unit, line_start_offsets, parse_file_ast,
    position_to_byte,
};
use crate::operators::{SPECS, describe_operators, is_enabled, replacements_for};

const GENERATOR_NAME: &str = "mutantkit-ospreyast";
const GENERATOR_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Validate a `--flavor` argument accepted by the Osprey compiler.
///
/// # Errors
/// Returns a message naming the unrecognized flavor.
pub fn parse_flavor(value: &str) -> Result<String, String> {
    match value {
        "default" | "ml" => Ok(value.to_owned()),
        other => Err(format!(
            "unsupported flavor '{other}' (use default or ml; other flavors await osprey#790)"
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
            languages: vec!["osprey".to_owned(), "osprey-ml".to_owned()],
            suffixes: vec![".osp".to_owned(), ".ospml".to_owned()],
            operators: describe_operators(),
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
        let flavor = effective_flavor(self.flavor.as_deref(), file)?;
        let parsed = parse_file_ast(
            &self.compiler,
            &abs_path,
            &file.path,
            flavor,
            &source,
            &line_starts,
        )?;
        let is_comment = |byte: usize| parsed.comment_ranges.iter().any(|&(s, e)| s <= byte && byte < e);
        let mut directives = parse_suppressions(&source, "//", is_comment)?;
        let unit = binary_column_unit(flavor);
        let candidates =
            collect_candidates(&file.path, &source, &line_starts, unit, &parsed.binaries, enabled)?;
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

fn effective_flavor<'a>(cli_flavor: Option<&'a str>, file: &SourceFile) -> Result<&'a str, String> {
    if let Some(flavor) = cli_flavor {
        return Ok(flavor);
    }
    match file.language.as_str() {
        "osprey" => Ok("default"),
        "osprey-ml" => Ok("ml"),
        other => Err(format!(
            "unsupported language '{other}' (mutantkit-ospreyast supports osprey and osprey-ml; other flavors await osprey#790)"
        )),
    }
}

fn collect_candidates(
    rel_path: &str,
    source: &str,
    line_starts: &[usize],
    unit: ColumnUnit,
    binaries: &[BinarySite],
    enabled: &BTreeSet<&str>,
) -> Result<Vec<CandidateEdit>, String> {
    let mut out = Vec::new();
    for site in binaries {
        let start =
            position_to_byte(source, line_starts, site.line, site.column, unit).ok_or_else(
                || {
                    format!(
                        "invalid operator position {}:{} in --ast-json for '{rel_path}'",
                        site.line, site.column
                    )
                },
            )?;
        let end = start
            .checked_add(site.op.len())
            .filter(|&e| source.get(start..e) == Some(site.op.as_str()))
            .ok_or_else(|| {
                format!(
                    "operator '{}' mismatch at {}:{} in --ast-json for '{rel_path}'",
                    site.op, site.line, site.column
                )
            })?;
        push_site_candidates(site, start, end, enabled, &mut out);
    }
    Ok(out)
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
