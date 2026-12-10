import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationState.dart';

/// UI state facade synchronized with the app-wide persistent
/// [DriverLocationService] singleton.
///
/// Closing or navigating away from any screen never resets or stops the
/// underlying background location & 2s heartbeat service.
class DriverLocationCubit extends Cubit<DriverLocationState> {
  DriverLocationCubit({DriverLocationService? locationService})
      : _service = locationService ?? DriverLocationService(),
        super(const DriverLocationState()) {
    _serviceListener = _syncFromServiceSnapshot;
    _service.statusNotifier.addListener(_serviceListener);
    _syncFromServiceSnapshot();
  }

  static const Duration updateInterval = DriverLocationService.rideUpdateInterval;

  final DriverLocationService _service;
  late final VoidCallback _serviceListener;

  void _syncFromServiceSnapshot() {
    if (isClosed) return;
    final snap = _service.currentSnapshot;
    emit(state.copyWith(
      latitude: snap.latitude ?? state.latitude,
      longitude: snap.longitude ?? state.longitude,
      currentAddress: (snap.currentAddress != null && snap.currentAddress!.isNotEmpty)
          ? snap.currentAddress
          : state.currentAddress,
      lastUpdated: snap.lastLocationUpdate ?? state.lastUpdated,
      isTracking: snap.isTracking,
      isUpdating: snap.isUpdating,
      statusMessage: snap.statusMessage,
    ));
  }

  /// Synchronizes UI state from the currently running background service
  /// without restarting streams or overwriting coordinates.
  void syncFromService() {
    _syncFromServiceSnapshot();
  }

  /// Seeds initial coordinates from [DriverModel] and keeps background tracking
  /// aligned with [isOnline] and explicit [manualOffline] state without restarting
  /// an already-active tracking session.
  void seedFromDriver({
    required String uid,
    String? brokerId,
    bool isOnline = true,
    bool manualOffline = false,
    bool trackingEnabled = false,
    String availabilityStatus = 'online',
    double? latitude,
    double? longitude,
    String? currentAddress,
    DateTime? lastUpdated,
  }) {
    if (latitude != null && longitude != null) {
      _service.seedKnownLocation(
        latitude: latitude,
        longitude: longitude,
        currentAddress: currentAddress,
        lastUpdated: lastUpdated,
      );
      if (!isClosed) {
        emit(state.copyWith(
          latitude: latitude,
          longitude: longitude,
          currentAddress: (currentAddress != null && currentAddress.isNotEmpty)
              ? currentAddress
              : state.currentAddress,
          lastUpdated: lastUpdated ?? state.lastUpdated,
        ));
      }
    }

    final bool shouldTrack = uid.isNotEmpty &&
        !manualOffline &&
        (isOnline || trackingEnabled || availabilityStatus == 'online' || availabilityStatus == 'on_ride');

    if (shouldTrack) {
      unawaited(startTracking(uid: uid, brokerId: brokerId, isOnline: true));
    } else if (manualOffline || availabilityStatus == 'offline') {
      unawaited(_service.stopOnlinePresence(isManual: true));
    }
  }

  /// Starts or maintains persistent background tracking for [uid].
  /// Safe to invoke repeatedly across tab/module switches (no duplicate streams).
  Future<bool> startTracking({
    required String uid,
    String? brokerId,
    bool isOnline = true,
  }) async {
    if (uid.isEmpty || !isOnline) return false;

    final bool alreadyActive =
        _service.isOnlinePresenceActive && _service.activeDriverId == uid;
    if (!alreadyActive && !isClosed) {
      emit(state.copyWith(
        isTracking: true,
        statusMessage: 'Live GPS · 2s',
      ));
    }

    final ok = await _service.startOnlinePresence(
      driverId: uid,
      brokerId: brokerId,
    );
    _syncFromServiceSnapshot();
    return ok;
  }

  /// Pauses ONLY on explicit manual offline action (`isManual == true`).
  /// App lifecycle pause or screen navigation (`isManual == false`) NEVER marks
  /// the Driver Offline or stops background location tracking.
  void pauseTracking({bool isManual = true}) {
    if (!isManual) {
      // Background navigation / app minimize must NOT mark Driver Offline.
      return;
    }
    unawaited(_service.stopOnlinePresence(isManual: true));
    if (!isClosed) {
      emit(state.copyWith(
        isTracking: false,
        statusMessage: 'Tracking paused while offline',
      ));
    }
  }

  /// Synchronizes UI state on app resume cleanly without duplicating tracking.
  void resumeTracking() {
    _syncFromServiceSnapshot();
  }

  /// Stops all background tracking completely and resets state (used on Logout).
  Future<void> stopTracking() async {
    await _service.stopTracking(writeOfflineToFirestore: true);
    if (!isClosed) {
      emit(const DriverLocationState());
    }
  }

  /// Triggers an immediate GPS coordinate & optional address refresh via the
  /// unified background service.
  Future<bool> refreshNow({bool forceAddressLookup = false}) async {
    if (!isClosed) {
      emit(state.copyWith(isUpdating: true));
    }
    final ok = await _service.refreshNow(
      forceAddressLookup: forceAddressLookup,
    );
    _syncFromServiceSnapshot();
    return ok;
  }

  @override
  Future<void> close() {
    _service.statusNotifier.removeListener(_serviceListener);
    // Intentionally do NOT call _service.stopTracking() here: Driver presence
    // must outlive individual Flutter widgets or routes.
    return super.close();
  }
}
