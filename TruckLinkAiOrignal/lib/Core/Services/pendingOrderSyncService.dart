import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';

/// Durable "Pending Sync" queue for shipment requests.
///
/// Why: when Firebase rejects a write because the daily quota is exhausted (or
/// the server is unreachable), Firestore's own offline cache is not a reliable
/// guarantee that the order will be delivered later (web has no persistence,
/// an app restart can drop in-flight work, quota errors can surface as hard
/// failures). So the complete operation is saved on the device and retried
/// with backoff until Firestore confirms it.
///
/// Guarantees
/// * Stable id: the queue key is the Firestore order id chosen up front.
/// * Idempotent: before every resend the server is asked whether
///   Orders/{orderId} already exists; if it does, the item is marked synced and
///   nothing is written again (rules also reject a second counter bump).
/// * An item leaves the queue only after a confirmed commit (or after the
///   server confirms the order exists).
/// * Items are retried oldest first; a quota error stops the round so later
///   orders never overtake earlier ones.
/// * Backoff 30 s, 60 s, 2 min ... capped at 30 min, plus jitter. No tight loops.
class PendingOrderOperation {
  final String orderId;
  final String userUid;
  final String brokerId;
  final Map<String, dynamic> data; // JSON-safe order fields (no FieldValues)
  final DateTime createdAt;
  int attempts;
  DateTime nextAttemptAt;
  String? lastError;
  String status; // 'pending' | 'failed'

  PendingOrderOperation({
    required this.orderId,
    required this.userUid,
    required this.brokerId,
    required this.data,
    required this.createdAt,
    this.attempts = 0,
    DateTime? nextAttemptAt,
    this.lastError,
    this.status = 'pending',
  }) : nextAttemptAt = nextAttemptAt ?? createdAt;

  bool get needsOrderNumber {
    final no = (data['orderNo'] ?? '').toString().trim();
    return no.isEmpty || no == 'pending' || no == 'notKnown';
  }

  Map<String, dynamic> toJson() => {
        'orderId': orderId,
        'userUid': userUid,
        'brokerId': brokerId,
        'data': data,
        'createdAt': createdAt.toIso8601String(),
        'attempts': attempts,
        'nextAttemptAt': nextAttemptAt.toIso8601String(),
        'lastError': lastError,
        'status': status,
      };

  factory PendingOrderOperation.fromJson(Map<String, dynamic> j) => PendingOrderOperation(
        orderId: j['orderId'] as String,
        userUid: j['userUid'] as String,
        brokerId: j['brokerId'] as String,
        data: Map<String, dynamic>.from(j['data'] as Map),
        createdAt: DateTime.parse(j['createdAt'] as String),
        attempts: (j['attempts'] as num?)?.toInt() ?? 0,
        nextAttemptAt: DateTime.tryParse((j['nextAttemptAt'] ?? '') as String),
        lastError: j['lastError'] as String?,
        status: (j['status'] as String?) ?? 'pending',
      );
}

/// Storage backend (SharedPreferences in the app, in-memory in tests).
abstract class PendingOrderStore {
  Future<List<PendingOrderOperation>> load(String uid);
  Future<void> save(String uid, List<PendingOrderOperation> ops);
}

class SharedPrefsPendingOrderStore implements PendingOrderStore {
  static String _key(String uid) => 'pending_order_queue_v1_$uid';

  @override
  Future<List<PendingOrderOperation>> load(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => PendingOrderOperation.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (e, st) {
      AppLogger.error('Pending order queue unreadable; keeping raw copy', e, st, 'PendingOrderSync');
      await prefs.setString('${_key(uid)}_corrupt_${DateTime.now().millisecondsSinceEpoch}', raw);
      return [];
    }
  }

  @override
  Future<void> save(String uid, List<PendingOrderOperation> ops) async {
    final prefs = await SharedPreferences.getInstance();
    if (ops.isEmpty) {
      await prefs.remove(_key(uid));
    } else {
      await prefs.setString(_key(uid), jsonEncode(ops.map((o) => o.toJson()).toList()));
    }
  }
}

/// Firestore errors worth retrying later (quota, outage, timeout).
bool isRetryableWriteError(Object e) {
  if (e is TimeoutException) return true;
  if (e is FirebaseException) {
    const retryable = {'resource-exhausted', 'unavailable', 'deadline-exceeded', 'aborted', 'internal', 'unknown'};
    return retryable.contains(e.code);
  }
  return false;
}

/// Makes order fields safe to store as JSON (drops FieldValue sentinels,
/// converts timestamps).
Map<String, dynamic> jsonSafeOrderData(Map<String, dynamic> input) {
  dynamic conv(dynamic v) {
    if (v == null || v is String || v is num || v is bool) return v;
    if (v is FieldValue) return null;
    if (v is Timestamp) return v.toDate().toUtc().toIso8601String();
    if (v is DateTime) return v.toUtc().toIso8601String();
    if (v is GeoPoint) return {'latitude': v.latitude, 'longitude': v.longitude};
    if (v is Map) {
      final m = <String, dynamic>{};
      v.forEach((k, val) {
        final c = conv(val);
        if (c != null || val == null) m[k.toString()] = c;
      });
      return m;
    }
    if (v is Iterable) return v.map(conv).toList();
    return v.toString();
  }

  final out = <String, dynamic>{};
  input.forEach((k, v) {
    if (v is FieldValue) return;
    out[k] = conv(v);
  });
  return out;
}

/// The single place that writes a new order: three mirrors + the broker's
/// request counter in ONE atomic batch (Firestore rules verify the counter is
/// bound to this new request). Used for the first attempt and every retry.
class OrderWriteService {
  final FirebaseFirestore firestore;
  OrderWriteService(this.firestore);

  Future<bool> orderExistsOnServer(String orderId) async {
    final snap = await firestore.collection('Orders').doc(orderId).get(const GetOptions(source: Source.server));
    return snap.exists;
  }

  Future<String> allocateOrderNumber() {
    return firestore.runTransaction<String>((txn) async {
      final ref = firestore.collection('AppData').doc('appVariables');
      final snap = await txn.get(ref);
      final raw = snap.data()?['orderNo'];
      final int current = raw is int ? raw : int.tryParse(raw?.toString() ?? '') ?? 1;
      txn.set(ref, {'orderNo': current + 1}, SetOptions(merge: true));
      return current.toString();
    });
  }

  Future<void> commitNewOrder({
    required String orderId,
    required String userUid,
    required String brokerId,
    required Map<String, dynamic> data,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final requestMap = <String, dynamic>{
      ...data,
      'created_at': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };
    final batch = firestore.batch();
    batch.set(firestore.collection('User').doc(userUid).collection('Requests').doc(orderId), requestMap);
    batch.set(firestore.collection('Broker').doc(brokerId).collection('IncomingRequests').doc(orderId), requestMap);
    batch.set(firestore.collection('Orders').doc(orderId), requestMap);
    final brokerRef = firestore.collection('Broker').doc(brokerId);
    final brokerSnap = await brokerRef.get().timeout(timeout);
    if (brokerSnap.exists) {
      batch.set(brokerRef, {
        'total_requests': FieldValue.increment(1),
        'last_request_order_id': orderId,
      }, SetOptions(merge: true));
    }
    await batch.commit().timeout(timeout);
  }
}

class PendingSyncReport {
  final int synced;
  final int stillPending;
  final int failed;
  const PendingSyncReport(this.synced, this.stillPending, this.failed);
}

class PendingOrderSyncService with WidgetsBindingObserver {
  PendingOrderSyncService({
    PendingOrderStore? store,
    Future<bool> Function(String orderId)? orderExists,
    Future<void> Function(PendingOrderOperation op)? commit,
    Future<String> Function()? allocateOrderNo,
    Future<void> Function(PendingOrderOperation op)? onSynced,
    DateTime Function()? clock,
    Random? random,
  })  : _store = store ?? SharedPrefsPendingOrderStore(),
        _orderExistsOverride = orderExists,
        _commitOverride = commit,
        _allocateOverride = allocateOrderNo,
        _onSyncedOverride = onSynced,
        _clock = clock ?? DateTime.now,
        _random = random ?? Random();

  static final PendingOrderSyncService instance = PendingOrderSyncService();

  final PendingOrderStore _store;
  final Future<bool> Function(String)? _orderExistsOverride;
  final Future<void> Function(PendingOrderOperation)? _commitOverride;
  final Future<String> Function()? _allocateOverride;
  final Future<void> Function(PendingOrderOperation)? _onSyncedOverride;
  final DateTime Function() _clock;
  final Random _random;

  /// Current user's queue; widgets listen to show "Pending Sync".
  final ValueNotifier<List<PendingOrderOperation>> pending = ValueNotifier(const []);

  String? _uid;
  Timer? _timer;
  bool _syncing = false;
  StreamSubscription<User?>? _authSub;
  bool _started = false;

  static const Duration baseDelay = Duration(seconds: 30);
  static const Duration maxDelay = Duration(minutes: 30);

  OrderWriteService get _writer => OrderWriteService(FirebaseFirestore.instance);

  /// Called once from main(): follows the signed-in user and app resumes.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _authSub = FirebaseAuth.instance.authStateChanges().listen((u) => setUser(u?.uid));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(syncNow());
  }

  Future<void> setUser(String? uid) async {
    _timer?.cancel();
    _uid = uid;
    if (uid == null) {
      pending.value = const [];
      return;
    }
    pending.value = List.unmodifiable(await _store.load(uid));
    if (pending.value.isNotEmpty) unawaited(syncNow());
  }

  Duration backoffFor(int attempts) {
    final exp = baseDelay * pow(2, max(0, attempts - 1)).toInt();
    final capped = exp > maxDelay ? maxDelay : exp;
    final jitterMs = (capped.inMilliseconds * 0.1 * _random.nextDouble()).round();
    return capped + Duration(milliseconds: jitterMs);
  }

  /// Saves the complete operation locally (de-duplicated by order id).
  Future<void> enqueue(PendingOrderOperation op) async {
    _uid ??= op.userUid;
    final list = (await _store.load(op.userUid)).where((o) => o.orderId != op.orderId).toList()
      ..add(op)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    await _store.save(op.userUid, list);
    if (_uid == op.userUid) pending.value = List.unmodifiable(list);
    _schedule(list);
  }

  /// User explicitly removes an item that permanently failed.
  Future<void> discard(String orderId) async {
    final uid = _uid;
    if (uid == null) return;
    final list = (await _store.load(uid)).where((o) => o.orderId != orderId).toList();
    await _store.save(uid, list);
    pending.value = List.unmodifiable(list);
  }

  Future<PendingSyncReport> syncNow({bool force = false}) async {
    final uid = _uid;
    if (uid == null || _syncing) return PendingSyncReport(0, pending.value.length, 0);
    _syncing = true;
    _timer?.cancel();
    int synced = 0;
    try {
      final list = await _store.load(uid);
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      for (final op in List.of(list)) {
        if (op.status == 'failed') continue;
        if (!force && op.nextAttemptAt.isAfter(_clock())) break; // keep order
        final outcome = await _attempt(op);
        if (outcome == _Attempt.synced) {
          list.remove(op);
          synced++;
          await _store.save(uid, list); // persist progress after each success
          try {
            await (_onSyncedOverride ?? _notifyBroker)(op);
          } catch (e, st) {
            AppLogger.error('Broker notification after sync failed', e, st, 'PendingOrderSync');
          }
        } else {
          await _store.save(uid, list);
          if (outcome == _Attempt.retryLater) break; // quota/outage: stop this round
        }
      }
      pending.value = List.unmodifiable(list);
      _schedule(list);
      return PendingSyncReport(
        synced,
        list.where((o) => o.status == 'pending').length,
        list.where((o) => o.status == 'failed').length,
      );
    } finally {
      _syncing = false;
    }
  }

  Future<_Attempt> _attempt(PendingOrderOperation op) async {
    final exists = _orderExistsOverride ?? _writer.orderExistsOnServer;
    try {
      if (await exists(op.orderId)) return _Attempt.synced; // already saved earlier
      if (op.needsOrderNumber) {
        final no = await (_allocateOverride ?? _writer.allocateOrderNumber)();
        op.data['orderNo'] = no;
        op.data['order_no'] = no;
      }
      await (_commitOverride ?? _defaultCommit)(op);
      return _Attempt.synced;
    } catch (e) {
      op.attempts += 1;
      op.lastError = e is FirebaseException ? e.code : e.runtimeType.toString();
      if (isRetryableWriteError(e)) {
        op.nextAttemptAt = _clock().add(backoffFor(op.attempts));
        return _Attempt.retryLater;
      }
      // Permanent error: maybe the first write did land (lost ack) and the
      // resend was rejected as a duplicate. Check before declaring failure.
      try {
        if (await exists(op.orderId)) return _Attempt.synced;
      } catch (_) {
        op.nextAttemptAt = _clock().add(backoffFor(op.attempts));
        return _Attempt.retryLater;
      }
      op.status = 'failed';
      return _Attempt.failed;
    }
  }

  Future<void> _defaultCommit(PendingOrderOperation op) => _writer.commitNewOrder(
        orderId: op.orderId,
        userUid: op.userUid,
        brokerId: op.brokerId,
        data: op.data,
      );

  Future<void> _notifyBroker(PendingOrderOperation op) {
    final d = op.data;
    return NotificationService().sendNotification(
      targetCollection: 'Broker',
      recipientId: op.brokerId,
      type: NotificationTypes.newRequest,
      title: 'New Shipment Request',
      body: 'New request for Order #${d['orderNo']}: ${d['pickupCity']} → ${d['dropCity']} (${d['vehicleType']})',
      notificationId: 'req_new_${op.orderId}_${op.userUid}',
      orderId: op.orderId,
      orderNo: '${d['orderNo']}',
      senderId: op.userUid,
      receiverRole: 'Broker',
    );
  }

  void _schedule(List<PendingOrderOperation> list) {
    _timer?.cancel();
    final next = list.where((o) => o.status == 'pending').map((o) => o.nextAttemptAt).fold<DateTime?>(
        null, (a, b) => a == null || b.isBefore(a) ? b : a);
    if (next == null) return;
    var wait = next.difference(_clock());
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    _timer = Timer(wait, () => unawaited(syncNow()));
  }

  @visibleForTesting
  void cancelTimer() => _timer?.cancel();

  void dispose() {
    _timer?.cancel();
    _authSub?.cancel();
    if (_started) WidgetsBinding.instance.removeObserver(this);
  }
}

enum _Attempt { synced, retryLater, failed }
