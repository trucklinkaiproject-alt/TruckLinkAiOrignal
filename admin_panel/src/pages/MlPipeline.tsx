import React, { useEffect, useState } from 'react';
import {
  BrainCircuit,
  RefreshCw,
  Play,
  RotateCcw,
  CheckCircle2,
  XCircle,
  AlertTriangle,
  Database,
  Lock,
  Layers,
} from 'lucide-react';
import { adminApiService, MlPipelineStatus } from '../services/adminApiService';
import { StatsCard } from '../components/common/StatsCard';
import { Badge } from '../components/common/Badge';

const formatPercent = (val?: number | null): string => {
  if (val === null || val === undefined || Number.isNaN(val)) return 'N/A';
  return `${(val * 100).toFixed(2)}%`;
};

const formatDate = (iso?: string | null): string => {
  if (!iso) return 'Not yet executed';
  try {
    return new Date(iso).toLocaleString();
  } catch {
    return iso;
  }
};

export const MlPipeline: React.FC = () => {
  const [status, setStatus] = useState<MlPipelineStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [banner, setBanner] = useState<{ type: 'ok' | 'err'; text: string } | null>(null);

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

  const handleTrigger = async (force: boolean) => {
    setBusyAction(force ? 'force' : 'auto');
    setBanner(null);
    try {
      const res = await adminApiService.triggerMlRetraining(force);
      setBanner({
        type: res.success === false ? 'err' : 'ok',
        text: res.message || `Pipeline completed with status: ${res.status}`,
      });
      await loadStatus();
    } catch (err: any) {
      setBanner({ type: 'err', text: err?.message || 'Retraining trigger failed.' });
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

  const progressPct = status
    ? Math.min(
        100,
        Math.round(
          (status.new_eligible_records_collected / Math.max(1, status.retrain_threshold)) * 100
        )
      )
    : 0;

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
            onClick={() => handleTrigger(false)}
            disabled={busyAction !== null}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-sky-600 hover:bg-sky-500 text-white text-xs font-bold disabled:opacity-50"
          >
            <Play className="w-3.5 h-3.5" />
            Run Threshold Check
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

      {/* Primary KPIs */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-5">
        <StatsCard
          title="Active Model Version"
          value={loading ? '...' : `${status?.active_model_version || 'v001'}`}
          subtitle={`${status?.active_model_type || 'HistGradientBoostingClassifier'} (schema v${status?.feature_schema_version || '2.0.0'})`}
          color="blue"
          icon={Layers}
        />
        <StatsCard
          title="New Outcomes Since Train"
          value={
            loading
              ? '...'
              : `${status?.new_eligible_records_collected ?? 0} / ${status?.retrain_threshold ?? 500}`
          }
          subtitle={`${status?.records_required_before_next_training ?? 500} needed before auto-retrain`}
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
          subtitle={`Last train: ${formatDate(status?.last_successful_training_date)}`}
          color="emerald"
          icon={CheckCircle2}
        />
      </div>

      {/* Threshold Progress & Governance Card */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
          <div className="flex items-center justify-between">
            <h3 className="text-base font-bold text-white">Retraining Threshold Progress</h3>
            <Badge variant={status?.threshold_reached ? 'success' : 'info'} size="sm">
              {status?.threshold_reached ? 'Threshold Reached' : `${progressPct}% Collected`}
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
              <span className="text-slate-400">Total Genuine Outcomes</span>
              <p className="text-white font-bold mt-0.5">{status?.total_eligible_records_collected ?? 0}</p>
            </div>
            <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
              <span className="text-slate-400">Last Outcome Sync</span>
              <p className="text-white font-semibold mt-0.5">{formatDate(status?.last_sync_at_utc)}</p>
            </div>
          </div>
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

        {/* Candidate vs Production Evaluation Comparison */}
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
          <div className="flex items-center justify-between">
            <h3 className="text-base font-bold text-white">Latest Held-Out Real Evaluation</h3>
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
                  ['PR-AUC (AP)', status?.candidate_evaluation_metrics?.pr_auc, status?.production_baseline_metrics?.pr_auc],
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

      {/* Model Versions & Rollback History */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6">
          <h3 className="text-base font-bold text-white mb-4">Registered Model Versions</h3>
          <div className="space-y-2.5">
            {(status?.versions || []).length === 0 ? (
              <p className="text-xs text-slate-500">No versions registered yet.</p>
            ) : (
              (status?.versions || []).map((v) => (
                <div
                  key={v.version_id}
                  className="p-3.5 rounded-xl bg-slate-950/70 border border-slate-800 flex items-center justify-between text-xs"
                >
                  <div>
                    <p className="font-bold text-white">
                      {v.version_id} ({v.model_version}) — {v.model_type || 'Model'}
                    </p>
                    <p className="text-[11px] text-slate-400">
                      Dataset: {v.dataset_version || 'N/A'} • {v.is_synthetic_training_data ? 'Synthetic Seed' : 'Production Data'}
                    </p>
                  </div>
                  <Badge
                    variant={v.status === 'active' ? 'success' : v.status === 'rejected' ? 'danger' : 'neutral'}
                    size="sm"
                  >
                    {v.status}
                  </Badge>
                </div>
              ))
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
