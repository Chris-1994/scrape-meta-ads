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
