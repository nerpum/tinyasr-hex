#!/usr/bin/env python3
"""TinyASR live text overlay for Hex dictation, in Hex's dark HUD style.

Hold Left Alt (Hex's dictation key) and a small card in the style of Hex's
live-text plate shows words while you speak, streamed from the local
tinyasr-server WebSocket (`/v1/audio/stream`). Hex still does the real
dictation and pasting; this window only mirrors the live recognition.

Trigger: the overlay follows the running Hex's own capture state through
Hex's local API (`local-api.json` -> `POST /control status`), because Hex's
low-level keyboard hook swallows the Left Alt press before other hooks see
it. When Hex enters `recording` (kind `dictation`), the overlay starts its own
stream from the microphone; when Hex stops recording, the overlay finishes and
shows the final words. Hold-Alt, double-tap and CLI dictation all behave the
same way.

The card is a per-pixel-alpha Win32 layered window rendered with Pillow in
Hex's palette (bg-base #161616, hairline #ffffff1a, text #fafafa, faint
#808080, danger/recording #f17471, accent #a2bcff) and Inter type.
"""

import ctypes
from ctypes import wintypes as wt
import http.client
import json
import os
import queue
import subprocess
import sys
import threading
import time
import traceback
import urllib.parse
import wave

import sounddevice as sd
import websocket
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
FONT_DIR = os.path.join(BASE_DIR, "fonts")
LOG_PATH = os.path.join(BASE_DIR, "overlay.log")
# Last recognized text, written after every dictation for quick diagnostics:
# what the card showed and what Hex pasted should match.
LAST_TEXT_PATH = os.path.join(BASE_DIR, "last.txt")
BUNDLED_VOCABULARY = os.path.join(BASE_DIR, "vocabulary", "lexicon.txt")
HEX_HOME = os.path.join(os.environ.get("APPDATA", ""), "hex")
SERVER_WS = os.environ.get("TINYASR_WS", "ws://127.0.0.1:8765/v1/audio/stream")
HEX_CLI = os.environ.get("HEX_CLI") or os.path.join(HEX_HOME, "bin", "hex.com")
HEX_API_FILE = os.environ.get("HEX_API_FILE") or os.path.join(HEX_HOME, "local-api.json")

CHUNK_SECONDS = 0.16
HIDE_AFTER_DONE_MS = 2600
FINISH_TIMEOUT_S = 2.5
MAX_HOLD_S = 60.0
MAX_DISPLAY_CHARS = 700

# ---------- palette (Hex dark theme tokens) ----------
COL_BG = (22, 22, 22, 255)          # v2-background-bg-base #161616
COL_BORDER = (45, 45, 45, 255)      # v2-border-border-base #ffffff1a over #161616
COL_TEXT = (250, 250, 250, 255)     # v2-text-text-base #fafafa
COL_FAINT = (140, 140, 140, 255)    # tentative tail words
COL_LABEL = (176, 176, 176, 255)    # brand label
COL_STATUS = (128, 128, 128, 255)   # v2-text-text-faint #808080
COL_PLACEHOLDER = (112, 112, 112, 255)
COL_REC = (241, 116, 113, 255)      # v2-state-fg-danger / recording #f17471
COL_ACCENT = (162, 188, 255, 255)   # v2-text-text-accent #a2bcff

# ---------- layout (logical px at 96 dpi) ----------
MIN_W = 340
MAX_W = 760
SHADOW = 20
RADIUS = 18
PAD_X = 16
PAD_TOP = 10
PAD_BOTTOM = 12
HEADER_H = 15
HEADER_GAP = 5
LABEL_SIZE = 11.5
BODY_SIZE = 15.5
LINE_FACTOR = 1.42
MAX_LINES = 4

# ---------- win32 constants ----------
WM_TIMER = 0x0113
WM_DESTROY = 0x0002
WM_MOUSEACTIVATE = 0x0021
WM_NCHITTEST = 0x0084
MA_NOACTIVATE = 3
HTTRANSPARENT = -1
SPI_GETWORKAREA = 0x0030
WS_POPUP = 0x80000000
WS_EX_LAYERED = 0x00080000
WS_EX_TOPMOST = 0x00000008
WS_EX_TOOLWINDOW = 0x00000080
WS_EX_NOACTIVATE = 0x08000000
WS_EX_TRANSPARENT = 0x00000020
SW_HIDE = 0
SW_SHOWNOACTIVATE = 4
SWP_NOSIZE = 0x0001
SWP_NOMOVE = 0x0002
SWP_NOACTIVATE = 0x0010
ULW_ALPHA = 2
AC_SRC_OVER = 0
AC_SRC_ALPHA = 1
BI_RGB = 0
DIB_RGB_COLORS = 0

user32 = ctypes.WinDLL("user32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)

LRESULT = ctypes.c_ssize_t
WPARAM = ctypes.c_size_t
LPARAM = ctypes.c_ssize_t
ULONG_PTR = ctypes.c_size_t

WNDPROC = ctypes.WINFUNCTYPE(LRESULT, wt.HWND, ctypes.c_uint, WPARAM, LPARAM)


class POINT(ctypes.Structure):
    _fields_ = [("x", ctypes.c_long), ("y", ctypes.c_long)]


class SIZE(ctypes.Structure):
    _fields_ = [("cx", ctypes.c_long), ("cy", ctypes.c_long)]


class RECT(ctypes.Structure):
    _fields_ = [
        ("left", ctypes.c_long),
        ("top", ctypes.c_long),
        ("right", ctypes.c_long),
        ("bottom", ctypes.c_long),
    ]


class BLENDFUNCTION(ctypes.Structure):
    _fields_ = [
        ("BlendOp", ctypes.c_ubyte),
        ("BlendFlags", ctypes.c_ubyte),
        ("SourceConstantAlpha", ctypes.c_ubyte),
        ("AlphaFormat", ctypes.c_ubyte),
    ]


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", ctypes.c_uint32),
        ("biWidth", ctypes.c_long),
        ("biHeight", ctypes.c_long),
        ("biPlanes", ctypes.c_uint16),
        ("biBitCount", ctypes.c_uint16),
        ("biCompression", ctypes.c_uint32),
        ("biSizeImage", ctypes.c_uint32),
        ("biXPelsPerMeter", ctypes.c_long),
        ("biYPelsPerMeter", ctypes.c_long),
        ("biClrUsed", ctypes.c_uint32),
        ("biClrImportant", ctypes.c_uint32),
    ]


class BITMAPINFO(ctypes.Structure):
    _fields_ = [("bmiHeader", BITMAPINFOHEADER), ("bmiColors", ctypes.c_uint32 * 3)]


class MSG(ctypes.Structure):
    _fields_ = [
        ("hwnd", wt.HWND),
        ("message", ctypes.c_uint32),
        ("wParam", WPARAM),
        ("lParam", LPARAM),
        ("time", ctypes.c_uint32),
        ("pt", POINT),
        ("lPrivate", ctypes.c_uint32),
    ]


class WNDCLASSEXW(ctypes.Structure):
    _fields_ = [
        ("cbSize", ctypes.c_uint),
        ("style", ctypes.c_uint),
        ("lpfnWndProc", WNDPROC),
        ("cbClsExtra", ctypes.c_int),
        ("cbWndExtra", ctypes.c_int),
        ("hInstance", wt.HINSTANCE),
        ("hIcon", wt.HICON),
        ("hCursor", wt.HCURSOR),
        ("hbrBackground", wt.HBRUSH),
        ("lpszMenuName", wt.LPCWSTR),
        ("lpszClassName", wt.LPCWSTR),
        ("hIconSm", wt.HICON),
    ]


# ---------- ctypes signatures ----------
user32.DefWindowProcW.argtypes = [wt.HWND, ctypes.c_uint, WPARAM, LPARAM]
user32.DefWindowProcW.restype = LRESULT
user32.RegisterClassExW.argtypes = [ctypes.POINTER(WNDCLASSEXW)]
user32.RegisterClassExW.restype = ctypes.c_uint16
user32.CreateWindowExW.argtypes = [
    ctypes.c_uint32, wt.LPCWSTR, wt.LPCWSTR, ctypes.c_uint32,
    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
    wt.HWND, wt.HMENU, wt.HINSTANCE, wt.LPVOID,
]
user32.CreateWindowExW.restype = wt.HWND
user32.DestroyWindow.argtypes = [wt.HWND]
user32.DestroyWindow.restype = wt.BOOL
user32.ShowWindow.argtypes = [wt.HWND, ctypes.c_int]
user32.ShowWindow.restype = wt.BOOL
user32.SetWindowPos.argtypes = [
    wt.HWND, ctypes.c_void_p, ctypes.c_int, ctypes.c_int,
    ctypes.c_int, ctypes.c_int, ctypes.c_uint,
]
user32.SetWindowPos.restype = wt.BOOL
user32.SetTimer.argtypes = [wt.HWND, ctypes.c_size_t, ctypes.c_uint, ctypes.c_void_p]
user32.SetTimer.restype = ctypes.c_size_t
user32.KillTimer.argtypes = [wt.HWND, ctypes.c_size_t]
user32.KillTimer.restype = wt.BOOL
user32.GetMessageW.argtypes = [ctypes.POINTER(MSG), wt.HWND, ctypes.c_uint, ctypes.c_uint]
user32.GetMessageW.restype = ctypes.c_int
user32.TranslateMessage.argtypes = [ctypes.POINTER(MSG)]
user32.TranslateMessage.restype = wt.BOOL
user32.DispatchMessageW.argtypes = [ctypes.POINTER(MSG)]
user32.DispatchMessageW.restype = LRESULT
user32.PostQuitMessage.argtypes = [ctypes.c_int]
user32.PostQuitMessage.restype = None
user32.GetDC.argtypes = [wt.HWND]
user32.GetDC.restype = wt.HDC
user32.ReleaseDC.argtypes = [wt.HWND, wt.HDC]
user32.ReleaseDC.restype = ctypes.c_int
user32.UpdateLayeredWindow.argtypes = [
    wt.HWND, wt.HDC, ctypes.POINTER(POINT), ctypes.POINTER(SIZE),
    wt.HDC, ctypes.POINTER(POINT), wt.DWORD, ctypes.POINTER(BLENDFUNCTION), wt.DWORD,
]
user32.UpdateLayeredWindow.restype = wt.BOOL
user32.SystemParametersInfoW.argtypes = [ctypes.c_uint, ctypes.c_uint, ctypes.c_void_p, ctypes.c_uint]
user32.SystemParametersInfoW.restype = wt.BOOL
user32.GetDpiForSystem.argtypes = []
user32.GetDpiForSystem.restype = ctypes.c_uint

kernel32.GetModuleHandleW.argtypes = [wt.LPCWSTR]
kernel32.GetModuleHandleW.restype = wt.HMODULE
kernel32.GetCurrentThreadId.argtypes = []
kernel32.GetCurrentThreadId.restype = ctypes.c_uint32

gdi32.CreateCompatibleDC.argtypes = [wt.HDC]
gdi32.CreateCompatibleDC.restype = wt.HDC
gdi32.DeleteDC.argtypes = [wt.HDC]
gdi32.DeleteDC.restype = wt.BOOL
gdi32.SelectObject.argtypes = [wt.HDC, wt.HGDIOBJ]
gdi32.SelectObject.restype = wt.HGDIOBJ
gdi32.DeleteObject.argtypes = [wt.HGDIOBJ]
gdi32.DeleteObject.restype = wt.BOOL
gdi32.CreateDIBSection.argtypes = [
    wt.HDC, ctypes.POINTER(BITMAPINFO), ctypes.c_uint,
    ctypes.POINTER(ctypes.c_void_p), wt.HANDLE, ctypes.c_uint32,
]
gdi32.CreateDIBSection.restype = wt.HBITMAP

# ---------- shared helpers ----------
_prompt_lock = threading.Lock()
_prompt_cache = {"text": "", "ts": 0.0}
_font_cache = {}


def log(message):
    try:
        with open(LOG_PATH, "a", encoding="utf-8") as fh:
            fh.write("%s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), message))
    except Exception:
        pass


def _bundled_vocabulary():
    """Fallback hotword list shipped with the repo if Hex's CLI is unavailable."""
    try:
        with open(BUNDLED_VOCABULARY, "r", encoding="utf-8") as fh:
            terms = [line.strip() for line in fh if line.strip() and not line.startswith("#")]
        return ", ".join(terms)
    except Exception:
        return ""


def vocabulary_prompt():
    """Canonical Hex vocabulary terms, sent as TinyASR hotwords (cached 30 s)."""
    now = time.time()
    with _prompt_lock:
        if now - _prompt_cache["ts"] < 30.0 and _prompt_cache["text"]:
            return _prompt_cache["text"]
    text = ""
    try:
        creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        out = subprocess.run(
            [HEX_CLI, "vocabulary", "list", "--json"],
            capture_output=True,
            timeout=5,
            creationflags=creationflags,
        )
        if out.returncode == 0:
            data = json.loads(out.stdout.decode("utf-8", "replace"))
            terms = [str(e.get("term", "")).strip() for e in data.get("entries", [])]
            text = ", ".join(t for t in terms if t)
    except Exception as exc:
        log("vocabulary lookup failed: %r" % (exc,))
    if not text:
        text = _bundled_vocabulary()
    with _prompt_lock:
        if text:
            _prompt_cache["text"] = text
            _prompt_cache["ts"] = time.time()
        return _prompt_cache["text"]


def load_font(weight, px):
    key = (weight, int(px))
    cached = _font_cache.get(key)
    if cached is not None:
        return cached
    files = {
        "regular": ("Inter-Regular.ttf", "segoeui.ttf"),
        "medium": ("Inter-Medium.ttf", "segoeuib.ttf"),
        "semibold": ("Inter-SemiBold.ttf", "segoeuib.ttf"),
    }[weight]
    font = None
    for path in (os.path.join(FONT_DIR, files[0]), os.path.join(r"C:\Windows\Fonts", files[1])):
        try:
            font = ImageFont.truetype(path, int(px))
            break
        except Exception as exc:
            log("font %s failed: %r" % (path, exc))
    if font is None:
        font = ImageFont.load_default()
    _font_cache[key] = font
    return font


def write_last_text(text):
    """Save the final text of the last dictation to last.txt (atomic overwrite)."""
    try:
        tmp = LAST_TEXT_PATH + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="") as fh:
            fh.write((text or "").strip() + "\n")
        os.replace(tmp, LAST_TEXT_PATH)
    except Exception as exc:
        log("last.txt write failed: %r" % (exc,))


def clean_display(text):
    text = " ".join((text or "").split())
    if len(text) > MAX_DISPLAY_CHARS:
        cut = text[-MAX_DISPLAY_CHARS:]
        space = cut.find(" ")
        if 0 <= space < 40:
            cut = cut[space + 1:]
        text = cut
    return text


class Session:
    """One dictation: mic (or WAV in test mode) -> WebSocket -> UI queue."""

    def __init__(self, ui_queue, wav_path=None):
        self.ui_queue = ui_queue
        self.wav_path = wav_path
        self.stop_event = threading.Event()
        self.aborted = threading.Event()
        self.audio_queue = queue.Queue()
        self.stream = None
        self.ws = None
        self.samplerate = 44100
        self.thread = None
        self._got_done = False

    def start(self):
        if self.wav_path:
            with wave.open(self.wav_path, "rb") as wf:
                self.samplerate = wf.getframerate()
        else:
            info = sd.query_devices(kind="input")
            self.samplerate = int(round(info["default_samplerate"]))
            blocksize = max(1, int(self.samplerate * CHUNK_SECONDS))
            samplerate = self.samplerate

            def callback(indata, frames, time_info, status):
                if not self.stop_event.is_set():
                    self.audio_queue.put(bytes(indata))

            self.stream = sd.InputStream(
                samplerate=samplerate,
                channels=1,
                dtype="int16",
                blocksize=blocksize,
                callback=callback,
            )
            self.stream.start()
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def stop(self):
        self.stop_event.set()
        self._close_audio()

    def abort(self):
        self.aborted.set()
        self.stop_event.set()
        self._close_audio()
        ws = self.ws
        if ws is not None:
            try:
                ws.close()
            except Exception:
                pass

    def _close_audio(self):
        stream = self.stream
        self.stream = None
        if stream is not None:
            try:
                stream.stop()
            except Exception:
                pass
            try:
                stream.close()
            except Exception:
                pass

    def _run(self):
        try:
            prompt = vocabulary_prompt()
            params = {
                "lang": "ru",
                "format": "pcm_s16le",
                "sample_rate": str(self.samplerate),
            }
            if prompt:
                params["prompt"] = prompt
            url = SERVER_WS + "?" + urllib.parse.urlencode(params)
            try:
                ws = websocket.create_connection(url, timeout=5)
            except Exception as exc:
                log("connect failed: %r" % (exc,))
                self._close_audio()
                if not self.aborted.is_set():
                    self.ui_queue.put(("error", "Сервер TinyASR не запущен"))
                return
            self.ws = ws
            ws.settimeout(0.25)
            threading.Thread(target=self._recv_loop, args=(ws,), daemon=True).start()

            if self.wav_path:
                with wave.open(self.wav_path, "rb") as wf:
                    data = wf.readframes(wf.getnframes())
                step = max(2, int(self.samplerate * CHUNK_SECONDS) * 2)
                for i in range(0, len(data), step):
                    if self.aborted.is_set():
                        break
                    try:
                        ws.send_binary(data[i:i + step])
                    except Exception as exc:
                        log("send failed: %r" % (exc,))
                        break
                    time.sleep(CHUNK_SECONDS)
            else:
                while True:
                    try:
                        chunk = self.audio_queue.get(timeout=0.05)
                    except queue.Empty:
                        if self.stop_event.is_set():
                            break
                        continue
                    if self.aborted.is_set():
                        break
                    try:
                        ws.send_binary(chunk)
                    except Exception as exc:
                        log("send failed: %r" % (exc,))
                        break
            if not self.aborted.is_set():
                try:
                    ws.send("finish")
                except Exception as exc:
                    log("finish failed: %r" % (exc,))
        except Exception as exc:
            log("session error: %r" % (exc,))
            if not self.aborted.is_set():
                self.ui_queue.put(("error", "Ошибка соединения"))
        finally:
            self._close_audio()

    def _recv_loop(self, ws):
        try:
            while True:
                try:
                    msg = ws.recv()
                except websocket.WebSocketTimeoutException:
                    if self.aborted.is_set():
                        break
                    continue
                except Exception as exc:
                    if not self.aborted.is_set():
                        log("recv failed: %r" % (exc,))
                    break
                if not msg or self.aborted.is_set():
                    break
                try:
                    event = json.loads(msg)
                except Exception:
                    continue
                kind = event.get("type")
                self.ui_queue.put((kind, event))
                if kind == "done":
                    self._got_done = True
                    break
        finally:
            try:
                ws.close()
            except Exception:
                pass
            if not self._got_done and not self.aborted.is_set():
                self.ui_queue.put(("closed", None))


class HexStateWatcher(threading.Thread):
    """Follows the running Hex's own capture state through its local API.

    Hex swallows the Left Alt press (and its release) inside its own
    low-level keyboard hook, so a separate hook or key poll cannot be relied
    on to see it. Hex's local HTTP API reports the truth in
    `POST /control {"version":6,"command":"status"}`:
    `capture.state == "recording"` and `recording == "dictation"` while Hex
    records. The overlay starts and ends its own stream on those transitions,
    so hold-Alt, double-tap toggle and `hex dictation start` all work alike.
    """

    POLL_S = 0.06
    LOST_AFTER_S = 1.5

    def __init__(self, events):
        super().__init__(daemon=True, name="hex-state")
        self.events = events
        self.stop_event = threading.Event()

    @staticmethod
    def _read_doc():
        try:
            with open(HEX_API_FILE, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            return int(data["port"]), str(data["token"])
        except Exception:
            return None

    def run(self):
        doc = None
        conn = None
        recording = False
        last_ok = 0.0
        body = b'{"version":6,"command":"status"}'
        while not self.stop_event.is_set():
            if doc is None:
                doc = self._read_doc()
                if doc is None:
                    if recording:
                        recording = False
                        self.events.put(("hex_stop", None))
                    time.sleep(0.4)
                    continue
            port, token = doc
            try:
                if conn is None:
                    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=0.45)
                conn.request("POST", "/control", body=body, headers={
                    "Authorization": "Bearer " + token,
                    "Content-Type": "application/json",
                    "Content-Length": str(len(body)),
                    "Connection": "keep-alive",
                })
                resp = conn.getresponse()
                raw = resp.read()
                if resp.will_close:
                    conn.close()
                    conn = None
                if resp.status != 200:
                    raise RuntimeError("status http %s" % resp.status)
                info = json.loads(raw.decode("utf-8", "replace"))
                capture = info.get("capture") or {}
                now_recording = (
                    capture.get("state") == "recording"
                    and capture.get("recording") == "dictation"
                )
                last_ok = time.time()
                if now_recording != recording:
                    recording = now_recording
                    self.events.put(("hex_start" if recording else "hex_stop", None))
            except Exception as exc:
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:
                        pass
                    conn = None
                doc = None  # re-read local-api.json: Hex may have restarted on a new port
                if recording and time.time() - last_ok > self.LOST_AFTER_S:
                    recording = False
                    self.events.put(("hex_lost", None))
                    log("hex api unreachable: %r" % (exc,))
                time.sleep(0.25)
                continue
            time.sleep(self.POLL_S)


def layout_words(draw, words, font, space_w, max_width, max_lines):
    """Wrap (word, color) tokens into at most max_lines lines, keeping the newest."""
    lines = []
    cur = []
    cur_w = 0.0
    for word, color in words:
        w = draw.textlength(word, font=font)
        if cur and cur_w + space_w + w > max_width:
            lines.append(cur)
            cur = [(word, color)]
            cur_w = w
        else:
            cur_w += (space_w if cur else 0.0) + w
            cur.append((word, color))
    if cur:
        lines.append(cur)
    truncated = len(lines) > max_lines
    if truncated:
        lines = lines[-max_lines:]
    return lines, truncated


class OverlayApp:
    WINDOW_CLASS = "TinyASRLiveOverlay"
    TIMER_ID = 1

    def __init__(self, wav_path=None, once=False, trigger=None):
        self.wav_path = wav_path
        self.once = once
        self.trigger = trigger
        self.test_mode = bool(wav_path or trigger is not None)
        self.test_once = bool(once and self.test_mode)

        self.ui_queue = queue.Queue()
        self.hex_events = queue.Queue()
        self.session = None
        self.session_id = 0

        self.state = "idle"
        self.committed = ""
        self.partial_open = ""
        self.partial_tail = ""
        self.final_text = ""
        self.error_text = ""
        self.hide_at = None
        self.finish_deadline = None
        self.capture_started = None

        self.visible = False
        self.closed = False
        self._last_sig = None
        self._wndproc_ref = WNDPROC(self._wndproc)
        self.hwnd = None
        self.watcher = None

        self.test_start_at = time.time() + 0.35
        self.test_started = False
        self.trigger_start_at = time.time() + 0.30
        self.trigger_end_at = self.trigger_start_at + float(trigger or 0.0)
        self.trigger_started = False
        self.trigger_ended = False

        self._init_dpi()
        self._work_left, self._work_top, self._work_right, self._work_bottom = self._query_work_area()
        self._create_window()
        if not self.test_mode:
            self.watcher = HexStateWatcher(self.hex_events)
            self.watcher.start()
        # Warm the vocabulary cache so the first dictation does not wait on hex.com.
        threading.Thread(target=vocabulary_prompt, daemon=True).start()

    # ---------- platform setup ----------
    def _init_dpi(self):
        try:
            user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
        except Exception:
            try:
                ctypes.windll.shcore.SetProcessDpiAwareness(2)
            except Exception:
                try:
                    user32.SetProcessDPIAware()
                except Exception:
                    pass
        dpi = 96
        try:
            dpi = int(user32.GetDpiForSystem() or 96)
        except Exception:
            pass
        self.scale = max(1.0, dpi / 96.0)

    def _query_work_area(self):
        rect = RECT()
        try:
            ok = user32.SystemParametersInfoW(SPI_GETWORKAREA, 0, ctypes.byref(rect), 0)
            if ok and rect.right > rect.left and rect.bottom > rect.top:
                return rect.left, rect.top, rect.right, rect.bottom
        except Exception:
            pass
        return 0, 0, user32.GetSystemMetrics(0), user32.GetSystemMetrics(1)

    def _create_window(self):
        hinst = kernel32.GetModuleHandleW(None)
        wc = WNDCLASSEXW()
        wc.cbSize = ctypes.sizeof(WNDCLASSEXW)
        wc.lpfnWndProc = self._wndproc_ref
        wc.hInstance = hinst
        wc.lpszClassName = self.WINDOW_CLASS
        try:
            user32.RegisterClassExW(ctypes.byref(wc))
        except Exception as exc:
            log("RegisterClass failed: %r" % (exc,))
        exstyle = (
            WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW
            | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT
        )
        self.hwnd = user32.CreateWindowExW(
            exstyle, self.WINDOW_CLASS, "TinyASR Live", WS_POPUP,
            0, 0, 64, 64, None, None, hinst, None,
        )
        if not self.hwnd:
            raise RuntimeError("CreateWindowExW failed: %d" % ctypes.get_last_error())
        user32.SetTimer(self.hwnd, self.TIMER_ID, 16, None)

    # ---------- window messages ----------
    def _wndproc(self, hwnd, msg, wparam, lparam):
        try:
            if msg == WM_TIMER:
                self._on_timer()
                return 0
            if msg == WM_MOUSEACTIVATE:
                return MA_NOACTIVATE
            if msg == WM_NCHITTEST:
                return HTTRANSPARENT
            if msg == WM_DESTROY:
                user32.PostQuitMessage(0)
                return 0
        except Exception:
            log("wndproc error: %s" % traceback.format_exc().replace("\n", " | "))
        return user32.DefWindowProcW(hwnd, msg, wparam, lparam)

    # ---------- rendering ----------
    def _status(self):
        if self.state == "listening":
            return "Слушаю", COL_REC
        if self.state == "finishing":
            return "Завершаю", COL_ACCENT
        if self.state == "done":
            return "Готово", COL_ACCENT
        if self.state == "error":
            return "Ошибка", COL_REC
        return "", COL_ACCENT

    def _word_runs(self):
        if self.state == "done":
            text = clean_display(self.final_text)
            if text:
                return [(text, COL_TEXT)]
            return [("Ничего не распознано", COL_PLACEHOLDER)]
        if self.state == "error":
            return [(clean_display(self.error_text) or "Ошибка", COL_REC)]
        runs = []
        for piece, color in (
            (self.committed, COL_TEXT),
            (self.partial_open, COL_TEXT),
            (self.partial_tail, COL_FAINT),
        ):
            piece = piece.strip()
            if piece:
                runs.append((piece, color))
        if not runs:
            return [("Слушаю…", COL_PLACEHOLDER)]
        return runs

    @staticmethod
    def _tokenize(runs):
        words = []
        for text, color in runs:
            for word in str(text).split():
                words.append((word, color))
        if len(words) > 160:
            words = words[-160:]
        return words

    @staticmethod
    def _tracked_width(draw, text, font, tracking):
        if not text:
            return 0.0
        return sum(draw.textlength(ch, font=font) for ch in text) + tracking * (len(text) - 1)

    def _draw_tracked(self, draw, x, y, text, font, fill, tracking):
        cx = x
        for ch in text:
            draw.text((cx, y), ch, font=font, fill=fill, anchor="lm")
            cx += draw.textlength(ch, font=font) + tracking

    def _render_card(self):
        scale = self.scale
        ss = 2
        unit = scale * ss

        f_label = load_font("semibold", int(round(LABEL_SIZE * unit)))
        f_status = load_font("medium", int(round(LABEL_SIZE * unit)))
        f_body = load_font("medium", max(10, int(round(BODY_SIZE * unit))))
        line_h = int(round(BODY_SIZE * LINE_FACTOR * unit))
        header_h = int(round(HEADER_H * unit))
        gap = int(round(HEADER_GAP * unit))
        pad_x = int(round(PAD_X * unit))
        radius = int(round(RADIUS * unit))
        shadow = int(round(SHADOW * unit))

        probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
        label = "TinyASR"
        status, dot_color = self._status()
        label_track = 0.35 * unit
        lw = self._tracked_width(probe, label, f_label, label_track)
        sw = probe.textlength(status, font=f_status)
        dot_d = 7.0 * unit
        dot_gap = 8.0 * unit
        status_gap = 20.0 * unit
        header_w = dot_d + dot_gap + lw + status_gap + sw

        words = self._tokenize(self._word_runs())
        space_w = probe.textlength(" ", font=f_body)
        body_nat = sum(probe.textlength(w, font=f_body) for w, _ in words) + space_w * max(0, len(words) - 1)
        min_w = int(round(MIN_W * unit))
        max_w = int(round(MAX_W * unit))
        want = int(max(header_w, body_nat)) + 2 * pad_x
        card_w = min(max_w, max(min_w, want))
        inner_w = card_w - 2 * pad_x

        lines, truncated = layout_words(probe, words, f_body, space_w, inner_w, MAX_LINES)
        if truncated:
            ell_w = probe.textlength("… ", font=f_body)
            lines, _ = layout_words(probe, words, f_body, space_w, max(1.0, inner_w - ell_w), MAX_LINES)

        body_h = len(lines) * line_h
        card_h = int(round((PAD_TOP + PAD_BOTTOM) * unit)) + header_h + gap + body_h

        W = card_w + 2 * shadow
        H = card_h + 2 * shadow
        card_rect = (shadow, shadow, shadow + card_w, shadow + card_h)

        # soft shadow: tight contact shadow + short ambient shadow (Hex glass)
        shadow_canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        contact = Image.new("L", (W, H), 0)
        off1 = int(round(2 * unit))
        ImageDraw.Draw(contact).rounded_rectangle(
            (shadow, shadow + off1, shadow + card_w, shadow + card_h + off1),
            radius=radius, fill=100,
        )
        contact = contact.filter(ImageFilter.GaussianBlur(max(1.0, 4.5 * unit)))
        ambient = Image.new("L", (W, H), 0)
        off2 = int(round(5 * unit))
        ImageDraw.Draw(ambient).rounded_rectangle(
            (shadow, shadow + off2, shadow + card_w, shadow + card_h + off2),
            radius=radius, fill=64,
        )
        ambient = ambient.filter(ImageFilter.GaussianBlur(max(1.0, 13.0 * unit)))
        shadow_mask = ImageChops.lighter(contact, ambient)
        black = Image.new("L", (W, H), 0)
        shadow_layer = Image.merge("RGBA", (black, black, black, shadow_mask))
        shadow_canvas = Image.alpha_composite(shadow_canvas, shadow_layer)

        # card layer (clipped to the rounded rectangle afterwards)
        layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        d.rounded_rectangle(card_rect, radius=radius, fill=COL_BG)
        border_w = max(1, int(round(1.0 * unit)))
        d.rounded_rectangle(card_rect, radius=radius, outline=COL_BORDER, width=border_w)

        content_left = shadow + pad_x
        header_cy = shadow + int(round(PAD_TOP * unit)) + header_h / 2.0
        dot_x = content_left
        d.ellipse(
            (dot_x, header_cy - dot_d / 2.0, dot_x + dot_d, header_cy + dot_d / 2.0),
            fill=dot_color,
        )
        self._draw_tracked(
            d, dot_x + dot_d + dot_gap, header_cy, label, f_label, COL_LABEL, label_track
        )
        if status:
            d.text((shadow + card_w - pad_x, header_cy), status, font=f_status,
                   fill=COL_STATUS, anchor="rm")

        y = shadow + int(round(PAD_TOP * unit)) + header_h + gap
        for li, line in enumerate(lines):
            x = content_left
            if truncated and li == 0:
                d.text((x, y), "…", font=f_body, fill=COL_PLACEHOLDER, anchor="la")
                x += probe.textlength("… ", font=f_body)
            for wi, (word, color) in enumerate(line):
                if wi:
                    x += space_w
                d.text((x, y), word, font=f_body, fill=color, anchor="la")
                x += probe.textlength(word, font=f_body)
            y += line_h

        clip = Image.new("L", (W, H), 0)
        ImageDraw.Draw(clip).rounded_rectangle(card_rect, radius=radius, fill=255)
        layer.putalpha(ImageChops.multiply(layer.getchannel("A"), clip))
        canvas = Image.alpha_composite(shadow_canvas, layer)

        out_w = max(1, int(round(W / ss)))
        out_h = max(1, int(round(H / ss)))
        out = canvas.resize((out_w, out_h), Image.LANCZOS)

        r, g, b, a = out.split()
        r = ImageChops.multiply(r, a)
        g = ImageChops.multiply(g, a)
        b = ImageChops.multiply(b, a)
        data = Image.merge("RGBA", (b, g, r, a)).tobytes()
        self._frame = (out_w, out_h, data)
        self._shadow_px = int(round(SHADOW * scale))

    def _present(self):
        w, h, data = self._frame
        work_w = self._work_right - self._work_left
        bottom_gap = int(round(104 * self.scale))
        card_h_px = h - 2 * self._shadow_px
        dst_x = self._work_left + max(0, (work_w - w) // 2)
        dst_y = self._work_bottom - bottom_gap - self._shadow_px - card_h_px

        screen_dc = user32.GetDC(None)
        mem_dc = gdi32.CreateCompatibleDC(screen_dc)
        bmi = BITMAPINFO()
        bmi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
        bmi.bmiHeader.biWidth = w
        bmi.bmiHeader.biHeight = -h
        bmi.bmiHeader.biPlanes = 1
        bmi.bmiHeader.biBitCount = 32
        bmi.bmiHeader.biCompression = BI_RGB
        bits = ctypes.c_void_p()
        hbmp = gdi32.CreateDIBSection(mem_dc, ctypes.byref(bmi), DIB_RGB_COLORS, ctypes.byref(bits), None, 0)
        old = gdi32.SelectObject(mem_dc, hbmp)
        ctypes.memmove(bits, data, len(data))

        size = SIZE(w, h)
        dst = POINT(dst_x, dst_y)
        src = POINT(0, 0)
        blend = BLENDFUNCTION(AC_SRC_OVER, 0, 255, AC_SRC_ALPHA)
        user32.UpdateLayeredWindow(
            self.hwnd, screen_dc, ctypes.byref(dst), ctypes.byref(size),
            mem_dc, ctypes.byref(src), 0, ctypes.byref(blend), ULW_ALPHA,
        )
        gdi32.SelectObject(mem_dc, old)
        gdi32.DeleteObject(hbmp)
        gdi32.DeleteDC(mem_dc)
        user32.ReleaseDC(None, screen_dc)

        if not self.visible:
            user32.ShowWindow(self.hwnd, SW_SHOWNOACTIVATE)
            self.visible = True
        user32.SetWindowPos(
            self.hwnd, ctypes.c_void_p(-1), 0, 0, 0, 0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
        )

    def _render_and_present(self, force=False):
        sig = (
            self.state, self.committed, self.partial_open, self.partial_tail,
            self.final_text, self.error_text,
        )
        if not force and sig == self._last_sig and self.visible:
            return
        self._last_sig = sig
        try:
            self._render_card()
            self._present()
        except Exception:
            log("render error: %s" % traceback.format_exc().replace("\n", " | "))

    def _hide_card(self):
        self._last_sig = None
        if self.visible:
            user32.ShowWindow(self.hwnd, SW_HIDE)
            self.visible = False

    # ---------- session flow ----------
    def _start_session(self, wav_path=None):
        self._abort_session()
        self.session_id += 1
        self.committed = ""
        self.partial_open = ""
        self.partial_tail = ""
        self.final_text = ""
        self.error_text = ""
        self.hide_at = None
        self.finish_deadline = None
        self.capture_started = time.time()
        self.state = "listening"
        self._render_and_present(force=True)
        session = Session(self.ui_queue, wav_path=wav_path)
        try:
            session.start()
        except Exception as exc:
            log("start failed: %r" % (exc,))
            self._show_error("Микрофон недоступен")
            return
        self.session = session

    def _show_error(self, message):
        self.state = "error"
        self.error_text = message
        self.finish_deadline = None
        self.capture_started = None
        self._render_and_present(force=True)
        self.hide_at = time.time() + 2.8

    def _compose(self):
        parts = []
        for piece in (self.committed, self.partial_open, self.partial_tail):
            piece = piece.strip()
            if piece:
                parts.append(piece)
        return " ".join(parts)

    def end_session(self):
        if self.state != "listening" or self.session is None:
            return
        self.state = "finishing"
        self.session.stop()
        self._render_and_present(force=True)
        self.finish_deadline = time.time() + FINISH_TIMEOUT_S

    def _abort_session(self):
        session = self.session
        self.session = None
        if session is not None:
            session.abort()

    def _cancel_session(self):
        self._abort_session()
        self.hide_at = None
        self.finish_deadline = None
        self.capture_started = None
        self.state = "idle"
        self._hide_card()

    # ---------- Hex capture state ----------
    def _drain_hex(self, now):
        while True:
            try:
                kind, _ = self.hex_events.get_nowait()
            except queue.Empty:
                break
            if kind == "hex_start":
                if self.state == "listening":
                    self._abort_session()
                    self._start_session()
                elif self.state in ("done", "error"):
                    self.hide_at = None
                    self._start_session()
                elif self.state == "idle":
                    self._start_session()
            elif kind == "hex_stop":
                if self.state == "listening" and self.session is not None:
                    self.end_session()
            elif kind == "hex_lost":
                if self.state == "listening":
                    self._cancel_session()

    # ---------- main timer ----------
    def _on_timer(self):
        now = time.time()
        self._drain_hex(now)
        self._drain_ui(now)

        if self.wav_path and not self.test_started and now >= self.test_start_at:
            self.test_started = True
            self._start_session(wav_path=self.wav_path)
        if self.trigger is not None:
            if not self.trigger_started and now >= self.trigger_start_at:
                self.trigger_started = True
                self._start_session()
            if self.trigger_started and not self.trigger_ended and now >= self.trigger_end_at:
                self.trigger_ended = True
                self.end_session()

        if self.state == "listening" and self.capture_started and now - self.capture_started > MAX_HOLD_S:
            self.end_session()
        if self.state == "finishing" and self.finish_deadline and now >= self.finish_deadline:
            self.finish_deadline = None
            log("done event timeout")
            self._show_error("Сервер не ответил")

        if self.hide_at is not None and now >= self.hide_at:
            self.hide_at = None
            if self.state in ("done", "error"):
                self.state = "idle"
                self._hide_card()
                if self.test_once:
                    self.closed = True
                    user32.DestroyWindow(self.hwnd)

    def _drain_ui(self, now):
        while True:
            try:
                kind, event = self.ui_queue.get_nowait()
            except queue.Empty:
                break
            if self.state not in ("listening", "finishing"):
                continue
            if kind == "partial":
                event = event or {}
                if "open" in event or "tail" in event:
                    self.partial_open = (event.get("open") or "").strip()
                    self.partial_tail = (event.get("tail") or "").strip()
                else:
                    self.partial_open = (event.get("text") or "").strip()
                    self.partial_tail = ""
                self._render_and_present()
            elif kind == "commit":
                piece = ((event or {}).get("text") or "").strip()
                if piece:
                    self.committed = (self.committed.strip() + " " + piece).strip()
                self.partial_open = ""
                self.partial_tail = ""
                self._render_and_present()
            elif kind == "replace":
                self.committed = ((event or {}).get("text") or "").strip()
                self.partial_open = ""
                self.partial_tail = ""
                self._render_and_present()
            elif kind == "done":
                event = event or {}
                final = (event.get("text") or "").strip() or self._compose()
                self.state = "done"
                self.final_text = final
                self.session = None
                self.finish_deadline = None
                self.capture_started = None
                self._render_and_present(force=True)
                self.hide_at = now + HIDE_AFTER_DONE_MS / 1000.0
                write_last_text(final)
                log("done chars=%d decode_ms=%s" % (len(final), event.get("decode_ms")))
            elif kind == "error":
                self.session = None
                self._show_error(str(event or "Ошибка"))
            elif kind == "closed":
                if self.state in ("listening", "finishing"):
                    self.session = None
                    self._show_error("Связь с сервером прервана")

    def run(self):
        msg = MSG()
        while True:
            res = user32.GetMessageW(ctypes.byref(msg), None, 0, 0)
            if res <= 0:
                break
            user32.TranslateMessage(ctypes.byref(msg))
            user32.DispatchMessageW(ctypes.byref(msg))
        self._abort_session()
        try:
            user32.KillTimer(self.hwnd, self.TIMER_ID)
        except Exception:
            pass


def acquire_single_instance():
    kernel32.CreateMutexW.restype = wt.HANDLE
    handle = kernel32.CreateMutexW(None, False, "Local\\TinyASR-LiveOverlay")
    if not handle:
        return None
    if ctypes.get_last_error() == 183:  # ERROR_ALREADY_EXISTS
        return None
    return handle


def main():
    args = sys.argv[1:]
    wav_path = None
    once = False
    trigger = None
    if "--wav" in args:
        idx = args.index("--wav")
        wav_path = args[idx + 1]
        once = "--once" in args
        kernel32.CreateMutexW(None, False, "Local\\TinyASR-LiveOverlayTest")
    elif "--trigger" in args:
        idx = args.index("--trigger")
        trigger = float(args[idx + 1])
        once = "--once" in args
        kernel32.CreateMutexW(None, False, "Local\\TinyASR-LiveOverlayTest")
    else:
        if acquire_single_instance() is None:
            return
    try:
        if os.path.exists(LOG_PATH) and os.path.getsize(LOG_PATH) > 200_000 and "--keep-log" not in args:
            os.remove(LOG_PATH)
    except Exception:
        pass
    app = OverlayApp(wav_path=wav_path, once=once, trigger=trigger)
    app.run()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        log("fatal: %s" % traceback.format_exc().replace("\n", " | "))
        raise
