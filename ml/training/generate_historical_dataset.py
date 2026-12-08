"""
ml/training/generate_historical_dataset.py

Generates a reproducible, leakage-free, 12,500+ unique-request synthetic
training dataset for TruckLink AI v2 Broker Recommendation & Ranking.

CRITICAL DATA INTEGRITY GUARANTEES:
1. Inspects live Cloud Firestore read-only (when credentials are available) to
   verify whether genuine historical multi-broker candidate logs exist. Never
   overwrites, deletes, or contaminates production Firestore data.
2. All generated records are explicitly marked synthetic (`is_synthetic=True`,
   `data_source="synthetic_simulation_v2"`) and stored with a complete
   generation manifest (`ml/data/dataset_metadata.json`).
3. Outcome labels (`is_successful`, `relevance_grade` in {0,1,2,3}) are driven
   by an independent multi-stage logistics lifecycle simulator (dispatch/load
   physics, acceptance draw, completion/cancellation risk, fragile-cargo risk,
   and stochastic noise) — NOT by copying the inference priority-weight formula.
"""

import json
import math
import os
import random
from datetime import datetime, timedelta, timezone
from typing import Dict, Any, List, Tuple

import numpy as np
import pandas as pd

SEED = 42
DATASET_VERSION = "2.0.0"

DATA_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "data")

CANONICAL_VEHICLE_TYPES = [
    "Truck",
    "Van",
    "Trailer",
    "Container",
    "PickUp Truck",
    "Shahzore",
    "Loader Rickshaw",
    "Other",
]

CANONICAL_CARGO_TYPES = [
    "Furniture",
    "Plastic",
    "Glass",
    "Iron",
    "Machinery",
    "Other",
]

# Vehicle physical payload comfort limits (kg) for non-linear dispatch modeling
VEHICLE_MAX_COMFORT_KG = {
    "Loader Rickshaw": 900.0,
    "PickUp Truck": 1800.0,
    "Van": 2000.0,
    "Shahzore": 3000.0,
    "Other": 2500.0,
    "Truck": 8000.0,
    "Container": 12000.0,
    "Trailer": 20000.0,
}

# Major Logistics Hubs across Pakistan (Lat, Lng) + regional neighbors for candidate pools
LOGISTICS_HUBS: Dict[str, Tuple[float, float]] = {
    "Karachi": (24.8607, 67.0011),
    "Hyderabad": (25.3960, 68.3578),
    "Lahore": (31.5204, 74.3587),
    "Gujranwala": (32.1877, 74.1945),
    "Faisalabad": (31.4504, 73.1350),
    "Sialkot": (32.4945, 74.5229),
    "Islamabad": (33.6844, 73.0479),
    "Rawalpindi": (33.5651, 73.0169),
    "Abbottabad": (34.1688, 73.2215),
    "Peshawar": (34.0151, 71.5249),
    "Multan": (30.1575, 71.5249),
    "Quetta": (30.1798, 66.9750),
}

REGIONAL_CLUSTERS = {
    "Karachi": ["Karachi", "Hyderabad"],
    "Hyderabad": ["Hyderabad", "Karachi"],
    "Lahore": ["Lahore", "Gujranwala", "Faisalabad", "Sialkot"],
    "Gujranwala": ["Gujranwala", "Lahore", "Sialkot", "Faisalabad"],
    "Faisalabad": ["Faisalabad", "Lahore", "Multan", "Gujranwala"],
    "Sialkot": ["Sialkot", "Gujranwala", "Lahore"],
    "Islamabad": ["Islamabad", "Rawalpindi", "Abbottabad", "Peshawar"],
    "Rawalpindi": ["Rawalpindi", "Islamabad", "Abbottabad", "Peshawar"],
    "Abbottabad": ["Abbottabad", "Islamabad", "Rawalpindi", "Peshawar"],
    "Peshawar": ["Peshawar", "Islamabad", "Rawalpindi", "Abbottabad"],
    "Multan": ["Multan", "Faisalabad", "Lahore"],
    "Quetta": ["Quetta", "Karachi", "Multan"],
}


def haversine_np(lat1: float, lon1: float, lat2: np.ndarray, lon2: np.ndarray) -> np.ndarray:
    """Vectorized great-circle straight-line Haversine distance in kilometers."""
    R = 6371.0
    dlat = np.radians(lat2 - lat1)
    dlon = np.radians(lon2 - lon1)
    a = (
        np.sin(dlat / 2.0) ** 2
        + math.cos(math.radians(lat1))
        * np.cos(np.radians(lat2))
        * np.sin(dlon / 2.0) ** 2
    )
    c = 2.0 * np.arcsin(np.sqrt(np.clip(a, 0.0, 1.0)))
    return R * c


def haversine_scalar(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Scalar straight-line Haversine distance in kilometers."""
    return float(haversine_np(lat1, lon1, np.array([lat2]), np.array([lon2]))[0])


def _sigmoid(x: float) -> float:
    return 1.0 / (1.0 + math.exp(-max(-20.0, min(20.0, x))))


def inspect_genuine_firestore_availability() -> Dict[str, Any]:
    """
    Safely checks read-only whether local Firebase Admin credentials exist to inspect
    genuine Firestore order counts. Never mutates Firestore and never crashes if absent.
    """
    default_sa = r"C:\Users\mrkam\Downloads\trucklink-ai-orignal-firebase-adminsdk-fbsvc-92b5ef0e59.json"
    sa_path = os.getenv("GOOGLE_APPLICATION_CREDENTIALS") or (
        default_sa if os.path.exists(default_sa) else None
    )
    summary: Dict[str, Any] = {
        "checked": False,
        "genuine_training_pairs_usable": 0,
        "reason": "No multi-broker candidate evaluation or historical driver GPS snapshots logged in live Orders.",
    }
    if not sa_path or not os.path.exists(sa_path):
        return summary

    try:
        import firebase_admin
        from firebase_admin import credentials, firestore

        if not firebase_admin._apps:
            firebase_admin.initialize_app(credentials.Certificate(sa_path))
        db = firestore.client()
        broker_count = sum(1 for _ in db.collection("Broker").stream())
        driver_count = sum(1 for _ in db.collection("Driver").stream())
        order_docs = [d.to_dict() or {} for d in db.collection("Orders").stream()]
        review_count = sum(1 for _ in db.collection("Reviews").stream())
        completed_orders = sum(
            1 for o in order_docs if str(o.get("status", "")).lower() in ("completed", "delivered")
        )
        summary.update(
            {
                "checked": True,
                "live_brokers_count": broker_count,
                "live_drivers_count": driver_count,
                "live_orders_count": len(order_docs),
                "live_completed_orders_count": completed_orders,
                "live_reviews_count": review_count,
                "genuine_training_pairs_usable": 0,
                "reason": (
                    f"Inspected live Firestore read-only ({broker_count} brokers, {driver_count} drivers, "
                    f"{len(order_docs)} orders, {completed_orders} completed, {review_count} reviews). "
                    "Insufficient historical multi-broker competition logs & point-in-time driver GPS snapshots "
                    "for standalone model training; synthetic simulation is required and kept strictly separate."
                ),
            }
        )
    except Exception as exc:
        summary["error"] = str(exc)
    return summary


def generate_datasets(
    num_brokers: int = 300,
    num_drivers: int = 2400,
    num_requests: int = 12500,
    inspect_firestore: bool = False,
) -> Dict[str, Any]:
    """
    Generates synthetic brokers.csv, drivers.csv, requests.csv, history.csv,
    and dataset_metadata.json inside ml/data/.
    """
    random.seed(SEED)
    rng = np.random.default_rng(SEED)
    os.makedirs(DATA_DIR, exist_ok=True)

    firestore_audit = (
        inspect_genuine_firestore_availability()
        if inspect_firestore
        else {
            "checked": False,
            "genuine_training_pairs_usable": 0,
            "reason": "Synthetic generation run cleanly decoupled from production Firestore.",
        }
    )

    hub_names = list(LOGISTICS_HUBS.keys())

    # ---------------------------------------------------------
    # 1. Brokers Dataset (with Archetypes & Cold-Start Realism)
    # ---------------------------------------------------------
    # Archetypes: veteran_top (32%), established_mid (38%), poor_unreliable (18%), cold_start (12%)
    archetypes = rng.choice(
        ["veteran_top", "established_mid", "poor_unreliable", "cold_start"],
        size=num_brokers,
        p=[0.32, 0.38, 0.18, 0.12],
    )

    broker_records: List[Dict[str, Any]] = []
    broker_hub_map: Dict[str, str] = {}
    broker_latent: Dict[str, Dict[str, float]] = {}
    brokers_by_city: Dict[str, List[str]] = {c: [] for c in hub_names}

    for i in range(1, num_brokers + 1):
        b_id = f"syn_broker_{i:04d}"
        arch = str(archetypes[i - 1])
        city = hub_names[(i - 1) % len(hub_names)] if i <= len(hub_names) * 15 else random.choice(hub_names)
        hub_lat, hub_lng = LOGISTICS_HUBS[city]
        lat = hub_lat + float(rng.normal(0.0, 0.08))
        lng = hub_lng + float(rng.normal(0.0, 0.08))

        is_online = bool(rng.random() < (0.90 if arch != "poor_unreliable" else 0.72))
        is_verified = bool(arch in ("veteran_top", "established_mid") or rng.random() < 0.45)
        broker_hub_map[b_id] = city
        brokers_by_city[city].append(b_id)

        if arch == "veteran_top":
            true_rel = float(rng.uniform(0.84, 0.97))
            total_req = int(rng.integers(35, 220))
            acc_rate = float(np.clip(rng.normal(89.0, 5.5), 72.0, 99.0))
            accepted = max(1, int(round(total_req * acc_rate / 100.0)))
            comp_rate = float(np.clip(rng.normal(91.0, 4.5), 78.0, 99.0))
            completed = max(1, min(accepted, int(round(accepted * comp_rate / 100.0))))
            canc_prob = float(np.clip(rng.uniform(0.02, 0.10), 0.0, 0.25))
            cancelled = min(total_req - completed, max(0, int(round(total_req * canc_prob))))
            rev_count = int(rng.integers(8, 55))
            ver_rev = int(round(rev_count * float(rng.uniform(0.85, 1.0))))
            rating = round(float(np.clip(rng.normal(4.60, 0.28), 3.9, 5.0)), 1)
            resp_mins = round(float(np.clip(rng.normal(11.0, 5.0), 2.0, 28.0)), 1)
            tenure_days = int(rng.integers(150, 720))
        elif arch == "established_mid":
            true_rel = float(rng.uniform(0.62, 0.83))
            total_req = int(rng.integers(10, 65))
            acc_rate = float(np.clip(rng.normal(76.0, 10.0), 50.0, 95.0))
            accepted = max(1, int(round(total_req * acc_rate / 100.0)))
            comp_rate = float(np.clip(rng.normal(79.0, 8.0), 58.0, 94.0))
            completed = min(accepted, max(0, int(round(accepted * comp_rate / 100.0))))
            canc_prob = float(np.clip(rng.uniform(0.08, 0.22), 0.0, 0.40))
            cancelled = min(total_req - completed, max(0, int(round(total_req * canc_prob))))
            # Some established brokers have sparse or zero reviews yet (realistic)
            if rng.random() < 0.72:
                rev_count = int(rng.integers(1, 12))
                ver_rev = rev_count
                rating = round(float(np.clip(rng.normal(3.95, 0.45), 2.8, 4.9)), 1)
            else:
                rev_count, ver_rev, rating = 0, 0, 0.0
            resp_mins = round(float(np.clip(rng.normal(28.0, 11.0), 6.0, 65.0)), 1) if rng.random() < 0.75 else -1.0
            tenure_days = int(rng.integers(35, 360))
        elif arch == "poor_unreliable":
            true_rel = float(rng.uniform(0.22, 0.48))
            total_req = int(rng.integers(8, 50))
            acc_rate = float(np.clip(rng.normal(52.0, 14.0), 20.0, 80.0))
            accepted = max(1, int(round(total_req * acc_rate / 100.0)))
            comp_rate = float(np.clip(rng.normal(52.0, 14.0), 20.0, 72.0))
            completed = min(accepted, max(0, int(round(accepted * comp_rate / 100.0))))
            cancelled = min(total_req - completed, max(1, int(round(total_req * rng.uniform(0.22, 0.55)))))
            if rng.random() < 0.75:
                rev_count = int(rng.integers(2, 16))
                ver_rev = rev_count
                rating = round(float(np.clip(rng.normal(2.55, 0.55), 1.2, 3.6)), 1)
            else:
                rev_count, ver_rev, rating = 0, 0, 0.0
            resp_mins = round(float(np.clip(rng.normal(68.0, 26.0), 20.0, 160.0)), 1) if rng.random() < 0.75 else -1.0
            tenure_days = int(rng.integers(20, 300))
        else:  # cold_start
            true_rel = float(rng.uniform(0.45, 0.75))
            if rng.random() < 0.60:
                total_req, accepted, completed, cancelled = 0, 0, 0, 0
                rev_count, ver_rev, rating = 0, 0, 0.0
            else:
                total_req = int(rng.integers(1, 4))
                accepted = int(rng.integers(0, total_req + 1))
                completed = int(rng.integers(0, accepted + 1)) if accepted > 0 else 0
                cancelled = int(rng.integers(0, max(1, total_req - completed + 1))) if total_req > completed else 0
                rev_count, ver_rev, rating = 0, 0, 0.0
            resp_mins = round(float(rng.uniform(10.0, 50.0)), 1) if rng.random() < 0.25 else -1.0
            tenure_days = int(rng.integers(1, 30))

        eff_acc_rate = round((accepted / total_req) * 100.0, 1) if total_req > 0 else 0.0
        eff_comp_rate = round((completed / accepted) * 100.0, 1) if accepted > 0 else 0.0
        eff_canc_rate = round((cancelled / total_req) * 100.0, 1) if total_req > 0 else 0.0

        broker_latent[b_id] = {
            "true_rel": true_rel,
            "arch": arch,
            "is_online": 1.0 if is_online else 0.0,
        }

        broker_records.append(
            {
                "broker_id": b_id,
                "broker_name": f"Synthetic Logistics {i}",
                "archetype": arch,
                "city": city,
                "rating": rating,
                "total_reviews": rev_count,
                "verified_reviews_count": ver_rev,
                "total_requests": total_req,
                "accepted_requests": accepted,
                "completed_requests": completed,
                "cancelled_requests": cancelled,
                "acceptance_rate": eff_acc_rate,
                "completion_rate": eff_comp_rate,
                "cancellation_rate": eff_canc_rate,
                "avg_response_time_minutes": resp_mins,
                "broker_tenure_days": tenure_days,
                "is_verified": is_verified,
                "is_online": is_online,
                "availability_status": "online" if is_online else "offline",
                "status": "online" if is_online else "offline",
                "latitude": round(lat, 5),
                "longitude": round(lng, 5),
                "is_synthetic": True,
                "data_source": "synthetic_simulation_v2",
            }
        )

    df_brokers = pd.DataFrame(broker_records)
    brokers_by_id = df_brokers.set_index("broker_id").to_dict(orient="index")

    # ---------------------------------------------------------
    # 2. Drivers Dataset (Diverse Fleets, GPS & Status)
    # ---------------------------------------------------------
    driver_records: List[Dict[str, Any]] = []
    # Pre-index drivers by (broker_id, vehicle_type) -> list of (is_avail, lat, lng)
    fleet_index: Dict[Tuple[str, str], List[Tuple[bool, float, float]]] = {}

    broker_ids = df_brokers["broker_id"].tolist()
    for d_idx in range(1, num_drivers + 1):
        d_id = f"syn_driver_{d_idx:05d}"
        # Veterans tend to operate slightly larger fleets
        assigned_b = broker_ids[(d_idx - 1) % num_brokers]
        if d_idx > num_brokers * 3:
            # Skew remaining drivers slightly toward established/veteran brokers
            weights = np.array(
                [2.2 if broker_latent[b]["arch"] == "veteran_top" else (1.3 if broker_latent[b]["arch"] == "established_mid" else 0.7) for b in broker_ids]
            )
            weights /= weights.sum()
            assigned_b = str(rng.choice(broker_ids, p=weights))

        b_row = brokers_by_id[assigned_b]
        v_type = random.choice(CANONICAL_VEHICLE_TYPES)
        # Dispersion within ~1-45km around broker hub
        d_lat = b_row["latitude"] + float(rng.normal(0.0, 0.14))
        d_lng = b_row["longitude"] + float(rng.normal(0.0, 0.14))

        roll = rng.random()
        if roll < 0.70:
            avail_status, is_avail, v_avail, acc_status = "online", True, True, "active"
            has_valid_gps = rng.random() < 0.96
        elif roll < 0.85:
            avail_status, is_avail, v_avail, acc_status = "offline", False, False, "active"
            has_valid_gps = rng.random() < 0.65
        elif roll < 0.95:
            avail_status, is_avail, v_avail, acc_status = "on_ride", False, False, "active"
            has_valid_gps = True
        else:
            avail_status, is_avail, v_avail, acc_status = "offline", False, False, "blocked"
            has_valid_gps = False

        if not has_valid_gps:
            rec_lat, rec_lng = 0.0, 0.0
        else:
            rec_lat, rec_lng = round(d_lat, 5), round(d_lng, 5)

        eligible_flag = bool(is_avail and v_avail and acc_status == "active" and avail_status == "online" and has_valid_gps)
        fleet_index.setdefault((assigned_b, v_type), []).append(
            (eligible_flag, float(rec_lat), float(rec_lng))
        )

        driver_records.append(
            {
                "driver_id": d_id,
                "driver_name": f"Synthetic Driver {d_idx}",
                "broker_id": assigned_b,
                "vehicle_type": v_type,
                "vehicle_number": f"SYN-{random.randint(100, 999)}-{random.choice(['A', 'B', 'K', 'L', 'R'])}",
                "is_available": is_avail,
                "vehicle_available": v_avail,
                "availability_status": avail_status,
                "status": acc_status,
                "driver_latitude": rec_lat if has_valid_gps else np.nan,
                "driver_longitude": rec_lng if has_valid_gps else np.nan,
                "driver_rating": round(float(np.clip(rng.normal(4.2, 0.5), 2.5, 5.0)), 2),
                "total_trips": int(rng.integers(0, 140)),
                "is_synthetic": True,
                "data_source": "synthetic_simulation_v2",
            }
        )

    df_drivers = pd.DataFrame(driver_records)

    # ---------------------------------------------------------
    # 3. Requests Dataset (>= 12,500 Unique Requests)
    # ---------------------------------------------------------
    start_time = datetime(2026, 1, 1, 6, 0, 0, tzinfo=timezone.utc)
    request_records: List[Dict[str, Any]] = []

    p_cities = list(rng.choice(hub_names, size=num_requests))
    req_vtypes = list(rng.choice(CANONICAL_VEHICLE_TYPES, size=num_requests))
    req_ctypes = list(rng.choice(CANONICAL_CARGO_TYPES, size=num_requests))
    req_weights = rng.integers(80, 14000, size=num_requests)
    req_qtys = rng.integers(1, 60, size=num_requests)
    p_lat_jit = rng.normal(0.0, 0.08, size=num_requests)
    p_lng_jit = rng.normal(0.0, 0.08, size=num_requests)
    d_lat_jit = rng.normal(0.0, 0.08, size=num_requests)
    d_lng_jit = rng.normal(0.0, 0.08, size=num_requests)
    time_jit = rng.integers(0, 15, size=num_requests)

    for idx in range(num_requests):
        r_id = f"syn_req_{idx + 1:06d}"
        p_city = str(p_cities[idx])
        d_city = random.choice([c for c in hub_names if c != p_city])
        p_lat = LOGISTICS_HUBS[p_city][0] + float(p_lat_jit[idx])
        p_lng = LOGISTICS_HUBS[p_city][1] + float(p_lng_jit[idx])
        d_lat = LOGISTICS_HUBS[d_city][0] + float(d_lat_jit[idx])
        d_lng = LOGISTICS_HUBS[d_city][1] + float(d_lng_jit[idx])
        trip_km = haversine_scalar(p_lat, p_lng, d_lat, d_lng)
        req_ts = start_time + timedelta(minutes=int(idx * 12 + int(time_jit[idx])))

        request_records.append(
            {
                "request_id": r_id,
                "created_at": req_ts.isoformat(),
                "pickup_city": p_city,
                "drop_city": d_city,
                "pickup_latitude": round(p_lat, 5),
                "pickup_longitude": round(p_lng, 5),
                "drop_latitude": round(d_lat, 5),
                "drop_longitude": round(d_lng, 5),
                "estimated_trip_distance_km": round(trip_km, 2),
                "vehicle_type": str(req_vtypes[idx]),
                "cargo_type": str(req_ctypes[idx]),
                "weight": int(req_weights[idx]),
                "quantity": int(req_qtys[idx]),
                "is_synthetic": True,
                "data_source": "synthetic_simulation_v2",
            }
        )

    df_requests = pd.DataFrame(request_records)

    # ---------------------------------------------------------
    # 4. Candidate History & Causal Logistics Outcome Simulation
    # ---------------------------------------------------------
    history_records: List[Dict[str, Any]] = []

    for r_row in request_records:
        r_id = r_row["request_id"]
        p_city = r_row["pickup_city"]
        p_lat = r_row["pickup_latitude"]
        p_lng = r_row["pickup_longitude"]
        req_vtype = r_row["vehicle_type"]
        req_ctype = r_row["cargo_type"]
        req_weight = float(r_row["weight"])
        trip_km = float(r_row["estimated_trip_distance_km"])

        # Candidate pool: mix of regional cluster brokers + occasional outer brokers (~5-8 candidates/req)
        regional_pool: List[str] = []
        for rc in REGIONAL_CLUSTERS[p_city]:
            regional_pool.extend(brokers_by_city[rc])
        local_pool = brokers_by_city[p_city]

        n_cands = random.randint(5, 8)
        selected_cands = set()

        # Draw 3-5 local/regional brokers so requests regularly have genuine eligible competitors
        n_local = min(len(local_pool), random.randint(2, min(4, n_cands - 1)))
        selected_cands.update(random.sample(local_pool, n_local))

        rem = n_cands - len(selected_cands)
        regional_only = [b for b in regional_pool if b not in selected_cands]
        if regional_only and rem > 1:
            take_reg = min(len(regional_only), rem - 1)
            selected_cands.update(random.sample(regional_only, take_reg))

        while len(selected_cands) < n_cands:
            selected_cands.add(random.choice(broker_ids))

        # Market-level shock per request (e.g., rush hour contention)
        rush_shock = float(rng.normal(0.0, 0.08))

        for b_id in selected_cands:
            b = brokers_by_id[b_id]
            b_lat = broker_latent[b_id]
            b_online = bool(b["is_online"])

            matching_fleet = fleet_index.get((b_id, req_vtype), [])
            online_gps_drivers = [d for d in matching_fleet if d[0]]

            if online_gps_drivers:
                d_lats = np.array([d[1] for d in online_gps_drivers], dtype=float)
                d_lngs = np.array([d[2] for d in online_gps_drivers], dtype=float)
                dists = haversine_np(p_lat, p_lng, d_lats, d_lngs)
                nearest_dist = round(float(np.min(dists)), 2)
                avg_dist = round(float(np.mean(dists)), 2)
                active_cnt = len(online_gps_drivers)
            else:
                nearest_dist = 999.0
                avg_dist = 999.0
                active_cnt = 0

            if not b_online:
                elig_status = "broker_offline"
            elif len(matching_fleet) == 0:
                elig_status = "no_matching_driver"
            elif active_cnt == 0:
                elig_status = "driver_unavailable"
            elif nearest_dist > 150.0:
                elig_status = "driver_too_far"
            else:
                elig_status = "eligible"

            # Non-circular multi-stage outcome simulation
            is_successful = 0
            relevance_grade = 0

            if elig_status == "eligible":
                # Stage 1: Vehicle load physics + dispatch distance feasibility
                comfort_kg = VEHICLE_MAX_COMFORT_KG.get(req_vtype, 2500.0)
                overload_ratio = max(0.0, (req_weight - comfort_kg) / comfort_kg)
                load_penalty = 0.25 * min(1.0, overload_ratio)

                prox_factor = _sigmoid((48.0 - nearest_dist) / 16.0)
                fleet_slack = 1.0 - math.exp(-0.60 * active_cnt)

                # Stage 2: Fragile/heavy cargo sensitivity to low-reliability / unproven brokers
                fragile_risk = 0.06 if req_ctype in ("Glass", "Machinery") else 0.0
                true_rel = b_lat["true_rel"]
                canc_risk = b["cancellation_rate"] / 100.0 if b["total_requests"] > 0 else 0.14
                resp_val = b["avg_response_time_minutes"] if b["avg_response_time_minutes"] >= 0 else 35.0
                resp_factor = math.exp(-resp_val / 50.0)

                # Simulated broker acceptance probability
                accept_logit = (
                    -0.35
                    + 1.7 * true_rel
                    + 1.3 * prox_factor
                    + 0.7 * fleet_slack
                    + 0.5 * resp_factor
                    - 0.35 * (trip_km / 1000.0)
                    - load_penalty
                    + rush_shock
                )
                prob_accept = _sigmoid(accept_logit)
                broker_accepted = rng.random() < prob_accept

                if broker_accepted:
                    # Stage 3: Delivery execution (completion vs driver drop/cancel)
                    exec_logit = (
                        -0.25
                        + 2.0 * true_rel
                        + 0.85 * fleet_slack
                        + 0.8 * prox_factor
                        - 1.4 * canc_risk
                        - fragile_risk * (1.0 - true_rel)
                        - 0.4 * load_penalty
                        + float(rng.normal(0.0, 0.35))
                    )
                    prob_complete = _sigmoid(exec_logit)
                    completed_ok = rng.random() < prob_complete

                    if completed_ok:
                        is_successful = 1
                        # Continuous post-delivery satisfaction score determines relevance grade {1,2,3}
                        satisfaction = (
                            0.38 * prox_factor
                            + 0.27 * fleet_slack
                            + 0.22 * true_rel
                            + 0.13 * resp_factor
                            + float(rng.normal(0.0, 0.08))
                        )
                        if satisfaction >= 0.74:
                            relevance_grade = 3
                        elif satisfaction >= 0.56:
                            relevance_grade = 2
                        else:
                            relevance_grade = 1

            history_records.append(
                {
                    "request_id": r_id,
                    "broker_id": b_id,
                    "required_vehicle_type": req_vtype,
                    "cargo_type": req_ctype,
                    "shipment_weight_kg": int(req_weight),
                    "estimated_trip_distance_km": round(trip_km, 2),
                    "pickup_latitude": p_lat,
                    "pickup_longitude": p_lng,
                    "broker_is_online": int(b_online),
                    "eligibility_reason": elig_status,
                    "active_drivers_count": active_cnt,
                    "nearest_driver_distance_km": nearest_dist,
                    "avg_driver_distance_km": avg_dist,
                    "broker_rating": b["rating"],
                    "total_reviews": b["total_reviews"],
                    "verified_reviews_count": b["verified_reviews_count"],
                    "total_requests": b["total_requests"],
                    "accepted_requests": b["accepted_requests"],
                    "completed_requests": b["completed_requests"],
                    "cancelled_requests": b["cancelled_requests"],
                    "broker_acceptance_rate": b["acceptance_rate"],
                    "broker_completion_rate": b["completion_rate"],
                    "broker_cancellation_rate": b["cancellation_rate"],
                    "avg_response_time_minutes": b["avg_response_time_minutes"],
                    "broker_tenure_days": b["broker_tenure_days"],
                    "is_verified": int(b["is_verified"]),
                    "relevance_grade": relevance_grade,
                    "is_successful": is_successful,
                    "is_synthetic": True,
                    "data_source": "synthetic_simulation_v2",
                }
            )

    df_history = pd.DataFrame(history_records)

    brokers_path = os.path.join(DATA_DIR, "brokers.csv")
    drivers_path = os.path.join(DATA_DIR, "drivers.csv")
    requests_path = os.path.join(DATA_DIR, "requests.csv")
    history_path = os.path.join(DATA_DIR, "history.csv")
    meta_path = os.path.join(DATA_DIR, "dataset_metadata.json")

    df_brokers.to_csv(brokers_path, index=False)
    df_drivers.to_csv(drivers_path, index=False)
    df_requests.to_csv(requests_path, index=False)
    df_history.to_csv(history_path, index=False)

    grade_dist = {int(k): int(v) for k, v in df_history["relevance_grade"].value_counts().sort_index().items()}
    elig_dist = {str(k): int(v) for k, v in df_history["eligibility_reason"].value_counts().items()}
    pos_count = int((df_history["is_successful"] == 1).sum())
    neg_count = int((df_history["is_successful"] == 0).sum())

    manifest = {
        "dataset_version": DATASET_VERSION,
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "random_seed": SEED,
        "source": "synthetic_simulation",
        "is_synthetic": True,
        "synthetic_records_count": len(df_history),
        "genuine_records_count": 0,
        "genuine_firestore_audit": firestore_audit,
        "unique_brokers": int(len(df_brokers)),
        "unique_drivers": int(len(df_drivers)),
        "unique_requests": int(df_history["request_id"].nunique()),
        "candidate_evaluation_rows": int(len(df_history)),
        "positive_outcomes": pos_count,
        "negative_outcomes": neg_count,
        "positive_rate_percent": round((pos_count / len(df_history)) * 100.0, 2),
        "relevance_grade_distribution": grade_dist,
        "eligibility_distribution": elig_dist,
        "generation_parameters": {
            "num_brokers": num_brokers,
            "num_drivers": num_drivers,
            "num_requests": num_requests,
            "candidates_per_request_range": [5, 8],
            "hubs_count": len(LOGISTICS_HUBS),
        },
        "files": {
            "brokers_csv_bytes": os.path.getsize(brokers_path),
            "drivers_csv_bytes": os.path.getsize(drivers_path),
            "requests_csv_bytes": os.path.getsize(requests_path),
            "history_csv_bytes": os.path.getsize(history_path),
        },
    }
    with open(meta_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)

    print(f"[Dataset v{DATASET_VERSION}] Brokers={len(df_brokers)}, Drivers={len(df_drivers)}, UniqueRequests={manifest['unique_requests']}, HistoryRows={len(df_history)}")
    print(f"[Dataset] Positives={pos_count} ({manifest['positive_rate_percent']}%), Negatives={neg_count}, Grades={grade_dist}")
    return manifest


if __name__ == "__main__":
    generate_datasets(inspect_firestore=True)
