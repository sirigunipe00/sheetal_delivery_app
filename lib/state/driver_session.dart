import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sheetal_driver_app/core/auth_redirect.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/models/delivery_store.dart';
import 'package:sheetal_driver_app/models/driver_profile.dart';
import 'package:sheetal_driver_app/core/distance_util.dart';
import 'package:sheetal_driver_app/services/driver_repository.dart';
import 'package:sheetal_driver_app/services/live_location_publisher.dart';
import 'package:sheetal_driver_app/services/location_disclosure.dart';
import 'package:sheetal_driver_app/services/offer_alert_service.dart';
import 'package:sheetal_driver_app/services/push_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DriverSession extends ChangeNotifier with WidgetsBindingObserver {
  DriverSession({DriverRepository? repository})
    : _repo = repository ?? DriverRepository() {
    WidgetsBinding.instance.addObserver(this);
  }

  final DriverRepository _repo;

  /// Payout rate per km delivered (₹10/km -> e.g. 5 km = ₹50).
  static const int ratePerKm = 10;

  /// Distance radius around the driver's selected store to count as "in store zone".
  static const double storeZoneRadiusKm = 1.0;

  /// Agent must be within this distance of the drop point to mark delivered.
  static const double customerArrivalRadiusKm = 0.25;

  bool booting = true;
  bool busy = false;
  bool acting = false;
  String? error;
  String? userId;
  DriverProfile? profile;
  Position? position;
  List<DeliveryOrder> available = [];
  DeliveryOrder? active;
  List<DeliveryOrder> history = [];
  DeliveryOrder? incoming;

  /// Driver's assigned/selected store (from registration `warehouse_id`).
  DeliveryStore? assignedStore;

  /// Pickup / store details for the active or incoming offer.
  DeliveryStore? store;
  DeliveryStore? incomingStore;

  /// Step state for the active delivery flow on Home screen.
  bool reachedStore = false;
  bool reachedCustomer = false;
  final Set<int> checkedItemIndices = {};

  /// After accept (esp. from notification), Shell opens in-app order details.
  bool pendingOpenActiveDelivery = false;

  final List<DeliveryOrder> _queue = [];
  final Set<String> _notified = {};
  final Set<String> _rejectedIds = {};
  RealtimeChannel? _channel;
  StreamSubscription<Position>? _positionSub;
  bool _listening = false;
  bool _backgroundTracking = false;

  bool get isOnline => profile?.isOnline ?? false;
  bool get canGoOnline => profile?.canGoOnline ?? false;

  /// True while a delivery is assigned / in progress (cannot go offline).
  bool get hasActiveDelivery => active != null;
  bool get canGoOffline => !hasActiveDelivery;
  bool get needsOnboardingCompletion =>
      profile != null && (profile!.isDraft || profile!.isRejected);
  bool get waitingForAdmin => profile?.isPendingReview ?? false;

  SupabaseClient get _db => Supabase.instance.client;

  /// Current store to reference for distance / pickup display.
  DeliveryStore get currentStore =>
      store ?? assignedStore ?? DeliveryStore.fallback;

  /// Distance in km from driver's current GPS to their selected store.
  double? get distanceToAssignedStoreKm {
    final s = assignedStore;
    if (s == null || s.latitude == null || s.longitude == null) return null;
    final lat = position?.latitude ?? profile?.latitude;
    final lng = position?.longitude ?? profile?.longitude;
    return DistanceUtil.kmBetween(
      lat1: lat,
      lng1: lng,
      lat2: s.latitude,
      lng2: s.longitude,
    );
  }

  /// True when driver is inside their selected store's zone (within 1 km).
  bool get isInStoreZone {
    final s = assignedStore;
    if (s == null || s.latitude == null || s.longitude == null) {
      return true;
    }
    final dist = distanceToAssignedStoreKm;
    if (dist == null) return false;
    return dist <= storeZoneRadiusKm;
  }

  /// Delivery distance in km from store to customer drop location.
  double? deliveryDistanceKm(DeliveryOrder order) {
    final s = incomingStore ?? store ?? assignedStore;
    final storeToDrop = DistanceUtil.kmBetween(
      lat1: s?.latitude,
      lng1: s?.longitude,
      lat2: order.latitude,
      lng2: order.longitude,
    );
    if (storeToDrop != null) return storeToDrop;
    return distanceToCustomerKm(order);
  }

  /// Earnings for one order at ₹10 per km (e.g., 5 km = ₹50).
  int earningForOrder(DeliveryOrder order) {
    final km = deliveryDistanceKm(order);
    if (km == null || km <= 0) return 0;
    return (km * ratePerKm).round();
  }

  int get deliveriesToday => history
      .where(
        (order) =>
            isSameDay(order.updatedAt ?? order.createdAt, DateTime.now()),
      )
      .length;

  int get earningsToday => history
      .where(
        (order) =>
            isSameDay(order.updatedAt ?? order.createdAt, DateTime.now()),
      )
      .fold(0, (sum, order) => sum + earningForOrder(order));

  int get walletBalance =>
      history.fold(0, (sum, order) => sum + earningForOrder(order));

  int get lastOrderEarning =>
      history.isEmpty ? 0 : earningForOrder(history.first);

  bool get allItemsChecked {
    final order = active;
    if (order == null || order.items.isEmpty) return true;
    return checkedItemIndices.length >= order.items.length;
  }

  void markReachedStore() {
    reachedStore = true;
    checkedItemIndices.clear();
    notifyListeners();
  }

  void toggleItemReceived(int index) {
    if (checkedItemIndices.contains(index)) {
      checkedItemIndices.remove(index);
    } else {
      checkedItemIndices.add(index);
    }
    notifyListeners();
  }

  void markAllItemsReceived() {
    final count = active?.items.length ?? 0;
    checkedItemIndices
      ..clear()
      ..addAll(List<int>.generate(count, (i) => i));
    notifyListeners();
  }

  /// True when GPS is within [customerArrivalRadiusKm] of the order drop point.
  bool isNearCustomer(DeliveryOrder order) {
    final km = distanceToCustomerKm(order);
    return km != null && km <= customerArrivalRadiusKm;
  }

  /// Refreshes GPS, then returns an error if the agent is not at the customer.
  Future<String?> ensureNearCustomer(DeliveryOrder order) async {
    if (order.latitude == null || order.longitude == null) {
      return 'Customer drop location is missing. Contact support.';
    }
    final allowed = await _ensureLocation();
    if (!allowed) {
      return 'Allow location access to confirm you reached the customer.';
    }
    final pos = await _readPosition();
    if (pos != null) {
      position = pos;
    }
    if (!isNearCustomer(order)) {
      final km = distanceToCustomerKm(order);
      final remaining = DistanceUtil.labelKm(km) ?? 'away from the drop';
      return 'Reach the customer location first. You are still $remaining.';
    }
    return null;
  }

  /// Marks arrival at customer only when GPS confirms the agent is nearby.
  Future<String?> markReachedCustomer() async {
    final order = active;
    if (order == null) return 'No active delivery.';
    final err = await ensureNearCustomer(order);
    if (err != null) {
      error = err;
      notifyListeners();
      return err;
    }
    reachedCustomer = true;
    error = null;
    notifyListeners();
    return null;
  }

  void _resetFlowStep() {
    reachedStore = false;
    reachedCustomer = false;
    checkedItemIndices.clear();
  }

  Future<void> _loadAssignedStore() async {
    final wid = profile?.warehouseId;
    if (wid != null && wid.isNotEmpty) {
      assignedStore = await _repo.fetchWarehouseById(wid);
    }
    assignedStore ??= await _repo.fetchStore();
  }

  void failBoot(Object failure) {
    error = explainError(failure);
    booting = false;
    notifyListeners();
  }

  /// Rebuild listeners without changing session data (e.g. password recovery UI).
  void refreshUi() => notifyListeners();

  Future<void> _ensureFreshSession() async {
    final current = _db.auth.currentSession;
    if (current == null || !current.isExpired) return;
    try {
      await _db.auth.refreshSession();
    } catch (_) {
      // restore() will surface the profile/network error if refresh failed.
    }
  }

  Future<void> _loadSignedInPartner() async {
    final user = _db.auth.currentUser;
    userId = user?.id;
    if (userId == null) {
      profile = null;
      return;
    }
    // Password-recovery deep link creates a temporary session — do not
    // enter the normal online / home flow until a new password is saved.
    if (PasswordRecoveryGate.isActive) {
      return;
    }
    profile = await _repo.fetchProfile(userId!);
    if (profile == null) {
      error =
          'Could not load your partner account. Check internet and tap Retry, or log out and sign in again.';
      return;
    }
    error = null;
    await _loadAssignedStore();
    if (profile!.isApproved) {
      unawaited(PushService.instance.syncToken(userId!));
    }
    if (profile!.isApproved && profile!.isOnline) {
      await setOnline(true);
    } else if (profile!.isApproved) {
      await _refreshActive();
    }
  }

  Future<void> restore() async {
    try {
      await _ensureFreshSession();
      await _loadSignedInPartner();
    } catch (failure) {
      error = explainError(failure);
    } finally {
      booting = false;
      notifyListeners();
    }
  }

  /// Clears the temporary recovery session and returns the app to Sign In.
  Future<void> endPasswordRecovery() async {
    PasswordRecoveryGate.markHandled();
    try {
      await _db.auth.signOut();
    } catch (_) {}
    profile = null;
    userId = null;
    available = [];
    active = null;
    history = [];
    incoming = null;
    error = null;
    notifyListeners();
  }

  Future<void> reloadProfile() async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _ensureFreshSession();
      await _loadSignedInPartner();
    } catch (failure) {
      error = explainError(failure);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// 2-step partner registration:
  /// Step 1: Details (name, email, phone, store, vehicle, password)
  /// Step 2: KYC Documents (DL, RC, Aadhaar, PAN) -> submitted to store for verification.
  Future<void> registerPartner(DriverRegistrationDraft draft) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final authEmail = draft.email.trim();
      final phone = draft.phone.replaceAll(RegExp(r'[^0-9]'), '');
      if (authEmail.isEmpty || !authEmail.contains('@')) {
        throw Exception('Enter a valid email.');
      }
      if (phone.isNotEmpty && phone.length < 10) {
        throw Exception('Enter a valid 10-digit mobile number.');
      }
      if (draft.password.length < 6) {
        throw Exception('Password must be at least 6 characters.');
      }

      final response = await _db.auth.signUp(
        email: authEmail,
        password: draft.password,
        data: {
          'role': 'driver',
          'full_name': draft.fullName.trim(),
          'phone': phone,
        },
      );
      final user = response.user;
      if (user == null) throw Exception('Could not create the account.');
      if (response.session == null) {
        throw Exception(
          'Account created. Confirm the email if required, then log in.',
        );
      }
      userId = user.id;

      profile = await _repo.upsertProfile(
        id: user.id,
        fullName: draft.fullName.trim(),
        phone: phone,
        email: authEmail,
        vehicleNumber: draft.vehicleNumber.trim().toUpperCase(),
        licenceNumber: draft.licenceNumber.trim().toUpperCase(),
        panNumber: draft.panNumber.trim().toUpperCase(),
        address: draft.address.trim(),
        warehouseId: draft.warehouseId,
        phoneVerified: true,
        verificationStatus: 'pending_review',
      );

      // Upload all attached KYC documents to Supabase Storage + driver_documents.
      for (final entry in draft.documentPaths.entries) {
        final localPath = entry.value.trim();
        if (localPath.isEmpty) continue;
        await _repo.uploadDocument(
          driverId: user.id,
          docType: entry.key,
          localPath: localPath,
        );
      }

      await _loadAssignedStore();
      unawaited(PushService.instance.syncToken(user.id));
    } catch (failure) {
      error = explainError(failure);
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<List<StoreOption>> fetchActiveStores() => _repo.fetchActiveStores();

  Future<void> sendPhoneOtp(String phone, {String purpose = 'login'}) =>
      _repo.requestPhoneOtp(phone, purpose: purpose);

  Future<String> verifyRegisterPhoneOtp({
    required String phone,
    required String code,
  }) => _repo.verifyRegisterPhoneOtp(phone: phone, code: code);

  /// Mobile OTP login (replaces email/password).
  Future<void> loginWithPhoneOtp({
    required String phone,
    required String code,
  }) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final id = await _repo.loginWithPhoneOtp(phone: phone, code: code);
      userId = id;
      try {
        profile = await _repo.fetchProfile(id);
      } catch (failure) {
        error = explainError(failure);
        return;
      }
      if (profile == null) {
        await _db.auth.signOut();
        userId = null;
        throw Exception(
          'Could not load this partner account. Please try again.',
        );
      }
      await _loadAssignedStore();
      unawaited(PushService.instance.syncToken(id));
      if (profile!.isOnline) {
        await setOnline(true);
      } else {
        await _refreshActive();
      }
    } catch (failure) {
      error = explainError(failure);
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  @Deprecated('Use loginWithPhoneOtp')
  Future<void> login({required String email, required String password}) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final response = await _db.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final id = response.user?.id;
      if (id == null) throw Exception('Could not sign in.');
      userId = id;
      try {
        profile = await _repo.fetchProfile(id);
      } catch (failure) {
        error = explainError(failure);
        return;
      }
      if (profile == null) {
        await _db.auth.signOut();
        userId = null;
        throw Exception(
          'This email is not a delivery partner. Register a partner account.',
        );
      }
      await _loadAssignedStore();
      unawaited(PushService.instance.syncToken(id));
      if (profile!.isOnline) {
        await setOnline(true);
      } else {
        await _refreshActive();
      }
    } catch (failure) {
      error = explainError(failure);
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    final current = profile;
    _listening = false;
    active = null;
    await LiveLocationPublisher.stop();
    await _stopLive();
    if (current != null) {
      try {
        if (current.isOnline) {
          await _repo.setPresence(id: current.id, online: false);
        }
        await PushService.instance.clearToken(current.id);
      } catch (_) {}
    }
    await _db.auth.signOut();
    profile = null;
    userId = null;
    available = [];
    active = null;
    history = [];
    incoming = null;
    incomingStore = null;
    store = null;
    assignedStore = null;
    _resetFlowStep();
    _queue.clear();
    error = null;
    unawaited(OfferAlertService.instance.stopForegroundRing());
    unawaited(OfferAlertService.instance.cancelOfferNotification());
    notifyListeners();
  }

  Future<void> setOnline(bool online) async {
    final current = profile;
    if (current == null || busy) return;
    error = null;
    if (!online && hasActiveDelivery) {
      error = 'Finish your current delivery before going offline.';
      notifyListeners();
      return;
    }
    if (online) {
      if (!current.canGoOnline) {
        if (current.isPendingReview) {
          error = 'Admin approval pending. You can go online after approval.';
        } else if (current.isRejected) {
          error =
              'Registration rejected${current.rejectionReason == null || current.rejectionReason!.isEmpty ? '' : ': ${current.rejectionReason}'}. Update details and resubmit.';
        } else {
          error =
              'Complete registration and get admin approval before going online.';
        }
        notifyListeners();
        return;
      }
      final allowed = await _ensureLocation();
      if (!allowed) {
        try {
          profile = await _repo.setPresence(id: current.id, online: false);
        } catch (_) {}
        error =
            'Allow location to go online. Order alerts are sent only while you are online.';
        notifyListeners();
        return;
      }
    }

    busy = true;
    notifyListeners();
    try {
      Position? pos;
      if (online) pos = await _readPosition();
      profile = await _repo.setPresence(
        id: current.id,
        online: online,
        latitude: pos?.latitude,
        longitude: pos?.longitude,
      );
      position = pos ?? position;
      if (online) {
        unawaited(PushService.instance.syncToken(current.id));
        await _listen();
        _trackLocation();
        await _refreshBoard();
        await _syncLiveTracking();
      } else {
        _listening = false;
        await _stopLive();
        available = [];
        incoming = null;
        _queue.clear();
        await _refreshActive();
        await _syncLiveTracking();
      }
    } catch (failure) {
      error = explainError(failure);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (profile == null) return;
    if (assignedStore == null) {
      await _loadAssignedStore();
    }
    if (isOnline) {
      final pos = await _readPosition();
      if (pos != null) position = pos;
      await _refreshBoard();
    } else {
      await _refreshActive();
    }
    notifyListeners();
  }

  Future<String?> accept(DeliveryOrder order) async {
    final current = profile;
    if (current == null) return 'Sign in again.';
    if (active != null && active!.id != order.id) {
      return 'Finish the current delivery before accepting another one.';
    }
    acting = true;
    notifyListeners();
    try {
      final result = await _repo.acceptOffer(order.id);
      if (result.ok) {
        active = result.order;
        store = result.store ?? assignedStore ?? DeliveryStore.fallback;
        _resetFlowStep();
      } else if (result.error != null &&
          result.error!.toLowerCase().contains('already taken')) {
        available = available.where((item) => item.id != order.id).toList();
        return 'Another partner already took this order.';
      } else {
        // RPC missing / failed — fall back to direct claim.
        final claimed = await _repo.claim(order.id, current.id);
        if (claimed == null) {
          available = available.where((item) => item.id != order.id).toList();
          return result.error ?? 'Another partner already took this order.';
        }
        active = claimed;
        store = assignedStore ?? await _repo.fetchStore();
        _resetFlowStep();
      }
      available = available.where((item) => item.id != order.id).toList();
      _queue.removeWhere((item) => item.id == order.id);
      if (incoming?.id == order.id) {
        incoming = null;
        incomingStore = null;
      }
      await OfferAlertService.instance.stopForegroundRing();
      await OfferAlertService.instance.cancelOfferNotification();
      // SMS pickup OTP to this partner (store will ask for it at handover).
      if (active != null) {
        final otp = await _repo.sendPickupOtp(active!.id);
        if (otp != null && otp.isNotEmpty) {
          active = active!.copyWith(pickupOtp: otp);
        }
      }
      await _syncLiveTracking();
      return null;
    } catch (failure) {
      return explainError(failure);
    } finally {
      acting = false;
      notifyListeners();
    }
  }

  /// Cancel / ignore this offer for the current partner (never show again).
  Future<void> dismissIncoming({String? orderId}) async {
    final id = orderId ?? incoming?.id;
    if (id != null) {
      _rejectedIds.add(id);
      _notified.remove(id);
      available = available.where((order) => order.id != id).toList();
      _queue.removeWhere((order) => order.id == id);
      if (incoming?.id == id) {
        incoming = null;
        incomingStore = null;
      }
      await OfferAlertService.instance.stopForegroundRing();
      await OfferAlertService.instance.cancelOfferNotification();
      try {
        await _repo.rejectOffer(id);
      } catch (_) {}
    } else {
      incoming = null;
      incomingStore = null;
      await OfferAlertService.instance.stopForegroundRing();
      await OfferAlertService.instance.cancelOfferNotification();
    }
    if (incoming == null && _queue.isNotEmpty) {
      final next = _queue.removeAt(0);
      if (!_rejectedIds.contains(next.id) && next.isFreshOffer) {
        incoming = next;
        unawaited(_prepareIncoming(incoming!));
      }
    }
    notifyListeners();
  }

  double? distanceToStoreKm([DeliveryOrder? order]) {
    final s = incomingStore ?? store;
    return DistanceUtil.kmBetween(
      lat1: position?.latitude,
      lng1: position?.longitude,
      lat2: s?.latitude,
      lng2: s?.longitude,
    );
  }

  double? distanceToCustomerKm(DeliveryOrder order) {
    return DistanceUtil.kmBetween(
      lat1: position?.latitude,
      lng1: position?.longitude,
      lat2: order.latitude,
      lng2: order.longitude,
    );
  }

  double? tripDistanceKm(DeliveryOrder order) {
    final toStore = distanceToStoreKm(order);
    final store = incomingStore ?? this.store;
    final storeToCustomer = DistanceUtil.kmBetween(
      lat1: store?.latitude,
      lng1: store?.longitude,
      lat2: order.latitude,
      lng2: order.longitude,
    );
    if (toStore == null && storeToCustomer == null) {
      return distanceToCustomerKm(order);
    }
    return (toStore ?? 0) + (storeToCustomer ?? 0);
  }

  /// Handles Accept / Reject / Open from lock-screen notification actions.
  Future<void> handleNotificationAction(OfferNotifEvent event) async {
    if (event.action == OfferNotifAction.reject) {
      await dismissIncoming(orderId: event.orderId);
      return;
    }

    // Store-assigned trips use payload `assigned:` → open (no Accept/Reject).
    final assigned = await _repo.fetchOrder(event.orderId);
    if (assigned != null &&
        profile != null &&
        assigned.driverId == profile!.id &&
        !assigned.isFreshOffer) {
      await handleStoreAssignedPush(event.orderId);
      return;
    }

    await handlePushOffer(event.orderId, forceShow: true);
    if (event.action == OfferNotifAction.accept) {
      final order = incoming?.id == event.orderId
          ? incoming!
          : await _repo.fetchOrder(event.orderId);
      if (order == null || _rejectedIds.contains(event.orderId)) return;
      final failure = await accept(order);
      if (failure == null) {
        pendingOpenActiveDelivery = true;
        notifyListeners();
      }
    }
  }

  /// Store manually assigned this rider — refresh active trip (no offer UI).
  Future<void> handleStoreAssignedPush(String orderId) async {
    if (profile == null) return;

    final order = await _repo.fetchOrder(orderId);
    if (order == null || order.driverId != profile!.id) {
      await _refreshActive();
      notifyListeners();
      return;
    }

    // Drop any pending offer overlay for this order.
    if (incoming?.id == orderId) {
      incoming = null;
      _queue.removeWhere((o) => o.id == orderId);
    }
    available = available.where((o) => o.id != orderId).toList();
    _notified.add(orderId);

    active = order;
    store ??= assignedStore ?? await _repo.fetchStore();
    try {
      await OfferAlertService.instance.stopForegroundRing();
      await OfferAlertService.instance.cancelOfferNotification();
      await OfferAlertService.instance.showAssignedOrder(
        order: order,
        store: store ?? assignedStore ?? DeliveryStore.fallback,
      );
    } catch (_) {}

    pendingOpenActiveDelivery = true;
    notifyListeners();
  }

  /// Consumed by Shell after accept so we open the in-app delivery screen once.
  DeliveryOrder? takePendingActiveDelivery() {
    if (!pendingOpenActiveDelivery || active == null) return null;
    pendingOpenActiveDelivery = false;
    return active;
  }

  Future<String?> advance(DeliveryOrder order) async {
    final current = profile;
    if (current == null) return 'Sign in again.';
    // Pickup is confirmed by the store entering the partner OTP — agents
    // no longer tap "picked up". Delivery requires the customer PIN.
    if (order.status == 'preparing') {
      return 'Tell your pickup OTP to the store manager. '
          'Pickup is confirmed automatically after they verify it.';
    }
    if (order.status == 'out_for_delivery') {
      return 'Enter the 4-digit code from the customer to complete delivery.';
    }
    return 'Nothing to update for this order.';
  }

  /// Completes delivery after customer tells their 4-digit app PIN.
  Future<String?> confirmDeliveryWithPin({
    required DeliveryOrder order,
    required String pin,
  }) async {
    if (profile == null) return 'Sign in again.';
    if (order.status != 'out_for_delivery') {
      return 'Order is not out for delivery yet.';
    }
    acting = true;
    notifyListeners();
    try {
      await _repo.confirmDeliveryPin(orderId: order.id, pin: pin.trim());
      active = null;
      _resetFlowStep();
      history = [
        order.copyWith(status: 'delivered', updatedAt: DateTime.now()),
        ...history,
      ];
      await _syncLiveTracking();
      return null;
    } catch (failure) {
      return explainError(failure);
    } finally {
      acting = false;
      notifyListeners();
    }
  }

  Future<void> refreshPickupOtp() async {
    final order = active;
    if (order == null) return;
    final otp = await _repo.sendPickupOtp(order.id);
    if (otp != null && otp.isNotEmpty) {
      active = order.copyWith(pickupOtp: otp);
      notifyListeners();
    }
  }

  Future<String?> release(DeliveryOrder order) async {
    final current = profile;
    if (current == null) return 'Sign in again.';
    acting = true;
    notifyListeners();
    try {
      await _repo.release(order.id, current.id);
      active = null;
      _resetFlowStep();
      await _syncLiveTracking();
      if (isOnline && isInStoreZone) {
        final returned = order.copyWith(status: 'placed', clearDriver: true);
        available = [
          returned,
          ...available.where((item) => item.id != order.id),
        ];
      }
      return null;
    } catch (failure) {
      return explainError(failure);
    } finally {
      acting = false;
      notifyListeners();
    }
  }

  Future<DeliveryOrder?> reloadOrder(String id) => _repo.fetchOrder(id);

  /// Opens Accept/Cancel for a push / notification tap.
  /// [forceShow] is true when the user tapped the system notification.
  Future<void> handlePushOffer(String orderId, {bool forceShow = false}) async {
    if (profile == null) return;
    if (!isOnline && !forceShow) return;

    if (_rejectedIds.contains(orderId)) {
      if (incoming?.id == orderId) {
        incoming = null;
        notifyListeners();
      }
      return;
    }
    final order = await _repo.fetchOrder(orderId);
    if (order == null || !order.isFreshOffer) {
      // Already taken or too old — drop any stale overlay for this order.
      if (incoming?.id == orderId) {
        incoming = null;
        notifyListeners();
      }
      return;
    }

    // Realtime may already have queued it; avoid duplicates.
    if (_notified.contains(orderId) && !forceShow && incoming?.id == orderId) {
      return;
    }

    await _onNewOrder(order);
    if (forceShow && incoming?.id != orderId) {
      // Promote this offer to the front when opened from a notification tap.
      _queue.removeWhere((o) => o.id == orderId);
      if (incoming != null && incoming!.id != orderId) {
        _queue.insert(0, incoming!);
      }
      incoming = order;
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && isOnline) {
      if (incoming != null) {
        unawaited(OfferAlertService.instance.startForegroundRing());
      }
      unawaited(_refreshBoard().then((_) => notifyListeners()));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stopLive());
    super.dispose();
  }

  Future<void> _refreshBoard({bool alertNew = false}) async {
    final id = profile?.id;
    if (id == null) return;
    if (assignedStore == null) {
      await _loadAssignedStore();
    }
    final previousIds = available.map((o) => o.id).toSet();
    final placed = await _repo.fetchPlaced(warehouseId: profile?.warehouseId);
    final rejected = await _repo.fetchRejectedOrderIds(id);
    _rejectedIds.addAll(rejected);
    final activeRows = await _repo.fetchActive(id);
    final past = await _repo.fetchHistory(id);
    available = isInStoreZone
        ? [
            for (final order in placed)
              if (order.isFreshOffer && !_rejectedIds.contains(order.id)) order,
          ]
        : [];
    final previousActive = active;
    final previousOtp = previousActive?.pickupOtp;
    active = activeRows.isEmpty ? null : activeRows.first;
    // Keep in-memory pickup OTP if the refresh row has not loaded it yet.
    if (active != null &&
        previousActive?.id == active!.id &&
        (active!.pickupOtp == null || active!.pickupOtp!.isEmpty) &&
        previousOtp != null &&
        previousOtp.isNotEmpty) {
      active = active!.copyWith(pickupOtp: previousOtp);
    }
    // Store verified pickup OTP → auto out_for_delivery: start live tracking.
    if (active != null &&
        active!.status == 'out_for_delivery' &&
        previousActive?.id == active!.id &&
        previousActive?.status == 'preparing') {
      reachedCustomer = false;
      unawaited(_publishLocationNow());
      _trackLocation();
    }
    history = past;
    if (active != null) {
      store ??= assignedStore ?? await _repo.fetchStore();
    }
    await _syncLiveTracking();
    _dropStaleIncoming();
    if (alertNew && _listening && active == null && isInStoreZone) {
      for (final order in available) {
        if (!previousIds.contains(order.id)) {
          await _onNewOrder(order);
        }
      }
    }
  }

  Future<void> _refreshActive() async {
    final id = profile?.id;
    if (id == null) return;
    if (assignedStore == null) {
      await _loadAssignedStore();
    }
    final activeRows = await _repo.fetchActive(id);
    final past = await _repo.fetchHistory(id);
    active = activeRows.isEmpty ? null : activeRows.first;
    history = past;
    if (active != null) {
      store ??= assignedStore ?? await _repo.fetchStore();
    }
    await _syncLiveTracking();
  }

  void _dropStaleIncoming() {
    final previousId = incoming?.id;
    final openIds = available.map((order) => order.id).toSet();
    _queue.removeWhere((order) => !openIds.contains(order.id));
    if (incoming != null && !openIds.contains(incoming!.id)) {
      incoming = null;
    }
    if (incoming == null && _queue.isNotEmpty) {
      incoming = _queue.removeAt(0);
    }
    if (previousId != null && incoming == null) {
      unawaited(OfferAlertService.instance.stopForegroundRing());
      unawaited(OfferAlertService.instance.cancelOfferNotification());
    }
  }

  Future<void> _listen() async {
    await _stopChannel();
    final id = profile?.id;
    if (id == null) return;
    _listening = true;
    final channel = _db.channel('partner-orders-$id');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'orders',
          callback: (payload) {
            if (payload.newRecord.isEmpty) return;
            final order = DeliveryOrder.fromMap(payload.newRecord);
            if (order.isFreshOffer) {
              unawaited(_onNewOrder(order));
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'orders',
          callback: (payload) {
            if (!_listening) return;
            if (payload.newRecord.isNotEmpty) {
              final updated = DeliveryOrder.fromMap(payload.newRecord);
              if (updated.isFreshOffer) {
                unawaited(_onNewOrder(updated));
              }
            }
            unawaited(
              _refreshBoard(alertNew: true).then((_) => notifyListeners()),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'driver_order_alerts',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'driver_id',
            value: id,
          ),
          callback: (payload) {
            if (payload.newRecord.isEmpty) return;
            final status = payload.newRecord['status']
                ?.toString()
                .toLowerCase();
            if (status != null && status.isNotEmpty && status != 'pending') {
              return;
            }
            final orderId = payload.newRecord['order_id']?.toString();
            if (orderId == null || orderId.isEmpty) return;
            unawaited(_onAlert(orderId));
          },
        )
        .subscribe();
    _channel = channel;
  }

  Future<void> _onAlert(String orderId) async {
    if (!_listening) return;
    final order = await _repo.fetchOrder(orderId);
    if (order == null) return;
    await _onNewOrder(order);
  }

  Future<void> _onNewOrder(DeliveryOrder order) async {
    if (!_listening || !order.isFreshOffer) return;
    // Only alert/offer orders when the driver is inside their selected store zone.
    if (!isInStoreZone) return;
    final myStoreId = profile?.warehouseId;
    if (myStoreId != null &&
        myStoreId.isNotEmpty &&
        order.warehouseId != null &&
        order.warehouseId!.isNotEmpty &&
        order.warehouseId != myStoreId) {
      return;
    }
    if (_rejectedIds.contains(order.id)) return;
    if (!_notified.add(order.id)) return;
    if (!available.any((item) => item.id == order.id)) {
      available = [order, ...available];
    }
    _queue.add(order);
    if (incoming == null) {
      incoming = _queue.removeAt(0);
      await _prepareIncoming(incoming!);
    }
    notifyListeners();
  }

  Future<void> _prepareIncoming(DeliveryOrder order) async {
    try {
      incomingStore = assignedStore ?? await _repo.fetchStore();
    } catch (_) {
      incomingStore = DeliveryStore.fallback;
    }
    final toStore = DistanceUtil.labelKm(distanceToStoreKm(order));
    final toCustomer = DistanceUtil.labelKm(distanceToCustomerKm(order));
    final trip = DistanceUtil.labelKm(tripDistanceKm(order));

    // Foreground (unlocked / home): big in-app overlay + ringtone.
    // Background / lock screen: loud system notification with Accept / Reject.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final inForeground =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;

    if (inForeground) {
      await OfferAlertService.instance.startForegroundRing();
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
      return;
    }

    await OfferAlertService.instance.showLockScreenOffer(
      order: order,
      store: incomingStore ?? DeliveryStore.fallback,
      distanceToStoreKm: toStore,
      distanceToCustomerKm: toCustomer,
      tripDistanceKm: trip,
    );
    await OfferAlertService.instance.startBackgroundRing();
  }

  bool get _hasActiveTrip {
    final status = active?.status;
    return status == 'preparing' || status == 'out_for_delivery';
  }

  /// Start or stop customer live tracking for the current trip.
  Future<void> _syncLiveTracking() async {
    final id = profile?.id;
    if (id == null || !_hasActiveTrip) {
      _backgroundTracking = false;
      await LiveLocationPublisher.stop();
      if (isOnline && _positionSub == null) _trackLocation();
      return;
    }
    await _ensureDeliveryLocationPermission();
    if (await LocationDisclosure.hasConsent()) {
      await LiveLocationPublisher.start(id);
    } else {
      await LiveLocationPublisher.stop();
    }
    if (!_backgroundTracking || _positionSub == null) {
      _backgroundTracking = true;
      _trackLocation();
    }
    unawaited(_publishLocationNow());
  }

  Future<void> _ensureDeliveryLocationPermission() async {
    final allowed = await _ensureLocation();
    if (!allowed) return;
    if (!await LocationDisclosure.hasConsent()) return;
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.whileInUse) {
      if (!await LocationDisclosure.ensureAccepted()) return;
      await Geolocator.requestPermission();
    }
  }

  LocationSettings _locationSettings() {
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 8,
        activityType: ActivityType.automotiveNavigation,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: _hasActiveTrip,
        showBackgroundLocationIndicator: _hasActiveTrip,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      // Smaller steps → smoother Blinkit-style movement on customer map.
      distanceFilter: 8,
    );
  }

  void _trackLocation() {
    _positionSub?.cancel();
    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: _locationSettings(),
        ).listen((pos) async {
          final wasInZone = isInStoreZone;
          position = pos;
          final nowInZone = isInStoreZone;
          final id = profile?.id;
          // Auto-detect arrival at customer drop location.
          if (active != null &&
              active!.status == 'out_for_delivery' &&
              !reachedCustomer &&
              isNearCustomer(active!)) {
            reachedCustomer = true;
          }
          // Keep publishing while online OR while a delivery is in progress.
          final delivering =
              active != null &&
              (active!.status == 'preparing' ||
                  active!.status == 'out_for_delivery');
          if (id == null || (!isOnline && !delivering)) {
            notifyListeners();
            return;
          }
          try {
            await _repo.updateLocation(
              id: id,
              latitude: pos.latitude,
              longitude: pos.longitude,
            );
          } catch (_) {}
          // Entering store zone while online -> immediately pull store orders!
          if (!wasInZone && nowInZone && isOnline && active == null) {
            unawaited(
              _refreshBoard(alertNew: true).then((_) => notifyListeners()),
            );
          } else if (wasInZone && !nowInZone && active == null) {
            available = [];
            incoming = null;
          }
          notifyListeners();
        });
  }

  /// Push current GPS immediately (call when starting delivery).
  Future<void> _publishLocationNow() async {
    final id = profile?.id;
    if (id == null) return;
    try {
      final pos =
          position ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
            ),
          );
      position = pos;
      await _repo.updateLocation(
        id: id,
        latitude: pos.latitude,
        longitude: pos.longitude,
      );
    } catch (_) {}
  }

  Future<bool> _ensureLocation() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (!await LocationDisclosure.ensureAccepted()) return false;
    }
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  Future<Position?> _readPosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (_) {
      return Geolocator.getLastKnownPosition();
    }
  }

  Future<void> _stopLive() async {
    await _stopChannel();
    await _positionSub?.cancel();
    _positionSub = null;
    if (!_hasActiveTrip) {
      _backgroundTracking = false;
      await LiveLocationPublisher.stop();
    }
  }

  Future<void> _stopChannel() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      await _db.removeChannel(channel);
    }
  }
}
