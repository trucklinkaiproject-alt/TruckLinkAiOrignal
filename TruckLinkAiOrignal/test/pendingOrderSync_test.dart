import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Services/pendingOrderSyncService.dart';

class MemoryStore implements PendingOrderStore {
  final Map<String, List<Map<String, dynamic>>> data = {};
  @override
  Future<List<PendingOrderOperation>> load(String uid) async =>
      (data[uid] ?? []).map((j) => PendingOrderOperation.fromJson(Map<String, dynamic>.from(j))).toList();
  @override
  Future<void> save(String uid, List<PendingOrderOperation> ops) async =>
      data[uid] = ops.map((o) => o.toJson()).toList();
}

FirebaseException quota() =>
    FirebaseException(plugin: 'cloud_firestore', code: 'resource-exhausted', message: 'Quota exceeded.');

PendingOrderOperation op(String id, DateTime t, {String orderNo = '101'}) => PendingOrderOperation(
      orderId: id,
      userUid: 'shipper1',
      brokerId: 'broker1',
      data: {'orderId': id, 'orderNo': orderNo, 'pickupCity': 'Lahore', 'dropCity': 'Karachi', 'vehicleType': 'Truck'},
      createdAt: t,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryStore store;
  late Set<String> server; // order ids that exist in "Firestore"
  late List<String> commits;
  late bool quotaExhausted;
  late DateTime now;
  late PendingOrderSyncService svc;

  setUp(() async {
    store = MemoryStore();
    server = {};
    commits = [];
    quotaExhausted = false;
    now = DateTime(2026, 12, 11, 10);
    svc = PendingOrderSyncService(
      store: store,
      clock: () => now,
      random: Random(1),
      orderExists: (id) async {
        if (quotaExhausted) throw quota();
        return server.contains(id);
      },
      commit: (o) async {
        if (quotaExhausted) throw quota();
        commits.add(o.orderId);
        server.add(o.orderId);
      },
      allocateOrderNo: () async {
        if (quotaExhausted) throw quota();
        return '555';
      },
      onSynced: (_) async {},
    );
    await svc.setUser('shipper1');
  });

  tearDown(() => svc.cancelTimer());

  test('quota error keeps the operation locally and does not mark it synced', () async {
    quotaExhausted = true;
    await svc.enqueue(op('o1', now));
    final r = await svc.syncNow(force: true);
    expect(r.synced, 0);
    expect(r.stillPending, 1);
    final saved = await store.load('shipper1');
    expect(saved.single.orderId, 'o1');
    expect(saved.single.attempts, 1);
    expect(saved.single.lastError, 'resource-exhausted');
    expect(commits, isEmpty);
  });

  test('retries after the quota resets and removes only after confirmed commit', () async {
    quotaExhausted = true;
    await svc.enqueue(op('o1', now));
    await svc.syncNow(force: true);
    quotaExhausted = false;
    final r = await svc.syncNow(force: true);
    expect(r.synced, 1);
    expect(commits, ['o1']);
    expect(await store.load('shipper1'), isEmpty);
    expect(svc.pending.value, isEmpty);
  });

  test('no duplicate order when the first write actually landed (lost acknowledgement)', () async {
    server.add('o1'); // the earlier attempt reached Firestore after all
    await svc.enqueue(op('o1', now));
    final r = await svc.syncNow(force: true);
    expect(r.synced, 1);
    expect(commits, isEmpty, reason: 'must not write the order a second time');
  });

  test('enqueueing the same order twice keeps one entry', () async {
    await svc.enqueue(op('o1', now));
    await svc.enqueue(op('o1', now));
    expect((await store.load('shipper1')).length, 1);
  });

  test('original order is preserved and a quota error stops the round', () async {
    await svc.enqueue(op('o2', now.add(const Duration(minutes: 1))));
    await svc.enqueue(op('o1', now));
    final r = await svc.syncNow(force: true);
    expect(commits, ['o1', 'o2']);
    expect(r.synced, 2);

    commits.clear();
    var calls = 0;
    final svc2 = PendingOrderSyncService(
      store: store,
      clock: () => now,
      orderExists: (id) async => false,
      commit: (o) async {
        calls++;
        throw quota();
      },
      onSynced: (_) async {},
    );
    await svc2.setUser('shipper1');
    await svc2.enqueue(op('a', now));
    await svc2.enqueue(op('b', now.add(const Duration(seconds: 5))));
    await svc2.syncNow(force: true);
    svc2.cancelTimer();
    expect(calls, 1, reason: 'b must not overtake a while the quota is exhausted');
  });

  test('backoff grows and is capped, no tight retry loop', () {
    final d1 = svc.backoffFor(1), d2 = svc.backoffFor(2), d9 = svc.backoffFor(9);
    expect(d1, greaterThanOrEqualTo(const Duration(seconds: 30)));
    expect(d2, greaterThan(d1));
    expect(d9, lessThanOrEqualTo(const Duration(minutes: 33)));
  });

  test('not retried before its backoff time unless forced', () async {
    final o = op('o1', now)..nextAttemptAt = now.add(const Duration(minutes: 2));
    await svc.enqueue(o);
    await svc.syncNow();
    expect(commits, isEmpty);
    now = now.add(const Duration(minutes: 3));
    await svc.syncNow();
    expect(commits, ['o1']);
  });

  test('missing order number is reserved at sync time', () async {
    await svc.enqueue(op('o1', now, orderNo: ''));
    PendingOrderOperation? committed;
    final svc3 = PendingOrderSyncService(
      store: store,
      clock: () => now,
      orderExists: (_) async => false,
      commit: (o) async => committed = o,
      allocateOrderNo: () async => '777',
      onSynced: (_) async {},
    );
    await svc3.setUser('shipper1'); // setUser starts a sync for queued items
    await svc3.syncNow(force: true);
    await pumpEventQueue();
    svc3.cancelTimer();
    expect(committed!.data['orderNo'], '777');
    expect(committed!.data['order_no'], '777');
  });

  test('permanent rejection is kept as failed (not silently dropped, not synced)', () async {
    final svc4 = PendingOrderSyncService(
      store: store,
      clock: () => now,
      orderExists: (_) async => false,
      commit: (_) async => throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      onSynced: (_) async {},
    );
    await svc4.setUser('shipper1');
    await svc4.enqueue(op('o1', now));
    final r = await svc4.syncNow(force: true);
    svc4.cancelTimer();
    expect(r.failed, 1);
    expect((await store.load('shipper1')).single.status, 'failed');
    await svc4.discard('o1');
    expect(await store.load('shipper1'), isEmpty);
  });

  test('error classification', () {
    expect(isRetryableWriteError(quota()), isTrue);
    expect(isRetryableWriteError(TimeoutException('slow')), isTrue);
    expect(isRetryableWriteError(FirebaseException(plugin: 'x', code: 'unavailable')), isTrue);
    expect(isRetryableWriteError(FirebaseException(plugin: 'x', code: 'permission-denied')), isFalse);
  });

  test('order data is stored JSON-safe without FieldValue sentinels', () {
    final safe = jsonSafeOrderData({
      'a': 1,
      'b': FieldValue.serverTimestamp(),
      'c': {'d': Timestamp.fromMillisecondsSinceEpoch(0)},
    });
    expect(safe.containsKey('b'), isFalse);
    expect(safe['c'], {'d': '1970-01-01T00:00:00.000Z'});
  });

  test('queue survives an app restart (SharedPreferences store)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefsStore = SharedPrefsPendingOrderStore();
    await prefsStore.save('u1', [op('o9', now)]);
    final reloaded = await SharedPrefsPendingOrderStore().load('u1');
    expect(reloaded.single.orderId, 'o9');
    expect(reloaded.single.data['pickupCity'], 'Lahore');
  });
}
