//! Stdin/stdout request-reply framing for JSON lines and length-prefixed tdbin (`[PROTOCOL-FRAMING]`).

use std::io::{BufRead, Read, Write};

use mutantkit_model::{
    GeneratorReply, GeneratorRequest, decode_json_line, decode_tdbin, encode_json_line,
    encode_tdbin,
};

use crate::generate::GeneratorEngine;

/// Wire encoding spoken by the program plugin (`[PROTOCOL-FRAMING]`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WireProtocol {
    /// One JSON object per line (`--protocol json`).
    Json,
    /// 4-byte big-endian length prefix followed by one tdbin message (`--protocol tdbin`).
    Tdbin,
}

fn dispatch(engine: &GeneratorEngine, req: GeneratorRequest) -> Option<GeneratorReply> {
    match req {
        GeneratorRequest::DescribeGenerator => {
            Some(GeneratorReply::GeneratorDescribed(engine.describe()))
        }
        GeneratorRequest::Generate(job) => Some(engine.generate(&job)),
        GeneratorRequest::Weave(_) => Some(GeneratorReply::GeneratorRefused(
            "schemata weaving is not supported by mutantkit-treesitter".to_owned(),
        )),
        GeneratorRequest::StopGenerator => None,
    }
}

const MAX_TDBIN_FRAME_BYTES: usize = 64 * 1024 * 1024;

fn read_tdbin_header<R: Read>(reader: &mut R) -> Result<Option<usize>, String> {
    let mut header = [0u8; 4];
    let mut read_total = 0;
    while read_total < 4 {
        match reader.read(&mut header[read_total..]) {
            Ok(0) if read_total == 0 => return Ok(None),
            Ok(0) => return Err(format!("truncated frame header: got {read_total} of 4 bytes")),
            Ok(n) => read_total += n,
            Err(err) if err.kind() == std::io::ErrorKind::Interrupted => {}
            Err(err) => return Err(format!("read frame length: {err}")),
        }
    }
    let len = u32::from_be_bytes(header) as usize;
    if len > MAX_TDBIN_FRAME_BYTES {
        return Err(format!("frame length {len} exceeds maximum {MAX_TDBIN_FRAME_BYTES}"));
    }
    Ok(Some(len))
}

fn read_tdbin_frame<R: Read>(reader: &mut R) -> Result<Option<Vec<u8>>, String> {
    let Some(len) = read_tdbin_header(reader)? else {
        return Ok(None);
    };
    let mut payload = vec![0u8; len];
    reader
        .read_exact(&mut payload)
        .map_err(|err| format!("read frame payload: {err}"))?;
    Ok(Some(payload))
}

fn write_tdbin_frame<W: Write>(writer: &mut W, reply: &GeneratorReply) -> Result<(), String> {
    let bytes = encode_tdbin("GeneratorReply", reply).map_err(|err| err.to_string())?;
    let len = u32::try_from(bytes.len()).map_err(|_| "reply frame exceeds u32".to_owned())?;
    writer
        .write_all(&len.to_be_bytes())
        .and_then(|()| writer.write_all(&bytes))
        .and_then(|()| writer.flush())
        .map_err(|err| format!("write frame: {err}"))
}

fn write_json_frame<W: Write>(writer: &mut W, reply: &GeneratorReply) -> Result<(), String> {
    let line = encode_json_line("GeneratorReply", reply).map_err(|err| err.to_string())?;
    writer
        .write_all(line.as_bytes())
        .and_then(|()| writer.write_all(b"\n"))
        .and_then(|()| writer.flush())
        .map_err(|err| format!("write line: {err}"))
}

/// Serve `GeneratorRequest` messages from `input` and write `GeneratorReply` frames to `output`.
///
/// # Errors
/// Returns an error if an underlying I/O write fails.
pub fn serve_stream<R: BufRead, W: Write>(
    engine: &GeneratorEngine,
    protocol: WireProtocol,
    mut input: R,
    mut output: W,
) -> Result<(), String> {
    match protocol {
        WireProtocol::Json => serve_json(engine, &mut input, &mut output),
        WireProtocol::Tdbin => serve_tdbin(engine, &mut input, &mut output),
    }
}

fn handle_decoded(
    engine: &GeneratorEngine,
    decoded: Result<GeneratorRequest, mutantkit_model::ProtocolError>,
) -> Option<GeneratorReply> {
    match decoded {
        Ok(req) => dispatch(engine, req),
        Err(err) => Some(GeneratorReply::GeneratorRefused(err.to_string())),
    }
}

fn serve_json<R: BufRead, W: Write>(
    engine: &GeneratorEngine,
    input: &mut R,
    output: &mut W,
) -> Result<(), String> {
    let mut line = String::new();
    loop {
        line.clear();
        let read = input
            .read_line(&mut line)
            .map_err(|err| format!("read stdin: {err}"))?;
        if read == 0 {
            return Ok(());
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let Some(reply) = handle_decoded(engine, decode_json_line("GeneratorRequest", trimmed))
        else {
            return Ok(());
        };
        write_json_frame(output, &reply)?;
    }
}

fn serve_tdbin<R: Read, W: Write>(
    engine: &GeneratorEngine,
    input: &mut R,
    output: &mut W,
) -> Result<(), String> {
    while let Some(frame) = read_tdbin_frame(input)? {
        let Some(reply) = handle_decoded(engine, decode_tdbin("GeneratorRequest", &frame)) else {
            return Ok(());
        };
        write_tdbin_frame(output, &reply)?;
    }
    Ok(())
}
