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
