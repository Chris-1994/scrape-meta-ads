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
