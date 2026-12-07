"""Build clean <addon>.zip packages for all tracked addons and update the orphan 'releases' branch."""

from __future__ import annotations

import fnmatch
import os
import re
import subprocess
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wowkit

REPO_ROOT = os.path.abspath(os.path.join(wowkit.KIT_ROOT, "..", "..", ".."))
ADDONS_ROOT = os.path.join(REPO_ROOT, "wowaddons")

EXCLUDE_DIRS = {".git", ".vscode", "tests", "tools", "__pycache__", ".release", "guides"}
EXCLUDE_FILES = [".luacheckrc", ".pkgmeta", ".gitignore", "README.md", "NOTES.md", "*.zip", "*.bak"]
SKIP_ADDONS: set[str] = set()
ZIP_TIMESTAMP = (2026, 1, 1, 0, 0, 0)
# Stay comfortably below GitHub's 100 MB single-file hard limit (GH001).
MAX_ZIP_BYTES = 85 * 1024 * 1024


def _excluded_dir(name: str) -> bool:
    return name.casefold() in EXCLUDE_DIRS


def _excluded_file(name: str) -> bool:
    return any(fnmatch.fnmatch(name, pat) for pat in EXCLUDE_FILES)


def read_toc_meta(toc_path: str) -> dict[str, str]:
    meta: dict[str, str] = {}
    with open(toc_path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            m = re.match(r"^##\s*([A-Za-z0-9_-]+)\s*:\s*(.+?)\s*$", line)
            if m:
                val = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", m.group(2)).strip()
                meta[m.group(1)] = val
    return meta


def discover_addons(addons_root: str) -> list[tuple[str, str, dict[str, str]]]:
    found: list[tuple[str, str, dict[str, str]]] = []
    if not os.path.isdir(addons_root):
        return found
    for name in sorted(os.listdir(addons_root)):
        if name in SKIP_ADDONS or name.startswith("."):
            continue
        addon_dir = os.path.join(addons_root, name)
        toc_path = os.path.join(addon_dir, f"{name}.toc")
        if os.path.isdir(addon_dir) and os.path.isfile(toc_path):
            found.append((name, addon_dir, read_toc_meta(toc_path)))
    return found


def _collect_addon_files(name: str, addon_dir: str) -> list[tuple[str, str]]:
    files: list[tuple[str, str]] = []
    for dirpath, dirnames, filenames in os.walk(addon_dir):
        dirnames[:] = sorted(d for d in dirnames if not _excluded_dir(d))
        for fname in sorted(filenames):
            if _excluded_file(fname):
                continue
            full_path = os.path.join(dirpath, fname)
            rel_path = os.path.relpath(full_path, addon_dir).replace("\\", "/")
            files.append((f"{name}/{rel_path}", full_path))
    return files


def _write_zip_entry(zf: zipfile.ZipFile, arcname: str, full_path: str) -> None:
    info = zipfile.ZipInfo(arcname, date_time=ZIP_TIMESTAMP)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    with open(full_path, "rb") as src_file:
        zf.writestr(info, src_file.read(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)


def build_addon_zips(name: str, addon_dir: str, work_dir: str) -> list[tuple[str, str, int, int]]:
    """Build <name>.zip, or split into <name>-partN.zip archives if over MAX_ZIP_BYTES."""
    files = _collect_addon_files(name, addon_dir)
    single_name = f"{name}.zip"
    single_path = os.path.join(work_dir, single_name)

    with zipfile.ZipFile(single_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for arcname, full_path in files:
            _write_zip_entry(zf, arcname, full_path)

    single_size = os.path.getsize(single_path)
    if single_size <= MAX_ZIP_BYTES:
        return [(single_name, single_path, len(files), single_size)]

    # Re-pack into multiple standard .zip parts that extract cleanly into the same AddOns/<name>/ folder.
    os.remove(single_path)
    parts: list[tuple[str, str, int, int]] = []
    part_idx = 1
    part_name = f"{name}-part{part_idx}.zip"
    part_path = os.path.join(work_dir, part_name)
    zf = zipfile.ZipFile(part_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6)
    part_count = 0

    try:
        for arcname, full_path in files:
            if part_count > 0 and zf.fp is not None and zf.fp.tell() >= MAX_ZIP_BYTES:
                zf.close()
                parts.append((part_name, part_path, part_count, os.path.getsize(part_path)))
                part_idx += 1
                part_name = f"{name}-part{part_idx}.zip"
                part_path = os.path.join(work_dir, part_name)
                zf = zipfile.ZipFile(part_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6)
                part_count = 0
            _write_zip_entry(zf, arcname, full_path)
            part_count += 1
    finally:
        zf.close()

    if part_count > 0:
        parts.append((part_name, part_path, part_count, os.path.getsize(part_path)))
    return parts


def format_size(num_bytes: int) -> str:
    if num_bytes >= 1024 * 1024:
        return f"{num_bytes / (1024 * 1024):.2f} MB"
    return f"{num_bytes / 1024:.1f} KB"


def build_releases_readme(entries: list[dict[str, object]], main_sha: str) -> str:
    lines = [
        "# Dave's WoW: Forever Addons — Releases",
        "",
        f"Ready-to-install `.zip` packages built from `main` (`{main_sha}`) for **WoW: Forever** (`Interface 16001`).",
        "",
        "## Install",
        "",
        "1. Click any `.zip` below and download it.",
        "2. Extract it into `World of Warcraft\\_forever_\\Interface\\AddOns\\` so the folder sits at `Interface\\AddOns\\<addon_name>\\`.",
        "   - For **Dave's Map**, extract `daves_map.zip` together with `daves_map_data.zip` (QuestieDB Forever pins) and all `daves_map_textures` archive part(s) (OpenMap seamless world & dungeon art).",
        "   - If a large addon is split into `-part1.zip`, `-part2.zip`, ... (to stay under GitHub's 100 MB file limit), extract every part into `Interface\\AddOns\\` so they merge into one addon folder.",
        "3. Fully restart the WoW: Forever client (or `/reload` when updating Lua-only changes).",
        "",
        "## Addons",
        "",
        "| Addon | Version | Download | Size | Description |",
        "| --- | --- | --- | --- | --- |",
    ]
    for e in entries:
        zips = e["zips"]
        links = ", ".join(f"[`{z}`]({z})" for z in zips)
        lines.append(
            f"| **{e['title']}** (`{e['name']}`) | `v{e['version']}` | {links} | {e['size']} | {e['notes']} |"
        )
    lines.append("")
    return "\n".join(lines)


def run_git(args: list[str], input_text: str | None = None) -> str:
    proc = subprocess.run(
        ["git", *args],
        cwd=REPO_ROOT,
        input=input_text.encode("utf-8") if input_text is not None else None,
        capture_output=True,
    )
    if proc.returncode != 0:
        err = (proc.stderr or proc.stdout).decode("utf-8", errors="replace").strip()
        wowkit.die(f"git {' '.join(args)} failed: {err}")
    return proc.stdout.decode("utf-8", errors="replace").strip()


def main(argv: list[str]) -> None:
    args = wowkit.parse_ps_args(argv, [
        ("Branch", "value", "releases"),
        ("Remote", "value", "origin"),
        ("OutputDir", "value", None),
        ("Push", "switch", False),
        ("WhatIf", "switch", False),
    ])
    branch = args["Branch"]
    remote = args["Remote"]
    out_dir = os.path.abspath(args["OutputDir"]) if args["OutputDir"] else None

    addons = discover_addons(ADDONS_ROOT)
    if not addons:
        wowkit.die(f"No addons found in {ADDONS_ROOT}")

    main_sha = run_git(["rev-parse", "--short", "HEAD"])

    if args["WhatIf"]:
        for name, _, meta in addons:
            ver = meta.get("Version", "dev").lstrip("vV") or "dev"
            wowkit.host(f"[WhatIf] Would package {name}.zip (v{ver})")
        wowkit.host(f"[WhatIf] Would update orphan branch '{branch}' from HEAD {main_sha}" + (f" and push to {remote}" if args["Push"] else ""))
        return

    with tempfile.TemporaryDirectory(prefix="wow-releases-") as tmp_dir:
        work_dir = out_dir or tmp_dir
        os.makedirs(work_dir, exist_ok=True)

        entries: list[dict[str, object]] = []
        summary_parts: list[str] = []
        built_files: list[tuple[str, str]] = []

        for name, addon_dir, meta in addons:
            parts = build_addon_zips(name, addon_dir, work_dir)
            ver = meta.get("Version", "dev").lstrip("vV") or "dev"
            total_bytes = sum(p[3] for p in parts)
            size_str = format_size(total_bytes)
            if len(parts) > 1:
                size_str = f"{size_str} ({len(parts)} parts)"
            for zip_name, zip_path, count, size_bytes in parts:
                wowkit.host(f"Packed {zip_name} (v{ver}, {count} files, {format_size(size_bytes)})")
                built_files.append((zip_name, zip_path))
            entries.append({
                "name": name,
                "title": meta.get("Title", name),
                "version": ver,
                "zips": [p[0] for p in parts],
                "size": size_str,
                "notes": meta.get("Notes", ""),
            })
            summary_parts.append(f"{name} v{ver}")

        readme_path = os.path.join(work_dir, "README.md")
        with open(readme_path, "w", encoding="utf-8", newline="\n") as f:
            f.write(build_releases_readme(entries, main_sha))
        built_files.append(("README.md", readme_path))

        if out_dir:
            wowkit.host(f"Wrote {len(built_files) - 1} addon zip(s) and README.md to {out_dir}")
            return

        tree_lines: list[str] = []
        for fname, fpath in sorted(built_files, key=lambda x: x[0]):
            blob_sha = run_git(["hash-object", "-w", "--no-filters", fpath])
            tree_lines.append(f"100644 blob {blob_sha}\t{fname}")

        tree_sha = run_git(["mktree"], input_text="\n".join(tree_lines) + "\n")
        commit_msg = f"Releases ({main_sha}): " + ", ".join(summary_parts)
        commit_sha = run_git(["commit-tree", tree_sha, "-m", commit_msg])
        run_git(["update-ref", f"refs/heads/{branch}", commit_sha])
        wowkit.host(f"Updated orphan branch '{branch}' -> {commit_sha[:7]} ({commit_msg})")

        if args["Push"]:
            run_git(["push", "--force", remote, f"refs/heads/{branch}:refs/heads/{branch}"])
            wowkit.host(f"Pushed '{branch}' to {remote}/{branch}")


if __name__ == "__main__":
    main(sys.argv[1:])
