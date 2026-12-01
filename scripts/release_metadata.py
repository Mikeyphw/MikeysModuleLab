#!/usr/bin/env python3
"""Generate release metadata from the exact tested ZIP, never from loose source."""
import hashlib, json, pathlib, re, sys, zipfile
ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "https://github.com/Mikeyphw/MikeysModuleLab"

def prepare(tag, dist):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError("Expected stable vX.Y.Z tag")
    version = tag[1:]
    name = f"MikeysModuleLab-{tag}.zip"
    path = dist / name
    with zipfile.ZipFile(path) as z:
        if z.testzip() or z.namelist().count("module.prop") != 1: raise ValueError("Invalid ZIP")
        raw = z.read("module.prop")
    if raw != (ROOT / "module/module.prop").read_bytes(): raise ValueError("Package/source metadata mismatch")
    props = {}
    for line in raw.decode().splitlines():
        key, val = line.split("=", 1)
        if key in props: raise ValueError("Duplicate property")
        props[key] = val
    if props.get("id") != "mikeysmodulelab" or props.get("version") != version or props.get("updateJson") != BASE + "/releases/latest/download/update.json":
        raise ValueError("Module metadata does not match release")
    code = props.get("versionCode", "")
    if not re.fullmatch(r"[1-9][0-9]*", code) or int(code) > 2147483647: raise ValueError("Invalid versionCode")
    checksum = hashlib.sha256(path.read_bytes()).hexdigest() + "  " + name + "\n"
    if (dist / (name + ".sha256")).read_text() != checksum: raise ValueError("Checksum mismatch")
    changelog = (ROOT / "CHANGELOG.md").read_text()
    if not changelog.startswith(f"# {tag}\n") or not changelog.strip()[len(tag)+2:].strip():
        raise ValueError("CHANGELOG.md must begin with the release heading and notes")
    url = BASE + "/releases/download/" + tag + "/"
    meta = dict(version=version, versionCode=int(code), zipUrl=url+name, changelog=url+"changelog.md")
    (dist / "update.json").write_text(json.dumps(meta, indent=2)+"\n")
    (dist / "changelog.md").write_text(changelog)
    return meta

if __name__ == "__main__":
    if len(sys.argv) != 3: raise SystemExit("usage: release_metadata.py TAG DIST")
    print(json.dumps(prepare(sys.argv[1], pathlib.Path(sys.argv[2]))))
