"""Block known upstream model auto-download URLs.

The pinned ReActor and InsightFace source trees stay untouched. Models must enter
the container through /data (manifest, S3/rclone copy, or a mounted volume).
"""

from __future__ import annotations

import urllib.request


_BLOCKED_PREFIXES = (
    "https://huggingface.co/datasets/Gourieff/ReActor/resolve/main/models/",
    "https://huggingface.co/AdamCodd/vit-base-nsfw-detector/resolve/main/",
    "https://github.com/deepinsight/insightface/releases/download/",
    "http://insightface.ai/files/models/",
    "https://insightface.ai/files/models/",
    "https://github.com/xinntao/facexlib/releases/download/",
    "https://github.com/sczhou/CodeFormer/releases/download/",
)


def _url(value: object) -> str:
    return str(getattr(value, "full_url", value))


def _guard(value: object) -> None:
    url = _url(value)
    if url.startswith(_BLOCKED_PREFIXES):
        raise RuntimeError(
            "Automatic ReActor/InsightFace model download is disabled. "
            "Provision the licensed file under DATA_DIR via the verified manifest, "
            "S3/rclone copy, or a mounted volume."
        )


_original_urlopen = urllib.request.urlopen
_original_urlretrieve = urllib.request.urlretrieve


def _guarded_urlopen(url: object, *args: object, **kwargs: object):
    _guard(url)
    return _original_urlopen(url, *args, **kwargs)


def _guarded_urlretrieve(url: object, *args: object, **kwargs: object):
    _guard(url)
    return _original_urlretrieve(url, *args, **kwargs)


urllib.request.urlopen = _guarded_urlopen
urllib.request.urlretrieve = _guarded_urlretrieve

try:
    import requests.sessions

    _original_request = requests.sessions.Session.request

    def _guarded_request(self: object, method: str, url: object, *args: object, **kwargs: object):
        _guard(url)
        return _original_request(self, method, url, *args, **kwargs)

    requests.sessions.Session.request = _guarded_request
except ImportError:
    pass
