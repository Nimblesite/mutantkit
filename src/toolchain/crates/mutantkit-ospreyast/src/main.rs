//! Executable entry point for the `mutantkit-ospreyast` program plugin (`[ARCH-PLUGIN-FORMS]`,
//! `[GENERATOR-OSPREY]`).

use std::env;
use std::io;
use std::path::PathBuf;
use std::process::ExitCode;

use mutantkit_model::plugin::parse_protocol_value;
use mutantkit_ospreyast::{OspreyAstEngine, WireProtocol, parse_flavor, serve_stream};

struct CliArgs {
    compiler: PathBuf,
    flavor: Option<String>,
    protocol: WireProtocol,
}

fn parse_args(args: &[String]) -> Result<CliArgs, String> {
    let mut compiler = None;
    let mut flavor = None;
    let mut protocol = WireProtocol::Json;
    let mut idx = 0;
    while idx < args.len() {
        match args[idx].as_str() {
            "--compiler" => {
                let value = args
                    .get(idx + 1)
                    .ok_or_else(|| "--compiler expects a path to osprey".to_owned())?;
                compiler = Some(PathBuf::from(value));
                idx += 2;
            }
            "--flavor" => {
                let value = args
                    .get(idx + 1)
                    .ok_or_else(|| "--flavor expects a flavor name".to_owned())?;
                flavor = Some(parse_flavor(value)?);
                idx += 2;
            }
            "--protocol" => {
                let value = args
                    .get(idx + 1)
                    .ok_or_else(|| "--protocol expects json or tdbin".to_owned())?;
                protocol = parse_protocol_value(value)?;
                idx += 2;
            }
            other => return Err(format!("unknown argument '{other}'")),
        }
    }
    let compiler = compiler.ok_or_else(|| "--compiler <path> is required".to_owned())?;
    Ok(CliArgs { compiler, flavor, protocol })
}

fn run(args: &[String]) -> Result<(), String> {
    let parsed = parse_args(args)?;
    let engine = OspreyAstEngine::new(parsed.compiler, parsed.flavor);
    let stdin = io::stdin();
    let stdout = io::stdout();
    serve_stream(&engine, parsed.protocol, stdin.lock(), stdout.lock())
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if let Err(msg) = run(&args) {
        eprintln!("mutantkit-ospreyast: {msg}");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}
