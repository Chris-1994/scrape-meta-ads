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
