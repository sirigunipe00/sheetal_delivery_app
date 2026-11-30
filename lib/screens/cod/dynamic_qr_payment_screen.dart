import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/cod_payment.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/screens/cod/cash_collection_screen.dart';
import 'package:sheetal_driver_app/screens/cod/payment_result_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/state/driver_session.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:sheetal_driver_app/widgets/gradient_app_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DynamicQrPaymentScreen extends StatefulWidget {
  const DynamicQrPaymentScreen({super.key, required this.order});

  final DeliveryOrder order;

  @override
  State<DynamicQrPaymentScreen> createState() => _DynamicQrPaymentScreenState();
}

class _DynamicQrPaymentScreenState extends State<DynamicQrPaymentScreen> {
  CodQrSession? _qr;
  bool _loading = true;
  bool _verifying = false;
  bool _featureUnavailable = false;
  bool _handledSuccess = false;
  String? _error;

  RealtimeChannel? _channel;
  Timer? _countdownTimer;
  Timer? _reconcileTimer;
  Duration _remaining = Duration.zero;
  DriverSession? _session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _session = DriverScope.of(context);
      _initQr();
      _subscribeRealtime();
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _reconcileTimer?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(Supabase.instance.client.removeChannel(ch));
    }
    super.dispose();
  }

  Future<void> _initQr({bool forceRegenerate = false}) async {
    final session = _session ?? DriverScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
      _featureUnavailable = false;
    });

    final result = await session.createOrReuseCodQr(
      widget.order.id,
      forceRegenerate: forceRegenerate,
    );
    if (!mounted) return;

    if (result.alreadyPaid) {
      await _onPaymentConfirmed();
      return;
    }

    if (result.qr == null) {
      setState(() {
        _loading = false;
        _featureUnavailable = result.featureUnavailable;
        _error = result.error ?? 'Could not generate UPI QR';
      });
      return;
    }

    setState(() {
      _qr = result.qr;
      _loading = false;
      _remaining = result.qr!.remainingTime;
    });

    _startTimers();
  }

  void _startTimers() {
    _countdownTimer?.cancel();
    _reconcileTimer?.cancel();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final qr = _qr;
      if (!mounted || qr == null) return;
      final rem = qr.remainingTime;
      setState(() => _remaining = rem);
      if (rem == Duration.zero && !_handledSuccess) {
        _countdownTimer?.cancel();
        unawaited(_verifyNow(silent: true));
      }
    });

    // Polite delayed-webhook safety poll every 8 seconds while waiting
    _reconcileTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || _handledSuccess || _verifying) return;
      unawaited(_verifyNow(silent: true));
    });
  }

  void _subscribeRealtime() {
    final client = Supabase.instance.client;
    final ch = client.channel('cod-qr-${widget.order.id}');
    ch
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'cod_payment_qrs',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'order_id',
            value: widget.order.id,
          ),
          callback: (payload) {
            final rec = payload.newRecord;
            if (rec.isEmpty || !mounted) return;
            final updated = CodQrSession.fromMap(Map<String, dynamic>.from(rec));
            if (updated.isPaid) {
              unawaited(_onPaymentConfirmed(paymentId: updated.razorpayPaymentId));
              return;
            }
            setState(() {
              _qr = updated;
              _remaining = updated.remainingTime;
            });
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: widget.order.id,
          ),
          callback: (payload) {
            final status = payload.newRecord['payment_status']?.toString().toLowerCase();
            if (status == 'paid' && mounted) {
              unawaited(
                _onPaymentConfirmed(
                  paymentId: payload.newRecord['razorpay_payment_id']?.toString(),
                ),
              );
            }
          },
        )
        .subscribe();
    _channel = ch;
  }

  Future<void> _verifyNow({bool silent = false}) async {
    if (_verifying || _handledSuccess) return;
    final session = _session ?? DriverScope.of(context);
    if (!silent) {
      setState(() => _verifying = true);
    } else {
      _verifying = true;
    }

    try {
      final res = await session.verifyCodQrPayment(
        widget.order.id,
        razorpayQrId: _qr?.razorpayQrId,
      );
      if (!mounted) return;

      if (res.paid) {
        await _onPaymentConfirmed(
          paymentId: res.collection?.razorpayPaymentId ?? res.qr?.razorpayPaymentId,
          collection: res.collection,
        );
        return;
      }

      if (res.qr != null) {
        setState(() {
          _qr = res.qr;
          _remaining = res.qr!.remainingTime;
        });
      }

      if (!silent) {
        if (res.qrStatus == 'expired' || res.qrStatus == 'closed') {
          _openFailureScreen(
            res.qrStatus == 'expired'
                ? 'This QR code expired before payment completed.'
                : 'This QR code was closed before payment completed.',
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                res.qr?.failureReason?.isNotEmpty == true
                    ? 'Last attempt failed: ${res.qr!.failureReason}. Waiting for new payment.'
                    : 'Payment not received yet. Ask customer to complete UPI payment.',
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _verifying = false);
      } else {
        _verifying = false;
      }
    }
  }

  Future<void> _onPaymentConfirmed({
    String? paymentId,
    CodCollectionRecord? collection,
  }) async {
    if (_handledSuccess || !mounted) return;
    _handledSuccess = true;
    _countdownTimer?.cancel();
    _reconcileTimer?.cancel();

    final session = _session ?? DriverScope.of(context);
    final refreshed = await session.refreshActiveOrderState(widget.order.id);
    final col = collection ?? await session.fetchOrderCollection(widget.order.id);
    if (!mounted) return;

    final finalOrder = refreshed ??
        widget.order.copyWith(
          paymentStatus: 'paid',
          codPaymentMethod: col?.collectionMethod ?? 'upi_qr',
          razorpayPaymentId: paymentId ?? col?.razorpayPaymentId,
        );

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => PaymentResultScreen(
          order: finalOrder,
          isSuccess: true,
          collectionMethod: col?.collectionMethod ?? 'upi_qr',
          amountPaise: col?.amountPaise ?? (_qr?.amountPaise ?? finalOrder.total * 100),
          paymentId: paymentId ?? col?.razorpayPaymentId ?? finalOrder.razorpayPaymentId,
        ),
      ),
    );
  }

  void _openFailureScreen(String reason) {
    if (_handledSuccess || !mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => PaymentResultScreen(
          order: widget.order,
          isSuccess: false,
          collectionMethod: 'upi_qr',
          amountPaise: _qr?.amountPaise ?? widget.order.total * 100,
          failureReason: reason,
        ),
      ),
    );
  }

  String _formatCountdown(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final qr = _qr;
    final expired = qr != null && (_remaining == Duration.zero || qr.status == 'expired' || qr.status == 'closed');

    return Scaffold(
      appBar: GradientAppBar(
        title: Text('UPI QR · #${widget.order.orderNumber}'),
      ),
      body: _loading
          ? const Center(
              child: DeliveryLoader(
                label: 'Generating secure Razorpay UPI QR...',
              ),
            )
          : _error != null
              ? _ErrorView(
                  title: _featureUnavailable
                      ? 'UPI QR Not Enabled on Merchant Account'
                      : 'Could Not Load QR Code',
                  message: _error!,
                  onRetry: () => _initQr(forceRegenerate: true),
                  onSwitchToCash: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => CashCollectionScreen(order: widget.order),
                      ),
                    );
                  },
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'Scan & Pay Exact Amount',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            paiseToRupees(qr!.amountPaise),
                            style: const TextStyle(
                              fontSize: 38,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (expired)
                            Container(
                              width: 240,
                              height: 240,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF1F0),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                              ),
                              padding: const EdgeInsets.all(20),
                              child: const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.timer_off_rounded, size: 48, color: AppColors.danger),
                                  SizedBox(height: 10),
                                  Text(
                                    'QR Expired',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.danger,
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Generate a new QR code or collect physical cash.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                  ),
                                ],
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppColors.line, width: 2),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(
                                  qr.imageUrl,
                                  width: 240,
                                  height: 240,
                                  fit: BoxFit.contain,
                                  loadingBuilder: (_, child, progress) {
                                    if (progress == null) return child;
                                    return const SizedBox(
                                      width: 240,
                                      height: 240,
                                      child: Center(
                                        child: DeliveryLoader(),
                                      ),
                                    );
                                  },
                                  errorBuilder: (_, _, _) => const SizedBox(
                                    width: 240,
                                    height: 240,
                                    child: Center(
                                      child: Text(
                                        'QR image failed to load.\nTap Refresh Status or Generate New QR.',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 14),
                          const Text(
                            'Google Pay · PhonePe · Paytm · BHIM · Any UPI',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.plum,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: expired
                                  ? const Color(0xFFFFF1F0)
                                  : const Color(0xFFF3F8EC),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!expired) ...[
                                  const DeliveryLoader.compact(
                                    size: 16,
                                    color: AppColors.online,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Text(
                                  expired
                                      ? 'Expired · Generate new QR'
                                      : 'Waiting for payment · ${_formatCountdown(_remaining)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: expired ? AppColors.danger : AppColors.online,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (qr.failureReason != null && qr.failureReason!.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF7ED),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Previous payment attempt failed: ${qr.failureReason}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.warning,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            'QR ID: ${qr.razorpayQrId}',
                            style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _verifying ? null : () => _verifyNow(),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        minimumSize: const Size.fromHeight(52),
                      ),
                      icon: _verifying
                          ? const DeliveryLoader.compact(size: 18)
                          : const Icon(Icons.sync_rounded),
                      label: Text(
                        _verifying ? 'Verifying with Razorpay...' : 'Check Payment Status',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (expired) ...[
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: () => _initQr(forceRegenerate: true),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.online,
                          minimumSize: const Size.fromHeight(50),
                        ),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text(
                          'Generate New QR Code',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => CashCollectionScreen(order: widget.order),
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      icon: const Icon(Icons.payments_outlined),
                      label: const Text(
                        'Customer Wants to Pay Cash Instead',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.title,
    required this.message,
    required this.onRetry,
    required this.onSwitchToCash,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSwitchToCash;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.qr_code_scanner_rounded, size: 48, color: AppColors.danger),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.plum,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: onSwitchToCash,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.online,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('Collect Cash Payment Instead'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                child: const Text('Retry QR Generation'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
