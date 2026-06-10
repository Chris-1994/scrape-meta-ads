# src/utils/filename_utils.py
# Make strings safe to use as file or folder names.

import re


def make_safe_name(raw_name):
    """
    Return a filesystem-safe version of a string.
    Replaces anything that is not a letter, number, dash, underscore, or
    space with an underscore, then trims surrounding whitespace.
    """
    if raw_name is None:
        return "unknown"

    cleaned_name = re.sub(r"[^A-Za-z0-9 _-]", "_", str(raw_name))
    cleaned_name = cleaned_name.strip()

    if cleaned_name == "":
        return "unknown"

    return cleaned_name
