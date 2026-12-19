//! Cross-language wire round-trip helper (`[PROTOCOL-MESSAGES]`).
//!
//! - `emit <corpus.json> <out.json>`: decode JSON -> round-trip via tdbin -> write JSON.
//! - `verify <expected.json> <peer.json>`: decode both JSON files and assert equality + tdbin.

use std::env;
use std::fs;
use std::process::ExitCode;

use mutantkit_model::{
    Event, GeneratorReply, GeneratorRequest, RunnerReply, RunnerRequest, decode_tdbin, encode_tdbin,
};
use serde::{Deserialize, Serialize};
use tdbin::TdBin;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ProtocolCorpus {
    generator_requests: Vec<GeneratorRequest>,
    generator_replies: Vec<GeneratorReply>,
    runner_requests: Vec<RunnerRequest>,
    runner_replies: Vec<RunnerReply>,
    events: Vec<Event>,
}

fn tdbin_cycle<T: TdBin + PartialEq>(label: &'static str, items: &[T]) -> Result<Vec<T>, String> {
    let mut out = Vec::with_capacity(items.len());
    for (idx, item) in items.iter().enumerate() {
        let bytes = encode_tdbin(label, item).map_err(|e| format!("{label}[{idx}]: {e}"))?;
        let back: T = decode_tdbin(label, &bytes).map_err(|e| format!("{label}[{idx}]: {e}"))?;
        if &back != item {
            return Err(format!("{label}[{idx}] tdbin mismatch"));
        }
        out.push(back);
    }
    Ok(out)
}

fn cycle_corpus(corpus: &ProtocolCorpus) -> Result<ProtocolCorpus, String> {
    Ok(ProtocolCorpus {
        generator_requests: tdbin_cycle("GeneratorRequest", &corpus.generator_requests)?,
        generator_replies: tdbin_cycle("GeneratorReply", &corpus.generator_replies)?,
        runner_requests: tdbin_cycle("RunnerRequest", &corpus.runner_requests)?,
        runner_replies: tdbin_cycle("RunnerReply", &corpus.runner_replies)?,
        events: tdbin_cycle("Event", &corpus.events)?,
    })
}

fn load_corpus(path: &str) -> Result<ProtocolCorpus, String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("read {path}: {e}"))?;
    serde_json::from_str(&raw).map_err(|e| format!("decode {path}: {e}"))
}

fn run(args: &[String]) -> Result<(), String> {
    match args {
        [cmd, src, dst] if cmd == "emit" => {
            let cycled = cycle_corpus(&load_corpus(src)?)?;
            let text = serde_json::to_string(&cycled).map_err(|e| format!("encode: {e}"))?;
            fs::write(dst, text).map_err(|e| format!("write {dst}: {e}"))
        }
        [cmd, expected_path, peer_path] if cmd == "verify" => {
            let expected = cycle_corpus(&load_corpus(expected_path)?)?;
            let peer = cycle_corpus(&load_corpus(peer_path)?)?;
            if expected != peer {
                return Err("cross-language corpus mismatch between peers".to_owned());
            }
            Ok(())
        }
        _ => Err("usage: roundtrip_cli emit <src> <dst> | verify <expected> <peer>".to_owned()),
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(msg) => {
            eprintln!("roundtrip_cli: {msg}");
            ExitCode::FAILURE
        }
    }
}
