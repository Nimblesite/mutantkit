//! End-to-end tests driving the compiled `mutantkit-exec` binary over real OS processes
//! (`[RUNNER-COMMAND-EXEC]`, `[RUNNER-TIMEOUT]`, `[SAFETY-CLEANUP]`).

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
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
        .stderr(Stdio::null())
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

fn run_sh(deadline: &str, status: &Path, script: &str) -> CommandEnd {
    let st = status.to_string_lossy().into_owned();
    assert_eq!(run_exec(&["--deadline-ms", deadline, "--status", &st, "--", "sh", "-c", script]), 0);
    read_status(status)
}

#[test]
fn exit_codes_missing_program_signal_and_no_deadline() {
    let dir = temp_dir("basic");
    let st = dir.join("status.json");
    let st_s = st.to_string_lossy().into_owned();

    assert_eq!(run_sh("5000", &st, "exit 0"), CommandEnd::Exited(ExitCode { code: 0 }));
    assert_eq!(run_sh("5000", &st, "exit 3"), CommandEnd::Exited(ExitCode { code: 3 }));
    assert_eq!(run_sh("0", &st, "sleep 0.12; exit 0"), CommandEnd::Exited(ExitCode { code: 0 }));

    // Missing program with JSON-escapable chars in its name verifies escape_json and Died.
    let weird = "/nonexistent/mk\"\\\n\r\t\x01prog";
    assert_eq!(run_exec(&["--deadline-ms", "0", "--status", &st_s, "--", weird]), 0);
    assert!(matches!(read_status(&st), CommandEnd::Died(why) if why.contains("spawn")));

    // Child killed externally by signal 9 -> Died naming the signal.
    #[cfg(unix)]
    assert_eq!(run_sh("5000", &st, "kill -9 $$"), CommandEnd::Died("killed by signal 9".to_owned()));

    let _ = fs::remove_dir_all(&dir);
}

#[cfg(unix)]
fn wait_for_status(path: &Path, max: Duration) -> CommandEnd {
    let deadline = Instant::now() + max;
    while Instant::now() < deadline && !path.exists() {
        thread::sleep(Duration::from_millis(20));
    }
    read_status(path)
}

#[cfg(unix)]
fn assert_tree_cleaned(dir: &Path, name: &str, deadline: &str, tail: &str, expected: &CommandEnd) {
    let st = dir.join(format!("{name}.json"));
    let pid_file = dir.join(format!("{name}.pid"));
    let script = format!("sleep 30 & echo $! > '{}' ; {tail}", pid_file.display());
    assert_eq!(&run_sh(deadline, &st, &script), expected);
    let gc = wait_for_pid_file(&pid_file);
    assert!(gc > 0, "{name} grandchild pid was not recorded");
    assert!(wait_until_dead(gc, Duration::from_secs(2)), "{name} grandchild {gc} survived");
}

#[cfg(unix)]
#[test]
fn deadline_kills_entire_process_tree_and_parent_death_cleans_grandchildren() {
    let dir = temp_dir("trees");
    assert_tree_cleaned(&dir, "leaked", "5000", "exit 0", &CommandEnd::Exited(ExitCode { code: 0 }));
    assert_tree_cleaned(&dir, "timeout", "400", "sleep 30", &CommandEnd::TimedOut(Deadline { millis: 400 }));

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
    assert!(wait_until_dead(gc2, Duration::from_secs(2)), "grandchild {gc2} survived parent SIGKILL");
    assert_eq!(wait_for_status(&st2, Duration::from_secs(2)), CommandEnd::Died("parent process died".to_owned()));

    // SIGTERM and SIGINT directly to mutantkit-exec must also kill the child process group.
    for (name, flag, sig) in [("sigterm", "-TERM", 15), ("sigint", "-INT", 2)] {
        let out_json = dir.join(format!("{name}.json"));
        let gc_path = dir.join(format!("{name}.pid"));
        let script = format!("sleep 30 & echo $! > '{}' ; sleep 30", gc_path.display());
        let Ok(mut child) = Command::new(helper)
            .args(["--deadline-ms", "0", "--status", &out_json.to_string_lossy(), "--", "sh", "-c", &script])
            .spawn()
        else {
            assert_eq!(0, 1, "failed to spawn mutantkit-exec for {name}");
            return;
        };
        let gc = wait_for_pid_file(&gc_path);
        assert!(gc > 0, "{name} grandchild pid was not recorded");
        let _ = Command::new("kill").args([flag, &child.id().to_string()]).status();
        assert_eq!(child.wait().ok().and_then(|s| s.code()), Some(0), "{name} helper should exit cleanly after cleanup");
        assert!(wait_until_dead(gc, Duration::from_secs(2)), "{name} grandchild {gc} survived");
        assert_eq!(read_status(&out_json), CommandEnd::Died(format!("interrupted by signal {sig}")));
    }

    // Symlink at --status must be refused (O_NOFOLLOW) so a child cannot redirect status writes.
    let victim = dir.join("victim.txt");
    let link_status = dir.join("link-status.json");
    assert!(fs::write(&victim, "UNTOUCHED").is_ok());
    let link_script = format!("ln -sf '{}' '{}' ; exit 0", victim.display(), link_status.display());
    assert_eq!(
        run_exec(&["--deadline-ms", "5000", "--status", &link_status.to_string_lossy(), "--", "sh", "-c", &link_script]),
        2
    );
    assert_eq!(fs::read_to_string(&victim).ok().as_deref(), Some("UNTOUCHED"));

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
        &["--unknown", "value", "--", "true"],
        &["--deadline-ms", "10", "--status", "/nonexistent-mk-dir-xyz/status.json", "--", "sh", "-c", "exit 0"],
    ];
    for args in bad_cases {
        assert_eq!(run_exec(args), 2, "expected exit 2 for {args:?}");
    }
    let _ = fs::remove_dir_all(&dir);
}

/// A plugin program is driven through files: its requests are read from `--stdin`, its replies land in a new
/// `--stdout` file, under the same deadline (`[PROTOCOL-FRAMING]`, `[SAFETY-CLEANUP]`, `[SAFETY-INPUT]`).
#[cfg(unix)]
#[test]
fn stdin_and_stdout_files_carry_a_plugin_conversation() {
    let dir = temp_dir("io");
    let path = |name: &str| dir.join(name).to_string_lossy().into_owned();
    let (st, input, out) = (path("s.json"), path("in.txt"), path("out.txt"));
    assert!(fs::write(&input, "one\ntwo é\n").is_ok());
    let upper = "tr a-z A-Z; echo done";
    assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st, "--stdin", &input, "--stdout", &out, "--", "sh", "-c", upper]), 0);
    assert_eq!(read_status(Path::new(&st)), CommandEnd::Exited(ExitCode { code: 0 }));
    assert_eq!(fs::read_to_string(&out).unwrap_or_default(), "ONE\nTWO é\ndone\n");
    // The reply file is new each time: an existing file or a link is never written through.
    assert!(fs::write(path("victim.txt"), "keep").is_ok());
    assert!(std::os::unix::fs::symlink(path("victim.txt"), path("link.txt")).is_ok());
    for taken in [&out, &path("link.txt")] {
        assert_eq!(run_exec(&["--status", &st, "--stdin", &input, "--stdout", taken, "--", "cat"]), 2, "{taken}");
    }
    assert_eq!(fs::read_to_string(path("victim.txt")).unwrap_or_default(), "keep");
    assert_eq!(fs::read_to_string(&out).unwrap_or_default(), "ONE\nTWO é\ndone\n");
    // A missing request file, and options without a value, are usage errors.
    let bad: &[&[&str]] = &[
        &["--status", &st, "--stdin", &path("absent.txt"), "--", "cat"],
        &["--status", &st, "--stdin"],
        &["--status", &st, "--stdout"],
    ];
    for args in bad {
        assert_eq!(run_exec(args), 2, "expected exit 2 for {args:?}");
    }
    // Only stdin: output is inherited. A plugin that hangs on its input is killed at the deadline.
    assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st, "--stdin", &input, "--", "sh", "-c", "cat > /dev/null"]), 0);
    assert_eq!(read_status(Path::new(&st)), CommandEnd::Exited(ExitCode { code: 0 }));
    let slow = path("slow.txt");
    assert_eq!(run_exec(&["--deadline-ms", "300", "--status", &st, "--stdout", &slow, "--", "sh", "-c", "echo started; sleep 30"]), 0);
    assert_eq!(read_status(Path::new(&st)), CommandEnd::TimedOut(Deadline { millis: 300 }));
    assert_eq!(fs::read_to_string(&slow).unwrap_or_default(), "started\n");
    let _ = fs::remove_dir_all(&dir);
}
