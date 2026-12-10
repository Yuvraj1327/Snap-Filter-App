"""The integration report must reflect the real database, never invent progress."""

import importlib.util
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "filter_integration_report.py"
spec = importlib.util.spec_from_file_location("filter_integration_report", SCRIPT)
report_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report_mod)


def test_empty_database_reports_zero_of_target(db):
    report = report_mod.build_report(db)
    assert report["target"] == 150
    assert report["filter_rows"] == 0
    assert report["ready_filters"] == 0
    assert report["still_needed_for_target"] == 150
    assert report["integrated_ar_filters"] == 0
    assert "0 integrated" in report["integration_note"]


def test_counts_each_state_separately(db, make_category, make_filter):
    cat = make_category("Faces", sort_order=1)
    hidden = make_category("Hidden", is_active=False, sort_order=2)
    make_filter(cat, "Live one")
    make_filter(cat, "Live two")
    make_filter(cat, "Draft with files", is_active=False, with_assets=True)
    make_filter(cat, "Draft no files", is_active=False, with_assets=False)
    make_filter(hidden, "In hidden category")

    report = report_mod.build_report(db)
    assert report["categories"] == 2
    assert report["filter_rows"] == 5
    assert report["active_rows"] == 3
    assert report["visible_to_customers"] == 2  # the hidden category's filter is not shown
    assert report["with_asset_and_thumbnail_paths"] == 4
    assert report["rows_missing_asset"] == 1
    assert report["rows_missing_thumbnail"] == 1
    assert report["ready_filters"] == 2
    assert report["still_needed_for_target"] == 148
    names = {r["name"] for r in report["unready_rows"]}
    assert names == {"Draft with files", "Draft no files", "In hidden category"}


def test_database_rows_are_never_counted_as_integrated_ar_filters(db, make_category, make_filter):
    cat = make_category("Faces")
    for i in range(5):
        make_filter(cat, f"Filter {i}")
    assert report_mod.build_report(db)["integrated_ar_filters"] == 0


def test_after_an_sdk_is_chosen_integration_is_unknown_not_assumed(db, make_category, make_filter):
    make_filter(make_category("Faces"), "Filter")
    report = report_mod.build_report(db, ar_sdk="SomeSdk")
    assert report["integrated_ar_filters"] is None
    assert "verified on a device" in report["integration_note"]


def test_storage_check_flags_rows_whose_files_are_missing(db, storage, make_category, make_filter):
    cat = make_category("Faces")
    ok = make_filter(cat, "Complete")
    broken = make_filter(cat, "Missing asset file")
    asset = next(p for b, p in storage.objects if b == "filter-assets" and p.startswith(str(broken)))
    storage.objects.discard(("filter-assets", asset))

    unchecked = report_mod.build_report(db)
    assert unchecked["storage_checked"] is False
    assert unchecked["ready_filters"] == 2

    checked = report_mod.build_report(db, storage=storage)
    assert checked["storage_checked"] is True
    assert checked["ready_filters"] == 1
    assert [m["name"] for m in checked["storage_objects_missing"]] == ["Missing asset file"]
    assert str(ok) not in {m["id"] for m in checked["storage_objects_missing"]}


def test_text_output_states_the_truth(db):
    text = report_mod.format_report(report_mod.build_report(db))
    assert "0 / 150" in text
    assert "NO (run with --check-storage)" in text


@pytest.mark.parametrize("target", [10, 150, 200])
def test_target_is_configurable(db, target):
    assert report_mod.build_report(db, target=target)["still_needed_for_target"] == target
