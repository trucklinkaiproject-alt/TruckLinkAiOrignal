import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';

class SavedAddressModel {
  final String id;
  final String title;
  final String address;
  final String city;
  final double latitude;
  final double longitude;
  final String details;
  final bool isDefault;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const SavedAddressModel({
    required this.id,
    required this.title,
    required this.address,
    required this.city,
    required this.latitude,
    required this.longitude,
    this.details = '',
    this.isDefault = false,
    this.createdAt,
    this.updatedAt,
  });

  factory SavedAddressModel.fromMap(Map<String, dynamic> map, {required String id}) {
    DateTime? parseDt(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return SavedAddressModel(
      id: id,
      title: (map['title'] ?? 'Saved Address').toString(),
      address: (map['address'] ?? '').toString(),
      city: (map['city'] ?? '').toString(),
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
      details: (map['details'] ?? '').toString(),
      isDefault: map['is_default'] == true || map['isDefault'] == true,
      createdAt: parseDt(map['created_at'] ?? map['createdAt']),
      updatedAt: parseDt(map['updated_at'] ?? map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title.trim(),
      'address': address.trim(),
      'city': city.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'details': details.trim(),
      'is_default': isDefault,
      'updated_at': FieldValue.serverTimestamp(),
    };
  }

  LocationModel toLocationModel() {
    final String fullAddress = details.trim().isNotEmpty
        ? '$address (${details.trim()})'
        : address;
    return LocationModel(
      city: city,
      address: fullAddress,
      latitude: latitude,
      longitude: longitude,
      displayName: fullAddress,
    );
  }
}

