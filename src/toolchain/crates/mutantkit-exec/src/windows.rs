//! Windows Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`) with deadline and parent-death polling.

use std::ffi::c_void;
use std::mem::size_of;
use std::os::windows::io::AsRawHandle;
use std::process::{Child, Command};
use std::ptr::{null_mut, without_provenance_mut};
use std::thread;
use std::time::{Duration, Instant};

use crate::{died_json, exited_json, next_sleep, timed_out_json};

const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS: u32 = 9;
const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x2000;
const TH32CS_SNAPPROCESS: u32 = 0x2;
const SYNCHRONIZE: u32 = 0x0010_0000;
const WAIT_OBJECT_0: u32 = 0;
const MAX_PATH: usize = 260;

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

#[repr(C)]
struct ProcessEntry32W {
    dw_size: u32,
    cnt_usage: u32,
    th32_process_id: u32,
    th32_default_heap_id: usize,
    th32_module_id: u32,
    cnt_threads: u32,
    th32_parent_process_id: u32,
    pc_pri_class_base: i32,
    dw_flags: u32,
    sz_exe_file: [u16; MAX_PATH],
}

impl Default for ProcessEntry32W {
    fn default() -> Self {
        Self {
            dw_size: u32::try_from(size_of::<Self>()).unwrap_or(0),
            cnt_usage: 0,
            th32_process_id: 0,
            th32_default_heap_id: 0,
            th32_module_id: 0,
            cnt_threads: 0,
            th32_parent_process_id: 0,
            pc_pri_class_base: 0,
            dw_flags: 0,
            sz_exe_file: [0; MAX_PATH],
        }
    }
}

#[allow(unsafe_code)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn CreateJobObjectW(attrs: *mut c_void, name: *const u16) -> *mut c_void;
    fn SetInformationJobObject(job: *mut c_void, class: u32, info: *const c_void, len: u32) -> i32;
    fn AssignProcessToJobObject(job: *mut c_void, process: *mut c_void) -> i32;
    fn TerminateJobObject(job: *mut c_void, exit_code: u32) -> i32;
    fn CloseHandle(handle: *mut c_void) -> i32;
    fn CreateToolhelp32Snapshot(flags: u32, pid: u32) -> *mut c_void;
    fn Process32FirstW(snapshot: *mut c_void, entry: *mut ProcessEntry32W) -> i32;
    fn Process32NextW(snapshot: *mut c_void, entry: *mut ProcessEntry32W) -> i32;
    fn OpenProcess(access: u32, inherit: i32, pid: u32) -> *mut c_void;
    fn WaitForSingleObject(handle: *mut c_void, millis: u32) -> u32;
}

struct HandleGuard(*mut c_void);

impl Drop for HandleGuard {
    #[allow(unsafe_code)]
    fn drop(&mut self) {
        unsafe {
            let _ = CloseHandle(self.0);
        }
    }
}

#[allow(unsafe_code)]
fn find_parent_pid(self_pid: u32) -> Option<u32> {
    let snap = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
    if snap.is_null() || snap == without_provenance_mut(usize::MAX) {
        return None;
    }
    let _guard = HandleGuard(snap);
    let mut entry = ProcessEntry32W::default();
    let mut ok = unsafe { Process32FirstW(snap, &raw mut entry) != 0 };
    while ok {
        if entry.th32_process_id == self_pid {
            return Some(entry.th32_parent_process_id);
        }
        ok = unsafe { Process32NextW(snap, &raw mut entry) != 0 };
    }
    None
}

#[allow(unsafe_code)]
fn open_parent() -> Option<HandleGuard> {
    let ppid = find_parent_pid(std::process::id())?;
    let handle = unsafe { OpenProcess(SYNCHRONIZE, 0, ppid) };
    (!handle.is_null()).then_some(HandleGuard(handle))
}

#[allow(unsafe_code)]
fn parent_is_dead(parent: Option<&HandleGuard>) -> bool {
    parent.is_some_and(|guard| unsafe { WaitForSingleObject(guard.0, 0) == WAIT_OBJECT_0 })
}

#[allow(unsafe_code)]
fn create_job(child: &Child) -> Option<HandleGuard> {
    let handle = unsafe { CreateJobObjectW(null_mut(), null_mut()) };
    if handle.is_null() {
        return None;
    }
    let guard = HandleGuard(handle);
    let mut info = JobObjectExtendedLimitInfo::default();
    info.basic.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    let ok = unsafe {
        SetInformationJobObject(
            guard.0,
            JOB_OBJECT_EXTENDED_LIMIT_INFORMATION_CLASS,
            (&raw const info).cast(),
            u32::try_from(size_of::<JobObjectExtendedLimitInfo>()).unwrap_or(0),
        ) != 0
            && AssignProcessToJobObject(guard.0, child.as_raw_handle()) != 0
    };
    ok.then_some(guard)
}

#[allow(unsafe_code)]
fn kill_and_reap(child: &mut Child, job: Option<&HandleGuard>) {
    if let Some(guard) = job {
        unsafe {
            let _ = TerminateJobObject(guard.0, 1);
        }
    } else {
        let _ = child.kill();
    }
    let _ = child.wait();
}

fn wait_child(child: &mut Child, deadline_ms: u64, job: Option<&HandleGuard>, parent: Option<&HandleGuard>) -> String {
    let deadline = (deadline_ms > 0).then(|| Instant::now() + Duration::from_millis(deadline_ms));
    loop {
        if let Ok(Some(status)) = child.try_wait() {
            return exited_json(status.code().unwrap_or(1));
        }
        if parent_is_dead(parent) {
            kill_and_reap(child, job);
            return died_json("parent process died");
        }
        let Some(step) = next_sleep(deadline) else {
            kill_and_reap(child, job);
            return timed_out_json(deadline_ms);
        };
        thread::sleep(step);
    }
}

pub(crate) fn execute(program: &str, args: &[String], deadline_ms: u64) -> String {
    let parent = open_parent();
    let mut child = match Command::new(program).args(args).spawn() {
        Ok(child) => child,
        Err(err) => return died_json(&format!("spawn '{program}': {err}")),
    };
    let job = create_job(&child);
    wait_child(&mut child, deadline_ms, job.as_ref(), parent.as_ref())
}
