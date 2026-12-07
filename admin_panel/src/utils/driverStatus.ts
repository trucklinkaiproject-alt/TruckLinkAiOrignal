import { DriverProfile } from '../types/models';

export interface EvaluatedDriverStatus {
  isEmailVerified: boolean;
  verificationLabel: 'Verified' | 'Waiting for Verification';
  accountStatusLabel: 'Pending Verification' | 'Active' | 'Blocked';
  isNetworkActive: boolean;
  networkLabel:
    | 'Active'
    | 'Pending Verification'
    | 'Waiting for Broker Response'
    | 'Rejected'
    | 'Removed'
    | 'Unassigned';
  vehicleTypeLabel: string;
  isOnboarded: boolean;
  vehicleOnboardingLabel: 'Completed' | 'Pending';
  isOnline: boolean;
  presenceLabel: 'Online' | 'Offline' | 'On Ride';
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
 * Evaluates a Driver's Email Verification, Account Status, Broker Network
 * Membership, Vehicle Onboarding, Online/Offline Presence, and Assignment
 * Availability strictly from authoritative fields — never inventing
 * Verified, Active, Online, or Trailer defaults.
 */
export function evaluateAdminDriverStatus(
  driver: DriverProfile & Record<string, any>,
  options?: { authEmailVerified?: boolean | null; nowMs?: number }
): EvaluatedDriverStatus {
  const accountStatus = String(driver.status || '').toLowerCase().trim();
  const verifStr = String(driver.verification_status || driver.verificationStatus || '').toLowerCase().trim();
  const netStr = String(driver.network_status || driver.networkStatus || '').toLowerCase().trim();
  const reqStr = String(driver.request_status || driver.requestStatus || '').toLowerCase().trim();
  const brokerId = String(driver.brokerId || driver.broker_id || '').trim();

  // 1. Email Verification Status (NEVER convert missing field into Verified)
  let isEmailVerified = false;
  if (options?.authEmailVerified === true) {
    isEmailVerified = true;
  } else if (options?.authEmailVerified === false) {
    isEmailVerified = false;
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

  const verificationLabel = isEmailVerified ? 'Verified' : 'Waiting for Verification';

  // 2. Account Status
  const isAccountBlocked =
    accountStatus === 'blocked' ||
    accountStatus === 'suspended' ||
    accountStatus === 'deleted' ||
    accountStatus === 'inactive';

  const accountStatusLabel: EvaluatedDriverStatus['accountStatusLabel'] = isAccountBlocked
    ? 'Blocked'
    : !isEmailVerified
      ? 'Pending Verification'
      : 'Active';

  // 3. Vehicle Details & Onboarding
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
    rawVNum.toLowerCase() !== 'not specified';

  const isOnboarded =
    driver.truck_details_completed === true ||
    driver.truckDetailsCompleted === true ||
    driver.onboarding_completed === true ||
    driver.onboardingCompleted === true ||
    (hasVehicleType && hasVehicleNumber);

  const vehicleTypeLabel = hasVehicleType ? rawVType : 'Not Added';
  const vehicleOnboardingLabel: EvaluatedDriverStatus['vehicleOnboardingLabel'] = isOnboarded
    ? 'Completed'
    : 'Pending';

  // 4. Broker Network Membership Status
  let networkLabel: EvaluatedDriverStatus['networkLabel'];
  let isNetworkActive = false;
  if (!isEmailVerified) {
    networkLabel = 'Pending Verification';
  } else if (netStr === 'rejected' || reqStr === 'rejected') {
    networkLabel = 'Rejected';
  } else if (netStr === 'removed') {
    networkLabel = 'Removed';
  } else if (
    reqStr === 'pending' ||
    netStr === 'pending_broker_response' ||
    netStr === 'pending'
  ) {
    networkLabel = 'Waiting for Broker Response';
  } else if (!brokerId) {
    networkLabel = 'Unassigned';
  } else {
    networkLabel = 'Active';
    isNetworkActive = true;
  }

  if (!isEmailVerified || isAccountBlocked) {
    return {
      isEmailVerified,
      verificationLabel,
      accountStatusLabel,
      isNetworkActive,
      networkLabel,
      vehicleTypeLabel,
      isOnboarded,
      vehicleOnboardingLabel,
      isOnline: false,
      presenceLabel: 'Offline',
      isOnRide: false,
      isAvailable: false,
      assignmentLabel: 'Unavailable',
    };
  }

  const availStr = String(driver.availabilityStatus || driver.availability_status || '')
    .toLowerCase()
    .trim();
  const lastSeenMs = parseTimestampMs(driver.last_seen);
  // Only inspect real location timestamps (never updated_at)
  const lastLocMs = parseTimestampMs(
    driver.last_location_update ?? driver.currentLocation?.updatedAt
  );
  const latestHeartbeatMs =
    lastSeenMs !== null && lastLocMs !== null
      ? Math.max(lastSeenMs, lastLocMs)
      : (lastSeenMs ?? lastLocMs);

  const nowMs = options?.nowMs ?? Date.now();
  const hasFreshHeartbeat =
    latestHeartbeatMs !== null && nowMs - latestHeartbeatMs <= STALE_THRESHOLD_MS;
  const hasLivePresence =
    driver.manual_offline !== true && hasValidGpsCoords(driver) && hasFreshHeartbeat;

  const isOnRide =
    driver.has_active_ride === true ||
    Boolean(String(driver.current_order_id || '').trim()) ||
    availStr === 'on_ride' ||
    availStr === 'onride' ||
    availStr === 'on_trip' ||
    availStr === 'ontrip' ||
    availStr === 'busy';

  if (isOnRide) {
    const isConnectedNow =
      hasLivePresence &&
      (availStr === 'online' ||
        availStr.includes('ride') ||
        availStr.includes('trip') ||
        availStr === 'busy');
    return {
      isEmailVerified: true,
      verificationLabel: 'Verified',
      accountStatusLabel,
      isNetworkActive,
      networkLabel,
      vehicleTypeLabel,
      isOnboarded,
      vehicleOnboardingLabel,
      isOnline: isConnectedNow,
      presenceLabel: 'On Ride',
      isOnRide: true,
      isAvailable: false,
      assignmentLabel: 'On Ride',
    };
  }

  if (availStr !== 'online' || !hasLivePresence || !isOnboarded || !hasVehicleType) {
    return {
      isEmailVerified: true,
      verificationLabel: 'Verified',
      accountStatusLabel,
      isNetworkActive,
      networkLabel,
      vehicleTypeLabel,
      isOnboarded,
      vehicleOnboardingLabel,
      isOnline: false,
      presenceLabel: 'Offline',
      isOnRide: false,
      isAvailable: false,
      assignmentLabel: 'Unavailable',
    };
  }

  const isAvailable = (driver.vehicleAvailable ?? driver.vehicle_available) !== false;
  return {
    isEmailVerified: true,
    verificationLabel: 'Verified',
    accountStatusLabel,
    isNetworkActive,
    networkLabel,
    vehicleTypeLabel,
    isOnboarded,
    vehicleOnboardingLabel,
    isOnline: true,
    presenceLabel: 'Online',
    isOnRide: false,
    isAvailable,
    assignmentLabel: isAvailable ? 'Available' : 'Unavailable',
  };
}
