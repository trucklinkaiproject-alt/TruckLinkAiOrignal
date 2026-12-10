"""
Reproducible model-selection and ranking-strategy evaluation.

    python -m training.model_selection_report        (run from ml/)

What it does
1. Loads the raw CSVs read-only and writes a data-quality summary (rows, missing
   values, duplicates, invalid values, genuine vs synthetic counts).
2. Algorithm selection on a CHRONOLOGICAL split of eligible candidates (older
   requests train, newer requests validate/test; no request in two splits):
   logistic regression baseline, random forest, histogram gradient boosting.
   Reports accuracy, precision, recall, F1, confusion matrix, ROC-AUC, PR-AUC,
   Brier score, expected calibration error and HitRate@1 / NDCG@1.
3. Ranking-strategy selection with the CURRENT production model (v001) on the
   requests v001 never trained on (its own held-out 20%, reproduced exactly):
   baselines (random, nearest driver, legacy 40/60 blend) and strategies
   A (ML only), B (ML + distance), C (ML + distance + broker performance).
   B/C weights are picked on the older half of those requests (validation) under
   the rule "distance weight >= every other weight", then reported once on the
   newer half (test).

Honesty notes written into the report
- Every row in ml/data is synthetic (is_synthetic=True). Its labels come from the
  simulation in generate_historical_dataset.py, which itself rewards proximity
  and reliability, so these numbers describe agreement with that simulation,
  NOT real-world accuracy. Real accuracy needs genuine Firestore outcomes.
- Hard eligibility filters run before ranking, so only eligible candidates are
  scored here, exactly like production.
"""
from __future__ import annotations

import itertools
import json
import os
import sys

os.environ.setdefault("LOKY_MAX_CPU_COUNT", str(os.cpu_count() or 1))
from datetime import datetime, timezone
from typing import Any, Callable, Dict, List, Tuple

import joblib
import numpy as np
import pandas as pd
from sklearn.ensemble import HistGradientBoostingClassifier, RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    average_precision_score,
    brier_score_loss,
    confusion_matrix,
    f1_score,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.model_selection import GroupShuffleSplit
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

ML_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from config.ranking_weights import DEFAULT_RANKING_WEIGHTS  # noqa: E402
from inference.ranking_strategy import (  # noqa: E402
    DEFAULT_HYBRID_WEIGHTS,
    score_candidates,
    validate_hybrid_weights,
)
from training.feature_engineering import (  # noqa: E402
    build_feature_matrix,
    compute_priority_component_scores,
    compute_weighted_priority_score,
)

DATA_DIR = os.path.join(ML_ROOT, "data")
REPORT_DIR = os.path.join(ML_ROOT, "reports")
SEED = 42


# ─────────────────────────────── data ────────────────────────────────────
def load_raw() -> Tuple[pd.DataFrame, pd.DataFrame]:
    hist = pd.read_csv(os.path.join(DATA_DIR, "history.csv"))
    req = pd.read_csv(os.path.join(DATA_DIR, "requests.csv"), usecols=["request_id", "created_at"])
    return hist, req


def data_quality(hist: pd.DataFrame, req: pd.DataFrame) -> Dict[str, Any]:
    syn = hist["is_synthetic"].astype(bool) if "is_synthetic" in hist else pd.Series(False, index=hist.index)
    dup_pairs = int(hist.duplicated(["request_id", "broker_id"]).sum())
    invalid = {
        "rating_outside_0_5": int(((hist["broker_rating"] < 0) | (hist["broker_rating"] > 5)).sum()),
        "rate_outside_0_100": int(
            sum(((hist[c] < 0) | (hist[c] > 100)).sum() for c in
                ["broker_completion_rate", "broker_cancellation_rate", "broker_acceptance_rate"])
        ),
        "negative_weight": int((hist["shipment_weight_kg"] < 0).sum()),
        "label_not_0_1": int((~hist["is_successful"].isin([0, 1])).sum()),
        "pickup_coords_out_of_range": int(
            ((hist["pickup_latitude"].abs() > 90) | (hist["pickup_longitude"].abs() > 180)).sum()
        ),
    }
    missing = {c: int(n) for c, n in hist.isna().sum().items() if n}
    elig = hist["eligibility_reason"].eq("eligible")
    return {
        "history_rows": int(len(hist)),
        "history_columns": int(hist.shape[1]),
        "unique_requests": int(hist["request_id"].nunique()),
        "unique_brokers": int(hist["broker_id"].nunique()),
        "requests_file_rows": int(len(req)),
        "synthetic_rows": int(syn.sum()),
        "genuine_rows": int((~syn).sum()),
        "missing_values_by_column": missing,
        "exact_duplicate_rows": int(hist.duplicated().sum()),
        "duplicate_request_broker_pairs": dup_pairs,
        "invalid_values": invalid,
        "eligible_candidate_rows": int(elig.sum()),
        "eligible_positive_rate": round(float(hist.loc[elig, "is_successful"].mean()), 4),
        "eligibility_reason_counts": hist["eligibility_reason"].value_counts().to_dict(),
        "requests_without_created_at": int(req["created_at"].isna().sum()),
    }


def eligible_with_time(hist: pd.DataFrame, req: pd.DataFrame) -> pd.DataFrame:
    df = hist[hist["eligibility_reason"].eq("eligible")].copy()
    df = df.drop_duplicates(["request_id", "broker_id"])
    df = df.merge(req, on="request_id", how="inner")
    df["created_at"] = pd.to_datetime(df["created_at"], utc=True, errors="coerce")
    return df.dropna(subset=["created_at"]).reset_index(drop=True)


def chronological_request_split(df: pd.DataFrame, fractions=(0.70, 0.15)) -> Dict[str, pd.DataFrame]:
    first = df.groupby("request_id")["created_at"].min().sort_values()
    n = len(first)
    a, b = int(n * fractions[0]), int(n * (fractions[0] + fractions[1]))
    ids = {"train": set(first.index[:a]), "validation": set(first.index[a:b]), "test": set(first.index[b:])}
    out = {k: df[df["request_id"].isin(v)].reset_index(drop=True) for k, v in ids.items()}
    assert not (ids["train"] & ids["test"]) and not (ids["train"] & ids["validation"])
    return out


# ───────────────────────────── metrics ───────────────────────────────────
def expected_calibration_error(y: np.ndarray, p: np.ndarray, bins: int = 10) -> Tuple[float, List[Dict[str, Any]]]:
    edges = np.linspace(0, 1, bins + 1)
    idx = np.clip(np.digitize(p, edges[1:-1]), 0, bins - 1)
    ece, table = 0.0, []
    for b in range(bins):
        m = idx == b
        if not m.any():
            continue
        conf, acc = float(p[m].mean()), float(y[m].mean())
        ece += m.mean() * abs(conf - acc)
        table.append({"bin": f"{edges[b]:.1f}-{edges[b+1]:.1f}", "n": int(m.sum()),
                      "mean_predicted": round(conf, 4), "observed_rate": round(acc, 4)})
    return round(float(ece), 4), table


def classification_metrics(y: np.ndarray, p: np.ndarray, threshold: float = 0.5) -> Dict[str, Any]:
    pred = (p >= threshold).astype(int)
    ece, table = expected_calibration_error(y, p)
    return {
        "n": int(len(y)),
        "positive_rate": round(float(y.mean()), 4),
        "accuracy": round(float(accuracy_score(y, pred)), 4),
        "precision": round(float(precision_score(y, pred, zero_division=0)), 4),
        "recall": round(float(recall_score(y, pred, zero_division=0)), 4),
        "f1": round(float(f1_score(y, pred, zero_division=0)), 4),
        "roc_auc": round(float(roc_auc_score(y, p)), 4) if len(set(y)) > 1 else None,
        "pr_auc": round(float(average_precision_score(y, p)), 4) if len(set(y)) > 1 else None,
        "brier_score": round(float(brier_score_loss(y, p)), 4),
        "expected_calibration_error": ece,
        "calibration_table": table,
        "confusion_matrix_[[tn,fp],[fn,tp]]": confusion_matrix(y, pred, labels=[0, 1]).tolist(),
    }


def ranking_metrics(df: pd.DataFrame, scores: np.ndarray) -> Dict[str, Any]:
    """Top-1 metrics over requests with >= 2 eligible candidates."""
    work = df[["request_id", "is_successful", "relevance_grade", "nearest_driver_distance_km"]].copy()
    work["score"] = scores
    hits, ndcg, nearest_hits, extra_km, n = 0, 0.0, 0, 0.0, 0
    for _, g in work.groupby("request_id", sort=False):
        if len(g) < 2:
            continue
        n += 1
        top = g.loc[g["score"].idxmax()]
        hits += int(top["is_successful"])
        ideal = g["relevance_grade"].max()
        ndcg += (2 ** top["relevance_grade"] - 1) / (2 ** ideal - 1) if ideal > 0 else 1.0
        dmin = g["nearest_driver_distance_km"].min()
        nearest_hits += int(top["nearest_driver_distance_km"] <= dmin + 1e-9)
        extra_km += float(top["nearest_driver_distance_km"] - dmin)
    if n == 0:
        return {"evaluated_requests": 0}
    return {
        "evaluated_requests": n,
        "hit_rate@1": round(hits / n, 4),
        "ndcg@1": round(float(ndcg) / n, 4),
        "top1_is_nearest_driver_rate": round(nearest_hits / n, 4),
        "mean_extra_km_vs_nearest": round(extra_km / n, 2),
    }


# ───────────────────────── algorithm selection ───────────────────────────
def compare_algorithms(splits: Dict[str, pd.DataFrame]) -> Dict[str, Any]:
    tr, va, te = splits["train"], splits["validation"], splits["test"]
    Xtr, Xva, Xte = (build_feature_matrix(d) for d in (tr, va, te))
    ytr, yva, yte = (d["is_successful"].to_numpy(int) for d in (tr, va, te))
    candidates: Dict[str, Callable[[], Any]] = {
        "LogisticRegression (baseline)": lambda: make_pipeline(
            StandardScaler(), LogisticRegression(max_iter=2000, random_state=SEED)),
        "RandomForest": lambda: RandomForestClassifier(
            n_estimators=300, max_depth=12, min_samples_leaf=5, n_jobs=-1, random_state=SEED),
        "HistGradientBoosting": lambda: HistGradientBoostingClassifier(
            max_iter=250, max_depth=6, learning_rate=0.05, min_samples_leaf=25,
            l2_regularization=2.0, random_state=SEED),
    }
    results, fitted = {}, {}
    for name, make in candidates.items():
        model = make().fit(Xtr, ytr)
        fitted[name] = model
        pva = model.predict_proba(Xva)[:, 1]
        results[name] = {
            "validation": {**classification_metrics(yva, pva), **ranking_metrics(va, pva)},
        }
    best = max(results, key=lambda k: (results[k]["validation"]["pr_auc"] or 0,
                                       results[k]["validation"]["roc_auc"] or 0))
    pte = fitted[best].predict_proba(Xte)[:, 1]
    test = {**classification_metrics(yte, pte), **ranking_metrics(te, pte)}
    base_rate = np.full(len(yte), ytr.mean())
    breakdown = {}
    for vt, g in te.assign(p=pte).groupby("required_vehicle_type"):
        if len(g) >= 200 and g["is_successful"].nunique() == 2:
            breakdown[vt] = {"n": int(len(g)), "roc_auc": round(float(roc_auc_score(g["is_successful"], g["p"])), 4)}
    hist_bins = pd.cut(te["total_requests"], [-1, 0, 10, 50, 10**9], labels=["0", "1-10", "11-50", "50+"])
    by_history = {}
    for b, g in te.assign(p=pte, b=hist_bins).groupby("b", observed=True):
        if len(g) >= 100 and g["is_successful"].nunique() == 2:
            by_history[str(b)] = {"n": int(len(g)), "roc_auc": round(float(roc_auc_score(g["is_successful"], g["p"])), 4)}
    return {
        "split": {k: {"rows": int(len(v)), "requests": int(v["request_id"].nunique()),
                      "from": str(v["created_at"].min()), "to": str(v["created_at"].max())}
                  for k, v in splits.items()},
        "selection_rule": "highest validation PR-AUC (ties: ROC-AUC); test set touched once",
        "candidates": results,
        "selected_algorithm": best,
        "selected_test_metrics": test,
        "constant_base_rate_baseline_test": {
            "brier_score": round(float(brier_score_loss(yte, base_rate)), 4),
            "accuracy_always_predict_success": round(float(yte.mean()), 4),
        },
        "selected_test_roc_auc_by_vehicle_type": breakdown,
        "selected_test_roc_auc_by_broker_history_size": by_history,
    }


# ──────────────────────── ranking strategy selection ─────────────────────
def v001_holdout(hist: pd.DataFrame, req: pd.DataFrame) -> pd.DataFrame:
    """Rows of requests the production model v001 never saw (its own test split)."""
    gss = GroupShuffleSplit(n_splits=1, test_size=0.20, random_state=42)
    _, test_idx = next(gss.split(hist, groups=hist["request_id"]))
    held = set(hist.iloc[test_idx]["request_id"])
    elig = eligible_with_time(hist, req)
    return elig[elig["request_id"].isin(held)].reset_index(drop=True)


def evaluate_strategies(model: Any, df: pd.DataFrame) -> Dict[str, Any]:
    first = df.groupby("request_id")["created_at"].min().sort_values()
    half = len(first) // 2
    val = df[df["request_id"].isin(set(first.index[:half]))].reset_index(drop=True)
    test = df[df["request_id"].isin(set(first.index[half:]))].reset_index(drop=True)

    def prep(d: pd.DataFrame):
        comp = compute_priority_component_scores(d)
        p = model.predict_proba(build_feature_matrix(d))[:, 1]
        legacy = compute_weighted_priority_score(comp, DEFAULT_RANKING_WEIGHTS)
        return comp, p, legacy

    cv, pv, lv = prep(val)
    ct, pt, lt = prep(test)
    rng = np.random.default_rng(SEED)

    # B: distance weight in [0.5, 0.9]
    grid_b = [{"distance": round(float(d), 2), "ml_success_probability": round(1 - float(d), 2)}
              for d in np.arange(0.55, 0.91, 0.05)]
    # C: coarse simplex grid, distance must stay the largest weight
    grid_c = []
    for d, m, c, r in itertools.product([0.25, 0.30, 0.35, 0.40, 0.50], [0.10, 0.20, 0.25, 0.30],
                                        [0.05, 0.10, 0.15], [0.05, 0.10, 0.15]):
        x = round(1 - d - m - c - r, 2)
        cand = {"distance": d, "ml_success_probability": m, "completion_rate": c,
                "rating_reviews": r, "cancellation_rate": x}
        if x < 0.05:
            continue
        try:
            validate_hybrid_weights(cand, "ml_distance_performance")
        except ValueError:
            continue
        grid_c.append(cand)

    def pick(strategy: str, grid: List[Dict[str, float]]):
        scored = []
        for w in grid:
            m = ranking_metrics(val, score_candidates(strategy, pv, cv, w))
            scored.append((m["hit_rate@1"], m["ndcg@1"], w))
        scored.sort(key=lambda t: (t[0], t[1]), reverse=True)
        return scored[0][2], len(grid)

    best_b, nb = pick("ml_distance", grid_b)
    best_c, nc = pick("ml_distance_performance", grid_c)

    def both(fn: Callable[[pd.DataFrame, np.ndarray, pd.DataFrame, np.ndarray], np.ndarray]):
        return {"validation": ranking_metrics(val, fn(cv, pv, val, lv)),
                "test": ranking_metrics(test, fn(ct, pt, test, lt))}

    out = {
        "data": "eligible candidates of requests v001 never trained on; validation = older half, test = newer half",
        "requests": {"validation": int(val["request_id"].nunique()), "test": int(test["request_id"].nunique())},
        "baseline_random": both(lambda c, p, d, l: rng.random(len(d))),
        "baseline_nearest_driver": both(lambda c, p, d, l: c["distance_score"].to_numpy(float)
                                        - 1e-6 * d["nearest_driver_distance_km"].to_numpy(float)),
        "baseline_legacy_blend_0.4ml_0.6priority": both(
            lambda c, p, d, l: score_candidates("legacy_blend", p, c, legacy_priority_score=l)),
        "A_ml_only": both(lambda c, p, d, l: score_candidates("ml_only", p, c)),
        "B_ml_distance": {**both(lambda c, p, d, l: score_candidates("ml_distance", p, c, best_b)),
                          "selected_weights": best_b, "grid_size": nb},
        "C_ml_distance_performance": {**both(lambda c, p, d, l: score_candidates("ml_distance_performance", p, c, best_c)),
                                      "selected_weights": best_c, "grid_size": nc},
    }
    return out


# ─────────────────────────────── main ────────────────────────────────────
def main() -> Dict[str, Any]:
    hist, req = load_raw()
    report: Dict[str, Any] = {
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "data_is_synthetic": bool(hist["is_synthetic"].all()),
        "honesty_note": (
            "All rows are synthetic. Labels come from a simulation that itself rewards proximity "
            "and reliability, so these figures measure agreement with that simulation, not "
            "real-world accuracy. Genuine outcome logs are required for real accuracy."
        ),
        "data_quality": data_quality(hist, req),
    }
    elig = eligible_with_time(hist, req)
    report["algorithm_selection"] = compare_algorithms(chronological_request_split(elig))

    model = joblib.load(os.path.join(ML_ROOT, "models", "broker_recommender.pkl"))
    report["ranking_strategy_selection"] = evaluate_strategies(model, v001_holdout(hist, req))
    chosen = report["ranking_strategy_selection"]["C_ml_distance_performance"]["selected_weights"]
    report["shipped_defaults_match_validation"] = chosen == DEFAULT_HYBRID_WEIGHTS

    os.makedirs(REPORT_DIR, exist_ok=True)
    with open(os.path.join(REPORT_DIR, "model_selection_report.json"), "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2, default=str)
    write_markdown(report)
    return report


def write_markdown(r: Dict[str, Any]) -> None:
    a, s, q = r["algorithm_selection"], r["ranking_strategy_selection"], r["data_quality"]
    t = a["selected_test_metrics"]
    L = [
        "# Model selection & ranking evaluation", "",
        f"Generated: {r['generated_at_utc']}  ", "Reproduce: `cd ml && python -m training.model_selection_report`", "",
        f"> **{r['honesty_note']}**", "",
        "## Data", "",
        f"- History rows: {q['history_rows']:,} ({q['synthetic_rows']:,} synthetic, {q['genuine_rows']:,} genuine)",
        f"- Requests: {q['unique_requests']:,}; brokers: {q['unique_brokers']:,}",
        f"- Eligible candidate rows (what production scores): {q['eligible_candidate_rows']:,}, "
        f"success rate {q['eligible_positive_rate']:.1%}",
        f"- Exact duplicates: {q['exact_duplicate_rows']}; duplicate request/broker pairs: {q['duplicate_request_broker_pairs']}",
        f"- Missing values: {q['missing_values_by_column'] or 'none'}; invalid values: {q['invalid_values']}", "",
        "## Algorithm selection (chronological split, eligible candidates)", "",
        "| Split | Rows | Requests | From | To |", "|---|---|---|---|---|",
    ]
    for k, v in a["split"].items():
        L.append(f"| {k} | {v['rows']:,} | {v['requests']:,} | {v['from'][:10]} | {v['to'][:10]} |")
    L += ["", "| Model (validation) | ROC-AUC | PR-AUC | F1 | Brier | ECE | HitRate@1 |", "|---|---|---|---|---|---|---|"]
    for k, v in a["candidates"].items():
        m = v["validation"]
        L.append(f"| {k} | {m['roc_auc']} | {m['pr_auc']} | {m['f1']} | {m['brier_score']} | "
                 f"{m['expected_calibration_error']} | {m.get('hit_rate@1')} |")
    L += ["", f"Selected by rule ({a['selection_rule']}): **{a['selected_algorithm']}**. Test (touched once): "
          f"accuracy {t['accuracy']}, precision {t['precision']}, recall {t['recall']}, F1 {t['f1']}, "
          f"ROC-AUC {t['roc_auc']}, PR-AUC {t['pr_auc']}, Brier {t['brier_score']} "
          f"(constant base-rate Brier {a['constant_base_rate_baseline_test']['brier_score']}), "
          f"ECE {t['expected_calibration_error']}, confusion matrix {t['confusion_matrix_[[tn,fp],[fn,tp]]']}.", "",
          "## Ranking strategy (production model v001, its untouched held-out requests)", "",
          f"Validation requests: {s['requests']['validation']}, test requests: {s['requests']['test']} "
          "(only requests with 2+ eligible brokers are ranked).", "",
          "| Strategy | Val HitRate@1 | Test HitRate@1 | Test NDCG@1 | Test top-1 = nearest | Test extra km vs nearest | Weights |",
          "|---|---|---|---|---|---|---|"]
    for k, v in s.items():
        if isinstance(v, dict) and isinstance(v.get("test"), dict):
            L.append(f"| {k} | {v['validation'].get('hit_rate@1')} | {v['test'].get('hit_rate@1')} | "
                     f"{v['test'].get('ndcg@1')} | {v['test'].get('top1_is_nearest_driver_rate')} | "
                     f"{v['test'].get('mean_extra_km_vs_nearest')} | {v.get('selected_weights', '')} |")
    L += ["", "HitRate@1 = share of requests where the top-ranked broker's outcome was successful. "
          "With ~800 test requests one standard error is about 1.2 points, so differences smaller "
          "than ~2.5 points are not meaningful.", ""]
    with open(os.path.join(REPORT_DIR, "model_selection_report.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(L))


if __name__ == "__main__":
    r = main()
    a = r["algorithm_selection"]
    print("Selected algorithm:", a["selected_algorithm"])
    print(json.dumps({k: v["validation"]["pr_auc"] for k, v in a["candidates"].items()}, indent=1))
    t = a["selected_test_metrics"]
    print("Test:", {k: t[k] for k in ("accuracy", "precision", "recall", "f1", "roc_auc", "pr_auc",
                                     "brier_score", "expected_calibration_error", "hit_rate@1", "ndcg@1")})
    for k, v in r["ranking_strategy_selection"].items():
        if isinstance(v, dict) and isinstance(v.get("test"), dict):
            print(f"{k:45s} test {v['test']}  {v.get('selected_weights', '')}")
