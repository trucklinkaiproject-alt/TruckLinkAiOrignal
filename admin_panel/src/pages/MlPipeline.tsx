import React, { useCallback, useEffect, useState } from 'react';
import {
  BrainCircuit,
  RefreshCw,
  RotateCcw,
  CheckCircle2,
  XCircle,
  AlertTriangle,
  Database,
  Lock,
  Layers,
} from 'lucide-react';
import {
  adminApiService,
  AiDataStatsPayload,
  MlCrossValidationSummary,
  MlModelEvaluationSummary,
  MlPipelineMetrics,
  MlPipelineStatus,
  MlVersionSummary,
  RetrainEligibility,
} from '../services/adminApiService';
import { AiDataManagementPanel } from '../components/ml/AiDataManagementPanel';
import { RetrainingJobPanel } from '../components/ml/RetrainingJobPanel';
import { SyntheticEvaluationSection } from '../components/ml/SyntheticEvaluationSection';
import { StatsCard } from '../components/common/StatsCard';
import { Badge } from '../components/common/Badge';

const formatPercent = (val?: number | null): string => {
  if (val === null || val === undefined || Number.isNaN(Number(val))) return 'N/A';
  return `${(Number(val) * 100).toFixed(2)}%`;
};

const formatDate = (iso?: string | null, fallback = 'Not yet executed'): string => {
  if (!iso) return fallback;
  try {
    return new Date(iso).toLocaleString();
  } catch {
    return iso;
  }
};

const extractMetricsFromVersion = (v?: MlVersionSummary | null): MlPipelineMetrics => {
  if (!v) return {};
  if (v.summary_metrics && Object.values(v.summary_metrics).some((x) => x !== null && x !== undefined)) {
    return v.summary_metrics;
  }
  const rawEval: Record<string, any> = v.evaluation_metrics || {};
  const testBlock: Record<string, any> = rawEval.test || {};
  const rankBlock: Record<string, any> =
    testBlock.ranking_eligible_only || rawEval.ranking_eligible_only || {};

  return {
    roc_auc: rawEval.roc_auc ?? testBlock.roc_auc ?? null,
    pr_auc: rawEval.pr_auc ?? rawEval.average_precision ?? testBlock.average_precision ?? null,
    average_precision: rawEval.average_precision ?? testBlock.average_precision ?? null,
    accuracy: rawEval.accuracy ?? testBlock.accuracy ?? null,
    precision: rawEval.precision ?? testBlock.precision ?? null,
    recall: rawEval.recall ?? testBlock.recall ?? null,
    f1: rawEval.f1 ?? testBlock.f1 ?? null,
    'precision@1': rawEval['precision@1'] ?? rankBlock['precision@1'] ?? null,
    'ndcg@1': rawEval['ndcg@1'] ?? rankBlock['ndcg@1'] ?? null,
    'ndcg@3': rawEval['ndcg@3'] ?? rankBlock['ndcg@3'] ?? null,
    mrr: rawEval.mrr ?? rankBlock.mrr ?? null,
    map: rawEval.map ?? rankBlock.map ?? null,
    evaluated_request_groups:
      rawEval.evaluated_request_groups ?? rankBlock.evaluated_request_groups ?? null,
    confusion_matrix: rawEval.confusion_matrix ?? testBlock.confusion_matrix ?? null,
  };
};

const extractCvFromRaw = (rawCv?: Record<string, any> | null): MlCrossValidationSummary | null => {
  if (!rawCv || typeof rawCv !== 'object') return null;
  const folds = Array.isArray(rawCv.folds) ? rawCv.folds : null;
  const summary: MlCrossValidationSummary = {
    roc_auc_mean: rawCv.roc_auc?.mean ?? null,
    roc_auc_std: rawCv.roc_auc?.std ?? null,
    pr_auc_mean: rawCv.average_precision?.mean ?? null,
    pr_auc_std: rawCv.average_precision?.std ?? null,
    accuracy_mean: rawCv.accuracy?.mean ?? null,
    accuracy_std: rawCv.accuracy?.std ?? null,
    f1_mean: rawCv.f1?.mean ?? null,
    f1_std: rawCv.f1?.std ?? null,
    'precision@1_mean': rawCv['elig_precision@1']?.mean ?? null,
    'precision@1_std': rawCv['elig_precision@1']?.std ?? null,
    'ndcg@3_mean': rawCv['elig_ndcg@3']?.mean ?? null,
    'ndcg@3_std': rawCv['elig_ndcg@3']?.std ?? null,
    mrr_mean: rawCv.elig_mrr?.mean ?? null,
    mrr_std: rawCv.elig_mrr?.std ?? null,
    map_mean: rawCv.elig_map?.mean ?? null,
    map_std: rawCv.elig_map?.std ?? null,
    n_splits: rawCv.n_splits ?? (folds ? folds.length : 5),
    strategy: rawCv.strategy ?? null,
    cv_requests: rawCv.cv_requests ?? null,
    cv_samples: rawCv.cv_samples ?? null,
    folds,
  };
  const hasAny = Object.values(summary).some((x) => x !== null && x !== undefined);
  return hasAny ? summary : null;
};

const resolveActiveModelDetails = (
  status: MlPipelineStatus | null
): MlModelEvaluationSummary | null => {
  if (!status) return null;
  if (status.active_model_details) return status.active_model_details;
  const activeVer =
    (status.versions || []).find((v) => v.version_id === status.active_model_version) ||
    (status.versions || []).find((v) => v.status === 'active');
  if (!activeVer) return null;
  const metrics = extractMetricsFromVersion(activeVer);
  const isSyn = Boolean(
    activeVer.is_synthetic_training_data ?? activeVer.dataset_type === 'synthetic'
  );
  return {
    version_id: activeVer.version_id,
    model_version: activeVer.model_version,
    model_type: activeVer.model_type || status.active_model_type || 'Model',
    dataset_type: isSyn ? 'synthetic' : 'genuine',
    is_synthetic_training_data: isSyn,
    dataset_source: activeVer.dataset_source || (isSyn ? 'synthetic_simulation' : 'production_firestore'),
    dataset_version: activeVer.dataset_version,
    trained_at_utc: activeVer.trained_at_utc,
    evaluated_at_utc: activeVer.evaluated_at_utc ?? null,
    classification_threshold: activeVer.classification_threshold ?? 0.5,
    evaluated_records_count: activeVer.evaluated_records_count ?? activeVer.splits?.test_samples ?? null,
    evaluated_requests_count: activeVer.evaluated_requests_count ?? activeVer.splits?.test_requests ?? null,
    unique_requests_total: activeVer.unique_requests_total ?? null,
    candidate_rows_total: activeVer.candidate_rows_total ?? null,
    splits: activeVer.splits ?? null,
    metrics,
    cross_validation: extractCvFromRaw(activeVer.cross_validation_5fold_groupkfold),
    has_metrics: Object.values(metrics).some((v) => v !== null && v !== undefined),
    is_active_model: true,
  };
};

const resolveSyntheticEvaluation = (
  status: MlPipelineStatus | null
): MlModelEvaluationSummary | null => {
  if (!status) return null;
  if (status.synthetic_evaluation) return status.synthetic_evaluation;

  // Dynamic fallback if reading an older status payload containing versions[].evaluation_metrics
  const synVer = (status.versions || []).find(
    (v) => v.is_synthetic_training_data || v.dataset_type === 'synthetic'
  );
  if (!synVer) return null;
  const metrics = extractMetricsFromVersion(synVer);
  const rawEval: Record<string, any> = synVer.evaluation_metrics || {};

  return {
    version_id: synVer.version_id,
    model_version: synVer.model_version,
    model_type: synVer.model_type || status.active_model_type || 'Model',
    dataset_type: 'synthetic',
    is_synthetic_training_data: true,
    dataset_source: synVer.dataset_source || 'synthetic_simulation',
    dataset_version: synVer.dataset_version,
    trained_at_utc: synVer.trained_at_utc,
    evaluated_at_utc: synVer.evaluated_at_utc ?? rawEval.evaluated_at_utc ?? null,
    classification_threshold: synVer.classification_threshold ?? rawEval.classification_threshold ?? null,
    evaluated_records_count:
      synVer.evaluated_records_count ?? rawEval.evaluated_records_count ?? synVer.splits?.test_samples ?? null,
    evaluated_requests_count:
      synVer.evaluated_requests_count ?? rawEval.evaluated_requests_count ?? synVer.splits?.test_requests ?? null,
    unique_requests_total: synVer.unique_requests_total ?? null,
    candidate_rows_total: synVer.candidate_rows_total ?? null,
    splits: synVer.splits ?? null,
    metrics,
    cross_validation: extractCvFromRaw(synVer.cross_validation_5fold_groupkfold),
    has_metrics: Object.values(metrics).some((v) => v !== null && v !== undefined),
    is_active_model: synVer.version_id === status.active_model_version,
  };
};

export const MlPipeline: React.FC = () => {
  const [status, setStatus] = useState<MlPipelineStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [banner, setBanner] = useState<{ type: 'ok' | 'err'; text: string } | null>(null);
  const [eligibility, setEligibility] = useState<RetrainEligibility | null>(null);
  const handleStats = useCallback((p: AiDataStatsPayload) => {
    setEligibility(p.stats?.training?.eligibility ?? null);
  }, []);

  const loadStatus = async () => {
    setLoading(true);
    try {
      const data = await adminApiService.getMlStatus();
      setStatus(data);
    } catch (err: any) {
      setBanner({ type: 'err', text: err?.message || 'Failed to load ML pipeline status.' });
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadStatus();
  }, []);

  const handleSync = async () => {
    setBusyAction('sync');
    setBanner(null);
    try {
      const res = await adminApiService.syncMlOutcomes();
      setBanner({
        type: 'ok',
        text: `Synced ${res.newly_collected_count ?? 0} new genuine outcome(s). Eligible queue: ${res.new_eligible_since_last_train ?? 0}/${res.threshold ?? 500}.`,
      });
      await loadStatus();
    } catch (err: any) {
      setBanner({ type: 'err', text: err?.message || 'Outcome sync failed.' });
    } finally {
      setBusyAction(null);
    }
  };

  const handleRollback = async (targetVersion?: string) => {
    const label = targetVersion || status?.previous_model_version || 'previous version';
    if (!window.confirm(`Roll back production AI recommendations to ${label}?`)) {
      return;
    }
    setBusyAction('rollback');
    setBanner(null);
    try {
      const res = await adminApiService.rollbackMlModel('admin_panel_rollback', targetVersion);
      setBanner({
        type: 'ok',
        text: `Rolled back active model to ${res.active_model?.active_version || label}.`,
      });
      await loadStatus();
    } catch (err: any) {
      setBanner({ type: 'err', text: err?.message || 'Rollback failed.' });
    } finally {
      setBusyAction(null);
    }
  };

  const collectedOutcomes = status?.new_eligible_records_collected ?? 0;
  const retrainThreshold = Math.max(1, status?.retrain_threshold ?? 500);
  const remainingOutcomes =
    status?.records_required_before_next_training ?? Math.max(0, retrainThreshold - collectedOutcomes);
  const progressPct = status
    ? typeof status.progress_percentage === 'number'
      ? Math.min(100, Math.max(0, status.progress_percentage))
      : Math.min(100, Number(((collectedOutcomes / retrainThreshold) * 100).toFixed(1)))
    : 0;
  const activeDetails = resolveActiveModelDetails(status);
  const syntheticEvaluation = resolveSyntheticEvaluation(status);
  const activeIsSynthetic =
    activeDetails?.is_synthetic_training_data ??
    Boolean(
      (status?.versions || []).find((v) => v.version_id === status?.active_model_version)
        ?.is_synthetic_training_data
    );

  return (
    <div className="space-y-6">
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <BrainCircuit className="w-6 h-6 text-sky-400" />
            <h2 className="text-2xl font-black text-white">AI Continuous Learning & Model Registry</h2>
          </div>
          <p className="text-xs text-slate-400 mt-1">
            Monitor genuine Firestore shipment outcomes, automated threshold triggers, candidate evaluations, and safe rollbacks.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            onClick={handleSync}
            disabled={busyAction !== null}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-800 hover:bg-slate-700 text-slate-200 text-xs font-semibold border border-slate-700 disabled:opacity-50"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${busyAction === 'sync' ? 'animate-spin' : ''}`} />
            Sync Genuine Outcomes
          </button>
          <button
            onClick={() => handleRollback()}
            disabled={busyAction !== null || !status?.previous_model_version}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-amber-600/20 hover:bg-amber-600/30 text-amber-300 text-xs font-bold border border-amber-500/30 disabled:opacity-40"
          >
            <RotateCcw className="w-3.5 h-3.5" />
            Rollback Model
          </button>
        </div>
      </div>

      {banner && (
        <div
          className={`p-3.5 rounded-xl border text-xs flex items-center gap-2 ${
            banner.type === 'ok'
              ? 'bg-emerald-500/10 border-emerald-500/30 text-emerald-300'
              : 'bg-red-500/10 border-red-500/30 text-red-300'
          }`}
        >
          {banner.type === 'ok' ? (
            <CheckCircle2 className="w-4 h-4 shrink-0" />
          ) : (
            <XCircle className="w-4 h-4 shrink-0" />
          )}
          <span>{banner.text}</span>
        </div>
      )}

      <AiDataManagementPanel onStats={handleStats} />
      <RetrainingJobPanel eligibility={eligibility} onJobFinished={loadStatus} />

      {/* Primary KPIs */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-5">
        <StatsCard
          title="Active Model Version"
          value={loading ? '...' : `${status?.active_model_version || 'v001'}`}
          subtitle={`${status?.active_model_type || 'HistGradientBoostingClassifier'} • ${
            activeIsSynthetic ? 'Synthetic Dataset' : 'Genuine Production Data'
          }`}
          color="blue"
          icon={Layers}
        />
        <StatsCard
          title="Mature Outcomes Since Train"
          value={loading ? '...' : `${collectedOutcomes} / ${retrainThreshold}`}
          subtitle={`${remainingOutcomes} remaining (${progressPct.toFixed(1)}% of threshold)`}
          color="cyan"
          icon={Database}
        />
        <StatsCard
          title="Current Training Status"
          value={loading ? '...' : (status?.current_training_status || 'idle').toUpperCase()}
          subtitle={`Last result: ${status?.last_training_result || 'never_run'}`}
          color="purple"
          icon={Lock}
        />
        <StatsCard
          title="Deployment Status"
          value={loading ? '...' : (status?.last_deployment_status || 'active_baseline')}
          subtitle={`Model trained: ${formatDate(
            activeDetails?.trained_at_utc || status?.last_successful_training_date,
            'N/A'
          )}`}
          color="emerald"
          icon={CheckCircle2}
        />
      </div>

      {/* Threshold Progress & Real Evaluation Card */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
          <div className="flex items-center justify-between gap-2">
            <div>
              <h3 className="text-base font-bold text-white">Retraining Threshold Progress</h3>
              <p className="text-[11px] text-slate-400 mt-0.5">
                Genuine mature Firestore outcomes collected toward next automated/manual retrain threshold.
              </p>
            </div>
            <Badge variant={status?.threshold_reached ? 'success' : 'info'} size="sm">
              {status?.threshold_reached ? 'Threshold Reached (100%)' : `${progressPct.toFixed(1)}% Collected`}
            </Badge>
          </div>
          <div className="w-full h-3 rounded-full bg-slate-950 border border-slate-800 overflow-hidden">
            <div
              className="h-full bg-gradient-to-r from-sky-500 to-emerald-400 transition-all"
              style={{ width: `${progressPct}%` }}
            />
          </div>
          <div className="grid grid-cols-2 gap-3 text-xs">
            <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
              <span className="text-slate-400">Collected / Threshold</span>
              <p className="text-white font-bold mt-0.5">
                {loading ? '...' : `${collectedOutcomes} / ${retrainThreshold}`}
              </p>
            </div>
            <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
              <span className="text-slate-400">Remaining Outcomes</span>
              <p className="text-sky-300 font-bold mt-0.5">
                {loading ? '...' : `${remainingOutcomes} needed`}
              </p>
            </div>
            <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
              <span className="text-slate-400">Total Genuine Outcomes</span>
              <p className="text-white font-bold mt-0.5">{status?.total_eligible_records_collected ?? 0}</p>
            </div>
            <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
              <span className="text-slate-400">Latest Successful Sync</span>
              <p className="text-white font-semibold mt-0.5">
                {formatDate(status?.last_sync_at_utc, 'Not yet synced')}
              </p>
            </div>
          </div>
          <p className="text-[11px] text-slate-500">
            Excludes pending/in-progress orders, synthetic records, test records, duplicates, shipper-cancelled orders, and incomplete outcomes.
          </p>
          {status?.rejection_reasons && status.rejection_reasons.length > 0 && (
            <div className="p-3.5 rounded-xl bg-amber-500/10 border border-amber-500/30 text-amber-200 text-xs space-y-1">
              <div className="flex items-center gap-1.5 font-bold">
                <AlertTriangle className="w-4 h-4" />
                <span>Latest Gate / Hold Notes</span>
              </div>
              {status.rejection_reasons.map((r, idx) => (
                <p key={idx} className="text-[11px] leading-relaxed">• {r}</p>
              ))}
            </div>
          )}
        </div>

        {/* Candidate vs Production Real-World Held-Out Evaluation Comparison */}
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
          <div className="flex items-start justify-between gap-2">
            <div>
              <h3 className="text-base font-bold text-white">Latest Held-Out Real Evaluation</h3>
              <p className="text-[11px] text-slate-400 mt-0.5">
                Compares a genuine-data candidate and active production baseline on the same held-out real Firestore test split. Displays N/A until a valid real-data candidate is evaluated.
              </p>
            </div>
            <Badge
              variant={
                status?.candidate_decision === 'approved'
                  ? 'success'
                  : status?.candidate_decision === 'rejected'
                    ? 'danger'
                    : 'neutral'
              }
              size="sm"
            >
              {status?.candidate_decision ? status.candidate_decision.toUpperCase() : 'NO CANDIDATE YET'}
            </Badge>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-xs text-left text-slate-300">
              <thead className="bg-slate-950 text-slate-400 uppercase border-b border-slate-800">
                <tr>
                  <th className="py-2.5 px-3">Metric</th>
                  <th className="py-2.5 px-3">Candidate ({status?.candidate_version || '—'})</th>
                  <th className="py-2.5 px-3">Production Baseline</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/70">
                {[
                  ['ROC-AUC', status?.candidate_evaluation_metrics?.roc_auc, status?.production_baseline_metrics?.roc_auc],
                  [
                    'PR-AUC (AP)',
                    status?.candidate_evaluation_metrics?.pr_auc ?? status?.candidate_evaluation_metrics?.average_precision,
                    status?.production_baseline_metrics?.pr_auc ?? status?.production_baseline_metrics?.average_precision,
                  ],
                  ['Precision', status?.candidate_evaluation_metrics?.precision, status?.production_baseline_metrics?.precision],
                  ['Recall', status?.candidate_evaluation_metrics?.recall, status?.production_baseline_metrics?.recall],
                  ['F1 Score', status?.candidate_evaluation_metrics?.f1, status?.production_baseline_metrics?.f1],
                  ['Precision@1', status?.candidate_evaluation_metrics?.['precision@1'], status?.production_baseline_metrics?.['precision@1']],
                  ['NDCG@1', status?.candidate_evaluation_metrics?.['ndcg@1'], status?.production_baseline_metrics?.['ndcg@1']],
                ].map(([label, candVal, prodVal]) => (
                  <tr key={String(label)}>
                    <td className="py-2 px-3 font-semibold text-white">{label}</td>
                    <td className="py-2 px-3 font-mono">{formatPercent(candVal as number | undefined | null)}</td>
                    <td className="py-2 px-3 font-mono text-slate-400">{formatPercent(prodVal as number | undefined | null)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </div>

      {/* Synthetic Model Evaluation (separate from held-out real evaluation) */}
      <SyntheticEvaluationSection evaluation={syntheticEvaluation} loading={loading} />

      {/* Active Model Version Information & Registered Model Versions / Rollback History */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
          <div className="flex items-center justify-between">
            <h3 className="text-base font-bold text-white">Model Version Information & Registry</h3>
            <Badge variant={activeIsSynthetic ? 'purple' : 'success'} size="sm">
              {activeIsSynthetic ? 'Active: Synthetic Seed' : 'Active: Genuine Production'}
            </Badge>
          </div>

          {activeDetails && (
            <div className="p-4 rounded-xl bg-slate-950/90 border border-slate-800 space-y-3 text-xs">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <p className="font-bold text-white text-sm">
                    {activeDetails.version_id} (v{activeDetails.model_version}) — {activeDetails.model_type || status?.active_model_type}
                  </p>
                  <p className="text-[11px] text-slate-400 mt-0.5">
                    Dataset Type:{' '}
                    <span className={activeIsSynthetic ? 'text-purple-300 font-semibold' : 'text-emerald-300 font-semibold'}>
                      {activeIsSynthetic ? 'Synthetic Simulation Dataset' : 'Genuine Production Dataset'}
                    </span>{' '}
                    • Trained: {formatDate(activeDetails.trained_at_utc, 'N/A')}
                  </p>
                </div>
                <Badge variant="success" size="sm">
                  active
                </Badge>
              </div>
              <div className="grid grid-cols-2 sm:grid-cols-5 gap-2 pt-2 border-t border-slate-800/80">
                {[
                  ['ROC-AUC', activeDetails.metrics?.roc_auc],
                  ['PR-AUC', activeDetails.metrics?.pr_auc ?? activeDetails.metrics?.average_precision],
                  ['F1 Score', activeDetails.metrics?.f1],
                  ['Precision@1', activeDetails.metrics?.['precision@1']],
                  ['NDCG@3', activeDetails.metrics?.['ndcg@3']],
                ].map(([mLabel, mVal]) => (
                  <div key={String(mLabel)} className="p-2 rounded-lg bg-slate-900 border border-slate-800/70">
                    <span className="text-[10px] text-slate-400 block">{mLabel}</span>
                    <span className="font-mono font-bold text-white">
                      {formatPercent(mVal as number | null | undefined)}
                    </span>
                  </div>
                ))}
              </div>
              <p className="text-[10px] text-slate-500">
                {activeIsSynthetic
                  ? 'Note: Metrics shown above for this baseline come from synthetic test evaluation, not genuine real-world production orders.'
                  : 'Metrics shown above come from held-out genuine production outcome evaluation.'}
              </p>
            </div>
          )}

          <div className="space-y-2.5">
            {(status?.versions || []).length === 0 ? (
              <p className="text-xs text-slate-500">No versions registered yet.</p>
            ) : (
              (status?.versions || []).map((v) => {
                const vm = extractMetricsFromVersion(v);
                const vIsSyn = v.is_synthetic_training_data ?? v.dataset_type === 'synthetic';
                return (
                  <div
                    key={v.version_id}
                    className="p-3.5 rounded-xl bg-slate-950/70 border border-slate-800 flex flex-col gap-2 text-xs"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <div>
                        <p className="font-bold text-white">
                          {v.version_id} ({v.model_version}) — {v.model_type || 'Model'}
                        </p>
                        <p className="text-[11px] text-slate-400">
                          Dataset: {v.dataset_version || 'N/A'} •{' '}
                          <span className={vIsSyn ? 'text-purple-300' : 'text-emerald-300'}>
                            {vIsSyn ? 'Synthetic Dataset' : 'Genuine Production Data'}
                          </span>{' '}
                          • Trained: {formatDate(v.trained_at_utc, 'N/A')}
                        </p>
                      </div>
                      <Badge
                        variant={v.status === 'active' ? 'success' : v.status === 'rejected' ? 'danger' : 'neutral'}
                        size="sm"
                      >
                        {v.status}
                      </Badge>
                    </div>
                    <div className="flex flex-wrap gap-3 text-[11px] font-mono text-slate-300">
                      <span>ROC-AUC: {formatPercent(vm.roc_auc)}</span>
                      <span>PR-AUC: {formatPercent(vm.pr_auc ?? vm.average_precision)}</span>
                      <span>F1: {formatPercent(vm.f1)}</span>
                      <span>P@1: {formatPercent(vm['precision@1'])}</span>
                      <span>NDCG@3: {formatPercent(vm['ndcg@3'])}</span>
                    </div>
                  </div>
                );
              })
            )}
          </div>
        </div>

        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6">
          <h3 className="text-base font-bold text-white mb-4">Rollback History</h3>
          {(status?.rollback_history || []).length === 0 ? (
            <p className="text-xs text-slate-500">No rollbacks recorded.</p>
          ) : (
            <div className="space-y-2.5 text-xs">
              {(status?.rollback_history || []).map((ev, i) => (
                <div key={i} className="p-3 rounded-xl bg-slate-950/70 border border-slate-800">
                  <p className="font-bold text-white">
                    {ev.from_version} → {ev.to_version}
                  </p>
                  <p className="text-[11px] text-slate-400">
                    By {ev.rolled_back_by} • {ev.reason} • {formatDate(ev.timestamp_utc)}
                  </p>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
