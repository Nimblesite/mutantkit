//! Process-tree execution helper with hard deadline and parent-death cleanup
//! (`[RUNNER-COMMAND-EXEC]`, `[RUNNER-TIMEOUT]`, `[SAFETY-CLEANUP]`).

#[cfg(unix)]
mod unix;
#[cfg(windows)]
mod windows;

use std::env;
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::{Duration, Instant};

pub(crate) const POLL_INTERVAL: Duration = Duration::from_millis(50);

pub(crate) fn next_sleep(deadline: Option<Instant>) -> Option<Duration> {
    match deadline {
        None => Some(POLL_INTERVAL),
        Some(limit) => limit
            .checked_duration_since(Instant::now())
            .map(|rem| POLL_INTERVAL.min(rem)),
    }
}

/// Parsed CLI invocation for `mutantkit-exec`.
struct Config {
    deadline_ms: u64,
    status_path: PathBuf,
    program: String,
    args: Vec<String>,
}

fn parse_deadline(raw: &str) -> Result<u64, String> {
    raw.parse::<u64>()
        .map_err(|_| format!("invalid --deadline-ms '{raw}'"))
}

fn parse_args(cli: &[String]) -> Result<Config, String> {
    let mut deadline_ms = 0u64;
    let mut status_path: Option<PathBuf> = None;
    let mut idx = 0;
    while idx < cli.len() {
        match cli[idx].as_str() {
            "--deadline-ms" => {
                let raw = cli.get(idx + 1).ok_or("--deadline-ms expects milliseconds")?;
                deadline_ms = parse_deadline(raw)?;
                idx += 2;
            }
            "--status" => {
                let raw = cli.get(idx + 1).ok_or("--status expects a file path")?;
                status_path = Some(PathBuf::from(raw));
                idx += 2;
            }
            "--" => {
                let program = cli.get(idx + 1).ok_or("missing program after --")?.clone();
                let args = cli[idx + 2..].to_vec();
                let status_path = status_path.ok_or("--status <file> is required")?;
                return Ok(Config { deadline_ms, status_path, program, args });
            }
            other => return Err(format!("unknown argument '{other}'")),
        }
    }
    Err("usage: mutantkit-exec --deadline-ms <N> --status <file> -- <program> [args...]".to_owned())
}

pub(crate) fn escape_json(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if c < ' ' => out.push(' '),
            c => out.push(c),
        }
    }
    out
}

pub(crate) fn died_json(why: &str) -> String {
    format!(r#"{{"Died":"{}"}}"#, escape_json(why))
}

pub(crate) fn exited_json(code: i32) -> String {
    format!(r#"{{"Exited":{{"code":{code}}}}}"#)
}

pub(crate) fn timed_out_json(millis: u64) -> String {
    format!(r#"{{"TimedOut":{{"millis":{millis}}}}}"#)
}

fn write_status(path: &Path, json: &str) -> std::io::Result<()> {
    let mut opts = fs::OpenOptions::new();
    opts.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        opts.custom_flags(libc::O_NOFOLLOW);
    }
    #[cfg(windows)]
    if fs::symlink_metadata(path).is_ok_and(|meta| meta.file_type().is_symlink()) {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidInput,
            "refusing symlink status path",
        ));
    }
    let mut file = opts.open(path)?;
    writeln!(file, "{json}")
}

fn run(argv: &[String]) -> Result<(), String> {
    let cfg = parse_args(argv)?;
    #[cfg(unix)]
    let json = unix::execute(&cfg.program, &cfg.args, cfg.deadline_ms);
    #[cfg(windows)]
    let json = windows::execute(&cfg.program, &cfg.args, cfg.deadline_ms);
    write_status(&cfg.status_path, &json)
        .map_err(|err| format!("cannot write status {}: {err}", cfg.status_path.display()))
}

fn main() -> ExitCode {
    let argv: Vec<String> = env::args().skip(1).collect();
    if let Err(msg) = run(&argv) {
        eprintln!("mutantkit-exec: {msg}");
        return ExitCode::from(2);
    }
    ExitCode::SUCCESS
}
