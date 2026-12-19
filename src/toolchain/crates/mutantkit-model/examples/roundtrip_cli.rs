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
use serde::{Serialize, de::DeserializeOwned};
use serde_json::{Map, Value};
use tdbin::TdBin;

fn cycle_entry<T>(map: &Map<String, Value>, key: &'static str) -> Result<Value, String>
where
    T: Serialize + DeserializeOwned + TdBin + PartialEq,
{
    let raw = map
        .get(key)
        .ok_or_else(|| format!("missing corpus key {key}"))?;
    let items: Vec<T> = serde_json::from_value(raw.clone()).map_err(|e| format!("{key}: {e}"))?;
    let mut cycled = Vec::with_capacity(items.len());
    for (idx, item) in items.iter().enumerate() {
        let bytes = encode_tdbin(key, item).map_err(|e| format!("{key}[{idx}]: {e}"))?;
        let back: T = decode_tdbin(key, &bytes).map_err(|e| format!("{key}[{idx}]: {e}"))?;
        if &back != item {
            return Err(format!("{key}[{idx}] tdbin mismatch"));
        }
        cycled.push(back);
    }
    serde_json::to_value(&cycled).map_err(|e| format!("encode {key}: {e}"))
}

fn insert_cycled<T>(
    root: &Map<String, Value>,
    out: &mut Map<String, Value>,
    key: &'static str,
) -> Result<(), String>
where
    T: Serialize + DeserializeOwned + TdBin + PartialEq,
{
    out.insert(key.to_owned(), cycle_entry::<T>(root, key)?);
    Ok(())
}

fn cycle_file(path: &str) -> Result<Map<String, Value>, String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("read {path}: {e}"))?;
    let root: Map<String, Value> =
        serde_json::from_str(&raw).map_err(|e| format!("decode {path}: {e}"))?;
    let mut out = Map::new();
    insert_cycled::<GeneratorRequest>(&root, &mut out, "generatorRequests")?;
    insert_cycled::<GeneratorReply>(&root, &mut out, "generatorReplies")?;
    insert_cycled::<RunnerRequest>(&root, &mut out, "runnerRequests")?;
    insert_cycled::<RunnerReply>(&root, &mut out, "runnerReplies")?;
    insert_cycled::<Event>(&root, &mut out, "events")?;
    Ok(out)
}

fn run(args: &[String]) -> Result<(), String> {
    match args {
        [cmd, src, dst] if cmd == "emit" => {
            let text =
                serde_json::to_string(&cycle_file(src)?).map_err(|e| format!("encode: {e}"))?;
            fs::write(dst, text).map_err(|e| format!("write {dst}: {e}"))
        }
        [cmd, expected_path, peer_path] if cmd == "verify" => {
            if cycle_file(expected_path)? != cycle_file(peer_path)? {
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
