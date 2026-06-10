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
