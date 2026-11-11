"""GeckoView for macOS: ctypes bindings over the C ABI (gecko_view.h).

All calls must be made on the main thread, which Gecko owns. The process must run
from an app bundle laid out like Firefox (see examples/python/build.sh).
"""

import ctypes
import os
from ctypes import c_bool, c_char_p, c_double, c_int, c_size_t, c_void_p

__all__ = ["run", "main_after", "Session"]


def _load():
    # CDLL (not PyDLL) releases the GIL during gv_run, so callbacks can re-enter Python.
    candidates = [
        os.environ.get("GECKOVIEW_LIB"),
        os.path.join(os.path.dirname(os.path.realpath(os.sys.executable)), "libGeckoView.dylib"),
    ]
    for path in filter(None, candidates):
        if os.path.exists(path):
            return ctypes.CDLL(path)
    raise OSError("libGeckoView.dylib not found; set GECKOVIEW_LIB or run from the app bundle")


_lib = _load()

_ready_t = ctypes.CFUNCTYPE(None, c_void_p)
_str_cb = ctypes.CFUNCTYPE(None, c_void_p, c_char_p, c_void_p)
_bool_cb = ctypes.CFUNCTYPE(None, c_void_p, c_bool, c_void_p)
_int_cb = ctypes.CFUNCTYPE(None, c_void_p, c_int, c_void_p)


class _Callbacks(ctypes.Structure):
    _fields_ = [
        ("struct_size", c_size_t),
        ("user_data", c_void_p),
        ("on_page_start", _str_cb),
        ("on_page_stop", _bool_cb),
        ("on_progress", _int_cb),
        ("on_location_change", _str_cb),
        ("on_can_go_back", _bool_cb),
        ("on_can_go_forward", _bool_cb),
    ]


_lib.gv_run.argtypes = [c_int, ctypes.POINTER(c_char_p), _ready_t, c_void_p]
_lib.gv_run.restype = c_int
_lib.gv_main_after.argtypes = [c_double, _ready_t, c_void_p]
_lib.gv_session_create.restype = c_void_p
for _name in ("destroy", "use_default_prompts", "open", "close", "reload", "stop", "go_back", "go_forward", "view"):
    getattr(_lib, "gv_session_" + _name).argtypes = [c_void_p]
_lib.gv_session_open.restype = c_bool
_lib.gv_session_view.restype = c_void_p
_lib.gv_session_set_callbacks.argtypes = [c_void_p, ctypes.POINTER(_Callbacks)]
_lib.gv_session_load_uri.argtypes = [c_void_p, c_char_p]
_lib.gv_session_set_active.argtypes = [c_void_p, c_bool]
_lib.gv_session_show_in_window.argtypes = [c_void_p, c_int, c_int, c_char_p]
_lib.gv_session_save_snapshot.argtypes = [c_void_p, c_char_p]
_lib.gv_session_save_snapshot.restype = c_bool
_lib.gv_session_click.argtypes = [c_void_p, c_double, c_double]

_keepalive = []  # ctypes callbacks must outlive the native side


def run(argv, ready):
    """Starts Gecko and runs the app event loop; calls ready() once sessions can be opened."""
    cb = _ready_t(lambda _data: ready())
    _keepalive.append(cb)
    args = (c_char_p * (len(argv) + 1))(*[a.encode() for a in argv], None)
    return _lib.gv_run(len(argv), args, cb, None)


def main_after(seconds, fn):
    """Runs fn() on the main thread after `seconds`."""
    cb = _ready_t(lambda _data: fn())
    _keepalive.append(cb)
    _lib.gv_main_after(seconds, cb, None)


class Session:
    """One browsing session (one GeckoView window).

    Assign to on_page_start(url), on_page_stop(success), on_progress(percent),
    on_location_change(url), on_can_go_back(bool), on_can_go_forward(bool).
    """

    def __init__(self):
        self._raw = _lib.gv_session_create()
        self.on_page_start = self.on_page_stop = self.on_progress = None
        self.on_location_change = self.on_can_go_back = self.on_can_go_forward = None

        def call(name, *args):
            fn = getattr(self, name)
            if fn:
                fn(*args)

        self._cb = _Callbacks(
            struct_size=ctypes.sizeof(_Callbacks),
            user_data=None,
            on_page_start=_str_cb(lambda s, u, d: call("on_page_start", u.decode())),
            on_page_stop=_bool_cb(lambda s, ok, d: call("on_page_stop", bool(ok))),
            on_progress=_int_cb(lambda s, p, d: call("on_progress", p)),
            on_location_change=_str_cb(lambda s, u, d: call("on_location_change", u.decode())),
            on_can_go_back=_bool_cb(lambda s, v, d: call("on_can_go_back", bool(v))),
            on_can_go_forward=_bool_cb(lambda s, v, d: call("on_can_go_forward", bool(v))),
        )
        _lib.gv_session_set_callbacks(self._raw, ctypes.byref(self._cb))

    def use_default_prompts(self):
        """Show standard AppKit dialogs for page prompts (alert/confirm/prompt, sign-in, <select>,
        file/color/date inputs, blocked popups). Call before open(); otherwise prompts are declined."""
        _lib.gv_session_use_default_prompts(self._raw)

    def open(self):
        """Opens the session's window; call from the run() ready callback or later."""
        return _lib.gv_session_open(self._raw)

    def close(self):
        _lib.gv_session_close(self._raw)

    def load_uri(self, uri):
        _lib.gv_session_load_uri(self._raw, uri.encode())

    def reload(self):
        _lib.gv_session_reload(self._raw)

    def stop(self):
        _lib.gv_session_stop(self._raw)

    def go_back(self):
        _lib.gv_session_go_back(self._raw)

    def go_forward(self):
        _lib.gv_session_go_forward(self._raw)

    def set_active(self, active):
        _lib.gv_session_set_active(self._raw, active)

    def native_view(self):
        """The session's NSView* as an int (owned by the session), e.g. for PyObjC."""
        return _lib.gv_session_view(self._raw)

    def show_in_window(self, width, height, title):
        _lib.gv_session_show_in_window(self._raw, width, height, title.encode())

    def click(self, x, y):
        """Sends a left click at (x, y), in points from the top-left of the page view (automation, tests)."""
        _lib.gv_session_click(self._raw, x, y)

    def save_snapshot(self, path):
        """Best-effort PNG of the currently composited page."""
        return bool(_lib.gv_session_save_snapshot(self._raw, path.encode()))

    def __del__(self):
        raw, self._raw = getattr(self, "_raw", None), None
        if raw:
            _lib.gv_session_destroy(raw)
