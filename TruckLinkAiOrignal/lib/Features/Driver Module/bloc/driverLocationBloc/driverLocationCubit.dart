import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationState.dart';

/// Isolated Cubit responsible ONLY for periodic driver GPS updates (every 300s / 5 minutes).
/// Keeps the main Driver dashboard completely stable without full-page rebuilds.
class DriverLocationCubit extends Cubit<DriverLocationState> {
  DriverLocationCubit() : super(const DriverLocationState());

  static const Duration updateInterval = Duration(seconds: 5);

  FirebaseAuth get _auth => FirebaseAuth.instance;
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  Timer? _timer;
  String? _activeUid;
  String? _brokerId;
  bool _isOnline = true;
  bool _isUpdating = false;

  /// Seeds initial coordinates from the DriverModel without triggering a full dashboard refresh.
  void seedFromDriver({
    required String uid,
    String? brokerId,
    bool isOnline = true,
    double? latitude,
    double? longitude,
    String? currentAddress,
    DateTime? lastUpdated,
  }) {
    _brokerId = brokerId;
    _isOnline = isOnline;

    if (latitude != null && longitude != null) {
      emit(state.copyWith(
        latitude: latitude,
        longitude: longitude,
        currentAddress: (currentAddress != null && currentAddress.isNotEmpty)
            ? currentAddress
            : state.currentAddress,
        lastUpdated: lastUpdated ?? state.lastUpdated,
      ));
    }

    if (isOnline && uid.isNotEmpty) {
      startTracking(uid: uid, brokerId: brokerId, isOnline: isOnline);
    } else if (!isOnline) {
      pauseTracking();
    }
  }

  /// Starts a single 300-second periodic GPS timer if not already running for [uid].
  void startTracking({
    required String uid,
    String? brokerId,
    bool isOnline = true,
  }) {
    if (uid.isEmpty || !isOnline) return;
    _brokerId = brokerId;
    _isOnline = isOnline;

    if (_activeUid == uid && _timer != null && _timer!.isActive) {
      return; // Avoid duplicate timers when switching tabs or rebuilding
    }

    _timer?.cancel();
    _activeUid = uid;
    emit(state.copyWith(isTracking: true, statusMessage: 'Auto GPS · 5s'));

    // Always fetch a fresh GPS coordinate immediately on tracking start
    unawaited(refreshNow());

    _timer = Timer.periodic(updateInterval, (_) {
      if (isClosed) {
        _timer?.cancel();
        return;
      }
      if (!DriverLocationService().isTracking && _auth.currentUser != null && _isOnline) {
        unawaited(refreshNow());
      }
    });
  }

  void pauseTracking({bool isManual = true}) {
    _isOnline = false;
    _timer?.cancel();
    _timer = null;
    try {
      User? currentUser;
      try {
        currentUser = _auth.currentUser;
      } catch (_) {
        currentUser = null;
      }
      final uid = currentUser?.uid ?? _activeUid ?? '';
      if (uid.isNotEmpty) {
        final offlinePayload = <String, dynamic>{
          if (isManual) 'manual_offline': true,
          'availability_status': 'offline',
          'is_online': false,
          'vehicle_available': false,
          'last_seen': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        };
        unawaited(_firestore.collection('Driver').doc(uid).set(offlinePayload, SetOptions(merge: true)));
        final brokerId = _brokerId;
        if (brokerId != null && brokerId.isNotEmpty) {
          unawaited(_firestore
              .collection('Broker')
              .doc(brokerId)
              .collection('DriverNetwork')
              .doc(uid)
              .set(offlinePayload, SetOptions(merge: true))
              .catchError((_) {}));
        }
      }
    } catch (_) {}
    if (!isClosed) {
      emit(state.copyWith(
        isTracking: false,
        statusMessage: isManual ? 'Tracking paused while offline' : 'Tracking paused in background',
      ));
    }
  }

  void resumeTracking() {
    User? currentUser;
    try {
      currentUser = _auth.currentUser;
    } catch (_) {
      currentUser = null;
    }
    final uid = currentUser?.uid ?? _activeUid ?? '';
    if (uid.isEmpty) return;
    _isOnline = true;
    startTracking(uid: uid, brokerId: _brokerId, isOnline: true);
    unawaited(refreshNow());
  }

  Future<void> stopTracking() async {
    _timer?.cancel();
    _timer = null;
    final String? uid = _activeUid;
    final String? brokerId = _brokerId;
    if (uid != null && uid.isNotEmpty) {
      try {
        final offlinePayload = {
          'availability_status': 'offline',
          'is_online': false,
          'vehicle_available': false,
          'updated_at': FieldValue.serverTimestamp(),
        };
        await _firestore.collection('Driver').doc(uid).set(offlinePayload, SetOptions(merge: true));
        if (brokerId != null && brokerId.isNotEmpty) {
          await _firestore
              .collection('Broker')
              .doc(brokerId)
              .collection('DriverNetwork')
              .doc(uid)
              .set(offlinePayload, SetOptions(merge: true))
              .catchError((_) {});
        }
      } catch (_) {}
    }
    _activeUid = null;
    _brokerId = null;
    _isOnline = false;
    _isUpdating = false;
    if (!isClosed) {
      emit(const DriverLocationState());
    }
  }

  /// Fetches actual GPS coordinates and updates ONLY location fields in Firestore
  /// and in this isolated Cubit state.
  Future<bool> refreshNow({bool forceAddressLookup = false}) async {
    if (_isUpdating) return false;
    User? currentUser;
    try {
      currentUser = _auth.currentUser;
    } catch (_) {
      return false;
    }
    if (currentUser == null) return false;

    _isUpdating = true;
    if (!isClosed) {
      emit(state.copyWith(isUpdating: true));
    }

    try {
      final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!isClosed) {
          emit(state.copyWith(
            isUpdating: false,
            statusMessage: 'GPS disabled on device. Enable location services.',
          ));
        }
        return false;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (!isClosed) {
            emit(state.copyWith(
              isUpdating: false,
              statusMessage: 'Location permission denied',
            ));
          }
          return false;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        if (!isClosed) {
          emit(state.copyWith(
            isUpdating: false,
            statusMessage: 'Location permission permanently denied',
          ));
        }
        return false;
      }

      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );

      final String uid = currentUser.uid;
      final now = DateTime.now();

      final Map<String, dynamic> locationPayload = {
        'driver_latitude': position.latitude,
        'driver_longitude': position.longitude,
        'last_location_update': FieldValue.serverTimestamp(),
        'last_seen': FieldValue.serverTimestamp(),
        'manual_offline': false,
        'availability_status': 'online',
        'vehicle_available': true,
        'updated_at': FieldValue.serverTimestamp(),
      };

      await _firestore
          .collection('Driver')
          .doc(uid)
          .set(locationPayload, SetOptions(merge: true));

      final String? brokerId = _brokerId;
      if (brokerId != null && brokerId.isNotEmpty) {
        try {
          await _firestore
              .collection('Broker')
              .doc(brokerId)
              .collection('DriverNetwork')
              .doc(uid)
              .set(locationPayload, SetOptions(merge: true));
        } catch (e) {
          AppLogger.warn('DriverNetwork location sync skipped: $e', 'DriverLocationCubit');
        }
      }

      if (!isClosed) {
        emit(state.copyWith(
          latitude: position.latitude,
          longitude: position.longitude,
          lastUpdated: now,
          isUpdating: false,
          statusMessage: 'Live GPS active · 5s',
        ));
      }

      // Decoupled reverse geocoding (retains last valid address on failure)
      unawaited(
        _resolveAndSyncAddress(
          uid: uid,
          brokerId: brokerId,
          latitude: position.latitude,
          longitude: position.longitude,
          isBackgroundTracking: !forceAddressLookup,
        ),
      );

      return true;
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          isUpdating: false,
          statusMessage: 'Waiting for GPS / network (${e.runtimeType})',
        ));
      }
      return false;
    } finally {
      _isUpdating = false;
    }
  }

  Future<void> _resolveAndSyncAddress({
    required String uid,
    required String? brokerId,
    required double latitude,
    required double longitude,
    required bool isBackgroundTracking,
  }) async {
    final geo = await ReverseGeocodingService().reverseGeocode(
      latitude,
      longitude,
      isBackgroundTracking: isBackgroundTracking,
    );

    if (!geo.isFallback && geo.address.isNotEmpty) {
      if (!isClosed) {
        emit(state.copyWith(currentAddress: geo.address));
      }
      final addrPayload = {'current_address': geo.address};
      try {
        await _firestore
            .collection('Driver')
            .doc(uid)
            .set(addrPayload, SetOptions(merge: true));
        if (brokerId != null && brokerId.isNotEmpty) {
          await _firestore
              .collection('Broker')
              .doc(brokerId)
              .collection('DriverNetwork')
              .doc(uid)
              .set(addrPayload, SetOptions(merge: true));
        }
      } catch (e) {
        AppLogger.warn('Driver address sync skipped: $e', 'DriverLocationCubit');
      }
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    _timer = null;
    return super.close();
  }
}
