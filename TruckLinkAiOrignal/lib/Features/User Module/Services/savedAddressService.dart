import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/savedAddressModel.dart';

class SavedAddressService {
  SavedAddressService._internal();
  static final SavedAddressService _instance = SavedAddressService._internal();
  factory SavedAddressService() => _instance;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _col(String uid) {
    return _firestore.collection('User').doc(uid).collection('SavedAddresses');
  }

  Stream<List<SavedAddressModel>> watchAddresses(String uid) {
    if (uid.isEmpty) return const Stream.empty();
    return _col(uid).snapshots().map((snap) {
      final list = snap.docs
          .map((d) => SavedAddressModel.fromMap(d.data(), id: d.id))
          .toList();
      list.sort((a, b) {
        if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
        final aTime = a.updatedAt ?? a.createdAt ?? DateTime(2000);
        final bTime = b.updatedAt ?? b.createdAt ?? DateTime(2000);
        return bTime.compareTo(aTime);
      });
      return list;
    });
  }

  Future<List<SavedAddressModel>> fetchAddresses(String uid) async {
    if (uid.isEmpty) return [];
    final snap = await _col(uid).get();
    final list = snap.docs
        .map((d) => SavedAddressModel.fromMap(d.data(), id: d.id))
        .toList();
    list.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return list;
  }

  Future<String> saveAddress({
    required String uid,
    String? existingId,
    required String title,
    required String address,
    required String city,
    required double latitude,
    required double longitude,
    String details = '',
    bool isDefault = false,
  }) async {
    final col = _col(uid);
    final docRef = (existingId != null && existingId.isNotEmpty)
        ? col.doc(existingId)
        : col.doc();

    final batch = _firestore.batch();
    if (isDefault) {
      final existingSnap = await col.where('is_default', isEqualTo: true).get();
      for (final d in existingSnap.docs) {
        if (d.id != docRef.id) {
          batch.update(d.reference, {'is_default': false});
        }
      }
    }

    final payload = <String, dynamic>{
      'id': docRef.id,
      'title': title.trim(),
      'address': address.trim(),
      'city': city.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'details': details.trim(),
      'is_default': isDefault,
      'updated_at': FieldValue.serverTimestamp(),
    };
    if (existingId == null || existingId.isEmpty) {
      payload['created_at'] = FieldValue.serverTimestamp();
    }

    batch.set(docRef, payload, SetOptions(merge: true));
    await batch.commit();
    return docRef.id;
  }

  Future<void> setDefaultAddress(String uid, String addressId) async {
    final col = _col(uid);
    final snap = await col.get();
    final batch = _firestore.batch();
    for (final doc in snap.docs) {
      batch.update(doc.reference, {
        'is_default': doc.id == addressId,
        'updated_at': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> deleteAddress(String uid, String addressId) async {
    await _col(uid).doc(addressId).delete();
  }
}

