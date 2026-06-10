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
