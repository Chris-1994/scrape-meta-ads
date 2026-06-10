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
