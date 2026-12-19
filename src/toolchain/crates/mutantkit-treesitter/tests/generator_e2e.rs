//! End-to-end tests driving the compiled `mutantkit-treesitter` program plugin over stdin/stdout
//! (`[GENERATOR-CONTRACT]`, `[GENERATOR-CAPS]`, `[GENERATOR-TREESITTER]`, `[FILTER-ARID]`,
//! `[FILTER-SUPPRESS]`, `[FILTER-EQUIV-RULES]`, `[SAFETY-INPUT]`, `[PROTOCOL-FRAMING]`).

use std::collections::HashSet;
use std::fmt::Write as _;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use mutantkit_model::{
    GenerateJob, Generation, GeneratorReply, GeneratorRequest, MODEL_VERSION, SkipReason, SourceFile, Twin,
    WeaveJob, decode_json_line, decode_tdbin, encode_json_line, encode_tdbin,
};
use mutantkit_treesitter::{GeneratorEngine, WireProtocol, load_pack, serve_stream};
use sha2::{Digest, Sha256};

fn python_pack_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../../packs/python")
}

fn sha256_hex(text: &str) -> String {
    let mut hex = String::with_capacity(64);
    for b in Sha256::digest(text.as_bytes()) {
        let _ = write!(hex, "{b:02x}");
    }
    hex
}

fn make_temp_project(label: &str, files: &[(&str, &str)]) -> Option<PathBuf> {
    let dir = std::env::temp_dir().join(format!("mk-ts-{label}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).ok()?;
    for (rel, body) in files {
        let full = dir.join(rel);
        if let Some(parent) = full.parent() {
            fs::create_dir_all(parent).ok()?;
        }
        fs::write(&full, body).ok()?;
    }
    Some(dir)
}

fn send_and_read(
    protocol: WireProtocol,
    mut stdin: impl Write,
    mut stdout: impl Read,
    requests: &[GeneratorRequest],
) -> Result<Vec<GeneratorReply>, String> {
    let mut replies = Vec::new();
    match protocol {
        WireProtocol::Json => {
            for req in requests {
                let line = encode_json_line("GeneratorRequest", req).map_err(|e| e.to_string())?;
                writeln!(stdin, "{line}").map_err(|e| e.to_string())?;
            }
            drop(stdin);
            for line in BufReader::new(stdout).lines() {
                let text = line.map_err(|e| e.to_string())?;
                replies.push(decode_json_line("GeneratorReply", &text).map_err(|e| e.to_string())?);
            }
        }
        WireProtocol::Tdbin => {
            for req in requests {
                let bytes = encode_tdbin("GeneratorRequest", req).map_err(|e| e.to_string())?;
                let len = u32::try_from(bytes.len()).map_err(|_| "frame overflow")?;
                stdin.write_all(&len.to_be_bytes()).map_err(|e| e.to_string())?;
                stdin.write_all(&bytes).map_err(|e| e.to_string())?;
            }
            drop(stdin);
            let mut hdr = [0u8; 4];
            while stdout.read_exact(&mut hdr).is_ok() {
                let mut buf = vec![0u8; u32::from_be_bytes(hdr) as usize];
                stdout.read_exact(&mut buf).map_err(|e| e.to_string())?;
                replies.push(decode_tdbin("GeneratorReply", &buf).map_err(|e| e.to_string())?);
            }
        }
    }
    Ok(replies)
}

fn run_plugin(
    pack: &Path,
    protocol: WireProtocol,
    requests: &[GeneratorRequest],
) -> Result<Vec<GeneratorReply>, String> {
    let proto_arg = match protocol {
        WireProtocol::Json => "json",
        WireProtocol::Tdbin => "tdbin",
    };
    let mut child = Command::new(env!("CARGO_BIN_EXE_mutantkit-treesitter"))
        .args(["--pack", &pack.to_string_lossy(), "--protocol", proto_arg])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("spawn plugin: {e}"))?;
    let stdin = child.stdin.take().ok_or("missing stdin")?;
    let stdout = child.stdout.take().ok_or("missing stdout")?;
    let replies = send_and_read(protocol, stdin, stdout, requests)?;
    let status = child.wait().map_err(|e| e.to_string())?;
    if !status.success() {
        return Err(format!("plugin exited {status}"));
    }
    Ok(replies)
}

fn assert_refused(engine: &GeneratorEngine, root: &str, path: &str, hash: String, needle: &str) {
    let reply = engine.generate(&GenerateJob {
        root: root.to_owned(),
        files: vec![SourceFile {
            path: path.to_owned(),
            content_hash: hash,
            language: "python".to_owned(),
        }],
        operator_ids: vec![],
    });
    assert!(
        matches!(&reply, GeneratorReply::GeneratorRefused(msg) if msg.contains(needle)),
        "expected GeneratorRefused containing '{needle}', got {reply:?}"
    );
}

const SAMPLE_SRC: &str = r#"import logging

def check(a, b, flag):
    logging.info("checking")
    print(a)
    if a < b and not flag:
        total = a + b
        notify(total)
        # mutantkit: ignore core/literal.boolean -- intentional sentinel
        return True
    same = a == a
    if False:
        same = a - b
    return -b if same else False

def gen():
    if False:
        notify((yield))
    return 1
"#;

#[test]
fn plugin_json_and_tdbin_conformance_and_filters() {
    let Some(proj) = make_temp_project("conform", &[("src/calc.py", SAMPLE_SRC)]) else {
        assert_eq!(0, 1, "failed to create temp fixture");
        return;
    };
    let sf = SourceFile {
        path: "src/calc.py".to_owned(),
        content_hash: sha256_hex(SAMPLE_SRC),
        language: "python".to_owned(),
    };
    let job = GenerateJob {
        root: proj.to_string_lossy().into_owned(),
        files: vec![sf.clone()],
        operator_ids: vec![],
    };
    let reqs = vec![
        GeneratorRequest::DescribeGenerator,
        GeneratorRequest::Generate(job.clone()),
        GeneratorRequest::Generate(job),
        GeneratorRequest::Weave(WeaveJob {
            root: proj.to_string_lossy().into_owned(),
            file: sf,
            mutant_ids: vec![],
        }),
        GeneratorRequest::StopGenerator,
    ];

    let (Ok(jr), Ok(tr)) = (
        run_plugin(&python_pack_dir(), WireProtocol::Json, &reqs),
        run_plugin(&python_pack_dir(), WireProtocol::Tdbin, &reqs),
    ) else {
        assert_eq!(0, 1, "plugin invocation failed");
        return;
    };
    assert_eq!(jr, tr, "JSON and tdbin replies must match");
    assert_eq!(jr.len(), 4);

    if let GeneratorReply::GeneratorDescribed(info) = &jr[0] {
        assert_eq!(info.model_version, MODEL_VERSION);
        assert_eq!(info.languages, vec!["python"]);
        assert_eq!(info.suffixes, vec![".py"]);
        assert!(info.operators.len() >= 8);
        assert!(!info.schemata);
    } else {
        assert_eq!(0, 1, "expected GeneratorDescribed");
    }

    assert_eq!(jr[1], jr[2], "determinism: two runs must match exactly");
    assert!(matches!(jr[3], GeneratorReply::GeneratorRefused(_)));

    if let GeneratorReply::Generated(generated) = &jr[1] {
        assert!(generated.mutants.len() >= 10, "expected >= 10 active mutants");
        let mut seen = HashSet::new();
        for m in &generated.mutants {
            let start = usize::try_from(m.span.start_byte).unwrap_or(0);
            let end = usize::try_from(m.span.end_byte).unwrap_or(0);
            assert_eq!(SAMPLE_SRC.get(start..end), Some(m.original.as_str()));
            assert!(seen.insert((m.span.start_byte, m.span.end_byte, m.replacement.clone())));
            assert_eq!(m.id.len(), 16);
        }
        assert!(generated.skipped.iter().any(|s| matches!(&s.reason, SkipReason::Arid(r) if r == "logging-call")));
        assert!(generated.skipped.iter().any(|s| matches!(&s.reason, SkipReason::Suppressed(sup) if sup.reason == "intentional sentinel")));
        // [SCORE-HONEST] `a == a` -> `a != a` turns True into False: killable, so it stays active
        assert!(generated.mutants.iter().any(|m| m.original == "==" && m.replacement == "!="));
        // [FILTER-EQUIV-RULES] only code that never runs is equivalent: the `if False:` body
        let equivalent: Vec<_> = generated
            .skipped
            .iter()
            .filter(|s| matches!(&s.reason, SkipReason::Equivalent(Twin { mutant_id: None })))
            .map(|s| (s.mutant.original.as_str(), s.mutant.replacement.as_str(), s.mutant.span.start_line))
            .collect();
        assert_eq!(equivalent, vec![("-", "+", 13)]);
        // [SCORE-HONEST] removing a `yield` makes `gen` a plain function, even when the yield never runs
        assert!(generated.mutants.iter().any(|m| m.original == "notify((yield))" && m.replacement == "pass"));
    } else {
        assert_eq!(0, 1, "expected Generated");
    }

    let shifted = format!("\n\n\n\n\n{SAMPLE_SRC}");
    let _ = fs::write(proj.join("src/calc.py"), &shifted);
    let shifted_req = vec![
        GeneratorRequest::Generate(GenerateJob {
            root: proj.to_string_lossy().into_owned(),
            files: vec![SourceFile {
                path: "src/calc.py".to_owned(),
                content_hash: sha256_hex(&shifted),
                language: "python".to_owned(),
            }],
            operator_ids: vec![],
        }),
        GeneratorRequest::StopGenerator,
    ];
    if let (Ok(sr), GeneratorReply::Generated(g1)) = (
        run_plugin(&python_pack_dir(), WireProtocol::Json, &shifted_req),
        &jr[1],
    ) && let Some(GeneratorReply::Generated(g2)) = sr.first()
    {
        assert!(g1.mutants.iter().map(|m| &m.id).eq(g2.mutants.iter().map(|m| &m.id)));
    }
    let _ = fs::remove_dir_all(&proj);
}

#[test]
fn refuses_bad_hash_escape_path_suppressions_and_bad_cli() {
    let Ok(pack) = load_pack(&python_pack_dir()) else {
        assert_eq!(0, 1, "python pack failed to load");
        return;
    };
    let engine = GeneratorEngine::new(vec![pack]);
    let no_reason = "def f(x):\n    return x + 1  # mutantkit: ignore arithmetic\n";
    let empty_reason = "def f(x):\n    return x + 1  # mutantkit: ignore arithmetic --   \n";
    let unused = "def f(x):\n    return x + 1  # mutantkit: ignore logical -- never hits\n";
    let filtered = "# mutantkit: ignore all -- whole next line\n\ndef f(x):\n    return x + 1  # mutantkit: ignore arithmetic -- ok\n";
    let Some(proj) = make_temp_project(
        "refuse",
        &[
            ("ok.py", "def f(x):\n    return x + 1\n"),
            ("no_reason.py", no_reason),
            ("empty_reason.py", empty_reason),
            ("unused.py", unused),
            ("filtered.py", filtered),
            ("bad.toml", "not valid toml [[["),
            ("bad_suffix/operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['py']\ncomment_prefix='#'\nenclosing_query='q.scm'\n"),
            ("bad_grammar/operators.toml", "[pack]\nlanguage='x'\ngrammar='unknown'\nsuffixes=['.x']\ncomment_prefix='#'\nenclosing_query='q.scm'\n"),
            ("bad_query/operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='q.scm'\n"),
            ("bad_query/q.scm", "(not_a_valid_query"),
            ("bad_capture/operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='q.scm'\n[[operator]]\nid='core/a'\ncategory='Arithmetic'\nreport_name='A'\nsummary='s'\nquery='q.scm'\ncapture='missing'\n"),
            ("bad_capture/q.scm", "(identifier) @id"),
            ("dup_op/operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='q.scm'\n[[operator]]\nid='core/a'\ncategory='Arithmetic'\nreport_name='A'\nsummary='s'\nquery='q.scm'\ncapture='id'\n[[operator]]\nid='core/a'\ncategory='Arithmetic'\nreport_name='A'\nsummary='s'\nquery='q.scm'\ncapture='id'\n"),
            ("dup_op/q.scm", "(identifier) @id"),
            ("bad_toml/operators.toml", "[[[ invalid"),
            ("escape_query/operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='../dup_op/q.scm'\n"),
            ("abs_query/operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='/etc/hosts'\n"),
        ],
    ) else {
        assert_eq!(0, 1, "temp project failed");
        return;
    };
    let root = proj.to_string_lossy().into_owned();

    assert_refused(&engine, &root, "ok.py", "0".repeat(64), "hash mismatch");
    assert_refused(&engine, &root, "../outside.py", "0".repeat(64), "escapes");
    assert_refused(&engine, &root, "no_reason.py", sha256_hex(no_reason), "mandatory");
    assert_refused(&engine, &root, "empty_reason.py", sha256_hex(empty_reason), "requires both");
    assert_refused(&engine, &root, "unused.py", sha256_hex(unused), "unused suppression");
    assert_refused(&engine, "/nonexistent-mk-root-xyz", "ok.py", "0".repeat(64), "invalid project root");
    let unknown_lang = engine.generate(&GenerateJob {
        root: root.clone(),
        files: vec![SourceFile {
            path: "ok.unknown".to_owned(),
            content_hash: "0".repeat(64),
            language: "unknown".to_owned(),
        }],
        operator_ids: vec![],
    });
    assert!(matches!(unknown_lang, GeneratorReply::GeneratorRefused(msg) if msg.contains("no loaded pack")));

    // Explicit operator filter + inline trailing suppression by class name
    let filtered_ok = "def f(x):\n    return x + 1  # mutantkit: ignore arithmetic -- ok\n";
    let _ = fs::write(proj.join("filtered.py"), filtered_ok);
    let only_arith = engine.generate(&GenerateJob {
        root: root.clone(),
        files: vec![SourceFile {
            path: "filtered.py".to_owned(),
            content_hash: sha256_hex(filtered_ok),
            language: "python".to_owned(),
        }],
        operator_ids: vec!["core/arithmetic.swap".to_owned()],
    });
    assert!(matches!(only_arith, GeneratorReply::Generated(g) if g.mutants.is_empty() && g.skipped.len() == 1));

    // Malformed JSON and tdbin frames on stream return GeneratorRefused cleanly
    let mut json_out = Vec::new();
    assert!(serve_stream(&engine, WireProtocol::Json, &b"\n{broken\n\"StopGenerator\"\n"[..], &mut json_out).is_ok());
    assert!(String::from_utf8_lossy(&json_out).contains("GeneratorRefused"));
    let mut bin_out = Vec::new();
    let bad_tdbin = [0u8, 0, 0, 3, 0xff, 0xff, 0xff];
    assert!(serve_stream(&engine, WireProtocol::Tdbin, &bad_tdbin[..], &mut bin_out).is_ok());
    assert!(bin_out.len() > 4);
    assert!(serve_stream(&engine, WireProtocol::Tdbin, &[0u8, 0, 0, 10, 1][..], &mut bin_out).is_err());

    // Invalid pack directories + PackError Display + invalid CLI flags fail cleanly
    for bad_dir in ["", "bad_toml", "bad_suffix", "bad_grammar", "bad_query", "bad_capture", "dup_op", "escape_query", "abs_query"] {
        let err = load_pack(&proj.join(bad_dir));
        assert!(err.is_err(), "expected pack error for {bad_dir}");
        if let Err(e) = err {
            assert_ne!(e.to_string(), "");
            if bad_dir.ends_with("_query") && bad_dir != "bad_query" {
                assert!(e.to_string().contains("escapes"), "expected escape error for {bad_dir}: {e}");
            }
        }
    }
    for bad_args in [&[][..], &["--unknown"][..], &["--pack"][..], &["--protocol"][..], &["--protocol", "xml"][..]] {
        let status = Command::new(env!("CARGO_BIN_EXE_mutantkit-treesitter"))
            .args(bad_args)
            .status();
        assert!(status.is_ok_and(|s| !s.success()));
    }

    let _ = fs::remove_dir_all(&proj);
}

fn generate_one(engine: &GeneratorEngine, label: &str, source: &str) -> Option<Generation> {
    let proj = make_temp_project(label, &[("m.py", source)])?;
    let job = GenerateJob {
        root: proj.to_string_lossy().into_owned(),
        files: vec![SourceFile { path: "m.py".to_owned(), content_hash: sha256_hex(source), language: "python".to_owned() }],
        operator_ids: vec!["core/arithmetic.swap".to_owned()],
    };
    let reply = engine.generate(&job);
    let _ = fs::remove_dir_all(&proj);
    match reply {
        GeneratorReply::Generated(generated) => Some(generated),
        _ => None,
    }
}

fn generated_ids(engine: &GeneratorEngine, label: &str, source: &str) -> Vec<(String, String, i64)> {
    generate_one(engine, label, source)
        .map_or_else(Vec::new, |g| g.mutants.into_iter().map(|m| (m.original, m.id, m.span.start_line)).collect())
}

fn python_engine() -> Option<GeneratorEngine> {
    load_pack(&python_pack_dir()).ok().map(|pack| GeneratorEngine::new(vec![pack]))
}

/// [FILTER-SUPPRESS] only a comment suppresses: a directive inside a string is text.
#[test]
fn suppression_only_from_comments() {
    let Some(engine) = python_engine() else {
        assert_eq!(0, 1, "python pack failed to load");
        return;
    };
    let source = "a = 1 + 2; s = \"# mutantkit: ignore all -- in a string\"\nb = \"#\" + c  # mutantkit: ignore all -- a real comment\nd = 4 - 5\n";
    let Some(generated) = generate_one(&engine, "suppress-strings", source) else {
        assert_eq!(0, 1, "generation refused");
        return;
    };
    let active: Vec<_> = generated.mutants.iter().map(|m| (m.original.as_str(), m.span.start_line)).collect();
    assert_eq!(active, vec![("+", 1), ("-", 3)]);
    let suppressed: Vec<_> = generated
        .skipped
        .iter()
        .map(|s| (s.mutant.span.start_line, matches!(&s.reason, SkipReason::Suppressed(sup) if sup.reason == "a real comment")))
        .collect();
    assert_eq!(suppressed, vec![(2, true)]);
    let only_string = "a = 1 + 2; s = \"# mutantkit: ignore all -- in a string\"\n";
    assert!(generate_one(&engine, "suppress-only-string", only_string).is_some_and(|g| g.skipped.is_empty() && g.mutants.len() == 1));
}

/// [MODEL-MUTANT-ID] code moving up or down a file keeps its ids, at module level too.
#[test]
fn module_level_ids_survive_unrelated_edits() {
    let Some(engine) = python_engine() else {
        assert_eq!(0, 1, "python pack failed to load");
        return;
    };
    let before = generated_ids(&engine, "ids-before", "x = 1 + 2\ndef f(a):\n    return a * 3\n");
    let after = generated_ids(&engine, "ids-after", "import os\n\nx = 1 + 2\ndef f(a):\n    return a * 3\ny = 4\nz = 5 % 6\n");
    assert_eq!(before.len(), 2);
    assert_eq!(after.len(), 3);
    for ((orig_b, id_b, line_b), (orig_a, id_a, line_a)) in before.iter().zip(&after) {
        assert_eq!(orig_b, orig_a);
        assert_eq!(id_b, id_a, "id of `{orig_b}` changed after an unrelated edit");
        assert_eq!(line_a - line_b, 2, "the edit moved `{orig_b}` down two lines");
    }
    let distinct: HashSet<_> = after.iter().map(|(_, id, _)| id).collect();
    assert_eq!(distinct.len(), 3);
}
