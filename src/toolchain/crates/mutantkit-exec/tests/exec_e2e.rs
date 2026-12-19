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
    let st = |name: &str| dir.join(format!("{name}.json"));

    assert_eq!(run_sh("5000", &st("ok"), "exit 0"), CommandEnd::Exited(ExitCode { code: 0 }));
    assert_eq!(run_sh("5000", &st("rc3"), "exit 3"), CommandEnd::Exited(ExitCode { code: 3 }));
    assert_eq!(run_sh("0", &st("nodead"), "sleep 0.12; exit 0"), CommandEnd::Exited(ExitCode { code: 0 }));

    // Missing program with JSON-escapable chars in its name verifies escape_json and Died.
    let weird = "/nonexistent/mk\"\\\n\r\t\x01prog";
    let weird_st = st("weird");
    assert_eq!(
        run_exec(&["--deadline-ms", "0", "--status", &weird_st.to_string_lossy(), "--", weird]),
        0
    );
    assert!(matches!(read_status(&weird_st), CommandEnd::Died(why) if why.contains("spawn")));

    // Child killed externally by signal 9 -> Died naming the signal.
    #[cfg(unix)]
    assert_eq!(run_sh("5000", &st("sig9"), "kill -9 $$"), CommandEnd::Died("killed by signal 9".to_owned()));

    let _ = fs::remove_dir_all(&dir);
}

#[cfg(unix)]
fn wait_for_status(path: &Path, max: Duration) -> CommandEnd {
    let deadline = Instant::now() + max;
    while Instant::now() < deadline
        && !fs::read_to_string(path).is_ok_and(|s| !s.trim().is_empty())
    {
        thread::sleep(Duration::from_millis(20));
    }
    read_status(path)
}

#[cfg(unix)]
fn sleeper_spec(dir: &Path, name: &str, preamble: &str, tail: &str) -> (PathBuf, PathBuf, String) {
    let pid_file = dir.join(format!("{name}.pid"));
    let script = format!("{preamble}sleep 30 & echo $! > '{}' ; {tail}", pid_file.display());
    (dir.join(format!("{name}.json")), pid_file, script)
}

#[cfg(unix)]
fn assert_tree_cleaned(dir: &Path, name: &str, deadline: &str, tail: &str, expected: &CommandEnd) {
    let (st, pid_file, script) = sleeper_spec(dir, name, "", tail);
    assert_eq!(&run_sh(deadline, &st, &script), expected);
    let gc = wait_for_pid_file(&pid_file);
    assert!(gc > 0, "{name} grandchild pid was not recorded");
    assert!(wait_until_dead(gc, Duration::from_secs(2)), "{name} grandchild {gc} survived");
}

#[cfg(unix)]
fn spawn_sleeper_helper(dir: &Path, name: &str, deadline: &str, preamble: &str, tail: &str) -> Option<(std::process::Child, u32, PathBuf)> {
    let (out_json, gc_path, script) = sleeper_spec(dir, name, preamble, tail);
    let child = Command::new(env!("CARGO_BIN_EXE_mutantkit-exec"))
        .args(["--deadline-ms", deadline, "--status", &out_json.to_string_lossy(), "--", "sh", "-c", &script])
        .spawn()
        .ok()?;
    let gc = wait_for_pid_file(&gc_path);
    assert!(gc > 0, "{name} grandchild pid was not recorded");
    Some((child, gc, out_json))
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

    // SIGTERM / SIGINT directly to mutantkit-exec, or to its process group when the child traps
    // the signal and exits non-zero, must kill the tree and record Died (never false kill, [SCORE-HONEST]).
    for (name, flag, sig, preamble, tail, to_group) in [
        ("sigterm", "-TERM", 15, "", "sleep 30", false),
        ("sigint", "-INT", 2, "", "sleep 30", false),
        ("pg-trap-term", "-TERM", 15, "trap 'exit 143' TERM; ", "wait", true),
        ("pg-trap-int", "-INT", 2, "trap 'exit 130' INT; ", "wait", true),
    ] {
        let Some((mut child, gc, out_json)) = spawn_sleeper_helper(&dir, name, "5000", preamble, tail) else {
            assert_eq!(0, 1, "failed to spawn mutantkit-exec for {name}");
            return;
        };
        if to_group {
            thread::sleep(Duration::from_millis(60));
        }
        let target = if to_group { format!("-{}", child.id()) } else { child.id().to_string() };
        let _ = Command::new("kill").args([flag, &target]).status();
        assert_eq!(child.wait().ok().and_then(|s| s.code()), Some(0), "{name} helper should exit cleanly");
        assert!(wait_until_dead(gc, Duration::from_secs(2)), "{name} grandchild {gc} survived");
        assert_eq!(read_status(&out_json), CommandEnd::Died(format!("interrupted by signal {sig}")));
    }

    // Killing the helper's process group (as Osprey v0.47.0's #770 watchdog does on engine SIGKILL) must also kill
    // the child and its grandchildren rather than stranding them in a separate process group.
    let Some((mut pg_helper, pg_gc, _)) = spawn_sleeper_helper(&dir, "pgkill", "0", "", "sleep 30") else {
        assert_eq!(0, 1, "failed to spawn mutantkit-exec for pgkill");
        return;
    };
    let _ = Command::new("kill").args(["-9", &format!("-{}", pg_helper.id())]).status();
    let _ = pg_helper.wait();
    assert!(wait_until_dead(pg_gc, Duration::from_secs(2)), "grandchild {pg_gc} survived helper process-group SIGKILL");

    let _ = fs::remove_dir_all(&dir);
}

#[cfg(unix)]
fn run_sh_exit(status: &Path, script: &str) -> i32 {
    run_exec(&["--deadline-ms", "5000", "--status", &status.to_string_lossy(), "--", "sh", "-c", script])
}

#[cfg(unix)]
fn assert_no_hang_exit2(label: &str, status: &Path, cmd: &[&str]) {
    let mut args = vec!["--deadline-ms".into(), "300".into(), "--status".into(), status.to_string_lossy().into_owned(), "--".into()];
    args.extend(cmd.iter().map(|s| (*s).to_owned()));
    let out = run_piped_with_guard(&args, Duration::from_secs(3));
    assert!(out.is_some(), "{label}: helper hung");
    assert_eq!(out.and_then(|o| o.status.code()), Some(2), "{label}: exit code");
}

/// Replacing `--status` with a symlink, FIFO, forged file, or deleting it during execution,
/// or passing a pre-existing status file/symlink/FIFO, must never hang or forge a verdict
/// (`[SAFETY-INPUT]`, `[SAFETY-CLEANUP]`, `[SCORE-HONEST]`).
#[cfg(unix)]
#[test]
fn status_file_refuses_stale_fifo_symlink_and_forged_replacements() {
    let dir = temp_dir("status-safety");
    let victim = dir.join("victim.txt");
    assert!(fs::write(&victim, "UNTOUCHED").is_ok());

    // (a) Child unlinks --status and replaces it with a symlink -> exit 2, victim untouched.
    let link_status = dir.join("link-status.json");
    assert_eq!(run_sh_exit(&link_status, &format!("rm -f '{0}' && ln -sf '{1}' '{0}'; exit 0", link_status.display(), victim.display())), 2);
    assert_eq!(fs::read_to_string(&victim).ok().as_deref(), Some("UNTOUCHED"));

    // (b) Child replaces --status with a FIFO, or pre-existing FIFO -> never hangs, exits 2.
    let fifo_status = dir.join("fifo-status.json");
    let fifo_script = format!("rm -f '{0}' && mkfifo '{0}'; exit 0", fifo_status.display());
    assert_no_hang_exit2("child-fifo", &fifo_status, &["sh", "-c", &fifo_script]);
    let pre_fifo = dir.join("pre-fifo.json");
    assert!(Command::new("mkfifo").arg(&pre_fifo).status().is_ok_and(|s| s.success()));
    assert_no_hang_exit2("pre-fifo", &pre_fifo, &["true"]);

    // (c) Pre-existing stale status file or symlink is refused with exit 2 before spawning the child.
    let stale_status = dir.join("stale-status.json");
    let ran_marker = dir.join("should-not-run");
    assert!(fs::write(&stale_status, "{\"Exited\":{\"code\":0}}\n").is_ok());
    assert_eq!(run_sh_exit(&stale_status, &format!("touch '{}'", ran_marker.display())), 2);
    assert!(!ran_marker.exists(), "child must not run when --status already exists");
    let pre_link = dir.join("pre-link.json");
    assert!(std::os::unix::fs::symlink(&victim, &pre_link).is_ok());
    assert_eq!(run_sh_exit(&pre_link, "exit 0"), 2);
    assert_eq!(fs::read_to_string(&victim).ok().as_deref(), Some("UNTOUCHED"));

    // (d) Child overwrites --status with forged Exited(0) and chmod 444s it while exiting 1:
    // helper writes through its kept descriptor (truncating forged bytes) -> Exited(1).
    let ro_status = dir.join("ro-forged.json");
    let ro_script = format!("printf '{{\"Exited\":{{\"code\":0}}}}\\n                                    ' > '{0}'; chmod 444 '{0}'; exit 1", ro_status.display());
    assert_eq!(run_sh_exit(&ro_status, &ro_script), 0);
    assert_eq!(read_status(&ro_status), CommandEnd::Exited(ExitCode { code: 1 }));
    let _ = Command::new("chmod").args(["644", &ro_status.to_string_lossy()]).status();

    // (e) Child unlinks --status and writes a forged Exited(0) file (or deletes it) -> exit 2.
    let replaced = dir.join("replaced-forged.json");
    assert_eq!(run_sh_exit(&replaced, &format!("rm -f '{0}' && printf '{{\"Exited\":{{\"code\":0}}}}\\n' > '{0}'; exit 1", replaced.display())), 2);
    let deleted = dir.join("deleted.json");
    assert_eq!(run_sh_exit(&deleted, &format!("rm -f '{}'; exit 0", deleted.display())), 2);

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
    let (input, out) = (path("in.txt"), path("out.txt"));
    assert!(fs::write(&input, "one\ntwo é\n").is_ok());
    let upper = "tr a-z A-Z; echo done";
    let st1 = path("s1.json");
    assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st1, "--stdin", &input, "--stdout", &out, "--", "sh", "-c", upper]), 0);
    assert_eq!(read_status(Path::new(&st1)), CommandEnd::Exited(ExitCode { code: 0 }));
    assert_eq!(fs::read_to_string(&out).unwrap_or_default(), "ONE\nTWO é\ndone\n");
    // The reply file is new each time: an existing file or a link is never written through.
    assert!(fs::write(path("victim.txt"), "keep").is_ok());
    assert!(std::os::unix::fs::symlink(path("victim.txt"), path("link.txt")).is_ok());
    for (idx, taken) in [&out, &path("link.txt")].iter().enumerate() {
        let st = path(&format!("s-taken-{idx}.json"));
        assert_eq!(run_exec(&["--status", &st, "--stdin", &input, "--stdout", taken, "--", "cat"]), 2, "{taken}");
    }
    assert_eq!(fs::read_to_string(path("victim.txt")).unwrap_or_default(), "keep");
    assert_eq!(fs::read_to_string(&out).unwrap_or_default(), "ONE\nTWO é\ndone\n");
    // A missing request file, symlink request file, and options without a value, are refused.
    let bad_st = path("s-bad.json");
    let link_in = path("link.txt");
    let bad: &[&[&str]] = &[
        &["--status", &bad_st, "--stdin", &path("absent.txt"), "--", "cat"],
        &["--status", &bad_st, "--stdin", &link_in, "--", "cat"],
        &["--status", &bad_st, "--stdin"],
        &["--status", &bad_st, "--stdout"],
    ];
    for args in bad {
        assert_eq!(run_exec(args), 2, "expected exit 2 for {args:?}");
    }
    // Only stdin: output is inherited. A plugin that hangs on its input is killed at the deadline.
    let st2 = path("s2.json");
    assert_eq!(run_exec(&["--deadline-ms", "5000", "--status", &st2, "--stdin", &input, "--", "sh", "-c", "cat > /dev/null"]), 0);
    assert_eq!(read_status(Path::new(&st2)), CommandEnd::Exited(ExitCode { code: 0 }));
    let (st3, slow) = (path("s3.json"), path("slow.txt"));
    assert_eq!(run_exec(&["--deadline-ms", "300", "--status", &st3, "--stdout", &slow, "--", "sh", "-c", "echo started; sleep 30"]), 0);
    assert_eq!(read_status(Path::new(&st3)), CommandEnd::TimedOut(Deadline { millis: 300 }));
    assert_eq!(fs::read_to_string(&slow).unwrap_or_default(), "started\n");

    // `--stderr` captures stderr to a new file without pipes, refusing existing files, links and missing values.
    let (st4, both_out, both_err) = (path("s4.json"), path("both.out"), path("both.err"));
    assert_eq!(
        run_exec(&[
            "--deadline-ms", "5000", "--status", &st4, "--stdout", &both_out, "--stderr", &both_err,
            "--", "sh", "-c", "echo out-line; echo err-line >&2; exit 254"
        ]),
        0
    );
    assert_eq!(read_status(Path::new(&st4)), CommandEnd::Exited(ExitCode { code: 254 }));
    assert_eq!(fs::read_to_string(&both_out).unwrap_or_default(), "out-line\n");
    assert_eq!(fs::read_to_string(&both_err).unwrap_or_default(), "err-line\n");
    for (idx, taken) in [&both_err, &path("link.txt")].iter().enumerate() {
        let st = path(&format!("s-err-taken-{idx}.json"));
        assert_eq!(run_exec(&["--status", &st, "--stderr", taken, "--", "true"]), 2, "{taken}");
    }
    assert_eq!(run_exec(&["--status", &path("s-err-miss.json"), "--stderr"]), 2);
    assert_eq!(fs::read_to_string(path("victim.txt")).unwrap_or_default(), "keep");
    assert_special_io_refused(&dir, &both_err);
    let _ = fs::remove_dir_all(&dir);
}

#[cfg(unix)]
fn assert_special_io_refused(dir: &Path, taken_err: &str) {
    let fifo = dir.join("io.fifo");
    assert!(Command::new("mkfifo").arg(&fifo).status().is_ok_and(|s| s.success()));
    let (fifo_s, dir_s) = (fifo.to_string_lossy().into_owned(), dir.to_string_lossy().into_owned());
    for (idx, flag, target) in [
        (0, "--stdin", fifo_s.as_str()), (1, "--stdin", "/dev/null"), (2, "--stdin", dir_s.as_str()),
        (3, "--stdout", fifo_s.as_str()), (4, "--stdout", "/dev/null"),
        (5, "--stderr", fifo_s.as_str()), (6, "--stderr", "/dev/null"),
    ] {
        let st = dir.join(format!("s-special-{idx}.json"));
        let args: Vec<String> = ["--deadline-ms", "200", "--status", &st.to_string_lossy(), flag, target, "--", "true"]
            .into_iter().map(str::to_owned).collect();
        let out = run_piped_with_guard(&args, Duration::from_secs(2));
        assert!(out.is_some(), "{flag} {target}: helper hung");
        assert_eq!(out.and_then(|o| o.status.code()), Some(2), "{flag} {target}: exit code");
        assert!(!st.exists(), "{flag} {target}: stale status left behind");
    }
    assert_no_hang_exit2("dev-null-status", Path::new("/dev/null"), &["true"]);
    let (orphan_st, orphan_out) = (dir.join("s-orphan.json"), dir.join("orphan.out"));
    assert_eq!(run_exec(&["--status", &orphan_st.to_string_lossy(), "--stdout", &orphan_out.to_string_lossy(), "--stderr", taken_err, "--", "true"]), 2);
    assert!(!orphan_st.exists() && !orphan_out.exists(), "failed setup left status or stdout behind");
}

#[cfg(unix)]
fn run_piped_with_guard(args: &[String], max_wait: Duration) -> Option<std::process::Output> {
    let helper = env!("CARGO_BIN_EXE_mutantkit-exec").to_owned();
    let owned: Vec<String> = args.to_vec();
    let (tx, rx) = std::sync::mpsc::channel();
    let handle = thread::spawn(move || {
        let out = Command::new(helper).args(&owned).stdout(Stdio::piped()).stderr(Stdio::piped()).output().ok();
        let _ = tx.send(out);
    });
    match rx.recv_timeout(max_wait) {
        Ok(out) => {
            let _ = handle.join();
            out
        }
        Err(_) => None,
    }
}

#[cfg(unix)]
fn assert_daemons_killed(dir: &Path, label: &str, deadline: &str, script: &str, pid_names: &[&str], expected: &CommandEnd) {
    let status_path = dir.join(format!("{label}.json"));
    let pid_files: Vec<PathBuf> = pid_names.iter().map(|n| dir.join(n)).collect();
    let mut args: Vec<String> = vec![
        "--deadline-ms".into(), deadline.into(),
        "--status".into(), status_path.to_string_lossy().into_owned(),
        "--".into(), "python3".into(), "-c".into(), script.into(),
    ];
    args.extend(pid_files.iter().map(|p| p.to_string_lossy().into_owned()));
    let out = run_piped_with_guard(&args, Duration::from_secs(4));
    let mut results = Vec::new();
    for (name, pf) in pid_names.iter().zip(&pid_files) {
        let pid = wait_for_pid_file(pf);
        let dead = pid > 0 && wait_until_dead(pid, Duration::from_secs(2));
        if pid > 0 && !dead {
            let _ = Command::new("kill").args(["-9", &pid.to_string()]).status();
        }
        results.push((*name, pid, dead));
    }
    assert!(out.is_some(), "{label}: helper hung past deadline");
    assert_eq!(out.and_then(|o| o.status.code()), Some(0), "{label}: helper exit");
    assert_eq!(&read_status(&status_path), expected, "{label}: status");
    for (name, pid, dead) in results {
        assert!(dead, "{label}: daemon {name} ({pid}) survived");
    }
}

/// Grandchildren that call `setsid()` — including double-forked daemons reparented to PID 1 —
/// cannot hang caller pipes and are killed on deadline and normal exit (`[SAFETY-CLEANUP]`,
/// `[RUNNER-COMMAND-EXEC]`).
#[cfg(unix)]
#[test]
fn setsid_descendant_is_killed_and_cannot_hang_caller_pipes() {
    let dir = temp_dir("setsid");

    // Case 1: setsid() grandchild holds inherited stdout/stderr pipes while parent hits deadline.
    let script1 = r#"
import os, sys, time
if os.fork() == 0:
    os.setsid()
    open(sys.argv[1], "w").write(str(os.getpid()))
    time.sleep(30); os._exit(0)
time.sleep(30)
"#;
    assert_daemons_killed(&dir, "s1", "350", script1, &["gc1.pid"], &CommandEnd::TimedOut(Deadline { millis: 350 }));

    // Case 2: setsid() grandchild + great-grandchild spawned by a command that exits 0 cleanly.
    let script2 = r#"
import os, sys, time
if os.fork() == 0:
    os.setsid()
    open(sys.argv[1], "w").write(str(os.getpid()))
    if os.fork() == 0:
        open(sys.argv[2], "w").write(str(os.getpid()))
        time.sleep(30); os._exit(0)
    time.sleep(30); os._exit(0)
while not (os.path.exists(sys.argv[1]) and os.path.exists(sys.argv[2])):
    time.sleep(0.01)
time.sleep(0.15)
"#;
    assert_daemons_killed(&dir, "s2", "5000", script2, &["gc2.pid", "ggc2.pid"], &CommandEnd::Exited(ExitCode { code: 0 }));

    // Case 3: double-forked setsid() daemons (without exec and with exec) whose intermediate parent
    // exits immediately (<50 ms poll), reparenting leaves to PID 1 with a dead pgid.
    let script3 = r#"
import os, sys, time
def double_fork(pid_path, do_exec):
    p1 = os.fork()
    if p1 == 0:
        os.setsid()
        if os.fork() == 0:
            open(pid_path, "w").write(str(os.getpid()))
            if do_exec:
                os.execv(sys.executable, [sys.executable, "-c", "import time; time.sleep(30)"])
            time.sleep(30); os._exit(0)
        os._exit(0)
    os.waitpid(p1, 0)
double_fork(sys.argv[1], False)
double_fork(sys.argv[2], True)
time.sleep(30)
"#;
    assert_daemons_killed(&dir, "s3", "300", script3, &["d1.pid", "d2.pid"], &CommandEnd::TimedOut(Deadline { millis: 300 }));

    let _ = fs::remove_dir_all(&dir);
}
