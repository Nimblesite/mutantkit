//! Executable entry point for the `mutantkit-treesitter` program plugin (`[ARCH-PLUGIN-FORMS]`).

use std::env;
use std::io;
use std::path::PathBuf;
use std::process::ExitCode;

use mutantkit_treesitter::{GeneratorEngine, WireProtocol, load_pack, serve_stream};

struct CliArgs {
    packs: Vec<PathBuf>,
    protocol: WireProtocol,
}

fn parse_args(args: &[String]) -> Result<CliArgs, String> {
    let mut packs = Vec::new();
    let mut protocol = WireProtocol::Json;
    let mut idx = 0;
    while idx < args.len() {
        match args[idx].as_str() {
            "--pack" => {
                let value = args
                    .get(idx + 1)
                    .ok_or_else(|| "--pack expects a directory path".to_owned())?;
                packs.push(PathBuf::from(value));
                idx += 2;
            }
            "--protocol" => {
                let value = args
                    .get(idx + 1)
                    .ok_or_else(|| "--protocol expects json or tdbin".to_owned())?;
                protocol = match value.as_str() {
                    "json" => WireProtocol::Json,
                    "tdbin" => WireProtocol::Tdbin,
                    other => return Err(format!("unknown protocol '{other}' (use json or tdbin)")),
                };
                idx += 2;
            }
            other => return Err(format!("unknown argument '{other}'")),
        }
    }
    if packs.is_empty() {
        return Err("at least one --pack <dir> is required".to_owned());
    }
    Ok(CliArgs { packs, protocol })
}

fn run(args: &[String]) -> Result<(), String> {
    let parsed = parse_args(args)?;
    let mut loaded = Vec::with_capacity(parsed.packs.len());
    for dir in &parsed.packs {
        loaded.push(load_pack(dir).map_err(|err| err.to_string())?);
    }
    let engine = GeneratorEngine::new(loaded);
    let stdin = io::stdin();
    let stdout = io::stdout();
    serve_stream(&engine, parsed.protocol, stdin.lock(), stdout.lock())
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if let Err(msg) = run(&args) {
        eprintln!("mutantkit-treesitter: {msg}");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}
