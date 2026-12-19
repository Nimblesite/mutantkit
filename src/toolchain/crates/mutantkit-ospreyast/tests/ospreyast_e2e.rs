//! End-to-end tests driving the compiled `mutantkit-ospreyast` program plugin with the real pinned
//! Osprey compiler across all flavors, wire protocols, safety refusals, and error paths
//! (`[GENERATOR-OSPREY]`, `[GENERATOR-CONTRACT]`, `[GENERATOR-CAPS]`, `[OPERATOR-DEFAULT-SET]`,
//! `[MODEL-MUTANT-ID]`, `[FILTER-SUPPRESS]`, `[SAFETY-INPUT]`, `[PROTOCOL-FRAMING]`).

mod common;

use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use common::{
    ScratchDir, WireProtocol, assert_all_default_ops, call_ospreyast, check_spans_and_parse,
    file_entry, group_by_operator, partition_by_file, pinned_osprey, sha256_hex, unwrap_generation,
};
use mutantkit_model::{
    GenerateJob, GeneratorReply, GeneratorRequest, MODEL_VERSION, Mutant, SkipReason, SourceFile,
    WeaveJob,
};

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

    assert_all_default_ops(osp_muts, "default.osp");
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
