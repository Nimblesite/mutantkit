//! Every default-set mutant of the Dart corpus is compiled by the real Dart analyzer: a mutant that cannot
//! compile costs a build and tells the user nothing, so the default set holds only operators whose mutants
//! compile, and the few that depend on types are pinned here by name (`[OPERATOR-DEFAULT-SET]`,
//! `[RUNNER-OUTCOME]`, `[CONFORM-SUITE]`). Needs `dart` on PATH.

mod common;

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use common::{generate_one, pack_dir};
use mutantkit_model::{GeneratorReply, Mutant};

const CORPUS_FILES: &[&str] = &[
    "arithmetic_logic.dart",
    "null_safety_async.dart",
    "filters.dart",
    "null_promotion.dart",
    "compile_guards.dart",
];

/// Default-set mutants that do not compile, each because of the types around it, which no syntax shows.
const KNOWN_NOT_COMPILING: &[&str] = &[
    "arithmetic_logic.dart:18 core/arithmetic.swap `/` -> `*`",
    "null_promotion.dart:37 core/arithmetic.swap `/` -> `*`",
];

fn default_mutants(root: &Path, name: &str) -> Vec<Mutant> {
    let bytes = fs::read(root.join(name)).unwrap_or_default();
    assert!(!bytes.is_empty(), "missing corpus file {name}");
    match generate_one(&pack_dir("dart"), root, name, &bytes, "dart", &[]) {
        GeneratorReply::Generated(g) => g.mutants,
        other => {
            assert!(matches!(other, GeneratorReply::Generated(_)), "generator refused {name}");
            Vec::new()
        }
    }
}

fn mutated(root: &Path, m: &Mutant) -> Vec<u8> {
    let src = fs::read(root.join(&m.file)).unwrap_or_default();
    let start = usize::try_from(m.span.start_byte).unwrap_or(usize::MAX);
    let end = usize::try_from(m.span.end_byte).unwrap_or(usize::MAX);
    [&src[..start], m.replacement.as_bytes(), &src[end..]].concat()
}

/// Writes each original as `<stem>_orig.dart` and each mutant as `<stem>_m<i>.dart`; returns the mutant files.
fn write_copies(root: &Path, dir: &Path) -> BTreeMap<String, (String, Mutant)> {
    let mut copies = BTreeMap::new();
    for &name in CORPUS_FILES {
        let stem = name.trim_end_matches(".dart");
        assert!(fs::copy(root.join(name), dir.join(format!("{stem}_orig.dart"))).is_ok());
        for (i, m) in default_mutants(root, name).into_iter().enumerate() {
            let file = format!("{stem}_m{i}.dart");
            assert!(fs::write(dir.join(&file), mutated(root, &m)).is_ok());
            copies.insert(file, (format!("{stem}_orig.dart"), m));
        }
    }
    copies
}

/// The analyzer's error codes for each file of `dir`, from its machine format.
fn error_codes(dir: &Path) -> BTreeMap<String, BTreeSet<String>> {
    let out = Command::new("dart").args(["analyze", "--format=machine"]).arg(dir).output();
    assert!(out.is_ok(), "`dart` must be on PATH: this test compiles every mutant");
    let text = out.map_or_default(|o| [o.stdout, o.stderr].concat());
    let mut codes: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    for line in String::from_utf8_lossy(&text).lines() {
        let part: Vec<&str> = line.split('|').collect();
        if part.len() > 3 && part[0] == "ERROR" {
            let file = PathBuf::from(part[3]).file_name().map(|f| f.to_string_lossy().into_owned());
            codes.entry(file.unwrap_or_default()).or_default().insert(part[2].to_owned());
        }
    }
    codes
}

fn describe(m: &Mutant) -> String {
    format!("{}:{} {} `{}` -> `{}`", m.file, m.span.start_line, m.operator_id, m.original, m.replacement)
}

#[test]
fn every_default_dart_mutant_compiles_except_the_pinned_type_dependent_ones() {
    let root = pack_dir("dart").join("conformance");
    let dir = std::env::temp_dir().join(format!("mk-dart-compile-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    assert!(fs::create_dir_all(&dir).is_ok());
    let copies = write_copies(&root, &dir);
    let codes = error_codes(&dir);
    let none = BTreeSet::new();
    // A mutant does not compile when it has an error its original does not have.
    let broken: BTreeSet<String> = copies
        .iter()
        .filter(|(file, (orig, _))| {
            let base = codes.get(orig).unwrap_or(&none);
            codes.get(*file).is_some_and(|c| !c.is_subset(base))
        })
        .map(|(_, (_, m))| describe(m))
        .collect();
    let known: BTreeSet<String> = KNOWN_NOT_COMPILING.iter().map(|s| (*s).to_owned()).collect();
    assert_eq!(broken, known, "default-set mutants that do not compile");
    assert!(copies.len() >= 60, "the corpus should yield at least 60 default mutants, got {}", copies.len());
    assert!(known.len() * 20 <= copies.len(), "at least 95% of default mutants must compile");
    // The originals of the clean corpus files compile; filters.dart only lacks its made-up imports.
    for stem in ["arithmetic_logic", "null_safety_async", "null_promotion", "compile_guards"] {
        assert_eq!(codes.get(&format!("{stem}_orig.dart")), None, "{stem} must compile unmutated");
    }
    // String literals mentioning `== null` must NOT suppress real mutants on ==, &&, or if condition,
    // and non-key boolean values in const maps (const {1: true, 2: false}) must still mutate.
    let guard_muts: BTreeSet<(&str, &str)> = copies
        .values()
        .filter(|(_, m)| m.file == "compile_guards.dart")
        .map(|(_, m)| (m.operator_id.as_str(), m.original.as_str()))
        .collect();
    assert!(guard_muts.contains(&("core/relational.negate", "==")), "string literal falsely skipped ==: {guard_muts:?}");
    assert!(guard_muts.contains(&("core/logical.swap", "&&")), "string literal falsely skipped &&: {guard_muts:?}");
    assert!(
        guard_muts.contains(&("core/conditional.force", "s == 'x == null' && a > 0")),
        "string literal falsely skipped conditional.force: {guard_muts:?}"
    );
    assert!(
        guard_muts.contains(&("core/literal.boolean", "true")) && guard_muts.contains(&("core/literal.boolean", "false")),
        "const map values (non-keys) should still mutate booleans: {guard_muts:?}"
    );
    let imports = BTreeSet::from(["URI_DOES_NOT_EXIST".to_owned()]);
    assert_eq!(codes.get("filters_orig.dart"), Some(&imports));
    let _ = fs::remove_dir_all(&dir);
}
