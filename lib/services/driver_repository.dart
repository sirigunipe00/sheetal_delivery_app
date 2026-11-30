import 'dart:io';

import 'package:sheetal_driver_app/models/cod_payment.dart';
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
    final row = await _db.from('drivers').select().eq('id', id).maybeSingle();
    if (row == null) return null;
    return DriverProfile.fromMap(row);
  }

  Future<DriverProfile> upsertProfile({
    required String id,
    required String fullName,
    required String phone,
    required String email,
    required String vehicleNumber,
    String vehicleType = 'bike',
    String licenceNumber = '',
    String address = '',
    String emergencyContact = '',
    bool phoneVerified = false,
    String verificationStatus = 'draft',
    String? profilePhotoUrl,
  }) async {
    final row = await _db
        .from('drivers')
        .upsert({
          'id': id,
          'full_name': fullName,
          'phone': phone,
          'email': email,
          'vehicle_number': vehicleNumber,
          'vehicle_type': vehicleType,
          'licence_number': licenceNumber,
          'address': address,
          'emergency_contact': emergencyContact,
          'phone_verified': phoneVerified,
          'verification_status': verificationStatus,
          'profile_photo_url': profilePhotoUrl,
          'is_online': false,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .select()
        .single();
    return DriverProfile.fromMap(row);
  }

  Future<String?> requestPhoneOtp(String phone) async {
    final raw = await _db.rpc(
      'request_partner_phone_otp',
      params: {'p_phone': phone},
    );
    if (raw is Map && raw['debug_otp'] != null) {
      return raw['debug_otp'].toString();
    }
    return null;
  }

  Future<void> verifyPhoneOtp({
    required String phone,
    required String code,
  }) async {
    final raw = await _db.rpc(
      'verify_partner_phone_otp',
      params: {'p_phone': phone, 'p_code': code},
    );
    if (raw is! Map || raw['ok'] != true) {
      throw Exception(
        (raw is Map ? raw['error'] : null)?.toString() ?? 'OTP verification failed',
      );
    }
  }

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
      'account_holder': accountHolder.trim().isEmpty ? null : accountHolder.trim(),
      'account_number':
          accountNumber.trim().isEmpty ? null : accountNumber.trim(),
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
    final ext = localPath.split('.').last.toLowerCase();
    final path = '$driverId/$docType.$ext';
    final bytes = await file.readAsBytes();
    await _db.storage.from('driver-documents').uploadBinary(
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
      'file_name': '$docType.$ext',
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
    final row =
        await _db.from('drivers').update(payload).eq('id', id).select().single();
    return DriverProfile.fromMap(row);
  }

  Future<void> updateLocation({
    required String id,
    required double latitude,
    required double longitude,
  }) async {
    await _db.from('drivers').update({
      'latitude': latitude,
      'longitude': longitude,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  /// Persist / clear the device FCM token used for nearby order pushes.
  Future<void> saveFcmToken({
    required String driverId,
    required String? token,
  }) async {
    await _db.from('drivers').update({
      'fcm_token': token,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', driverId);
  }

  Future<List<DeliveryOrder>> fetchPlaced() {
    final since = DateTime.now()
        .toUtc()
        .subtract(DeliveryOrder.offerMaxAge)
        .toIso8601String();
    return _orders((query) => query
        .eq('status', 'placed')
        .gte('created_at', since)
        .order('created_at', ascending: false)
        .limit(40));
  }

  Future<List<DeliveryOrder>> fetchActive(String driverId) {
    return _orders((query) => query
        .eq('driver_id', driverId)
        .inFilter('status', ['preparing', 'out_for_delivery'])
        .order('created_at', ascending: false));
  }

  Future<List<DeliveryOrder>> fetchHistory(String driverId) {
    return _orders((query) => query
        .eq('driver_id', driverId)
        .eq('status', 'delivered')
        .order('created_at', ascending: false)
        .limit(50));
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

  Future<DeliveryStore> fetchStore() async {
    try {
      final row =
          await _db.from('delivery_stores').select().eq('id', 1).maybeSingle();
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
    await _db.from('orders').update({
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', orderId).eq('driver_id', driverId);
  }

  Future<void> release(String orderId, String driverId) async {
    await _db.from('orders').update({
      'driver_id': null,
      'status': 'placed',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', orderId).eq('driver_id', driverId);
  }

  Future<List<DeliveryOrder>> _orders(dynamic Function(dynamic query) apply) async {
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

  // ---------------------------------------------------------------------------
  // COD Payment Collection, Dynamic Razorpay QR & Cash Settlements
  // ---------------------------------------------------------------------------

  Future<CodQrCreateResult> createCodQr({
    required String orderId,
    bool forceRegenerate = false,
  }) async {
    try {
      final res = await _db.functions.invoke(
        'create-cod-qr',
        body: {
          'order_id': orderId,
          'force_regenerate': forceRegenerate,
        },
      );
      final map = _mapFromDynamic(res.data);
      if (map == null) {
        return const CodQrCreateResult(error: 'Invalid response from QR server');
      }
      if (map['already_paid'] == true) {
        return const CodQrCreateResult(alreadyPaid: true);
      }
      if (map['ok'] != true) {
        return CodQrCreateResult(
          featureUnavailable: map['code'] == 'qr_feature_unavailable',
          error: map['error']?.toString() ?? 'Could not generate UPI QR',
        );
      }
      final qrMap = _mapFromDynamic(map['qr']);
      if (qrMap == null) {
        return const CodQrCreateResult(error: 'Missing QR details in response');
      }
      return CodQrCreateResult(qr: CodQrSession.fromMap(qrMap));
    } catch (e) {
      final details = _extractFunctionMap(e);
      if (details != null) {
        if (details['already_paid'] == true) {
          return const CodQrCreateResult(alreadyPaid: true);
        }
        return CodQrCreateResult(
          featureUnavailable: details['code'] == 'qr_feature_unavailable',
          error: details['error']?.toString() ?? _extractFunctionError(e),
        );
      }
      return CodQrCreateResult(error: _extractFunctionError(e));
    }
  }

  Future<CodQrVerifyResult> verifyCodQrPayment({
    required String orderId,
    String? razorpayQrId,
  }) async {
    try {
      final res = await _db.functions.invoke(
        'verify-cod-qr-payment',
        body: {
          'order_id': orderId,
          if (razorpayQrId != null && razorpayQrId.isNotEmpty)
            'razorpay_qr_id': razorpayQrId,
        },
      );
      final map = _mapFromDynamic(res.data);
      if (map == null) {
        return const CodQrVerifyResult(paid: false, qrStatus: 'error', error: 'Invalid verify response');
      }
      final qrMap = _mapFromDynamic(map['qr']);
      final colMap = _mapFromDynamic(map['collection']);
      final paid = map['payment_status'] == 'paid';
      return CodQrVerifyResult(
        paid: paid,
        qrStatus: map['qr_status']?.toString() ?? (paid ? 'paid' : 'pending'),
        qr: qrMap == null ? null : CodQrSession.fromMap(qrMap),
        collection: colMap == null ? null : CodCollectionRecord.fromMap(colMap),
        error: map['ok'] == false ? map['error']?.toString() : null,
      );
    } catch (e) {
      final details = _extractFunctionMap(e);
      return CodQrVerifyResult(
        paid: details?['payment_status'] == 'paid',
        qrStatus: details?['qr_status']?.toString() ?? 'error',
        error: details?['error']?.toString() ?? _extractFunctionError(e),
      );
    }
  }

  Future<CodCollectionRecord> recordCodCashCollection({
    required String orderId,
    required String idempotencyKey,
    String? notes,
  }) async {
    try {
      final res = await _db.functions.invoke(
        'record-cod-cash-collection',
        body: {
          'order_id': orderId,
          'idempotency_key': idempotencyKey,
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        },
      );
      final map = _mapFromDynamic(res.data);
      if (map == null || map['ok'] != true) {
        throw Exception(map?['error']?.toString() ?? 'Could not record cash collection');
      }
      final col = await fetchOrderCollection(orderId);
      if (col != null) return col;
      final resMap = _mapFromDynamic(map['result']);
      return CodCollectionRecord(
        id: resMap?['collection_id']?.toString() ?? '',
        orderId: orderId,
        driverId: _db.auth.currentUser?.id ?? '',
        collectionMethod: 'cash',
        amountPaise: (resMap?['amount_paise'] as num?)?.round() ?? 0,
        status: 'verified',
        verificationSource: 'driver_cash_confirmation',
        collectedAt: DateTime.now(),
        notes: notes,
      );
    } catch (e) {
      final details = _extractFunctionMap(e);
      if (details != null && details['error'] != null) {
        throw Exception(details['error'].toString());
      }
      throw Exception(_extractFunctionError(e));
    }
  }

  Future<CashSettlementRequest> submitCashSettlement({
    required int amountPaise,
    required String handoverMode,
    required String idempotencyKey,
    String? referenceNote,
    String? driverNote,
  }) async {
    try {
      final res = await _db.functions.invoke(
        'submit-cash-settlement',
        body: {
          'amount_paise': amountPaise,
          'handover_mode': handoverMode,
          'idempotency_key': idempotencyKey,
          if (referenceNote != null && referenceNote.trim().isNotEmpty)
            'reference_note': referenceNote.trim(),
          if (driverNote != null && driverNote.trim().isNotEmpty)
            'driver_note': driverNote.trim(),
        },
      );
      final map = _mapFromDynamic(res.data);
      if (map == null || map['ok'] != true) {
        throw Exception(map?['error']?.toString() ?? 'Settlement submission failed');
      }
      final resultMap = _mapFromDynamic(map['result']);
      final reqMap = _mapFromDynamic(resultMap?['settlement']);
      if (reqMap == null) {
        throw Exception('Missing settlement record in response');
      }
      return CashSettlementRequest.fromMap(reqMap);
    } catch (e) {
      final details = _extractFunctionMap(e);
      if (details != null && details['error'] != null) {
        throw Exception(details['error'].toString());
      }
      throw Exception(_extractFunctionError(e));
    }
  }

  Future<CodQrSession?> fetchOrderLatestQr(String orderId) async {
    try {
      final row = await _db
          .from('cod_payment_qrs')
          .select()
          .eq('order_id', orderId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return null;
      return CodQrSession.fromMap(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  Future<CodCollectionRecord?> fetchOrderCollection(String orderId) async {
    try {
      final row = await _db
          .from('cod_collections')
          .select()
          .eq('order_id', orderId)
          .maybeSingle();
      if (row == null) return null;
      return CodCollectionRecord.fromMap(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  Future<CodWalletSummary> fetchCodWalletSummary(String driverId) async {
    try {
      final results = await Future.wait([
        _db
            .from('driver_cod_balances')
            .select()
            .eq('driver_id', driverId)
            .maybeSingle(),
        _db
            .from('cod_collections')
            .select()
            .eq('driver_id', driverId)
            .order('collected_at', ascending: false)
            .limit(40),
        _db
            .from('cash_settlement_requests')
            .select()
            .eq('driver_id', driverId)
            .order('created_at', ascending: false)
            .limit(40),
        _db
            .from('driver_financial_ledger')
            .select()
            .eq('driver_id', driverId)
            .order('created_at', ascending: false)
            .limit(60),
      ]);

      final balanceRow = results[0] as Map<String, dynamic>?;
      final balance = balanceRow == null
          ? DriverCodBalance.empty
          : DriverCodBalance.fromMap(balanceRow);

      final collections = [
        for (final row in results[1] as List)
          if (row is Map) CodCollectionRecord.fromMap(Map<String, dynamic>.from(row)),
      ];
      final settlements = [
        for (final row in results[2] as List)
          if (row is Map) CashSettlementRequest.fromMap(Map<String, dynamic>.from(row)),
      ];
      final ledger = [
        for (final row in results[3] as List)
          if (row is Map) FinancialLedgerEntry.fromMap(Map<String, dynamic>.from(row)),
      ];

      return CodWalletSummary(
        balance: balance,
        collections: collections,
        settlements: settlements,
        ledger: ledger,
      );
    } catch (_) {
      return CodWalletSummary.empty;
    }
  }

  Map<String, dynamic>? _mapFromDynamic(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  Map<String, dynamic>? _extractFunctionMap(Object error) {
    try {
      final details = (error as dynamic).details;
      return _mapFromDynamic(details);
    } catch (_) {
      return null;
    }
  }

  String _extractFunctionError(Object error) {
    final map = _extractFunctionMap(error);
    if (map != null && map['error'] != null) {
      return map['error'].toString();
    }
    return error
        .toString()
        .replaceFirst('Exception: ', '')
        .replaceFirst(RegExp(r'^FunctionException\([^)]*\)\s*'), '');
  }
}
