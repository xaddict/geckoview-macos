//! Safe wrapper over the GeckoView C ABI (`gecko_view.h`).
//!
//! Everything must run on the main thread, which Gecko owns; the types here are `!Send`/`!Sync`.

use std::cell::RefCell;
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::rc::Rc;

mod sys {
    use super::*;

    #[repr(C)]
    pub struct gv_session {
        _private: [u8; 0],
    }

    #[repr(C)]
    pub struct gv_session_callbacks {
        pub struct_size: usize,
        pub user_data: *mut c_void,
        pub on_page_start: Option<unsafe extern "C" fn(*mut gv_session, *const c_char, *mut c_void)>,
        pub on_page_stop: Option<unsafe extern "C" fn(*mut gv_session, bool, *mut c_void)>,
        pub on_progress: Option<unsafe extern "C" fn(*mut gv_session, c_int, *mut c_void)>,
        pub on_location_change: Option<unsafe extern "C" fn(*mut gv_session, *const c_char, *mut c_void)>,
        pub on_can_go_back: Option<unsafe extern "C" fn(*mut gv_session, bool, *mut c_void)>,
        pub on_can_go_forward: Option<unsafe extern "C" fn(*mut gv_session, bool, *mut c_void)>,
    }

    extern "C" {
        pub fn gv_run(
            argc: c_int,
            argv: *mut *mut c_char,
            ready: Option<unsafe extern "C" fn(*mut c_void)>,
            user_data: *mut c_void,
        ) -> c_int;
        pub fn gv_main_after(seconds: f64, f: Option<unsafe extern "C" fn(*mut c_void)>, user_data: *mut c_void);
        pub fn gv_session_create() -> *mut gv_session;
        pub fn gv_session_destroy(s: *mut gv_session);
        pub fn gv_session_set_callbacks(s: *mut gv_session, cb: *const gv_session_callbacks);
        pub fn gv_session_use_default_prompts(s: *mut gv_session);
        pub fn gv_session_open(s: *mut gv_session) -> bool;
        pub fn gv_session_close(s: *mut gv_session);
        pub fn gv_session_load_uri(s: *mut gv_session, uri: *const c_char);
        pub fn gv_session_reload(s: *mut gv_session);
        pub fn gv_session_stop(s: *mut gv_session);
        pub fn gv_session_go_back(s: *mut gv_session);
        pub fn gv_session_go_forward(s: *mut gv_session);
        pub fn gv_session_set_active(s: *mut gv_session, active: bool);
        pub fn gv_session_view(s: *mut gv_session) -> *mut c_void;
        pub fn gv_session_show_in_window(s: *mut gv_session, w: c_int, h: c_int, title: *const c_char);
        pub fn gv_session_save_snapshot(s: *mut gv_session, path: *const c_char) -> bool;
        pub fn gv_session_click(s: *mut gv_session, x: f64, y: f64);
    }
}

/// Starts Gecko and runs the application event loop on the calling (main) thread.
/// `ready` runs once Gecko can open sessions. Returns only when Gecko quits.
pub fn run(args: &[String], ready: impl FnOnce() + 'static) -> i32 {
    unsafe extern "C" fn trampoline(data: *mut c_void) {
        let f = Box::from_raw(data as *mut Option<Box<dyn FnOnce()>>);
        if let Some(f) = *f {
            f();
        }
    }
    let cargs: Vec<CString> = args.iter().map(|a| CString::new(a.as_str()).unwrap()).collect();
    let mut argv: Vec<*mut c_char> = cargs.iter().map(|a| a.as_ptr() as *mut c_char).collect();
    argv.push(std::ptr::null_mut());
    let data = Box::into_raw(Box::new(Some(Box::new(ready) as Box<dyn FnOnce()>)));
    unsafe { sys::gv_run(cargs.len() as c_int, argv.as_mut_ptr(), Some(trampoline), data as *mut c_void) }
}

/// Runs `f` on the main thread after `seconds`.
pub fn main_after(seconds: f64, f: impl FnOnce() + 'static) {
    unsafe extern "C" fn trampoline(data: *mut c_void) {
        let f = Box::from_raw(data as *mut Box<dyn FnOnce()>);
        f();
    }
    let data = Box::into_raw(Box::new(Box::new(f) as Box<dyn FnOnce()>));
    unsafe { sys::gv_main_after(seconds, Some(trampoline), data as *mut c_void) }
}

#[derive(Default)]
struct Handlers {
    page_start: Option<Box<dyn FnMut(&str)>>,
    page_stop: Option<Box<dyn FnMut(bool)>>,
    progress: Option<Box<dyn FnMut(i32)>>,
    location: Option<Box<dyn FnMut(&str)>>,
    can_go_back: Option<Box<dyn FnMut(bool)>>,
    can_go_forward: Option<Box<dyn FnMut(bool)>>,
}

/// One browsing session (one GeckoView window).
pub struct Session {
    raw: *mut sys::gv_session,
    handlers: Rc<RefCell<Handlers>>,
}

fn handlers_of<'a>(data: *mut c_void) -> &'a RefCell<Handlers> {
    unsafe { &*(data as *const RefCell<Handlers>) }
}

unsafe fn text(p: *const c_char) -> String {
    CStr::from_ptr(p).to_string_lossy().into_owned()
}

impl Session {
    pub fn new() -> Session {
        let raw = unsafe { sys::gv_session_create() };
        let handlers = Rc::new(RefCell::new(Handlers::default()));

        unsafe extern "C" fn page_start(_: *mut sys::gv_session, url: *const c_char, d: *mut c_void) {
            if let Some(f) = handlers_of(d).borrow_mut().page_start.as_mut() { f(&text(url)) }
        }
        unsafe extern "C" fn page_stop(_: *mut sys::gv_session, ok: bool, d: *mut c_void) {
            if let Some(f) = handlers_of(d).borrow_mut().page_stop.as_mut() { f(ok) }
        }
        unsafe extern "C" fn progress(_: *mut sys::gv_session, p: c_int, d: *mut c_void) {
            if let Some(f) = handlers_of(d).borrow_mut().progress.as_mut() { f(p) }
        }
        unsafe extern "C" fn location(_: *mut sys::gv_session, url: *const c_char, d: *mut c_void) {
            if let Some(f) = handlers_of(d).borrow_mut().location.as_mut() { f(&text(url)) }
        }
        unsafe extern "C" fn can_back(_: *mut sys::gv_session, v: bool, d: *mut c_void) {
            if let Some(f) = handlers_of(d).borrow_mut().can_go_back.as_mut() { f(v) }
        }
        unsafe extern "C" fn can_forward(_: *mut sys::gv_session, v: bool, d: *mut c_void) {
            if let Some(f) = handlers_of(d).borrow_mut().can_go_forward.as_mut() { f(v) }
        }

        let callbacks = sys::gv_session_callbacks {
            struct_size: std::mem::size_of::<sys::gv_session_callbacks>(),
            user_data: Rc::as_ptr(&handlers) as *mut c_void,
            on_page_start: Some(page_start),
            on_page_stop: Some(page_stop),
            on_progress: Some(progress),
            on_location_change: Some(location),
            on_can_go_back: Some(can_back),
            on_can_go_forward: Some(can_forward),
        };
        unsafe { sys::gv_session_set_callbacks(raw, &callbacks) };
        Session { raw, handlers }
    }

    pub fn on_page_start(&self, f: impl FnMut(&str) + 'static) { self.handlers.borrow_mut().page_start = Some(Box::new(f)); }
    pub fn on_page_stop(&self, f: impl FnMut(bool) + 'static) { self.handlers.borrow_mut().page_stop = Some(Box::new(f)); }
    pub fn on_progress(&self, f: impl FnMut(i32) + 'static) { self.handlers.borrow_mut().progress = Some(Box::new(f)); }
    pub fn on_location_change(&self, f: impl FnMut(&str) + 'static) { self.handlers.borrow_mut().location = Some(Box::new(f)); }
    pub fn on_can_go_back(&self, f: impl FnMut(bool) + 'static) { self.handlers.borrow_mut().can_go_back = Some(Box::new(f)); }
    pub fn on_can_go_forward(&self, f: impl FnMut(bool) + 'static) { self.handlers.borrow_mut().can_go_forward = Some(Box::new(f)); }

    /// Shows standard AppKit dialogs for page prompts (alert/confirm/prompt, sign-in, `<select>`, file,
    /// color and date inputs, blocked popups). Call before `open`; without it prompts are declined.
    pub fn use_default_prompts(&self) { unsafe { sys::gv_session_use_default_prompts(self.raw) } }

    /// Opens the session's window; call from the `run` ready callback or later.
    pub fn open(&self) -> bool { unsafe { sys::gv_session_open(self.raw) } }
    pub fn close(&self) { unsafe { sys::gv_session_close(self.raw) } }
    pub fn load_uri(&self, uri: &str) {
        let c = CString::new(uri).unwrap();
        unsafe { sys::gv_session_load_uri(self.raw, c.as_ptr()) }
    }
    pub fn reload(&self) { unsafe { sys::gv_session_reload(self.raw) } }
    pub fn stop(&self) { unsafe { sys::gv_session_stop(self.raw) } }
    pub fn go_back(&self) { unsafe { sys::gv_session_go_back(self.raw) } }
    pub fn go_forward(&self) { unsafe { sys::gv_session_go_forward(self.raw) } }
    pub fn set_active(&self, active: bool) { unsafe { sys::gv_session_set_active(self.raw, active) } }

    /// The session's `NSView*`, owned by the session, for embedding in your own window
    /// (e.g. as a raw window handle). Null until the session is open.
    pub fn native_view(&self) -> *mut c_void { unsafe { sys::gv_session_view(self.raw) } }

    /// Shows the session in a new titled window.
    pub fn show_in_window(&self, width: i32, height: i32, title: &str) {
        let c = CString::new(title).unwrap();
        unsafe { sys::gv_session_show_in_window(self.raw, width, height, c.as_ptr()) }
    }

    /// Sends a left click at (x, y), in points from the top-left of the page view. For automation and tests.
    pub fn click(&self, x: f64, y: f64) { unsafe { sys::gv_session_click(self.raw, x, y) } }

    /// Best-effort PNG of the currently composited page.
    pub fn save_snapshot(&self, path: &str) -> bool {
        let c = CString::new(path).unwrap();
        unsafe { sys::gv_session_save_snapshot(self.raw, c.as_ptr()) }
    }
}

impl Default for Session {
    fn default() -> Self { Self::new() }
}

impl Drop for Session {
    fn drop(&mut self) { unsafe { sys::gv_session_destroy(self.raw) } }
}
