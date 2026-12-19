//! Executable entry point for the `mutantkit-treesitter` program plugin (`[ARCH-PLUGIN-FORMS]`).

use std::path::PathBuf;
use std::process::ExitCode;

use mutantkit_model::plugin::run_plugin_main;
use mutantkit_treesitter::{GeneratorEngine, load_pack};

fn build_engine(args: &[String]) -> Result<GeneratorEngine, String> {
    let mut packs = Vec::new();
    let mut idx = 0;
    while idx < args.len() {
        if args[idx] == "--pack" {
            let value = args
                .get(idx + 1)
                .ok_or_else(|| "--pack expects a directory path".to_owned())?;
            packs.push(PathBuf::from(value));
            idx += 2;
        } else {
            return Err(format!("unknown argument '{}'", args[idx]));
        }
    }
    if packs.is_empty() {
        return Err("at least one --pack <dir> is required".to_owned());
    }
    let loaded = packs
        .iter()
        .map(|dir| load_pack(dir).map_err(|err| err.to_string()))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(GeneratorEngine::new(loaded))
}

fn main() -> ExitCode {
    run_plugin_main("mutantkit-treesitter", build_engine)
}
