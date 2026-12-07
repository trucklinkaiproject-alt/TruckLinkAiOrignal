abstract class GetBrokerState {}

class GetBrokerInitialState extends GetBrokerState {}

class GetBrokerLoadingState extends GetBrokerState {}

class GetBrokerLoadedState extends GetBrokerState {
  final List<Map<String, dynamic>> brokers;
  final List<Map<String, dynamic>> offlineBrokers;

  GetBrokerLoadedState({
    this.brokers = const [],
    this.offlineBrokers = const [],
  });
}

class GetBrokerErrorState extends GetBrokerState {
  final String error;
  GetBrokerErrorState(this.error);
}
