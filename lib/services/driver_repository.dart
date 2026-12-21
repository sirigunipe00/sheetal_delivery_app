import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/models/delivery_store.dart';
import 'package:sheetal_driver_app/models/driver_profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AcceptOfferResult {
  const AcceptOfferResult({this.order, this.store, this.error});

  final DeliveryOrder? order;
  final DeliveryStore? store;
  final String? error;

  bool get ok => order != null && error == null;
}

class DriverRepository {
  DriverRepository({this._client});

  final SupabaseClient? _client;

  SupabaseClient get _db => _client ?? Supabase.instance.client;

  Future<DriverProfile?> fetchProfile(String id) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        // Always read the signed-in partner row. A stale/mismatched id plus RLS
        // looks exactly like "no profile" and traps the APK on setup.
        final uid = _db.auth.currentUser?.id ?? id;
        final row = await _db
            .from('drivers')
            .select()
            .eq('id', uid)
            .maybeSingle();
        if (row == null) {
          if (attempt < 2) {
            await Future<void>.delayed(
              Duration(milliseconds: 350 * (attempt + 1)),
            );
            continue;
          }
          return null;
        }
        return DriverProfile.fromMap(Map<String, dynamic>.from(row));
      } catch (failure) {
        lastError = failure;
        if (attempt == 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
      }
    }
    if (lastError != null) throw lastError;
    return null;
  }

  Future<List<StoreOption>> fetchActiveStores() async {
    final rows = await _db
        .from('warehouses')
        .select('id, code, name, address, city, pincode')
        .eq('is_active', true)
        .order('name', ascending: true);
    return [
      for (final row in rows as List)
        if (row is Map) StoreOption.fromMap(Map<String, dynamic>.from(row)),
    ];
  }

  Future<DriverProfile> upsertProfile({
    required String id,
    required String fullName,
    required String phone,
    required String email,
    required String vehicleNumber,
    String vehicleType = 'bike',
    String licenceNumber = '',
    String panNumber = '',
    String address = '',
    String emergencyContact = '',
    bool phoneVerified = false,
    String verificationStatus = 'draft',
    String? profilePhotoUrl,
    String? warehouseId,
  }) async {
    final payload = <String, dynamic>{
      'id': id,
      'full_name': fullName,
      'phone': phone,
      'email': email,
      'vehicle_number': vehicleNumber,
      'vehicle_type': vehicleType,
      'licence_number': licenceNumber,
      if (panNumber.trim().isNotEmpty)
        'pan_number': panNumber.trim().toUpperCase(),
      'address': address,
      'emergency_contact': emergencyContact,
      if (warehouseId != null && warehouseId.isNotEmpty)
        'warehouse_id': warehouseId,
      'phone_verified': phoneVerified,
      'verification_status': verificationStatus,
      'profile_photo_url': profilePhotoUrl,
      'is_online': false,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      final row = await _db.from('drivers').upsert(payload).select().single();
      return DriverProfile.fromMap(row);
    } catch (e) {
      if (payload.containsKey('pan_number') &&
          e.toString().toLowerCase().contains('pan_number')) {
        payload.remove('pan_number');
        final row = await _db.from('drivers').upsert(payload).select().single();
        return DriverProfile.fromMap(row);
      }
      rethrow;
    }
  }

  String _edgeError(Object? data, int? status, String fallback) {
    if (data is Map && data['error'] != null) return data['error'].toString();
    if (data is String && data.trim().isNotEmpty) return data.trim();
    return status != null ? '$fallback (code $status)' : fallback;
  }

  /// SMS OTP for partner login or registration (`purpose`: login | register).
  Future<void> requestPhoneOtp(String phone, {String purpose = 'login'}) async {
    try {
      final res = await _db.functions.invoke(
        'request-partner-otp',
        body: {'phone': phone, 'purpose': purpose},
      );
      final data = res.data;
      if (res.status != 200 || (data is Map && data['error'] != null)) {
        throw Exception(_edgeError(data, res.status, 'Could not send OTP'));
      }
    } on FunctionException catch (e) {
      throw Exception(_edgeError(e.details, e.status, 'Could not send OTP'));
    }
  }

  /// Verifies registration OTP (no session). Returns normalized phone.
  Future<String> verifyRegisterPhoneOtp({
    required String phone,
    required String code,
  }) async {
    try {
      final res = await _db.functions.invoke(
        'verify-partner-otp',
        body: {'phone': phone, 'otp': code, 'purpose': 'register'},
      );
      final data = res.data;
      if (res.status != 200 || data is! Map || data['error'] != null) {
        throw Exception(_edgeError(data, res.status, 'Could not verify OTP'));
      }
      if (data['phone_verified'] != true) {
        throw Exception('OTP verification failed');
      }
      return data['phone']?.toString() ?? phone;
    } on FunctionException catch (e) {
      throw Exception(_edgeError(e.details, e.status, 'Could not verify OTP'));
    }
  }

  /// Login with phone OTP → sets Supabase session. Returns user id.
  Future<String> loginWithPhoneOtp({
    required String phone,
    required String code,
  }) async {
    try {
      final res = await _db.functions.invoke(
        'verify-partner-otp',
        body: {'phone': phone, 'otp': code, 'purpose': 'login'},
      );
      final data = res.data;
      if (res.status != 200 || data is! Map || data['error'] != null) {
        throw Exception(_edgeError(data, res.status, 'Could not verify OTP'));
      }
      final refresh = data['refresh_token']?.toString();
      final access = data['access_token']?.toString();
      if (refresh == null || refresh.isEmpty) {
        throw Exception('Could not start session. Please try again.');
      }
      await _db.auth.setSession(
        refresh,
        accessToken: (access != null && access.isNotEmpty) ? access : null,
      );
      final sessionId = _db.auth.currentUser?.id;
      final driverId = data['user_id']?.toString();
      if (sessionId == null || sessionId.isEmpty) {
        throw Exception('Could not sign in.');
      }
      if (driverId != null && driverId.isNotEmpty && driverId != sessionId) {
        await _db.auth.signOut();
        throw Exception('Could not start partner session. Please try again.');
      }
      return sessionId;
    } on FunctionException catch (e) {
      throw Exception(_edgeError(e.details, e.status, 'Could not verify OTP'));
    }
  }

  /// Ensures a random 4-digit pickup code exists for this order and returns it.
  Future<String?> ensurePickupCode(String orderId) async {
    try {
      final raw = await _db.rpc(
        'ensure_partner_pickup_code',
        params: {'p_order_id': orderId},
      );
      if (raw is! Map) return null;
      if (raw['ok'] != true) {
        debugPrint('[PickupCode] ${raw['error']}');
        return null;
      }
      final code = raw['pickup_otp']?.toString().trim();
      if (code == null || code.length != 4) return null;
      return code;
    } catch (e) {
      debugPrint('[PickupCode] $e');
      return null;
    }
  }

  /// Alias kept for older call sites.
  Future<String?> sendPickupOtp(String orderId) => ensurePickupCode(orderId);

  Future<void> confirmDeliveryPin({
    required String orderId,
    required String pin,
  }) async {
    try {
      final raw = await _db.rpc(
        'driver_confirm_delivery_pin',
        params: {'p_order_id': orderId, 'p_pin': pin},
      );
      if (raw is Map && raw['ok'] == true) return;
      throw Exception(
        (raw is Map ? raw['error'] : null)?.toString() ??
            'Could not confirm delivery code',
      );
    } on PostgrestException catch (e) {
      final msg = e.message.trim();
      if (msg.toLowerCase().contains('incorrect')) {
        throw Exception('Incorrect code. Please enter the correct code.');
      }
      throw Exception(msg.isEmpty ? 'Could not confirm delivery code' : msg);
    }
  }

  @Deprecated('Use verifyRegisterPhoneOtp / loginWithPhoneOtp')
  Future<void> verifyPhoneOtp({required String phone, required String code}) =>
      verifyRegisterPhoneOtp(phone: phone, code: code).then((_) {});

  Future<void> saveVehicle({
    required String driverId,
    required String vehicleType,
    required String registrationNumber,
    required String licenceNumber,
  }) async {
    await _db.from('driver_vehicles').upsert({
      'driver_id': driverId,
      'vehicle_type': vehicleType,
      'registration_number': registrationNumber,
      'licence_number': licenceNumber,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> savePayout({
    required String driverId,
    required String upiId,
    String accountHolder = '',
    String accountNumber = '',
    String ifsc = '',
  }) async {
    if (upiId.trim().isEmpty && accountNumber.trim().isEmpty) return;
    await _db.from('driver_payout_details').upsert({
      'driver_id': driverId,
      'upi_id': upiId.trim().isEmpty ? null : upiId.trim(),
      'account_holder': accountHolder.trim().isEmpty
          ? null
          : accountHolder.trim(),
      'account_number': accountNumber.trim().isEmpty
          ? null
          : accountNumber.trim(),
      'ifsc': ifsc.trim().isEmpty ? null : ifsc.trim().toUpperCase(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Uploads a local image into private bucket `driver-documents/{uid}/{type}.ext`
  Future<String> uploadDocument({
    required String driverId,
    required String docType,
    required String localPath,
  }) async {
    final file = File(localPath);
    final originalName = localPath.split(RegExp(r'[/\\]')).last;
    final ext = originalName.contains('.')
        ? originalName.split('.').last.toLowerCase()
        : 'jpg';
    final path = '$driverId/$docType.$ext';
    final bytes = await file.readAsBytes();
    await _db.storage
        .from('driver-documents')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            upsert: true,
            contentType: ext == 'png' ? 'image/png' : 'image/jpeg',
          ),
        );
    final signed = await _db.storage
        .from('driver-documents')
        .createSignedUrl(path, 60 * 60 * 24 * 365);
    await _db.from('driver_documents').upsert({
      'driver_id': driverId,
      'doc_type': docType,
      'storage_path': path,
      'public_url': signed,
      'file_name': originalName.isNotEmpty ? originalName : '$docType.$ext',
      'mime_type': ext == 'png' ? 'image/png' : 'image/jpeg',
    }, onConflict: 'driver_id,doc_type');
    return signed;
  }

  Future<DriverProfile> submitForReview(String driverId) async {
    final raw = await _db.rpc('submit_partner_for_review');
    if (raw is! Map || raw['ok'] != true) {
      throw Exception(
        (raw is Map ? raw['error'] : null)?.toString() ??
            'Could not submit for review',
      );
    }
    final profile = await fetchProfile(driverId);
    if (profile == null) throw Exception('Profile missing after submit');
    return profile;
  }

  Future<DriverProfile> setPresence({
    required String id,
    required bool online,
    double? latitude,
    double? longitude,
  }) async {
    final payload = <String, dynamic>{
      'is_online': online,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'latitude': ?latitude,
      'longitude': ?longitude,
    };
    final row = await _db
        .from('drivers')
        .update(payload)
        .eq('id', id)
        .select()
        .single();
    return DriverProfile.fromMap(row);
  }

  Future<void> updateLocation({
    required String id,
    required double latitude,
    required double longitude,
  }) async {
    await _db
        .from('drivers')
        .update({
          'latitude': latitude,
          'longitude': longitude,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id);
  }

  /// Persist / clear the device FCM token used for nearby order pushes.
  Future<void> saveFcmToken({
    required String driverId,
    required String? token,
  }) async {
    await _db
        .from('drivers')
        .update({
          'fcm_token': token,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', driverId);
  }

  Future<List<DeliveryOrder>> fetchPlaced({String? warehouseId}) {
    final since = DateTime.now()
        .toUtc()
        .subtract(DeliveryOrder.offerMaxAge)
        .toIso8601String();
    return _orders((query) {
      var q = query
          .eq('status', 'placed')
          .eq('store_status', 'accepted')
          .gte('created_at', since);
      if (warehouseId != null && warehouseId.isNotEmpty) {
        q = q.eq('warehouse_id', warehouseId);
      }
      return q.order('created_at', ascending: false).limit(40);
    });
  }

  Future<List<DeliveryOrder>> fetchActive(String driverId) {
    return _orders(
      (query) => query
          .eq('driver_id', driverId)
          .inFilter('status', ['preparing', 'out_for_delivery'])
          .order('created_at', ascending: false),
    );
  }

  Future<List<DeliveryOrder>> fetchHistory(String driverId) {
    return _orders(
      (query) => query
          .eq('driver_id', driverId)
          .eq('status', 'delivered')
          .order('updated_at', ascending: false)
          .limit(200),
    );
  }

  Future<DeliveryOrder?> fetchOrder(String id) async {
    final rows = await _orders((query) => query.eq('id', id).limit(1));
    if (rows.isEmpty) return null;
    return rows.first;
  }

  /// Direct claim fallback when [accept_delivery_offer] RPC is not deployed.
  Future<DeliveryOrder?> claim(String orderId, String driverId) async {
    final payload = {
      'driver_id': driverId,
      'status': 'preparing',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final data = await _db
        .from('orders')
        .update(payload)
        .eq('id', orderId)
        .eq('status', 'placed')
        .eq('store_status', 'accepted')
        .isFilter('driver_id', null)
        .select();
    final rows = _asOrders(data);
    if (rows.isEmpty) return null;
    return rows.first;
  }

  /// Accept a nearby delivery offer. Returns order + store (pickup) details.
  Future<AcceptOfferResult> acceptOffer(String orderId) async {
    try {
      final raw = await _db.rpc(
        'accept_delivery_offer',
        params: {'p_order_id': orderId},
      );
      if (raw is! Map) {
        return const AcceptOfferResult(error: 'Unexpected accept response');
      }
      final map = Map<String, dynamic>.from(raw);
      if (map['ok'] != true) {
        return AcceptOfferResult(
          error: map['error']?.toString() ?? 'Could not accept order',
        );
      }
      final orderMap = map['order'];
      final storeMap = map['store'];
      return AcceptOfferResult(
        order: orderMap is Map
            ? DeliveryOrder.fromMap(Map<String, dynamic>.from(orderMap))
            : null,
        store: storeMap is Map
            ? DeliveryStore.fromMap(Map<String, dynamic>.from(storeMap))
            : DeliveryStore.fallback,
      );
    } catch (e) {
      return AcceptOfferResult(error: e.toString());
    }
  }

  /// Reject / cancel a delivery offer for this partner.
  Future<void> rejectOffer(String orderId) async {
    try {
      await _db.rpc('reject_delivery_offer', params: {'p_order_id': orderId});
    } catch (_) {
      // Best-effort if RPC missing.
      try {
        await _db
            .from('driver_order_alerts')
            .update({
              'status': 'rejected',
              'responded_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('order_id', orderId)
            .eq('status', 'pending');
      } catch (_) {}
    }
  }

  /// Order IDs this partner already rejected (must not reappear on Home).
  Future<Set<String>> fetchRejectedOrderIds(String driverId) async {
    try {
      final rows = await _db
          .from('driver_order_alerts')
          .select('order_id')
          .eq('driver_id', driverId)
          .eq('status', 'rejected');
      final out = <String>{};
      for (final row in rows) {
        final id = row['order_id']?.toString();
        if (id != null && id.isNotEmpty) out.add(id);
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<DeliveryStore?> fetchWarehouseById(String warehouseId) async {
    try {
      final row = await _db
          .from('warehouses')
          .select(
            'id, code, name, phone, address, city, pincode, latitude, longitude',
          )
          .eq('id', warehouseId)
          .maybeSingle();
      if (row == null) return null;
      final addrParts = <String>[];
      final address = row['address']?.toString().trim() ?? '';
      final city = row['city']?.toString().trim() ?? '';
      final pincode = row['pincode']?.toString().trim() ?? '';
      if (address.isNotEmpty) addrParts.add(address);
      if (city.isNotEmpty &&
          !address.toLowerCase().contains(city.toLowerCase())) {
        addrParts.add(city);
      }
      if (pincode.isNotEmpty && !address.contains(pincode)) {
        if (addrParts.isNotEmpty) {
          addrParts[addrParts.length - 1] = '${addrParts.last} - $pincode';
        } else {
          addrParts.add(pincode);
        }
      }
      return DeliveryStore(
        name: row['name']?.toString().trim() ?? DeliveryStore.fallback.name,
        phone: row['phone']?.toString().trim() ?? '',
        address: addrParts.isEmpty
            ? DeliveryStore.fallback.address
            : addrParts.join(', '),
        latitude: double.tryParse(row['latitude']?.toString() ?? ''),
        longitude: double.tryParse(row['longitude']?.toString() ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  Future<DeliveryStore> fetchStore() async {
    try {
      final row = await _db
          .from('delivery_stores')
          .select()
          .eq('id', 1)
          .maybeSingle();
      if (row == null) return DeliveryStore.fallback;
      return DeliveryStore.fromMap(row);
    } catch (_) {
      return DeliveryStore.fallback;
    }
  }

  Future<void> updateStatus({
    required String orderId,
    required String driverId,
    required String status,
  }) async {
    await _db
        .from('orders')
        .update({
          'status': status,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', orderId)
        .eq('driver_id', driverId);
  }

  Future<void> release(String orderId, String driverId) async {
    await _db
        .from('orders')
        .update({
          'driver_id': null,
          'status': 'placed',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', orderId)
        .eq('driver_id', driverId);
  }

  Future<List<DeliveryOrder>> _orders(
    dynamic Function(dynamic query) apply,
  ) async {
    try {
      final data = await apply(_db.from('orders').select('*, order_items(*)'));
      return _asOrders(data);
    } catch (_) {
      final data = await apply(_db.from('orders').select());
      return _asOrders(data);
    }
  }

  List<DeliveryOrder> _asOrders(dynamic data) {
    if (data is! List) return const [];
    return [
      for (final row in data)
        if (row is Map) DeliveryOrder.fromMap(Map<String, dynamic>.from(row)),
    ];
  }
}
