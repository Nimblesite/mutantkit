//! End-to-end tests driving the compiled `mutantkit-ospreyast` program plugin with the real pinned
//! Osprey compiler across all flavors, wire protocols, safety refusals, and error paths
//! (`[GENERATOR-OSPREY]`, `[GENERATOR-CONTRACT]`, `[GENERATOR-CAPS]`, `[OPERATOR-DEFAULT-SET]`,
//! `[MODEL-MUTANT-ID]`, `[FILTER-SUPPRESS]`, `[SAFETY-INPUT]`, `[PROTOCOL-FRAMING]`).

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use mutantkit_model::plugin::{WireProtocol, sha256_hex};
use mutantkit_model::{
    GenerateJob, Generation, GeneratorReply, GeneratorRequest, MODEL_VERSION, Mutant, SkipReason,
    SourceFile, WeaveJob, decode_json_line, decode_tdbin, encode_json_line, encode_tdbin,
};

fn pinned_osprey() -> PathBuf {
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
    PathBuf::from(out.ok().map_or_else(String::new, |o| String::from_utf8_lossy(&o.stdout).trim().to_owned()))
}

struct ScratchDir(PathBuf);

impl ScratchDir {
    fn create(tag: &str, entries: &[(&str, &[u8])]) -> Self {
        let base = std::env::temp_dir().join(format!("ospreyast-e2e-{tag}-{}", std::process::id()));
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

    fn path(&self) -> &Path {
        &self.0
    }

    fn as_str(&self) -> String {
        self.0.to_string_lossy().into_owned()
    }
}

impl Drop for ScratchDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn call_ospreyast(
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

fn file_entry(rel: &str, content: &[u8], lang: &str) -> SourceFile {
    SourceFile { path: rel.to_owned(), content_hash: sha256_hex(content), language: lang.to_owned() }
}

fn group_by_operator<'a>(mutants: &[&'a Mutant]) -> BTreeMap<&'a str, BTreeSet<(&'a str, &'a str)>> {
    let mut table: BTreeMap<&'a str, BTreeSet<(&'a str, &'a str)>> = BTreeMap::new();
    for m in mutants {
        table.entry(m.operator_id.as_str()).or_default().insert((m.original.as_str(), m.replacement.as_str()));
    }
    table
}

fn check_spans_and_parse(compiler: &Path, flavor: &str, src: &str, mutants: &[&Mutant], ext: &str) {
    let scratch = ScratchDir::create(&format!("check-{ext}"), &[]);
    let candidate = scratch.path().join(format!("probe.{ext}"));
    let mut edits = BTreeSet::new();
    let mut ids = BTreeSet::new();
    for m in mutants {
        let (lo, hi) = (usize::try_from(m.span.start_byte).unwrap_or(usize::MAX), usize::try_from(m.span.end_byte).unwrap_or(usize::MAX));
        assert_eq!(src.get(lo..hi), Some(m.original.as_str()), "span mismatch {}", m.id);
        assert!(edits.insert((lo, hi, m.replacement.as_str())));
        assert_eq!(m.id.len(), 16);
        assert!(ids.insert(m.id.as_str()), "duplicate id {}", m.id);
        assert!(fs::write(&candidate, format!("{}{}{}", &src[..lo], m.replacement, &src[hi..])).is_ok());
        let ok = Command::new(compiler).args([candidate.to_string_lossy().as_ref(), "--ast-json", "--flavor", flavor]).output();
        assert!(ok.is_ok_and(|o| o.status.success()), "unparseable mutant {} ({} -> {})", m.operator_id, m.original, m.replacement);
    }
}

const DEFAULT_OSP: &str = r#"// Default flavor conformance fixture
fn arith(a: int, b: int) -> int = a + b - a * b / 2 % 3

fn cmp(a: int, b: int) -> bool = (a < b) && (a <= b) || (a > b) && (a >= b) && (a == b) && (a != b)

fn utf8_and_suppress(a: int, b: int) -> int = {
    let label = "// mutantkit: ignore all -- text inside string is ignored"
    // mutantkit: ignore core/arithmetic.swap -- intentional sentinel
    let kept = a + 1
    if "héllo🎉" == label { kept - b } else { kept + b }
}
"#;

const ML_OSPML: &str = r"// ML flavor conformance fixture
arith a b = a + b - a * b / 2 % 3

cmp a b = (a < b) && (a <= b) || (a > b) && (a >= b) && (a == b) && (a != b)

pick x =
    // mutantkit: ignore arithmetic -- intentional
    y = x + 1
    match y >= 10
        true => y - 1
        false => y
";

const DART_INT_SRC: &str = r"// Dart flavor fixture with integer addition (dropped by osprey#790)
int add(int a, int b) {
  return a + b;
}
";

const PY_SRC: &str = r"# Python flavor fixture
def calc(a: int, b: int) -> bool:
    return (a + b) > 0 and (a < b)
";

const TS_SRC: &str = r"// TypeScript flavor fixture
function calc(a: number, b: number): boolean {
    return (a + b) > 0 && (a === b);
}
";

fn unwrap_generation(reply: &GeneratorReply) -> &Generation {
    static EMPTY: Generation = Generation { mutants: Vec::new(), skipped: Vec::new() };
    match reply {
        GeneratorReply::Generated(g) => g,
        other => {
            assert_eq!(format!("{other:?}"), "Generated(..)");
            &EMPTY
        }
    }
}

fn partition_by_file(mutants: &[Mutant]) -> BTreeMap<&str, Vec<&Mutant>> {
    let mut by_file: BTreeMap<&str, Vec<&Mutant>> = BTreeMap::new();
    for m in mutants {
        by_file.entry(m.file.as_str()).or_default().push(m);
    }
    by_file
}

#[test]
fn flavors_json_tdbin_operators_utf8_and_id_stability() {
    let compiler = pinned_osprey();
    let proj = ScratchDir::create(
        "flavors",
        &[
            ("default.osp", DEFAULT_OSP.as_bytes()),
            ("ml.ospml", ML_OSPML.as_bytes()),
            ("ml_no_ext.src", ML_OSPML.as_bytes()),
        ],
    );
    let osp_sf = file_entry("default.osp", DEFAULT_OSP.as_bytes(), "osprey");
    let ml_sf = file_entry("ml.ospml", ML_OSPML.as_bytes(), "osprey-ml");
    let ml_any_sf = file_entry("ml_no_ext.src", ML_OSPML.as_bytes(), "osprey-ml");
    let job_all = GenerateJob {
        root: proj.as_str(),
        files: vec![osp_sf.clone(), ml_sf.clone(), ml_any_sf],
        operator_ids: vec![],
    };
    let batch = vec![
        GeneratorRequest::DescribeGenerator,
        GeneratorRequest::Generate(job_all.clone()),
        GeneratorRequest::Generate(job_all),
        GeneratorRequest::Weave(WeaveJob { root: proj.as_str(), file: osp_sf, mutant_ids: vec![] }),
        GeneratorRequest::StopGenerator,
    ];
    let json_replies = call_ospreyast(&compiler, &[], WireProtocol::Json, &batch);
    let bin_replies = call_ospreyast(&compiler, &[], WireProtocol::Tdbin, &batch);
    assert_eq!(json_replies, bin_replies, "JSON and tdbin replies must match");
    assert_eq!(json_replies.len(), 4);
    assert_eq!(json_replies[1], json_replies[2], "determinism violated");
    assert!(matches!(&json_replies[3], GeneratorReply::GeneratorRefused(m) if m.contains("mutantkit-ospreyast")));

    if let GeneratorReply::GeneratorDescribed(info) = &json_replies[0] {
        assert_eq!((info.name.as_str(), info.model_version, info.schemata, info.operators.len()), ("mutantkit-ospreyast", MODEL_VERSION, false, 6));
        assert_eq!(info.languages, vec!["osprey", "osprey-ml"]);
        assert_eq!(info.suffixes, vec![".osp", ".ospml"]);
    } else {
        assert_eq!(0, 1, "expected GeneratorDescribed");
    }

    let generated = unwrap_generation(&json_replies[1]);
    let per_file = partition_by_file(&generated.mutants);
    let osp_muts = per_file.get("default.osp").map_or(&[][..], Vec::as_slice);
    let ml_muts = per_file.get("ml.ospml").map_or(&[][..], Vec::as_slice);
    let ml_any_muts = per_file.get("ml_no_ext.src").map_or(&[][..], Vec::as_slice);
    assert_eq!(ml_muts.len(), ml_any_muts.len(), "osprey-ml must work regardless of file extension");

    let osp_ops = group_by_operator(osp_muts);
    assert_eq!(osp_ops["core/arithmetic.swap"], BTreeSet::from([("+", "-"), ("-", "+"), ("*", "/"), ("/", "*"), ("%", "*")]));
    assert_eq!(osp_ops["core/relational.boundary"], BTreeSet::from([("<", "<="), ("<=", "<"), (">", ">="), (">=", ">")]));
    assert_eq!(osp_ops["core/relational.negate"], BTreeSet::from([("==", "!="), ("!=", "=="), ("<", ">="), (">", "<="), ("<=", ">"), (">=", "<")]));
    assert_eq!(osp_ops["core/logical.swap"], BTreeSet::from([("&&", "||"), ("||", "&&")]));
    assert!(osp_muts.iter().any(|m| m.span.start_line == 10 && m.original == "==" && m.replacement == "!="));
    assert!(generated.skipped.iter().any(|s| s.mutant.file == "default.osp" && matches!(&s.reason, SkipReason::Suppressed(sup) if sup.reason == "intentional sentinel")));
    assert!(generated.skipped.iter().any(|s| s.mutant.file == "ml.ospml" && matches!(&s.reason, SkipReason::Suppressed(sup) if sup.reason == "intentional")));

    check_spans_and_parse(&compiler, "default", DEFAULT_OSP, osp_muts, "osp");
    check_spans_and_parse(&compiler, "ml", ML_OSPML, ml_muts, "ospml");

    // Non-default operators + explicit --flavor ml.
    let ext = call_ospreyast(
        &compiler,
        &["--flavor", "ml"],
        WireProtocol::Json,
        &[
            GeneratorRequest::Generate(GenerateJob {
                root: proj.as_str(),
                files: vec![ml_sf],
                operator_ids: vec!["core/arithmetic.extended".to_owned(), "core/relational.flip".to_owned()],
            }),
            GeneratorRequest::StopGenerator,
        ],
    );
    let ext_refs: Vec<&Mutant> = unwrap_generation(&ext[0]).mutants.iter().collect();
    let ext_ops = group_by_operator(&ext_refs);
    assert_eq!(ext_ops["core/arithmetic.extended"], BTreeSet::from([("+", "*"), ("-", "*"), ("*", "+"), ("%", "/")]));
    assert_eq!(ext_ops["core/relational.flip"], BTreeSet::from([("<", ">"), (">", "<"), ("<=", ">="), (">=", "<=")]));

    // [MODEL-MUTANT-ID]: line shift, new declaration above, and unrelated comments between/after
    // declarations keep all mutant IDs identical.
    let commented = DEFAULT_OSP.replace("\nfn cmp", "\n// unrelated comment before cmp   \n// second comment\nfn cmp");
    let shifted = format!("\n\nfn added(z: int) -> int = z\n\n{commented}\n// trailing eof comment\n");
    assert!(fs::write(proj.path().join("default.osp"), &shifted).is_ok());
    let shifted_rep = call_ospreyast(
        &compiler,
        &["--flavor", "default"],
        WireProtocol::Json,
        &[
            GeneratorRequest::Generate(GenerateJob {
                root: proj.as_str(),
                files: vec![file_entry("default.osp", shifted.as_bytes(), "osprey")],
                operator_ids: vec![],
            }),
            GeneratorRequest::StopGenerator,
        ],
    );
    let shifted_ids: Vec<&str> = unwrap_generation(&shifted_rep[0]).mutants.iter().map(|m| m.id.as_str()).collect();
    let orig_ids: Vec<&str> = osp_muts.iter().map(|m| m.id.as_str()).collect();
    assert_eq!(orig_ids, shifted_ids);
}

#[test]
fn safety_refusals_bad_cli_and_compiler_faults() {
    let compiler = pinned_osprey();
    let ok_osp = b"fn f(a: int, b: int) -> int = a + b\n";
    let broken_osp = b"fn broken( = 1 +\n";
    let unused_sup = b"// mutantkit: ignore logical -- never matches\nfn f(a: int) -> int = a + 1\n";
    let bad_utf8: &[u8] = &[0xff, 0xfe, 0x00, b'+'];
    let proj = ScratchDir::create(
        "refusals",
        &[
            ("ok.osp", ok_osp),
            ("broken.osp", broken_osp),
            ("unused.osp", unused_sup),
            ("bad_utf8.osp", bad_utf8),
            ("sample.py", PY_SRC.as_bytes()),
            ("sample.ts", TS_SRC.as_bytes()),
            ("sample.dart", DART_INT_SRC.as_bytes()),
        ],
    );
    let root = proj.as_str();
    let cases: Vec<(&Path, &str, &str, &str, String, &str)> = vec![
        (&compiler, "/nonexistent-mk-ospast-root", "ok.osp", "osprey", sha256_hex(ok_osp), "invalid project root"),
        (&compiler, &root, "../escape.osp", "osprey", sha256_hex(ok_osp), "escapes"),
        (&compiler, &root, "/etc/hosts", "osprey", sha256_hex(ok_osp), "escapes"),
        (&compiler, &root, "ok.osp", "osprey", "0".repeat(64), "hash mismatch"),
        (&compiler, &root, "missing.osp", "osprey", sha256_hex(ok_osp), "cannot open"),
        (&compiler, &root, "bad_utf8.osp", "osprey", sha256_hex(bad_utf8), "UTF-8"),
        (&compiler, &root, "broken.osp", "osprey", sha256_hex(broken_osp), "syntax error"),
        (&compiler, &root, "unused.osp", "osprey", sha256_hex(unused_sup), "unused suppression"),
        (&compiler, &root, "sample.py", "python", sha256_hex(PY_SRC.as_bytes()), "unsupported language"),
        (&compiler, &root, "sample.ts", "typescript", sha256_hex(TS_SRC.as_bytes()), "unsupported language"),
        (&compiler, &root, "sample.dart", "dart", sha256_hex(DART_INT_SRC.as_bytes()), "unsupported language"),
        (Path::new("/nonexistent-osprey-bin-xyz"), &root, "ok.osp", "osprey", sha256_hex(ok_osp), "failed to run compiler"),
    ];
    for (comp, r, rel, lang, hash, needle) in cases {
        let rep = call_ospreyast(
            comp,
            &[],
            WireProtocol::Json,
            &[
                GeneratorRequest::Generate(GenerateJob {
                    root: r.to_owned(),
                    files: vec![SourceFile { path: rel.to_owned(), content_hash: hash, language: lang.to_owned() }],
                    operator_ids: vec![],
                }),
                GeneratorRequest::StopGenerator,
            ],
        );
        assert!(matches!(rep.first(), Some(GeneratorReply::GeneratorRefused(m)) if m.contains(needle)), "{rel}: {rep:?}");
    }

    #[cfg(unix)]
    check_unix_refusals(&compiler, proj.path(), &root, ok_osp);

    // Duplicate entries in GenerateJob.files (exact and canonical alias) are refused.
    let dup_rep = call_ospreyast(
        &compiler,
        &[],
        WireProtocol::Json,
        &[
            GeneratorRequest::Generate(GenerateJob {
                root: root.clone(),
                files: vec![file_entry("ok.osp", ok_osp, "osprey"), file_entry("./ok.osp", ok_osp, "osprey")],
                operator_ids: vec![],
            }),
            GeneratorRequest::StopGenerator,
        ],
    );
    assert!(matches!(dup_rep.first(), Some(GeneratorReply::GeneratorRefused(m)) if m.contains("duplicate file")));

    let bad_cli: &[&[&str]] = &[
        &[],
        &["--compiler"],
        &["--compiler", "x", "--flavor"],
        &["--compiler", "x", "--flavor", "cobol"],
        &["--compiler", "x", "--flavor", "python"],
        &["--compiler", "x", "--flavor", "typescript"],
        &["--compiler", "x", "--flavor", "dart"],
        &["--compiler", "x", "--protocol"],
        &["--compiler", "x", "--protocol", "xml"],
        &["--unknown"],
    ];
    for &argv in bad_cli {
        let exit = Command::new(env!("CARGO_BIN_EXE_mutantkit-ospreyast")).args(argv).output();
        assert!(exit.is_ok_and(|o| !o.status.success()), "expected CLI failure for {argv:?}");
    }
}

#[cfg(unix)]
fn check_unix_refusals(compiler: &Path, proj_dir: &Path, root: &str, ok_osp: &[u8]) {
    use std::os::unix::fs::PermissionsExt;
    let outside = ScratchDir::create("outside", &[("secret.osp", ok_osp)]);
    assert!(std::os::unix::fs::symlink(outside.path().join("secret.osp"), proj_dir.join("link.osp")).is_ok());
    let run_one = |comp: &Path, rel: &str| {
        call_ospreyast(
            comp,
            &[],
            WireProtocol::Json,
            &[
                GeneratorRequest::Generate(GenerateJob {
                    root: root.to_owned(),
                    files: vec![file_entry(rel, ok_osp, "osprey")],
                    operator_ids: vec![],
                }),
                GeneratorRequest::StopGenerator,
            ],
        )
    };
    assert!(matches!(run_one(compiler, "link.osp").first(), Some(GeneratorReply::GeneratorRefused(m)) if m.contains("symlink")));
    let write_mock = |name: &str, body: &str| -> PathBuf {
        let p = proj_dir.join(name);
        assert!(fs::write(&p, format!("#!/bin/sh\n{body}\n")).is_ok());
        assert!(fs::set_permissions(&p, fs::Permissions::from_mode(0o755)).is_ok());
        p
    };
    for (name, body, needle) in [
        ("mock_bad_json.sh", "printf 'not-json'", "invalid --ast-json"),
        ("mock_no_prog.sh", "printf '{\"comments\":[]}'", "missing 'program'"),
    ] {
        let mock = write_mock(name, body);
        assert!(matches!(run_one(&mock, "ok.osp").first(), Some(GeneratorReply::GeneratorRefused(m)) if m.contains(needle)));
    }
    let oob = write_mock(
        "mock_oob.sh",
        "printf '{\"program\":{\"statements\":[{\"kind\":\"Binary\",\"op\":\"+\",\"position\":{\"line\":999,\"column\":0}},{\"kind\":\"Binary\",\"op\":\"+\",\"position\":{\"line\":1,\"column\":0}}]},\"comments\":[]}'",
    );
    assert_eq!(unwrap_generation(&run_one(&oob, "ok.osp")[0]).mutants.len(), 0);
}
