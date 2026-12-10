import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerChatInboxPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';

void main() {
  group('UserCubit offer response validation', () {
    test('isOfferPendingStatus matches Broker offer statuses only', () {
      expect(UserCubit.isOfferPendingStatus('fare_offered'), isTrue);
      expect(UserCubit.isOfferPendingStatus('offer_sent'), isTrue);
      expect(UserCubit.isOfferPendingStatus('offer_sent_by_broker'), isTrue);
      expect(UserCubit.isOfferPendingStatus('quoted'), isTrue);
      expect(UserCubit.isOfferPendingStatus('waiting_for_shipper'), isTrue);

      expect(UserCubit.isOfferPendingStatus('pending'), isFalse);
      expect(UserCubit.isOfferPendingStatus('accepted'), isFalse);
      expect(UserCubit.isOfferPendingStatus('rejected'), isFalse);
      expect(UserCubit.isOfferPendingStatus('cancelled'), isFalse);
    });

    test('validateOfferResponseEligibility enforces ownership and single response', () {
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'user_1',
          ownerUid: 'user_1',
          requestData: {'status': 'fare_offered', 'shipper_decision': 'waiting'},
        ),
        isNull,
      );

      // Different user cannot respond
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'user_2',
          ownerUid: 'user_1',
          requestData: {'status': 'fare_offered', 'shipper_decision': 'waiting'},
        ),
        isNotNull,
      );

      // Already accepted or rejected cannot respond again
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'user_1',
          ownerUid: 'user_1',
          requestData: {'status': 'accepted', 'shipper_decision': 'accepted'},
        ),
        isNotNull,
      );
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'user_1',
          ownerUid: 'user_1',
          requestData: {'status': 'rejected', 'shipper_decision': 'rejected'},
        ),
        isNotNull,
      );
    });
  });

  group('BrokerDriverNetworkCubit.evaluatePresence', () {
    final now = DateTime(2026, 12, 7, 12, 0, 0);
    final fresh = now.subtract(const Duration(seconds: 15));
    final stale = now.subtract(const Duration(seconds: 180));

    test('offline driver with vehicle_available=true and status=active remains Offline', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'vehicle_available': true,
        'availability_status': 'offline',
        'last_seen': fresh,
      }, now: now);

      expect(res.isOnline, isFalse);
      expect(res.presenceLabel, 'Offline');
      expect(res.isAvailableForAssignment, isFalse);
    });

    test('genuinely online driver with fresh heartbeat, valid GPS, and completed onboarding shows Online and Available', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'truck_details_completed': true,
        'vehicle_type': 'Truck',
        'vehicle_number': 'LEA-1234',
        'availability_status': 'online',
        'manual_offline': false,
        'vehicle_available': true,
        'driver_latitude': 33.6844,
        'driver_longitude': 73.0479,
        'last_seen': fresh,
      }, now: now);

      expect(res.isOnline, isTrue);
      expect(res.isOnTrip, isFalse);
      expect(res.presenceLabel, 'Online');
      expect(res.isAvailableForAssignment, isTrue);
      expect(res.availabilityLabel, 'Available');
    });

    test('verified driver without completed vehicle onboarding remains Offline', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'truck_details_completed': false,
        'availability_status': 'online',
        'manual_offline': false,
        'vehicle_available': true,
        'driver_latitude': 33.6844,
        'driver_longitude': 73.0479,
        'last_seen': fresh,
      }, now: now);

      expect(res.isEmailVerified, isTrue);
      expect(res.isOnline, isFalse);
      expect(res.presenceLabel, 'Offline');
      expect(res.availabilityLabel, 'Unavailable');
    });

    test('online driver without valid GPS coordinates shows Offline', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'truck_details_completed': true,
        'availability_status': 'online',
        'manual_offline': false,
        'vehicle_available': true,
        'last_seen': fresh,
      }, now: now);

      expect(res.isOnline, isFalse);
      expect(res.presenceLabel, 'Offline');
    });

    test('online driver with valid GPS and vehicle_available=false shows Online and Unavailable separately', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'truck_details_completed': true,
        'availability_status': 'online',
        'manual_offline': false,
        'vehicle_available': false,
        'driver_latitude': 33.6844,
        'driver_longitude': 73.0479,
        'last_seen': fresh,
      }, now: now);

      expect(res.isOnline, isTrue);
      expect(res.presenceLabel, 'Online');
      expect(res.isAvailableForAssignment, isFalse);
      expect(res.availabilityLabel, 'Unavailable');
    });

    test('manual_offline=true overrides availability_status=online and fresh heartbeat', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'availability_status': 'online',
        'manual_offline': true,
        'vehicle_available': true,
        'last_seen': fresh,
      }, now: now);

      expect(res.isOnline, isFalse);
      expect(res.presenceLabel, 'Offline');
    });

    test('stale or missing heartbeat shows Offline', () {
      final staleRes = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'availability_status': 'online',
        'vehicle_available': true,
        'last_seen': stale,
      }, now: now);
      expect(staleRes.isOnline, isFalse);
      expect(staleRes.presenceLabel, 'Offline');

      final missingRes = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'availability_status': 'online',
        'vehicle_available': true,
      }, now: now);
      expect(missingRes.isOnline, isFalse);
      expect(missingRes.presenceLabel, 'Offline');
    });

    test('on_ride or active ride driver preserves On Ride even with stale heartbeat or missing GPS', () {
      // A verified driver (unverified drivers are always Unavailable).
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'availability_status': 'on_ride',
        'vehicle_available': false,
        'last_location_update': stale,
      }, now: now);

      expect(res.isOnline, isFalse);
      expect(res.isOnTrip, isTrue);
      expect(res.availabilityLabel, 'On Ride');
      expect(res.isAvailableForAssignment, isFalse);

      final activeOrderRes = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'has_active_ride': true,
        'availability_status': 'offline',
      }, now: now);
      expect(activeOrderRes.isOnTrip, isTrue);
      expect(activeOrderRes.availabilityLabel, 'On Ride');
      expect(activeOrderRes.isAvailableForAssignment, isFalse);
    });

    test('unverified driver never appears Online or Available even with online/vehicle_available flags', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'unverified',
        'email_verified': false,
        'verification_status': 'Waiting for Verification',
        'network_status': 'pending_verification',
        'availability_status': 'online',
        'vehicle_available': true,
        'driver_latitude': 33.6844,
        'driver_longitude': 73.0479,
        'last_seen': fresh,
      }, now: now);

      expect(res.isEmailVerified, isFalse);
      expect(res.verificationLabel, 'Waiting for Verification');
      expect(res.isNetworkActive, isFalse);
      expect(res.networkStatusLabel, 'Pending Verification');
      expect(res.isOnline, isFalse);
      expect(res.presenceLabel, 'Offline');
      expect(res.isAvailableForAssignment, isFalse);
      expect(res.availabilityLabel, 'Unavailable');
    });

    test('verified driver awaiting Broker acceptance shows Waiting for Broker Response and Offline', () {
      final res = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'email_verified': true,
        'request_status': 'pending',
        'network_status': 'pending_broker_response',
        'availability_status': 'online',
        'vehicle_available': true,
        'driver_latitude': 33.6844,
        'driver_longitude': 73.0479,
        'last_seen': fresh,
      }, now: now);

      expect(res.isEmailVerified, isTrue);
      expect(res.isNetworkActive, isFalse);
      expect(res.networkStatusLabel, 'Waiting for Broker Response');
      expect(res.isOnline, isFalse);
      expect(res.availabilityLabel, 'Unavailable');
    });
  });

  group('BrokerChatInboxPage.normalizeParticipantRole', () {
    test('maps driver, user/shipper, and broker roles accurately', () {
      expect(BrokerChatInboxPage.normalizeParticipantRole('driver'), 'Driver');
      expect(BrokerChatInboxPage.normalizeParticipantRole('Driver'), 'Driver');
      expect(BrokerChatInboxPage.normalizeParticipantRole('transporter'), 'Driver');
      expect(BrokerChatInboxPage.normalizeParticipantRole('user'), 'Customer');
      expect(BrokerChatInboxPage.normalizeParticipantRole('shipper'), 'Customer');
      expect(BrokerChatInboxPage.normalizeParticipantRole('Customer'), 'Customer');
      expect(BrokerChatInboxPage.normalizeParticipantRole('broker'), 'Broker');
      expect(BrokerChatInboxPage.normalizeParticipantRole(''), '');
    });
  });
}
