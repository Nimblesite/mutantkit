//! End-to-end regression tests for issues #17–#23 (`[SCORE-HONEST]`, `[FILTER-EQUIV-RULES]`,
//! `[MODEL-MUTANT-ID]`, `[OPERATOR-DEFAULT-SET]`, `[CONFORM-SUITE]`, `[PROTOCOL-FRAMING]`,
//! `[SAFETY-INPUT]`, `[FILTER-SUPPRESS]`).

mod common;

use std::collections::HashSet;
use std::fs;
use std::io::Write as _;
use std::process::{Command, Stdio};

use common::{generate_one, make_temp_project, pack_dir};
use mutantkit_model::{Generation, GeneratorReply, GeneratorRequest, SkipReason};
use mutantkit_treesitter::WireProtocol;

fn gen_python(label: &str, src: &str, ops: &[&str]) -> GeneratorReply {
    let Some(dir) = make_temp_project(label, &[("m.py", src)]) else {
        return GeneratorReply::GeneratorRefused("temp dir failed".to_owned());
    };
    let reply = generate_one(&pack_dir("python"), &dir, "m.py", src.as_bytes(), "python", ops);
    let _ = fs::remove_dir_all(&dir);
    reply
}

fn expect_generated(reply: GeneratorReply) -> Generation {
    match reply {
        GeneratorReply::Generated(g) => g,
        other => {
            assert_eq!(format!("{other:?}"), "Generated(..)");
            Generation { mutants: vec![], skipped: vec![] }
        }
    }
}

/// Issue #17: walrus (`:=`), `super()`, `__class__`, `global`, `nonlocal` inside `if False:`
/// have compile-time scope effects in Python and must NOT be marked Equivalent.
#[test]
fn issue_17_python_unreachable_scope_effects_stay_active() {
    let src = "\
x = 42
def walrus_call():
    if False:
        notify(x := 1)
    return x

def walrus_cond():
    if False:
        if (x := 1):
            pass
    return x

class Child:
    def method(self):
        if False:
            super()
        return 1

def still_dead(a, b):
    if False:
        y = a - b
    return a
";
    let generated = expect_generated(gen_python("i17", src, &[]));
    assert!(generated.mutants.iter().any(|m| m.original == "notify(x := 1)" && m.replacement == "pass"));
    assert!(generated.mutants.iter().any(|m| m.original == "(x := 1)" && m.replacement == "True"));
    assert!(generated.mutants.iter().any(|m| m.original == "super()" && m.replacement == "pass"));
    assert!(!generated.skipped.iter().any(|s| s.mutant.original.contains(":=") || s.mutant.original.contains("super")));
    assert!(generated.skipped.iter().any(|s| {
        s.mutant.original == "-"
            && s.mutant.replacement == "+"
            && matches!(s.reason, SkipReason::Equivalent(_))
    }));
}

/// Issue #18: distinct declarations whose whitespace-collapsed text matches must receive
/// distinct occurrence numbers and unique mutant IDs (`[MODEL-MUTANT-ID]`).
#[test]
fn issue_18_unique_ids_when_enclosing_whitespace_differs() {
    let nested = "\
class A:
    def f(self, x):
        return x + 1

class B:
    class Inner:
        def f(self, x):
            return x + 1
";
    let g1 = expect_generated(gen_python("i18-nested", nested, &["core/arithmetic.swap"]));
    assert_eq!(g1.mutants.len(), 2);
    assert_ne!(g1.mutants[0].id, g1.mutants[1].id);

    let top = "x = 1 + 2\nx = 1 +  2\nx = 1 +\t2\n";
    let g2 = expect_generated(gen_python("i18-top", top, &["core/arithmetic.swap"]));
    assert_eq!(g2.mutants.len(), 3);
    let ids: HashSet<&str> = g2.mutants.iter().map(|m| m.id.as_str()).collect();
    assert_eq!(ids.len(), 3, "mutants differing only in whitespace must get distinct IDs");
}

/// Issue #19: single-pass template rendering must never re-substitute placeholder syntax
/// that appeared inside captured source text.
#[test]
fn issue_19_template_rendering_is_single_pass() {
    let cases = [
        ("def f(whole):\n    return not {whole}\n", "not {whole}", "{whole}"),
        ("def f(whole):\n    return -len({whole})\n", "-len({whole})", "len({whole})"),
        ("def f(whole):\n    return not (1, {whole})\n", "not (1, {whole})", "(1, {whole})"),
    ];
    for (idx, (src, orig, repl)) in cases.iter().enumerate() {
        let g = expect_generated(gen_python(&format!("i19-{idx}"), src, &["core/unary.remove"]));
        let pairs: Vec<_> = g.mutants.iter().map(|m| (m.original.as_str(), m.replacement.as_str())).collect();
        assert_eq!(pairs, vec![(*orig, *repl)], "case {idx}: {src}");
    }
}

/// Issue #20: splicing must separate adjacent word/keyword tokens so `return-x` becomes
/// `return x`, `not-x` becomes `not x`, and `if(a < b):` produces `if True:`/`if False:`.
#[test]
fn issue_20_splice_separates_adjacent_word_tokens() {
    let cases: &[(&str, &str, &str, &[&str])] = &[
        ("i20-ret", "def f(x):\n    return-x\n", "core/unary.remove", &["def f(x):\n    return x\n"]),
        ("i20-not", "def f(x):\n    return not-x\n", "core/unary.remove", &["def f(x):\n    return not x\n"]),
        ("i20-if", "def f(a, b):\n    if(a < b):\n        return 1\n    return 0\n", "core/conditional.force", &["if True:", "if False:"]),
    ];
    for &(label, src, op, needles) in cases {
        let g = expect_generated(gen_python(label, src, &[op]));
        let spliced: Vec<String> = g
            .mutants
            .iter()
            .map(|m| {
                let s = usize::try_from(m.span.start_byte).unwrap_or(0);
                let e = usize::try_from(m.span.end_byte).unwrap_or(0);
                format!("{}{}{}", &src[..s], m.replacement, &src[e..])
            })
            .collect();
        for needle in needles {
            assert!(spliced.iter().any(|o| o.contains(needle)), "{label}: missing {needle:?} in {spliced:?}");
        }
    }
}

/// Issue #21: truncated 1-3 byte tdbin headers must fail (not silent EOF) and oversized frame
/// lengths must be rejected before allocating payload memory (`[PROTOCOL-FRAMING]`, `[SAFETY-INPUT]`).
#[test]
fn issue_21_tdbin_rejects_truncated_headers_and_oversized_frames() {
    let run_raw = |bytes: &[u8]| -> (bool, String) {
        let child = Command::new(env!("CARGO_BIN_EXE_mutantkit-treesitter"))
            .args(["--pack", &pack_dir("python").to_string_lossy(), "--protocol", "tdbin"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .ok();
        let Some(mut child) = child else {
            return (false, String::new());
        };
        if let Some(mut stdin) = child.stdin.take() {
            let _ = stdin.write_all(bytes);
        }
        child.wait_with_output().map_or((false, String::new()), |o| {
            (o.status.success(), String::from_utf8_lossy(&o.stderr).into_owned())
        })
    };
    assert!(run_raw(&[]).0, "clean 0-byte EOF must succeed");
    for truncated in [&[0u8][..], &[0u8, 0][..], &[0u8, 0, 5][..]] {
        let (ok, err) = run_raw(truncated);
        assert!(!ok && err.contains("truncated"), "expected truncated error for {truncated:?}, got ok={ok} err={err}");
    }
    let (ok, err) = run_raw(&0xFFFF_FFFFu32.to_be_bytes());
    assert!(!ok && err.contains("exceeds maximum"), "expected max frame error, got ok={ok} err={err}");
}

/// Issue #22: an input file with a syntax error must be refused via `GeneratorRefused` naming
/// the file rather than silently returning 0 mutants (`[SCORE-HONEST]`, `[MODEL-SKIP]`).
#[test]
fn issue_22_syntax_error_input_is_refused() {
    let broken = "def good(a, b):\n    return a + b\n\ndef broken(:\n    pass\n";
    let reply = gen_python("i22-broken", broken, &[]);
    assert!(
        matches!(&reply, GeneratorReply::GeneratorRefused(msg) if msg.contains("m.py") && msg.contains("syntax error")),
        "expected GeneratorRefused naming m.py, got {reply:?}"
    );
}

/// Issue #23: stacked standalone suppressions, comment-separated directives, multiline trailing
/// suppressions, and whitespace requirement after `mutantkit: ignore` (`[FILTER-SUPPRESS]`).
#[test]
fn issue_23_suppression_stacked_multiline_and_whitespace() {
    let stacked = "\
# mutantkit: ignore core/arithmetic.swap -- r1
# mutantkit: ignore core/relational.boundary -- r2
if a + b < c:
    pass
";
    let g1 = expect_generated(gen_python("i23-stack", stacked, &[]));
    assert!(g1.skipped.iter().any(|s| s.mutant.operator_id == "core/arithmetic.swap"));
    assert!(g1.skipped.iter().any(|s| s.mutant.operator_id == "core/relational.boundary"));

    let sep = "# mutantkit: ignore core/arithmetic.swap -- r1\n# helper note\nx = a + b\n";
    let g2 = expect_generated(gen_python("i23-sep", sep, &["core/arithmetic.swap"]));
    assert!(g2.mutants.is_empty() && g2.skipped.len() == 1);

    let multi = "notify(\n    a,\n    b,\n)  # mutantkit: ignore core/call.remove -- ok\n";
    let g3 = expect_generated(gen_python("i23-multi", multi, &["core/call.remove"]));
    assert!(g3.mutants.is_empty() && g3.skipped.len() == 1);

    let glued = "x = 1 + 2  # mutantkit: ignoreall -- oops\n";
    let g4 = expect_generated(gen_python("i23-glued", glued, &["core/arithmetic.swap"]));
    assert_eq!(g4.mutants.len(), 1, "ignoreall without whitespace must not suppress");
    assert_eq!(g4.skipped.len(), 0);

    let eof_sup = "x = 1 + 2\n# mutantkit: ignore all -- trailing at eof\n";
    let r5 = gen_python("i23-eof", eof_sup, &["core/arithmetic.swap"]);
    assert!(matches!(r5, GeneratorReply::GeneratorRefused(m) if m.contains("unused suppression")));

    for (tag, src) in [
        ("i23-bare", "# mutantkit: ignore\nx = 1 + 2\n"),
        ("i23-bare-ws", "# mutantkit: ignore   \nx = 1 + 2\n"),
        ("i23-bare-eol", "x = 1 + 2  # mutantkit: ignore\n"),
    ] {
        let rep = gen_python(tag, src, &["core/arithmetic.swap"]);
        assert!(
            matches!(rep, GeneratorReply::GeneratorRefused(ref m) if m.contains("missing mandatory")),
            "{tag}: expected refusal, got {rep:?}"
        );
    }
}

struct FailingIo;
impl std::io::Read for FailingIo {
    fn read(&mut self, _buf: &mut [u8]) -> std::io::Result<usize> {
        Err(std::io::Error::other("read boom"))
    }
}
impl std::io::BufRead for FailingIo {
    fn fill_buf(&mut self) -> std::io::Result<&[u8]> {
        Err(std::io::Error::other("read boom"))
    }
    fn consume(&mut self, _amt: usize) {}
}
impl std::io::Write for FailingIo {
    fn write(&mut self, _buf: &[u8]) -> std::io::Result<usize> {
        Err(std::io::Error::other("write boom"))
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

struct InterruptOnce(bool);
impl std::io::Read for InterruptOnce {
    fn read(&mut self, _buf: &mut [u8]) -> std::io::Result<usize> {
        if self.0 {
            self.0 = false;
            return Err(std::io::Error::from(std::io::ErrorKind::Interrupted));
        }
        Ok(0)
    }
}
impl std::io::BufRead for InterruptOnce {
    fn fill_buf(&mut self) -> std::io::Result<&[u8]> {
        Ok(&[])
    }
    fn consume(&mut self, _amt: usize) {}
}

/// `[PROTOCOL-FRAMING]`: clean JSON EOF, read errors, and write errors return explicit `Result`.
#[test]
fn protocol_io_handles_clean_eof_and_io_errors_explicitly() {
    let Ok(pack) = mutantkit_treesitter::load_pack(&pack_dir("python")) else {
        assert_eq!(0, 1, "load python pack");
        return;
    };
    let engine = mutantkit_treesitter::GeneratorEngine::new(vec![pack]);
    let mut out = Vec::new();
    assert!(mutantkit_treesitter::serve_stream(&engine, WireProtocol::Json, &b"\"DescribeGenerator\"\n"[..], &mut out).is_ok());
    assert!(String::from_utf8_lossy(&out).contains("GeneratorDescribed"));
    assert!(mutantkit_treesitter::serve_stream(&engine, WireProtocol::Tdbin, InterruptOnce(true), &mut out).is_ok());
    assert!(mutantkit_treesitter::serve_stream(&engine, WireProtocol::Json, FailingIo, &mut out).is_err());
    assert!(mutantkit_treesitter::serve_stream(&engine, WireProtocol::Tdbin, FailingIo, &mut out).is_err());
    assert!(mutantkit_treesitter::serve_stream(&engine, WireProtocol::Json, &b"\"DescribeGenerator\"\n"[..], FailingIo).is_err());
    let tdbin_desc = mutantkit_model::encode_tdbin("GeneratorRequest", &GeneratorRequest::DescribeGenerator).unwrap_or_default();
    let mut frame = u32::try_from(tdbin_desc.len()).unwrap_or(0).to_be_bytes().to_vec();
    frame.extend_from_slice(&tdbin_desc);
    assert!(mutantkit_treesitter::serve_stream(&engine, WireProtocol::Tdbin, frame.as_slice(), FailingIo).is_err());
}

/// `[GENERATOR-CONTRACT]` `[GENERATOR-TREESITTER]`: unparseable candidates are dropped, literal
/// braces and no-op templates render safely, right-boundary tokens stay separated, and unreadable
/// pack paths fail cleanly.
#[test]
fn custom_pack_templates_invalid_mutants_and_unreadable_pack_errors() {
    let manifest = r##"
[pack]
language = "python"
grammar = "python"
suffixes = [".py"]
comment_prefix = "#"
enclosing_query = "enc.scm"

[[operator]]
id = "test/lit-brace"
category = "Literal"
report_name = "Lit"
summary = "Wrap in set"
in_default_set = true
query = "q.scm"
capture = "whole"
template = "{{{inner}}}"

[[operator]]
id = "test/noop"
category = "Literal"
report_name = "Noop"
summary = "Identity"
in_default_set = true
query = "q.scm"
capture = "whole"
template = "{whole}"

[[operator]]
id = "test/right-sep"
category = "Literal"
report_name = "Sep"
summary = "Drop parens"
in_default_set = true
query = "q.scm"
capture = "whole"
replace_with = ["x", "=== broken ==="]
"##;
    let Some(pack) = make_temp_project(
        "custom-pack",
        &[
            ("operators.toml", manifest),
            ("enc.scm", "(module (_) @e)\n"),
            ("q.scm", "(parenthesized_expression (_) @inner) @whole\n"),
            ("src/m.py", "r = (1)and True\n"),
        ],
    ) else {
        assert_eq!(0, 1, "temp custom pack failed");
        return;
    };
    let g = expect_generated(generate_one(&pack, &pack, "src/m.py", b"r = (1)and True\n", "python", &[]));
    // Invalid syntax `=== broken ===` was dropped; literal `{` + right-boundary `x ` both succeeded.
    assert!(g.mutants.iter().any(|m| m.operator_id == "test/right-sep" && m.replacement == "x "));
    assert!(g.mutants.iter().all(|m| !m.replacement.contains("broken")));
    assert!(g.mutants.iter().all(|m| m.operator_id != "test/noop"));

    // Missing pack directory, query path pointing at a directory, and missing exclude_query fail cleanly.
    assert!(mutantkit_treesitter::load_pack(&pack.join("no-such-dir")).is_err());
    let Some(dir_q) = make_temp_project(
        "dir-query",
        &[
            ("operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='qdir'\n"),
            ("qdir/keep", ""),
        ],
    ) else {
        assert_eq!(0, 1, "temp dir_q failed");
        return;
    };
    assert!(mutantkit_treesitter::load_pack(&dir_q).is_err());
    let Some(bad_ex) = make_temp_project(
        "bad-exclude-query",
        &[
            ("operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='e.scm'\n[[operator]]\nid='t/o'\ncategory='Literal'\nreport_name='L'\nsummary='s'\nquery='e.scm'\nexclude_query='missing.scm'\ncapture='e'\n"),
            ("e.scm", "(module (_) @e)\n"),
        ],
    ) else {
        assert_eq!(0, 1, "temp bad_ex failed");
        return;
    };
    assert!(mutantkit_treesitter::load_pack(&bad_ex).is_err());
    let _ = fs::remove_dir_all(&bad_ex);
    let _ = fs::remove_dir_all(&dir_q);
    let _ = fs::remove_dir_all(&pack);
}

fn assert_refused_file(root: &std::path::Path, rel: &str, bytes: &[u8], needle: &str) {
    let reply = generate_one(&pack_dir("python"), root, rel, bytes, "python", &[]);
    assert!(
        matches!(reply, GeneratorReply::GeneratorRefused(ref m) if m.contains(needle)),
        "expected refusal containing '{needle}' for {rel}"
    );
}

/// `[SAFETY-INPUT]`: symlinks escaping project root or pack root, and invalid UTF-8 sources,
/// are refused cleanly before reading or mutating anything.
#[test]
fn safety_refuses_symlink_escapes_and_invalid_utf8() {
    let Some(root) = make_temp_project("safety-root", &[("ok.py", "x = 1 + 2\n")]) else {
        assert_eq!(0, 1, "temp root failed");
        return;
    };
    let bad_bytes = [0xffu8, 0xfe, 0x00, 0x2b];
    assert!(fs::write(root.join("bad.py"), bad_bytes).is_ok());
    assert_refused_file(&root, "bad.py", &bad_bytes, "UTF-8");
    assert!(fs::create_dir_all(root.join("dir.py")).is_ok());
    assert_refused_file(&root, "dir.py", b"", "cannot read");
    assert_refused_file(&root, "missing.py", b"", "cannot open");
    assert!(fs::create_dir_all(root.join("dir-manifest/operators.toml")).is_ok());
    assert!(mutantkit_treesitter::load_pack(&root.join("dir-manifest")).is_err());

    #[cfg(unix)]
    {
        let Some(outside) = make_temp_project("safety-out", &[("secret.py", "x = 1 + 2\n"), ("q.scm", "(identifier) @id\n")]) else {
            assert_eq!(0, 1, "temp outside failed");
            return;
        };
        assert!(std::os::unix::fs::symlink(outside.join("secret.py"), root.join("link.py")).is_ok());
        assert_refused_file(&root, "link.py", b"x = 1 + 2\n", "symlink");

        // FIFOs in the project root or pack dir are refused without blocking ([SAFETY-INPUT]).
        let fifo_src = root.join("pipe.py");
        assert!(std::process::Command::new("mkfifo").arg(&fifo_src).status().is_ok_and(|s| s.success()));
        assert_refused_file(&root, "pipe.py", b"", "cannot read");
        assert!(fs::create_dir_all(root.join("fifo-pack")).is_ok());
        assert!(std::process::Command::new("mkfifo").arg(root.join("fifo-pack/operators.toml")).status().is_ok_and(|s| s.success()));
        assert!(mutantkit_treesitter::load_pack(&root.join("fifo-pack")).is_err());

        assert!(fs::create_dir_all(root.join("link-manifest")).is_ok());
        assert!(std::os::unix::fs::symlink(outside.join("q.scm"), root.join("link-manifest/operators.toml")).is_ok());
        let manifest_err = mutantkit_treesitter::load_pack(&root.join("link-manifest")).err().map_or_else(String::new, |e| e.to_string());
        assert!(manifest_err.contains("symlink"), "expected manifest symlink refusal, got: {manifest_err}");

        let Some(pack) = make_temp_project("safety-pack", &[("operators.toml", "[pack]\nlanguage='python'\ngrammar='python'\nsuffixes=['.py']\ncomment_prefix='#'\nenclosing_query='link.scm'\n")]) else {
            assert_eq!(0, 1, "temp pack failed");
            return;
        };
        assert!(std::os::unix::fs::symlink(outside.join("q.scm"), pack.join("link.scm")).is_ok());
        let err = mutantkit_treesitter::load_pack(&pack).err().map_or_else(String::new, |e| e.to_string());
        assert!(err.contains("symlink"), "expected pack symlink refusal, got: {err}");
        let _ = fs::remove_dir_all(&pack);
        let _ = fs::remove_dir_all(&outside);
    }
    let _ = fs::remove_dir_all(&root);
}

/// `[GENERATOR-CONTRACT]` `[MODEL-MUTANT-ID]`: duplicate entries in `GenerateJob.files`
/// (exact path or canonical alias like `./dup.py`) must be refused rather than emitting
/// duplicate mutant IDs and edits.
#[test]
fn duplicate_files_in_generate_job_are_refused() {
    let src = "def f(a, b):\n    return a + b\n";
    let Some(root) = make_temp_project("dup-files", &[("dup.py", src)]) else {
        assert_eq!(0, 1, "temp root failed");
        return;
    };
    let hash = mutantkit_model::plugin::sha256_hex(src.as_bytes());
    let mk = |path: &str| mutantkit_model::SourceFile {
        path: path.to_owned(),
        content_hash: hash.clone(),
        language: "python".to_owned(),
    };
    for pair in [vec![mk("dup.py"), mk("dup.py")], vec![mk("dup.py"), mk("./dup.py")]] {
        let reqs = vec![
            GeneratorRequest::Generate(mutantkit_model::GenerateJob {
                root: root.to_string_lossy().into_owned(),
                files: pair,
                operator_ids: vec![],
            }),
            GeneratorRequest::StopGenerator,
        ];
        let replies = common::run_plugin(&[pack_dir("python")], WireProtocol::Json, &reqs).unwrap_or_default();
        assert!(
            matches!(replies.first(), Some(GeneratorReply::GeneratorRefused(m)) if m.contains("duplicate file")),
            "expected duplicate file refusal, got {replies:?}"
        );
    }
    let _ = fs::remove_dir_all(&root);
}
