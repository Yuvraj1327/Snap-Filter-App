#!/usr/bin/env python3
"""Checks that every API call made by the Flutter app and the React admin panel exists in the
backend's OpenAPI schema (same method and path). Static check: it does not call anything.

Usage (from backend/):  .venv/bin/python scripts/check_client_contracts.py
"""

import glob
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from app.config import Settings  # noqa: E402
from app.main import create_app  # noqa: E402

# Clients are configured with a base URL that already ends in this prefix.
API_PREFIX = "/api/v1"

ADMIN_CALL = re.compile(r"api\.(get|post|patch|put|delete)\(\s*[`']([^`']+)[`']")
MOBILE_CALL = re.compile(r"\.(get|post|patch|put|delete)(?:Json|Empty)\(\s*'(/[^']*)'")


def normalize(path: str) -> str:
    """Strip query strings and turn ${x}/$x interpolations into {param}."""
    path = path.split("?")[0]
    path = re.sub(r"\$\{[^}]*\}", "{param}", path)
    path = re.sub(r"\$[A-Za-z_]\w*", "{param}", path)
    return re.sub(r"\{[^}/]*\}", "{param}", path).rstrip("/") or "/"


def backend_operations() -> set[tuple[str, str]]:
    schema = create_app(Settings(_env_file=None, app_env="dev")).openapi()
    return {
        (method.upper(), normalize(path.removeprefix(API_PREFIX)))
        for path, methods in schema["paths"].items()
        for method in methods
    }


def client_calls() -> list[tuple[str, str, str]]:
    found = []
    sources = [
        (ADMIN_CALL, f) for f in glob.glob(str(ROOT / "admin/src/services/*.js")) if not f.endswith(".test.js")
    ] + [(MOBILE_CALL, f) for f in glob.glob(str(ROOT / "mobile/lib/**/*.dart"), recursive=True)]
    for pattern, filename in sources:
        text = Path(filename).read_text()
        for m in pattern.finditer(text):
            found.append((filename, m.group(1).upper(), normalize(m.group(2))))
    return found


def main() -> int:
    ops = backend_operations()
    calls = client_calls()
    missing = [c for c in calls if (c[1], c[2]) not in ops]
    print(f"{len(calls)} client call sites checked against {len(ops)} backend operations")
    for filename, method, path in missing:
        print(f"NOT IN BACKEND: {method} {path}  ({Path(filename).relative_to(ROOT)})")
    print("OK" if not missing else "MISMATCHES FOUND")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
