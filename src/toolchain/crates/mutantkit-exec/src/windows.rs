//! Windows Job Object execution (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`) with hard deadline.

use std::ffi::c_void;
use std::mem::size_of;
use std::os::windows::io::AsRawHandle;
use std::process::{Child, Command};
use std::ptr::null_mut;
use std::thread;
use std::time::{Duration, Instant};

use crate::{died_json, exited_json, timed_out_json};

const POLL_INTERVAL: Duration = Duration::from_millis(50);
const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS: u32 = 9;
const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x2000;

#[repr(C)]
#[derive(Default)]
struct JobObjectBasicLimitInfo {
    per_process_user_time_limit: i64,
    per_job_user_time_limit: i64,
    limit_flags: u32,
    minimum_working_set_size: usize,
    maximum_working_set_size: usize,
    active_process_limit: u32,
    affinity: usize,
    priority_class: u32,
    scheduling_class: u32,
}

#[repr(C)]
#[derive(Default)]
struct IoCounters {
    read_op: u64,
    write_op: u64,
    other_op: u64,
    read_bytes: u64,
    write_bytes: u64,
    other_bytes: u64,
}

#[repr(C)]
#[derive(Default)]
struct JobObjectExtendedLimitInfo {
    basic: JobObjectBasicLimitInfo,
    io: IoCounters,
    process_memory_limit: usize,
    job_memory_limit: usize,
    peak_process_memory_used: usize,
    peak_job_memory_used: usize,
}

#[allow(unsafe_code)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn CreateJobObjectW(attrs: *mut c_void, name: *const u16) -> *mut c_void;
    fn SetInformationJobObject(
        job: *mut c_void,
        class: u32,
        info: *const c_void,
        len: u32,
    ) -> i32;
    fn AssignProcessToJobObject(job: *mut c_void, process: *mut c_void) -> i32;
    fn TerminateJobObject(job: *mut c_void, exit_code: u32) -> i32;
    fn CloseHandle(handle: *mut c_void) -> i32;
}

struct JobGuard(*mut c_void);

impl JobGuard {
    #[allow(unsafe_code)]
    fn new(child: &Child) -> Option<Self> {
        let handle = unsafe { CreateJobObjectW(null_mut(), null_mut()) };
        if handle.is_null() {
            return None;
        }
        let mut info = JobObjectExtendedLimitInfo::default();
        info.basic.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        let ok = unsafe {
            SetInformationJobObject(
                handle,
                JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
                (&raw const info).cast(),
                u32::try_from(size_of::<JobObjectExtendedLimitInfo>()).unwrap_or(0),
            ) != 0
                && AssignProcessToJobObject(handle, child.as_raw_handle()) != 0
        };
        if ok {
            Some(Self(handle))
        } else {
            unsafe {
                let _ = CloseHandle(handle);
            }
            None
        }
    }

    #[allow(unsafe_code)]
    fn terminate(&self) {
        unsafe {
            let _ = TerminateJobObject(self.0, 1);
        }
    }
}

impl Drop for JobGuard {
    #[allow(unsafe_code)]
    fn drop(&mut self) {
        unsafe {
            let _ = CloseHandle(self.0);
        }
    }
}

pub(crate) fn execute(program: &str, args: &[String], deadline_ms: u64) -> String {
    let mut child = match Command::new(program).args(args).spawn() {
        Ok(child) => child,
        Err(err) => return died_json(&format!("spawn '{program}': {err}")),
    };
    let job = JobGuard::new(&child);
    let deadline = (deadline_ms > 0).then(|| Instant::now() + Duration::from_millis(deadline_ms));
    loop {
        if let Ok(Some(status)) = child.try_wait() {
            return exited_json(status.code().unwrap_or(1));
        }
        if let Some(limit) = deadline {
            let now = Instant::now();
            if now >= limit {
                if let Some(ref guard) = job {
                    guard.terminate();
                } else {
                    let _ = child.kill();
                }
                let _ = child.wait();
                return timed_out_json(deadline_ms);
            }
            thread::sleep(POLL_INTERVAL.min(limit.saturating_duration_since(now)));
        } else {
            thread::sleep(POLL_INTERVAL);
        }
    }
}
