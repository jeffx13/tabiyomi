//! Signal handler: async-signal-safe calls only, no alloc, locks or format

#[cfg(unix)]
pub mod imp {
    use std::os::raw::{c_char, c_int};
    use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

    static mut CRASH_PATH: [u8; 1024] = [0; 1024];
    static PATH_LEN: AtomicUsize = AtomicUsize::new(0);

    /// The handler can't lock, a torn read just garbles the line
    static mut CONTEXT: [u8; 256] = [0; 256];
    static CONTEXT_LEN: AtomicUsize = AtomicUsize::new(0);

    static INSTALLED: AtomicBool = AtomicBool::new(false);

    static mut PREVIOUS: [libc::sigaction; 5] = unsafe { std::mem::zeroed() };

    const SIGNALS: [c_int; 5] = [
        libc::SIGSEGV,
        libc::SIGBUS,
        libc::SIGILL,
        libc::SIGFPE,
        libc::SIGABRT,
    ];

    unsafe extern "C" fn handler(sig: c_int) {
        unsafe {
            let len = PATH_LEN.load(Ordering::Relaxed);
            if len > 0 {
                let fd = libc::open(
                    (&raw const CRASH_PATH) as *const c_char,
                    libc::O_WRONLY | libc::O_CREAT | libc::O_TRUNC,
                    0o644,
                );
                if fd >= 0 {
                    write_all(fd, b"signal ");
                    write_int(fd, sig as i64);
                    write_all(fd, b" ");
                    write_all(fd, signal_name(sig));
                    write_all(fd, b"\n");
                    let ctx = CONTEXT_LEN.load(Ordering::Relaxed);
                    if ctx > 0 {
                        let context = &raw const CONTEXT as *const u8;
                        write_all(fd, std::slice::from_raw_parts(context, ctx.min(255)));
                        write_all(fd, b"\n");
                    }
                    libc::close(fd);
                }
            }

            // Restore and re-raise so the OS still writes its tombstone
            match SIGNALS.iter().position(|&s| s == sig) {
                Some(i) => {
                    libc::sigaction(sig, &raw const PREVIOUS[i], std::ptr::null_mut());
                }
                None => {
                    libc::signal(sig, libc::SIG_DFL);
                }
            }
            libc::raise(sig);
        }
    }

    unsafe fn write_all(fd: c_int, bytes: &[u8]) {
        let mut written = 0usize;
        while written < bytes.len() {
            let n = unsafe {
                libc::write(
                    fd,
                    bytes.as_ptr().add(written) as *const libc::c_void,
                    bytes.len() - written,
                )
            };
            if n <= 0 {
                return;
            }
            written += n as usize;
        }
    }

    unsafe fn write_int(fd: c_int, value: i64) {
        let mut buf = [0u8; 24];
        let mut i = buf.len();
        let mut v = if value < 0 { -value } else { value };
        if v == 0 {
            i -= 1;
            buf[i] = b'0';
        }
        while v > 0 {
            i -= 1;
            buf[i] = b'0' + (v % 10) as u8;
            v /= 10;
        }
        if value < 0 {
            i -= 1;
            buf[i] = b'-';
        }
        unsafe { write_all(fd, &buf[i..]) };
    }

    fn signal_name(sig: c_int) -> &'static [u8] {
        match sig {
            libc::SIGSEGV => b"SIGSEGV",
            libc::SIGBUS => b"SIGBUS",
            libc::SIGILL => b"SIGILL",
            libc::SIGFPE => b"SIGFPE",
            libc::SIGABRT => b"SIGABRT",
            _ => b"UNKNOWN",
        }
    }

    pub fn install(path: &str) -> bool {
        let bytes = path.as_bytes();
        if bytes.is_empty() || bytes.len() >= 1023 {
            return false;
        }
        // Before the installed check, or a second path is ignored
        unsafe {
            let dst = &raw mut CRASH_PATH as *mut u8;
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), dst, bytes.len());
            *dst.add(bytes.len()) = 0;
        }
        PATH_LEN.store(bytes.len(), Ordering::SeqCst);

        if INSTALLED.load(Ordering::SeqCst) {
            return true;
        }

        for (i, sig) in SIGNALS.into_iter().enumerate() {
            unsafe {
                let mut action: libc::sigaction = std::mem::zeroed();
                action.sa_sigaction = handler as *const () as usize;
                // SA_ONSTACK lets the handler run on stack overflow
                action.sa_flags = libc::SA_ONSTACK | libc::SA_RESTART;
                libc::sigemptyset(&mut action.sa_mask);
                libc::sigaction(sig, &action, &raw mut PREVIOUS[i]);
            }
        }
        // Set last, a process forked mid-install must install its own
        INSTALLED.store(true, Ordering::SeqCst);
        true
    }

    pub fn set_context(context: &str) {
        let bytes = context.as_bytes();
        let len = bytes.len().min(255);
        unsafe {
            let dst = &raw mut CONTEXT as *mut u8;
            std::ptr::write_bytes(dst, 0, 256);
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), dst, len);
        }
        CONTEXT_LEN.store(len, Ordering::SeqCst);
    }
}

#[cfg(not(unix))]
mod imp {
    pub fn install(_path: &str) -> bool {
        false
    }
    pub fn set_context(_context: &str) {}
}

use std::ffi::CStr;
use std::os::raw::{c_char, c_int};

#[unsafe(no_mangle)]
pub unsafe extern "C" fn mangayomi_install_crash_handler(path: *const c_char) -> c_int {
    if path.is_null() {
        return 0;
    }
    match unsafe { CStr::from_ptr(path) }.to_str() {
        Ok(path) => imp::install(path) as c_int,
        Err(_) => 0,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn mangayomi_set_crash_context(context: *const c_char) {
    if context.is_null() {
        return;
    }
    if let Ok(context) = unsafe { CStr::from_ptr(context) }.to_str() {
        imp::set_context(context);
    }
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;
    use std::ffi::CString;

    fn crash_child(sig: c_int, path: &str, context: Option<&str>) -> String {
        let c_path = CString::new(path).unwrap();
        unsafe {
            let pid = libc::fork();
            assert!(pid >= 0, "fork failed");
            if pid == 0 {
                for sig in [
                    libc::SIGSEGV,
                    libc::SIGBUS,
                    libc::SIGILL,
                    libc::SIGFPE,
                    libc::SIGABRT,
                ] {
                    libc::signal(sig, libc::SIG_DFL);
                }
                mangayomi_install_crash_handler(c_path.as_ptr());
                if let Some(context) = context {
                    let c_ctx = CString::new(context).unwrap();
                    mangayomi_set_crash_context(c_ctx.as_ptr());
                }
                libc::raise(sig);
                libc::_exit(0);
            }
            let mut status = 0;
            libc::waitpid(pid, &mut status, 0);
            assert!(
                libc::WIFSIGNALED(status),
                "child exited normally, the handler swallowed the signal"
            );
            assert_eq!(libc::WTERMSIG(status), sig, "died of the wrong signal");
        }
        std::fs::read_to_string(path).unwrap_or_default()
    }

    fn temp_path(name: &str) -> String {
        let dir = std::env::temp_dir().join(format!("mangayomi_crash_{name}"));
        let _ = std::fs::remove_file(&dir);
        dir.to_string_lossy().into_owned()
    }

    #[test]
    fn records_a_segfault_and_still_dies_of_it() {
        let path = temp_path("segv");
        let written = crash_child(libc::SIGSEGV, &path, None);

        assert!(written.contains("SIGSEGV"), "got: {written:?}");
        assert!(written.contains("signal 11"), "got: {written:?}");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn records_what_the_app_was_doing() {
        let path = temp_path("context");
        let written = crash_child(libc::SIGSEGV, &path, Some("/animePlayer"));

        assert_eq!(written, "signal 11 SIGSEGV\n/animePlayer\n");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn records_an_abort_too() {
        let path = temp_path("abrt");
        let written = crash_child(libc::SIGABRT, &path, None);

        assert!(written.contains("SIGABRT"), "got: {written:?}");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_context_longer_than_the_buffer_does_not_run_off_the_end() {
        let path = temp_path("long");
        let long = "x".repeat(5000);
        let written = crash_child(libc::SIGSEGV, &path, Some(&long));

        assert!(written.contains("SIGSEGV"));
        assert!(written.len() < 1024, "wrote {} bytes", written.len());
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn installing_twice_is_harmless() {
        let path = temp_path("twice");
        unsafe {
            let pid = libc::fork();
            assert!(pid >= 0, "fork failed");
            if pid == 0 {
                let ok = imp::install(&path) && imp::install(&path);
                libc::_exit(if ok { 0 } else { 1 });
            }
            let mut status = 0;
            libc::waitpid(pid, &mut status, 0);
            assert!(libc::WIFEXITED(status), "the child crashed");
            assert_eq!(libc::WEXITSTATUS(status), 0, "an install failed");
        }
    }

    extern "C" fn earlier_handler(_sig: c_int) {
        unsafe { libc::_exit(42) };
    }

    #[test]
    fn hands_the_signal_to_the_handler_it_replaced() {
        let path = temp_path("chain");
        let c_path = CString::new(path.as_str()).unwrap();
        unsafe {
            let pid = libc::fork();
            assert!(pid >= 0, "fork failed");
            if pid == 0 {
                libc::signal(
                    libc::SIGSEGV,
                    earlier_handler as *const () as libc::sighandler_t,
                );
                mangayomi_install_crash_handler(c_path.as_ptr());
                libc::raise(libc::SIGSEGV);
                libc::_exit(0);
            }
            let mut status = 0;
            libc::waitpid(pid, &mut status, 0);
            assert!(
                libc::WIFEXITED(status) && libc::WEXITSTATUS(status) == 42,
                "the earlier handler never ran"
            );
        }
        let written = std::fs::read_to_string(&path).unwrap_or_default();
        assert!(written.contains("SIGSEGV"), "got: {written:?}");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_path_too_long_to_hold_is_refused_rather_than_truncated() {
        assert!(!imp::install(&"x".repeat(2000)));
    }
}
