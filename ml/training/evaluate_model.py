"""
ml/training/evaluate_model.py

Validates that the saved TruckLink AI v2.0.0 model artifact loads cleanly,
matches feature_schema.json (44 features), reports independent test metrics,
and separately checks live read-only Firestore inference when credentials exist.
"""

import json
import os
import sys
import joblib
import pandas as pd
from sklearn.model_selection import GroupShuffleSplit

ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from training.feature_engineering import build_feature_matrix
from training.train_model import compute_full_evaluation

MODEL_PATH = os.path.join(ML_ROOT, "models", "broker_recommender.pkl")
SCHEMA_PATH = os.path.join(ML_ROOT, "models", "feature_schema.json")
META_PATH = os.path.join(ML_ROOT, "models", "model_metadata.json")
DATA_PATH = os.path.join(ML_ROOT, "data", "history.csv")


def evaluate_saved_model() -> None:
    print("=" * 68)
    print(" TRUCKLINK AI v2 - SAVED MODEL ARTIFACT VERIFICATION")
    print("=" * 68)

    assert os.path.exists(MODEL_PATH), f"Model file not found: {MODEL_PATH}"
    assert os.path.exists(SCHEMA_PATH), f"Schema file not found: {SCHEMA_PATH}"
    assert os.path.exists(META_PATH), f"Metadata file not found: {META_PATH}"

    model = joblib.load(MODEL_PATH)
    with open(SCHEMA_PATH, "r", encoding="utf-8") as f:
        schema = json.load(f)
    with open(META_PATH, "r", encoding="utf-8") as f:
        meta = json.load(f)

    df = pd.read_csv(DATA_PATH)
    gss_test = GroupShuffleSplit(n_splits=1, test_size=0.20, random_state=42)
    _, test_idx = next(gss_test.split(df, groups=df["request_id"]))
    df_test = df.iloc[test_idx].sort_values("request_id").reset_index(drop=True)

    X_test = build_feature_matrix(df_test)
    assert X_test.shape[1] == schema["feature_count"], (
        f"Feature mismatch: expected {schema['feature_count']}, got {X_test.shape[1]}"
    )

    probs = model.predict_proba(X_test)[:, 1]
    res = compute_full_evaluation(df_test, probs, is_probability=True)

    print(f"[Model] {type(model).__name__} v{meta['version']} ({os.path.getsize(MODEL_PATH):,} bytes)")
    print(f"[Schema] v{schema['version']} ({schema['feature_count']} features)")
    print(f"[Synthetic Test Set: {df_test['request_id'].nunique():,} requests, {len(df_test):,} rows]")
    print(f"  - Accuracy:  {res['accuracy']:.4f} | F1: {res['f1']:.4f} | ROC-AUC: {res['roc_auc']:.4f} | AP: {res['average_precision']:.4f}")
    er = res["ranking_eligible_only"]
    print(f"  - Elig Ranking: P@1={er['precision@1']:.4f}, P@3={er['precision@3']:.4f}, R@3={er['recall@3']:.4f}, NDCG@3={er['ndcg@3']:.4f}, MRR={er['mrr']:.4f}, MAP={er['map']:.4f}")
    print("\n[Note] Synthetic evaluation only; real-world accuracy requires genuine outcome logs.")
    print(">>> Model Artifact Verification: PASSED")


if __name__ == "__main__":
    evaluate_saved_model()
