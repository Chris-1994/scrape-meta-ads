#!/usr/bin/env python3
# Build a self-contained bootstrap.sh from the live project files.
# Run:  python tools/generate_bootstrap.py
# The emitted bootstrap.sh, run in an empty folder, recreates the whole project,
# sets up the venv, installs deps, checks ffmpeg, and scaffolds .env.

import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DELIM = "FBADS_FILE_EOF"

# Files copied verbatim from the live project into the new folder.
EMBED = [
    "src/config/config.py",
    "src/ingestion/csv_reader.py",
    "src/ingestion/apify_client.py",
    "src/output/media_extractor.py",
    "src/output/media_downloader.py",
    "src/output/metadata_writer.py",
    "src/utils/url_utils.py",
    "src/utils/filename_utils.py",
    "src/utils/dedup.py",
    "src/pipeline.py",
    "src/index.py",
    "requirements.txt",
    ".gitignore",
    "README.md",
    "GUIDE.md",
    ".claude/skills/fb-ad-synthesis/SKILL.md",
    ".claude/skills/fb-ad-synthesis/references/analysis-rubric.md",
    ".claude/skills/fb-ad-synthesis/requirements-analysis.txt",
    ".claude/skills/fb-ad-synthesis/scripts/prep_media.py",
    ".claude/skills/fb-ad-synthesis/scripts/build_manifest.py",
]

# Files generated fresh (not copied from disk) so secrets/local data never leak.
ENV_EXAMPLE = (
    "# Copy this file to .env and paste your real token. .env is gitignored.\n"
    "APIFY_TOKEN=your_apify_token_here\n"
)

PAGES_CSV = (
    "company_name,page_url,page_id,active\n"
    "Gymshark,https://www.facebook.com/ads/library/"
    "?active_status=active&ad_type=all&country=US&view_all_page_id=129669023798560,"
    "129669023798560,TRUE\n"
)

# __PROJECT_DIR__ is replaced with the new folder's path at bootstrap time.
VSCODE_SETTINGS = (
    "{\n"
    '  "python.defaultInterpreterPath": "__PROJECT_DIR__/.venv/bin/python",\n'
    '  "code-runner.executorMap": {\n'
    '    "python": "PYTHONPATH=__PROJECT_DIR__/src __PROJECT_DIR__/.venv/bin/python -u"\n'
    "  },\n"
    '  "terminal.integrated.env.osx": {\n'
    '    "PYTHONPATH": "${workspaceFolder}/src"\n'
    "  }\n"
    "}\n"
)


def file_block(relative_path, content):
    """Emit shell that writes one file via a quoted heredoc (no interpolation)."""
    if DELIM in content:
        raise ValueError("Delimiter clash in " + relative_path)

    block = ""
    directory = os.path.dirname(relative_path)
    if directory:
        block += "mkdir -p '" + directory + "'\n"

    block += "cat > '" + relative_path + "' <<'" + DELIM + "'\n"
    block += content
    if not content.endswith("\n"):
        block += "\n"
    block += DELIM + "\n"
    block += 'echo "    wrote ' + relative_path + '"\n\n'
    return block


def build_script():
    parts = []
    parts.append(HEADER)

    parts.append('echo "==> Writing project files..."\n\n')
    for relative_path in EMBED:
        content = (ROOT / relative_path).read_text(encoding="utf-8")
        parts.append(file_block(relative_path, content))

    # Generated files
    parts.append(file_block(".env.example", ENV_EXAMPLE))
    parts.append(file_block("pages.csv", PAGES_CSV))
    parts.append(file_block(".vscode/settings.json", VSCODE_SETTINGS))
    parts.append(VSCODE_PATH_FIX)

    parts.append(FOOTER)
    return "".join(parts)


HEADER = r"""#!/usr/bin/env bash
# Self-contained installer for the Facebook Ads -> Video Ideas project.
# Run this in an EMPTY folder. It writes all the code, makes a Python venv,
# installs dependencies, checks ffmpeg, and scaffolds your .env.
set -euo pipefail

echo "=================================================="
echo " Facebook Ads -> Video Ideas : project bootstrap"
echo "=================================================="

# --- detect operating system, then pick a Python + an ffmpeg install hint ---
OS="$(uname -s 2>/dev/null || echo unknown)"
case "$OS" in
  Darwin)
    OS_LABEL="macOS"
    if [ -x /opt/homebrew/bin/python3 ]; then
      PY=/opt/homebrew/bin/python3            # Apple Silicon Homebrew
    elif [ -x /usr/local/bin/python3 ]; then
      PY=/usr/local/bin/python3               # Intel Homebrew (older Macs)
    elif command -v python3 >/dev/null 2>&1; then
      PY="$(command -v python3)"
    else
      echo "ERROR: python3 not found. Install it with: brew install python"
      echo "(No Homebrew? See https://brew.sh )"
      exit 1
    fi
    FFMPEG_HINT="brew install ffmpeg"
    ;;
  Linux)
    OS_LABEL="Linux"
    if command -v python3 >/dev/null 2>&1; then
      PY="$(command -v python3)"
    else
      echo "ERROR: python3 not found. Install it, e.g.:"
      echo "    sudo apt install python3 python3-venv python3-pip"
      exit 1
    fi
    FFMPEG_HINT="sudo apt install ffmpeg   (or your distro's package manager)"
    ;;
  MINGW*|MSYS*|CYGWIN*)
    OS_LABEL="Windows ($OS)"
    echo ""
    echo "Detected Windows. This installer needs a Unix-like environment."
    echo "Recommended: run it inside WSL (Windows Subsystem for Linux):"
    echo "    1) In PowerShell (Admin):  wsl --install   then reboot"
    echo "    2) Open 'Ubuntu', then:    sudo apt update && sudo apt install python3 python3-venv ffmpeg"
    echo "    3) Copy this folder into WSL and re-run:  bash bootstrap.sh"
    echo ""
    if command -v python3 >/dev/null 2>&1; then
      PY="$(command -v python3)"
      echo "Attempting to continue with the python3 found on PATH..."
    else
      echo "python3 not found in this shell — set up WSL as above, then re-run. Stopping."
      exit 1
    fi
    FFMPEG_HINT="install ffmpeg in your WSL/Linux environment (sudo apt install ffmpeg)"
    ;;
  *)
    OS_LABEL="unknown ($OS)"
    echo "Unrecognized OS '$OS' — proceeding best-effort with python3 on PATH."
    if command -v python3 >/dev/null 2>&1; then
      PY="$(command -v python3)"
    else
      echo "python3 not found — install Python 3.11+ then re-run. Stopping."
      exit 1
    fi
    FFMPEG_HINT="install ffmpeg for your platform"
    ;;
esac
echo "    OS: $OS_LABEL"
echo "    Python: $PY ($($PY --version 2>&1))"
echo ""
"""

# After writing the static settings.json, swap the placeholder for this folder.
# Done via Python (not `sed -i`) so it works the same on macOS, Linux, and WSL.
VSCODE_PATH_FIX = (
    '"$PY" - "$PWD" <<\'PYEOF\'\n'
    "import sys, pathlib\n"
    "settings = pathlib.Path('.vscode/settings.json')\n"
    "settings.write_text(settings.read_text().replace('__PROJECT_DIR__', sys.argv[1]))\n"
    "PYEOF\n"
    'echo "    set .vscode paths to $PWD"\n\n'
)

FOOTER = r"""# --- .env (do not clobber an existing one) ---
if [ ! -f .env ]; then
  cp .env.example .env
  echo "    created .env (add your Apify token to it)"
else
  echo "    .env already exists — leaving it as is"
fi
echo ""

# --- virtual environment + dependencies ---
echo "==> Creating virtual environment (.venv)..."
"$PY" -m venv .venv
.venv/bin/pip install --quiet --upgrade pip

echo "==> Installing scraper dependencies..."
.venv/bin/pip install --quiet -r requirements.txt

echo "==> Installing video-analysis dependencies (can take a few minutes)..."
.venv/bin/pip install --quiet -r .claude/skills/fb-ad-synthesis/requirements-analysis.txt
echo ""

# --- ffmpeg check (needed for frame extraction) ---
if command -v ffmpeg >/dev/null 2>&1; then
  echo "    ffmpeg: found ($(ffmpeg -version 2>/dev/null | grep -m1 -o 'version [^ ]*'))"
else
  echo "    WARNING: ffmpeg not found. Install with: $FFMPEG_HINT"
fi
echo ""

echo "=================================================="
echo " Done. Next steps:"
echo "   1) Add your Apify token to    .env"
echo "   2) Edit the brands in         pages.csv"
echo "   3) Scrape:  PYTHONPATH=src .venv/bin/python src/index.py"
echo "   4) In Claude Code: 'run the fb-ad-synthesis skill on Videos/<Brand>/<date>'"
echo " Full walkthrough: GUIDE.md"
echo "=================================================="
"""


def main():
    script = build_script()
    output_path = ROOT / "bootstrap.sh"
    output_path.write_text(script, encoding="utf-8")
    os.chmod(output_path, 0o755)
    print("Wrote " + str(output_path) + " (" + str(len(script)) + " bytes)")
    print("Embedded files: " + str(len(EMBED) + 3))


if __name__ == "__main__":
    main()
