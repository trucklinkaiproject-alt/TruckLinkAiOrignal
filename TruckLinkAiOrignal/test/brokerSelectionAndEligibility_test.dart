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
  @override
  Future<bool> warmUp() async => true;

  List<BrokerRecommendationModel> nextResponse = [];
  int callCount = 0;

  @override
  Future<List<BrokerRecommendationModel>> getRecommendations({
    required UserRequestDataModel request,
    Duration timeout = const Duration(seconds: 45),
    void Function()? onColdStartRetry,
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
  String location = 'Lahore',
  int activeOrders = 1,
}) {
  return BrokerRecommendationModel(
    rank: 1,
    brokerId: brokerId,
    brokerName: name,
    brokerLocation: location,
    brokerRating: rating,
    totalReviews: reviews,
    nearestDriverDistanceKm: distanceKm,
    avgDriverDistanceKm: distanceKm,
    activeDriversCount: 2,
    activeOrdersCount: activeOrders,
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
    ],
    recommendationSummary:
        'Recommended because this Broker has multiple available Truck drivers nearby ($distanceKm km away).',
    actualMetrics: {
      'total_requests': 40,
      'broker_rating': rating,
      'total_reviews': reviews,
    },
    rankingExplanation: [
      'Online broker with 2 available Truck driver(s).',
      'Nearest driver is ${distanceKm.toStringAsFixed(1)} km away (straight-line Haversine distance; fleet avg ${distanceKm.toStringAsFixed(1)} km).',
    ],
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
  group('GetBrokerCubit.classifyAndSortBrokers & Real-Time Field Resolvers', () {
    final now = DateTime(2026, 12, 8, 15, 0, 0);
    final fresh = now.subtract(const Duration(seconds: 20));
    final stale4Days = now.subtract(const Duration(days: 4));

    test('Test 1-3: Excludes Tariq Logistics when all Drivers are offline, stale, unavailable, or wrong vehicle', () {
      final rawBrokers = [
        {
          'id': 'tariq_id',
          'companyName': 'Tariq Logistics',
          'city': 'Lahore',
          'status': 'online',
          'availability_status': 'online',
          'is_online': true,
          'rating': 4.9,
          'completion_rate': 95.0,
          'email_verified_by_admin': true,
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
          {
            'id': 'd_off',
            'vehicle_type': 'Truck',
            'status': 'active',
            'availability_status': 'offline',
            'is_available': false,
            'last_seen': fresh,
          },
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

      expect(grouped['online'], isEmpty);
      expect(grouped['offline']!.length, 1);
      expect(grouped['offline']!.first['id'], 'tariq_id');
      expect(grouped['offline']!.first['brokerLocation'], 'Lahore');
      expect(grouped['offline']!.first['isVerified'], isTrue);
    });

    test('Test 4 & 5: Valid online driver makes Broker eligible; resolves activeOrdersCount & verified flags accurately', () {
      final rawBrokers = [
        {
          'id': 'broker_a',
          'companyName': 'Alpha Freight',
          'city': 'Karachi',
          'status': 'online',
          'availability_status': 'online',
          'rating': 4.2,
          'completion_rate': 75.0,
          'cancellation_rate': 15.0,
          'accepted_requests': 5,
          'completed_requests': 4,
          'isVerified': false,
          'verification_status': null,
        },
        {
          'id': 'broker_b',
          'companyName': 'Beta Reliable Logistics',
          'city': 'Balakot',
          'status': 'online',
          'availability_status': 'online',
          'rating': 4.8,
          'completion_rate': 95.0,
          'cancellation_rate': 3.0,
          'accepted_requests': 12,
          'completed_requests': 10,
          'verification_status': 'Email Verified',
          'email_verified': true,
        },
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
      expect(online[0]['isVerified'], isTrue);
      expect(online[0]['activeOrdersCount'], 2);
      expect(online[0]['brokerLocation'], 'Balakot');
      expect(online[1]['id'], 'broker_a');
      expect(online[1]['isVerified'], isFalse);
      expect(online[1]['activeOrdersCount'], 1);
      expect(grouped['offline']!.map((b) => b['id']), contains('broker_offline'));
    });

    test('resolveActiveOrdersCount incorporates live onRideDriverCount in real time', () {
      expect(
        GetBrokerCubit.resolveActiveOrdersCount(
          {'accepted_requests': 10, 'completed_requests': 10},
          onRideDriverCount: 2,
        ),
        2,
      );
      expect(
        GetBrokerCubit.resolveActiveOrdersCount(
          {'active_orders_count': 3},
          onRideDriverCount: 1,
        ),
        3,
      );
    });
  });

  group('BrokerSelectionPage Redesigned UI & Real-Time Tests', () {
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
      'Renders mockup header, ONLY 1 AI Recommendation card, Online/Offline segmented tabs, live row updates, and bottom info callout',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final stubBrokers = _StubGetBrokerCubit();
        final fakeApi = _FakeApiService()
          ..nextResponse = [
            _makeRec('b_sajjad', 'Sajjad Dotani',
                distanceKm: 6.8,
                rating: 4.8,
                reviews: 12,
                location: 'Lahore',
                activeOrders: 1),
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

        stubBrokers.pushLoaded(
          online: [
            {
              'id': 'b_sajjad',
              'companyName': 'Sajjad Dotani',
              'city': 'Lahore',
              'onlineMatchingDriverCount': 2,
              'nearestDriverDistanceKm': 6.8,
              'completed_requests': 1,
              'isVerified': true,
              'rating': 4.8,
              'total_reviews': 12,
              'completion_rate': 95.0,
              'cancellation_rate': 3.0,
            },
            {
              'id': 'b2',
              'companyName': 'Hashim Swati',
              'city': 'Balakot',
              'onlineMatchingDriverCount': 1,
              'nearestDriverDistanceKm': 12.4,
              'completed_requests': 0,
              'isVerified': true,
              'rating': 0.0,
              'total_reviews': 5,
            },
          ],
          offline: [
            {
              'id': 'b_off',
              'companyName': 'Quetta Offline Fleet',
              'city': 'Quetta',
              'rating': 4.5,
              'total_reviews': 3,
              'completed_requests': 0,
              'isVerified': true,
              'matchingDriverCount': 2,
              'offlineStatusLabel': 'On Ride',
              'hasMatchingOnRideDriver': true,
            },
          ],
        );

        await tester.pumpAndSettle();

        // Header + Top-1 AI Recommendation + Online Brokers (1, AI-recommended deduplicated!) / Offline Brokers (1) tabs
        expect(find.text('Choose Broker'), findsOneWidget);
        expect(find.text('Find the best broker for your logistics needs'),
            findsOneWidget);
        expect(find.byType(AiRecommendationCard), findsOneWidget);
        expect(find.text('AI Recommendation'), findsOneWidget);
        expect(find.text('Online Brokers (1)'), findsOneWidget);
        expect(find.text('Offline Brokers (1)'), findsOneWidget);

        // Sajjad Dotani ONLY in AI card (never duplicated in Online Brokers); Hashim Swati in Online list
        expect(find.text('Sajjad Dotani'), findsOneWidget);
        expect(find.text('Hashim Swati'), findsOneWidget);
        expect(find.text('Balakot'), findsOneWidget);
        expect(find.text('1 Completed Order'), findsOneWidget);
        expect(find.text('0 Completed Orders'), findsOneWidget);
        expect(find.text('Quetta Offline Fleet'), findsNothing);
        expect(
          find.textContaining('straight-line Haversine distance'),
          findsOneWidget,
        );

        // Live Firestore stream update propagates completed orders + location immediately without stale cache
        stubBrokers.pushLoaded(
          online: [
            {
              'id': 'b_sajjad',
              'companyName': 'Sajjad Dotani',
              'city': 'Lahore',
              'onlineMatchingDriverCount': 2,
              'nearestDriverDistanceKm': 5.2,
              'completed_requests': 3,
              'isVerified': true,
              'rating': 4.8,
              'total_reviews': 12,
              'completion_rate': 95.0,
              'cancellation_rate': 3.0,
            },
            {
              'id': 'b2',
              'companyName': 'Hashim Swati',
              'city': 'Balakot',
              'onlineMatchingDriverCount': 1,
              'nearestDriverDistanceKm': 12.4,
              'completed_requests': 0,
              'isVerified': true,
              'rating': 0.0,
              'total_reviews': 5,
            },
          ],
          offline: [
            {
              'id': 'b_off',
              'companyName': 'Quetta Offline Fleet',
              'city': 'Quetta',
              'rating': 4.5,
              'total_reviews': 3,
              'completed_requests': 0,
              'isVerified': true,
              'matchingDriverCount': 2,
              'offlineStatusLabel': 'On Ride',
              'hasMatchingOnRideDriver': true,
            },
          ],
        );
        await tester.pumpAndSettle();
        expect(find.text('3 Completed Orders'), findsOneWidget);
        expect(find.text('5.2 km'), findsOneWidget);

        // Tapping Offline Brokers tab hides AI card & online brokers and shows offline list (including On Ride badge)
        await tester.tap(find.byKey(const Key('offline_brokers_toggle_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(AiRecommendationCard), findsNothing);
        expect(find.text('Hashim Swati'), findsNothing);
        expect(find.text('Quetta Offline Fleet'), findsOneWidget);
        expect(find.text('Quetta'), findsOneWidget);
        expect(find.text('On Ride'), findsOneWidget);

        // Switch back to Online Brokers tab
        await tester.tap(find.byKey(const Key('online_brokers_toggle_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(AiRecommendationCard), findsOneWidget);

        // All online drivers go offline -> No AI card & empty state shown
        stubBrokers.pushLoaded(
          online: const [],
          offline: [
            {
              'id': 'b_sajjad',
              'companyName': 'Sajjad Dotani',
              'city': 'Lahore',
              'matchingDriverCount': 1,
            },
          ],
        );
        await tester.pumpAndSettle();

        expect(find.byType(AiRecommendationCard), findsNothing);
        expect(
          find.text('No Online Broker Available for AI Recommendation'),
          findsOneWidget,
        );
        expect(find.text('Online Brokers (0)'), findsOneWidget);

        await stubBrokers.close();
        await recCubit.close();
      },
    );

    testWidgets(
      'Dark Mode & narrow mobile width (360px at 1.3x textScale) render cleanly with zero overflow and expandable breakdown',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final stubBrokers = _StubGetBrokerCubit();
        final fakeApi = _FakeApiService()
          ..nextResponse = [_makeRec('b1', 'Khyber Freight')];
        final recCubit = BrokerRecommendationCubit(apiService: fakeApi);
        final reqCubit = _FakeCreateReqCubit(_sampleRequest());

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: wrapPage(
              getBrokerCubit: stubBrokers,
              recCubit: recCubit,
              reqCubit: reqCubit,
              theme: AppTheme.darkTheme,
            ),
          ),
        );

        stubBrokers.pushLoaded(
          online: [
            {
              'id': 'b1',
              'companyName': 'Khyber Freight',
              'city': 'Peshawar',
              'onlineMatchingDriverCount': 2,
              'nearestDriverDistanceKm': 8.5,
              'activeOrdersCount': 1,
              'isVerified': true,
              'rating': 4.8,
              'total_reviews': 12,
            },
          ],
          offline: const [],
        );
        await tester.pumpAndSettle();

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
      },
    );
  });
}
