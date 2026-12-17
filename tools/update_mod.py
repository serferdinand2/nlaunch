#!/usr/bin/env python3
"""Nosgoth Community Mod updater: what the mod's NosgothLauncher.exe does on start
(its .NET code can't run under Wine on Apple silicon).

Reads the manifest from the update URL in NosgothLauncher.exe.config, then for each file:
  missing -> download; present + Mandatory + SHA-256 differs -> download.
Originals that get replaced are copied once to ~/Games/Nosgoth/mod/originals/ first.
"""
import hashlib, json, os, re, shutil, subprocess, sys, tempfile, urllib.parse

GAME = os.path.realpath(sys.argv[1])
BACKUP = os.path.expanduser("~/Games/Nosgoth/mod/originals")
CFG = os.path.join(GAME, "NosgothLauncher.exe.config")
LAUNCHER_BUILD = 101

def update_url():
    m = re.search(r'name="updateURL".*?<value>(.*?)</value>', open(CFG, encoding="utf-8-sig").read(), re.S)
    return m.group(1).strip() if m else "https://api.nosgoth.rip/manifest"

def curl(url, protocols, *options):
    # -q: ignore ~/.curlrc. Redirects may only use the same protocols.
    return subprocess.run(["curl", "-q", "-fsSL", "--proto", "=" + protocols, "--proto-redir", "=" + protocols,
                           "-A", "NosgothLauncher", *options, "--url", url], capture_output=True)

def fetch_manifest(url):
    # Everything else is checked against this file, so it must come over HTTPS all the way.
    r = curl(url, "https")
    if r.returncode:
        sys.exit(f"Could not get the update manifest: {r.stderr.decode(errors='replace').strip()}")
    return r.stdout

def fetch_file(url, dest):
    # Some file links in the manifest are plain http://. Try the https:// form first and fall back
    # to http; the caller checks every file against its SHA-256 from the HTTPS manifest.
    parts = urllib.parse.urlsplit(str(url))
    if parts.scheme not in ("http", "https") or not parts.hostname:
        sys.exit(f"Refusing an unexpected download address: {url!r}")
    for scheme, protocols in (("https", "https"), ("http", "http,https")):
        if scheme == "http" and parts.scheme != "http":
            break
        r = curl(parts._replace(scheme=scheme).geturl(), protocols, "-o", dest)
        if r.returncode == 0:
            return
    raise RuntimeError(f"download failed: {url}: {r.stderr.decode(errors='replace').strip()}")

def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

def get(d, k, default=None):  # Json.NET matches property names case-insensitively
    for kk, v in d.items():
        if kk.lower() == k.lower():
            return v
    return default

def main():
    print("Fetching update manifest...")
    url = update_url()
    if not url.startswith("https://"):
        sys.exit("Refusing a non-HTTPS manifest URL: " + url)
    man = json.loads(fetch_manifest(url))
    if (get(man, "LauncherBuild") or 0) > LAUNCHER_BUILD:
        print(f"Note: the mod has a newer launcher (build {get(man, 'LauncherBuild')}); "
              f"this Mac setup does not use it. Installer: {get(man, 'DownloadURL')}")
    files = get(man, "Files") or []
    changed = 0
    for fm in files:
        rel = (str(get(fm, "Path") or "") + "\\" + str(get(fm, "File"))).replace("\\", "/").strip("/")
        rel = re.sub(r"^(\./)+", "", rel)
        dest = os.path.realpath(os.path.join(GAME, rel))
        if not dest.startswith(GAME + os.sep):
            print(f"  skipped (outside the game folder): {rel}")
            continue
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        want = str(get(fm, "Hash") or "").lower()
        if os.path.exists(dest):
            if not get(fm, "Mandatory") or sha256(dest) == want:
                print(f"  ok          {rel}")
                continue
            b = os.path.join(BACKUP, rel)
            if not os.path.exists(b):
                os.makedirs(os.path.dirname(b), exist_ok=True)
                shutil.copy2(dest, b)
        if not re.fullmatch(r"[0-9a-f]{64}", want):
            sys.exit(f"  FAILED: the manifest has no valid SHA-256 for {rel}; not downloading it")
        print(f"  downloading {rel}")
        fd, tmp = tempfile.mkstemp(dir=os.path.dirname(dest)); os.close(fd)
        try:
            fetch_file(get(fm, "DownloadURL"), tmp)
            got = sha256(tmp)
            if got != want:
                print(f"  FAILED: {rel} hash mismatch after download")
                os.remove(tmp); sys.exit(1)
            os.replace(tmp, dest)
            changed += 1
        finally:
            if os.path.exists(tmp):
                os.remove(tmp)
    print(f"Verification complete. Ready to play. ({len(files)} files checked, {changed} updated)")

if __name__ == "__main__":
    main()
