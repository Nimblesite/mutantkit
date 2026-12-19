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
use std::process::{Command, ExitCode, Stdio};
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
#[derive(Default)]
struct Config {
    deadline_ms: u64,
    status_path: Option<PathBuf>,
    stdin_path: Option<PathBuf>,
    stdout_path: Option<PathBuf>,
    stderr_path: Option<PathBuf>,
}

const USAGE: &str = "usage: mutantkit-exec --deadline-ms <N> --status <new-file> [--stdin <file>] [--stdout <new-file>] [--stderr <new-file>] -- <program> [args...]";

fn parse_deadline(raw: &str) -> Result<u64, String> {
    raw.parse::<u64>()
        .map_err(|_| format!("invalid --deadline-ms '{raw}'"))
}

/// Stores the value of one option; the options before `--`.
fn set_option(cfg: &mut Config, flag: &str, raw: Option<&String>) -> Result<(), String> {
    let value = raw.ok_or_else(|| format!("{flag} expects a value"))?;
    match flag {
        "--deadline-ms" => cfg.deadline_ms = parse_deadline(value)?,
        "--status" => cfg.status_path = Some(PathBuf::from(value)),
        "--stdin" => cfg.stdin_path = Some(PathBuf::from(value)),
        "--stdout" => cfg.stdout_path = Some(PathBuf::from(value)),
        "--stderr" => cfg.stderr_path = Some(PathBuf::from(value)),
        other => return Err(format!("unknown argument '{other}'")),
    }
    Ok(())
}

/// The options, then the program and its arguments after `--`.
fn parse_args(cli: &[String]) -> Result<(Config, &[String]), String> {
    let mut cfg = Config::default();
    let mut idx = 0;
    while idx < cli.len() {
        if cli[idx] == "--" {
            return Ok((cfg, &cli[idx + 1..]));
        }
        set_option(&mut cfg, &cli[idx], cli.get(idx + 1))?;
        idx += 2;
    }
    Err(USAGE.to_owned())
}

fn require_regular(file: fs::File, action: &str, flag: &str, path: &Path) -> Result<fs::File, String> {
    if !file.metadata().is_ok_and(|meta| meta.is_file()) {
        return Err(format!("cannot {action} {flag} {}: not a regular file", path.display()));
    }
    #[cfg(unix)]
    unix::clear_nonblock(&file);
    Ok(file)
}

fn open_new_file(flag: &str, path: &Path, exclusive_share: bool) -> Result<fs::File, String> {
    let mut opts = fs::OpenOptions::new();
    opts.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        let _ = exclusive_share;
        opts.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    }
    #[cfg(windows)]
    if exclusive_share {
        use std::os::windows::fs::OpenOptionsExt as _;
        opts.share_mode(0);
    }
    let file = opts
        .open(path)
        .map_err(|err| format!("cannot create {flag} {}: {err}", path.display()))?;
    require_regular(file, "create", flag, path)
}

fn open_output(flag: &str, path: Option<&Path>) -> Result<Stdio, String> {
    match path {
        Some(p) => open_new_file(flag, p, false).map(Stdio::from),
        None => Ok(Stdio::null()),
    }
}

fn open_stdin(path: &Path) -> Result<fs::File, String> {
    let mut opts = fs::OpenOptions::new();
    opts.read(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        opts.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    }
    #[cfg(windows)]
    if fs::symlink_metadata(path).is_ok_and(|meta| meta.file_type().is_symlink()) {
        return Err(format!("cannot read --stdin {}: refusing symlink", path.display()));
    }
    let file = opts
        .open(path)
        .map_err(|err| format!("cannot read --stdin {}: {err}", path.display()))?;
    require_regular(file, "read", "--stdin", path)
}

/// The command with its input read from `--stdin` (else null), and its stdout/stderr written to new `--stdout` /
/// `--stderr` files (else null). Never letting a child inherit the caller's stdout/stderr pipes prevents a leaked
/// descendant from hanging the engine past the deadline (`[SAFETY-CLEANUP]`, `[SAFETY-INPUT]`).
fn command(cfg: &Config, program: &str, args: &[String]) -> Result<Command, String> {
    let stdin = match &cfg.stdin_path {
        Some(path) => Stdio::from(open_stdin(path)?),
        None => Stdio::null(),
    };
    let stdout = open_output("--stdout", cfg.stdout_path.as_deref())?;
    let stderr = match open_output("--stderr", cfg.stderr_path.as_deref()) {
        Ok(s) => s,
        Err(err) => {
            drop(stdout);
            if let Some(out) = &cfg.stdout_path {
                let _ = fs::remove_file(out);
            }
            return Err(err);
        }
    };
    let mut cmd = Command::new(program);
    cmd.args(args).stdin(stdin).stdout(stdout).stderr(stderr);
    Ok(cmd)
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

fn open_status(path: &Path) -> Result<fs::File, String> {
    open_new_file("--status", path, true)
}

#[cfg(unix)]
fn verify_status_identity(file: &fs::File, path: &Path) -> std::io::Result<()> {
    use std::os::unix::fs::MetadataExt as _;
    let fd_meta = file.metadata()?;
    let path_meta = fs::symlink_metadata(path)?;
    if (fd_meta.dev(), fd_meta.ino()) != (path_meta.dev(), path_meta.ino()) {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidInput,
            "status path was replaced during execution",
        ));
    }
    Ok(())
}

fn write_status(file: &mut fs::File, path: &Path, json: &str) -> std::io::Result<()> {
    file.set_len(0)?;
    writeln!(file, "{json}")?;
    #[cfg(unix)]
    verify_status_identity(file, path)?;
    #[cfg(not(unix))]
    let _ = path;
    Ok(())
}

fn run(cli: &[String]) -> Result<(), String> {
    let (cfg, rest) = parse_args(cli)?;
    let (program, args) = rest.split_first().ok_or("missing program after --")?;
    let status_path = cfg.status_path.as_deref().ok_or("--status <file> is required")?;
    let mut status_file = open_status(status_path)?;
    let cmd = match command(&cfg, program, args) {
        Ok(cmd) => cmd,
        Err(err) => {
            drop(status_file);
            let _ = fs::remove_file(status_path);
            return Err(err);
        }
    };
    #[cfg(unix)]
    let json = unix::execute(cmd, program, cfg.deadline_ms);
    #[cfg(windows)]
    let json = windows::execute(cmd, program, cfg.deadline_ms);
    write_status(&mut status_file, status_path, &json)
        .map_err(|err| format!("cannot write status {}: {err}", status_path.display()))
}

fn main() -> ExitCode {
    let argv: Vec<String> = env::args().skip(1).collect();
    if let Err(msg) = run(&argv) {
        eprintln!("mutantkit-exec: {msg}");
        return ExitCode::from(2);
    }
    ExitCode::SUCCESS
}
