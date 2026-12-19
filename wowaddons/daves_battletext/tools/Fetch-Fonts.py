"""Download static non-serif SIL OFL / Apache 2.0 combat & UI fonts into daves_battletext and daves_plater.

House rule: NEVER include serif fonts. Keep only crisp sans-serif, condensed,
geometric, futuristic, bubble, comic/brush display, retro pixel, and monospace
fonts suitable for combat text and nameplates.
"""

from __future__ import annotations

import os
import shutil
import struct
import urllib.request

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", "..", ".."))
TARGETS = [
    os.path.join(REPO_ROOT, "wowaddons", "daves_battletext", "Fonts"),
    os.path.join(REPO_ROOT, "wowaddons", "daves_plater", "Fonts"),
]

GF = "https://raw.githubusercontent.com/google/fonts/main/ofl"
AP = "https://raw.githubusercontent.com/google/fonts/main/apache"
JB = "https://raw.githubusercontent.com/JetBrains/JetBrainsMono/master/fonts/ttf"
DP = "https://raw.githubusercontent.com/googlefonts/dynapuff/main/fonts/ttf"
OR = "https://raw.githubusercontent.com/theleagueof/orbitron/master"

# 17 curated static non-serif fonts (never include serif fonts)
FONTS = [
    ("BebasNeue-Regular.ttf", f"{GF}/bebasneue/BebasNeue-Regular.ttf", "Bebas Neue", "SIL OFL 1.1"),
    ("BarlowCondensed-Bold.ttf", f"{GF}/barlowcondensed/BarlowCondensed-Bold.ttf", "Barlow Condensed Bold", "SIL OFL 1.1"),
    ("FjallaOne-Regular.ttf", f"{GF}/fjallaone/FjallaOne-Regular.ttf", "Fjalla One", "SIL OFL 1.1"),
    ("Rajdhani-Bold.ttf", f"{GF}/rajdhani/Rajdhani-Bold.ttf", "Rajdhani Bold", "SIL OFL 1.1"),
    ("Kanit-Bold.ttf", f"{GF}/kanit/Kanit-Bold.ttf", "Kanit Bold", "SIL OFL 1.1"),
    ("RussoOne-Regular.ttf", f"{GF}/russoone/RussoOne-Regular.ttf", "Russo One", "SIL OFL 1.1"),
    ("ChakraPetch-Bold.ttf", f"{GF}/chakrapetch/ChakraPetch-Bold.ttf", "Chakra Petch Bold", "SIL OFL 1.1"),
    ("Orbitron-Bold.ttf", f"{OR}/Orbitron%20Bold.ttf", "Orbitron Bold", "SIL OFL 1.1"),
    ("Anton-Regular.ttf", f"{GF}/anton/Anton-Regular.ttf", "Anton", "SIL OFL 1.1"),
    ("ArchivoBlack-Regular.ttf", f"{GF}/archivoblack/ArchivoBlack-Regular.ttf", "Archivo Black", "SIL OFL 1.1"),
    ("Bangers-Regular.ttf", f"{GF}/bangers/Bangers-Regular.ttf", "Bangers", "SIL OFL 1.1"),
    ("LuckiestGuy-Regular.ttf", f"{AP}/luckiestguy/LuckiestGuy-Regular.ttf", "Luckiest Guy", "Apache 2.0"),
    ("DynaPuff-Bold.ttf", f"{DP}/DynaPuff-Bold.ttf", "DynaPuff Bold", "SIL OFL 1.1"),
    ("PermanentMarker-Regular.ttf", f"{AP}/permanentmarker/PermanentMarker-Regular.ttf", "Permanent Marker", "Apache 2.0"),
    ("FugazOne-Regular.ttf", f"{GF}/fugazone/FugazOne-Regular.ttf", "Fugaz One", "SIL OFL 1.1"),
    ("Silkscreen-Regular.ttf", f"{GF}/silkscreen/Silkscreen-Regular.ttf", "Silkscreen", "SIL OFL 1.1"),
    ("JetBrainsMono-Bold.ttf", f"{JB}/JetBrainsMono-Bold.ttf", "JetBrains Mono Bold", "SIL OFL 1.1"),
]

OFL_URL = f"{GF}/bebasneue/OFL.txt"


def verify_ttf(data: bytes, name: str) -> None:
    if len(data) < 12:
        raise ValueError(f"{name}: file too small ({len(data)} bytes)")
    sig, num_tables = struct.unpack(">IH", data[:6])
    if sig not in (0x00010000, 0x4F54544F, 0x74727565):
        raise ValueError(f"{name}: invalid SFNT signature 0x{sig:08x}")
    if len(data) >= 12 + num_tables * 16:
        for i in range(num_tables):
            tag = data[12 + i * 16 : 16 + i * 16]
            if tag == b"fvar":
                raise ValueError(f"{name}: variable font (fvar table) is not supported; use static TTF")


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "daves-wow-addons/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read()


def main() -> None:
    keep_files = {fname for fname, _, _, _ in FONTS}
    for target in TARGETS:
        os.makedirs(target, exist_ok=True)
        for existing in os.listdir(target):
            if existing.lower().endswith(".ttf") and existing not in keep_files:
                os.remove(os.path.join(target, existing))
                print(f"Removed retired font {existing} from {os.path.relpath(target, REPO_ROOT)}")

    primary = TARGETS[0]
    for fname, url, display, lic in FONTS:
        out_primary = os.path.join(primary, fname)
        if os.path.isfile(out_primary) and os.path.getsize(out_primary) > 4096:
            with open(out_primary, "rb") as f:
                verify_ttf(f.read(), fname)
            print(f"Cached {display} ({fname})")
        else:
            print(f"Downloading {display} ({fname})...")
            data = fetch(url)
            verify_ttf(data, fname)
            with open(out_primary, "wb") as f:
                f.write(data)
            print(f"  OK ({len(data) // 1024} KB, {lic})")
        for other in TARGETS[1:]:
            shutil.copy2(out_primary, os.path.join(other, fname))

    ofl_primary = os.path.join(primary, "OFL.txt")
    if os.path.isfile(ofl_primary) and os.path.getsize(ofl_primary) > 1000:
        with open(ofl_primary, "rb") as f:
            ofl = f.read()
    else:
        print("Downloading SIL OFL 1.1 license text...")
        ofl = fetch(OFL_URL)
    for target in TARGETS:
        with open(os.path.join(target, "OFL.txt"), "wb") as f:
            f.write(ofl)
        notice = (
            "# Bundled Combat & UI Fonts (SIL OFL 1.1 / Apache 2.0)\n\n"
            "All `.ttf` fonts in this folder are static non-serif builds (house rule: never include serif fonts) "
            "sourced from official open-source repositories (`google/fonts`, `googlefonts/dynapuff`, `theleagueof/orbitron`, and `JetBrains/JetBrainsMono`):\n\n"
            + "\n".join(f"- **{display}** (`{fname}`) -- {lic}" for fname, _, display, lic in FONTS)
            + "\n"
        )
        with open(os.path.join(target, "NOTICE-Fonts.md"), "w", encoding="utf-8") as f:
            f.write(notice)
    print(f"Done! {len(FONTS)} open-source non-serif fonts installed into both addons.")


if __name__ == "__main__":
    main()
