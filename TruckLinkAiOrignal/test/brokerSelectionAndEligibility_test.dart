import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Core/Services/recommendationApiService.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/userRequestDataModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerselectionpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/aiRecommendationCard.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqstate.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerState.dart';

class _FakeApiService implements RecommendationApiService {
  List<BrokerRecommendationModel> nextResponse = [];
  int callCount = 0;

  @override
  Future<List<BrokerRecommendationModel>> getRecommendations({
    required UserRequestDataModel request,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    callCount++;
    return nextResponse.isNotEmpty ? [nextResponse.first] : [];
  }

  @override
  Future<bool> checkHealth() async => true;
}

class _StubGetBrokerCubit extends Cubit<GetBrokerState> implements GetBrokerCubit {
  _StubGetBrokerCubit() : super(GetBrokerInitialState());

  @override
  List<Map<String, dynamic>> brokers = [];
  @override
  List<Map<String, dynamic>> offlineBrokers = [];
  @override
  Map<String, dynamic> selectedBroker = {};

  void pushLoaded({
    required List<Map<String, dynamic>> online,
    required List<Map<String, dynamic>> offline,
  }) {
    brokers = online;
    offlineBrokers = offline;
    emit(GetBrokerLoadedState(brokers: online, offlineBrokers: offline));
  }

  @override
  void listenToEligibleBrokers(
    String requiredVehicleType, {
    double? pickupLat,
    double? pickupLng,
  }) {}

  @override
  void listenToBrokers() {}

  @override
  Future<void> fetchAllBroker() async {}

  @override
  void stopListening() {}
}

class _FakeCreateReqCubit extends Cubit<CreateReqState> implements CreateReqCubit {
  _FakeCreateReqCubit(this.currentRequest) : super(CreateReqInitialState());

  @override
  UserRequestDataModel? currentRequest;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

BrokerRecommendationModel _makeRec(
  String brokerId,
  String name, {
  double distanceKm = 8.5,
  double rating = 4.8,
  int reviews = 12,
  double comp = 95.0,
  double canc = 3.0,
  double acc = 90.0,
}) {
  return BrokerRecommendationModel(
    rank: 1,
    brokerId: brokerId,
    brokerName: name,
    brokerRating: rating,
    totalReviews: reviews,
    nearestDriverDistanceKm: distanceKm,
    avgDriverDistanceKm: distanceKm,
    activeDriversCount: 2,
    recommendationScore: 0.91,
    mlScore: 0.89,
    priorityScore: 0.92,
    requiredVehicleType: 'Truck',
    reasonCodes: ['DRIVER_CLOSE_PROXIMITY', 'HIGH_COMPLETION_RATE'],
    recommendationTags: [
      'Online',
      '2 Truck Available',
      'Truck Match',
      '${distanceKm.toStringAsFixed(1)} km Away',
      '${rating.toStringAsFixed(1)} ★ Rating',
      '${comp.round()}% Completion',
      '$reviews Reviews',
      '${canc.round()}% Cancellation',
      '${acc.round()}% Acceptance',
    ],
    recommendationSummary:
        'Recommended because this Broker has multiple available Truck drivers nearby ($distanceKm km away), a ${comp.round()}% completion rate, and a $rating customer rating.',
    actualMetrics: {
      'total_requests': 40,
      'broker_rating': rating,
      'total_reviews': reviews,
    },
    modelVersion: '2.0.0',
    isVerified: true,
    completedRequests: 35,
    totalRequests: 40,
    completionRate: comp,
    acceptanceRate: acc,
    cancellationRate: canc,
  );
}

UserRequestDataModel _sampleRequest() => UserRequestDataModel(
      userUid: 'shipper_1',
      pickupCity: 'Lahore',
      dropCity: 'Islamabad',
      pickupComp: 'Gulberg',
      dropComp: 'F-7',
      itemType: 'Furniture',
      additionalInfo: '',
      weight: 1000,
      quantity: 4,
      orderId: 'ord_1',
      orderNo: 'TL-101',
      vehicleType: 'Truck',
      pickupLat: 31.5204,
      pickupLng: 74.3587,
      dropLat: 33.6844,
      dropLng: 73.0479,
      status: 'pending',
      date: '2026-12-08',
    );

void main() {
  group('GetBrokerCubit.classifyAndSortBrokers — Tariq Logistics & Eligibility Tests 1-5, 8', () {
    final now = DateTime(2026, 12, 8, 15, 0, 0);
    final fresh = now.subtract(const Duration(seconds: 20));
    final stale4Days = now.subtract(const Duration(days: 4));

    test('Test 1-3: Excludes Tariq Logistics when all Drivers are offline, stale, unavailable, or wrong vehicle', () {
      final rawBrokers = [
        {
          'id': 'tariq_id',
          'companyName': 'Tariq Logistics',
          'status': 'online',
          'availability_status': 'online',
          'is_online': true,
          'rating': 4.9,
          'completion_rate': 95.0,
        },
        {
          'id': 'other_van_only',
          'companyName': 'VanOnly Logistics',
          'status': 'online',
          'availability_status': 'online',
        },
      ];

      final driversByBroker = {
        'tariq_id': [
          // Stale 4-day-old driver
          {
            'id': 'd_stale',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'online',
            'vehicle_available': true,
            'is_available': true,
            'driver_latitude': 31.530,
            'driver_longitude': 74.365,
            'last_location_update': stale4Days,
          },
          // Online driver with is_available=false (unavailable)
          {
            'id': 'd_unavail',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'online',
            'is_available': false,
            'vehicle_available': true,
            'driver_latitude': 31.530,
            'driver_longitude': 74.365,
            'last_seen': fresh,
          },
          // Explicitly offline
          {
            'id': 'd_off',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'offline',
            'is_available': false,
            'last_seen': fresh,
          },
          // Matching online driver but wrong vehicle (Van != Truck)
          {
            'id': 'd_wrong_veh',
            'vehicle_type': 'Van',
            'status': 'active',
            'availability_status': 'online',
            'is_available': true,
            'vehicle_available': true,
            'driver_latitude': 31.530,
            'driver_longitude': 74.365,
            'last_seen': fresh,
          },
        ],
        'other_van_only': [
          {
            'id': 'd_van_off',
            'vehicle_type': 'Van',
            'status': 'active',
            'availability_status': 'offline',
          },
        ],
      };

      final grouped = GetBrokerCubit.classifyAndSortBrokers(
        rawBrokers: rawBrokers,
        driversByBroker: driversByBroker,
        requiredVehicleType: 'Truck',
        pickupLat: 31.5204,
        pickupLng: 74.3587,
        now: now,
      );

      // Zero online eligible brokers!
      expect(grouped['online'], isEmpty);

      // Test 8: Offline list includes ONLY Tariq Logistics (has Truck in fleet) and EXCLUDES VanOnly Logistics!
      expect(grouped['offline']!.length, 1);
      expect(grouped['offline']!.first['id'], 'tariq_id');
    });

    test('Test 4 & 5: Valid online driver makes Broker eligible; equal-distance tie favors higher rating/completion & lower cancellation', () {
      final rawBrokers = [
        {
          'id': 'broker_a',
          'companyName': 'Alpha Freight',
          'status': 'online',
          'availability_status': 'online',
          'rating': 4.2,
          'completion_rate': 75.0,
          'cancellation_rate': 15.0,
        },
        {
          'id': 'broker_b',
          'companyName': 'Beta Reliable Logistics',
          'status': 'online',
          'availability_status': 'online',
          'rating': 4.8,
          'completion_rate': 95.0,
          'cancellation_rate': 3.0,
        },
        // Offline Broker with great driver must stay out of online list
        {
          'id': 'broker_offline',
          'companyName': 'Offline Star Logistics',
          'status': 'offline',
          'availability_status': 'offline',
          'rating': 5.0,
        },
      ];

      final driversByBroker = {
        'broker_a': [
          {
            'id': 'da',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'online',
            'vehicle_available': true,
            'driver_latitude': 31.5950,
            'driver_longitude': 74.4150,
            'last_seen': fresh,
          }
        ],
        'broker_b': [
          {
            'id': 'db',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'online',
            'vehicle_available': true,
            'driver_latitude': 31.5950,
            'driver_longitude': 74.4150,
            'last_seen': fresh,
          }
        ],
        'broker_offline': [
          {
            'id': 'doff',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'online',
            'vehicle_available': true,
            'driver_latitude': 31.5250,
            'driver_longitude': 74.3600,
            'last_seen': fresh,
          }
        ],
      };

      final grouped = GetBrokerCubit.classifyAndSortBrokers(
        rawBrokers: rawBrokers,
        driversByBroker: driversByBroker,
        requiredVehicleType: 'Truck',
        pickupLat: 31.5204,
        pickupLng: 74.3587,
        now: now,
      );

      final online = grouped['online']!;
      expect(online.length, 2);
      expect(online[0]['id'], 'broker_b');
      expect(online[1]['id'], 'broker_a');
      expect(grouped['offline']!.map((b) => b['id']), contains('broker_offline'));
    });
  });

  group('BrokerSelectionPage UI & Real-Time Tests 6-10 + Light/Dark/Responsive', () {
    Widget wrapPage({
      required _StubGetBrokerCubit getBrokerCubit,
      required BrokerRecommendationCubit recCubit,
      required CreateReqCubit reqCubit,
      ThemeData? theme,
    }) {
      return MultiBlocProvider(
        providers: [
          BlocProvider<GetBrokerCubit>.value(value: getBrokerCubit),
          BlocProvider<BrokerRecommendationCubit>.value(value: recCubit),
          BlocProvider<CreateReqCubit>.value(value: reqCubit),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.lightTheme,
          home: const BrokerSelectionPage(
            requiredVehicleType: 'Truck',
            autoListen: false,
          ),
        ),
      );
    }

    testWidgets(
      'Test 6, 7, 8, 9, 10: Renders ONLY 1 AI card, deduplicates Other Online Brokers, toggles Offline Brokers, and invalidates stale recommendation when Driver goes offline',
      (tester) async {
        final stubBrokers = _StubGetBrokerCubit();
        final fakeApi = _FakeApiService()
          ..nextResponse = [
            _makeRec('b_tariq', 'Tariq Logistics'),
          ];
        final recCubit = BrokerRecommendationCubit(apiService: fakeApi);
        final reqCubit = _FakeCreateReqCubit(_sampleRequest());

        await tester.pumpWidget(
          wrapPage(
            getBrokerCubit: stubBrokers,
            recCubit: recCubit,
            reqCubit: reqCubit,
          ),
        );

        // Emit initial live state with b_tariq, b2, b3 online + b_off offline
        stubBrokers.pushLoaded(
          online: [
            {
              'id': 'b_tariq',
              'companyName': 'Tariq Logistics',
              'onlineMatchingDriverCount': 2,
              'nearestDriverDistanceKm': 8.5,
              'rating': 4.8,
              'completion_rate': 95.0,
              'cancellation_rate': 3.0,
            },
            {
              'id': 'b2',
              'companyName': 'Khyber Transport',
              'onlineMatchingDriverCount': 1,
              'nearestDriverDistanceKm': 12.0,
              'rating': 4.4,
            },
            {
              'id': 'b3',
              'companyName': 'Indus Cargo',
              'onlineMatchingDriverCount': 1,
              'nearestDriverDistanceKm': 18.0,
              'rating': 4.1,
            },
          ],
          offline: [
            {
              'id': 'b_off',
              'companyName': 'Quetta Offline Fleet',
              'rating': 4.5,
              'matchingDriverCount': 2,
            },
          ],
        );

        await tester.pumpAndSettle();

        // Test 6: ONLY ONE AiRecommendationCard displayed with explainability tags & summary
        expect(find.byType(AiRecommendationCard), findsOneWidget);
        expect(find.text('AI Recommended'), findsOneWidget);
        expect(find.text('Tariq Logistics'), findsOneWidget);
        expect(find.textContaining('8.5 km Away'), findsOneWidget);
        expect(find.textContaining('95% Completion'), findsOneWidget);
        expect(find.textContaining('Recommended because'), findsOneWidget);

        // Test 7: Other Online Brokers shows remaining 2 without duplicating Tariq Logistics
        expect(find.text('Other Online Brokers (2)'), findsOneWidget);
        expect(find.text('Khyber Transport'), findsOneWidget);
        expect(find.text('Indus Cargo'), findsOneWidget);
        expect(find.text('Quetta Offline Fleet'), findsNothing);

        // Test 8: Tapping Offline Brokers hides AI & Online lists and shows only Offline fleet
        await tester.tap(find.byKey(const Key('offline_brokers_toggle_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(AiRecommendationCard), findsNothing);
        expect(find.text('Other Online Brokers (2)'), findsNothing);
        expect(find.text('Offline Brokers (1)'), findsOneWidget);
        expect(find.text('Quetta Offline Fleet'), findsOneWidget);

        // Return to Online view
        await tester.tap(find.byKey(const Key('offline_brokers_toggle_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(AiRecommendationCard), findsOneWidget);

        // Test 9: Tariq's driver goes offline! Next recommendation should switch to Khyber Transport
        fakeApi.nextResponse = [
          _makeRec('b2', 'Khyber Transport', distanceKm: 12.0, rating: 4.4),
        ];
        stubBrokers.pushLoaded(
          online: [
            {
              'id': 'b2',
              'companyName': 'Khyber Transport',
              'onlineMatchingDriverCount': 1,
              'nearestDriverDistanceKm': 12.0,
              'rating': 4.4,
            },
          ],
          offline: [
            {'id': 'b_tariq', 'companyName': 'Tariq Logistics', 'matchingDriverCount': 1},
            {'id': 'b_off', 'companyName': 'Quetta Offline Fleet', 'matchingDriverCount': 2},
          ],
        );
        await tester.pumpAndSettle();

        expect(find.byType(AiRecommendationCard), findsOneWidget);
        expect(find.text('Khyber Transport'), findsOneWidget);
        expect(find.text('Tariq Logistics'), findsNothing);
        expect(find.text('Other Online Brokers (0)'), findsOneWidget);

        // Test 10: All remaining drivers go offline -> No AI card, clean empty state shown
        stubBrokers.pushLoaded(
          online: const [],
          offline: [
            {'id': 'b_tariq', 'companyName': 'Tariq Logistics', 'matchingDriverCount': 1},
          ],
        );
        await tester.pumpAndSettle();

        expect(find.byType(AiRecommendationCard), findsNothing);
        expect(
          find.text('No Online Broker Available for AI Recommendation'),
          findsOneWidget,
        );

        await stubBrokers.close();
        await recCubit.close();
      },
    );

    testWidgets('Dark Mode & narrow mobile width render cleanly with expandable breakdown', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final stubBrokers = _StubGetBrokerCubit();
      final fakeApi = _FakeApiService()..nextResponse = [_makeRec('b1', 'Khyber Freight')];
      final recCubit = BrokerRecommendationCubit(apiService: fakeApi);
      final reqCubit = _FakeCreateReqCubit(_sampleRequest());

      await tester.pumpWidget(
        wrapPage(
          getBrokerCubit: stubBrokers,
          recCubit: recCubit,
          reqCubit: reqCubit,
          theme: AppTheme.darkTheme,
        ),
      );

      stubBrokers.pushLoaded(
        online: [
          {
            'id': 'b1',
            'companyName': 'Khyber Freight',
            'onlineMatchingDriverCount': 2,
            'nearestDriverDistanceKm': 8.5,
            'rating': 4.8,
          },
        ],
        offline: const [],
      );
      await tester.pumpAndSettle();

      // Expand metrics breakdown inside AI card & verify actual metrics vs score labels
      final breakdownToggle = find.text('View metrics & score breakdown');
      await tester.ensureVisible(breakdownToggle);
      await tester.pumpAndSettle();
      await tester.tap(breakdownToggle);
      await tester.pumpAndSettle();

      expect(find.text('ACTUAL VERIFIED METRICS'), findsOneWidget);
      expect(find.textContaining('CALCULATED RANKING SCORES'), findsOneWidget);
      expect(find.text('Online / Available (2)'), findsOneWidget);

      await stubBrokers.close();
      await recCubit.close();
    });
  });
}
