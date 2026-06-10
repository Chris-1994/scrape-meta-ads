# src/utils/url_utils.py
# Pull the Facebook page id out of an Ad Library URL.

from urllib.parse import urlparse, parse_qs


def parse_page_id_from_url(page_url):
    """
    Return the view_all_page_id value from a Facebook Ad Library URL.
    Returns an empty string when the parameter is not present.
    """
    parsed_url = urlparse(page_url)
    query_params = parse_qs(parsed_url.query)

    page_id_values = query_params.get("view_all_page_id")
    if page_id_values is None:
        return ""

    return page_id_values[0]
