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
  roc_auc?: number;
  average_precision?: number;
  pr_auc?: number;
  precision?: number;
  recall?: number;
  f1?: number;
  accuracy?: number;
  evaluated_request_groups?: number;
  'precision@1'?: number | null;
  'ndcg@1'?: number | null;
  'ndcg@3'?: number | null;
}

export interface MlVersionSummary {
  version_id: string;
  model_version: string;
  model_type?: string;
  status: string;
  trained_at_utc?: string;
  dataset_version?: string;
  is_synthetic_training_data?: boolean;
  rejection_reasons?: string[];
  evaluation_metrics?: Record<string, any>;
}

export interface MlPipelineStatus {
  active_model_version: string;
  active_model_semantic_version: string;
  active_model_type: string;
  previous_model_version?: string | null;
  feature_schema_version: string;
  last_successful_training_date?: string | null;
  last_processed_checkpoint_utc?: string | null;
  last_sync_at_utc?: string | null;
  new_eligible_records_collected: number;
  total_eligible_records_collected: number;
  retrain_threshold: number;
  records_required_before_next_training: number;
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
      throw new Error(typeof msg === 'string' ? msg : JSON.stringify(msg));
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
};
