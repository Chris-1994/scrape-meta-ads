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
