# src/ingestion/apify_client.py
# Start the Apify actor for one page and return its dataset items.

from apify_client import ApifyClient

from config.config import (
    APIFY_TOKEN,
    APIFY_ACTOR_ID,
    ACTOR_INPUT_DEFAULTS,
    RESULTS_LIMIT_PER_PAGE,
)


def build_actor_input(page_url, results_limit):
    """
    Build the actor input JSON for a single page URL.
    Starts from the static defaults and adds the per-run fields.
    """
    actor_input = dict(ACTOR_INPUT_DEFAULTS)
    actor_input["count"] = results_limit
    actor_input["urls"] = [{"url": page_url}]
    return actor_input


def fetch_ads_for_page(page_url, results_limit=RESULTS_LIMIT_PER_PAGE):
    """
    Run the actor for one page URL, wait for it to finish, and return the
    list of ad objects from the run's dataset.

    Raises RuntimeError when the token is missing or the run fails.
    """
    if APIFY_TOKEN is None or APIFY_TOKEN == "":
        raise RuntimeError(
            "APIFY_TOKEN is not set. Copy .env.example to .env and add your token."
        )

    apify_client = ApifyClient(APIFY_TOKEN)
    actor_input = build_actor_input(page_url, results_limit)

    # .call() starts the run and blocks until it reaches a terminal status.
    actor_run = apify_client.actor(APIFY_ACTOR_ID).call(run_input=actor_input)

    if actor_run is None:
        raise RuntimeError("Apify actor run did not start.")

    run_status = actor_run.get("status")
    if run_status != "SUCCEEDED":
        raise RuntimeError("Apify actor run finished with status: " + str(run_status))

    dataset_id = actor_run.get("defaultDatasetId")
    if dataset_id is None:
        raise RuntimeError("Apify run returned no dataset id.")

    ad_items = []
    for dataset_item in apify_client.dataset(dataset_id).iterate_items():
        ad_items.append(dataset_item)

    return ad_items
