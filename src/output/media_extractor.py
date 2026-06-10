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
