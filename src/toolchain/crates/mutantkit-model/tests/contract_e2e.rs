//! End-to-end contract tests for the generated model, mutant identity, and wire protocols
//! (`[MODEL-SOURCE]`, `[MODEL-MUTANT-ID]`, `[PROTOCOL-MESSAGES]`, `[PROTOCOL-VERSION]`, `[PROTOCOL-FAILURE]`).

use std::fs;
use std::marker::PhantomData;
use std::path::PathBuf;

use mutantkit_model::{
    CommandEnd, Deadline, Event, ExitCode, GeneratorInfo, GeneratorReply, GeneratorRequest,
    MODEL_VERSION, MutantIdInput, OperatorClass, ProtocolError, RunOutcome, RunnerInfo,
    RunnerReply, RunnerRequest, SkipReason, Status, check_model_version, collapse_whitespace,
    decode_json_line, decode_tdbin, encode_json_line, encode_tdbin, mutant_id,
    validate_generator_reply, validate_runner_reply,
};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use tdbin::TdBin;

#[derive(Debug, Deserialize)]
struct MutantIdTable {
    vectors: Vec<MutantIdVector>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct MutantIdVector {
    name: String,
    file: String,
    operator_id: String,
    original: String,
    replacement: String,
    enclosing_declaration: String,
    occurrence: usize,
    expected_id: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ProtocolCorpus {
    generator_requests: Vec<GeneratorRequest>,
    generator_replies: Vec<GeneratorReply>,
    runner_requests: Vec<RunnerRequest>,
    runner_replies: Vec<RunnerReply>,
    events: Vec<Event>,
}

fn repo_root() -> PathBuf {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    manifest
        .ancestors()
        .nth(4)
        .map_or_else(|| manifest.clone(), PathBuf::from)
}

fn assert_roundtrip_all<T>(label: &'static str, items: &[T])
where
    T: Serialize + DeserializeOwned + TdBin + PartialEq + std::fmt::Debug,
{
    assert!(!items.is_empty(), "{label} corpus must not be empty");
    for (idx, item) in items.iter().enumerate() {
        let json = encode_json_line(label, item);
        assert!(json.is_ok(), "{label}[{idx}] JSON encode failed: {json:?}");
        if let Ok(line) = json {
            assert!(!line.contains('\n'), "{label}[{idx}] JSON line had newline");
            let decoded: Result<T, ProtocolError> = decode_json_line(label, &line);
            assert_eq!(decoded.as_ref(), Ok(item), "{label}[{idx}] JSON round-trip");
        }
        let bin = encode_tdbin(label, item);
        assert!(bin.is_ok(), "{label}[{idx}] tdbin encode failed: {bin:?}");
        if let Ok(bytes) = bin {
            let decoded: Result<T, ProtocolError> = decode_tdbin(label, &bytes);
            assert_eq!(decoded.as_ref(), Ok(item), "{label}[{idx}] tdbin round-trip");
        }
    }
}

fn load_conformance<T: DeserializeOwned + std::fmt::Debug>(rel_path: &str) -> Option<T> {
    let path = repo_root().join(rel_path);
    let raw = fs::read_to_string(&path);
    assert!(raw.is_ok(), "could not read {}: {raw:?}", path.display());
    let parsed: Result<T, _> = serde_json::from_str(&raw.ok()?);
    assert!(parsed.is_ok(), "invalid JSON in {rel_path}: {parsed:?}");
    parsed.ok()
}

#[test]
fn mutant_id_shared_conformance_table() {
    let Some(table) = load_conformance::<MutantIdTable>("tests/conformance/mutant-id-vectors.json")
    else {
        return;
    };
    assert!(table.vectors.len() >= 10, "expected >= 10 mutant-id vectors");

    for vec in &table.vectors {
        let actual = mutant_id(&MutantIdInput {
            file: &vec.file,
            operator_id: &vec.operator_id,
            original: &vec.original,
            replacement: &vec.replacement,
            enclosing_declaration: &vec.enclosing_declaration,
            occurrence: vec.occurrence,
        });
        assert_eq!(actual.len(), 16, "id length for {}", vec.name);
        assert_eq!(actual, vec.expected_id, "mutant_id mismatch for {}", vec.name);
    }

    assert_eq!(collapse_whitespace("  a\t\nb \r\n c  "), "a b c");
    assert_eq!(collapse_whitespace("   \t\n  "), "");
}

#[test]
fn protocol_corpus_json_and_tdbin_roundtrip() {
    let Some(corpus) =
        load_conformance::<ProtocolCorpus>("tests/conformance/protocol-messages.json")
    else {
        return;
    };

    assert_roundtrip_all("GeneratorRequest", &corpus.generator_requests);
    assert_roundtrip_all("GeneratorReply", &corpus.generator_replies);
    assert_roundtrip_all("RunnerRequest", &corpus.runner_requests);
    assert_roundtrip_all("RunnerReply", &corpus.runner_replies);
    assert_roundtrip_all("Event", &corpus.events);

    for reply in corpus
        .generator_replies
        .iter()
        .filter(|r| !matches!(r, GeneratorReply::GeneratorRefused(_)))
    {
        assert_eq!(validate_generator_reply(reply), Ok(()));
    }
    assert!(
        corpus
            .runner_replies
            .iter()
            .filter(|r| !matches!(r, RunnerReply::RunnerRefused(_)))
            .all(|r| validate_runner_reply(r).is_ok())
    );
}

fn assert_peer_errors<R>(
    validate: fn(&R) -> Result<(), ProtocolError>,
    bad_version: &R,
    refused: &R,
    expected_version: i64,
    role: &'static str,
    reason: &str,
) {
    assert!(matches!(
        validate(bad_version),
        Err(ProtocolError::VersionMismatch { actual, .. }) if actual == expected_version
    ));
    assert_eq!(
        validate(refused),
        Err(ProtocolError::PeerRefused {
            role,
            reason: reason.to_owned(),
        })
    );
}

#[test]
fn protocol_version_mismatch_and_refusals_return_named_errors() {
    assert_eq!(check_model_version("peer-ok", MODEL_VERSION), Ok(()));
    assert_eq!(
        check_model_version("peer-old", 0),
        Err(ProtocolError::VersionMismatch {
            peer: "peer-old".to_owned(),
            expected: MODEL_VERSION,
            actual: 0,
        })
    );

    assert_peer_errors(
        validate_generator_reply,
        &GeneratorReply::GeneratorDescribed(GeneratorInfo {
            name: "stale-gen".to_owned(),
            model_version: 99,
            ..GeneratorInfo::default()
        }),
        &GeneratorReply::GeneratorRefused("hash mismatch".to_owned()),
        99,
        "generator",
        "hash mismatch",
    );
    assert_peer_errors(
        validate_runner_reply,
        &RunnerReply::RunnerDescribed(RunnerInfo {
            name: "stale-runner".to_owned(),
            model_version: MODEL_VERSION - 1,
            ..RunnerInfo::default()
        }),
        &RunnerReply::RunnerRefused("bad workspace".to_owned()),
        MODEL_VERSION - 1,
        "runner",
        "bad workspace",
    );
}

#[test]
fn malformed_json_and_tdbin_frames_are_refused() {
    for bad_json in [
        "",
        "{not json",
        "\"UnknownVariant\"",
        "{\"Generate\":{},\"Weave\":{}}",
        "{\"Generate\":{\"root\":123}}",
    ] {
        let res: Result<GeneratorRequest, ProtocolError> =
            decode_json_line("GeneratorRequest", bad_json);
        assert!(
            matches!(res, Err(ProtocolError::MalformedJson { .. })),
            "expected MalformedJson for {bad_json}, got {res:?}"
        );
    }

    for bad_bin in [
        &[][..],
        &[0u8, 1, 2],
        &[0xffu8; 16],
        &[0x54, 0x44, 0x42, 0x4e, 0, 0, 0, 0],
    ] {
        let res: Result<RunnerReply, ProtocolError> = decode_tdbin("RunnerReply", bad_bin);
        assert!(
            matches!(res, Err(ProtocolError::MalformedTdbin { .. })),
            "expected MalformedTdbin for {bad_bin:?}, got {res:?}"
        );
    }

    let ver_err = ProtocolError::VersionMismatch {
        peer: "p".to_owned(),
        expected: 1,
        actual: 2,
    };
    assert!(ver_err.to_string().contains("expected 1, got 2"));
    assert!(
        ProtocolError::MalformedJson {
            context: "Event",
            detail: "eof".to_owned(),
        }
        .to_string()
        .contains("malformed JSON for Event: eof")
    );
    assert!(
        ProtocolError::MalformedTdbin {
            context: "Event",
            detail: "short".to_owned(),
        }
        .to_string()
        .contains("malformed tdbin frame for Event: short")
    );
    assert!(
        ProtocolError::PeerRefused {
            role: "runner",
            reason: "denied".to_owned(),
        }
        .to_string()
        .contains("runner refused request: denied")
    );
}

struct BadJson;

impl Serialize for BadJson {
    fn serialize<S: serde::Serializer>(&self, _: S) -> Result<S::Ok, S::Error> {
        Err(serde::ser::Error::custom("unserializable value"))
    }
}

struct BadTdbin;

impl tdbin::Struct for BadTdbin {
    const DATA_WORDS: u16 = 0;
    const PTR_WORDS: u16 = 0;
    const LAYOUT_HASH: u64 = 1;

    fn write_struct(&self, w: &mut tdbin::Writer, at: usize) -> Result<(), tdbin::EncodeError> {
        w.scalar(at, 99, 0)
    }

    fn read_struct(_: &tdbin::Reader<'_>, _: usize) -> Result<Self, tdbin::DecodeError> {
        Ok(Self)
    }
}

struct BadOrdinal<T>(PhantomData<T>);

impl<T: tdbin::Struct> tdbin::Struct for BadOrdinal<T> {
    const DATA_WORDS: u16 = T::DATA_WORDS;
    const PTR_WORDS: u16 = T::PTR_WORDS;
    const LAYOUT_HASH: u64 = T::LAYOUT_HASH;

    fn write_struct(&self, w: &mut tdbin::Writer, at: usize) -> Result<(), tdbin::EncodeError> {
        w.scalar(at, 0, 99)
    }

    fn read_struct(_: &tdbin::Reader<'_>, _: usize) -> Result<Self, tdbin::DecodeError> {
        Ok(Self(PhantomData))
    }
}

fn assert_unknown_variant_refused<T: tdbin::Struct + std::fmt::Debug>(label: &'static str) {
    let encoded = encode_tdbin(label, &BadOrdinal::<T>(PhantomData));
    assert!(encoded.is_ok(), "{label} forged ordinal frame must encode");
    if let Ok(bytes) = encoded {
        let decoded: Result<T, ProtocolError> = decode_tdbin(label, &bytes);
        assert!(
            matches!(decoded, Err(ProtocolError::MalformedTdbin { .. })),
            "{label} unknown ordinal must return MalformedTdbin, got {decoded:?}"
        );
    }
}

#[test]
fn command_end_defaults_unknown_ordinals_and_encode_errors() {
    assert_roundtrip_all(
        "CommandEnd",
        &[
            CommandEnd::Exited(ExitCode { code: 0 }),
            CommandEnd::Exited(ExitCode { code: 137 }),
            CommandEnd::TimedOut(Deadline { millis: 6500 }),
            CommandEnd::Died("killed by signal 9".to_owned()),
        ],
    );

    assert_roundtrip_all("SkipReason", &[SkipReason::default()]);
    assert_roundtrip_all("Status", &[Status::default()]);
    assert_roundtrip_all("RunOutcome", &[RunOutcome::default()]);
    assert_roundtrip_all("CommandEnd", &[CommandEnd::default()]);
    assert_roundtrip_all("GeneratorReply", &[GeneratorReply::default()]);
    assert_roundtrip_all("RunnerReply", &[RunnerReply::default()]);
    assert_roundtrip_all("Event", &[Event::default()]);

    assert_unknown_variant_refused::<OperatorClass>("OperatorClass");
    assert_unknown_variant_refused::<SkipReason>("SkipReason");
    assert_unknown_variant_refused::<Status>("Status");
    assert_unknown_variant_refused::<RunOutcome>("RunOutcome");
    assert_unknown_variant_refused::<CommandEnd>("CommandEnd");
    assert_unknown_variant_refused::<GeneratorRequest>("GeneratorRequest");
    assert_unknown_variant_refused::<GeneratorReply>("GeneratorReply");
    assert_unknown_variant_refused::<RunnerRequest>("RunnerRequest");
    assert_unknown_variant_refused::<RunnerReply>("RunnerReply");
    assert_unknown_variant_refused::<Event>("Event");

    assert!(matches!(
        encode_json_line("BadJson", &BadJson),
        Err(ProtocolError::MalformedJson { context: "BadJson", .. })
    ));
    assert!(matches!(
        encode_tdbin("BadTdbin", &BadTdbin),
        Err(ProtocolError::MalformedTdbin { context: "BadTdbin", .. })
    ));
}
