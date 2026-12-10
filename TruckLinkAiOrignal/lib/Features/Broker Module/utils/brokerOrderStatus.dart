/// Canonical grouping of the existing `IncomingRequests.status` values used by
/// the Broker dashboard counters and the Order History tabs, so both screens
/// classify every order identically. No new status values are introduced.
class BrokerOrderStatus {
  BrokerOrderStatus._();

  /// New request, Broker has not quoted yet.
  static const Set<String> pending = {'pending'};

  /// Broker quote submitted, waiting for the shipper's decision.
  static const Set<String> awaitingShipper = {'fare_offered', 'offer_sent_by_broker'};

  /// Shipper accepted; order is being assigned or is in progress.
  static const Set<String> active = {
    'accepted',
    'driver_offer_sent',
    'driver_rejected',
    'accepted_by_driver',
    'driver_assigned',
    'arrived_at_pickup',
    'picked_up',
    'heading_to_drop',
    'started',
    'in_transit',
    'in_progress',
  };

  static const Set<String> completed = {'completed', 'delivered'};

  static const Set<String> rejected = {'rejected', 'cancelled'};

  static String normalize(dynamic raw) =>
      (raw ?? 'pending').toString().trim().toLowerCase();
}
