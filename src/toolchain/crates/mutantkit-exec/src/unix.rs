//! Unix process-tree execution with hard SIGKILL deadline, descendant tracking and parent-death polling.

use std::collections::HashSet;
use std::os::unix::process::{CommandExt, ExitStatusExt, parent_id};
use std::process::{Child, Command, ExitStatus};
use std::sync::atomic::{AtomicI32, Ordering};
use std::thread;
use std::time::{Duration, Instant};

use crate::{died_json, exited_json, next_sleep, timed_out_json};

static SIGNALED: AtomicI32 = AtomicI32::new(0);

extern "C" fn record_signal(sig: libc::c_int) {
    SIGNALED.store(sig, Ordering::SeqCst);
}

#[allow(unsafe_code)]
fn install_signal_handlers() {
    let handler = record_signal as *const () as libc::sighandler_t;
    for sig in [libc::SIGINT, libc::SIGTERM, libc::SIGHUP] {
        // SAFETY: `record_signal` only stores to an `AtomicI32` (async-signal-safe).
        unsafe {
            let _ = libc::signal(sig, handler);
        }
    }
}

#[cfg(target_os = "linux")]
#[allow(unsafe_code)]
fn enable_subreaper() {
    // SAFETY: PR_SET_CHILD_SUBREAPER with arg2=1 reparents orphaned descendants to this helper.
    unsafe {
        let _ = libc::prctl(libc::PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0);
    }
}

#[cfg(target_os = "macos")]
#[allow(unsafe_code)]
fn pid_bsd_info(raw_pid: i32, self_pid: u32) -> Option<(u32, u32, u32)> {
    unsafe extern "C" {
        fn proc_pidinfo(
            pid: libc::c_int,
            flavor: libc::c_int,
            arg: u64,
            buffer: *mut libc::c_void,
            buffersize: libc::c_int,
        ) -> libc::c_int;
    }
    let info_size = libc::c_int::try_from(std::mem::size_of::<libc::proc_bsdinfo>()).unwrap_or(0);
    let mut info: libc::proc_bsdinfo = unsafe { std::mem::zeroed() };
    let got = unsafe {
        proc_pidinfo(raw_pid, libc::PROC_PIDTBSDINFO, 0, (&raw mut info).cast(), info_size)
    };
    (got == info_size && info.pbi_pid > 1 && info.pbi_pid != self_pid)
        .then_some((info.pbi_pid, info.pbi_ppid, info.pbi_pgid))
}

#[cfg(target_os = "macos")]
#[allow(unsafe_code)]
fn snapshot_processes() -> Vec<(u32, u32, u32)> {
    unsafe extern "C" {
        fn proc_listallpids(buffer: *mut libc::c_void, buffersize: libc::c_int) -> libc::c_int;
    }
    let self_pid = std::process::id();
    let count = unsafe { proc_listallpids(std::ptr::null_mut(), 0) };
    let cap = usize::try_from(count).unwrap_or(0).saturating_add(64);
    let mut pids = vec![0i32; cap];
    let bytes = libc::c_int::try_from(pids.len() * std::mem::size_of::<i32>()).unwrap_or(0);
    let filled = unsafe { proc_listallpids(pids.as_mut_ptr().cast(), bytes) };
    let n = usize::try_from(filled).unwrap_or(0).min(pids.len());
    pids[..n].iter().filter_map(|&p| pid_bsd_info(p, self_pid)).collect()
}

#[cfg(target_os = "linux")]
fn parse_proc_stat(pid: u32, text: &str) -> Option<(u32, u32, u32)> {
    let (_, tail) = text.rsplit_once(')')?;
    let mut cols = tail.split_whitespace();
    let _state = cols.next()?;
    Some((pid, cols.next()?.parse().ok()?, cols.next()?.parse().ok()?))
}

#[cfg(target_os = "linux")]
fn snapshot_processes() -> Vec<(u32, u32, u32)> {
    let self_pid = std::process::id();
    let mut out = Vec::new();
    for entry in std::fs::read_dir("/proc").into_iter().flatten().flatten() {
        if let Ok(pid) = entry.file_name().to_string_lossy().parse::<u32>()
            && pid > 1
            && pid != self_pid
            && let Ok(text) = std::fs::read_to_string(entry.path().join("stat"))
            && let Some(row) = parse_proc_stat(pid, &text)
        {
            out.push(row);
        }
    }
    out
}

#[cfg(not(any(target_os = "macos", target_os = "linux")))]
fn snapshot_processes() -> Vec<(u32, u32, u32)> {
    Vec::new()
}

fn collect_descendants(leader: u32, tracked: &mut HashSet<u32>) {
    let procs = snapshot_processes();
    #[cfg(target_os = "linux")]
    let self_pid = std::process::id();
    let mut changed = true;
    while changed {
        changed = false;
        for &(pid, ppid, pgid) in &procs {
            #[cfg(target_os = "linux")]
            let adopted = ppid == self_pid;
            #[cfg(not(target_os = "linux"))]
            let adopted = false;
            if adopted || tracked.contains(&ppid) || pgid == leader || tracked.contains(&pgid) {
                changed |= tracked.insert(pid);
            }
        }
    }
}

#[allow(unsafe_code)]
fn kill_group(leader: u32) {
    let pgid = leader.cast_signed();
    // SAFETY: `leader` is a process-group leader created via `CommandExt::process_group(0)`.
    unsafe {
        let _ = libc::kill(-pgid, libc::SIGKILL);
    }
}

#[allow(unsafe_code)]
fn kill_tree(leader: u32, tracked: &mut HashSet<u32>) {
    collect_descendants(leader, tracked);
    kill_group(leader);
    for &pid in tracked.iter() {
        // SAFETY: every tracked pid is a discovered descendant of `child` (> 1, != self).
        unsafe {
            let _ = libc::kill(pid.cast_signed(), libc::SIGKILL);
        }
    }
}

fn status_json(status: ExitStatus) -> String {
    if let Some(code) = status.code() {
        exited_json(code)
    } else {
        let sig = status.signal().unwrap_or(0);
        died_json(&format!("killed by signal {sig}"))
    }
}

fn kill_and_reap(child: &mut Child, tracked: &mut HashSet<u32>) {
    kill_tree(child.id(), tracked);
    let _ = child.wait();
}

fn wait_child(child: &mut Child, deadline_ms: u64, initial_ppid: u32) -> String {
    let deadline = (deadline_ms > 0).then(|| Instant::now() + Duration::from_millis(deadline_ms));
    let mut tracked = HashSet::from([child.id()]);
    loop {
        collect_descendants(child.id(), &mut tracked);
        if let Ok(Some(status)) = child.try_wait() {
            kill_tree(child.id(), &mut tracked);
            return status_json(status);
        }
        let sig = SIGNALED.load(Ordering::SeqCst);
        if sig != 0 {
            kill_and_reap(child, &mut tracked);
            return died_json(&format!("interrupted by signal {sig}"));
        }
        if parent_id() != initial_ppid {
            kill_and_reap(child, &mut tracked);
            return died_json("parent process died");
        }
        let Some(step) = next_sleep(deadline) else {
            kill_and_reap(child, &mut tracked);
            return timed_out_json(deadline_ms);
        };
        thread::sleep(step);
    }
}

pub(crate) fn execute(mut cmd: Command, program: &str, deadline_ms: u64) -> String {
    install_signal_handlers();
    #[cfg(target_os = "linux")]
    enable_subreaper();
    let initial_ppid = parent_id();
    let mut child = match cmd.process_group(0).spawn() {
        Ok(child) => child,
        Err(err) => return died_json(&format!("spawn '{program}': {err}")),
    };
    wait_child(&mut child, deadline_ms, initial_ppid)
}
