import React from 'react';
import { FlaskConical, Trophy, ShieldCheck } from 'lucide-react';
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

const formatCount = (val?: number | null): string => {
  if (val === null || val === undefined || Number.isNaN(Number(val))) return 'N/A';
  return Number(val).toLocaleString();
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
            Evaluation scores computed strictly on the held-out synthetic simulation test split.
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
    </div>
  );
};
