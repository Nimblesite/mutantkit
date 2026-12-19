//! End-to-end regression tests for issues #17–#23 (`[SCORE-HONEST]`, `[FILTER-EQUIV-RULES]`,
//! `[MODEL-MUTANT-ID]`, `[OPERATOR-DEFAULT-SET]`, `[CONFORM-SUITE]`, `[PROTOCOL-FRAMING]`,
//! `[SAFETY-INPUT]`, `[FILTER-SUPPRESS]`).

use std::collections::HashSet;
use std::fmt::Write as _;
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use mutantkit_model::{
    GenerateJob, Generation, GeneratorReply, GeneratorRequest, SkipReason, SourceFile,
    decode_json_line, encode_json_line,
};
use sha2::{Digest, Sha256};

fn pack_dir(lang: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(format!("../../../../packs/{lang}"))
}

fn digest_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(64);
    for byte in Sha256::digest(bytes) {
        let _ = write!(out, "{byte:02x}");
    }
    out
}

fn run_json(pack: &Path, reqs: &[GeneratorRequest]) -> Vec<GeneratorReply> {
    let mut child = Command::new(env!("CARGO_BIN_EXE_mutantkit-treesitter"))
        .args(["--pack", &pack.to_string_lossy(), "--protocol", "json"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .ok();
    assert!(child.is_some());
    let Some(mut child) = child.take() else {
        return Vec::new();
    };
    if let Some(mut stdin) = child.stdin.take() {
        for req in reqs {
            if let Ok(line) = encode_json_line("GeneratorRequest", req) {
                let _ = writeln!(stdin, "{line}");
            }
        }
    }
    let Ok(out) = child.wait_with_output() else {
        return Vec::new();
    };
    assert!(out.status.success(), "plugin failed: {}", String::from_utf8_lossy(&out.stderr));
    String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|line| decode_json_line("GeneratorReply", line).ok())
        .collect()
}

fn gen_python(label: &str, src: &str, ops: &[&str]) -> GeneratorReply {
    let dir = std::env::temp_dir().join(format!("mk-reg-{label}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    assert!(fs::create_dir_all(&dir).and_then(|()| fs::write(dir.join("m.py"), src)).is_ok());
    let req = GeneratorRequest::Generate(GenerateJob {
        root: dir.to_string_lossy().into_owned(),
        files: vec![SourceFile {
            path: "m.py".to_owned(),
            content_hash: digest_hex(src.as_bytes()),
            language: "python".to_owned(),
        }],
        operator_ids: ops.iter().map(|s| (*s).to_owned()).collect(),
    });
    let replies = run_json(&pack_dir("python"), &[req, GeneratorRequest::StopGenerator]);
    let _ = fs::remove_dir_all(&dir);
    assert_eq!(replies.len(), 1);
    replies.into_iter().next().unwrap_or_else(|| GeneratorReply::GeneratorRefused("empty".to_owned()))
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
    let apply = |src: &str, m: &mutantkit_model::Mutant| -> String {
        let s = usize::try_from(m.span.start_byte).unwrap_or(0);
        let e = usize::try_from(m.span.end_byte).unwrap_or(0);
        format!("{}{}{}", &src[..s], m.replacement, &src[e..])
    };
    let s1 = "def f(x):\n    return-x\n";
    let g1 = expect_generated(gen_python("i20-ret", s1, &["core/unary.remove"]));
    let out1: Vec<_> = g1.mutants.iter().map(|m| apply(s1, m)).collect();
    assert_eq!(out1, vec!["def f(x):\n    return x\n"]);

    let s2 = "def f(x):\n    return not-x\n";
    let g2 = expect_generated(gen_python("i20-not", s2, &["core/unary.remove"]));
    let out2: Vec<_> = g2.mutants.iter().map(|m| apply(s2, m)).collect();
    assert!(out2.contains(&"def f(x):\n    return not x\n".to_owned()), "got {out2:?}");

    let s3 = "def f(a, b):\n    if(a < b):\n        return 1\n    return 0\n";
    let g3 = expect_generated(gen_python("i20-if", s3, &["core/conditional.force"]));
    let out3: Vec<_> = g3.mutants.iter().map(|m| apply(s3, m)).collect();
    assert_eq!(out3.len(), 2, "got {out3:?}");
    assert!(out3.iter().any(|o| o.contains("if True:")));
    assert!(out3.iter().any(|o| o.contains("if False:")));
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
}
