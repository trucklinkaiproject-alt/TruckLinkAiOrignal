import React, { useState } from 'react';
import { Download } from 'lucide-react';
import { adminApiService, ExportDataset, QuotaExceededError } from '../../services/adminApiService';

interface CsvExportButtonProps {
  dataset: ExportDataset;
  label?: string;
}

/**
 * Downloads a complete CSV of real Firestore records (every page, built on the
 * AI server with admin authorisation). Reports quota failures instead of
 * pretending an export succeeded.
 */
export const CsvExportButton: React.FC<CsvExportButtonProps> = ({ dataset, label = 'Export CSV' }) => {
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<{ ok: boolean; text: string } | null>(null);

  const run = async () => {
    setBusy(true);
    setNote(null);
    try {
      const { rows } = await adminApiService.downloadCsvExport(dataset);
      setNote({ ok: true, text: `Exported ${rows} record${rows === 1 ? '' : 's'}` });
    } catch (err: any) {
      setNote({
        ok: false,
        text:
          err instanceof QuotaExceededError
            ? 'Firebase daily quota exceeded. Export NOT completed. Retry after the quota resets.'
            : err?.message || 'Export failed. Nothing was exported.',
      });
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="inline-flex flex-col items-end gap-1">
      <button
        type="button"
        onClick={run}
        disabled={busy}
        className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-slate-800 hover:bg-slate-700 text-slate-200 text-xs font-semibold border border-slate-700 disabled:opacity-50"
      >
        <Download className={`w-3.5 h-3.5 ${busy ? 'animate-pulse' : ''}`} />
        {busy ? 'Exporting…' : label}
      </button>
      {note && (
        <span className={`text-[11px] ${note.ok ? 'text-emerald-300' : 'text-red-300'}`} role="status">
          {note.text}
        </span>
      )}
    </div>
  );
};
