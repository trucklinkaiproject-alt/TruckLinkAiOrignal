import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

/// Converts the mixed date representations stored on Broker request documents
/// (Firestore [Timestamp], `DateTime`, epoch millis, ISO strings and the legacy
/// `dd-MM-yyyy, hh:mm a` string written by the shipper app) into one readable
/// format, so raw values such as `Timestamp(seconds=..., nanoseconds=...)` are
/// never shown to the Broker.
class BrokerDateFormatter {
  BrokerDateFormatter._();

  static final DateFormat _displayFormat = DateFormat('dd MMM yyyy, hh:mm a');
  static final DateFormat _legacyFormat = DateFormat('dd-MM-yyyy, hh:mm a');
  static final RegExp _timestampString = RegExp(r'seconds=(\d+)');

  static DateTime? parse(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is Map) {
      final seconds = raw['seconds'] ?? raw['_seconds'];
      if (seconds is num) {
        return DateTime.fromMillisecondsSinceEpoch((seconds * 1000).toInt());
      }
      return null;
    }
    if (raw is String) {
      final value = raw.trim();
      if (value.isEmpty) return null;
      final iso = DateTime.tryParse(value);
      if (iso != null) return iso;
      try {
        return _legacyFormat.parseLoose(value);
      } catch (_) {}
      final match = _timestampString.firstMatch(value);
      if (match != null) {
        return DateTime.fromMillisecondsSinceEpoch(
          int.parse(match.group(1)!) * 1000,
        );
      }
    }
    return null;
  }

  /// Best available creation time of a request document. `createdAt` can be
  /// briefly null in a local snapshot while the server timestamp is pending,
  /// so the shipper-written `date` string is used as a fallback.
  static DateTime? requestCreatedAt(Map<String, dynamic> data) =>
      parse(data['createdAt']) ?? parse(data['created_at']) ?? parse(data['date']);

  static String format(dynamic raw, {String fallback = 'Date not available'}) {
    final dt = parse(raw);
    return dt == null ? fallback : _displayFormat.format(dt);
  }

  static String formatRequestDate(
    Map<String, dynamic> data, {
    String fallback = 'Date not available',
  }) {
    final dt = requestCreatedAt(data);
    return dt == null ? fallback : _displayFormat.format(dt);
  }
}
