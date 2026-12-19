//! Shared harness for driving the compiled `mutantkit-ospreyast` plugin in end-to-end tests.

#![allow(dead_code)]

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};

pub use mutantkit_model::plugin::{WireProtocol, sha256_hex};
use mutantkit_model::{
    GenerateJob, Generation, GeneratorReply, GeneratorRequest, Mutant, SourceFile,
    decode_json_line, decode_tdbin, encode_json_line, encode_tdbin,
};

static SCRATCH_SEQ: AtomicUsize = AtomicUsize::new(0);

pub fn pinned_osprey() -> PathBuf {
    if let Ok(path) = std::env::var("MUTANTKIT_OSPREY")
        && !path.is_empty()
    {
        return PathBuf::from(path);
    }
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(4)
        .map_or_else(|| PathBuf::from("."), Path::to_path_buf);
    let out = Command::new("bash").arg(root.join("scripts/osprey-compiler.sh")).output();
    PathBuf::from(
        out.ok().map_or_else(String::new, |o| String::from_utf8_lossy(&o.stdout).trim().to_owned()),
    )
}

pub struct ScratchDir(PathBuf);

impl ScratchDir {
    pub fn create(tag: &str, entries: &[(&str, &[u8])]) -> Self {
        let seq = SCRATCH_SEQ.fetch_add(1, Ordering::Relaxed);
        let base =
            std::env::temp_dir().join(format!("ospreyast-e2e-{tag}-{}-{seq}", std::process::id()));
        if base.exists() {
            let _ = fs::remove_dir_all(&base);
        }
        assert!(fs::create_dir_all(&base).is_ok());
        for &(rel, data) in entries {
            let dest = base.join(rel);
            if let Some(dir) = dest.parent() {
                assert!(fs::create_dir_all(dir).is_ok());
            }
            assert!(fs::write(dest, data).is_ok());
        }
        Self(base)
    }

    pub fn path(&self) -> &Path {
        &self.0
    }

    pub fn as_str(&self) -> String {
        self.0.to_string_lossy().into_owned()
    }
}

impl Drop for ScratchDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

pub fn call_ospreyast(
    compiler: &Path,
    extra: &[&str],
    wire: WireProtocol,
    reqs: &[GeneratorRequest],
) -> Vec<GeneratorReply> {
    let mode = if wire == WireProtocol::Json { "json" } else { "tdbin" };
    let Ok(mut proc) = Command::new(env!("CARGO_BIN_EXE_mutantkit-ospreyast"))
        .args(["--compiler", &compiler.to_string_lossy(), "--protocol", mode])
        .args(extra)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
    else {
        assert_eq!(0, 1, "failed to start mutantkit-ospreyast");
        return Vec::new();
    };
    if let Some(mut pipe_in) = proc.stdin.take() {
        for req in reqs {
            if wire == WireProtocol::Json {
                let text = encode_json_line("GeneratorRequest", req).unwrap_or_default();
                assert!(writeln!(pipe_in, "{text}").is_ok());
            } else {
                let raw = encode_tdbin("GeneratorRequest", req).unwrap_or_default();
                let header = u32::try_from(raw.len()).unwrap_or(0).to_be_bytes();
                assert!(pipe_in.write_all(&header).and_then(|()| pipe_in.write_all(&raw)).is_ok());
            }
        }
    }
    let mut replies = Vec::new();
    if let Some(mut pipe_out) = proc.stdout.take() {
        if wire == WireProtocol::Json {
            for line in BufReader::new(pipe_out).lines().map_while(Result::ok) {
                replies.extend(decode_json_line::<GeneratorReply>("GeneratorReply", &line).ok());
            }
        } else {
            let mut len_buf = [0u8; 4];
            while pipe_out.read_exact(&mut len_buf).is_ok() {
                let mut body = vec![0u8; u32::from_be_bytes(len_buf) as usize];
                assert!(pipe_out.read_exact(&mut body).is_ok());
                replies.extend(decode_tdbin::<GeneratorReply>("GeneratorReply", &body).ok());
            }
        }
    }
    assert!(proc.wait().is_ok_and(|s| s.success()), "mutantkit-ospreyast failed");
    replies
}

pub fn generate_one(compiler: &Path, root: &str, file: SourceFile) -> GeneratorReply {
    call_ospreyast(
        compiler,
        &[],
        WireProtocol::Json,
        &[
            GeneratorRequest::Generate(GenerateJob {
                root: root.to_owned(),
                files: vec![file],
                operator_ids: vec![],
            }),
            GeneratorRequest::StopGenerator,
        ],
    )
    .into_iter()
    .next()
    .unwrap_or_else(|| GeneratorReply::GeneratorRefused("missing reply".to_owned()))
}

pub fn file_entry(rel: &str, content: &[u8], lang: &str) -> SourceFile {
    SourceFile {
        path: rel.to_owned(),
        content_hash: sha256_hex(content),
        language: lang.to_owned(),
    }
}

pub fn group_by_operator<'a>(mutants: &[&'a Mutant]) -> BTreeMap<&'a str, BTreeSet<(&'a str, &'a str)>> {
    let mut table: BTreeMap<&'a str, BTreeSet<(&'a str, &'a str)>> = BTreeMap::new();
    for m in mutants {
        table
            .entry(m.operator_id.as_str())
            .or_default()
            .insert((m.original.as_str(), m.replacement.as_str()));
    }
    table
}

pub fn splice_mutant(src: &str, m: &Mutant) -> String {
    let lo = usize::try_from(m.span.start_byte).unwrap_or(usize::MAX);
    let hi = usize::try_from(m.span.end_byte).unwrap_or(usize::MAX);
    assert_eq!(src.get(lo..hi), Some(m.original.as_str()), "span mismatch {}", m.id);
    format!("{}{}{}", &src[..lo], m.replacement, &src[hi..])
}

pub fn assert_all_default_ops(mutants: &[&Mutant], label: &str) {
    let ops = group_by_operator(mutants);
    assert_eq!(ops["core/arithmetic.swap"], BTreeSet::from([("+", "-"), ("-", "+"), ("*", "/"), ("/", "*"), ("%", "*")]), "{label}");
    assert_eq!(ops["core/relational.boundary"], BTreeSet::from([("<", "<="), ("<=", "<"), (">", ">="), (">=", ">")]), "{label}");
    assert_eq!(ops["core/relational.negate"], BTreeSet::from([("==", "!="), ("!=", "=="), ("<", ">="), (">", "<="), ("<=", ">"), (">=", "<")]), "{label}");
    assert_eq!(ops["core/logical.swap"], BTreeSet::from([("&&", "||"), ("||", "&&")]), "{label}");
}

pub fn check_spans_and_parse(
    compiler: &Path,
    flavor: &str,
    src: &str,
    mutants: &[&Mutant],
    ext: &str,
) {
    let scratch = ScratchDir::create(&format!("check-{ext}"), &[]);
    let candidate = scratch.path().join(format!("probe.{ext}"));
    let mut edits = BTreeSet::new();
    let mut ids = BTreeSet::new();
    for m in mutants {
        let spliced = splice_mutant(src, m);
        assert!(edits.insert((m.span.start_byte, m.span.end_byte, m.replacement.as_str())));
        assert_eq!(m.id.len(), 16);
        assert!(ids.insert(m.id.as_str()), "duplicate id {}", m.id);
        assert!(fs::write(&candidate, spliced).is_ok());
        let ok = Command::new(compiler)
            .args([candidate.to_string_lossy().as_ref(), "--ast-json", "--flavor", flavor])
            .output();
        assert!(
            ok.is_ok_and(|o| o.status.success()),
            "unparseable mutant {} ({} -> {})",
            m.operator_id,
            m.original,
            m.replacement
        );
    }
}

pub fn unwrap_generation(reply: &GeneratorReply) -> &Generation {
    static EMPTY: Generation = Generation { mutants: Vec::new(), skipped: Vec::new() };
    match reply {
        GeneratorReply::Generated(g) => g,
        other => {
            assert_eq!(format!("{other:?}"), "Generated(..)");
            &EMPTY
        }
    }
}

pub fn partition_by_file(mutants: &[Mutant]) -> BTreeMap<&str, Vec<&Mutant>> {
    let mut by_file: BTreeMap<&str, Vec<&Mutant>> = BTreeMap::new();
    for m in mutants {
        by_file.entry(m.file.as_str()).or_default().push(m);
    }
    by_file
}
