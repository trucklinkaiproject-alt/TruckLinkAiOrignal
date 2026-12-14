import React from 'react';
import { FlaskConical, Info, Layers, Trophy, ShieldCheck } from 'lucide-react';
import {
  MlModelEvaluationSummary,
  MlPipelineMetrics,
} from '../../services/adminApiService';
import { Badge } from '../common/Badge';

interface Props {
  evaluation?: MlModelEvaluationSummary | null;
  loading?: boolean;
}

const formatPercent = (val?: number | null): string => {
  if (val === null || val === undefined || Number.isNaN(Number(val))) return 'N/A';
  return `${(Number(val) * 100).toFixed(2)}%`;
};

const formatMeanStd = (mean?: number | null, std?: number | null): string => {
  if (mean === null || mean === undefined || Number.isNaN(Number(mean))) return 'N/A';
  const m = `${(Number(mean) * 100).toFixed(2)}%`;
  if (std === null || std === undefined || Number.isNaN(Number(std))) return m;
  return `${m} ± ${(Number(std) * 100).toFixed(2)}%`;
};

const formatCount = (val?: number | null): string => {
  if (val === null || val === undefined || Number.isNaN(Number(val))) return 'N/A';
  return Number(val).toLocaleString();
};

const formatSplitPair = (reqs?: number | null, rows?: number | null): string => {
  if ((reqs === null || reqs === undefined) && (rows === null || rows === undefined)) {
    return 'N/A';
  }
  const rText = reqs !== null && reqs !== undefined ? `${Number(reqs).toLocaleString()} requests` : 'N/A requests';
  const rowText = rows !== null && rows !== undefined ? `${Number(rows).toLocaleString()} rows` : 'N/A rows';
  return `${rText} • ${rowText}`;
};

const formatUtcAndLocal = (iso?: string | null): { utc: string; local: string } => {
  if (!iso) return { utc: 'N/A', local: '' };
  try {
    const dt = new Date(iso);
    if (Number.isNaN(dt.getTime())) return { utc: iso, local: '' };
    const utc = dt.toISOString().replace('T', ' ').slice(0, 19) + ' UTC';
    const local = `${dt.toLocaleString()} (Local)`;
    return { utc, local };
  } catch {
    return { utc: iso, local: '' };
  }
};

export const SyntheticEvaluationSection: React.FC<Props> = ({ evaluation, loading }) => {
  const m: MlPipelineMetrics = evaluation?.metrics ?? {};
  const prAuc = m.pr_auc ?? m.average_precision ?? null;
  const threshold = evaluation?.classification_threshold ?? (evaluation?.has_metrics ? 0.5 : null);

  // Category A: 6 Core Classification Metrics (Held-Out Synthetic Test Split)
  const classificationMetrics: Array<{ label: string; value: string; hint: string }> = [
    {
      label: 'ROC-AUC',
      value: formatPercent(m.roc_auc),
      hint: 'Threshold-independent probability ranking separation (AUC-ROC) on held-out synthetic test split',
    },
    {
      label: 'PR-AUC (AP)',
      value: formatPercent(prAuc),
      hint: 'Area under Precision-Recall curve / Average Precision across synthetic test probabilities',
    },
    {
      label: 'Accuracy',
      value: formatPercent(m.accuracy),
      hint: `Classification accuracy at threshold ${threshold ?? 0.5}`,
    },
    {
      label: 'Precision',
      value: formatPercent(m.precision),
      hint: `Positive predictive value at threshold ${threshold ?? 0.5}`,
    },
    {
      label: 'Recall',
      value: formatPercent(m.recall),
      hint: `True positive rate / sensitivity at threshold ${threshold ?? 0.5}`,
    },
    {
      label: 'F1 Score',
      value: formatPercent(m.f1),
      hint: `Harmonic mean of Precision and Recall at threshold ${threshold ?? 0.5}`,
    },
  ];

  // Category B: 4 Core Broker Ranking Metrics (Eligible Candidate Groups Only)
  const rankingMetrics: Array<{ label: string; value: string; hint: string }> = [
    {
      label: 'Precision@1',
      value: formatPercent(m['precision@1']),
      hint: 'Fraction of shipment requests whose Top-1 recommended eligible broker fulfilled the order',
    },
    {
      label: 'NDCG@3',
      value: formatPercent(m['ndcg@3']),
      hint: 'Normalized Discounted Cumulative Gain @ 3 using multi-grade fulfillment relevance {0,1,2,3}',
    },
    {
      label: 'MRR',
      value: formatPercent(m.mrr),
      hint: 'Mean Reciprocal Rank of the first successful eligible broker across test requests',
    },
    {
      label: 'MAP',
      value: formatPercent(m.map),
      hint: 'Mean Average Precision across eligible broker candidate lists per request',
    },
  ];

  const cm = Array.isArray(m.confusion_matrix) && m.confusion_matrix.length === 2 ? m.confusion_matrix : null;
  const cv = evaluation?.cross_validation;
  const folds = Array.isArray(cv?.folds) ? cv.folds : [];

  const splits = evaluation?.splits || {};
  const testRequests = evaluation?.evaluated_requests_count ?? splits.test_requests ?? null;
  const testSamples = evaluation?.evaluated_records_count ?? splits.test_samples ?? null;

  const trainedTs = formatUtcAndLocal(evaluation?.trained_at_utc);
  const evaluatedTs = formatUtcAndLocal(evaluation?.evaluated_at_utc);

  return (
    <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-6">
      {/* Header */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3">
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <FlaskConical className="w-5 h-5 text-purple-400" />
            <h3 className="text-base font-bold text-white">Synthetic Model Evaluation</h3>
            <Badge variant="purple" size="sm">
              Synthetic Dataset
            </Badge>
            {evaluation?.version_id && (
              <Badge variant="info" size="sm">
                Active Model: {evaluation.version_id} ({evaluation.model_version ? `v${evaluation.model_version}` : 'baseline'})
              </Badge>
            )}
            {evaluation && evaluation.is_active_model === false && (
              <Badge variant="neutral" size="sm">
                Archived Synthetic Baseline
              </Badge>
            )}
          </div>
          <p className="text-xs text-slate-400 mt-1">
            Evaluation scores computed strictly on the held-out synthetic simulation test split and Dev 5-fold CV.
            Strictly separated from real-world outcomes.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2 text-[11px] text-slate-300">
          <div className="px-3 py-1.5 rounded-xl bg-slate-950 border border-slate-800">
            <span className="text-slate-400">Algorithm: </span>
            <span className="font-semibold text-white">
              {loading ? '...' : evaluation?.model_type || 'N/A'}
            </span>
          </div>
          <div className="px-3 py-1.5 rounded-xl bg-slate-950 border border-slate-800">
            <span className="text-slate-400">Threshold: </span>
            <span className="font-mono font-semibold text-white">
              {loading ? '...' : threshold !== null ? threshold.toFixed(2) : 'N/A'}
            </span>
          </div>
        </div>
      </div>

      {/* Category A: Classification Performance */}
      <div className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <ShieldCheck className="w-4 h-4 text-sky-400" />
            <h4 className="text-xs font-bold uppercase tracking-wider text-slate-200">
              A. Classification Performance (Held-Out Synthetic Test Split)
            </h4>
          </div>
          <span className="text-[11px] text-slate-400">
            Probabilities for ROC-AUC & PR-AUC • Cutoff {threshold !== null ? threshold.toFixed(2) : '0.50'} for Accuracy/P/R/F1
          </span>
        </div>

        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3">
          {classificationMetrics.map((item) => (
            <div
              key={item.label}
              title={item.hint}
              className="p-3.5 rounded-xl bg-slate-950 border border-slate-800"
            >
              <span className="text-[11px] text-slate-400 block truncate">{item.label}</span>
              <p
                className={`font-mono font-bold text-lg mt-1 ${
                  item.value === 'N/A' ? 'text-slate-500' : 'text-white'
                }`}
              >
                {loading ? '...' : item.value}
              </p>
            </div>
          ))}
        </div>

        {cm && (
          <div className="p-3 rounded-xl bg-slate-950/70 border border-slate-800/80 flex flex-wrap items-center justify-between gap-3 text-[11px] text-slate-300">
            <span className="font-semibold text-slate-400">Test Confusion Matrix (t = {threshold?.toFixed(2) ?? '0.50'}):</span>
            <div className="flex flex-wrap items-center gap-4 font-mono">
              <span>TN: <strong className="text-emerald-300">{formatCount(cm[0]?.[0])}</strong></span>
              <span>FP: <strong className="text-amber-300">{formatCount(cm[0]?.[1])}</strong></span>
              <span>FN: <strong className="text-rose-300">{formatCount(cm[1]?.[0])}</strong></span>
              <span>TP: <strong className="text-sky-300">{formatCount(cm[1]?.[1])}</strong></span>
            </div>
          </div>
        )}
      </div>

      {/* Category B: Broker Ranking Performance */}
      <div className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <Trophy className="w-4 h-4 text-emerald-400" />
            <h4 className="text-xs font-bold uppercase tracking-wider text-slate-200">
              B. Broker Ranking Performance (Eligible Shipment Candidate Groups)
            </h4>
          </div>
          <span className="text-[11px] text-slate-400">
            Grouped strictly by request_id • Online brokers with available GPS-valid drivers only
          </span>
        </div>

        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          {rankingMetrics.map((item) => (
            <div
              key={item.label}
              title={item.hint}
              className="p-3.5 rounded-xl bg-slate-950 border border-slate-800"
            >
              <span className="text-[11px] text-slate-400 block truncate">{item.label}</span>
              <p
                className={`font-mono font-bold text-lg mt-1 ${
                  item.value === 'N/A' ? 'text-slate-500' : 'text-emerald-300'
                }`}
              >
                {loading ? '...' : item.value}
              </p>
            </div>
          ))}
        </div>

        <p className="text-[11px] text-slate-500">
          Redundant or near-saturated cards (NDCG@1 alongside binary Precision@1, and Top-3 Hit Rate / P@3 / R@3 for a Top-1 dispatcher) are intentionally excluded so every displayed metric carries distinct ranking signal.
        </p>
      </div>

      {/* Category C: Validation & Dataset Information */}
      <div className="space-y-4 pt-2 border-t border-slate-800/80">
        <div className="flex items-center gap-2">
          <Layers className="w-4 h-4 text-purple-400" />
          <h4 className="text-xs font-bold uppercase tracking-wider text-slate-200">
            C. Validation & Dataset Information (Separate From Test Scores)
          </h4>
        </div>

        <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
          {/* Dataset & Split Information */}
          <div className="p-4 rounded-xl bg-slate-950 border border-slate-800 space-y-3 text-xs">
            <div className="flex items-center justify-between">
              <span className="font-bold text-white">Dataset & Split Provenance</span>
              <Badge variant="purple" size="sm">Synthetic Only</Badge>
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-[11px]">
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Dataset Source & Version</span>
                <span className="text-white font-semibold mt-0.5 block">
                  {evaluation?.dataset_source || 'synthetic_simulation'} (v{evaluation?.dataset_version || 'N/A'})
                </span>
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Total Synthetic Dataset</span>
                <span className="text-white font-mono font-semibold mt-0.5 block">
                  {loading ? '...' : formatSplitPair(evaluation?.unique_requests_total, evaluation?.candidate_rows_total)}
                </span>
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Training Split (65%)</span>
                <span className="text-slate-200 font-mono font-semibold mt-0.5 block">
                  {loading ? '...' : formatSplitPair(splits.train_requests, splits.train_samples)}
                </span>
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Validation Split (15%)</span>
                <span className="text-slate-200 font-mono font-semibold mt-0.5 block">
                  {loading ? '...' : formatSplitPair(splits.validation_requests, splits.validation_samples)}
                </span>
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Held-Out Test Split (20%)</span>
                <span className="text-white font-mono font-semibold mt-0.5 block">
                  {loading ? '...' : formatSplitPair(testRequests, testSamples)}
                </span>
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Eligible Ranking Groups (Test)</span>
                <span className="text-white font-mono font-semibold mt-0.5 block">
                  {loading ? '...' : `${formatCount(m.evaluated_request_groups)} groups`}
                </span>
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Trained At</span>
                <span className="text-slate-200 font-mono text-[10.5px] font-semibold mt-0.5 block">
                  {loading ? '...' : trainedTs.utc}
                </span>
                {trainedTs.local && (
                  <span className="text-slate-400 text-[10px] block mt-0.5">{trainedTs.local}</span>
                )}
              </div>
              <div className="p-2.5 rounded-lg bg-slate-900/70 border border-slate-800/70">
                <span className="text-slate-400 block">Evaluated At</span>
                <span className="text-white font-mono text-[10.5px] font-semibold mt-0.5 block">
                  {loading ? '...' : evaluatedTs.utc}
                </span>
                {evaluatedTs.local && (
                  <span className="text-slate-400 text-[10px] block mt-0.5">{evaluatedTs.local}</span>
                )}
              </div>
            </div>
          </div>

          {/* 5-Fold Cross-Validation Block */}
          <div className="p-4 rounded-xl bg-slate-950 border border-slate-800 space-y-3 text-xs">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <span className="font-bold text-white block">
                  {cv?.n_splits || 5}-Fold Grouped Cross-Validation (Dev Set)
                </span>
                <span className="text-[11px] text-slate-400">
                  {cv?.strategy || 'GroupKFold grouped by request_id across Train+Val'}
                  {cv?.cv_requests ? ` • ${formatCount(cv.cv_requests)} reqs` : ''}
                  {cv?.cv_samples ? ` / ${formatCount(cv.cv_samples)} rows` : ''}
                </span>
              </div>
              {evaluation?.version_id && (
                <Badge variant="info" size="sm">
                  Version: {evaluation.version_id}
                </Badge>
              )}
            </div>

            {cv ? (
              <>
                <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-[11px]">
                  {[
                    ['CV ROC-AUC', formatMeanStd(cv.roc_auc_mean, cv.roc_auc_std)],
                    ['CV PR-AUC', formatMeanStd(cv.pr_auc_mean, cv.pr_auc_std)],
                    ['CV Accuracy', formatMeanStd(cv.accuracy_mean, cv.accuracy_std)],
                    ['CV F1 Score', formatMeanStd(cv.f1_mean, cv.f1_std)],
                    ['CV Precision@1', formatMeanStd(cv['precision@1_mean'], cv['precision@1_std'])],
                    ['CV NDCG@3', formatMeanStd(cv['ndcg@3_mean'], cv['ndcg@3_std'])],
                    ['CV MRR', formatMeanStd(cv.mrr_mean, cv.mrr_std)],
                    ['CV MAP', formatMeanStd(cv.map_mean, cv.map_std)],
                  ].map(([label, value]) => (
                    <div key={String(label)} className="p-2 rounded-lg bg-slate-900/70 border border-slate-800/70">
                      <span className="text-slate-400 block text-[10px]">{label}</span>
                      <span className="font-mono font-semibold text-white mt-0.5 block">{value}</span>
                    </div>
                  ))}
                </div>

                {folds.length > 0 ? (
                  <div className="overflow-x-auto pt-1">
                    <table className="w-full text-[11px] text-left text-slate-300 font-mono">
                      <thead className="bg-slate-900 text-slate-400 border-b border-slate-800">
                        <tr>
                          <th className="py-1.5 px-2">Fold</th>
                          <th className="py-1.5 px-2">ROC-AUC</th>
                          <th className="py-1.5 px-2">PR-AUC</th>
                          <th className="py-1.5 px-2">Acc</th>
                          <th className="py-1.5 px-2">F1</th>
                          <th className="py-1.5 px-2">P@1</th>
                          <th className="py-1.5 px-2">NDCG@3</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-800/60">
                        {folds.map((f) => (
                          <tr key={f.fold}>
                            <td className="py-1.5 px-2 text-white">#{f.fold}</td>
                            <td className="py-1.5 px-2">{formatPercent(f.roc_auc)}</td>
                            <td className="py-1.5 px-2">{formatPercent(f.average_precision)}</td>
                            <td className="py-1.5 px-2">{formatPercent(f.accuracy)}</td>
                            <td className="py-1.5 px-2">{formatPercent(f.f1)}</td>
                            <td className="py-1.5 px-2">{formatPercent(f['elig_precision@1'])}</td>
                            <td className="py-1.5 px-2">{formatPercent(f['elig_ndcg@3'])}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                ) : (
                  <p className="text-[11px] text-slate-400">
                    Summary mean ± std loaded; individual fold rows are not stored in this endpoint payload.
                  </p>
                )}
              </>
            ) : (
              <div className="p-3 rounded-lg bg-slate-900/70 border border-slate-800/70 text-[11px] text-slate-400 flex items-center gap-2">
                <Info className="w-4 h-4 shrink-0 text-slate-500" />
                <span>Cross-validation fold metrics are not included in the connected API response yet.</span>
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
