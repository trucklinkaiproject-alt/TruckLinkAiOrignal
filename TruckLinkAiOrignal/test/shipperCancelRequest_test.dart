// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Services/shipperOrderCancellationService.dart';

/// In-memory stand-in for the few Firestore calls the cancellation makes. As in
/// Firestore, writes made by a transaction only land if it commits.
class _Firestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  Object? readError;
  Object? commitError;

  /// Mimics Flutter Web, which replaces an error thrown inside a transaction
  /// with an opaque JavaScript object.
  bool hidesHandlerErrors = false;
  int commits = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) => _Collection(path);

  @override
  Future<T> runTransaction<T>(TransactionHandler<T> handler,
      {Duration timeout = const Duration(seconds: 30), int maxAttempts = 5}) async {
    final txn = _Transaction(this);
    final T result;
    try {
      result = await handler(txn);
    } catch (_) {
      if (hidesHandlerErrors) throw 'Error: Dart exception thrown from converted Future.';
      rethrow;
    }
    if (commitError != null) throw commitError!;
    txn.pending.forEach((path, data) => docs[path] = {...?docs[path], ...data});
    if (txn.pending.isNotEmpty) commits++;
    return result;
  }
}

class _Collection extends Fake implements CollectionReference<Map<String, dynamic>> {
  _Collection(this._path);
  final String _path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) => _Doc('$_path/$id');
}

class _Doc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _Doc(this.path);
  @override
  final String path;
  @override
  CollectionReference<Map<String, dynamic>> collection(String name) => _Collection('$path/$name');
}

class _Snapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this._data);
  final Map<String, dynamic>? _data;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
}

class _Transaction extends Fake implements Transaction {
  _Transaction(this._db);
  final _Firestore _db;
  final Map<String, Map<String, dynamic>> pending = {};

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(DocumentReference<T> ref) async {
    expect(pending, isEmpty, reason: 'Firestore rejects a transaction that reads after writing');
    if (_db.readError != null) throw _db.readError!;
    return _Snapshot(_db.docs[ref.path]) as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    expect(options?.merge, isTrue, reason: 'a cancellation must never replace the existing record');
    pending[ref.path] = data as Map<String, dynamic>;
    return this;
  }
}

class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

class _Auth extends Fake implements FirebaseAuth {
  _Auth(this.uid);
  final String? uid;
  @override
  User? get currentUser => uid == null ? null : _User(uid!);
}

const _root = 'Orders/o1';
const _mine = 'User/s1/Requests/o1';
const _broker = 'Broker/b1/IncomingRequests/o1';

FirebaseException _error(String code) => FirebaseException(plugin: 'cloud_firestore', code: code);

void main() {
  late _Firestore db;

  Future<ShipperCancelResult> cancel({String? uid = 's1'}) =>
      ShipperOrderCancellationService(firestore: db, auth: _Auth(uid)).cancelRequest('o1');

  void seed([Map<String, dynamic> extra = const {}]) {
    for (final path in [_root, _mine, _broker]) {
      db.docs[path] = {'userUid': 's1', 'brokerId': 'b1', 'orderNo': '7', 'pickupCity': 'Lahore', 'status': 'pending', ...extra};
    }
  }

  String statusOf(String path) => db.docs[path]?['status'] as String? ?? 'missing';

  setUp(() => db = _Firestore());

  group('allowed', () {
    const cases = <String, Map<String, dynamic>>{
      'pending': {'status': 'pending'},
      'broker accepted': {'status': 'accepted'},
      'quoted': {'status': 'fare_offered', 'brokerOffer': 9000},
      'quote accepted': {'status': 'accepted', 'shipper_decision': 'accepted', 'customer_fare': 9000},
      'driver declined': {'status': 'accepted', 'assigned_driver_id': null, 'driver_rejected': true},
    };
    cases.forEach((name, data) {
      test('$name: all three copies become cancelled and the record is kept', () async {
        seed(data);
        final result = await cancel();

        expect(result.success, isTrue, reason: result.message);
        expect(result.errorCode, isNull);
        for (final path in [_root, _mine, _broker]) {
          expect(statusOf(path), 'cancelled', reason: path);
          expect(db.docs[path]!['cancelled_by'], 'shipper');
          expect(db.docs[path]!['cancelled_by_uid'], 's1');
          expect(db.docs[path]!['status_before_cancellation'], data['status']);
          expect(db.docs[path]!['pickupCity'], 'Lahore', reason: 'history must be kept');
        }
      });
    });

    test("works when the broker's copy no longer exists, and does not recreate it", () async {
      seed();
      db.docs.remove(_broker);
      expect((await cancel()).success, isTrue);
      expect(statusOf(_root), 'cancelled');
      expect(db.docs.containsKey(_broker), isFalse);
    });

    test("works when the broker's copy is already cancelled, and leaves it alone", () async {
      seed();
      db.docs[_broker] = {'status': 'cancelled'};
      expect((await cancel()).success, isTrue);
      expect(db.docs[_broker], {'status': 'cancelled'});
    });

    test('a second cancellation changes nothing', () async {
      seed();
      await cancel();
      final second = await cancel();
      expect(second.success, isFalse);
      expect(second.eligibility, ShipperCancelEligibility.alreadyCancelled);
      expect(db.commits, 1);
    });
  });

  group('refused without writing anything', () {
    const cases = <String, Map<String, dynamic>>{
      'driver offered': {'status': 'driver_offer_sent', 'assigned_driver_id': 'd1'},
      'in transit': {'status': 'in_transit', 'assigned_driver_id': 'd1'},
      'completed': {'status': 'completed'},
      'rejected': {'status': 'rejected'},
      "someone else's request": {'userUid': 'other'},
    };
    cases.forEach((name, data) {
      test(name, () async {
        seed(data);
        expect((await cancel()).success, isFalse);
        expect(db.commits, 0);
      });
    });

    test('another signed-in shipper', () async {
      seed();
      expect((await cancel(uid: 's2')).eligibility, ShipperCancelEligibility.notOwner);
      expect(db.commits, 0);
    });

    test('signed out', () async {
      seed();
      expect((await cancel(uid: null)).success, isFalse);
      expect(db.commits, 0);
    });
  });

  group('server failures are reported as what they are, never as success', () {
    final cases = <String, (Object, String)>{
      'resource-exhausted': (_error('resource-exhausted'), 'daily usage limit'),
      'permission-denied': (_error('permission-denied'), 'did not allow'),
      'unavailable': (_error('unavailable'), "couldn't confirm"),
      'timeout': (TimeoutException('slow'), "couldn't confirm"),
      'aborted': (_error('aborted'), 'same time'),
      'data-loss': (_error('data-loss'), 'error: data-loss'),
    };
    cases.forEach((code, c) {
      for (final stage in ['read', 'commit', 'read on web']) {
        test('$code during $stage', () async {
          seed();
          stage == 'commit' ? db.commitError = c.$1 : db.readError = c.$1;
          db.hidesHandlerErrors = stage == 'read on web';
          final result = await cancel();
          expect(result.success, isFalse);
          expect(result.errorCode, code);
          expect(result.message, contains(c.$2));
          expect(statusOf(_root), 'pending');
          expect(db.commits, 0);
        });
      }
    });

    test('a failure can be retried', () async {
      seed();
      db.readError = _error('unavailable');
      expect((await cancel()).success, isFalse);
      db.readError = null;
      expect((await cancel()).success, isTrue);
    });
  });
}
