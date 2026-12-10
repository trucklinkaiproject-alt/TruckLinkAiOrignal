import React, { useCallback, useEffect, useRef, useState } from 'react';
import { ExternalLink, Play, Timer } from 'lucide-react';
import {
  adminApiService,
  QuotaExceededError,
  RetrainEligibility,
  RetrainJob,
} from '../../services/adminApiService';
import { Badge } from '../common/Badge';

const fmt = (iso?: string | null) => {
  if (!iso) return '—';
  try {
    return new Date(iso).toLocaleString();
  } catch {
    return iso;
  }
};

const statusBadge = (s?: string) => {
  switch (s) {
    case 'queued':
    case 'running':
      return 'info' as const;
    case 'completed':
      return 'success' as const;
    case 'failed':
    case 'stale':
      return 'danger' as const;
    case 'rejected_insufficient_data':
      return 'warning' as const;
    default:
      return 'neutral' as const;
  }
};

interface Props {
  eligibility?: RetrainEligibility | null;
  onJobFinished?: () => void;
}

/**
 * Admin-initiated retraining. Training runs in GitHub Actions (not on the
 * Render inference server). The candidate replaces the champion only if it
 * passes every evaluation gate; otherwise the champion stays active.
 */
export const RetrainingJobPanel: React.FC<Props> = ({ eligibility, onJobFinished }) => {
  const [job, setJob] = useState<RetrainJob | null>(null);
  const [runnerConfigured, setRunnerConfigured] = useState<boolean | null>(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const lastStatus = useRef<string | undefined>(undefined);

  const loadJob = useCallback(async () => {
    try {
      const r = await adminApiService.getRetrainJob();
      setJob(r.job);
      setRunnerConfigured(r.runner_configured);
      const st = r.job?.status;
      if (lastStatus.current && ['queued', 'running'].includes(lastStatus.current) && st && !['queued', 'running'].includes(st)) {
        onJobFinished?.();
      }
      lastStatus.current = st;
    } catch (err: any) {
      if (err instanceof QuotaExceededError) {
        setMsg({ ok: false, text: 'Firebase daily quota exceeded; job status cannot be refreshed right now.' });
      }
    }
  }, [onJobFinished]);

  useEffect(() => {
    loadJob();
  }, [loadJob]);

  // Poll only while a job is in flight (every 20 s), never in a tight loop.
  useEffect(() => {
    if (!job || !['queued', 'running'].includes(job.status)) return;
    const t = window.setInterval(loadJob, 20000);
    return () => window.clearInterval(t);
  }, [job, loadJob]);

  const start = async () => {
    if (!window.confirm('Start a retraining job? The current model stays active unless the new one is better on every gate.')) return;
    setBusy(true);
    setMsg(null);
    try {
      const r = await adminApiService.requestRetraining();
      setJob(r.job);
      lastStatus.current = r.job.status;
      setMsg({ ok: true, text: `Training job ${r.job.job_id} queued on GitHub Actions.` });
    } catch (err: any) {
      setMsg({
        ok: false,
        text: err instanceof QuotaExceededError
          ? 'Firebase daily quota exceeded; cannot verify training data right now.'
          : err?.message || 'Could not start retraining.',
      });
      loadJob();
    } finally {
      setBusy(false);
    }
  };

  const inFlight = job && ['queued', 'running'].includes(job.status);
  const allowed = !!eligibility?.manual_retraining_allowed && !inFlight && runnerConfigured !== false;
  const blockedReason = !eligibility
    ? 'Eligibility unknown (figures unavailable).'
    : !eligibility.manual_retraining_allowed
      ? `Needs ${eligibility.minimum_required} valid genuine outcomes (currently ${eligibility.valid_genuine_outcomes}).`
      : inFlight
        ? 'A training job is already in progress.'
        : runnerConfigured === false
          ? 'Training runner not configured on the server (GITHUB_DISPATCH_TOKEN).'
          : '';

  return (
    <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <Timer className="w-5 h-5 text-purple-400" />
          <h3 className="text-base font-bold text-white">Model Retraining</h3>
          {job && <Badge variant={statusBadge(job.status)} size="sm">{job.status.replace(/_/g, ' ')}</Badge>}
        </div>
        <button
          type="button"
          onClick={start}
          disabled={!allowed || busy}
          title={blockedReason || 'Start a retraining job'}
          className="inline-flex items-center gap-1.5 px-4 py-2 rounded-xl bg-sky-600 hover:bg-sky-500 text-white text-xs font-bold disabled:opacity-40"
        >
          <Play className="w-3.5 h-3.5" />
          {busy ? 'Starting…' : 'Retrain AI Model'}
        </button>
      </div>

      {eligibility && (
        <div className="space-y-2">
          <div className="flex flex-wrap gap-2 text-[11px]">
            {eligibility.milestones.map((m) => {
              const reached = eligibility.valid_genuine_outcomes >= m;
              const trained = eligibility.last_trained_at_outcome_count >= m;
              return (
                <span
                  key={m}
                  className={`px-2.5 py-1 rounded-full border ${
                    trained
                      ? 'border-slate-600 text-slate-400'
                      : reached
                        ? 'border-emerald-500/40 text-emerald-300 bg-emerald-500/10'
                        : 'border-slate-700 text-slate-300'
                  }`}
                >
                  {m.toLocaleString()} {trained ? '· trained' : reached ? '· reached' : ''}
                </span>
              );
            })}
          </div>
          <p className="text-xs text-slate-300">
            Valid genuine labelled outcomes: <b>{eligibility.valid_genuine_outcomes}</b>
            {eligibility.next_milestone
              ? eligibility.milestone_reached
                ? ` — milestone ${eligibility.next_milestone.toLocaleString()} reached; an evaluation is recommended.`
                : ` — ${eligibility.remaining_to_next_milestone} more until the ${eligibility.next_milestone.toLocaleString()} milestone.`
              : ' — all configured milestones passed.'}
          </p>
        </div>
      )}
      {blockedReason && <p className="text-[11px] text-amber-300">{blockedReason}</p>}
      <p className="text-[11px] text-slate-500">
        Synthetic and invalid records never count toward these thresholds. Training runs on GitHub Actions; the new
        model is promoted only if it beats the current champion on the same held-out evaluation, otherwise the champion stays.
      </p>

      {msg && <p className={`text-xs ${msg.ok ? 'text-emerald-300' : 'text-red-300'}`}>{msg.text}</p>}

      {job && (
        <div className="grid grid-cols-2 md:grid-cols-4 gap-3 text-xs">
          <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
            <span className="text-slate-400">Job</span>
            <p className="text-white font-mono text-[11px] mt-0.5 break-all">{job.job_id}</p>
          </div>
          <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
            <span className="text-slate-400">Requested</span>
            <p className="text-white mt-0.5">{fmt(job.requested_at_utc)}</p>
            <p className="text-slate-500 text-[10px]">{job.requested_by_email}</p>
          </div>
          <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
            <span className="text-slate-400">Stage / finished</span>
            <p className="text-white mt-0.5">{job.stage || '—'}</p>
            <p className="text-slate-500 text-[10px]">{fmt(job.finished_at_utc)}</p>
          </div>
          <div className="p-3 rounded-xl bg-slate-950 border border-slate-800">
            <span className="text-slate-400">Result</span>
            <p className="text-white mt-0.5">
              {job.promoted === true ? `Promoted ${job.candidate_version}` : job.pipeline_status || '—'}
            </p>
            {job.github_run_url && (
              <a href={job.github_run_url} target="_blank" rel="noreferrer" className="text-sky-300 text-[10px] inline-flex items-center gap-1">
                GitHub run <ExternalLink className="w-3 h-3" />
              </a>
            )}
          </div>
          {(job.message || (job.rejection_reasons && job.rejection_reasons.length > 0)) && (
            <div className="col-span-2 md:col-span-4 p-3 rounded-xl bg-slate-950 border border-slate-800 text-slate-300 space-y-1">
              {job.message && <p>{job.message}</p>}
              {job.rejection_reasons?.map((r, i) => (
                <p key={i} className="text-[11px] text-amber-200">• {r}</p>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
};
