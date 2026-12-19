//! Executable entry point for the `mutantkit-ospreyast` program plugin (`[ARCH-PLUGIN-FORMS]`,
//! `[GENERATOR-OSPREY]`).

use std::path::PathBuf;
use std::process::ExitCode;

use mutantkit_model::plugin::run_plugin_main;
use mutantkit_ospreyast::{OspreyAstEngine, parse_flavor};

fn build_engine(args: &[String]) -> Result<OspreyAstEngine, String> {
    let mut compiler = None;
    let mut flavor = None;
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
            other => return Err(format!("unknown argument '{other}'")),
        }
    }
    let compiler = compiler.ok_or_else(|| "--compiler <path> is required".to_owned())?;
    Ok(OspreyAstEngine::new(compiler, flavor))
}

fn main() -> ExitCode {
    run_plugin_main("mutantkit-ospreyast", build_engine)
}
