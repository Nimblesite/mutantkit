//! End-to-end generator conformance suite over the Dart corpus (`[CONFORM-SUITE]`,
//! `[OPERATOR-DEFAULT-SET]`, `[MIGRATE-DART-MUTANT]`, `[MODEL-MUTANT-ID]`, `[FILTER-ARID]`,
//! `[FILTER-SUPPRESS]`, `[FILTER-EQUIV-RULES]`, `[PROTOCOL-FRAMING]`).

mod common;

use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

use common::{generate_one, pack_dir, run_plugin, sha256_hex};
use mutantkit_model::{
    GenerateJob, Generation, GeneratorReply, GeneratorRequest, MODEL_VERSION, Mutant, SkipReason,
    SourceFile, Twin, WeaveJob,
};
use mutantkit_treesitter::WireProtocol;

const CORPUS_FILES: &[&str] = &[
    "arithmetic_logic.dart",
    "null_safety_async.dart",
    "filters.dart",
    "null_promotion.dart",
];

fn corpus_root() -> PathBuf {
    pack_dir("dart").join("conformance")
}

fn load_corpus(root: &Path, names: &[&str]) -> (BTreeMap<String, String>, Vec<SourceFile>) {
    let mut texts = BTreeMap::new();
    let mut files = Vec::with_capacity(names.len());
    for &name in names {
        let body = fs::read_to_string(root.join(name)).unwrap_or_default();
        assert!(!body.is_empty(), "missing corpus file {name}");
        files.push(SourceFile {
            path: name.to_owned(),
            content_hash: sha256_hex(body.as_bytes()),
            language: "dart".to_owned(),
        });
        texts.insert(name.to_owned(), body);
    }
    (texts, files)
}

fn call_plugin(
    packs: &[PathBuf],
    protocol: WireProtocol,
    reqs: &[GeneratorRequest],
) -> Vec<GeneratorReply> {
    match run_plugin(packs, protocol, reqs) {
        Ok(replies) => replies,
        Err(err) => {
            assert_eq!(err, "", "plugin call failed");
            Vec::new()
        }
    }
}

fn dart_parses_cleanly(source: &str) -> bool {
    let mut parser = tree_sitter::Parser::new();
    parser.set_language(&tree_sitter_dart::LANGUAGE.into()).is_ok()
        && parser.parse(source, None).is_some_and(|t| !t.root_node().has_error())
}

fn assert_mutant_invariants(texts: &BTreeMap<String, String>, mutants: &[Mutant]) {
    let mut edits = HashSet::new();
    let mut ids = HashSet::new();
    for m in mutants {
        let src = texts.get(&m.file).map_or("", String::as_str);
        let start = usize::try_from(m.span.start_byte).unwrap_or(usize::MAX);
        let end = usize::try_from(m.span.end_byte).unwrap_or(usize::MAX);
        assert_eq!(src.get(start..end), Some(m.original.as_str()), "span mismatch in {}", m.file);
        let mutated = format!("{}{}{}", &src[..start], m.replacement, &src[end..]);
        assert!(dart_parses_cleanly(&mutated), "invalid Dart mutant {} in {}", m.operator_id, m.file);
        assert!(edits.insert((&m.file, m.span.start_byte, m.span.end_byte, &m.replacement)));
        assert_eq!(m.id.len(), 16);
        assert!(m.id.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')));
        assert!(ids.insert(&m.id), "duplicate mutant id {}", m.id);
    }
}

fn assert_filter_skips(generated: &Generation) {
    let has_arid = |rule: &str| {
        generated.skipped.iter().any(|s| matches!(&s.reason, SkipReason::Arid(r) if r == rule))
    };
    for rule in ["logging-call", "assert-statement", "to-string-method", "directive-uri", "annotation"] {
        assert!(has_arid(rule), "missing arid rule {rule}");
    }
    let sup_reasons: HashSet<&str> = generated
        .skipped
        .iter()
        .filter_map(|s| match &s.reason {
            SkipReason::Suppressed(sup) => Some(sup.reason.as_str()),
            _ => None,
        })
        .collect();
    for expected in [
        "intentional offset",
        "block comment separated",
        "stacked first",
        "stacked second",
        "inline reason",
        "multiline trailing",
    ] {
        assert!(sup_reasons.contains(expected), "missing suppression '{expected}'");
    }
    assert!(!sup_reasons.contains("text inside string is not a comment"));
    assert!(generated.skipped.iter().any(|s| {
        s.mutant.file == "filters.dart"
            && s.mutant.original == "+"
            && matches!(s.reason, SkipReason::Equivalent(Twin { mutant_id: None }))
    }));
}

fn ops_pairs<'a>(mutants: &'a [Mutant], op_id: &str) -> HashSet<(&'a str, &'a str)> {
    mutants
        .iter()
        .filter(|m| m.operator_id == op_id)
        .map(|m| (m.original.as_str(), m.replacement.as_str()))
        .collect()
}

fn assert_core_operator_semantics(mutants: &[Mutant]) {
    let arith = ops_pairs(mutants, "core/arithmetic.swap");
    assert_eq!(arith, HashSet::from([("+", "-"), ("-", "+"), ("*", "+"), ("/", "*"), ("%", "*")]));
    let rel_b = ops_pairs(mutants, "core/relational.boundary");
    assert_eq!(rel_b, HashSet::from([("<", "<="), ("<=", "<"), (">", ">="), (">=", ">")]));
    let rel_n = ops_pairs(mutants, "core/relational.negate");
    assert_eq!(rel_n, HashSet::from([("==", "!="), ("!=", "=="), ("<", ">="), (">", "<="), ("<=", ">"), (">=", "<")]));
    assert_eq!(ops_pairs(mutants, "core/logical.swap"), HashSet::from([("&&", "||"), ("||", "&&")]));
    assert_eq!(ops_pairs(mutants, "core/literal.boolean"), HashSet::from([("true", "false"), ("false", "true")]));
    assert_eq!(ops_pairs(mutants, "core/unary.remove"), HashSet::from([("!active", "active"), ("-x", "x"), ("-x", " x")]));
    let cond = ops_pairs(mutants, "core/conditional.force");
    assert!(cond.contains(&("flag", "true")) && cond.contains(&("flag", "false")));
    assert!(!cond.iter().any(|(orig, _)| *orig == "raw"), "if-case pattern must not be forced");
    let calls = ops_pairs(mutants, "core/call.remove");
    assert!(calls.contains(&("notify(chosen);", "")) && calls.contains(&("await flush();", "")));
    assert!(!calls.iter().any(|(orig, _)| orig.contains("chained") || orig.contains("compute")));
}

fn assert_dart_and_extended_operators(mutants: &[Mutant]) {
    assert!(ops_pairs(mutants, "dart/null.coalesce-left").contains(&("label ?? 'fallback'", "label")));
    assert_null_check_operators(mutants);
    assert!(ops_pairs(mutants, "dart/null.aware-access").contains(&("label?.length", "label.length")));
    assert!(ops_pairs(mutants, "dart/null.aware-subscript").contains(&("items?[0]", "items[0]")));
    assert!(ops_pairs(mutants, "dart/null.assertion-remove").contains(&("label!", "label")));
    assert_eq!(ops_pairs(mutants, "dart/null.assign-coalesce"), HashSet::from([("??=", "=")]));
    assert_eq!(ops_pairs(mutants, "dart/arithmetic.truncating-div"), HashSet::from([("~/", "/"), ("~/", "%"), ("/", "~/")]));
    assert_eq!(ops_pairs(mutants, "dart/collection.empty-check"), HashSet::from([("isEmpty", "isNotEmpty"), ("isNotEmpty", "isEmpty")]));
    assert_eq!(ops_pairs(mutants, "dart/collection.boundary-access"), HashSet::from([("first", "last"), ("last", "first")]));
    assert!(ops_pairs(mutants, "dart/async.await-remove").contains(&("await pending", "pending")));
    assert_eq!(ops_pairs(mutants, "core/unary.inc-dec"), HashSet::from([("++", "--"), ("--", "++")]));
    let empty_strs = ops_pairs(mutants, "core/literal.string-empty");
    assert!(empty_strs.contains(&("'ready'", "''")));
    assert!(!empty_strs.iter().any(|(orig, _)| orig.contains('$')), "interpolated string must stay untouched");
    assert_eq!(ops_pairs(mutants, "core/literal.string-nonempty"), HashSet::from([("''", "'mutated'"), ("\"\"", "\"mutated\"")]));
}

/// A fallback is taken, never dropped, by default; a comparison with null is only touched by its own operators.
fn assert_null_check_operators(mutants: &[Mutant]) {
    let right = ops_pairs(mutants, "dart/null.coalesce-right");
    for pair in [("label ?? 'fallback'", "'fallback'"), ("tags ?? []", "[]"), ("level ?? this.level", "this.level"), ("items?.length ?? 0", "0")] {
        assert!(right.contains(&pair), "missing coalesce-right {pair:?}");
    }
    assert_eq!(ops_pairs(mutants, "dart/null.check-negate"), HashSet::from([("==", "!="), ("!=", "==")]));
    let forced = ops_pairs(mutants, "dart/null.check-force");
    let checks = ["label == null", "data == null || data.isEmpty", "null == label"];
    for check in checks {
        assert!(forced.contains(&(check, "true")) && forced.contains(&(check, "false")), "missing {check}");
    }
    assert_eq!(forced.len(), checks.len() * 2);
    let plain = ops_pairs(mutants, "core/conditional.force");
    assert!(!plain.iter().any(|(orig, _)| orig.contains("null")), "a null check must not be forced by default");
    assert!(plain.contains(&("count > 3", "true")) && plain.contains(&("count > 3", "false")));
    let null_lines: HashSet<i64> = mutants.iter().filter(|m| m.operator_id.starts_with("dart/null.check-")).map(|m| m.span.start_line).collect();
    let touched = |op: &str| mutants.iter().any(|m| m.operator_id == op && m.file == "null_promotion.dart" && null_lines.contains(&m.span.start_line));
    assert!(!touched("core/relational.negate") && !touched("core/logical.swap") && !touched("core/conditional.force"));
}

#[test]
fn dart_corpus_json_tdbin_and_all_operators_conformance() {
    let root = corpus_root();
    let (texts, files) = load_corpus(&root, CORPUS_FILES);
    let pack = vec![pack_dir("dart")];
    let desc_rep = call_plugin(&pack, WireProtocol::Json, &[GeneratorRequest::DescribeGenerator, GeneratorRequest::StopGenerator]);
    let Some(GeneratorReply::GeneratorDescribed(info)) = desc_rep.first() else {
        assert_eq!(0, 1, "expected GeneratorDescribed");
        return;
    };
    assert_eq!((info.model_version, info.schemata), (MODEL_VERSION, false));
    assert_eq!((&info.languages, &info.suffixes), (&vec!["dart".to_owned()], &vec![".dart".to_owned()]));
    assert_eq!(info.operators.len(), 27);
    let all_ops: Vec<String> = info.operators.iter().map(|o| o.id.clone()).collect();
    let job = GenerateJob { root: root.to_string_lossy().into_owned(), files: files.clone(), operator_ids: all_ops.clone() };
    let reqs = vec![
        GeneratorRequest::Generate(job.clone()),
        GeneratorRequest::Generate(job),
        GeneratorRequest::Weave(WeaveJob { root: root.to_string_lossy().into_owned(), file: files[0].clone(), mutant_ids: vec![] }),
        GeneratorRequest::StopGenerator,
    ];
    let jr = call_plugin(&pack, WireProtocol::Json, &reqs);
    let tr = call_plugin(&pack, WireProtocol::Tdbin, &reqs);
    assert_eq!(jr, tr, "JSON and tdbin replies must be identical");
    assert_eq!(jr[0], jr[1], "two runs must be deterministic");
    assert!(matches!(jr[2], GeneratorReply::GeneratorRefused(_)));
    let GeneratorReply::Generated(generated) = &jr[0] else {
        assert_eq!(0, 1, "expected Generated");
        return;
    };
    assert_mutant_invariants(&texts, &generated.mutants);
    assert_filter_skips(generated);
    let hit_ops: HashSet<&str> = generated.mutants.iter().map(|m| m.operator_id.as_str()).collect();
    for op in &all_ops {
        assert!(hit_ops.contains(op.as_str()), "operator {op} produced 0 active mutants on corpus");
    }
    assert_core_operator_semantics(&generated.mutants);
    assert_dart_and_extended_operators(&generated.mutants);
}

#[test]
fn dart_ids_survive_line_shifts_multipack_routing_and_syntax_refusal() {
    let root = corpus_root();
    let (texts, files) = load_corpus(&root, CORPUS_FILES);
    let dir = std::env::temp_dir().join(format!("mk-dart-shift-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    assert!(fs::create_dir_all(&dir).is_ok());
    let mut shifted_files = Vec::new();
    for (name, body) in &texts {
        let shifted = format!("\n\n\n\n\n{body}");
        assert!(fs::write(dir.join(name), &shifted).is_ok());
        shifted_files.push(SourceFile { path: name.clone(), content_hash: sha256_hex(shifted.as_bytes()), language: "dart".to_owned() });
    }
    let py_src = "def inc(x):\n    return x + 1\n";
    assert!(fs::write(dir.join("helper.py"), py_src).is_ok());
    shifted_files.push(SourceFile { path: "helper.py".to_owned(), content_hash: sha256_hex(py_src.as_bytes()), language: "python".to_owned() });
    let pack_dart = vec![pack_dir("dart")];
    let r1 = call_plugin(&pack_dart, WireProtocol::Json, &[GeneratorRequest::Generate(GenerateJob { root: root.to_string_lossy().into_owned(), files, operator_ids: vec![] }), GeneratorRequest::StopGenerator]);
    let packs_both = vec![pack_dir("dart"), pack_dir("python")];
    let r2 = call_plugin(&packs_both, WireProtocol::Json, &[GeneratorRequest::Generate(GenerateJob { root: dir.to_string_lossy().into_owned(), files: shifted_files, operator_ids: vec![] }), GeneratorRequest::StopGenerator]);
    if let (Some(GeneratorReply::Generated(g1)), Some(GeneratorReply::Generated(g2))) = (r1.first(), r2.first()) {
        let ids1: Vec<&str> = g1.mutants.iter().map(|m| m.id.as_str()).collect();
        let ids2: Vec<&str> = g2
            .mutants
            .iter()
            .filter(|m| Path::new(&m.file).extension().is_some_and(|e| e.eq_ignore_ascii_case("dart")))
            .map(|m| m.id.as_str())
            .collect();
        assert_eq!(ids1, ids2, "Dart mutant IDs must survive line shifts");
        assert!(g2.mutants.iter().any(|m| m.file == "helper.py" && m.original == "+"));
    } else {
        assert_eq!(0, 1, "expected Generated for both runs");
    }
    let broken = "int broken( { return 1 + 2; }\n";
    assert!(fs::write(dir.join("broken.dart"), broken).is_ok());
    let bad = generate_one(&pack_dart[0], &dir, "broken.dart", broken.as_bytes(), "dart", &[]);
    assert!(matches!(bad, GeneratorReply::GeneratorRefused(msg) if msg.contains("broken.dart")));

    // Editing a sibling method in a class must keep constructor mutant IDs identical ([MODEL-MUTANT-ID]).
    let ctor_a = "class Box { final int n; Box(int x) : n = x + 1; int f() => 1; }\n";
    let ctor_b = "class Box { final int n; Box(int x) : n = x + 1; int f() => 2; int g() => 3; }\n";
    assert!(fs::write(dir.join("ctor.dart"), ctor_a).is_ok());
    let ra = generate_one(&pack_dart[0], &dir, "ctor.dart", ctor_a.as_bytes(), "dart", &["core/arithmetic.swap"]);
    assert!(fs::write(dir.join("ctor.dart"), ctor_b).is_ok());
    let rb = generate_one(&pack_dart[0], &dir, "ctor.dart", ctor_b.as_bytes(), "dart", &["core/arithmetic.swap"]);
    let ids = |rep| match rep {
        GeneratorReply::Generated(g) => g.mutants.into_iter().map(|m| m.id).collect::<Vec<_>>(),
        _ => Vec::new(),
    };
    assert_eq!(ids(ra), ids(rb), "sibling method edit must not change constructor mutant IDs");

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn dart_null_check_force_and_query_predicates_ignore_strings_and_comments() {
    let dir = std::env::temp_dir().join(format!("mk-dart-pred-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    assert!(fs::create_dir_all(&dir).is_ok());
    let src = r"int compute(int n) => n;
int f(String s, String? label, int a, bool flag) {
  if (s == 'x == null' && a > 0) return 1;
  if (flag /* a == null */) return 2;
  if (label == /* comment */ null) return 0;
  if (flag) { if (label != null) return 3; }
  if (!(label == null)) return 4;
  final pick = null == label ? 5 : 6;
  final empty = '' /* 'nonempty' */;
  final nonEmpty = 'hi' /* '' */;
  final interp = 'v=$pick';
  return compute('print(x) logger.info(y)'.length + a) + empty.length + nonEmpty.length + interp.length;
}
";
    assert!(fs::write(dir.join("pred.dart"), src).is_ok());
    let pack = pack_dir("dart");
    let run_ops = |ops: &[&str]| match generate_one(&pack, &dir, "pred.dart", src.as_bytes(), "dart", ops) {
        GeneratorReply::Generated(g) => g,
        other => {
            assert_eq!(format!("{other:?}"), "Generated(..)");
            Generation { mutants: Vec::new(), skipped: Vec::new() }
        }
    };
    let g_force = run_ops(&["dart/null.check-force"]);
    let forced = ops_pairs(&g_force.mutants, "dart/null.check-force");
    let expected_conds = ["label == /* comment */ null", "label != null", "!(label == null)", "null == label"];
    for cond in expected_conds {
        assert!(forced.contains(&(cond, "true")) && forced.contains(&(cond, "false")), "missing {cond}: {forced:?}");
    }
    assert_eq!(forced.len(), expected_conds.len() * 2, "unexpected null.check-force matches: {forced:?}");

    let arith = run_ops(&["core/arithmetic.swap"]);
    assert_eq!(arith.skipped.len(), 0, "string/comment mentioning print/logger must not trigger arid: {:?}", arith.skipped);
    assert!(arith.mutants.iter().any(|m| m.span.start_line == 12 && m.original == "+"));

    let g_empty = run_ops(&["core/literal.string-empty"]);
    let str_empty = ops_pairs(&g_empty.mutants, "core/literal.string-empty");
    assert!(str_empty.contains(&("'hi'", "''")) && !str_empty.iter().any(|(o, _)| *o == "''" || o.contains('$')));
    let g_nonempty = run_ops(&["core/literal.string-nonempty"]);
    let str_nonempty = ops_pairs(&g_nonempty.mutants, "core/literal.string-nonempty");
    assert_eq!(str_nonempty, HashSet::from([("''", "'mutated'")]));
    let _ = fs::remove_dir_all(&dir);
}

fn strip_grammar_table(src: &str) -> String {
    let mut out = String::new();
    let mut in_table = false;
    let mut depth = 0usize;
    for line in src.lines() {
        let code = line.split("//").next().unwrap_or("");
        if code.contains("fn grammar_by_name(") {
            in_table = true;
        }
        if in_table {
            depth += code.matches('{').count();
            depth = depth.saturating_sub(code.matches('}').count());
            if depth == 0 && code.contains('}') {
                in_table = false;
            }
            continue;
        }
        out.push_str(code);
        out.push('\n');
    }
    out
}

/// [GOALS-SCOPE] [GENERATOR-TREESITTER] [ARCH-AXES]: the generator is generic; no language name
/// appears anywhere in `src/` outside the single `grammar_by_name` lookup table in `pack.rs`.
#[test]
fn generator_source_names_no_language_outside_grammar_table() {
    let langs: HashSet<&str> = HashSet::from([
        "dart", "python", "golang", "rust", "java", "kotlin", "swift", "javascript",
        "typescript", "ruby", "php", "osprey", "flutter", "csharp", "cpp",
    ]);
    let src_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src");
    let entries = fs::read_dir(&src_dir).ok().into_iter().flatten().flatten();
    let mut checked = 0usize;
    for entry in entries {
        let path = entry.path();
        if !path.extension().is_some_and(|e| e.eq_ignore_ascii_case("rs")) {
            continue;
        }
        checked += 1;
        let body = fs::read_to_string(&path).unwrap_or_default();
        let filtered = if path.file_name().and_then(|n| n.to_str()) == Some("pack.rs") {
            strip_grammar_table(&body)
        } else {
            body.lines().map(|l| l.split("//").next().unwrap_or("")).collect::<Vec<_>>().join("\n")
        };
        let bad: Vec<&str> = filtered
            .split(|c: char| !c.is_ascii_alphanumeric())
            .filter(|w| langs.contains(w.to_ascii_lowercase().as_str()))
            .collect();
        assert_eq!(bad, Vec::<&str>::new(), "language names leaked into {}: {bad:?}", path.display());
    }
    assert!(checked >= 5, "expected to scan all generator source files");
}
