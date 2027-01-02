#!/usr/bin/env python3
"""Restore pinned binary dependencies from the matching Strata source release."""
from pathlib import Path
import hashlib, io, json, time, urllib.request, zipfile


def fetch(url, tries=6):
    """GitHub's Macs sometimes can't reach github.com for a moment; that used to end a whole release."""
    for attempt in range(1, tries + 1):
        try:
            with urllib.request.urlopen(url, timeout=120) as response:
                return response.read()
        except OSError as problem:
            if attempt == tries:
                raise
            print(f"Attempt {attempt} failed ({problem}); trying again…", flush=True)
            time.sleep(attempt * 20)
root = Path(__file__).resolve().parent.parent
expected = json.loads((root / "Scripts/bundled-dependencies.json").read_text())
missing = [name for name, digest in expected.items() if not (root/name).exists() or hashlib.sha256((root/name).read_bytes()).hexdigest() != digest]
if missing:
    url = "https://github.com/huzaifahshahid71-ops/Strata/releases/download/v3.8.11-r11/Strata-r11-source.zip"
    print("Downloading pinned dependencies from Strata revision 11…")
    archive = zipfile.ZipFile(io.BytesIO(fetch(url)))
    for name in missing:
        data = archive.read("Strata/" + name)
        if hashlib.sha256(data).hexdigest() != expected[name]:
            raise SystemExit("Dependency checksum mismatch: " + name)
        destination = root/name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
        print("Verified " + name)
print("Bundled dependencies ready.")
