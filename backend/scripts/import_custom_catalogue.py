#!/usr/bin/env python3
"""Import the 150-model catalogue (lens_studio/catalog/catalog.json) into a backend as INACTIVE draft 3D filters.

    # 1. DRY RUN (default): reads the manifest and every GLB, validates each with the backend's own analyzer, prints the plan.
    #    Touches no network and no database.
    python3 backend/scripts/import_custom_catalogue.py

    # 2. APPLY: uploads each model through the admin API (POST /admin/filters/auto-3d) and, when lens_studio/previews/source/<id>.png
    #    exists, stores that realistic human portrait as the filter's thumbnail (PUT /admin/filters/{id}/preview-image). Everything is created INACTIVE. NOTHING IS PUBLISHED by this script: publishing
    #    stays a deliberate admin action (Filters page, or `--publish` after a person reviewed the previews).
    NEWLOOKS_ADMIN_TOKEN=... python3 backend/scripts/import_custom_catalogue.py --apply --api https://<backend>/api/v1 \
        --i-have-approval-to-upload-to-this-environment

It refuses to apply without the explicit approval flag, never runs against an API it was not given, skips models whose SHA-256
already exists (so it is safe to re-run) and only publishes with `--publish`, which additionally requires `--only` (a short list
of ids) so all 150 can never be published in one call by accident. Models with a `knownIssue` in the manifest are listed and
skipped unless `--include-known-issues` is given.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from app.services.model_3d import analyze_glb  # noqa: E402

MANIFEST = ROOT / "lens_studio" / "catalog" / "catalog.json"
PORTRAITS = ROOT / "lens_studio" / "previews" / "source"


def load_items() -> list[dict]:
    return json.loads(MANIFEST.read_text())["items"]


def plan(items: list[dict], only: set[str] | None, include_known: bool) -> tuple[list[dict], list[tuple[str, str]]]:
    todo, skipped = [], []
    for it in items:
        if only and it["id"] not in only:
            continue
        data = (ROOT / it["model"]).read_bytes()
        a = analyze_glb(data, force_kind=it["kind"])
        if a.status != "ok":
            skipped.append((it["id"], f"analysis {a.status}: {(a.problems or a.warnings or ['?'])[0]}"))
        elif it.get("knownIssue") and not include_known:
            skipped.append((it["id"], f"known issue: {it['knownIssue']}"))
        else:
            todo.append({**it, "_bytes": len(data), "_sha": a.stats["sha256"]})
    return todo, skipped


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--apply", action="store_true", help="really upload (default is a dry run)")
    ap.add_argument("--api", help="admin API base URL, e.g. https://host/api/v1")
    ap.add_argument("--i-have-approval-to-upload-to-this-environment", dest="approved", action="store_true")
    ap.add_argument(
        "--only", help="comma-separated ids (default: the 10-model test set, the models bundled with the app)"
    )
    ap.add_argument(
        "--whole-catalogue",
        action="store_true",
        help="plan all 150 models instead of the 10-model test set (not to be used until the test set is approved)",
    )
    ap.add_argument("--include-known-issues", action="store_true")
    ap.add_argument("--publish", action="store_true", help="enable the uploaded models (needs --only)")
    args = ap.parse_args()

    items = load_items()
    if args.only:
        only = set(args.only.split(","))
    elif args.whole_catalogue:
        only = None
    else:
        only = {i["id"] for i in items if i["bundled"]}  # the test set: 5 hairstyles + 5 beards
    todo, skipped = plan(items, only, args.include_known_issues)
    total = sum(i["_bytes"] for i in todo)
    print(f"{len(todo)} models would be uploaded ({total / 1e6:.1f} MB); {len(skipped)} skipped")
    for i in todo[:5]:
        print(f"  {i['kind']:5} {i['id']:28} {i['_bytes'] / 1e6:5.2f} MB  sha256 {i['_sha'][:12]}")
    if len(todo) > 5:
        print(f"  ... and {len(todo) - 5} more")
    for id_, why in skipped:
        print(f"  SKIP {id_}: {why}")

    if not args.apply:
        print(
            "\nDRY RUN: nothing was sent. Re-run with --apply --api <url> --i-have-approval-to-upload-to-this-environment to upload drafts."
        )
        return 0
    if not args.approved or not args.api:
        print("\nRefusing to apply: give --api and --i-have-approval-to-upload-to-this-environment.", file=sys.stderr)
        return 2
    if args.publish and not args.only:
        print(
            "\nRefusing to publish without --only: publishing all models at once is not allowed by this script.",
            file=sys.stderr,
        )
        return 2
    token = os.environ.get("NEWLOOKS_ADMIN_TOKEN")
    if not token:
        print("\nSet NEWLOOKS_ADMIN_TOKEN (an admin access token) in the environment.", file=sys.stderr)
        return 2

    import httpx

    headers = {"Authorization": f"Bearer {token}"}
    with httpx.Client(base_url=args.api.rstrip("/"), headers=headers, timeout=120.0) as http:
        existing = set()
        page = 1
        while True:
            r = http.get("/admin/filters", params={"page": page, "page_size": 100})
            r.raise_for_status()
            body = r.json()
            existing |= {f["model_sha256"] for f in body["items"] if f.get("model_sha256")}
            if page * 100 >= body["total"]:
                break
            page += 1
        for i in todo:
            if i["_sha"] in existing:
                print(f"  exists {i['id']}")
                continue
            data = (ROOT / i["model"]).read_bytes()
            r = http.post(
                "/admin/filters/auto-3d",
                params={"filename": Path(i["model"]).name, "kind": i["kind"], "name": i["name"]},
                content=data,
                headers={"Content-Type": "model/gltf-binary"},
            )
            if r.status_code >= 400:
                print(f"  FAILED {i['id']}: {r.status_code} {r.text[:200]}")
                continue
            created = r.json()
            print(f"  draft  {i['id']} -> {created['id']} ({created['model_meta']['status']})")
            # The realistic human portrait (a thumbnail only; the live effect is the model above), when one exists for this id.
            portrait = PORTRAITS / f"{i['id']}.png"
            if portrait.exists():
                p = http.put(
                    f"/admin/filters/{created['id']}/preview-image",
                    content=portrait.read_bytes(),
                    headers={"Content-Type": "image/png"},
                )
                print(f"  preview {i['id']}: {'ok' if p.status_code < 400 else f'FAILED {p.status_code} {p.text[:120]}'}")
            if args.publish:
                http.post(f"/admin/filters/{created['id']}/enable").raise_for_status()
                print(f"  PUBLISHED {i['id']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
