import { auth } from './firebase';

const DEFAULT_ADMIN_API_URL = 'https://trucklink-ai-recommendations.onrender.com';

export const ADMIN_API_BASE_URL = (
  import.meta.env.VITE_ADMIN_API_URL || DEFAULT_ADMIN_API_URL
).replace(/\/+$/, '');

export const CANONICAL_VEHICLE_TYPES = [
  'Truck',
  'Van',
  'Trailer',
  'Container',
  'PickUp Truck',
  'Shahzore',
  'Loader Rickshaw',
  'Other',
] as const;

export type CanonicalVehicleType = (typeof CANONICAL_VEHICLE_TYPES)[number];

export interface CreateBrokerPayload {
  name: string;
  company_name?: string;
  email: string;
  phone: string;
  password?: string;
  generate_password: boolean;
  address?: string;
  city?: string;
  is_verified: boolean;
  auto_verify_email: boolean;
  status: 'active' | 'online' | 'blocked';
}

export interface UpdateBrokerPayload {
  name?: string;
  company_name?: string;
  phone?: string;
  address?: string;
  city?: string;
  is_verified?: boolean;
  status?: 'active' | 'online' | 'offline' | 'blocked';
}

export interface CreateDriverPayload {
  name: string;
  email: string;
  phone: string;
  password?: string;
  generate_password: boolean;
  vehicle_type: CanonicalVehicleType;
  vehicle_number: string;
  vehicle_available: boolean;
  broker_id?: string;
  cnic?: string;
  license_number?: string;
  auto_verify_email: boolean;
  status: 'active' | 'blocked';
}

export interface UpdateDriverPayload {
  name?: string;
  phone?: string;
  vehicle_type?: CanonicalVehicleType;
  vehicle_number?: string;
  vehicle_available?: boolean;
  broker_id?: string;
  clear_broker?: boolean;
  cnic?: string;
  license_number?: string;
  status?: 'active' | 'blocked' | 'offline';
}

export interface ResetPasswordPayload {
  new_password?: string;
  generate_password: boolean;
  generate_reset_link?: boolean;
}

export interface CreateShipperPayload {
  name: string;
  email: string;
  phone: string;
  password?: string;
  generate_password: boolean;
}

export interface AdminAccountCreatedResult {
  success: boolean;
  uid: string;
  role: 'Broker' | 'Driver' | 'User';
  email: string;
  email_verified: boolean;
  temporary_password?: string | null;
  message: string;
}

export interface AdminActionResult {
  success: boolean;
  uid: string;
  message: string;
  temporary_password?: string | null;
  reset_link?: string | null;
  email_verified?: boolean | null;
  disabled?: boolean | null;
}

export interface MlPipelineMetrics {
  roc_auc?: number | null;
  average_precision?: number | null;
  pr_auc?: number | null;
  precision?: number | null;
  recall?: number | null;
  f1?: number | null;
  accuracy?: number | null;
  evaluated_request_groups?: number | null;
  'precision@1'?: number | null;
  'ndcg@1'?: number | null;
  'precision@3'?: number | null;
  'recall@3'?: number | null;
  'ndcg@3'?: number | null;
  mrr?: number | null;
  map?: number | null;
  top3_hit_rate?: number | null;
  confusion_matrix?: number[][] | null;
}

export interface MlCrossValidationFold {
  fold: number;
  roc_auc?: number | null;
  average_precision?: number | null;
  accuracy?: number | null;
  f1?: number | null;
  'elig_precision@1'?: number | null;
  'elig_ndcg@3'?: number | null;
  elig_mrr?: number | null;
  elig_map?: number | null;
}

export interface MlCrossValidationSummary {
  roc_auc_mean?: number | null;
  roc_auc_std?: number | null;
  pr_auc_mean?: number | null;
  pr_auc_std?: number | null;
  accuracy_mean?: number | null;
  accuracy_std?: number | null;
  f1_mean?: number | null;
  f1_std?: number | null;
  'precision@1_mean'?: number | null;
  'precision@1_std'?: number | null;
  'ndcg@3_mean'?: number | null;
  'ndcg@3_std'?: number | null;
  mrr_mean?: number | null;
  mrr_std?: number | null;
  map_mean?: number | null;
  map_std?: number | null;
  n_splits?: number | null;
  strategy?: string | null;
  cv_requests?: number | null;
  cv_samples?: number | null;
  folds?: MlCrossValidationFold[] | null;
}

export interface MlModelEvaluationSummary {
  version_id: string;
  model_version: string;
  model_type: string;
  selected_candidate?: string | null;
  dataset_type: 'synthetic' | 'genuine' | string;
  is_synthetic_training_data: boolean;
  dataset_source: string;
  dataset_version?: string | null;
  trained_at_utc?: string | null;
  evaluated_at_utc?: string | null;
  classification_threshold?: number | null;
  evaluated_records_count?: number | null;
  evaluated_requests_count?: number | null;
  unique_requests_total?: number | null;
  candidate_rows_total?: number | null;
  splits?: Record<string, any> | null;
  metrics: MlPipelineMetrics;
  cross_validation?: MlCrossValidationSummary | null;
  evaluation_methodology?: Record<string, any> | null;
  has_metrics: boolean;
  evaluation_split?: string;
  is_active_model?: boolean;
}

export interface MlVersionSummary {
  version_id: string;
  model_version: string;
  model_type?: string;
  status: string;
  trained_at_utc?: string | null;
  evaluated_at_utc?: string | null;
  classification_threshold?: number | null;
  evaluated_records_count?: number | null;
  evaluated_requests_count?: number | null;
  unique_requests_total?: number | null;
  candidate_rows_total?: number | null;
  splits?: Record<string, any> | null;
  dataset_version?: string;
  dataset_source?: string;
  dataset_type?: 'synthetic' | 'genuine' | string;
  is_synthetic_training_data?: boolean;
  rejection_reasons?: string[];
  evaluation_metrics?: Record<string, any>;
  cross_validation_5fold_groupkfold?: Record<string, any> | null;
  summary_metrics?: MlPipelineMetrics;
  has_metrics?: boolean;
}

export interface MlPipelineStatus {
  active_model_version: string;
  active_model_semantic_version: string;
  active_model_type: string;
  previous_model_version?: string | null;
  feature_schema_version: string;
  active_model_details?: MlModelEvaluationSummary | null;
  synthetic_evaluation?: MlModelEvaluationSummary | null;
  last_successful_training_date?: string | null;
  last_processed_checkpoint_utc?: string | null;
  last_sync_at_utc?: string | null;
  new_eligible_records_collected: number;
  total_eligible_records_collected: number;
  retrain_threshold: number;
  records_required_before_next_training: number;
  progress_percentage?: number;
  threshold_reached: boolean;
  current_training_status: string;
  training_lock?: {
    locked: boolean;
    owner_run_id?: string | null;
    expires_at_utc?: string | null;
  };
  last_training_run_id?: string | null;
  last_training_result: string;
  candidate_version?: string | null;
  candidate_decision?: string | null;
  candidate_evaluation_metrics?: MlPipelineMetrics;
  production_baseline_metrics?: MlPipelineMetrics;
  rejection_reasons?: string[];
  last_deployment_status: string;
  rollback_status?: Record<string, any> | null;
  rollback_history?: Array<Record<string, any>>;
  config?: Record<string, any>;
  versions?: MlVersionSummary[];
}

export interface AiDataStatsPayload {
  stats: {
    orders: {
      total_shipment_requests: number;
      completed: number;
      cancelled: number;
      rejected: number;
      pending: number;
      other_in_progress: number;
    };
    brokers: number;
    drivers: number;
    synthetic_orders: number;
    training: {
      genuine_labeled_outcomes: number;
      training_ready_records: number;
      labeled_but_not_training_ready: number;
      invalid_or_incomplete_orders_last_sync?: number | null;
      synthetic_orders_skipped_last_sync?: number | null;
      awaiting_synchronization: number;
      last_outcome_sync_at_utc?: string | null;
      last_trained_at_outcome_count: number;
      eligibility?: RetrainEligibility;
    };
    definitions?: Record<string, string>;
  };
  synced_at_utc: string;
  freshness: 'live' | 'cached';
  quota_exceeded: boolean;
  message?: string;
}

export interface RetrainEligibility {
  milestones: number[];
  minimum_required: number;
  valid_genuine_outcomes: number;
  last_trained_at_outcome_count: number;
  next_milestone: number | null;
  milestone_reached: boolean;
  remaining_to_next_milestone: number;
  manual_retraining_allowed: boolean;
}

export interface RetrainJob {
  job_id: string;
  status: 'queued' | 'running' | 'completed' | 'failed' | 'rejected_insufficient_data' | 'stale' | string;
  stage?: string;
  requested_by_email?: string;
  requested_at_utc?: string;
  started_at_utc?: string;
  finished_at_utc?: string;
  github_run_url?: string;
  pipeline_status?: string;
  promoted?: boolean;
  candidate_version?: string | null;
  active_version?: string | null;
  rejection_reasons?: string[] | null;
  message?: string;
}

export type ExportDataset = 'requests' | 'brokers' | 'drivers' | 'training-outcomes';

/** Thrown when Firebase's daily quota is exhausted, so pages can say so honestly. */
export class QuotaExceededError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'QuotaExceededError';
  }
}

async function getAdminAuthHeaders(): Promise<Record<string, string>> {
  const user = auth.currentUser;
  if (!user) {
    throw new Error('Admin session expired. Please sign in again.');
  }
  const token = await user.getIdToken();
  return {
    'Content-Type': 'application/json',
    Accept: 'application/json',
    Authorization: `Bearer ${token}`,
  };
}

async function adminFetch<T>(path: string, init: RequestInit): Promise<T> {
  const headers = await getAdminAuthHeaders();
  const controller = new AbortController();
  const timeoutId = window.setTimeout(() => controller.abort(), 50000);

  try {
    const response = await fetch(`${ADMIN_API_BASE_URL}${path}`, {
      ...init,
      headers: {
        ...headers,
        ...(init.headers as Record<string, string> | undefined),
      },
      signal: controller.signal,
    });

    const text = await response.text();
    let parsed: any = {};
    try {
      parsed = text ? JSON.parse(text) : {};
    } catch {
      parsed = { detail: text };
    }

    if (!response.ok) {
      const msg =
        parsed?.detail ||
        parsed?.message ||
        `Request failed with status ${response.status}`;
      const text = typeof msg === 'string' ? msg : JSON.stringify(msg);
      if (response.status === 429) throw new QuotaExceededError(text);
      throw new Error(text);
    }

    return parsed as T;
  } catch (err: any) {
    if (err?.name === 'AbortError') {
      throw new Error(
        'Server took too long to respond (Render cold start). Please retry in a few seconds.'
      );
    }
    throw err;
  } finally {
    window.clearTimeout(timeoutId);
  }
}

export const adminApiService = {
  createBroker: (payload: CreateBrokerPayload) =>
    adminFetch<AdminAccountCreatedResult>('/admin/brokers', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  updateBroker: (brokerId: string, payload: UpdateBrokerPayload) =>
    adminFetch<AdminActionResult>(`/admin/brokers/${encodeURIComponent(brokerId)}`, {
      method: 'PATCH',
      body: JSON.stringify(payload),
    }),

  resetBrokerPassword: (brokerId: string, payload: ResetPasswordPayload) =>
    adminFetch<AdminActionResult>(
      `/admin/brokers/${encodeURIComponent(brokerId)}/reset-password`,
      {
        method: 'POST',
        body: JSON.stringify(payload),
      }
    ),

  deleteBroker: (brokerId: string, force = false) =>
    adminFetch<AdminActionResult>(
      `/admin/brokers/${encodeURIComponent(brokerId)}?force=${force ? 'true' : 'false'}`,
      { method: 'DELETE' }
    ),

  createDriver: (payload: CreateDriverPayload) =>
    adminFetch<AdminAccountCreatedResult>('/admin/drivers', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  updateDriver: (driverId: string, payload: UpdateDriverPayload) =>
    adminFetch<AdminActionResult>(`/admin/drivers/${encodeURIComponent(driverId)}`, {
      method: 'PATCH',
      body: JSON.stringify(payload),
    }),

  resetDriverPassword: (driverId: string, payload: ResetPasswordPayload) =>
    adminFetch<AdminActionResult>(
      `/admin/drivers/${encodeURIComponent(driverId)}/reset-password`,
      {
        method: 'POST',
        body: JSON.stringify(payload),
      }
    ),

  deleteDriver: (driverId: string, force = false) =>
    adminFetch<AdminActionResult>(
      `/admin/drivers/${encodeURIComponent(driverId)}?force=${force ? 'true' : 'false'}`,
      { method: 'DELETE' }
    ),

  getAuthStatus: (uid: string) =>
    adminFetch<AdminActionResult>(`/admin/users/${encodeURIComponent(uid)}/auth-status`, {
      method: 'GET',
    }),

  createShipper: (payload: CreateShipperPayload) =>
    adminFetch<AdminAccountCreatedResult>('/admin/shippers', {
      method: 'POST',
      body: JSON.stringify({
        ...payload,
        auto_verify_email: true,
      }),
    }),

  deleteShipper: (uid: string) =>
    adminFetch<AdminActionResult>(`/admin/shippers/${encodeURIComponent(uid)}`, {
      method: 'DELETE',
    }),

  // Replaces the never-deployed `setAdminClaim` Cloud Function.
  setAdminClaim: (payload: {
    targetUid: string;
    role: string;
    email: string;
    displayName: string;
  }) =>
    adminFetch<AdminActionResult>('/admin/admins/claim', {
      method: 'POST',
      body: JSON.stringify({
        target_uid: payload.targetUid,
        role: payload.role,
        email: payload.email,
        display_name: payload.displayName,
      }),
    }),

  // Replaces the never-deployed `sendBroadcastNotification` Cloud Function.
  sendBroadcast: (payload: { title: string; message: string; targetAudience: string }) =>
    adminFetch<{ success: boolean; notification_id: string; total_sent: number }>(
      '/admin/notifications/broadcast',
      {
        method: 'POST',
        body: JSON.stringify({
          title: payload.title,
          message: payload.message,
          target_audience: payload.targetAudience,
        }),
      }
    ),

  getMlStatus: () =>
    adminFetch<MlPipelineStatus>('/admin/ml/status', {
      method: 'GET',
    }),

  syncMlOutcomes: () =>
    adminFetch<Record<string, any>>('/admin/ml/sync-outcomes', {
      method: 'POST',
    }),

  triggerMlRetraining: (force = false) =>
    adminFetch<Record<string, any>>('/admin/ml/trigger-retraining', {
      method: 'POST',
      body: JSON.stringify({ force }),
    }),

  rollbackMlModel: (reason: string, targetVersion?: string) =>
    adminFetch<Record<string, any>>('/admin/ml/rollback', {
      method: 'POST',
      body: JSON.stringify({
        target_version: targetVersion || null,
        reason,
      }),
    }),

  getAiDataStats: (refresh = true) =>
    adminFetch<AiDataStatsPayload>(`/admin/ml/data-stats?refresh=${refresh ? 'true' : 'false'}`, {
      method: 'GET',
    }),

  requestRetraining: () =>
    adminFetch<{ success: boolean; job: RetrainJob; eligibility: RetrainEligibility }>(
      '/admin/ml/retrain-request',
      { method: 'POST' }
    ),

  getRetrainJob: () =>
    adminFetch<{ job: RetrainJob | null; runner_configured: boolean }>('/admin/ml/retrain-job', {
      method: 'GET',
    }),

  /**
   * Downloads a complete CSV export built server-side from every Firestore
   * page. Nothing is saved unless the whole export succeeded.
   */
  downloadCsvExport: async (dataset: ExportDataset): Promise<{ rows: number; filename: string }> => {
    const headers = await getAdminAuthHeaders();
    const controller = new AbortController();
    const timeoutId = window.setTimeout(() => controller.abort(), 120000);
    try {
      const response = await fetch(`${ADMIN_API_BASE_URL}/admin/exports/${dataset}.csv`, {
        method: 'GET',
        headers: { Authorization: headers.Authorization, Accept: 'text/csv' },
        signal: controller.signal,
      });
      if (!response.ok) {
        let detail = `Export failed with status ${response.status}`;
        try {
          const j = await response.json();
          detail = j?.detail || detail;
        } catch {
          /* non-JSON error body */
        }
        if (response.status === 429) throw new QuotaExceededError(detail);
        throw new Error(detail);
      }
      const blob = await response.blob();
      const cd = response.headers.get('Content-Disposition') || '';
      const match = cd.match(/filename="([^"]+)"/);
      const filename = match?.[1] || `trucklink_${dataset}.csv`;
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = filename;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
      return { rows: Number(response.headers.get('X-Export-Row-Count') || 0), filename };
    } catch (err: any) {
      if (err?.name === 'AbortError') {
        throw new Error('Export timed out (the AI server may be waking up). Please retry.');
      }
      throw err;
    } finally {
      window.clearTimeout(timeoutId);
    }
  },
};
