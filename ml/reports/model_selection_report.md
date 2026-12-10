# Model selection & ranking evaluation

Generated: 2026-12-10T21:25:06.133398+00:00  
Reproduce: `cd ml && python -m training.model_selection_report`

> **All rows are synthetic. Labels come from a simulation that itself rewards proximity and reliability, so these figures measure agreement with that simulation, not real-world accuracy. Genuine outcome logs are required for real accuracy.**

## Data

- History rows: 81,126 (81,126 synthetic, 0 genuine)
- Requests: 12,500; brokers: 300
- Eligible candidate rows (what production scores): 26,525, success rate 77.1%
- Exact duplicates: 0; duplicate request/broker pairs: 0
- Missing values: none; invalid values: {'rating_outside_0_5': 0, 'rate_outside_0_100': 0, 'negative_weight': 0, 'label_not_0_1': 0, 'pickup_coords_out_of_range': 0}

## Algorithm selection (chronological split, eligible candidates)

| Split | Rows | Requests | From | To |
|---|---|---|---|---|
| train | 18,524 | 8,077 | 2026-01-01 | 2026-03-15 |
| validation | 4,017 | 1,732 | 2026-03-15 | 2026-03-30 |
| test | 3,984 | 1,731 | 2026-03-30 | 2026-04-15 |

| Model (validation) | ROC-AUC | PR-AUC | F1 | Brier | ECE | HitRate@1 |
|---|---|---|---|---|---|---|
| LogisticRegression (baseline) | 0.6733 | 0.8563 | 0.8716 | 0.1638 | 0.0062 | 0.8522 |
| RandomForest | 0.6643 | 0.8483 | 0.8688 | 0.1655 | 0.0119 | 0.8413 |
| HistGradientBoosting | 0.6737 | 0.8553 | 0.8709 | 0.1642 | 0.01 | 0.8483 |

Selected by rule (highest validation PR-AUC (ties: ROC-AUC); test set touched once): **LogisticRegression (baseline)**. Test (touched once): accuracy 0.7696, precision 0.7759, recall 0.9809, F1 0.8665, ROC-AUC 0.6687, PR-AUC 0.8449, Brier 0.1677 (constant base-rate Brier 0.1815), ECE 0.0172, confusion matrix [[88, 860], [58, 2978]].

## Ranking strategy (production model v001, its untouched held-out requests)

Validation requests: 1149, test requests: 1149 (only requests with 2+ eligible brokers are ranked).

| Strategy | Val HitRate@1 | Test HitRate@1 | Test NDCG@1 | Test top-1 = nearest | Test extra km vs nearest | Weights |
|---|---|---|---|---|---|---|
| baseline_random | 0.7913 | 0.7669 | 0.6266 | 0.4167 | 19.85 |  |
| baseline_nearest_driver | 0.8031 | 0.8213 | 0.7713 | 0.9795 | 0.02 |  |
| baseline_legacy_blend_0.4ml_0.6priority | 0.8384 | 0.837 | 0.8094 | 0.5978 | 8.03 |  |
| A_ml_only | 0.8373 | 0.8551 | 0.8249 | 0.5616 | 6.51 |  |
| B_ml_distance | 0.8278 | 0.8418 | 0.8093 | 0.8901 | 0.7 | {'distance': 0.55, 'ml_success_probability': 0.45} |
| C_ml_distance_performance | 0.8408 | 0.8478 | 0.8232 | 0.7271 | 3.39 | {'distance': 0.3, 'ml_success_probability': 0.25, 'completion_rate': 0.15, 'rating_reviews': 0.05, 'cancellation_rate': 0.25} |
| C_with_shipped_default_weights | 0.8325 | 0.8514 | 0.8211 | 0.7415 | 2.75 |  |

HitRate@1 = share of requests where the top-ranked broker's outcome was successful. With ~800 test requests one standard error is about 1.2 points, so differences smaller than ~2.5 points are not meaningful.
