"""Server version: read from the VERSION file next to this module.

Bump VERSION by 0.01 (1.00 -> 1.01) and add a CHANGELOG.md entry for every server
release; the git tag is server-v<VERSION>.
"""
import os

_HERE = os.path.dirname(os.path.abspath(__file__))

try:
    with open(os.path.join(_HERE, "VERSION"), encoding="utf-8") as _f:
        SERVER_VERSION = _f.read().strip() or "0.0.0"
except OSError:
    SERVER_VERSION = "0.0.0"
