"""
Regression tests for the AI audit fixes:
  ML-07  shipper-initiated outcomes are not labelled as broker failures
  ML-09  promotion needs an improvement larger than test-split noise
"""
from config.retraining_config import PromotionCriteria
from training.real_data_collector import derive_genuine_outcome_label
from training.retrain_pipeline import compare_and_decide_promotion


def test_shipper_cancellation_is_excluded_from_labels():
    assert derive_genuine_outcome_label({"status": "cancelled", "cancelled_by": "shipper"}) is None


def test_shipper_quote_rejection_is_excluded_from_labels():
    assert derive_genuine_outcome_label({"status": "rejected", "shipper_decision": "rejected"}) is None
    assert derive_genuine_outcome_label({"status": "rejected", "rejection_actor": "shipper"}) is None


def test_broker_rejection_still_counts_as_failure():
    assert derive_genuine_outcome_label({"status": "rejected"}) == (0, 0, "broker_rejected")


def test_completed_order_is_success():
    label = derive_genuine_outcome_label({"status": "completed"})
    assert label is not None and label[0] == 1


_GOOD = {"roc_auc": 0.80, "average_precision": 0.75, "precision": 0.7, "recall": 0.7, "f1": 0.7}


def _decide(cand, prod, n):
    return compare_and_decide_promotion(
        cand, prod,
        criteria=PromotionCriteria(),
        artifact_valid=True,
        artifact_validation_msg="ok",
        n_eval_rows=n,
    )


def test_small_win_on_small_test_split_is_rejected_as_noise():
    prod = dict(_GOOD)
    cand = {k: v + 0.03 for k, v in _GOOD.items()}  # ~+0.03 composite
    res = _decide(cand, prod, n=100)                 # noise floor 0.05
    assert res["approved"] is False
    assert res["required_composite_improvement"] == 0.05


def test_same_win_on_large_test_split_is_accepted():
    prod = dict(_GOOD)
    cand = {k: v + 0.03 for k, v in _GOOD.items()}
    res = _decide(cand, prod, n=2500)                # noise floor 0.01 -> 0.02 floor applies
    assert res["approved"] is True
    assert res["required_composite_improvement"] == 0.02
