import { BrokerProfile, DriverProfile } from '../types/models';

export interface EvaluatedDriverStatus {
  isEmailVerified: boolean;
  isOnboarded: boolean;
  isPendingBrokerApproval: boolean;
  isNetworkActive: boolean;
  accountStatusLabel: 'Pending Verification' | 'Active' | 'Blocked';
  onboardingLabel: 'Waiting for Onboarding' | 'Onboarding Completed';
  verificationLabel:
    | 'Driver Verification Pending'
    | 'Driver Onboarding Pending'
    | 'Pending from Broker'
    | 'Verified';
  vehicleTypeLabel: string;
  vehicleNumberLabel: string;
  presenceLabel: 'On Ride' | 'Online' | 'Offline';
  isOnline: boolean;
  isOnRide: boolean;
  isAvailable: boolean;
  assignmentLabel: 'Available' | 'Unavailable' | 'On Ride';
}

const STALE_THRESHOLD_MS = 120 * 1000;

function parseTimestampMs(raw: unknown): number | null {
  if (!raw) return null;
  if (typeof raw === 'number' && Number.isFinite(raw)) return raw;
  if (raw instanceof Date) return raw.getTime();
  if (typeof raw === 'string') {
    const parsed = Date.parse(raw);
    return Number.isNaN(parsed) ? null : parsed;
  }
  if (typeof raw === 'object') {
    const obj = raw as { toMillis?: () => number; seconds?: number };
    if (typeof obj.toMillis === 'function') return obj.toMillis();
    if (typeof obj.seconds === 'number') return obj.seconds * 1000;
  }
  return null;
}

function hasValidGpsCoords(d: DriverProfile & Record<string, any>): boolean {
  const lat = d.currentLocation?.latitude ?? d.driverLatitude ?? d.driver_latitude ?? d.latitude;
  const lng = d.currentLocation?.longitude ?? d.driverLongitude ?? d.driver_longitude ?? d.longitude;
  if (typeof lat !== 'number' || typeof lng !== 'number') return false;
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return false;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
  if (lat === 0 && lng === 0) return false;
  return true;
}

/**
 * Computes a Broker's own account/presence label for the Broker Network section.
 * Strictly represents only Broker state (Online / Offline / Active), never Driver state.
 */
export function evaluateBrokerNetworkStatus(
  broker?: BrokerProfile & Record<string, any>
): { label: 'Online' | 'Offline' | 'Active'; variant: 'success' | 'neutral' | 'info' } {
  if (!broker) {
    return { label: 'Active', variant: 'info' };
  }
  const st = String(broker.status || '').toLowerCase().trim();
  const avail = String(
    broker.availability_status || broker.availabilityStatus || ''
  ).toLowerCase().trim();
  if (avail === 'offline' || st === 'offline') {
    return { label: 'Offline', variant: 'neutral' };
  }
  if (avail === 'online' || broker.isOnline === true || broker.is_online === true) {
    return { label: 'Online', variant: 'success' };
  }
  return { label: 'Active', variant: 'info' };
}

/**
 * Centralized, independent evaluation of all Admin Panel Driver status categories:
 * - Onboarding: Waiting for Onboarding / Onboarding Completed
 * - Verification: Driver Verification Pending / Driver Onboarding Pending / Pending from Broker / Verified
 * - Presence: On Ride > Online > Offline (On Ride takes priority over Online/Offline)
 * - Account Status: Pending Verification / Active / Blocked
 */
export function evaluateAdminDriverStatus(
  driver: DriverProfile & Record<string, any>,
  options?: { authEmailVerified?: boolean | null; nowMs?: number; hasActiveOrder?: boolean }
): EvaluatedDriverStatus {
  const accountStatus = String(driver.status || '').toLowerCase().trim();
  const verifStr = String(driver.verification_status || driver.verificationStatus || '').toLowerCase().trim();
  const netStr = String(driver.network_status || driver.networkStatus || '').toLowerCase().trim();
  const reqStr = String(driver.request_status || driver.requestStatus || '').toLowerCase().trim();
  const brokerId = String(driver.brokerId || driver.broker_id || '').trim();

  // 1. Email Verification Status (Firebase Auth / Admin-created authoritative; missing != Verified)
  const isCreatedByAdmin =
    driver.created_by_admin === true || driver.createdByAdmin === true;
  const adminVerifiedFlag =
    driver.email_verified_by_admin ?? driver.emailVerifiedByAdmin;

  let isEmailVerified = false;
  if (options?.authEmailVerified === true) {
    isEmailVerified = true;
  } else if (options?.authEmailVerified === false) {
    isEmailVerified = false;
  } else if (isCreatedByAdmin && adminVerifiedFlag !== false) {
    // Super Admin-created drivers are verified at creation unless explicitly marked false.
    isEmailVerified = true;
  } else if (
    driver.email_verified === false ||
    driver.emailVerified === false ||
    verifStr.includes('waiting') ||
    verifStr.includes('unverified') ||
    verifStr.includes('not verified') ||
    accountStatus === 'unverified' ||
    accountStatus === 'waiting_for_email_verification' ||
    netStr === 'pending_verification'
  ) {
    isEmailVerified = false;
  } else if (driver.email_verified === true || driver.emailVerified === true) {
    isEmailVerified = true;
  }

  // 2. Vehicle Details & Onboarding
  const rawVType = String(driver.vehicleType || driver.vehicle_type || '').trim();
  const rawVNum = String(driver.vehicleNumber || driver.vehicle_number || '').trim();
  const hasVehicleType =
    rawVType.length > 0 &&
    rawVType.toLowerCase() !== 'null' &&
    rawVType.toLowerCase() !== 'not added' &&
    rawVType.toLowerCase() !== 'not set';
  const hasVehicleNumber =
    rawVNum.length > 0 &&
    rawVNum.toLowerCase() !== 'null' &&
    rawVNum.toLowerCase() !== 'not added' &&
    rawVNum.toLowerCase() !== 'not specified';

  const isOnboarded =
    (hasVehicleType && hasVehicleNumber) ||
    (isCreatedByAdmin &&
      (driver.truck_details_completed === true ||
        driver.truckDetailsCompleted === true ||
        driver.onboarding_completed === true ||
        driver.onboardingCompleted === true));
  const vehicleTypeLabel = hasVehicleType ? rawVType : 'Not Added';
  const vehicleNumberLabel = hasVehicleNumber ? rawVNum : 'Not Added';
  const onboardingLabel: EvaluatedDriverStatus['onboardingLabel'] = isOnboarded
    ? 'Onboarding Completed'
    : 'Waiting for Onboarding';

  // 3. Broker Approval / Network Membership
  const isPendingBrokerApproval =
    reqStr === 'pending' ||
    netStr === 'pending_broker_response' ||
    netStr === 'pending';
  const isRejectedOrRemoved =
    netStr === 'rejected' || reqStr === 'rejected' || netStr === 'removed';
  const isNetworkActive =
    isEmailVerified &&
    Boolean(brokerId) &&
    !isPendingBrokerApproval &&
    !isRejectedOrRemoved;

  // 4. Unified Verification Section Label
  let verificationLabel: EvaluatedDriverStatus['verificationLabel'];
  if (!isEmailVerified) {
    verificationLabel = 'Driver Verification Pending';
  } else if (!isOnboarded) {
    verificationLabel = 'Driver Onboarding Pending';
  } else if (isPendingBrokerApproval) {
    verificationLabel = 'Pending from Broker';
  } else {
    verificationLabel = 'Verified';
  }

  // 5. Account Status (Pending Verification | Active | Blocked)
  const isAccountBlocked =
    accountStatus === 'blocked' ||
    accountStatus === 'suspended' ||
    accountStatus === 'deleted' ||
    accountStatus === 'inactive';

  const accountStatusLabel: EvaluatedDriverStatus['accountStatusLabel'] = isAccountBlocked
    ? 'Blocked'
    : !isEmailVerified || !isOnboarded || isPendingBrokerApproval
      ? 'Pending Verification'
      : 'Active';

  if (accountStatusLabel !== 'Active') {
    return {
      isEmailVerified,
      isOnboarded,
      isPendingBrokerApproval,
      isNetworkActive,
      accountStatusLabel,
      onboardingLabel,
      verificationLabel,
      vehicleTypeLabel,
      vehicleNumberLabel,
      presenceLabel: 'Offline',
      isOnline: false,
      isOnRide: false,
      isAvailable: false,
      assignmentLabel: 'Unavailable',
    };
  }

  // 6. Presence (Online | Offline ONLY) and separate Ride/Assignment state
  const availStr = String(driver.availabilityStatus || driver.availability_status || '')
    .toLowerCase()
    .trim();
  const lastHeartbeatMs = parseTimestampMs(driver.last_heartbeat ?? driver.lastHeartbeat);
  const lastSeenMs = parseTimestampMs(driver.last_seen);
  const lastLocMs = parseTimestampMs(
    driver.last_location_update ?? driver.currentLocation?.updatedAt
  );
  const validHbTimestamps = [lastHeartbeatMs, lastSeenMs, lastLocMs].filter(
    (t): t is number => t !== null
  );
  const latestHeartbeatMs =
    validHbTimestamps.length > 0 ? Math.max(...validHbTimestamps) : null;

  const nowMs = options?.nowMs ?? Date.now();
  const hasFreshHeartbeat =
    latestHeartbeatMs !== null && nowMs - latestHeartbeatMs <= STALE_THRESHOLD_MS;
  const hasLivePresence =
    driver.manual_offline !== true && hasValidGpsCoords(driver) && hasFreshHeartbeat;

  const isOnRide =
    options?.hasActiveOrder === true ||
    driver.has_active_ride === true ||
    Boolean(String(driver.current_order_id || '').trim()) ||
    availStr === 'on_ride' ||
    availStr === 'onride' ||
    availStr === 'on_trip' ||
    availStr === 'ontrip' ||
    availStr === 'busy';

  if (isOnRide) {
    return {
      isEmailVerified: true,
      isOnboarded: true,
      isPendingBrokerApproval: false,
      isNetworkActive,
      accountStatusLabel,
      onboardingLabel,
      verificationLabel,
      vehicleTypeLabel,
      vehicleNumberLabel,
      presenceLabel: 'On Ride',
      isOnline: false,
      isOnRide: true,
      isAvailable: false,
      assignmentLabel: 'On Ride',
    };
  }

  if (availStr !== 'online' || !hasLivePresence) {
    return {
      isEmailVerified: true,
      isOnboarded: true,
      isPendingBrokerApproval: false,
      isNetworkActive,
      accountStatusLabel,
      onboardingLabel,
      verificationLabel,
      vehicleTypeLabel,
      vehicleNumberLabel,
      presenceLabel: 'Offline',
      isOnline: false,
      isOnRide: false,
      isAvailable: false,
      assignmentLabel: 'Unavailable',
    };
  }

  const isAvailable = (driver.vehicleAvailable ?? driver.vehicle_available) !== false;
  return {
    isEmailVerified: true,
    isOnboarded: true,
    isPendingBrokerApproval: false,
    isNetworkActive,
    accountStatusLabel,
    onboardingLabel,
    verificationLabel,
    vehicleTypeLabel,
    vehicleNumberLabel,
    presenceLabel: 'Online',
    isOnline: true,
    isOnRide: false,
    isAvailable,
    assignmentLabel: isAvailable ? 'Available' : 'Unavailable',
  };
}
