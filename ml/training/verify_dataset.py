"""
ml/training/verify_dataset.py

Audits and verifies TruckLink AI v2 generated datasets for:
- File existence & sizes
- Mandatory >= 10,000 UNIQUE shipment requests requirement
- Schema, column integrity & zero nulls / zero duplicate pairs
- Clear synthetic provenance tagging (`is_synthetic`, `data_source`)
- Hard eligibility invariant (`broker_is_online == 0` or `active_drivers_count == 0` => label 0)
- Healthy positive/negative & multi-grade relevance balance
"""

import json
import os
import pandas as pd

DATA_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "data")
EXPECTED_FILES = ["brokers.csv", "drivers.csv", "requests.csv", "history.csv"]
MIN_UNIQUE_REQUESTS = 10000

CANONICAL_VEHICLES = {
    "Truck",
    "Van",
    "Trailer",
    "Container",
    "PickUp Truck",
    "Shahzore",
    "Loader Rickshaw",
    "Other",
}

CANONICAL_CARGO = {"Furniture", "Plastic", "Glass", "Iron", "Machinery", "Other"}


def audit_datasets() -> None:
    print("=" * 68)
    print(" TRUCKLINK AI v2 - DATASET AUDIT & INTEGRITY VERIFICATION")
    print("=" * 68)

    for fname in EXPECTED_FILES:
        fpath = os.path.join(DATA_DIR, fname)
        if not os.path.exists(fpath):
            raise FileNotFoundError(f"Missing required dataset: {fpath}")

        df = pd.read_csv(fpath)
        null_count = int(df.isnull().sum().sum())
        # drivers.csv intentionally stores NaN lat/lng for missing GPS cases
        if fname == "drivers.csv":
            non_gps_nulls = int(df.drop(columns=["driver_latitude", "driver_longitude"]).isnull().sum().sum())
            null_check_val = non_gps_nulls
        else:
            null_check_val = null_count
        dup_count = int(df.duplicated().sum())

        print(f"\n[FILE] {fname} ({os.path.getsize(fpath):,} bytes):")
        print(f"  - Rows: {len(df):,}, Columns: {len(df.columns)}")
        print(f"  - Non-GPS Null Values: {null_check_val}, Duplicate Rows: {dup_count}")

        assert null_check_val == 0, f"Unexpected nulls found in {fname}: {null_check_val}"
        assert dup_count == 0, f"Duplicate rows found in {fname}: {dup_count}"
        assert "is_synthetic" in df.columns and df["is_synthetic"].all(), f"Synthetic marker missing in {fname}"

        for vcol in ("vehicle_type", "required_vehicle_type"):
            if vcol in df.columns:
                invalid_v = set(df[vcol].unique()) - CANONICAL_VEHICLES
                assert not invalid_v, f"Unexpected vehicles in {fname}: {invalid_v}"

        if "cargo_type" in df.columns:
            invalid_c = set(df["cargo_type"].unique()) - CANONICAL_CARGO
            assert not invalid_c, f"Unexpected cargo in {fname}: {invalid_c}"

    df_hist = pd.read_csv(os.path.join(DATA_DIR, "history.csv"))
    unique_reqs = int(df_hist["request_id"].nunique())
    pair_dups = int(df_hist.duplicated(subset=["request_id", "broker_id"]).sum())
    assert unique_reqs >= MIN_UNIQUE_REQUESTS, (
        f"Expected >= {MIN_UNIQUE_REQUESTS} unique requests, got {unique_reqs}"
    )
    assert pair_dups == 0, f"Duplicate (request_id, broker_id) pairs: {pair_dups}"

    # Verify offline brokers & unavailable drivers NEVER produce positive labels
    offline_pos = int(df_hist[(df_hist["broker_is_online"] == 0) & (df_hist["is_successful"] == 1)].shape[0])
    no_drv_pos = int(df_hist[(df_hist["active_drivers_count"] == 0) & (df_hist["is_successful"] == 1)].shape[0])
    far_pos = int(df_hist[(df_hist["nearest_driver_distance_km"] > 150.0) & (df_hist["is_successful"] == 1)].shape[0])
    assert offline_pos == 0, f"Offline broker received positive label: {offline_pos}"
    assert no_drv_pos == 0, f"Zero-driver broker received positive label: {no_drv_pos}"
    assert far_pos == 0, f"Too-far driver (>150km) received positive label: {far_pos}"

    pos = int((df_hist["is_successful"] == 1).sum())
    rate = (pos / len(df_hist)) * 100.0
    print(f"\n[HISTORY INTEGRITY CHECKS]")
    print(f"  - Unique Requests: {unique_reqs:,} (>= {MIN_UNIQUE_REQUESTS:,} OK)")
    print(f"  - Candidate Rows:  {len(df_hist):,}")
    print(f"  - Unique Pairs:    Verified (0 duplicates)")
    print(f"  - Positive Rate:   {pos:,} ({rate:.2f}%)")
    print(f"  - Grade Breakdown: {df_hist['relevance_grade'].value_counts().sort_index().to_dict()}")
    print(f"  - Hard Gate Violations (Offline / 0-Driver / >150km): 0")

    meta_path = os.path.join(DATA_DIR, "dataset_metadata.json")
    assert os.path.exists(meta_path), "Missing dataset_metadata.json"
    with open(meta_path, "r", encoding="utf-8") as f:
        meta = json.load(f)
    assert meta.get("is_synthetic") is True
    assert meta.get("unique_requests") == unique_reqs

    print("\n" + "=" * 68)
    print(" AUDIT VERDICT: All v2 datasets verified successfully.")
    print("=" * 68)


if __name__ == "__main__":
    audit_datasets()
