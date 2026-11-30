class CodQrSession {
  const CodQrSession({
    required this.id,
    required this.orderId,
    required this.driverId,
    required this.razorpayQrId,
    required this.imageUrl,
    required this.amountPaise,
    required this.status,
    required this.expiresAt,
    this.closeReason,
    this.razorpayPaymentId,
    this.failureReason,
  });

  final String id;
  final String orderId;
  final String driverId;
  final String razorpayQrId;
  final String imageUrl;
  final int amountPaise;
  final String status;
  final DateTime expiresAt;
  final String? closeReason;
  final String? razorpayPaymentId;
  final String? failureReason;

  bool get isActive => status == 'active' && !isExpired;
  bool get isPaid => status == 'paid';
  bool get isExpired =>
      status == 'expired' || DateTime.now().isAfter(expiresAt);

  Duration get remainingTime {
    final diff = expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  factory CodQrSession.fromMap(Map<String, dynamic> map) {
    DateTime exp;
    try {
      exp = DateTime.parse(map['expires_at'].toString()).toLocal();
    } catch (_) {
      exp = DateTime.now().add(const Duration(minutes: 15));
    }
    return CodQrSession(
      id: map['id']?.toString() ?? '',
      orderId: map['order_id']?.toString() ?? '',
      driverId: map['driver_id']?.toString() ?? '',
      razorpayQrId: map['razorpay_qr_id']?.toString() ?? '',
      imageUrl: map['image_url']?.toString() ?? '',
      amountPaise: _asInt(map['amount_paise']),
      status: map['status']?.toString() ?? 'active',
      expiresAt: exp,
      closeReason: map['close_reason']?.toString(),
      razorpayPaymentId: map['razorpay_payment_id']?.toString(),
      failureReason: map['failure_reason']?.toString(),
    );
  }
}

class CodCollectionRecord {
  const CodCollectionRecord({
    required this.id,
    required this.orderId,
    required this.driverId,
    required this.collectionMethod,
    required this.amountPaise,
    required this.status,
    required this.verificationSource,
    required this.collectedAt,
    this.razorpayQrId,
    this.razorpayPaymentId,
    this.notes,
  });

  final String id;
  final String orderId;
  final String driverId;
  final String collectionMethod; // upi_qr | cash
  final int amountPaise;
  final String status;
  final String verificationSource;
  final DateTime collectedAt;
  final String? razorpayQrId;
  final String? razorpayPaymentId;
  final String? notes;

  bool get isUpiQr => collectionMethod == 'upi_qr';
  bool get isCash => collectionMethod == 'cash';

  String get methodLabel => isUpiQr ? 'UPI QR (Direct to Merchant)' : 'Physical Cash';

  factory CodCollectionRecord.fromMap(Map<String, dynamic> map) {
    DateTime collected;
    try {
      collected = DateTime.parse(map['collected_at'].toString()).toLocal();
    } catch (_) {
      collected = DateTime.now();
    }
    return CodCollectionRecord(
      id: map['id']?.toString() ?? '',
      orderId: map['order_id']?.toString() ?? '',
      driverId: map['driver_id']?.toString() ?? '',
      collectionMethod: map['collection_method']?.toString() ?? 'cash',
      amountPaise: _asInt(map['amount_paise']),
      status: map['status']?.toString() ?? 'verified',
      verificationSource: map['verification_source']?.toString() ?? '',
      collectedAt: collected,
      razorpayQrId: map['razorpay_qr_id']?.toString(),
      razorpayPaymentId: map['razorpay_payment_id']?.toString(),
      notes: map['notes']?.toString(),
    );
  }
}

class DriverCodBalance {
  const DriverCodBalance({
    required this.driverId,
    required this.totalCashCollectedPaise,
    required this.totalUpiQrCollectedPaise,
    required this.totalSettledPaise,
    required this.pendingSettlementPaise,
    required this.cashOutstandingPaise,
  });

  static const empty = DriverCodBalance(
    driverId: '',
    totalCashCollectedPaise: 0,
    totalUpiQrCollectedPaise: 0,
    totalSettledPaise: 0,
    pendingSettlementPaise: 0,
    cashOutstandingPaise: 0,
  );

  final String driverId;
  final int totalCashCollectedPaise;
  final int totalUpiQrCollectedPaise;
  final int totalSettledPaise;
  final int pendingSettlementPaise;
  final int cashOutstandingPaise;

  int get availableToSettlePaise {
    final diff = cashOutstandingPaise - pendingSettlementPaise;
    return diff < 0 ? 0 : diff;
  }

  factory DriverCodBalance.fromMap(Map<String, dynamic> map) {
    return DriverCodBalance(
      driverId: map['driver_id']?.toString() ?? '',
      totalCashCollectedPaise: _asInt(map['total_cash_collected_paise']),
      totalUpiQrCollectedPaise: _asInt(map['total_upi_qr_collected_paise']),
      totalSettledPaise: _asInt(map['total_settled_paise']),
      pendingSettlementPaise: _asInt(map['pending_settlement_paise']),
      cashOutstandingPaise: _asInt(map['cash_outstanding_paise']),
    );
  }
}

class CashSettlementRequest {
  const CashSettlementRequest({
    required this.id,
    required this.driverId,
    required this.amountPaise,
    required this.status,
    required this.handoverMode,
    required this.createdAt,
    this.referenceNote,
    this.driverNote,
    this.adminNote,
    this.rejectionReason,
    this.reviewedAt,
  });

  final String id;
  final String driverId;
  final int amountPaise;
  final String status; // pending | approved | rejected | cancelled
  final String handoverMode; // store_cash | bank_deposit | upi_transfer
  final DateTime createdAt;
  final String? referenceNote;
  final String? driverNote;
  final String? adminNote;
  final String? rejectionReason;
  final DateTime? reviewedAt;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  String get handoverModeLabel {
    switch (handoverMode) {
      case 'bank_deposit':
        return 'Bank Deposit';
      case 'upi_transfer':
        return 'UPI Transfer to Company';
      case 'store_cash':
      default:
        return 'Store Cash Handover';
    }
  }

  String get statusLabel {
    switch (status) {
      case 'approved':
        return 'Approved & Verified';
      case 'rejected':
        return 'Rejected';
      case 'cancelled':
        return 'Cancelled';
      case 'pending':
      default:
        return 'Pending Admin Verification';
    }
  }

  factory CashSettlementRequest.fromMap(Map<String, dynamic> map) {
    DateTime created;
    try {
      created = DateTime.parse(map['created_at'].toString()).toLocal();
    } catch (_) {
      created = DateTime.now();
    }
    DateTime? reviewed;
    if (map['reviewed_at'] != null) {
      try {
        reviewed = DateTime.parse(map['reviewed_at'].toString()).toLocal();
      } catch (_) {}
    }
    return CashSettlementRequest(
      id: map['id']?.toString() ?? '',
      driverId: map['driver_id']?.toString() ?? '',
      amountPaise: _asInt(map['amount_paise']),
      status: map['status']?.toString() ?? 'pending',
      handoverMode: map['handover_mode']?.toString() ?? 'store_cash',
      createdAt: created,
      referenceNote: map['reference_note']?.toString(),
      driverNote: map['driver_note']?.toString(),
      adminNote: map['admin_note']?.toString(),
      rejectionReason: map['rejection_reason']?.toString(),
      reviewedAt: reviewed,
    );
  }
}

class FinancialLedgerEntry {
  const FinancialLedgerEntry({
    required this.id,
    required this.driverId,
    required this.entryType,
    required this.amountPaise,
    required this.cashDeltaPaise,
    required this.balanceAfterPaise,
    required this.description,
    required this.createdAt,
    this.orderId,
    this.collectionId,
    this.settlementId,
  });

  final String id;
  final String driverId;
  final String entryType;
  final int amountPaise;
  final int cashDeltaPaise;
  final int balanceAfterPaise;
  final String description;
  final DateTime createdAt;
  final String? orderId;
  final String? collectionId;
  final String? settlementId;

  String get typeLabel {
    switch (entryType) {
      case 'cod_cash_collected':
        return 'Cash Collected';
      case 'cod_upi_qr_collected':
        return 'UPI QR Collected';
      case 'cash_settlement_approved':
        return 'Settlement Verified';
      case 'cash_settlement_rejected_memo':
        return 'Settlement Rejected';
      default:
        return entryType;
    }
  }

  factory FinancialLedgerEntry.fromMap(Map<String, dynamic> map) {
    DateTime created;
    try {
      created = DateTime.parse(map['created_at'].toString()).toLocal();
    } catch (_) {
      created = DateTime.now();
    }
    return FinancialLedgerEntry(
      id: map['id']?.toString() ?? '',
      driverId: map['driver_id']?.toString() ?? '',
      entryType: map['entry_type']?.toString() ?? '',
      amountPaise: _asInt(map['amount_paise']),
      cashDeltaPaise: _asInt(map['cash_delta_paise']),
      balanceAfterPaise: _asInt(map['balance_after_paise']),
      description: map['description']?.toString() ?? '',
      createdAt: created,
      orderId: map['order_id']?.toString(),
      collectionId: map['collection_id']?.toString(),
      settlementId: map['settlement_id']?.toString(),
    );
  }
}

class CodWalletSummary {
  const CodWalletSummary({
    required this.balance,
    required this.collections,
    required this.settlements,
    required this.ledger,
  });

  static const empty = CodWalletSummary(
    balance: DriverCodBalance.empty,
    collections: [],
    settlements: [],
    ledger: [],
  );

  final DriverCodBalance balance;
  final List<CodCollectionRecord> collections;
  final List<CashSettlementRequest> settlements;
  final List<FinancialLedgerEntry> ledger;
}

class CodQrCreateResult {
  const CodQrCreateResult({
    this.qr,
    this.alreadyPaid = false,
    this.featureUnavailable = false,
    this.error,
  });

  final CodQrSession? qr;
  final bool alreadyPaid;
  final bool featureUnavailable;
  final String? error;
}

class CodQrVerifyResult {
  const CodQrVerifyResult({
    required this.paid,
    required this.qrStatus,
    this.qr,
    this.collection,
    this.error,
  });

  final bool paid;
  final String qrStatus; // paid | pending | expired | closed | none | error
  final CodQrSession? qr;
  final CodCollectionRecord? collection;
  final String? error;
}

int _asInt(dynamic value) {
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
