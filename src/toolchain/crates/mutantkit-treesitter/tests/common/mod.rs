//! Shared test harness for driving the compiled `mutantkit-treesitter` program plugin.

#![allow(dead_code)]

use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

pub use mutantkit_model::plugin::sha256_hex;
use mutantkit_model::{
    GenerateJob, GeneratorReply, GeneratorRequest, Mutant, SourceFile, decode_json_line,
    decode_tdbin, encode_json_line, encode_tdbin,
};

pub fn mutant_byte_range(m: &Mutant) -> (usize, usize) {
    (
        usize::try_from(m.span.start_byte).unwrap_or(usize::MAX),
        usize::try_from(m.span.end_byte).unwrap_or(usize::MAX),
    )
}
use mutantkit_treesitter::WireProtocol;

pub fn pack_dir(lang: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(format!("../../../../packs/{lang}"))
}

pub fn make_temp_project(label: &str, files: &[(&str, &str)]) -> Option<PathBuf> {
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

fn send_requests(
    protocol: WireProtocol,
    mut stdin: impl Write,
    requests: &[GeneratorRequest],
) -> Result<(), String> {
    for req in requests {
        match protocol {
            WireProtocol::Json => {
                let line = encode_json_line("GeneratorRequest", req).map_err(|e| e.to_string())?;
                writeln!(stdin, "{line}").map_err(|e| e.to_string())?;
            }
            WireProtocol::Tdbin => {
                let bytes = encode_tdbin("GeneratorRequest", req).map_err(|e| e.to_string())?;
                let len = u32::try_from(bytes.len()).map_err(|_| "frame overflow".to_owned())?;
                stdin.write_all(&len.to_be_bytes()).map_err(|e| e.to_string())?;
                stdin.write_all(&bytes).map_err(|e| e.to_string())?;
            }
        }
    }
    Ok(())
}

fn read_replies(protocol: WireProtocol, mut stdout: impl Read) -> Result<Vec<GeneratorReply>, String> {
    let mut replies = Vec::new();
    match protocol {
        WireProtocol::Json => {
            for line in BufReader::new(stdout).lines() {
                let text = line.map_err(|e| e.to_string())?;
                replies.push(decode_json_line("GeneratorReply", &text).map_err(|e| e.to_string())?);
            }
        }
        WireProtocol::Tdbin => {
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

pub fn run_plugin(
    packs: &[PathBuf],
    protocol: WireProtocol,
    requests: &[GeneratorRequest],
) -> Result<Vec<GeneratorReply>, String> {
    let mut args = Vec::with_capacity(packs.len() * 2 + 2);
    for pack in packs {
        args.push("--pack".to_owned());
        args.push(pack.to_string_lossy().into_owned());
    }
    args.push("--protocol".to_owned());
    args.push(if protocol == WireProtocol::Json { "json" } else { "tdbin" }.to_owned());
    let mut child = Command::new(env!("CARGO_BIN_EXE_mutantkit-treesitter"))
        .args(&args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("spawn plugin: {e}"))?;
    let stdin = child.stdin.take().ok_or("missing stdin")?;
    let stdout = child.stdout.take().ok_or("missing stdout")?;
    send_requests(protocol, stdin, requests)?;
    let replies = read_replies(protocol, stdout)?;
    let status = child.wait().map_err(|e| e.to_string())?;
    if !status.success() {
        return Err(format!("plugin exited {status}"));
    }
    Ok(replies)
}

pub fn generate_one(
    pack: &Path,
    root: &Path,
    rel: &str,
    bytes: &[u8],
    language: &str,
    ops: &[&str],
) -> GeneratorReply {
    let req = GeneratorRequest::Generate(GenerateJob {
        root: root.to_string_lossy().into_owned(),
        files: vec![SourceFile {
            path: rel.to_owned(),
            content_hash: sha256_hex(bytes),
            language: language.to_owned(),
        }],
        operator_ids: ops.iter().map(|s| (*s).to_owned()).collect(),
    });
    run_plugin(&[pack.to_path_buf()], WireProtocol::Json, &[req, GeneratorRequest::StopGenerator])
        .ok()
        .and_then(|r| r.into_iter().next())
        .unwrap_or_else(|| GeneratorReply::GeneratorRefused("empty".to_owned()))
}
