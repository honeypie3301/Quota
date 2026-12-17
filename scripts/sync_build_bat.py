#!/usr/bin/env python3
from __future__ import annotations

import base64
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUST_DIR = ROOT / "rust"
ROOT_BAT = ROOT / "build_quota.bat"
RUST_BAT = RUST_DIR / "build_quota.bat"
MARKER = "REM ================== EMBEDDED REGENERATIVE PAYLOAD =================="

TEXT_FILES = [
    "Cargo.toml",
    "build.rs",
    "src/main.rs",
    "src/scanner.rs",
    "src/treemap.rs",
    "src/duplicates.rs",
    "src/gui.rs",
]

B64_FILES = [
    "assets/icon.ico",
    "assets/icon_64.rgba",
]


def load_header() -> bytes:
    raw = ROOT_BAT.read_bytes()
    idx = raw.find(MARKER.encode("utf-8"))
    if idx < 0:
        raise RuntimeError(f"Could not find payload marker in {ROOT_BAT}")
    line_end = raw.find(b"\n", idx)
    if line_end < 0:
        raise RuntimeError("Invalid header termination in build_quota.bat")
    return raw[: line_end + 1]


def build_payload() -> bytes:
    chunks: list[bytes] = [load_header()]
    for rel in TEXT_FILES:
        p = RUST_DIR / rel
        if not p.is_file():
            raise FileNotFoundError(f"Missing text file: {p}")
        text = p.read_text(encoding="utf-8").replace("\r\n", "\n").rstrip("\n")
        crlf_body = text.replace("\n", "\r\n").encode("utf-8")
        chunks.append(f"###__QUOTA_FILE_BEGIN:{rel}\r\n".encode("utf-8"))
        chunks.append(crlf_body)
        chunks.append(b"\r\n")
        chunks.append(f"###__QUOTA_FILE_END:{rel}\r\n".encode("utf-8"))

    for rel in B64_FILES:
        p = RUST_DIR / rel
        if not p.is_file():
            raise FileNotFoundError(f"Missing binary file: {p}")
        b64 = base64.b64encode(p.read_bytes()).decode("ascii")
        lines = [b64[i : i + 120] for i in range(0, len(b64), 120)]
        chunks.append(f"###__QUOTA_B64_BEGIN:{rel}\r\n".encode("utf-8"))
        chunks.append("\r\n".join(lines).encode("ascii"))
        chunks.append(b"\r\n")
        chunks.append(f"###__QUOTA_B64_END:{rel}\r\n".encode("utf-8"))

    return b"".join(chunks)


def verify_roundtrip(blob: bytes) -> None:
    text = blob.decode("utf-8")
    for rel in TEXT_FILES:
        begin = f"###__QUOTA_FILE_BEGIN:{rel}\n"
        end = f"\n###__QUOTA_FILE_END:{rel}\n"
        norm = text.replace("\r\n", "\n")
        s = norm.find(begin)
        if s < 0:
            raise AssertionError(f"Missing BEGIN for {rel}")
        e = norm.find(end, s + len(begin))
        if e < 0:
            raise AssertionError(f"Missing END for {rel}")
        extracted = norm[s + len(begin) : e] + "\n"
        disk_text = (RUST_DIR / rel).read_text(encoding="utf-8").replace("\r\n", "\n")
        if extracted != disk_text:
            raise AssertionError(f"Round-trip mismatch for {rel}")

    for rel in B64_FILES:
        begin = f"###__QUOTA_B64_BEGIN:{rel}\n"
        end = f"\n###__QUOTA_B64_END:{rel}\n"
        norm = text.replace("\r\n", "\n")
        s = norm.find(begin)
        if s < 0:
            raise AssertionError(f"Missing B64 BEGIN for {rel}")
        e = norm.find(end, s + len(begin))
        if e < 0:
            raise AssertionError(f"Missing B64 END for {rel}")
        b64_clean = "".join(norm[s + len(begin) : e].split())
        decoded = base64.b64decode(b64_clean)
        disk_bytes = (RUST_DIR / rel).read_bytes()
        if decoded != disk_bytes:
            raise AssertionError(f"Round-trip binary mismatch for {rel}")


def main() -> int:
    check_only = "--check" in sys.argv[1:]
    payload = build_payload()
    verify_roundtrip(payload)

    if check_only:
        ok = True
        for target in (ROOT_BAT, RUST_BAT):
            if not target.is_file() or target.read_bytes() != payload:
                print(f"OUT OF SYNC: {target.relative_to(ROOT)}", file=sys.stderr)
                ok = False
        return 0 if ok else 1

    ROOT_BAT.write_bytes(payload)
    RUST_BAT.write_bytes(payload)
    print(f"Synced {ROOT_BAT.name} and rust/{RUST_BAT.name} ({len(payload)} bytes, verified 9/9 files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
