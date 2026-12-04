import { httpsCallable } from 'firebase/functions';
import { auth, functions } from './firebase';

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

  createShipper: async (payload: CreateShipperPayload): Promise<AdminAccountCreatedResult> => {
    const fn = httpsCallable<
      {
        name: string;
        email: string;
        phone: string;
        password?: string;
        generatePassword: boolean;
      },
      AdminAccountCreatedResult
    >(functions, 'createShipperAccount');
    const res = await fn({
      name: payload.name,
      email: payload.email,
      phone: payload.phone,
      password: payload.password,
      generatePassword: payload.generate_password,
    });
    return res.data;
  },
};
