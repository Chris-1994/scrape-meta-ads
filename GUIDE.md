# Facebook Ads → Video Ideas — Full Setup Guide

Scrape a competitor's Facebook/Meta ads, download the videos, and have Claude
analyze the creative and hand you a pattern report + new video ideas.

This guide goes start to finish. If you run `bootstrap.sh` in an empty folder,
the whole project builds itself and is ready to run.

---

## What you need first (one-time)

`bootstrap.sh` detects your OS and tells you what's missing. By platform:

- **macOS (Apple Silicon or Intel):** `brew install python ffmpeg`
  (no Homebrew? see https://brew.sh ). The script finds Homebrew Python in either
  `/opt/homebrew` (Apple Silicon) or `/usr/local` (Intel) automatically.
- **Linux:** `sudo apt install python3 python3-venv python3-pip ffmpeg`
  (or your distro's package manager).
- **Windows:** run inside **WSL** (Windows Subsystem for Linux). In PowerShell
  (Admin): `wsl --install`, reboot, open Ubuntu, then follow the Linux line above.
  The bootstrap detects Git Bash/MSYS and points you to WSL.

You also need **Python 3.11+** and **an Apify account + API token**
(https://console.apify.com → Settings → API & Integrations). The scraper actor is
pay-per-result (cents per run).

---

## Step 1 — Bootstrap the project

Put `bootstrap.sh` in a new empty folder and run it:

```bash
mkdir my-ad-research && cd my-ad-research
# copy bootstrap.sh into this folder, then:
bash bootstrap.sh
```

This creates the full project: all the code, the Claude skill, a Python
virtual environment in `.venv`, every dependency, and a `.env` template.
It checks for ffmpeg and tells you if it's missing.

## Step 2 — Add your Apify token

Open `.env` and paste your token:

```
APIFY_TOKEN=your_apify_token_here
```

The `.env` file is gitignored — your token never leaves the folder.

## Step 3 — Choose the brands to scrape

Open `pages.csv` and add one row per brand. Get a brand's Ad Library URL from
https://www.facebook.com/ads/library (search the brand, copy the page URL).

```
company_name,page_url,page_id,active
Gymshark,https://www.facebook.com/ads/library/?active_status=active&ad_type=all&country=US&view_all_page_id=129669023798560,129669023798560,TRUE
```

- `active` = `FALSE` skips a row without deleting it.
- `page_id` can be left blank — it's parsed from the URL.

## Step 4 — Scrape the ads (terminal)

```bash
PYTHONPATH=src .venv/bin/python src/index.py
```

This pulls each brand's ads, downloads the videos/images immediately (Facebook
links expire fast), and saves everything under:

```
Videos/<Brand>/<YYYY-MM-DD>/
  <video/image files>
  ads.json            # full ad metadata
```

It never re-downloads an ad it already has (a global `seen_ad_ids.json` log).

## Step 5 — Analyze with Claude (in Claude Code)

**First run only — make the analysis yours.** The skill's "prompt" lives in
`.claude/skills/fb-ad-synthesis/references/analysis-rubric.md` and ships with a
`[placeholder]` block at the top describing your use case. The first time you run
the skill, Claude will notice the placeholders and ask you a few questions (who
you sell to, what platform, what kind of ideas you want) and edit that block with
you. Expect a short back-and-forth — that's how you tune the skill to your niche.
You only do this once; after that every report is weighted toward your use case.

Then, open this folder in Claude Code and say:

> Run the fb-ad-synthesis skill on `Videos/Gymshark/2026-06-10`

Claude will:
1. Extract scene-change keyframes from each video (and transcribe any spoken audio).
2. Build a manifest of copy + performance signals.
3. **Look at the frames** and write the report tuned to your use case.

(Want to retune later? Just ask Claude to update the "Your use case" block in the
rubric, or edit it yourself.)

## Step 6 — Read the result

The report lands in the same folder:

```
Videos/<Brand>/<YYYY-MM-DD>/pattern-report-<YYYY-MM-DD>.md
```

It has two parts: **what's working** (hooks, formats, pacing, messaging, CTAs,
likely top performers) and a **ranked backlog of new video ideas** modeled on
those patterns.

---

## How the pieces fit

```
pages.csv ──> src/index.py (scrape + download) ──> Videos/<Brand>/<date>/
                                                        │
                                   ask Claude ──> fb-ad-synthesis skill
                                                        │
                                   frames + transcripts + copy
                                                        │
                                            pattern-report-<date>.md
```

- **Scraper** (`src/`): reads the CSV, runs the Apify actor, downloads media.
- **Skill** (`.claude/skills/fb-ad-synthesis/`): turns a downloaded folder into
  the report. Stages 1–2 are scripts; Stage 3 is Claude reading the frames.

---

## Troubleshooting

- **"APIFY_TOKEN is not set"** — you skipped Step 2. Put your token in `.env`.
- **ffmpeg not found** — `brew install ffmpeg`, then re-run.
- **pip install fails on `av` / faster-whisper** — your Python is very new/old.
  The pinned versions target Python 3.11–3.14 on Apple Silicon. Recreate the
  venv with `/opt/homebrew/bin/python3` (Step 1) and re-run `bootstrap.sh`.
- **Scraper returns an error item / 0 ads** — the actor needs at least 10 ads
  per page; the default already requests 10. Check the brand's page URL is a
  real Ad Library URL.
- **A few ads download 0 media** — occasionally Facebook serves creative on a
  CDN host that isn't publicly reachable. Copy + metadata still come through;
  re-run later to try to catch downloadable copies.
- **First analysis run is slow** — Claude downloads a small speech-to-text model
  the first time it transcribes. After that it's cached.
