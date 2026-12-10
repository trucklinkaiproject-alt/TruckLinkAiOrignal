import React, { useCallback, useEffect, useState } from 'react';
import { AlertTriangle, Database, RefreshCw, WifiOff } from 'lucide-react';
import {
  adminApiService,
  AiDataStatsPayload,
  QuotaExceededError,
} from '../../services/adminApiService';
import { Badge } from '../common/Badge';
import { CsvExportButton } from '../common/CsvExportButton';

// Display-only copy of the last figures this browser received, so the page can
// still show (clearly labelled) cached numbers if the AI server is unreachable.
const LOCAL_CACHE_KEY = 'trucklink_ai_data_stats_v1';

const readLocalCache = (): AiDataStatsPayload | null => {
  try {
    const raw = window.localStorage.getItem(LOCAL_CACHE_KEY);
    return raw ? (JSON.parse(raw) as AiDataStatsPayload) : null;
  } catch {
    return null;
  }
};

const writeLocalCache = (p: AiDataStatsPayload) => {
  try {
    window.localStorage.setItem(LOCAL_CACHE_KEY, JSON.stringify(p));
  } catch {
    /* storage unavailable: nothing to do */
  }
};

const fmtTime = (iso?: string | null) => {
  if (!iso) return 'never';
  try {
    return new Date(iso).toLocaleString();
  } catch {
    return iso;
  }
};

const Tile: React.FC<{ label: string; value: React.ReactNode; hint?: string; tone?: string }> = ({
  label,
  value,
  hint,
  tone = 'text-white',
}) => (
  <div className="p-3 rounded-xl bg-slate-950 border border-slate-800" title={hint}>
    <span className="text-slate-400 text-[11px]">{label}</span>
    <p className={`font-bold text-lg mt-0.5 ${tone}`}>{value}</p>
  </div>
);

type Source = 'live' | 'server-cache' | 'browser-cache' | 'none';

export const AiDataManagementPanel: React.FC<{ onStats?: (p: AiDataStatsPayload) => void }> = ({ onStats }) => {
  const [payload, setPayload] = useState<AiDataStatsPayload | null>(null);
  const [source, setSource] = useState<Source>('none');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const p = await adminApiService.getAiDataStats(true);
      setPayload(p);
      setSource(p.freshness === 'live' ? 'live' : 'server-cache');
      if (p.freshness === 'live') writeLocalCache(p);
      if (p.message) setError(p.message);
      onStats?.(p);
    } catch (err: any) {
      const cached = readLocalCache();
      if (cached) {
        setPayload(cached);
        setSource('browser-cache');
        onStats?.(cached);
      } else {
        setPayload(null);
        setSource('none');
      }
      setError(
        err instanceof QuotaExceededError
          ? `${err.message} ${
              cached ? 'Showing the last figures saved in this browser.' : 'No figures have been saved in this browser yet.'
            }`
          : err?.message || 'Could not load AI data figures.'
      );
    } finally {
      setLoading(false);
    }
  }, [onStats]);

  useEffect(() => {
    load();
  }, [load]);

  const s = payload?.stats;
  const isLive = source === 'live';
  const badge =
    source === 'live'
      ? { v: 'success' as const, t: 'Live' }
      : source === 'none'
        ? { v: 'danger' as const, t: 'Unavailable' }
        : { v: 'warning' as const, t: 'Cached — not live' };

  return (
    <div className="rounded-2xl bg-slate-900/60 border border-slate-800 p-6 space-y-4">
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <Database className="w-5 h-5 text-sky-400" />
          <h3 className="text-base font-bold text-white">AI Data Management</h3>
          <Badge variant={badge.v} size="sm">{badge.t}</Badge>
        </div>
        <div className="flex flex-wrap items-start gap-2">
          <button
            type="button"
            onClick={load}
            disabled={loading}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-800 hover:bg-slate-700 text-slate-200 text-xs font-semibold border border-slate-700 disabled:opacity-50"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${loading ? 'animate-spin' : ''}`} />
            {source === 'live' || source === 'none' ? 'Refresh' : 'Retry live'}
          </button>
          <CsvExportButton dataset="training-outcomes" label="Export training records" />
        </div>
      </div>

      <p className="text-[11px] text-slate-400">
        Last synchronised: <span className="text-slate-200">{fmtTime(payload?.synced_at_utc)}</span>
        {!isLive && payload && (
          <span className="text-amber-300">
            {' '}— these figures are {source === 'browser-cache' ? 'cached in this browser' : 'cached on the server'} and may be out of date.
          </span>
        )}
      </p>

      {error && (
        <div className="p-3 rounded-xl bg-amber-500/10 border border-amber-500/30 text-amber-200 text-xs flex items-center gap-2">
          {payload ? <AlertTriangle className="w-4 h-4 shrink-0" /> : <WifiOff className="w-4 h-4 shrink-0" />}
          <span>{error}</span>
        </div>
      )}

      {s ? (
        <>
          <div>
            <p className="text-[11px] uppercase tracking-wide text-slate-500 mb-2">Operational records</p>
            <div className="grid grid-cols-2 md:grid-cols-4 lg:grid-cols-7 gap-3">
              <Tile label="Shipment requests" value={s.orders.total_shipment_requests}
                hint="All root Orders documents. Not the number of training examples." />
              <Tile label="Completed" value={s.orders.completed} tone="text-emerald-300" />
              <Tile label="Cancelled" value={s.orders.cancelled} tone="text-rose-300" />
              <Tile label="Rejected" value={s.orders.rejected} tone="text-amber-300" />
              <Tile label="Pending" value={s.orders.pending} tone="text-sky-300" />
              <Tile label="Brokers" value={s.brokers} />
              <Tile label="Drivers" value={s.drivers} />
            </div>
          </div>
          <div>
            <p className="text-[11px] uppercase tracking-wide text-slate-500 mb-2">AI training data</p>
            <div className="grid grid-cols-2 md:grid-cols-3 lg:grid-cols-6 gap-3">
              <Tile label="Genuine labelled outcomes" value={s.training.genuine_labeled_outcomes}
                hint={s.definitions?.genuine_labeled_outcomes} />
              <Tile label="Training-ready records" value={s.training.training_ready_records} tone="text-emerald-300"
                hint={s.definitions?.training_ready_records} />
              <Tile label="Invalid / incomplete (last sync)"
                value={s.training.invalid_or_incomplete_orders_last_sync ?? '—'} tone="text-rose-300"
                hint="Finished orders that could not be labelled reliably" />
              <Tile label="Synthetic (separate)" value={s.synthetic_orders} tone="text-purple-300"
                hint="Orders flagged is_synthetic; never used as genuine outcomes" />
              <Tile label="Awaiting synchronisation" value={s.training.awaiting_synchronization} tone="text-sky-300"
                hint={s.definitions?.awaiting_synchronization} />
              <Tile label="Last outcome sync" value={<span className="text-xs">{fmtTime(s.training.last_outcome_sync_at_utc)}</span>} />
            </div>
          </div>
          <p className="text-[11px] text-slate-500">
            Total shipment requests are not training examples: only finished, genuine orders that pass validation
            become training-ready records. Synthetic data is counted separately and never used as genuine outcomes.
          </p>
        </>
      ) : (
        !loading && <p className="text-xs text-slate-400">No figures available yet.</p>
      )}
    </div>
  );
};
