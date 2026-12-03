class DriverLocationState {
  final double? latitude;
  final double? longitude;
  final String? currentAddress;
  final DateTime? lastUpdated;
  final String statusMessage;
  final bool isTracking;
  final bool isUpdating;

  const DriverLocationState({
    this.latitude,
    this.longitude,
    this.currentAddress,
    this.lastUpdated,
    this.statusMessage = 'GPS tracking ready',
    this.isTracking = false,
    this.isUpdating = false,
  });

  DriverLocationState copyWith({
    double? latitude,
    double? longitude,
    String? currentAddress,
    DateTime? lastUpdated,
    String? statusMessage,
    bool? isTracking,
    bool? isUpdating,
  }) {
    return DriverLocationState(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      currentAddress: currentAddress ?? this.currentAddress,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      statusMessage: statusMessage ?? this.statusMessage,
      isTracking: isTracking ?? this.isTracking,
      isUpdating: isUpdating ?? this.isUpdating,
    );
  }
}

