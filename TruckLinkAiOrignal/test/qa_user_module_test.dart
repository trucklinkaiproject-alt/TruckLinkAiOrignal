// ignore_for_file: subtype_of_sealed_class
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Services/recommendationApiService.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/userRequestDataModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Services/shipperOrderCancellationService.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';

class _StubRecApi implements RecommendationApiService {
  List<BrokerRecommendationModel> next = [];
  bool fail = false;

  @override
  Future<bool> warmUp() async => true;

  @override
  Future<bool> checkHealth() async => !fail;

  @override
  Future<List<BrokerRecommendationModel>> getRecommendations({
    required UserRequestDataModel request,
    Duration timeout = const Duration(seconds: 45),
    void Function()? onColdStartRetry,
  }) async {
    if (fail) throw Exception('AI recommendation API unreachable');
    return next;
  }
}

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);
  @override
  final String uid;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth(this.uid);
  final String? uid;
  @override
  User? get currentUser => uid == null ? null : _FakeUser(uid!);
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _FakeCol(this, path);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final txn = _FakeTxn(this);
    final res = await handler(txn);
    txn.pending.forEach((k, v) => docs[k] = {...?docs[k], ...v});
    return res;
  }
}

class _FakeCol extends Fake implements CollectionReference<Map<String, dynamic>> {
  _FakeCol(this.db, this.path);
  final _FakeFirestore db;
  @override
  final String path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _FakeDoc(db, '$path/$id');
}

class _FakeDoc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _FakeDoc(this.db, this.path);
  final _FakeFirestore db;
  @override
  final String path;
  @override
  CollectionReference<Map<String, dynamic>> collection(String name) =>
      _FakeCol(db, '$path/$name');
}

class _FakeSnap extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeSnap(this._data);
  final Map<String, dynamic>? _data;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data == null ? null : Map.of(_data);
}

class _FakeTxn extends Fake implements Transaction {
  _FakeTxn(this.db);
  final _FakeFirestore db;
  final Map<String, Map<String, dynamic>> pending = {};
  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> ref,
  ) async =>
      _FakeSnap(db.docs[ref.path]) as DocumentSnapshot<T>;

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    pending[ref.path] = data as Map<String, dynamic>;
    return this;
  }
}

UserRequestDataModel _sampleReq({
  String userUid = 'usr_shipper_1',
  String vehicleType = 'Container',
}) =>
    UserRequestDataModel(
      userUid: userUid,
      pickupCity: 'Lahore',
      dropCity: 'Islamabad',
      pickupComp: 'Gulberg III, Lahore',
      dropComp: 'Blue Area, Islamabad',
      itemType: 'Glass',
      additionalInfo: 'Handle with care',
      weight: 700,
      quantity: 2,
      orderId: 'ord_usr_qa_1',
      orderNo: '101',
      vehicleType: vehicleType,
      pickupLat: 31.5204,
      pickupLng: 74.3587,
      dropLat: 33.6844,
      dropLng: 73.0479,
      status: 'pending',
      date: '2026-12-16',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('User/Shipper Module QA Suite (TC-USR-01 .. TC-USR-08)', () {
    test('TC-USR-01: validates coordinates & readable addresses and rejects invalid coordinates/placeholders', () {
      expect(ReverseGeocodingService.areValidCoordinates(31.5204, 74.3587), isTrue);
      expect(ReverseGeocodingService.areValidCoordinates(0.0, 0.0), isFalse);
      expect(ReverseGeocodingService.areValidCoordinates(95.0, 74.0), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress('Selected Location'), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress('31.52040, 74.35870'), isFalse);
      expect(
        ReverseGeocodingService.isValidReadableAddress('Gulberg III, Lahore, Pakistan'),
        isTrue,
      );
    });

    test('TC-USR-02: serializes non-PII shipment request payload cleanly for FastAPI', () {
      final req = _sampleReq();
      req.brokerId = 'brk_qa_1';
      req.recommendedBrokerId = 'brk_qa_1';
      req.candidateBrokerIds = ['brk_qa_1'];
      final map = req.toMap();
      expect(map['user_uid'], 'usr_shipper_1');
      expect(map['vehicleType'], 'Container');
      expect(map['pickupLat'], 31.5204);
      expect(map['pickupLng'], 74.3587);
      expect(map['itemType'], 'Glass');
      expect(map['weight'], 700);
      expect(map['quantity'], 2);
      expect(map['was_ai_recommended'], isTrue);
    });

    test('TC-USR-03: BrokerRecommendationCubit parses Top-1 AI recommendation & handles empty state', () async {
      final api = _StubRecApi();
      api.next = [
        BrokerRecommendationModel.fromJson({
          'rank': 1,
          'broker_id': 'brk_qa_1',
          'broker_name': 'Alpha Freight',
          'broker_rating': 4.9,
          'total_reviews': 30,
          'nearest_driver_distance_km': 6.4,
          'active_drivers_count': 2,
          'broker_completion_rate': 96.0,
          'broker_cancellation_rate': 2.0,
          'recommendation_score': 0.94,
          'recommendation_reasons': ['Driver 6.4 km away', '96% completion'],
        }),
      ];
      final cubit = BrokerRecommendationCubit(apiService: api);
      final req = _sampleReq(vehicleType: 'Truck');

      await cubit.fetchRecommendations(request: req);
      expect(cubit.state, isA<BrokerRecommendationLoadedState>());
      final loaded = cubit.state as BrokerRecommendationLoadedState;
      expect(loaded.recommendations, hasLength(1));
      expect(loaded.recommendations.first.brokerId, 'brk_qa_1');

      cubit.skipDueToNoEligibleBrokers('Truck');
      expect(cubit.state, isA<BrokerRecommendationEmptyState>());
      await cubit.close();
    });

    test('TC-USR-04: BrokerRecommendationCubit emits ErrorState cleanly when API fails', () async {
      final api = _StubRecApi()..fail = true;
      final cubit = BrokerRecommendationCubit(apiService: api);
      final req = _sampleReq(vehicleType: 'Van');

      await cubit.fetchRecommendations(request: req);
      expect(cubit.state, isA<BrokerRecommendationErrorState>());
      await cubit.close();
    });

    test('TC-USR-05: Shipper cancels pre-assignment order across all 3 Firestore mirrors with reversal bookkeeping', () async {
      final db = _FakeFirestore();
      for (final path in [
        'Orders/ord_qa_1',
        'User/usr_1/Requests/ord_qa_1',
        'Broker/brk_1/IncomingRequests/ord_qa_1',
      ]) {
        db.docs[path] = {
          'userUid': 'usr_1',
          'brokerId': 'brk_1',
          'status': 'accepted',
          'shipper_decision': 'accepted',
          'customer_fare': 12000,
        };
      }
      final svc = ShipperOrderCancellationService(
        firestore: db,
        auth: _FakeAuth('usr_1'),
      );
      final res = await svc.cancelRequest('ord_qa_1');
      expect(res.success, isTrue);
      expect(db.docs['Orders/ord_qa_1']?['status'], 'cancelled');
      expect(db.docs['Orders/ord_qa_1']?['cancelled_by'], 'shipper');
      expect(db.docs['User/usr_1/Requests/ord_qa_1']?['status'], 'cancelled');
      expect(db.docs['Broker/brk_1/IncomingRequests/ord_qa_1']?['status'], 'cancelled');
    });

    test('TC-USR-06: Shipper cancellation is blocked once a driver is assigned or in transit', () {
      expect(
        ShipperOrderCancellationService.evaluate(
          {'userUid': 'usr_1', 'status': 'accepted', 'assigned_driver_id': 'drv_1'},
          uid: 'usr_1',
        ),
        ShipperCancelEligibility.driverAssigned,
      );
      expect(
        ShipperOrderCancellationService.evaluate(
          {'userUid': 'usr_1', 'status': 'in_transit', 'assigned_driver_id': 'drv_1'},
          uid: 'usr_1',
        ),
        ShipperCancelEligibility.driverAssigned,
      );
      expect(
        ShipperOrderCancellationService.evaluate(
          {'userUid': 'other_user', 'status': 'pending'},
          uid: 'usr_1',
        ),
        ShipperCancelEligibility.notOwner,
      );
    });

    test('TC-USR-07: User module Dark Theme isolation does not mutate Broker or Driver theme states', () async {
      SharedPreferences.setMockInitialValues({});
      final userTheme = ThemeCubit();
      final brokerTheme = BrokerThemeCubit();
      final driverTheme = DriverThemeCubit();

      await userTheme.setDarkMode(true, uid: 'usr_1');
      expect(userTheme.state, ThemeMode.dark);
      expect(brokerTheme.state, ThemeMode.light);
      expect(driverTheme.state, ThemeMode.light);

      await userTheme.close();
      await brokerTheme.close();
      await driverTheme.close();
    });

    test('TC-USR-08: User offer-response guard enforces ownership and rejects duplicate offer responses', () {
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'usr_1',
          ownerUid: 'usr_1',
          requestData: {'status': 'fare_offered', 'shipper_decision': 'waiting'},
        ),
        isNull,
      );
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'usr_other',
          ownerUid: 'usr_1',
          requestData: {'status': 'fare_offered', 'shipper_decision': 'waiting'},
        ),
        isNotNull,
      );
      expect(
        UserCubit.validateOfferResponseEligibility(
          authenticatedUid: 'usr_1',
          ownerUid: 'usr_1',
          requestData: {'status': 'accepted', 'shipper_decision': 'accepted'},
        ),
        isNotNull,
      );
    });
  });
}
