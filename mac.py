"""What macOS says about the screen, the microphone and input. Plain system calls, no extra permission.
Measured 12-08 from Python on this Mac: each call answers in well under a millisecond."""
import ctypes
import struct
import subprocess
import time

_CG = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
_CF = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
_CA = ctypes.CDLL("/System/Library/Frameworks/CoreAudio.framework/CoreAudio")

_CG.CGEventSourceSecondsSinceLastEventType.restype = ctypes.c_double
_CG.CGEventSourceSecondsSinceLastEventType.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
_CG.CGDisplayIsAsleep.argtypes = [ctypes.c_uint32]
_CG.CGSessionCopyCurrentDictionary.restype = ctypes.c_void_p
_CF.CFStringCreateWithCString.restype = ctypes.c_void_p
_CF.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
_CF.CFDictionaryGetValue.restype = ctypes.c_void_p
_CF.CFDictionaryGetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
_CF.CFBooleanGetValue.argtypes = [ctypes.c_void_p]
_CF.CFRelease.argtypes = [ctypes.c_void_p]
_LOCKED_KEY = _CF.CFStringCreateWithCString(None, b"CGSSessionScreenIsLocked", 0x08000100)  # UTF-8


class _Addr(ctypes.Structure):
    _fields_ = [("selector", ctypes.c_uint32), ("scope", ctypes.c_uint32), ("element", ctypes.c_uint32)]


_CA.AudioObjectGetPropertyData.argtypes = [ctypes.c_uint32, ctypes.POINTER(_Addr), ctypes.c_uint32,
                                           ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint32), ctypes.c_void_p]


def _code(s):
    return struct.unpack(">I", s.encode())[0]


def input_idle():
    """Seconds since the last key press, click or mouse move. A duration only: never which key."""
    return _CG.CGEventSourceSecondsSinceLastEventType(0, 0xFFFFFFFF)  # combined session state, any input


def screens_asleep():
    """True when every screen is asleep (lid closed with no monitor counts too: no screen online)."""
    ids, n = (ctypes.c_uint32 * 16)(), ctypes.c_uint32()
    if _CG.CGGetOnlineDisplayList(16, ids, ctypes.byref(n)) != 0:
        return False
    return all(_CG.CGDisplayIsAsleep(ids[i]) for i in range(n.value))


def screen_locked():
    d = _CG.CGSessionCopyCurrentDictionary()
    if not d:
        return False
    try:
        v = _CF.CFDictionaryGetValue(d, _LOCKED_KEY)
        return bool(v) and bool(_CF.CFBooleanGetValue(v))
    finally:
        _CF.CFRelease(d)


def screensaver_on():
    # pgrep costs ~15 ms, so it runs only once input has been idle a minute: a screen saver never starts sooner.
    return input_idle() >= 60 and subprocess.run(["pgrep", "-qx", "ScreenSaverEngine"]).returncode == 0


def mic_in_use():
    """True while any app records from the default microphone: a call, a meeting, dictation."""
    dev, size = ctypes.c_uint32(), ctypes.c_uint32(4)
    addr = _Addr(_code("dIn "), _code("glob"), 0)  # default input device
    if _CA.AudioObjectGetPropertyData(1, ctypes.byref(addr), 0, None, ctypes.byref(size), ctypes.byref(dev)) \
            or not dev.value:
        return False
    running, size = ctypes.c_uint32(), ctypes.c_uint32(4)
    addr = _Addr(_code("gone"), _code("glob"), 0)  # device is running somewhere
    if _CA.AudioObjectGetPropertyData(dev.value, ctypes.byref(addr), 0, None, ctypes.byref(size),
                                      ctypes.byref(running)):
        return False
    return bool(running.value)


class OffCheck:
    """Why the camera should be off now, or None. Asks macOS at most every `every` seconds."""

    PROBES = (("screen asleep", screens_asleep), ("screen locked", screen_locked),
              ("screen saver", screensaver_on))

    def __init__(self, every=2.0, probes=None, clock=time.monotonic):
        self.every, self.probes, self.clock = every, probes or self.PROBES, clock
        self.last, self.reason = None, None

    def __call__(self):
        now = self.clock()
        if self.last is None or now - self.last >= self.every:
            self.last = now
            self.reason = next((name for name, probe in self.probes if probe()), None)
        return self.reason
