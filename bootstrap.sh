#!/usr/bin/env bash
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
echo "==> Writing project files..."

mkdir -p 'src/config'
cat > 'src/config/config.py' <<'FBADS_FILE_EOF'
# src/config/config.py
# Holds environment values, the Apify actor ID, paths, and run constants.
# No logic here — values only.

import os
from pathlib import Path

from dotenv import load_dotenv

load_dotenv()

# --- Apify ---
APIFY_TOKEN = os.getenv("APIFY_TOKEN")

# Facebook Ad Library Scraper that returns publicly-resolvable media hosts.
# (The official apify/facebook-ads-scraper returned FNA CDN URLs that don't
# resolve outside Apify's network — see project notes. This one returns
# downloadable fbom19 edge hosts.)
APIFY_ACTOR_ID = "XtaWFhbtfxyzqrFmd"  # curious_coder/facebook-ads-library-scraper

# --- Paths ---
PROJECT_ROOT = Path(__file__).resolve().parents[2]
INPUT_CSV_PATH = PROJECT_ROOT / "pages.csv"
VIDEOS_DIR = PROJECT_ROOT / "Videos"
SEEN_IDS_PATH = VIDEOS_DIR / "seen_ad_ids.json"

# --- Run constants ---
# Total ads to fetch per page. This actor requires a minimum of 10.
RESULTS_LIMIT_PER_PAGE = 10

# Static actor input fields (the per-page URL + count are added at runtime).
# Note: keys with dots (scrapePageAds.*) are intentional — that is this actor's
# flat dotted-key input format.
ACTOR_INPUT_DEFAULTS = {
    "scrapeAdDetails": True,
    "scrapePageAds.activeStatus": "active",
    "scrapePageAds.countryCode": "US",
    "scrapePageAds.sortBy": "impressions_desc",
}

# How long to wait between run-status polls, in seconds.
POLL_INTERVAL_SECONDS = 5

# Network timeout for media downloads, in seconds.
DOWNLOAD_TIMEOUT_SECONDS = 60
FBADS_FILE_EOF
echo "    wrote src/config/config.py"

mkdir -p 'src/ingestion'
cat > 'src/ingestion/csv_reader.py' <<'FBADS_FILE_EOF'
# src/ingestion/csv_reader.py
# Read the input CSV of pages to scrape and return clean page rows.

import csv

from utils.url_utils import parse_page_id_from_url


def read_pages_csv(input_csv_path):
    """
    Read the input CSV and return a list of page dicts to scrape.

    Each returned dict has: company_name, page_url, page_id.
    Rows where the 'active' column is FALSE are skipped.
    When 'page_id' is blank it is parsed from the page_url.
    """
    pages_to_scrape = []

    with open(input_csv_path, "r", encoding="utf-8") as csv_file:
        csv_rows = csv.DictReader(csv_file)

        for row in csv_rows:
            if _is_row_inactive(row):
                continue

            company_name = row.get("company_name", "").strip()
            page_url = row.get("page_url", "").strip()

            if page_url == "":
                # No URL means nothing to scrape — skip the row.
                continue

            page_id = row.get("page_id", "").strip()
            if page_id == "":
                page_id = parse_page_id_from_url(page_url)

            page = {
                "company_name": company_name,
                "page_url": page_url,
                "page_id": page_id,
            }
            pages_to_scrape.append(page)

    return pages_to_scrape


def _is_row_inactive(row):
    """
    Return True when the row's 'active' column is explicitly FALSE.
    A blank or missing 'active' column is treated as active.
    """
    active_value = row.get("active")
    if active_value is None:
        return False

    normalized_value = active_value.strip().upper()
    if normalized_value == "FALSE":
        return True

    return False
FBADS_FILE_EOF
echo "    wrote src/ingestion/csv_reader.py"

mkdir -p 'src/ingestion'
cat > 'src/ingestion/apify_client.py' <<'FBADS_FILE_EOF'
# src/ingestion/apify_client.py
# Start the Apify actor for one page and return its dataset items.

from apify_client import ApifyClient

from config.config import (
    APIFY_TOKEN,
    APIFY_ACTOR_ID,
    ACTOR_INPUT_DEFAULTS,
    RESULTS_LIMIT_PER_PAGE,
)


def build_actor_input(page_url, results_limit):
    """
    Build the actor input JSON for a single page URL.
    Starts from the static defaults and adds the per-run fields.
    """
    actor_input = dict(ACTOR_INPUT_DEFAULTS)
    actor_input["count"] = results_limit
    actor_input["urls"] = [{"url": page_url}]
    return actor_input


def fetch_ads_for_page(page_url, results_limit=RESULTS_LIMIT_PER_PAGE):
    """
    Run the actor for one page URL, wait for it to finish, and return the
    list of ad objects from the run's dataset.

    Raises RuntimeError when the token is missing or the run fails.
    """
    if APIFY_TOKEN is None or APIFY_TOKEN == "":
        raise RuntimeError(
            "APIFY_TOKEN is not set. Copy .env.example to .env and add your token."
        )

    apify_client = ApifyClient(APIFY_TOKEN)
    actor_input = build_actor_input(page_url, results_limit)

    # .call() starts the run and blocks until it reaches a terminal status.
    actor_run = apify_client.actor(APIFY_ACTOR_ID).call(run_input=actor_input)

    if actor_run is None:
        raise RuntimeError("Apify actor run did not start.")

    run_status = actor_run.get("status")
    if run_status != "SUCCEEDED":
        raise RuntimeError("Apify actor run finished with status: " + str(run_status))

    dataset_id = actor_run.get("defaultDatasetId")
    if dataset_id is None:
        raise RuntimeError("Apify run returned no dataset id.")

    ad_items = []
    for dataset_item in apify_client.dataset(dataset_id).iterate_items():
        ad_items.append(dataset_item)

    return ad_items
FBADS_FILE_EOF
echo "    wrote src/ingestion/apify_client.py"

mkdir -p 'src/output'
cat > 'src/output/media_extractor.py' <<'FBADS_FILE_EOF'
# src/output/media_extractor.py
# Pull the downloadable media URLs out of one ad's snapshot.
# Returns a list of {url, filename} tasks — no downloading happens here.
# Field names follow the current actor (snake_case), with a fallback to the
# older camelCase spelling so previously-saved data still works.

VIDEO_EXTENSION = ".mp4"
IMAGE_EXTENSION = ".jpg"


def _pick(source, *keys):
    """Return the first present, non-empty value among several possible keys."""
    for key in keys:
        value = source.get(key)
        if value:
            return value
    return None


def extract_media_tasks(ad_object):
    """
    Return a list of download tasks for one ad.
    Each task is a dict: {"url": <media url>, "filename": <safe file name>}.

    Handles three creative shapes from snapshot:
      - videos[]  -> videoHdUrl, falling back to videoSdUrl
      - images[]  -> originalImageUrl
      - cards[]   -> carousel items, each may hold a video or an image
    """
    snapshot = ad_object.get("snapshot")
    if snapshot is None:
        return []

    ad_id = str(_pick(ad_object, "ad_archive_id", "adArchiveID") or "ad")
    media_tasks = []

    _add_video_tasks(snapshot.get("videos"), ad_id, "video", media_tasks)
    _add_image_tasks(snapshot.get("images"), ad_id, "image", media_tasks)
    _add_card_tasks(snapshot.get("cards"), ad_id, media_tasks)

    return media_tasks


def _add_video_tasks(videos, ad_id, label, media_tasks):
    """Add one task per video, preferring the HD url over the SD url."""
    if not videos:
        return

    for video_index, video in enumerate(videos):
        video_url = _pick(video, "video_hd_url", "videoHdUrl", "video_sd_url", "videoSdUrl")
        if not video_url:
            continue

        filename = ad_id + "_" + label + "_" + str(video_index) + VIDEO_EXTENSION
        media_tasks.append({"url": video_url, "filename": filename})


def _add_image_tasks(images, ad_id, label, media_tasks):
    """Add one task per image using the original (full-size) url."""
    if not images:
        return

    for image_index, image in enumerate(images):
        image_url = _pick(image, "original_image_url", "originalImageUrl", "resized_image_url", "resizedImageUrl")
        if not image_url:
            continue

        filename = ad_id + "_" + label + "_" + str(image_index) + IMAGE_EXTENSION
        media_tasks.append({"url": image_url, "filename": filename})


def _add_card_tasks(cards, ad_id, media_tasks):
    """Add tasks for each carousel card, which may be a video or an image."""
    if not cards:
        return

    for card_index, card in enumerate(cards):
        card_label = "card" + str(card_index)

        video_url = _pick(card, "video_hd_url", "videoHdUrl", "video_sd_url", "videoSdUrl")
        if video_url:
            filename = ad_id + "_" + card_label + VIDEO_EXTENSION
            media_tasks.append({"url": video_url, "filename": filename})
            continue

        image_url = _pick(card, "original_image_url", "originalImageUrl", "resized_image_url", "resizedImageUrl")
        if image_url:
            filename = ad_id + "_" + card_label + IMAGE_EXTENSION
            media_tasks.append({"url": image_url, "filename": filename})
FBADS_FILE_EOF
echo "    wrote src/output/media_extractor.py"

mkdir -p 'src/output'
cat > 'src/output/media_downloader.py' <<'FBADS_FILE_EOF'
# src/output/media_downloader.py
# Download media files for one ad into a target folder.
# Facebook CDN URLs expire ~1 hour, so this runs immediately per ad.

import requests

from config.config import DOWNLOAD_TIMEOUT_SECONDS
from output.media_extractor import extract_media_tasks


def download_ad_media(ad_object, target_folder):
    """
    Download every media file for one ad into target_folder.
    Returns the list of filenames that were saved.
    Skips any single file that fails to download, but keeps going.
    """
    target_folder.mkdir(parents=True, exist_ok=True)

    media_tasks = extract_media_tasks(ad_object)
    saved_filenames = []

    for media_task in media_tasks:
        media_url = media_task["url"]
        filename = media_task["filename"]
        destination_path = target_folder / filename

        download_succeeded = _download_one_file(media_url, destination_path)
        if download_succeeded:
            saved_filenames.append(filename)

    return saved_filenames


def _download_one_file(media_url, destination_path):
    """
    Stream one URL to disk. Returns True on success, False on any failure.
    """
    try:
        response = requests.get(
            media_url, stream=True, timeout=DOWNLOAD_TIMEOUT_SECONDS
        )
    except requests.RequestException as request_error:
        print("  ! download error for " + destination_path.name + ": " + str(request_error))
        return False

    if response.status_code != 200:
        print("  ! download failed (" + str(response.status_code) + ") for " + destination_path.name)
        return False

    with open(destination_path, "wb") as media_file:
        for chunk in response.iter_content(chunk_size=8192):
            if chunk:
                media_file.write(chunk)

    return True
FBADS_FILE_EOF
echo "    wrote src/output/media_downloader.py"

mkdir -p 'src/output'
cat > 'src/output/metadata_writer.py' <<'FBADS_FILE_EOF'
# src/output/metadata_writer.py
# Append full ad metadata to a folder's ads.json, one ad at a time.

import json


def append_ad_metadata(ads_json_path, ad_object):
    """
    Append one full ad object to the ads.json list in its run folder.
    Reads the existing list (or starts a new one), appends, and writes back.
    This saves after every ad so a crash never loses earlier work.
    """
    ads_json_path.parent.mkdir(parents=True, exist_ok=True)

    existing_ads = _load_existing_ads(ads_json_path)
    existing_ads.append(ad_object)

    with open(ads_json_path, "w", encoding="utf-8") as ads_file:
        json.dump(existing_ads, ads_file, indent=2, ensure_ascii=False)


def _load_existing_ads(ads_json_path):
    """Return the current list of ads, or an empty list if none exists yet."""
    if not ads_json_path.exists():
        return []

    with open(ads_json_path, "r", encoding="utf-8") as ads_file:
        loaded_ads = json.load(ads_file)

    if not isinstance(loaded_ads, list):
        return []

    return loaded_ads
FBADS_FILE_EOF
echo "    wrote src/output/metadata_writer.py"

mkdir -p 'src/utils'
cat > 'src/utils/url_utils.py' <<'FBADS_FILE_EOF'
# src/utils/url_utils.py
# Pull the Facebook page id out of an Ad Library URL.

from urllib.parse import urlparse, parse_qs


def parse_page_id_from_url(page_url):
    """
    Return the view_all_page_id value from a Facebook Ad Library URL.
    Returns an empty string when the parameter is not present.
    """
    parsed_url = urlparse(page_url)
    query_params = parse_qs(parsed_url.query)

    page_id_values = query_params.get("view_all_page_id")
    if page_id_values is None:
        return ""

    return page_id_values[0]
FBADS_FILE_EOF
echo "    wrote src/utils/url_utils.py"

mkdir -p 'src/utils'
cat > 'src/utils/filename_utils.py' <<'FBADS_FILE_EOF'
# src/utils/filename_utils.py
# Make strings safe to use as file or folder names.

import re


def make_safe_name(raw_name):
    """
    Return a filesystem-safe version of a string.
    Replaces anything that is not a letter, number, dash, underscore, or
    space with an underscore, then trims surrounding whitespace.
    """
    if raw_name is None:
        return "unknown"

    cleaned_name = re.sub(r"[^A-Za-z0-9 _-]", "_", str(raw_name))
    cleaned_name = cleaned_name.strip()

    if cleaned_name == "":
        return "unknown"

    return cleaned_name
FBADS_FILE_EOF
echo "    wrote src/utils/filename_utils.py"

mkdir -p 'src/utils'
cat > 'src/utils/dedup.py' <<'FBADS_FILE_EOF'
# src/utils/dedup.py
# Load and persist the global set of ad ids we have already downloaded.

import json


def load_seen_ad_ids(seen_ids_path):
    """
    Return a set of every adArchiveID recorded in the global log file.
    Returns an empty set when the file does not exist yet.
    """
    if not seen_ids_path.exists():
        return set()

    with open(seen_ids_path, "r", encoding="utf-8") as seen_file:
        stored_ids = json.load(seen_file)

    return set(stored_ids)


def save_seen_ad_ids(seen_ids_path, seen_ad_ids):
    """
    Write the full set of seen ad ids back to the log file as a JSON list.
    """
    seen_ids_path.parent.mkdir(parents=True, exist_ok=True)

    sorted_ids = sorted(seen_ad_ids)
    with open(seen_ids_path, "w", encoding="utf-8") as seen_file:
        json.dump(sorted_ids, seen_file, indent=2)
FBADS_FILE_EOF
echo "    wrote src/utils/dedup.py"

mkdir -p 'src'
cat > 'src/pipeline.py' <<'FBADS_FILE_EOF'
# src/pipeline.py
# Orchestrates a full run: read pages, scrape each, download + save per ad.

from datetime import date

from config.config import VIDEOS_DIR, SEEN_IDS_PATH, INPUT_CSV_PATH
from ingestion.csv_reader import read_pages_csv
from ingestion.apify_client import fetch_ads_for_page
from output.media_downloader import download_ad_media
from output.metadata_writer import append_ad_metadata
from utils.dedup import load_seen_ad_ids, save_seen_ad_ids
from utils.filename_utils import make_safe_name


def run_pipeline(today_iso):
    """
    Run the full scrape-and-save pipeline for every active page in the CSV.
    today_iso is the run date as 'YYYY-MM-DD' (used as the folder name).
    """
    pages_to_scrape = read_pages_csv(INPUT_CSV_PATH)
    seen_ad_ids = load_seen_ad_ids(SEEN_IDS_PATH)

    print("Pages to scrape: " + str(len(pages_to_scrape)))
    print("Already-seen ad ids: " + str(len(seen_ad_ids)))

    for page in pages_to_scrape:
        _process_page(page, today_iso, seen_ad_ids)


def _process_page(page, today_iso, seen_ad_ids):
    """Scrape one page and save every new ad it returns."""
    company_name = page["company_name"]
    print("\n=== " + company_name + " ===")

    ad_items = fetch_ads_for_page(page["page_url"])
    print("Returned ads: " + str(len(ad_items)))

    safe_company = make_safe_name(company_name)
    run_folder = VIDEOS_DIR / safe_company / today_iso
    ads_json_path = run_folder / "ads.json"

    for ad_object in ad_items:
        _process_ad(ad_object, run_folder, ads_json_path, seen_ad_ids)


def _process_ad(ad_object, run_folder, ads_json_path, seen_ad_ids):
    """Download media and save metadata for a single new ad."""
    ad_id = str(ad_object.get("ad_archive_id") or ad_object.get("adArchiveID") or "")

    if ad_id == "":
        print("  - skipping ad with no adArchiveID")
        return

    if ad_id in seen_ad_ids:
        print("  - already seen " + ad_id + ", skipping")
        return

    saved_files = download_ad_media(ad_object, run_folder)
    append_ad_metadata(ads_json_path, ad_object)

    # Persist the seen-log after every ad so reruns never re-download.
    seen_ad_ids.add(ad_id)
    save_seen_ad_ids(SEEN_IDS_PATH, seen_ad_ids)

    print("  + saved " + ad_id + " (" + str(len(saved_files)) + " media files)")
FBADS_FILE_EOF
echo "    wrote src/pipeline.py"

mkdir -p 'src'
cat > 'src/index.py' <<'FBADS_FILE_EOF'
# src/index.py
# Entry point — runs one scrape pipeline for today's date.

from datetime import date

from pipeline import run_pipeline


def main():
    today_iso = date.today().isoformat()
    print("Facebook Ads pipeline run for " + today_iso)
    run_pipeline(today_iso)
    print("\nDone.")


if __name__ == "__main__":
    main()
FBADS_FILE_EOF
echo "    wrote src/index.py"

cat > 'requirements.txt' <<'FBADS_FILE_EOF'
apify-client==1.7.1
requests==2.32.3
python-dotenv==1.0.1
FBADS_FILE_EOF
echo "    wrote requirements.txt"

cat > '.gitignore' <<'FBADS_FILE_EOF'
.env
.env.*
!.env.example
.venv/
__pycache__/
*.py[cod]
Videos/
.vscode/settings.json
.DS_Store
FBADS_FILE_EOF
echo "    wrote .gitignore"

cat > 'README.md' <<'FBADS_FILE_EOF'
# Facebook Ads Scraper Pipeline

Scrapes Facebook Ad Library pages listed in `pages.csv`, downloads each ad's
media, and saves full ad metadata. (Synthesis skill is built separately.)

**New here? See [GUIDE.md](GUIDE.md) for the full start-to-finish walkthrough.**

## Quick start (fresh folder)

Drop `bootstrap.sh` into an empty folder and run it — it writes the whole
project, creates the venv, installs all dependencies, and scaffolds `.env`:

```bash
bash bootstrap.sh
```

(`bootstrap.sh` is generated from the live project by
`python tools/generate_bootstrap.py` — regenerate it after editing source.)

## Setup (manual)

```bash
/opt/homebrew/bin/python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
pip install -r .claude/skills/fb-ad-synthesis/requirements-analysis.txt
cp .env.example .env        # then paste your real APIFY_TOKEN into .env
```

## Run

```bash
PYTHONPATH=src .venv/bin/python src/index.py
```

## Module layout

```
src/
  config/config.py          # token, actor id (curious_coder/facebook-ads-library-scraper), paths, constants
  ingestion/csv_reader.py   # read pages.csv; skip inactive; parse page_id from URL
  ingestion/apify_client.py # run the actor, wait, return dataset items
  output/media_extractor.py # pull video/image/carousel URLs from a snapshot
  output/media_downloader.py# download media immediately (FB CDN URLs expire ~1hr)
  output/metadata_writer.py # append full ad object to ads.json, per ad
  utils/url_utils.py        # parse view_all_page_id from a URL
  utils/dedup.py            # load/save the global seen_ad_ids log
  utils/filename_utils.py   # filesystem-safe names
  pipeline.py               # orchestration
  index.py                  # entry point
```

## Output

```
Videos/
  seen_ad_ids.json          # global dedupe log (all adArchiveIDs, all dates)
  <Company>/<YYYY-MM-DD>/
    <media files>
    ads.json                # full metadata for that run
```

## Notes

- Dedupe is global on `adArchiveID` — a known ad is never re-downloaded.
- `resultsLimit` per page is set in `config.py` (`RESULTS_LIMIT_PER_PAGE`, default 10).
  Keep it small for the first validation run, then raise it.
- `spend` / `reachEstimate` are `null` for commercial brands (FB only exposes
  them for political/EU ads). Rank top performers by `totalActiveTime` +
  `collationCount`.
FBADS_FILE_EOF
echo "    wrote README.md"

cat > 'GUIDE.md' <<'FBADS_FILE_EOF'
# Facebook Ads → Video Ideas — Full Setup Guide

Scrape a competitor's Facebook/Meta ads, download the videos, and have Claude
analyze the creative and hand you a pattern report + new video ideas.

This guide goes start to finish. If you run `bootstrap.sh` in an empty folder,
the whole project builds itself and is ready to run.

---

## What you need first (one-time)

`bootstrap.sh` detects your OS and tells you what's missing. By platform:

- **macOS (Apple Silicon or Intel):** `brew install python ffmpeg`
  (no Homebrew? see https://brew.sh ). The script finds Homebrew Python in either
  `/opt/homebrew` (Apple Silicon) or `/usr/local` (Intel) automatically.
- **Linux:** `sudo apt install python3 python3-venv python3-pip ffmpeg`
  (or your distro's package manager).
- **Windows:** run inside **WSL** (Windows Subsystem for Linux). In PowerShell
  (Admin): `wsl --install`, reboot, open Ubuntu, then follow the Linux line above.
  The bootstrap detects Git Bash/MSYS and points you to WSL.

You also need **Python 3.11+** and **an Apify account + API token**
(https://console.apify.com → Settings → API & Integrations). The scraper actor is
pay-per-result (cents per run).

---

## Step 1 — Bootstrap the project

Put `bootstrap.sh` in a new empty folder and run it:

```bash
mkdir my-ad-research && cd my-ad-research
# copy bootstrap.sh into this folder, then:
bash bootstrap.sh
```

This creates the full project: all the code, the Claude skill, a Python
virtual environment in `.venv`, every dependency, and a `.env` template.
It checks for ffmpeg and tells you if it's missing.

## Step 2 — Add your Apify token

Open `.env` and paste your token:

```
APIFY_TOKEN=your_apify_token_here
```

The `.env` file is gitignored — your token never leaves the folder.

## Step 3 — Choose the brands to scrape

Open `pages.csv` and add one row per brand. Get a brand's Ad Library URL from
https://www.facebook.com/ads/library (search the brand, copy the page URL).

```
company_name,page_url,page_id,active
Gymshark,https://www.facebook.com/ads/library/?active_status=active&ad_type=all&country=US&view_all_page_id=129669023798560,129669023798560,TRUE
```

- `active` = `FALSE` skips a row without deleting it.
- `page_id` can be left blank — it's parsed from the URL.

## Step 4 — Scrape the ads (terminal)

```bash
PYTHONPATH=src .venv/bin/python src/index.py
```

This pulls each brand's ads, downloads the videos/images immediately (Facebook
links expire fast), and saves everything under:

```
Videos/<Brand>/<YYYY-MM-DD>/
  <video/image files>
  ads.json            # full ad metadata
```

It never re-downloads an ad it already has (a global `seen_ad_ids.json` log).

## Step 5 — Analyze with Claude (in Claude Code)

**First run only — make the analysis yours.** The skill's "prompt" lives in
`.claude/skills/fb-ad-synthesis/references/analysis-rubric.md` and ships with a
`[placeholder]` block at the top describing your use case. The first time you run
the skill, Claude will notice the placeholders and ask you a few questions (who
you sell to, what platform, what kind of ideas you want) and edit that block with
you. Expect a short back-and-forth — that's how you tune the skill to your niche.
You only do this once; after that every report is weighted toward your use case.

Then, open this folder in Claude Code and say:

> Run the fb-ad-synthesis skill on `Videos/Gymshark/2026-06-10`

Claude will:
1. Extract scene-change keyframes from each video (and transcribe any spoken audio).
2. Build a manifest of copy + performance signals.
3. **Look at the frames** and write the report tuned to your use case.

(Want to retune later? Just ask Claude to update the "Your use case" block in the
rubric, or edit it yourself.)

## Step 6 — Read the result

The report lands in the same folder:

```
Videos/<Brand>/<YYYY-MM-DD>/pattern-report-<YYYY-MM-DD>.md
```

It has two parts: **what's working** (hooks, formats, pacing, messaging, CTAs,
likely top performers) and a **ranked backlog of new video ideas** modeled on
those patterns.

---

## How the pieces fit

```
pages.csv ──> src/index.py (scrape + download) ──> Videos/<Brand>/<date>/
                                                        │
                                   ask Claude ──> fb-ad-synthesis skill
                                                        │
                                   frames + transcripts + copy
                                                        │
                                            pattern-report-<date>.md
```

- **Scraper** (`src/`): reads the CSV, runs the Apify actor, downloads media.
- **Skill** (`.claude/skills/fb-ad-synthesis/`): turns a downloaded folder into
  the report. Stages 1–2 are scripts; Stage 3 is Claude reading the frames.

---

## Troubleshooting

- **"APIFY_TOKEN is not set"** — you skipped Step 2. Put your token in `.env`.
- **ffmpeg not found** — `brew install ffmpeg`, then re-run.
- **pip install fails on `av` / faster-whisper** — your Python is very new/old.
  The pinned versions target Python 3.11–3.14 on Apple Silicon. Recreate the
  venv with `/opt/homebrew/bin/python3` (Step 1) and re-run `bootstrap.sh`.
- **Scraper returns an error item / 0 ads** — the actor needs at least 10 ads
  per page; the default already requests 10. Check the brand's page URL is a
  real Ad Library URL.
- **A few ads download 0 media** — occasionally Facebook serves creative on a
  CDN host that isn't publicly reachable. Copy + metadata still come through;
  re-run later to try to catch downloadable copies.
- **First analysis run is slow** — Claude downloads a small speech-to-text model
  the first time it transcribes. After that it's cached.
FBADS_FILE_EOF
echo "    wrote GUIDE.md"

mkdir -p '.claude/skills/fb-ad-synthesis'
cat > '.claude/skills/fb-ad-synthesis/SKILL.md' <<'FBADS_FILE_EOF'
---
name: fb-ad-synthesis
description: Use when the user wants to analyze a folder of scraped Facebook/Meta ads, understand what's working in competitor ad creative, or generate new ad-video ideas from scraped ads. Triggers on "analyze these ads", "what's working in <folder>", "ad pattern report", "video ideas from these ads", or pointing at a Videos/<Company>/<date>/ run folder.
---

# fb-ad-synthesis

## Overview

Turns one scraped-ad run folder into a **pattern report + ranked idea backlog**.
It extracts scene-change keyframes and (when there is speech) transcripts from
each ad's video, then Claude reads the frames and writes what's working plus new
video ideas modeled on those patterns.

Input is a folder the scraper pipeline produced:
`Videos/<Company>/<YYYY-MM-DD>/` containing media files + `ads.json`.

## When to use

- "Analyze the scraped Gymshark ads" / "what's working in `Videos/Gymshark/2026-06-09`"
- "Give me video ideas from these ads"
- Any time there is a scraped run folder and the user wants creative insight.

Do NOT use this to scrape ads — that is the pipeline (`src/index.py`). This skill
reads media that is already downloaded locally.

## Workflow

Run the three stages in order. Stages 1–2 are deterministic scripts; Stage 3 is
your analysis. Use the project venv at `.venv` for the scripts.

**Stage 1 — media prep** (keyframes + conditional transcription):
```
.venv/bin/python .claude/skills/fb-ad-synthesis/scripts/prep_media.py <run_folder>
```
Writes `<run_folder>/_analysis/<adId>/` with `*_frame_NN.jpg` and, only for ads
that contain speech, `*_transcript.txt`. Idempotent — safe to re-run.

**Stage 2 — manifest** (usable copy + performance proxy):
```
.venv/bin/python .claude/skills/fb-ad-synthesis/scripts/build_manifest.py <run_folder>
```
Writes `<run_folder>/_analysis/manifest.json`, sorted best-performer first.

**Stage 3 — analysis** (you): Read `references/analysis-rubric.md` FIRST. Its top
"Your use case" block steers the whole report — **on the first run it still has
`[placeholders]`; if so, stop and fill it in with the user (a short back-and-forth)
before analyzing.** Then read `_analysis/manifest.json`, open each ad's frames and
transcript, and write the report per the rubric, weighted toward that use case.
Save the result as `<run_folder>/pattern-report-<YYYY-MM-DD>.md`.

## First-run setup

If the analysis deps are missing, install them once into the venv:
```
.venv/bin/pip install -r .claude/skills/fb-ad-synthesis/requirements-analysis.txt
```
ffmpeg must be on the host (`which ffmpeg`). faster-whisper downloads a small
model to `~/.cache` on the first run.

## Key facts the scripts already handle

- **Copy:** real ad copy lives in `snapshot.cards[].body`; the top-level
  `snapshot.body.text` is often a DCO template token (`{{product.brand}}`). The
  manifest already picks the real copy and discards `{{...}}`.
- **Performance:** spend/reach are null for commercial brands. Ranking uses
  longevity in days (from `startDate`/`endDate`) + `collationCount`. Never claim
  spend you do not have — call them "likely top performers".
- **No re-scraping:** the scripts read local media; Facebook CDN URLs have
  already expired by analysis time.

## Common mistakes

- Skipping the frames and judging from copy alone — pacing and hooks only show in
  the frames. Always open them.
- Treating song lyrics in a transcript as a sales voiceover — judge which it is.
- Reporting fewer ideas than the evidence supports, or overclaiming from a tiny
  sample — frame a small folder's backlog as hypotheses to test.
FBADS_FILE_EOF
echo "    wrote .claude/skills/fb-ad-synthesis/SKILL.md"

mkdir -p '.claude/skills/fb-ad-synthesis/references'
cat > '.claude/skills/fb-ad-synthesis/references/analysis-rubric.md' <<'FBADS_FILE_EOF'
# Analysis Rubric — fb-ad-synthesis Stage 3

This defines exactly what to look for per ad and the shape of the final report.
Read `_analysis/manifest.json` first, then for each ad open its frames (in order)
and transcript before judging it.

## Your use case — CUSTOMIZE THIS FIRST (edit once, then keep)

This block steers the entire analysis. It ships with `[placeholders]` on
purpose: the person setting this up fills it in for their own situation, with
Claude's help, before the first real run.

- **Who I am / what I sell:** [e.g. a DTC men's skincare brand]
- **Who I make videos for + platform:** [e.g. short-form TikTok/Reels, women 18–34]
- **What I want from each run:** [e.g. phone-shootable hook ideas I can film this week]
- **Angles to lean into / avoid:** [e.g. routine + visible results; avoid discount-led]
- **My constraints:** [e.g. solo creator, talking-head only, no studio]

> **Claude — first-run check:** if any `[placeholder]` above is still unfilled
> when this skill runs, STOP before analyzing. Ask the user the questions needed
> to fill this in, edit this block with their answers, and confirm it reads right.
> This is meant to be a short back-and-forth so the skill fits their use case.
> Once it's filled in, weight every observation, top-performer call, and idea in
> the report toward this use case — the report should read as if written for this
> exact person, not as a generic ad teardown.

## Per-ad read

Go ad by ad in `manifest.json` (already sorted best-performer first). For each:

1. **Open every frame** in `frames` in numeric order. Frames are scene-change
   keyframes, so the sequence shows the ad's actual pacing: frame_00 is the hook,
   the rest are cuts/scenes through to the end card.
2. **Read on-screen text directly from the frames.** Do not assume — read what is
   actually rendered. This is the real creative copy for visual ads.
3. **Read the transcript** if present. Judge whether it is a voiceover (a person
   selling) or song lyrics / background vocals (treat lyrics as mood, not message).
   An ad with no transcript is on-screen-text + music — note that as a format.
4. **Read the metadata copy** (`copy`, `title`, `caption`, `ctaText`).

Then characterize the ad on these axes:

| Axis | What to capture |
|---|---|
| Hook | What the first 1–2 frames do to stop the scroll (face, motion, text, product) |
| Pacing | Fast-cut vs slow; how many distinct scenes; where the product first appears |
| On-screen text | The actual words shown, and their role (hook line, feature, CTA) |
| Format | UGC / studio / lifestyle / product-on-white / text-over-music / talking-head |
| Messaging angle | The core promise (status, transformation, convenience, price, identity) |
| CTA | The button + how hard the close is |

## Performance signal

Rank by `perf_score` (= `longevity_days`) with `collationCount` as a tiebreaker.
The reasoning: spend/reach are hidden for commercial brands, so an ad that has
run longer and spawned more variants is the brand's revealed bet. Call these
"likely top performers" — never state spend you do not have.

## Output file

Write `pattern-report-<YYYY-MM-DD>.md` into the run folder (not `_analysis/`),
using today's date. Two sections:

### Section 1 — Pattern Report

- **Likely top performers** — the 2–3 highest `perf_score` ads, each one line:
  what it is + why it is probably working.
- **Hooks that repeat** — hook patterns seen across the folder.
- **Formats** — which creative formats dominate.
- **Pacing** — common pacing/structure (e.g. hook → 3 fast cuts → end card).
- **Messaging angles** — the recurring promises.
- **CTAs** — the buttons and closing style used.

Ground every claim in specific ads (cite the adId).

### Section 2 — Ranked Idea Backlog

A ranked list of new video idea seeds. Each seed:

- **Based on:** the working pattern it draws from (cite the ad/pattern)
- **New angle:** how this idea is different, not a copy
- **Hook:** a concrete opening shot or line
- **Format & pacing:** how to shoot it
- **Why it could win:** one line of reasoning

Rank seeds by how strongly the evidence in this folder supports them. Be honest
when the sample is small — with only a few ads, frame the backlog as hypotheses
to test, not certainties.
FBADS_FILE_EOF
echo "    wrote .claude/skills/fb-ad-synthesis/references/analysis-rubric.md"

mkdir -p '.claude/skills/fb-ad-synthesis'
cat > '.claude/skills/fb-ad-synthesis/requirements-analysis.txt' <<'FBADS_FILE_EOF'
# Stage 1 (media prep) dependencies — install into the project .venv.
# ffmpeg is a host binary (already installed), not a pip package.
# These versions verified working on Python 3.14 (Apple Silicon).
scenedetect==0.7
opencv-python>=4.10
faster-whisper==1.2.1
FBADS_FILE_EOF
echo "    wrote .claude/skills/fb-ad-synthesis/requirements-analysis.txt"

mkdir -p '.claude/skills/fb-ad-synthesis/scripts'
cat > '.claude/skills/fb-ad-synthesis/scripts/prep_media.py' <<'FBADS_FILE_EOF'
#!/usr/bin/env python3
# Stage 1 of fb-ad-synthesis: media prep.
# For every video in a scraped run folder, extract scene-change keyframes and
# (only when there is real speech) a transcript, into <folder>/_analysis/<adId>/.
# Runs natively in the project .venv — no Docker. Uses the host ffmpeg binary.

import sys
import glob
import shutil
import subprocess
from pathlib import Path

from scenedetect import detect, open_video, ContentDetector

# --- config ---
MAX_FRAMES_PER_VIDEO = 8        # cap; first frame (the hook) is always kept
SCENE_THRESHOLD = 27.0          # ContentDetector sensitivity (lower = more cuts)
MIN_SCENES_BEFORE_FALLBACK = 3  # below this, use evenly-spaced sampling
WHISPER_MODEL_SIZE = "base"     # faster-whisper model (downloaded once to cache)

# Loaded lazily on first transcription so import stays cheap.
_whisper_model = None


def main(run_folder):
    folder = Path(run_folder)
    analysis_dir = folder / "_analysis"
    analysis_dir.mkdir(exist_ok=True)

    media_by_ad = group_media_by_ad(folder)
    print("Ads with media: " + str(len(media_by_ad)))

    for ad_id, media_files in media_by_ad.items():
        ad_out_dir = analysis_dir / ad_id
        ad_out_dir.mkdir(exist_ok=True)
        _prep_one_ad(ad_id, media_files, ad_out_dir)


def group_media_by_ad(folder):
    """Map adId -> list of its media file paths. adId is the filename prefix."""
    media_by_ad = {}

    for media_path in sorted(folder.glob("*")):
        if media_path.is_dir():
            continue
        if media_path.suffix.lower() not in (".mp4", ".jpg", ".jpeg", ".png"):
            continue

        ad_id = media_path.stem.split("_")[0]
        media_by_ad.setdefault(ad_id, []).append(media_path)

    return media_by_ad


def _prep_one_ad(ad_id, media_files, ad_out_dir):
    """Extract frames from each video and copy images for one ad."""
    if _already_prepped(ad_out_dir):
        print("  - " + ad_id + " already prepped, skipping")
        return

    for media_path in media_files:
        source_label = media_path.stem  # e.g. 1501..._card0

        if media_path.suffix.lower() == ".mp4":
            extract_keyframes(media_path, ad_out_dir, source_label)
            transcribe_if_speech(media_path, ad_out_dir / (source_label + "_transcript.txt"))
        else:
            shutil.copy(media_path, ad_out_dir / media_path.name)

    print("  + " + ad_id + " prepped")


def _already_prepped(ad_out_dir):
    """True when this ad's output folder already holds extracted frames."""
    existing_frames = list(ad_out_dir.glob("*_frame_*.jpg"))
    existing_images = list(ad_out_dir.glob("*.jpg"))
    return len(existing_frames) > 0 or len(existing_images) > 0


def extract_keyframes(video_path, ad_out_dir, source_label):
    """Save scene-change keyframes from one video as JPGs in ad_out_dir."""
    timestamps = _scene_change_timestamps(video_path)

    for frame_index, timestamp_seconds in enumerate(timestamps):
        frame_name = source_label + "_frame_" + str(frame_index).zfill(2) + ".jpg"
        output_path = ad_out_dir / frame_name
        _ffmpeg_grab_frame(video_path, timestamp_seconds, output_path)


def _scene_change_timestamps(video_path):
    """
    Return a capped list of timestamps (seconds) to grab frames at.
    Uses scene detection; falls back to evenly-spaced sampling when the video
    has too few detected cuts. The first frame (0.0) is always included.
    """
    scene_list = detect(str(video_path), ContentDetector(threshold=SCENE_THRESHOLD))
    timestamps = [scene_start.seconds for scene_start, scene_end in scene_list]

    if len(timestamps) < MIN_SCENES_BEFORE_FALLBACK:
        timestamps = _evenly_spaced_timestamps(video_path)

    if 0.0 not in timestamps:
        timestamps = [0.0] + timestamps

    timestamps = sorted(set(timestamps))
    return _cap_timestamps(timestamps, MAX_FRAMES_PER_VIDEO)


def _evenly_spaced_timestamps(video_path):
    """Return MAX_FRAMES_PER_VIDEO timestamps spread across the video length."""
    video = open_video(str(video_path))
    duration_seconds = video.duration.seconds

    if duration_seconds <= 0:
        return [0.0]

    step = duration_seconds / MAX_FRAMES_PER_VIDEO
    return [round(step * i, 2) for i in range(MAX_FRAMES_PER_VIDEO)]


def _cap_timestamps(timestamps, max_count):
    """Down-sample a list of timestamps to at most max_count, evenly."""
    if len(timestamps) <= max_count:
        return timestamps

    step = len(timestamps) / max_count
    return [timestamps[int(step * i)] for i in range(max_count)]


def _ffmpeg_grab_frame(video_path, timestamp_seconds, output_path):
    """Use the host ffmpeg to save a single frame at a timestamp as a JPG."""
    command = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-ss", str(timestamp_seconds),
        "-i", str(video_path),
        "-frames:v", "1", "-q:v", "2",
        str(output_path),
    ]
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        print("    ! ffmpeg failed at " + str(timestamp_seconds) + "s: " + result.stderr.strip())


def transcribe_if_speech(video_path, transcript_path):
    """
    Transcribe a video's audio only when it contains real speech.
    faster-whisper's VAD filter yields no segments for music-only ads, so
    nothing is written in that case.
    """
    global _whisper_model

    if _whisper_model is None:
        from faster_whisper import WhisperModel
        _whisper_model = WhisperModel(WHISPER_MODEL_SIZE, device="cpu", compute_type="int8")

    segments, info = _whisper_model.transcribe(str(video_path), vad_filter=True)
    spoken_text = " ".join(segment.text.strip() for segment in segments).strip()

    if spoken_text == "":
        return

    with open(transcript_path, "w", encoding="utf-8") as transcript_file:
        transcript_file.write(spoken_text)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Usage: python prep_media.py <run_folder>")
        sys.exit(1)
    main(sys.argv[1])
FBADS_FILE_EOF
echo "    wrote .claude/skills/fb-ad-synthesis/scripts/prep_media.py"

mkdir -p '.claude/skills/fb-ad-synthesis/scripts'
cat > '.claude/skills/fb-ad-synthesis/scripts/build_manifest.py' <<'FBADS_FILE_EOF'
#!/usr/bin/env python3
# Stage 2 of fb-ad-synthesis: build the analysis manifest.
# Reads <folder>/ads.json + the prepped frames, writes <folder>/_analysis/manifest.json.
# Pulls usable copy (handling DCO template tokens) and a performance proxy per ad.

import sys
import json
import time
from pathlib import Path

SECONDS_PER_DAY = 86400


def _pick(source, *keys):
    """First present, non-empty value among possible keys (snake_case or camelCase)."""
    for key in keys:
        value = source.get(key)
        if value not in (None, ""):
            return value
    return None


def main(run_folder):
    folder = Path(run_folder)
    analysis_dir = folder / "_analysis"
    ads = _load_ads(folder / "ads.json")

    now_seconds = time.time()
    manifest = []

    for ad in ads:
        manifest.append(_build_ad_entry(ad, analysis_dir, now_seconds))

    manifest.sort(key=lambda entry: entry["perf_score"], reverse=True)

    manifest_path = analysis_dir / "manifest.json"
    with open(manifest_path, "w", encoding="utf-8") as manifest_file:
        json.dump(manifest, manifest_file, indent=2, ensure_ascii=False)

    print("Wrote manifest for " + str(len(manifest)) + " ads -> " + str(manifest_path))


def _load_ads(ads_json_path):
    with open(ads_json_path, "r", encoding="utf-8") as ads_file:
        return json.load(ads_file)


def _build_ad_entry(ad, analysis_dir, now_seconds):
    """Build one manifest record for an ad."""
    ad_id = str(_pick(ad, "ad_archive_id", "adArchiveID") or "")
    snapshot = ad.get("snapshot") or {}

    longevity_days = _compute_longevity_days(ad, now_seconds)
    collation_count = _pick(ad, "collation_count", "collationCount") or 0

    ad_out_dir = analysis_dir / ad_id
    frame_paths = sorted(str(p) for p in ad_out_dir.glob("*_frame_*.jpg"))
    image_paths = sorted(str(p) for p in ad_out_dir.glob("*.jpg") if "_frame_" not in p.name)
    transcript_paths = sorted(str(p) for p in ad_out_dir.glob("*_transcript.txt"))

    return {
        "adId": ad_id,
        "pageName": _pick(ad, "page_name", "pageName"),
        "displayFormat": _pick(snapshot, "display_format", "displayFormat"),
        "publisherPlatform": _pick(ad, "publisher_platform", "publisherPlatform"),
        "copy": _usable_copy(snapshot),
        "title": _real_or_none(_text_of(snapshot.get("title"))) or _real_or_none(_text_of(_first_card_value(snapshot, "title"))),
        "caption": snapshot.get("caption"),
        "ctaText": _first_card_value(snapshot, "cta_text", "ctaText") or _pick(snapshot, "cta_text", "ctaText"),
        "ctaType": _first_card_value(snapshot, "cta_type", "ctaType") or _pick(snapshot, "cta_type", "ctaType"),
        "isActive": _pick(ad, "is_active", "isActive"),
        "longevity_days": longevity_days,
        "collationCount": collation_count,
        "perf_score": longevity_days,
        "frames": frame_paths,
        "images": image_paths,
        "transcripts": transcript_paths,
    }


def _real_or_none(text):
    """Return the text only if it is real copy (not a DCO template token)."""
    if _is_real_copy(text):
        return text
    return None


def _compute_longevity_days(ad, now_seconds):
    """
    Longevity in days from the unix date fields.
    Active ads run start -> now; ended ads run start -> end.
    Returns 0.0 when the dates are missing.
    """
    start_seconds = _pick(ad, "start_date", "startDate")
    end_seconds = _pick(ad, "end_date", "endDate")
    is_active = _pick(ad, "is_active", "isActive")

    if not start_seconds:
        return 0.0

    if is_active and not end_seconds:
        span_seconds = now_seconds - start_seconds
    elif end_seconds:
        span_seconds = end_seconds - start_seconds
    else:
        return 0.0

    if span_seconds < 0:
        return 0.0

    return round(span_seconds / SECONDS_PER_DAY, 1)


def _usable_copy(snapshot):
    """
    Return the first real (non-template) ad copy.
    Prefers card-level body, then the top-level snapshot body. DCO ads put a
    '{{...}}' token in the top-level field, so those are discarded.
    """
    for card in (snapshot.get("cards") or []):
        card_text = _text_of(card.get("body"))
        if _is_real_copy(card_text):
            return card_text

    snapshot_text = _text_of(snapshot.get("body"))
    if _is_real_copy(snapshot_text):
        return snapshot_text

    return ""


def _text_of(body_value):
    """A body field may be a plain string or a dict with a 'text' key."""
    if isinstance(body_value, str):
        return body_value.strip()
    if isinstance(body_value, dict):
        return str(body_value.get("text") or "").strip()
    return ""


def _is_real_copy(text):
    """True when text is present and is not a DCO template token."""
    if text == "":
        return False
    if "{{" in text and "}}" in text:
        return False
    return True


def _first_card_value(snapshot, *keys):
    """Return the first non-empty value of any key across the snapshot's cards."""
    for card in (snapshot.get("cards") or []):
        value = _pick(card, *keys)
        if value:
            return value
    return None


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Usage: python build_manifest.py <run_folder>")
        sys.exit(1)
    main(sys.argv[1])
FBADS_FILE_EOF
echo "    wrote .claude/skills/fb-ad-synthesis/scripts/build_manifest.py"

cat > '.env.example' <<'FBADS_FILE_EOF'
# Copy this file to .env and paste your real token. .env is gitignored.
APIFY_TOKEN=your_apify_token_here
FBADS_FILE_EOF
echo "    wrote .env.example"

cat > 'pages.csv' <<'FBADS_FILE_EOF'
company_name,page_url,page_id,active
Gymshark,https://www.facebook.com/ads/library/?active_status=active&ad_type=all&country=US&view_all_page_id=129669023798560,129669023798560,TRUE
FBADS_FILE_EOF
echo "    wrote pages.csv"

mkdir -p '.vscode'
cat > '.vscode/settings.json' <<'FBADS_FILE_EOF'
{
  "python.defaultInterpreterPath": "__PROJECT_DIR__/.venv/bin/python",
  "code-runner.executorMap": {
    "python": "PYTHONPATH=__PROJECT_DIR__/src __PROJECT_DIR__/.venv/bin/python -u"
  },
  "terminal.integrated.env.osx": {
    "PYTHONPATH": "${workspaceFolder}/src"
  }
}
FBADS_FILE_EOF
echo "    wrote .vscode/settings.json"

"$PY" - "$PWD" <<'PYEOF'
import sys, pathlib
settings = pathlib.Path('.vscode/settings.json')
settings.write_text(settings.read_text().replace('__PROJECT_DIR__', sys.argv[1]))
PYEOF
echo "    set .vscode paths to $PWD"

# --- .env (do not clobber an existing one) ---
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
