//! End-to-end tests driving the compiled `mutantkit-exec` binary over real OS processes
//! (`[RUNNER-COMMAND-EXEC]`, `[RUNNER-TIMEOUT]`, `[SAFETY-CLEANUP]`).

use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};

use mutantkit_model::{CommandEnd, Deadline, ExitCode, decode_json_line};

fn temp_dir(label: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("mk-exec-{label}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    assert!(fs::create_dir_all(&dir).is_ok());
    dir
}

fn read_status(path: &Path) -> CommandEnd {
    let raw = fs::read_to_string(path).unwrap_or_default();
    let trimmed = raw.trim();
    match decode_json_line("CommandEnd", trimmed) {
        Ok(end) => end,
        Err(err) => {
            assert_eq!(format!("{err}"), "", "bad CommandEnd JSON: {trimmed}");
            CommandEnd::Died(String::new())
        }
    }
}

fn run_exec(args: &[&str]) -> i32 {
    Command::new(env!("CARGO_BIN_EXE_mutantkit-exec"))
        .args(args)
        .status()
        .ok()
        .and_then(|s| s.code())
        .unwrap_or(-1)
}

#[cfg(unix)]
fn pid_alive(pid: u32) -> bool {
    Command::new("kill")
        .args(["-0", &pid.to_string()])
        .status()
        .is_ok_and(|s| s.success())
}

#[cfg(unix)]
fn wait_for_pid_file(path: &Path) -> u32 {
    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        if let Ok(text) = fs::read_to_string(path)
            && let Ok(pid) = text.trim().parse::<u32>()
        {
            return pid;
        }
        thread::sleep(Duration::from_millis(20));
    }
    0
}

#[cfg(unix)]
fn wait_until_dead(pid: u32, max: Duration) -> bool {
    let deadline = Instant::now() + max;
    while Instant::now() < deadline {
        if !pid_alive(pid) {
            return true;
        }
        thread::sleep(Duration::from_millis(25));
    }
    !pid_alive(pid)
}

#[test]
fn exit_codes_missing_program_signal_and_no_deadline() {
    let dir = temp_dir("basic");
    let st = dir.join("status.json");
    let st_s = st.to_string_lossy().into_owned();

    assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st_s, "--", "sh", "-c", "exit 0"]), 0);
    assert_eq!(read_status(&st), CommandEnd::Exited(ExitCode { code: 0 }));

    assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st_s, "--", "sh", "-c", "exit 3"]), 0);
    assert_eq!(read_status(&st), CommandEnd::Exited(ExitCode { code: 3 }));

    // Deadline 0 disables timeout and polls until normal completion.
    assert_eq!(run_exec(&["--deadline-ms", "0", "--status", &st_s, "--", "sh", "-c", "sleep 0.12; exit 0"]), 0);
    assert_eq!(read_status(&st), CommandEnd::Exited(ExitCode { code: 0 }));

    // Missing program with JSON-escapable chars in its name verifies escape_json and Died.
    let weird = "/nonexistent/mk\"\\\n\r\t\x01prog";
    assert_eq!(run_exec(&["--deadline-ms", "0", "--status", &st_s, "--", weird]), 0);
    assert!(matches!(read_status(&st), CommandEnd::Died(why) if why.contains("spawn")));

    // Child killed externally by signal 9 -> Died naming the signal.
    #[cfg(unix)]
    {
        assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st_s, "--", "sh", "-c", "kill -9 $$"]), 0);
        assert_eq!(read_status(&st), CommandEnd::Died("killed by signal 9".to_owned()));
    }

    let _ = fs::remove_dir_all(&dir);
}

#[cfg(unix)]
#[test]
fn deadline_kills_entire_process_tree_and_parent_death_cleans_grandchildren() {
    let dir = temp_dir("trees");
    let st1 = dir.join("timeout.json");
    let pid1_file = dir.join("gc1.pid");
    let script1 = format!("sleep 30 & echo $! > '{}' ; sleep 30", pid1_file.display());
    assert_eq!(
        run_exec(&["--deadline-ms", "200", "--status", &st1.to_string_lossy(), "--", "sh", "-c", &script1]),
        0
    );
    assert_eq!(read_status(&st1), CommandEnd::TimedOut(Deadline { millis: 200 }));
    let gc1 = wait_for_pid_file(&pid1_file);
    assert!(gc1 > 0, "grandchild pid was not recorded");
    assert!(wait_until_dead(gc1, Duration::from_secs(1)), "grandchild {gc1} survived deadline kill");

    // Parent death: spawn a parent shell that runs mutantkit-exec, then SIGKILL the parent shell.
    let st2 = dir.join("pdeath.json");
    let pid2_file = dir.join("gc2.pid");
    let helper = env!("CARGO_BIN_EXE_mutantkit-exec");
    let Ok(mut parent) = Command::new("sh")
        .args([
            "-c",
            r#""$1" --deadline-ms 0 --status "$2" -- sh -c 'sleep 30 & echo $! > "$1"; sleep 30' _ "$3" & wait"#,
            "_",
            helper,
            &st2.to_string_lossy(),
            &pid2_file.to_string_lossy(),
        ])
        .spawn()
    else {
        assert_eq!(0, 1, "failed to spawn parent shell");
        return;
    };
    let gc2 = wait_for_pid_file(&pid2_file);
    assert!(gc2 > 0, "grandchild 2 pid was not recorded");
    let _ = Command::new("kill").args(["-9", &parent.id().to_string()]).status();
    let _ = parent.wait();
    assert!(wait_until_dead(gc2, Duration::from_secs(1)), "grandchild {gc2} survived parent SIGKILL");
    thread::sleep(Duration::from_millis(120));
    assert_eq!(read_status(&st2), CommandEnd::Died("parent process died".to_owned()));

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn usage_errors_and_unwritable_status_exit_2() {
    let dir = temp_dir("usage");
    let st = dir.join("s.json");
    let st_s = st.to_string_lossy().into_owned();
    let bad_cases: &[&[&str]] = &[
        &[],
        &["--deadline-ms"],
        &["--deadline-ms", "nope", "--status", &st_s, "--", "true"],
        &["--status"],
        &["--status", &st_s, "--"],
        &["--deadline-ms", "10", "--", "true"],
        &["--unknown"],
        &["--deadline-ms", "10", "--status", "/nonexistent-mk-dir-xyz/status.json", "--", "sh", "-c", "exit 0"],
    ];
    for args in bad_cases {
        assert_eq!(run_exec(args), 2, "expected exit 2 for {args:?}");
    }
    let _ = fs::remove_dir_all(&dir);
}
