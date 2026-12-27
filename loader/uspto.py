"""List and download weekly files from the USPTO Open Data Portal."""
import os
import re
from collections import namedtuple
from datetime import date
from pathlib import Path

import requests

API = "https://api.uspto.gov/api/v1/datasets/products"
PRODUCTS = {"grant": "PTGRXML", "application": "APPXML"}
FILE_NAME = re.compile(r"ip[ag](\d\d)(\d\d)(\d\d)(?:_r(\d+))?\.zip")

WeeklyFile = namedtuple("WeeklyFile", "name doc_type week revision url size")


class RateLimited(Exception):
    pass


def _get(url, **options):
    response = requests.get(
        url, headers={"X-API-KEY": os.environ["USPTO_API_KEY"]}, timeout=120, allow_redirects=False, **options)
    if response.status_code == 429:
        raise RateLimited(f"The USPTO download limit was reached (retry after: {response.headers.get('Retry-After', 'not given')}).")
    response.raise_for_status()
    return response


def newest_revisions(entries, doc_type, since):
    """A week can be reissued as _r1, _r2. Each reissue replaces the whole week."""
    newest = {}
    for entry in entries:
        match = FILE_NAME.fullmatch(entry["fileName"])
        if not match:
            continue
        # The date comes from the name: the date fields are wrong on some reissued files.
        yy, mm, dd, revision = match.groups()
        file = WeeklyFile(entry["fileName"], doc_type, date(2000 + int(yy), int(mm), int(dd)),
                          int(revision or 0), entry["fileDownloadURI"], entry["fileSize"])
        if file.week >= since and (file.week not in newest or file.revision > newest[file.week].revision):
            newest[file.week] = file
    return sorted(newest.values(), key=lambda f: f.week)


def list_files(doc_type, since):
    body = _get(f"{API}/{PRODUCTS[doc_type]}", params={"includeFiles": "true"}).json()
    return newest_revisions(body["bulkDataProductBag"][0]["productFileBag"]["fileDataBag"], doc_type, since)


def download(file, folder):
    """Download once. A complete file already in the folder is used again."""
    path = Path(folder) / file.name
    if path.exists() and path.stat().st_size == file.size:
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    response = _get(file.url, stream=True)
    if response.is_redirect:
        # The file sits behind a signed link on another host, which must not get our key.
        response = requests.get(response.headers["Location"], timeout=120, stream=True)
        response.raise_for_status()
    partial = path.with_suffix(".part")
    with partial.open("wb") as out:
        for chunk in response.iter_content(1 << 20):
            out.write(chunk)
    if partial.stat().st_size != file.size:
        raise IOError(f"{file.name}: got {partial.stat().st_size} bytes, expected {file.size}")
    return partial.rename(path)
