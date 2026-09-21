"""Standalone Thai/English keyboard utility, using only the standard library."""

from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes
import re
import sys
import time
from pathlib import Path


MIN_CANDIDATE_LENGTH = 4
MIN_THAI_SCORE = 0.62
MIN_SCORE_MARGIN = 0.18
LONG_GIBBERISH_LENGTH = 10
VERY_LONG_GIBBERISH_LENGTH = 18
DEBUG_LOG = Path(__file__).with_name("smart_layout_debug.log")
HOTKEY_ID = 1
MOD_CONTROL = 0x0002
VK_F10 = 0x79
WM_HOTKEY = 0x0312
CF_UNICODETEXT = 13
GMEM_MOVEABLE = 0x0002
KEYEVENTF_KEYUP = 0x0002
VK_CONTROL = 0x11
VK_C = 0x43
VK_V = 0x56

# Standard Thai Kedmanee key positions.  Keep these rows aligned.
_EN_ROWS = (
    "`1234567890-=",
    "qwertyuiop[]\\",
    "asdfghjkl;'",
    "zxcvbnm,./",
    "~!@#$%^&*()_+",
    'QWERTYUIOP{}|',
    'ASDFGHJKL:"',
    "ZXCVBNM<>?",
)
_TH_ROWS = (
    "_ๅ/-ภถุึคตจขช",
    "ๆไำพะัีรนยบลฃ",
    "ฟหกดเ้่าสวง",
    "ผปแอิืทมใฝ",
    "%+๑๒๓๔ู฿๕๖๗๘๙",
    '๐"ฎฑธํ๊ณฯญฐ,ฅ',
    "ฤฆฏโฌ็๋ษศซ.",
    "()ฉฮฺ์?ฒฬฦ",
)
EN_TO_TH = str.maketrans("".join(_EN_ROWS), "".join(_TH_ROWS))
TH_TO_EN = str.maketrans("".join(_TH_ROWS), "".join(_EN_ROWS))

KNOWN_ENGLISH = {
    "admin", "api", "backend", "boot", "branch", "bug", "cache", "chatgpt",
    "claude", "client", "code", "codex", "commit", "config", "database",
    "delete", "deploy", "deployment", "dev", "discord", "docker", "endpoint",
    "error", "fix", "fixed", "frontend", "gemini", "git", "github", "hello",
    "insert", "java", "jira", "kafka", "kubernetes", "login", "logout", "merge",
    "mvn", "no", "npm", "ok", "okay", "please", "prod", "production", "pull",
    "push", "query", "redis", "request", "response", "select", "server", "slack",
    "snake", "spring", "sql", "staging", "teams", "test", "testing", "thank",
    "thanks", "token", "update", "user", "world", "yes", "msg", "support",
}
COMMON_ENGLISH_PARTS = ("th", "ing", "tion", "ment", "er", "ed", "ly", "ous")
COMMON_THAI_PARTS = (
    "ครับ", "ค่ะ", "ผม", "หนู", "แล้ว", "ไหม", "ไม่", "ได้", "ให้", "ไป",
    "มา", "ว่า", "นี้", "นั้น", "เดี๋ยว", "วันนี้", "พรุ่งนี้", "อะไร", "ยัง",
    "เลย", "นะ", "ของ", "กับ", "มัน", "จะ", "อยาก", "ต้อง", "ทำ", "แก้", "ช่วย",
)

TOKEN_RE = re.compile(r"\S+")
LATIN_RE = re.compile(r"[A-Za-z]")
WORD_RE = re.compile(r"[A-Za-z]+")
VOWEL_RE = re.compile(r"[aeiouy]", re.I)
THAI_RE = re.compile(r"[\u0e00-\u0e7f]")
THAI_BASE_RE = re.compile(r"[ก-ฮ]")
THAI_MARK_RE = re.compile(r"[ะาิีึืุูเแโใไ็่้๊๋์ํ]")

PRESERVE_PATTERNS = (
    re.compile(r"(?i)^(?:https?://|www\.)\S+$"),
    re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$"),
    re.compile(r"^(?:[A-Za-z]:[\\/]|/)[^\s]+$"),
    re.compile(r"(?i)^v?\d+(?:\.\d+)+(?:[-+][\w.-]+)?$"),
    re.compile(r"^[A-Za-z]+\d+$"),
    re.compile(r"^[A-Za-z][A-Za-z0-9]*(?:[_-][A-Za-z0-9]+)+$"),
    # camelCase / PascalCase code identifiers.
    re.compile(r"^(?:[a-z]+(?:[A-Z][A-Za-z0-9]*)+|[A-Z][a-z0-9]+(?:[A-Z][A-Za-z0-9]*)+)$"),
    re.compile(r"^[A-Z]{2,}[A-Z0-9]*-\d+$"),
)


def convert_en_to_th(text: str) -> str:
    return text.translate(EN_TO_TH)


def convert_th_to_en(text: str) -> str:
    return text.translate(TH_TO_EN)


def reverse_candidate(text: str) -> str | None:
    # Only accept a complete recognized English word, not arbitrary Latin shape.
    # Existing Thai fragments win when the interpretation is ambiguous.
    if not THAI_RE.search(text) or any(part in text for part in COMMON_THAI_PARTS):
        return None
    converted = convert_th_to_en(text)
    if converted.lower() in KNOWN_ENGLISH and len(converted) >= 3:
        return converted
    return None


def split_candidates(text: str) -> list[tuple[int, int, str]]:
    """Return non-whitespace spans; reconstruction preserves every separator."""
    return [(m.start(), m.end(), m.group()) for m in TOKEN_RE.finditer(text)]


def _words(text: str) -> list[str]:
    return [word.lower() for word in WORD_RE.findall(text)]


def is_protected(text: str) -> bool:
    if any(pattern.match(text) for pattern in PRESERVE_PATTERNS):
        return True
    words = _words(text)
    return bool(words) and all(word in KNOWN_ENGLISH for word in words)


def english_score(text: str) -> float:
    words = _words(text)
    if not words:
        return 0.0
    known_ratio = sum(word in KNOWN_ENGLISH for word in words) / len(words)
    letters = "".join(words)
    vowel_ratio = len(VOWEL_RE.findall(letters)) / max(1, len(letters))
    shape = 1.0 if 0.20 <= vowel_ratio <= 0.65 else (0.35 if vowel_ratio else 0.0)
    common = 1.0 if any(part in letters.lower() for part in COMMON_ENGLISH_PARTS) else 0.0
    alpha_ratio = sum(char.isalpha() and char.isascii() for char in text) / max(1, len(text))
    return min(1.0, 0.62 * known_ratio + 0.20 * shape + 0.10 * common + 0.08 * alpha_ratio)


def thai_score(text: str) -> float:
    meaningful = [char for char in text if not char.isspace()]
    if not meaningful:
        return 0.0
    thai_ratio = len(THAI_RE.findall(text)) / len(meaningful)
    base_ratio = len(THAI_BASE_RE.findall(text)) / len(meaningful)
    mark_bonus = min(1.0, len(THAI_MARK_RE.findall(text)) / max(1, len(THAI_BASE_RE.findall(text))))
    fragment_bonus = 1.0 if any(part in text for part in COMMON_THAI_PARTS) else 0.0
    return min(1.0, 0.58 * thai_ratio + 0.20 * base_ratio + 0.10 * mark_bonus + 0.12 * fragment_bonus)


def suspicion_score(text: str) -> float:
    letters = LATIN_RE.findall(text)
    if not letters:
        return 0.0
    length = len(text)
    punctuation = sum(char in ";[]',./" for char in text) / max(1, length)
    vowels = len(VOWEL_RE.findall(text)) / len(letters)
    score = min(0.30, punctuation * 1.5)
    if vowels < 0.12:
        score += 0.25
    if length >= LONG_GIBBERISH_LENGTH:
        score += 0.25
    if length >= VERY_LONG_GIBBERISH_LENGTH:
        score += 0.20
    if not any(word in KNOWN_ENGLISH for word in _words(text)):
        score += 0.15
    return min(1.0, score)


def should_convert(candidate: str) -> tuple[bool, float, float, float]:
    if len(candidate) < MIN_CANDIDATE_LENGTH or not LATIN_RE.search(candidate) or is_protected(candidate):
        return False, english_score(candidate), thai_score(convert_en_to_th(candidate)), 0.0
    converted = convert_en_to_th(candidate)
    eng = english_score(candidate)
    thai = thai_score(converted)
    suspicion = suspicion_score(candidate)
    margin = thai - eng
    decision = (
        thai >= MIN_THAI_SCORE
        and margin >= MIN_SCORE_MARGIN
        and (
            suspicion >= 0.25
            or len(candidate) >= LONG_GIBBERISH_LENGTH
            # Short wrong-layout Thai can look like a pronounceable but unknown
            # English token (for example: sojvp -> หน่อย).
            or (len(candidate) >= 5 and eng <= 0.30 and thai >= 0.72)
        )
    )
    return decision, eng, thai, suspicion


def smart_convert(text: str, debug: bool = False) -> str:
    output: list[str] = []
    position = 0
    logs: list[str] = []
    for start, end, candidate in split_candidates(text):
        output.append(text[position:start])
        decision, eng, thai, suspicion = should_convert(candidate)
        reverse = reverse_candidate(candidate)
        if THAI_RE.search(candidate):
            output.append(reverse if reverse is not None else candidate)
        else:
            output.append(convert_en_to_th(candidate) if decision else candidate)
        if debug:
            logs.append(
                f"candidate={candidate!r}\nenglish_score={eng:.3f}\n"
                f"thai_score={thai:.3f}\nsuspicion_score={suspicion:.3f}\n"
                f"decision={'CONVERT' if decision else 'KEEP'}\n"
            )
        position = end
    output.append(text[position:])
    if debug:
        DEBUG_LOG.write_text("\n".join(logs), encoding="utf-8")
    return "".join(output)


def _process_files(input_path: Path, output_path: Path, debug: bool) -> int:
    try:
        source = input_path.read_text(encoding="utf-8-sig")
        result = smart_convert(source, debug=debug)
        output_path.write_text(result, encoding="utf-8")
    except (OSError, UnicodeError, ValueError):
        return 1
    return 0


def _send_ctrl_key(key: int) -> None:
    """Send Ctrl+key through the Windows input queue."""
    user32 = ctypes.windll.user32
    user32.keybd_event(VK_CONTROL, 0, 0, 0)
    user32.keybd_event(key, 0, 0, 0)
    user32.keybd_event(key, 0, KEYEVENTF_KEYUP, 0)
    user32.keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, 0)


def _clipboard_text() -> str | None:
    user32 = ctypes.windll.user32
    kernel32 = ctypes.windll.kernel32
    user32.OpenClipboard.argtypes = (ctypes.wintypes.HWND,)
    user32.OpenClipboard.restype = ctypes.wintypes.BOOL
    user32.GetClipboardData.restype = ctypes.c_void_p
    kernel32.GlobalLock.argtypes = (ctypes.c_void_p,)
    kernel32.GlobalLock.restype = ctypes.c_void_p
    kernel32.GlobalUnlock.argtypes = (ctypes.c_void_p,)
    kernel32.GlobalUnlock.restype = ctypes.wintypes.BOOL
    if not user32.OpenClipboard(None):
        return None
    try:
        handle = user32.GetClipboardData(CF_UNICODETEXT)
        if not handle:
            return None
        pointer = kernel32.GlobalLock(handle)
        if not pointer:
            return None
        try:
            return ctypes.wstring_at(pointer)
        finally:
            kernel32.GlobalUnlock(handle)
    finally:
        user32.CloseClipboard()


def _set_clipboard_text(text: str) -> bool:
    user32 = ctypes.windll.user32
    kernel32 = ctypes.windll.kernel32
    user32.OpenClipboard.argtypes = (ctypes.wintypes.HWND,)
    user32.OpenClipboard.restype = ctypes.wintypes.BOOL
    user32.SetClipboardData.argtypes = (ctypes.wintypes.UINT, ctypes.c_void_p)
    user32.SetClipboardData.restype = ctypes.c_void_p
    kernel32.GlobalAlloc.argtypes = (ctypes.wintypes.UINT, ctypes.c_size_t)
    kernel32.GlobalAlloc.restype = ctypes.c_void_p
    kernel32.GlobalLock.argtypes = (ctypes.c_void_p,)
    kernel32.GlobalLock.restype = ctypes.c_void_p
    kernel32.GlobalUnlock.argtypes = (ctypes.c_void_p,)
    kernel32.GlobalUnlock.restype = ctypes.wintypes.BOOL
    kernel32.GlobalFree.argtypes = (ctypes.c_void_p,)
    kernel32.GlobalFree.restype = ctypes.c_void_p
    data = text.encode("utf-16-le") + b"\x00\x00"
    handle = kernel32.GlobalAlloc(GMEM_MOVEABLE, len(data))
    if not handle:
        return False
    pointer = kernel32.GlobalLock(handle)
    if not pointer:
        kernel32.GlobalFree(handle)
        return False
    ctypes.memmove(pointer, data, len(data))
    kernel32.GlobalUnlock(handle)
    if not user32.OpenClipboard(None):
        kernel32.GlobalFree(handle)
        return False
    success = False
    try:
        if user32.EmptyClipboard():
            # Windows owns the allocation after SetClipboardData succeeds.
            success = bool(user32.SetClipboardData(CF_UNICODETEXT, handle))
    finally:
        user32.CloseClipboard()
    if not success:
        kernel32.GlobalFree(handle)
    return success


def _wait_for_copied_text(previous: str | None, timeout: float = 0.6) -> str | None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        current = _clipboard_text()
        if current is not None and current != previous:
            return current
        time.sleep(0.01)
    return None


def _copy_selection(sentinel: str) -> str | None:
    """Copy the current selection and return None when nothing was copied."""
    if not _set_clipboard_text(sentinel):
        return None
    _send_ctrl_key(VK_C)
    return _wait_for_copied_text(sentinel)


def convert_current_selection(mode: str = "smart") -> None:
    """Convert the selection, falling back to Ctrl+A when none is selected."""
    previous = _clipboard_text()
    # A sentinel makes copying identical text detectable and is restored below.
    sentinel = f"__SMART_LAYOUT_{time.monotonic_ns()}__"
    selected = _copy_selection(sentinel)
    if selected is None:
        _send_ctrl_key(0x41)  # Ctrl+A
        time.sleep(0.03)
        selected = _copy_selection(sentinel)
    if selected is None:
        if previous is not None:
            _set_clipboard_text(previous)
        return
    result = (convert_en_to_th(selected) if mode == "en-th" else
              convert_th_to_en(selected) if mode == "th-en" else smart_convert(selected))
    if result == selected or not _set_clipboard_text(result):
        if previous is not None:
            _set_clipboard_text(previous)
        return
    _send_ctrl_key(VK_V)
    time.sleep(0.12)
    if previous is not None:
        _set_clipboard_text(previous)


def run_hotkey_service() -> int:
    """Register Ctrl+F10 globally and run a near-zero-CPU Windows message loop."""
    from windows_runtime import run
    return run(convert_current_selection)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("text", nargs="?", help="text to convert (debug/manual use)")
    parser.add_argument("--input", type=Path, help="UTF-8 input file")
    parser.add_argument("--output", type=Path, help="UTF-8 output file")
    parser.add_argument("--debug", action="store_true", help="write per-token score log")
    parser.add_argument("--hotkey", action="store_true", help="run the global Ctrl+F10 service")
    parser.add_argument("--startup", choices=("install", "remove"))
    parser.add_argument("--mode", choices=("smart", "en-th", "th-en"), default="smart")
    args = parser.parse_args(argv)
    if args.startup:
        from windows_runtime import set_startup
        set_startup(args.startup == "install")
        return 0
    if args.hotkey or (args.text is None and not args.input and not args.output):
        return run_hotkey_service()
    if args.input or args.output:
        if not (args.input and args.output):
            parser.error("--input and --output must be used together")
        return _process_files(args.input, args.output, args.debug)
    if args.text is None:
        parser.error("provide text or --input/--output")
    result = (convert_en_to_th(args.text) if args.mode == "en-th" else
              convert_th_to_en(args.text) if args.mode == "th-en" else
              smart_convert(args.text, debug=args.debug))
    if sys.stdout is not None:
        sys.stdout.write(result)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
