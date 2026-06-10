# Facebook Ads Scraper Pipeline

Scrapes Facebook Ad Library pages listed in `pages.csv`, downloads each ad's
media, and saves full ad metadata. (Synthesis skill is built separately.)

**New here? See [GUIDE.md](GUIDE.md) for the full start-to-finish walkthrough.**

## Quick start (fresh folder)

Drop `bootstrap.sh` into an empty folder and run it — it writes the whole
project, creates the venv, installs all dependencies, and scaffolds `.env`:

```bash
bash bootstrap.sh
```

(`bootstrap.sh` is generated from the live project by
`python tools/generate_bootstrap.py` — regenerate it after editing source.)

## Setup (manual)

```bash
/opt/homebrew/bin/python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
pip install -r .claude/skills/fb-ad-synthesis/requirements-analysis.txt
cp .env.example .env        # then paste your real APIFY_TOKEN into .env
```

## Run

```bash
PYTHONPATH=src .venv/bin/python src/index.py
```

## Module layout

```
src/
  config/config.py          # token, actor id (curious_coder/facebook-ads-library-scraper), paths, constants
  ingestion/csv_reader.py   # read pages.csv; skip inactive; parse page_id from URL
  ingestion/apify_client.py # run the actor, wait, return dataset items
  output/media_extractor.py # pull video/image/carousel URLs from a snapshot
  output/media_downloader.py# download media immediately (FB CDN URLs expire ~1hr)
  output/metadata_writer.py # append full ad object to ads.json, per ad
  utils/url_utils.py        # parse view_all_page_id from a URL
  utils/dedup.py            # load/save the global seen_ad_ids log
  utils/filename_utils.py   # filesystem-safe names
  pipeline.py               # orchestration
  index.py                  # entry point
```

## Output

```
Videos/
  seen_ad_ids.json          # global dedupe log (all adArchiveIDs, all dates)
  <Company>/<YYYY-MM-DD>/
    <media files>
    ads.json                # full metadata for that run
```

## Notes

- Dedupe is global on `adArchiveID` — a known ad is never re-downloaded.
- `resultsLimit` per page is set in `config.py` (`RESULTS_LIMIT_PER_PAGE`, default 10).
  Keep it small for the first validation run, then raise it.
- `spend` / `reachEstimate` are `null` for commercial brands (FB only exposes
  them for political/EU ads). Rank top performers by `totalActiveTime` +
  `collationCount`.
