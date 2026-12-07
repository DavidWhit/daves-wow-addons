---
name: wow-addon-release
description: Prepare a WoW Forever addon release - bump the version, make sure the TOC Interface number matches the live client, validate, build a clean zip, and set up BigWigsMods/packager (.pkgmeta, GitHub Actions) for CurseForge/Wago/WoWInterface. Use when the user wants to publish, package, zip, release or update the version of a WoW addon.
argument-hint: "[addon folder] [new version]"
disable-model-invocation: true
---

# Release a WoW addon

Arguments: `$ARGUMENTS`.

## 1. Gate on a clean check

```powershell
py -3 "${CLAUDE_PLUGIN_ROOT}/scripts/Find-WowInstall.py"
py -3 "${CLAUDE_PLUGIN_ROOT}/scripts/Test-WowAddon.py" -Path "<addon>" -Flavor forever -NoInfo
```

Don't release with errors. Warnings need either a fix or a stated reason. If changes since the last release haven't had a full code review yet, run `Prepare-WowReview.py -Path "<addon>" -Full` and complete **wow-addon-test** step 2 first.

## 2. Version and Interface

- Bump `## Version:` in the TOC (semver, e.g. `1.4.0`). Add a changelog entry if the project keeps one.
- `## Interface:` must match the current WoW: Forever Interface number (`16001`, or whatever `Find-WowInstall.py` reports).

## 3. Publish all `<addon>.zip` packages to the `releases` branch

Whenever committing and pushing to `main`, update the orphan `releases` branch with fresh `<addon>.zip` archives for all 12 tracked `daves_*` addons (`daves_balls`, `daves_battletext`, `daves_castbar`, `daves_chat`, `daves_cooldown`, `daves_map`, `daves_map_data`, `daves_map_textures`, `daves_outofmyway`, `daves_plater`, `daves_sack`, `daves_stancebars`):

```powershell
py -3 "${CLAUDE_PLUGIN_ROOT}/scripts/Publish-WowReleases.py" -Push
```

`Publish-WowReleases.py` packs each addon's runtime files under `<addon>/...` (excluding `tools/`, `tests/`, `guides/`, `.vscode/`, `.luacheckrc`, `.pkgmeta`, `.gitignore`, `README.md`, `NOTES.md`, `*.zip`), automatically splits any archive over `85 MB` into standard `<addon>-partN.zip` files (staying safely under GitHub's `100 MB` file limit), generates an install `README.md` with versions and sizes, writes a single parentless (orphan) commit onto `refs/heads/releases` without switching the working tree, and force-pushes `releases` to `origin` so binary zips never bloat history. Pass `-OutputDir <dir>` to write the `.zip` files to a local folder instead.

## 4. Build a single zip by hand (optional)

The zip must contain the addon **folder** at its root (`MyAddon/MyAddon.toc`), not loose files. Exclude dev files:

```powershell
$src = "<addon folder>"; $name = Split-Path $src -Leaf
$ver = (Select-String -Path "$src\$name.toc" -Pattern '^## Version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
$stage = Join-Path $env:TEMP "wowrel\$name"; Remove-Item (Split-Path $stage) -Recurse -Force -ErrorAction SilentlyContinue
robocopy $src $stage /E /XD .git .vscode tests tools __pycache__ .release /XF .luacheckrc .pkgmeta .gitignore README.md NOTES.md *.zip | Out-Null
Compress-Archive -Path $stage -DestinationPath (Join-Path (Split-Path $src) "$name-$ver.zip") -Force
```

Then test the zip itself: extract it over the deployed copy (`Deploy-WowAddon.py -Mode Copy` gives the same layout) and do the in-game checks from **wow-addon-test**.

## 4. Automated releases with BigWigsMods/packager (optional)

The packager (https://github.com/BigWigsMods/packager) builds zips from git tags and uploads them to CurseForge, Wago and WoWInterface. The template's `.pkgmeta` already sets `package-as` and `ignore`.

- **Workflow:** copy `${CLAUDE_PLUGIN_ROOT}/templates/github/release.yml` to `<repo>/.github/workflows/release.yml`. It follows the packager wiki's example (packager v2, `actions/checkout@v7`, `fetch-depth: 0`).
- **Secrets** (repo Settings → Secrets): `CF_API_KEY`, `WAGO_API_TOKEN`, `WOWI_API_TOKEN`; `GITHUB_TOKEN` is automatic. `release.sh` also accepts the newer names `CF_API_TOKEN` and `GITHUB_API_TOKEN`.
- **Project IDs** go in the TOC (`## X-Curse-Project-ID:`, `## X-Wago-ID:`, `## X-WoWI-ID:`) or as arguments (`-p`, `-a`, `-w`).
- **Keywords:** `@project-version@` in `## Version:`; `--@version-forever@` … `--@end-version-forever@` blocks keep code only in the Forever build.

**Forever support** (checked in the packager's `release.sh`, 2026-10-03): game type `forever` (alias `camelot`), auto-detected from `## Interface: 16xxx`. `-S` generates a `<Name>_Camelot.toc`, and `-g forever` forces the flavor.

## 5. Report

Give the zip path, version, Interface number shipped, and the validation result. Publishing to CurseForge/Wago is outward-facing, so let the user do it, or get explicit confirmation before pushing a tag that triggers an upload.
