//! End-to-end tests for non-ASCII column conversion across Osprey flavors and hostile `--ast-json`
//! / source-byte safety (`[GENERATOR-OSPREY]`, `[SCORE-HONEST]`, `[FAILURE-EXPLICIT]`, `[SAFETY-INPUT]`).

mod common;

use common::{
    ScratchDir, WireProtocol, assert_all_default_ops, call_ospreyast, check_spans_and_parse,
    file_entry, partition_by_file, pinned_osprey, splice_mutant, unwrap_generation,
};
use mutantkit_model::{GenerateJob, GeneratorRequest, SkipReason};

const UTF8_DEFAULT_OSP: &str = r#"fn non_ascii(a: int, b: int, s: string) -> bool = {
    let e1 = "🎉🎉==xy" == s
    let e2 = ("é→🎉" != s) && ("é" == s) || ("🎉" != s)
    let n1 = len("é→🎉") + a - b * 2 / 3 % 4
    let r1 = (len("é→🎉") < a) && (len("é") <= b) || (len("→") > a) && (len("🎉") >= b)
    // mutantkit: ignore core/relational.negate -- non-ascii é→🎉
    let sup = "é" == s // trailing é→🎉
    e1 && e2 && r1 && sup && (n1 > 0)
}
"#;

const UTF8_ML_OSPML: &str = r#"non_ascii a b s =
    e1 = "🎉🎉==xy" == s
    e2 = ("é→🎉" != s) && ("é" == s) || ("🎉" != s)
    n1 = len("é→🎉") + a - b * 2 / 3 % 4
    r1 = (len("é→🎉") < a) && (len("é") <= b) || (len("→") > a) && (len("🎉") >= b)
    // mutantkit: ignore core/relational.negate -- non-ascii é→🎉
    sup = "é" == s // trailing é→🎉
    e1 && e2 && r1 && sup && (n1 > 0)
"#;

#[test]
fn non_ascii_before_every_operator_in_both_flavors() {
    let compiler = pinned_osprey();
    let drop_src = "f a = \"é\" == a\n";
    let proj = ScratchDir::create(
        "utf8-ops",
        &[
            ("default.osp", UTF8_DEFAULT_OSP.as_bytes()),
            ("default_as_ml_ext.ospml", UTF8_DEFAULT_OSP.as_bytes()),
            ("ml.ospml", UTF8_ML_OSPML.as_bytes()),
            ("drop.ospml", drop_src.as_bytes()),
        ],
    );
    let rep = call_ospreyast(
        &compiler,
        &[],
        WireProtocol::Json,
        &[
            GeneratorRequest::Generate(GenerateJob {
                root: proj.as_str(),
                files: vec![
                    file_entry("default.osp", UTF8_DEFAULT_OSP.as_bytes(), "osprey"),
                    file_entry("default_as_ml_ext.ospml", UTF8_DEFAULT_OSP.as_bytes(), "osprey"),
                    file_entry("ml.ospml", UTF8_ML_OSPML.as_bytes(), "osprey-ml"),
                    file_entry("drop.ospml", drop_src.as_bytes(), "osprey-ml"),
                ],
                operator_ids: vec![],
            }),
            GeneratorRequest::StopGenerator,
        ],
    );
    let generated = unwrap_generation(&rep[0]);
    let per_file = partition_by_file(&generated.mutants);
    for (file, flavor, ext, src) in [
        ("default.osp", "default", "osp", UTF8_DEFAULT_OSP),
        ("default_as_ml_ext.ospml", "default", "osp", UTF8_DEFAULT_OSP),
        ("ml.ospml", "ml", "ospml", UTF8_ML_OSPML),
    ] {
        let muts = per_file.get(file).map_or(&[][..], Vec::as_slice);
        assert_all_default_ops(muts, file);
        check_spans_and_parse(&compiler, flavor, src, muts, ext);
        let mut hit_real_eq = false;
        for m in muts {
            let spliced = splice_mutant(src, m);
            assert!(spliced.contains("\"🎉🎉==xy\""), "{file} corrupted string literal: {spliced}");
            if m.span.start_line == 2 && spliced.contains("\"🎉🎉==xy\" != s") {
                hit_real_eq = true;
            }
        }
        assert!(hit_real_eq, "{file} did not mutate real `==` operator on line 2");
        assert!(
            generated.skipped.iter().any(|s| {
                s.mutant.file == file
                    && s.mutant.span.start_line == 7
                    && matches!(&s.reason, SkipReason::Suppressed(sup) if sup.reason == "non-ascii é→🎉")
            }),
            "{file} suppression"
        );
    }
    let drop_muts = per_file.get("drop.ospml").map_or(&[][..], Vec::as_slice);
    assert_eq!(drop_muts.len(), 1);
    assert_eq!(
        (drop_muts[0].span.start_byte, drop_muts[0].span.end_byte, drop_muts[0].replacement.as_str()),
        (11, 13, "!=")
    );
}
