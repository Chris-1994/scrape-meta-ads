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
