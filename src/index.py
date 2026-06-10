# src/index.py
# Entry point — runs one scrape pipeline for today's date.

from datetime import date

from pipeline import run_pipeline


def main():
    today_iso = date.today().isoformat()
    print("Facebook Ads pipeline run for " + today_iso)
    run_pipeline(today_iso)
    print("\nDone.")


if __name__ == "__main__":
    main()
