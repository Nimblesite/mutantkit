//! Shared runtime for Rust generator program plugins (`[PROTOCOL-FRAMING]`, `[SAFETY-INPUT]`,
//! `[MODEL-MUTANT-ID]`).

use std::collections::{BTreeMap, BTreeSet};
use std::env;
use std::error::Error;
use std::fmt::Write as _;
use std::fs;
use std::io::{self, BufRead, Read, Write};
use std::path::{Component, Path, PathBuf};
use std::process::ExitCode;

use sha2::{Digest, Sha256};

use crate::suppress::{Directive, match_suppression};
use crate::{
    GenerateJob, Generation, GeneratorInfo, GeneratorReply, GeneratorRequest, Mutant,
    MutantIdInput, OperatorClass, SkipReason, Skipped, SourceFile, Span, collapse_whitespace,
    decode_json_line, decode_tdbin, encode_json_line, encode_tdbin, mutant_id,
};

const MAX_TDBIN_FRAME_BYTES: usize = 64 * 1024 * 1024;

/// Wire encoding spoken by a generator program plugin (`[PROTOCOL-FRAMING]`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WireProtocol {
    /// One JSON object per line (`--protocol json`).
    Json,
    /// 4-byte big-endian length prefix followed by one tdbin message (`--protocol tdbin`).
    Tdbin,
}

/// Parse the `--protocol` CLI flag value (`json` or `tdbin`).
///
/// # Errors
/// Returns a message naming the unrecognized protocol value.
pub fn parse_protocol_value(value: &str) -> Result<WireProtocol, String> {
    match value {
        "json" => Ok(WireProtocol::Json),
        "tdbin" => Ok(WireProtocol::Tdbin),
        other => Err(format!("unknown protocol '{other}' (use json or tdbin)")),
    }
}

fn strip_protocol_arg(args: &[String]) -> Result<(WireProtocol, Vec<String>), String> {
    let mut protocol = WireProtocol::Json;
    let mut rest = Vec::with_capacity(args.len());
    let mut idx = 0;
    while idx < args.len() {
        if args[idx] == "--protocol" {
            let value = args
                .get(idx + 1)
                .ok_or_else(|| "--protocol expects json or tdbin".to_owned())?;
            protocol = parse_protocol_value(value)?;
            idx += 2;
        } else {
            rest.push(args[idx].clone());
            idx += 1;
        }
    }
    Ok((protocol, rest))
}

/// Standard `main` entry point for a generator program plugin: parses `--protocol`, delegates
/// plugin-specific flags to `build`, and serves stdin/stdout (`[ARCH-PLUGIN-FORMS]`).
pub fn run_plugin_main<G, F>(plugin_name: &str, build: F) -> ExitCode
where
    G: GeneratorPlugin,
    F: FnOnce(&[String]) -> Result<G, String>,
{
    let args: Vec<String> = env::args().skip(1).collect();
    let result = strip_protocol_arg(&args).and_then(|(protocol, rest)| {
        let engine = build(&rest)?;
        let stdin = io::stdin();
        let stdout = io::stdout();
        serve_stream(&engine, protocol, stdin.lock(), stdout.lock())
    });
    if let Err(msg) = result {
        eprintln!("{plugin_name}: {msg}");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}

/// Canonicalize `job.root`, iterate over every `SourceFile`, and return a sorted `Generated`
/// reply or `GeneratorRefused` on the first error (`[GENERATOR-CONTRACT]`, `[SAFETY-INPUT]`).
pub fn run_generate_job<F>(job: &GenerateJob, mut on_file: F) -> GeneratorReply
where
    F: FnMut(
        &Path,
        &SourceFile,
        &BTreeSet<&str>,
        &mut Vec<Mutant>,
        &mut Vec<Skipped>,
    ) -> Result<(), String>,
{
    let root = match fs::canonicalize(&job.root) {
        Ok(dir) => dir,
        Err(err) => return GeneratorReply::GeneratorRefused(format!("invalid project root '{}': {err}", job.root)),
    };
    let enabled: BTreeSet<&str> = job.operator_ids.iter().map(String::as_str).collect();
    let mut seen_paths = BTreeSet::new();
    let mut seen_targets = BTreeSet::new();
    let mut mutants = Vec::new();
    let mut skipped = Vec::new();
    for source_file in &job.files {
        if !seen_paths.insert(source_file.path.as_str()) {
            return GeneratorReply::GeneratorRefused(format!(
                "duplicate file '{}' in GenerateJob",
                source_file.path
            ));
        }
        if let Ok(target) = safe_join(&root, &source_file.path)
            && !seen_targets.insert(target)
        {
            return GeneratorReply::GeneratorRefused(format!(
                "duplicate file target '{}' in GenerateJob",
                source_file.path
            ));
        }
        if let Err(reason) = on_file(&root, source_file, &enabled, &mut mutants, &mut skipped) {
            return GeneratorReply::GeneratorRefused(reason);
        }
    }
    GeneratorReply::Generated(sort_generation(mutants, skipped))
}

/// Contract implemented by any Rust generator program plugin (`[GENERATOR-CONTRACT]`).
pub trait GeneratorPlugin {
    /// Plugin name reported in refusals and diagnostics.
    fn name(&self) -> &str;
    /// Build the `DescribeGenerator` capability payload (`[GENERATOR-CAPS]`).
    fn describe(&self) -> GeneratorInfo;
    /// Generate active and skipped mutants for every file in `job` (`[GENERATOR-CONTRACT]`).
    fn generate(&self, job: &GenerateJob) -> GeneratorReply;
}

/// Candidate edit ready for deterministic mutant identity and span assignment.
pub struct CandidateEdit {
    /// Start byte offset in source (inclusive).
    pub start: usize,
    /// End byte offset in source (exclusive).
    pub end: usize,
    /// Exact original source bytes at `start..end`.
    pub original: String,
    /// Replacement source bytes.
    pub replacement: String,
    /// Stable namespaced operator identifier.
    pub operator_id: String,
    /// Operator class for suppression matching.
    pub category: OperatorClass,
    /// Human-readable description of the edit.
    pub description: String,
}

/// Occurrence counter key within one file (`[MODEL-MUTANT-ID]`).
pub type OccurrenceKey = (String, String, String, String);

fn dispatch(engine: &dyn GeneratorPlugin, req: GeneratorRequest) -> Option<GeneratorReply> {
    match req {
        GeneratorRequest::DescribeGenerator => {
            Some(GeneratorReply::GeneratorDescribed(engine.describe()))
        }
        GeneratorRequest::Generate(job) => Some(engine.generate(&job)),
        GeneratorRequest::Weave(_) => Some(GeneratorReply::GeneratorRefused(format!(
            "schemata weaving is not supported by {}",
            engine.name()
        ))),
        GeneratorRequest::StopGenerator => None,
    }
}

fn read_tdbin_header(reader: &mut dyn Read) -> Result<Option<usize>, String> {
    let mut header = [0u8; 4];
    let mut read_total = 0;
    while read_total < 4 {
        match reader.read(&mut header[read_total..]) {
            Ok(0) if read_total == 0 => return Ok(None),
            Ok(0) => return Err(format!("truncated frame header: got {read_total} of 4 bytes")),
            Ok(n) => read_total += n,
            Err(err) if err.kind() == std::io::ErrorKind::Interrupted => {}
            Err(err) => return Err(format!("read frame length: {err}")),
        }
    }
    let len = u32::from_be_bytes(header) as usize;
    if len > MAX_TDBIN_FRAME_BYTES {
        return Err(format!("frame length {len} exceeds maximum {MAX_TDBIN_FRAME_BYTES}"));
    }
    Ok(Some(len))
}

fn read_tdbin_frame(reader: &mut dyn Read) -> Result<Option<Vec<u8>>, String> {
    let Some(len) = read_tdbin_header(reader)? else {
        return Ok(None);
    };
    let mut payload = vec![0u8; len];
    reader
        .read_exact(&mut payload)
        .map_err(|err| format!("read frame payload: {err}"))?;
    Ok(Some(payload))
}

fn write_tdbin_frame(writer: &mut dyn Write, reply: &GeneratorReply) -> Result<(), Box<dyn Error>> {
    let bytes = encode_tdbin("GeneratorReply", reply)?;
    let len = u32::try_from(bytes.len())?;
    writer.write_all(&len.to_be_bytes())?;
    writer.write_all(&bytes)?;
    writer.flush()?;
    Ok(())
}

fn write_json_frame(writer: &mut dyn Write, reply: &GeneratorReply) -> Result<(), Box<dyn Error>> {
    let line = encode_json_line("GeneratorReply", reply)?;
    writer.write_all(line.as_bytes())?;
    writer.write_all(b"\n")?;
    writer.flush()?;
    Ok(())
}

/// Serve `GeneratorRequest` messages from `input` and write `GeneratorReply` frames to `output`.
///
/// # Errors
/// Returns an error if reading a frame or writing a reply fails.
pub fn serve_stream<G: GeneratorPlugin, R: BufRead, W: Write>(
    engine: &G,
    protocol: WireProtocol,
    mut input: R,
    mut output: W,
) -> Result<(), String> {
    serve_dyn(engine, protocol, &mut input, &mut output)
}

fn serve_dyn(
    engine: &dyn GeneratorPlugin,
    protocol: WireProtocol,
    input: &mut dyn BufRead,
    output: &mut dyn Write,
) -> Result<(), String> {
    match protocol {
        WireProtocol::Json => serve_json(engine, input, output),
        WireProtocol::Tdbin => serve_tdbin(engine, input, output),
    }
}

fn handle_decoded(
    engine: &dyn GeneratorPlugin,
    decoded: Result<GeneratorRequest, crate::ProtocolError>,
) -> Option<GeneratorReply> {
    match decoded {
        Ok(req) => dispatch(engine, req),
        Err(err) => Some(GeneratorReply::GeneratorRefused(err.to_string())),
    }
}

fn serve_json(
    engine: &dyn GeneratorPlugin,
    input: &mut dyn BufRead,
    output: &mut dyn Write,
) -> Result<(), String> {
    let mut line = String::new();
    loop {
        line.clear();
        let read = input
            .read_line(&mut line)
            .map_err(|err| format!("read stdin: {err}"))?;
        if read == 0 {
            return Ok(());
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let Some(reply) = handle_decoded(engine, decode_json_line("GeneratorRequest", trimmed))
        else {
            return Ok(());
        };
        write_json_frame(output, &reply).map_err(|err| format!("write line: {err}"))?;
    }
}

fn serve_tdbin(
    engine: &dyn GeneratorPlugin,
    input: &mut dyn Read,
    output: &mut dyn Write,
) -> Result<(), String> {
    while let Some(frame) = read_tdbin_frame(input)? {
        let Some(reply) = handle_decoded(engine, decode_tdbin("GeneratorRequest", &frame)) else {
            return Ok(());
        };
        write_tdbin_frame(output, &reply).map_err(|err| format!("write frame: {err}"))?;
    }
    Ok(())
}

/// Resolve `rel` strictly inside canonical directory `root`, refusing traversal or escaping links
/// (`[SAFETY-INPUT]`).
///
/// # Errors
/// Returns a message if `rel` is absolute, climbs above `root`, cannot be opened, or escapes via
/// a symlink.
pub fn safe_join(root: &Path, rel: &str) -> Result<PathBuf, String> {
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

/// Compute the lower-case 64-character hex SHA-256 digest of `bytes`.
#[must_use]
pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        let _ = write!(out, "{b:02x}");
    }
    out
}

/// Read a project file strictly inside `root`, verifying its SHA-256 hash and UTF-8 validity
/// (`[MODEL-SOURCE-FILE]`, `[SAFETY-INPUT]`).
///
/// # Errors
/// Returns a message if the path escapes `root`, cannot be read, mismatches `content_hash`, or is
/// not UTF-8.
pub fn read_verified_source(root: &Path, file: &SourceFile) -> Result<(PathBuf, String), String> {
    let path = safe_join(root, &file.path)?;
    let bytes = fs::symlink_metadata(&path)
        .ok()
        .filter(fs::Metadata::is_file)
        .and_then(|_| fs::read(&path).ok())
        .ok_or_else(|| format!("cannot read '{}': not a readable regular file", file.path))?;
    let actual_hash = sha256_hex(&bytes);
    if actual_hash != file.content_hash {
        return Err(format!(
            "content hash mismatch for '{}': expected {}, got {actual_hash}",
            file.path, file.content_hash
        ));
    }
    let text = String::from_utf8(bytes)
        .map_err(|err| format!("'{}' is not valid UTF-8: {err}", file.path))?;
    Ok((path, text))
}

/// Convert a UTF-8 byte offset in `source` to 1-based `(line, column)` character coordinates.
#[must_use]
pub fn byte_to_line_col(source: &str, byte_offset: usize) -> (i64, i64) {
    let prefix = source.get(..byte_offset).unwrap_or("");
    let line = prefix.bytes().filter(|&b| b == b'\n').count().saturating_add(1);
    let line_start = prefix.rfind('\n').map_or(0, |i| i.saturating_add(1));
    let col = prefix.get(line_start..).unwrap_or("").chars().count().saturating_add(1);
    (
        i64::try_from(line).unwrap_or(i64::MAX),
        i64::try_from(col).unwrap_or(i64::MAX),
    )
}

/// Select the tightest enclosing declaration slice in `source` covering `start..end`.
#[must_use]
pub fn enclosing_text<'a>(
    source: &'a str,
    ranges: &[(usize, usize)],
    start: usize,
    end: usize,
) -> &'a str {
    ranges
        .iter()
        .filter(|&&(s, e)| s <= start && end <= e)
        .min_by_key(|&&(s, e)| e.saturating_sub(s))
        .and_then(|&(s, e)| source.get(s..e))
        .unwrap_or(source)
}

/// Deterministic ordering for emitted mutants across files and spans (`[GENERATOR-CONTRACT]`).
#[must_use]
pub fn mutant_sort_key(a: &Mutant, b: &Mutant) -> std::cmp::Ordering {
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

/// Sort active and skipped mutants deterministically into a [`Generation`].
#[must_use]
pub fn sort_generation(mut mutants: Vec<Mutant>, mut skipped: Vec<Skipped>) -> Generation {
    mutants.sort_by(mutant_sort_key);
    skipped.sort_by(|a, b| mutant_sort_key(&a.mutant, &b.mutant));
    Generation { mutants, skipped }
}

/// Build a [`Mutant`] from a verified [`CandidateEdit`], computing its stable id and 1-based span.
pub fn build_mutant(
    file_path: &str,
    generator_name: &str,
    source: &str,
    enclosing_ranges: &[(usize, usize)],
    occ_counts: &mut BTreeMap<OccurrenceKey, usize>,
    cand: CandidateEdit,
) -> Mutant {
    let (start_line, start_column) = byte_to_line_col(source, cand.start);
    let (end_line, end_column) = byte_to_line_col(source, cand.end);
    let decl = enclosing_text(source, enclosing_ranges, cand.start, cand.end);
    let occ_key = (
        cand.operator_id.clone(),
        cand.original.clone(),
        cand.replacement.clone(),
        collapse_whitespace(decl),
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
    Mutant {
        id,
        file: file_path.to_owned(),
        span: Span {
            start_byte: i64::try_from(cand.start).unwrap_or(i64::MAX),
            end_byte: i64::try_from(cand.end).unwrap_or(i64::MAX),
            start_line,
            start_column,
            end_line,
            end_column,
        },
        original: cand.original,
        replacement: cand.replacement,
        operator_id: cand.operator_id,
        generator: generator_name.to_owned(),
        description: cand.description,
        confidence: None,
    }
}

/// Convert `candidates` into active or skipped mutants, applying comment suppressions and an
/// optional `extra_skip` classifier (`[MODEL-MUTANT-ID]`, `[FILTER-SUPPRESS]`).
#[allow(clippy::too_many_arguments)]
pub fn emit_candidates(
    file_path: &str,
    generator_name: &str,
    source: &str,
    enclosing_ranges: &[(usize, usize)],
    directives: &mut [Directive],
    mut candidates: Vec<CandidateEdit>,
    mut extra_skip: impl FnMut(usize, usize) -> Option<SkipReason>,
    mutants: &mut Vec<Mutant>,
    skipped: &mut Vec<Skipped>,
) {
    candidates.sort_by(|a, b| {
        (a.start, a.end, &a.operator_id, &a.replacement)
            .cmp(&(b.start, b.end, &b.operator_id, &b.replacement))
    });
    let mut occ_counts: BTreeMap<OccurrenceKey, usize> = BTreeMap::new();
    for cand in candidates {
        let (start, end) = (cand.start, cand.end);
        let category = cand.category.clone();
        let mutant =
            build_mutant(file_path, generator_name, source, enclosing_ranges, &mut occ_counts, cand);
        let start_line = usize::try_from(mutant.span.start_line).unwrap_or(0);
        let end_line = usize::try_from(mutant.span.end_line).unwrap_or(0);
        if let Some(sup) =
            match_suppression(directives, start_line, end_line, &mutant.operator_id, &category)
        {
            skipped.push(Skipped { mutant, reason: SkipReason::Suppressed(sup) });
        } else if let Some(reason) = extra_skip(start, end) {
            skipped.push(Skipped { mutant, reason });
        } else {
            mutants.push(mutant);
        }
    }
}
