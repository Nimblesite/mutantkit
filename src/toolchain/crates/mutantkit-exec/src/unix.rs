//! Unix process-group execution with hard SIGKILL deadline and parent-death polling.

use std::os::unix::process::{CommandExt, ExitStatusExt, parent_id};
use std::process::{Child, Command, ExitStatus};
use std::thread;
use std::time::{Duration, Instant};

use crate::{died_json, exited_json, timed_out_json};

const POLL_INTERVAL: Duration = Duration::from_millis(50);

#[allow(unsafe_code)]
fn kill_group(leader: u32) {
    let pgid = leader.cast_signed();
    // SAFETY: `leader` is a process-group leader created via `CommandExt::process_group(0)`.
    unsafe {
        let _ = libc::kill(-pgid, libc::SIGKILL);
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

fn kill_and_reap(child: &mut Child) {
    kill_group(child.id());
    let _ = child.wait();
}

fn wait_child(child: &mut Child, deadline_ms: u64, initial_ppid: u32) -> String {
    let deadline = (deadline_ms > 0).then(|| Instant::now() + Duration::from_millis(deadline_ms));
    loop {
        if let Ok(Some(status)) = child.try_wait() {
            return status_json(status);
        }
        if parent_id() != initial_ppid {
            kill_and_reap(child);
            return died_json("parent process died");
        }
        if let Some(limit) = deadline {
            let now = Instant::now();
            if now >= limit {
                kill_and_reap(child);
                return timed_out_json(deadline_ms);
            }
            thread::sleep(POLL_INTERVAL.min(limit.saturating_duration_since(now)));
        } else {
            thread::sleep(POLL_INTERVAL);
        }
    }
}

pub(crate) fn execute(program: &str, args: &[String], deadline_ms: u64) -> String {
    let initial_ppid = parent_id();
    let mut child = match Command::new(program).args(args).process_group(0).spawn() {
        Ok(child) => child,
        Err(err) => return died_json(&format!("spawn '{program}': {err}")),
    };
    wait_child(&mut child, deadline_ms, initial_ppid)
}
