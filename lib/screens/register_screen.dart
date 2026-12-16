import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/core/indian_validators.dart';
import 'package:sheetal_driver_app/models/driver_profile.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  // Step 0 = 1. Details, Step 1 = 2. Documents
  int _step = 0;

  // Step 1 controllers
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _vehicleNumber = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  final _phoneOtp = TextEditingController();
  bool _phoneVerified = false;
  bool _phoneOtpSent = false;
  bool _sendingPhoneOtp = false;
  bool _verifyingPhoneOtp = false;
  int _phoneResendSeconds = 0;
  Timer? _phoneResendTimer;

  // Step 2 controllers
  final _licenceNumber = TextEditingController();
  final _panNumber = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  /// Map of doc_type (`driving_licence`, `rc`, `aadhaar`, `pan`) -> local path
  final Map<String, String> _docPaths = {};
  final Map<String, String> _docNames = {};

  // Store list
  List<StoreOption> _stores = const [];
  String? _selectedWarehouseId;
  bool _loadingStores = true;
  String? _storesError;

  String? _error;

  static const _docSlots = [
    (type: 'driving_licence', title: 'Driving Licence'),
    (type: 'rc', title: 'Vehicle RC'),
    (type: 'aadhaar', title: 'Aadhaar / ID Proof'),
    (type: 'pan', title: 'PAN Card'),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadingStores && _stores.isEmpty && _storesError == null) {
      _loadStores();
    }
  }

  Future<void> _loadStores() async {
    setState(() {
      _loadingStores = true;
      _storesError = null;
    });
    try {
      final list = await DriverScope.of(context).fetchActiveStores();
      if (!mounted) return;
      setState(() {
        _stores = list;
        _loadingStores = false;
        if (_selectedWarehouseId == null && list.length == 1) {
          _selectedWarehouseId = list.first.id;
        }
      });
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        _loadingStores = false;
        _storesError = explainError(failure);
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _vehicleNumber.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _licenceNumber.dispose();
    _panNumber.dispose();
    _phoneOtp.dispose();
    _phoneResendTimer?.cancel();
    super.dispose();
  }

  String? _digitsPhone() {
    final phone = _phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.length == 10 && RegExp(r'^[6-9]').hasMatch(phone)) {
      return phone;
    }
    return null;
  }

  void _onPhoneEdited() {
    if (_phoneVerified || _phoneOtpSent) {
      setState(() {
        _phoneVerified = false;
        _phoneOtpSent = false;
        _phoneOtp.clear();
        _phoneResendTimer?.cancel();
        _phoneResendSeconds = 0;
      });
    }
  }

  void _startPhoneResendTimer() {
    _phoneResendTimer?.cancel();
    setState(() => _phoneResendSeconds = 30);
    _phoneResendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_phoneResendSeconds <= 1) {
        t.cancel();
        setState(() => _phoneResendSeconds = 0);
      } else {
        setState(() => _phoneResendSeconds -= 1);
      }
    });
  }

  Future<void> _sendRegisterPhoneOtp() async {
    final phone = _digitsPhone();
    if (phone == null) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    setState(() {
      _sendingPhoneOtp = true;
      _error = null;
    });
    try {
      await DriverScope.of(context).sendPhoneOtp(phone, purpose: 'register');
      if (!mounted) return;
      setState(() {
        _phoneOtpSent = true;
        _phoneOtp.clear();
      });
      _startPhoneResendTimer();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('OTP sent to +91 $phone')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = explainError(e));
    } finally {
      if (mounted) setState(() => _sendingPhoneOtp = false);
    }
  }

  Future<void> _verifyRegisterPhone() async {
    final phone = _digitsPhone();
    final code = _phoneOtp.text.trim();
    if (phone == null) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (code.length != 4) {
      setState(() => _error = 'Enter the 4-digit OTP.');
      return;
    }
    setState(() {
      _verifyingPhoneOtp = true;
      _error = null;
    });
    try {
      await DriverScope.of(context).verifyRegisterPhoneOtp(
        phone: phone,
        code: code,
      );
      if (!mounted) return;
      setState(() => _phoneVerified = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mobile number verified')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = explainError(e));
    } finally {
      if (mounted) setState(() => _verifyingPhoneOtp = false);
    }
  }

  void _goNextToDocuments() {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final phone = _phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    final pass = _password.text;
    final confirm = _confirmPassword.text;

    String? err;
    if (name.length < 2) {
      err = 'Enter your full name.';
    } else if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      err = 'Enter a valid email address.';
    } else if (phone.length != 10) {
      err = 'Enter a valid 10-digit mobile number.';
    } else if (!_phoneVerified) {
      err = 'Verify your mobile number with OTP.';
    } else if (_selectedWarehouseId == null || _selectedWarehouseId!.isEmpty) {
      err = 'Please select your assigned store.';
    } else {
      err = IndianValidators.vehicleError(_vehicleNumber.text);
    }
    if (err == null && pass.length < 6) {
      err = 'Password must be at least 6 characters.';
    } else if (err == null && confirm.isEmpty) {
      err = 'Confirm your password.';
    } else if (err == null && pass != confirm) {
      err = 'Passwords do not match.';
    }

    if (err != null) {
      setState(() => _error = err);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _step = 1;
    });
  }

  Future<void> _pickDocument(String docType, String label) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5D2E0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Upload $label',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E1330),
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.primary,
                ),
                title: const Text(
                  'Choose from Gallery',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(
                  Icons.camera_alt_outlined,
                  color: AppColors.primary,
                ),
                title: const Text(
                  'Take a Photo',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;

    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _docPaths[docType] = picked.path;
        _docNames[docType] = picked.name;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick $label: ${explainError(e)}');
    }
  }

  Future<void> _submit() async {
    final dlNumber = _licenceNumber.text.trim();
    final panNumber = _panNumber.text.trim().toUpperCase();

    String? err = IndianValidators.licenceError(dlNumber) ??
        IndianValidators.panError(panNumber);
    if (err == null) {
      for (final slot in _docSlots) {
        if ((_docPaths[slot.type] ?? '').isEmpty) {
          err = 'Please upload your ${slot.title}.';
          break;
        }
      }
    }

    if (err != null) {
      setState(() => _error = err);
      return;
    }

    setState(() => _error = null);
    FocusScope.of(context).unfocus();

    final draft = DriverRegistrationDraft()
      ..fullName = _name.text.trim()
      ..email = _email.text.trim()
      ..phone = _phone.text.replaceAll(RegExp(r'[^0-9]'), '')
      ..warehouseId = _selectedWarehouseId
      ..vehicleNumber = IndianValidators.compact(_vehicleNumber.text)
      ..password = _password.text
      ..licenceNumber = IndianValidators.compact(dlNumber)
      ..panNumber = IndianValidators.compact(panNumber);
    draft.documentPaths.addAll(_docPaths);

    try {
      await DriverScope.of(context).registerPartner(draft);
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (failure) {
      if (!mounted) return;
      setState(() => _error = explainError(failure));
    }
  }

  void _handleBack() {
    if (_step > 0) {
      setState(() {
        _step = 0;
        _error = null;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: session.busy ? null : _handleBack,
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF1A1228)),
        ),
        title: const Text(
          'Partner Registration',
          style: TextStyle(
            color: Color(0xFF1A1228),
            fontWeight: FontWeight.w800,
            fontSize: 19,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0xFFF1E8EF)),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // ── 2-Step Indicator (1. Details | 2. Documents) ──────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: _StepPill(
                      label: '1. Details',
                      active: _step == 0,
                      completed: _step > 0,
                      onTap: _step > 0 && !session.busy
                          ? () => setState(() {
                                _step = 0;
                                _error = null;
                              })
                          : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StepPill(
                      label: '2. Documents',
                      active: _step == 1,
                      completed: false,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1E8EF)),

            // ── Form Content ──────────────────────────────────────────
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                child: _step == 0
                    ? _buildDetailsStep(session)
                    : _buildDocumentsStep(session),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailsStep(dynamic session) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Register using your email address and password:',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF5A4E69),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 18),

        const _FieldLabel('Full Name'),
        _InputBox(
          controller: _name,
          hintText: 'Enter your full name',
          textCapitalization: TextCapitalization.words,
        ),
        const SizedBox(height: 14),

        const _FieldLabel('Email Address'),
        _InputBox(
          controller: _email,
          hintText: 'name@example.com',
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 14),

        const _FieldLabel('Mobile Number'),
        _InputBox(
          controller: _phone,
          hintText: '10-digit mobile number',
          keyboardType: TextInputType.phone,
          onChanged: (_) => _onPhoneEdited(),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          suffixIcon: _phoneVerified
              ? const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Icon(
                    Icons.verified_rounded,
                    color: Color(0xFF16A34A),
                    size: 22,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 10),
        if (!_phoneVerified) ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _sendingPhoneOtp ||
                          session.busy ||
                          (_phoneOtpSent && _phoneResendSeconds > 0)
                      ? null
                      : _sendRegisterPhoneOtp,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: Color(0xFFCFA5C4), width: 1.2),
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _sendingPhoneOtp
                      ? const DeliveryLoader.compact(size: 18)
                      : Text(
                          _phoneOtpSent ? 'Resend OTP' : 'Send OTP',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
              if (_phoneOtpSent && _phoneResendSeconds > 0) ...[
                const SizedBox(width: 10),
                Text(
                  '${_phoneResendSeconds}s',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF8B8498),
                  ),
                ),
              ],
            ],
          ),
          if (_phoneOtpSent) ...[
            const SizedBox(height: 10),
            _InputBox(
              controller: _phoneOtp,
              hintText: '4-digit OTP',
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
            ),
            const SizedBox(height: 10),
            _GradientSubmitButton(
              label: 'Verify mobile',
              busy: _verifyingPhoneOtp,
              onPressed: _verifyRegisterPhone,
            ),
          ],
        ] else ...[
          const Text(
            'Mobile number verified',
            style: TextStyle(
              color: Color(0xFF16A34A),
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ],
        const SizedBox(height: 14),

        const _FieldLabel('Select Assigned Store'),
        _StorePickerField(
          stores: _stores,
          selectedId: _selectedWarehouseId,
          loading: _loadingStores,
          error: _storesError,
          onRetry: _loadStores,
          onChanged: (value) => setState(() {
            _selectedWarehouseId = value;
            _error = null;
          }),
        ),
        const SizedBox(height: 14),

        const _FieldLabel('Vehicle Number'),
        _InputBox(
          controller: _vehicleNumber,
          hintText: 'TS09AB1234',
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            _UpperCaseTextFormatter(),
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\s\-]')),
            LengthLimitingTextInputFormatter(14),
          ],
        ),
        const SizedBox(height: 14),

        const _FieldLabel('Create Password'),
        _InputBox(
          controller: _password,
          hintText: 'Minimum 6 characters',
          obscureText: _hidePassword,
          suffixIcon: IconButton(
            onPressed: () => setState(() => _hidePassword = !_hidePassword),
            icon: Icon(
              _hidePassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              color: const Color(0xFF8C7A96),
              size: 20,
            ),
          ),
        ),
        const SizedBox(height: 14),

        const _FieldLabel('Confirm Password'),
        _InputBox(
          controller: _confirmPassword,
          hintText: 'Re-enter password',
          obscureText: _hideConfirmPassword,
          suffixIcon: IconButton(
            onPressed: () =>
                setState(() => _hideConfirmPassword = !_hideConfirmPassword),
            icon: Icon(
              _hideConfirmPassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              color: const Color(0xFF8C7A96),
              size: 20,
            ),
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 14),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 22),

        _GradientSubmitButton(
          label: 'Next',
          busy: false,
          onPressed: _goNextToDocuments,
        ),
      ],
    );
  }

  Widget _buildDocumentsStep(dynamic session) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Upload KYC Documents',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Color(0xFF1E1330),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Upload clear documents for store verification and approval.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: Color(0xFF6B627B),
          ),
        ),
        const SizedBox(height: 18),

        const _FieldLabel('Driving Licence Number'),
        _InputBox(
          controller: _licenceNumber,
          hintText: 'TS09 20110012345',
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            _UpperCaseTextFormatter(),
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\s\-/]')),
            LengthLimitingTextInputFormatter(20),
          ],
        ),
        const SizedBox(height: 14),

        const _FieldLabel('PAN Card Number'),
        _InputBox(
          controller: _panNumber,
          hintText: 'ABCDE1234F',
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            _UpperCaseTextFormatter(),
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
            LengthLimitingTextInputFormatter(10),
          ],
        ),
        const SizedBox(height: 16),

        for (final slot in _docSlots) ...[
          _DocumentUploadTile(
            title: slot.title,
            uploadedFileName: _docNames[slot.type],
            onUpload: () => _pickDocument(slot.type, slot.title),
          ),
          const SizedBox(height: 10),
        ],

        if (_error != null) ...[
          const SizedBox(height: 8),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 16),

        _GradientSubmitButton(
          label: 'Submit to Store for Verification',
          busy: session.busy,
          onPressed: _submit,
        ),
      ],
    );
  }
}

// ── Step Pill ───────────────────────────────────────────────────────────────

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final upper = newValue.text.toUpperCase();
    if (upper == newValue.text) return newValue;
    return newValue.copyWith(text: upper);
  }
}

class _StepPill extends StatelessWidget {
  const _StepPill({
    required this.label,
    required this.active,
    required this.completed,
    this.onTap,
  });

  final String label;
  final bool active;
  final bool completed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = completed
        ? const Color(0xFFEAF5E1)
        : active
            ? const Color(0xFFFFF5FA)
            : const Color(0xFFF3F4F8);
    final borderColor = completed
        ? const Color(0xFFD5EBC4)
        : active
            ? const Color(0xFFF3B7D6)
            : Colors.transparent;
    final textColor = completed
        ? const Color(0xFF3E7B1C)
        : active
            ? AppColors.primary
            : const Color(0xFF5D657A);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
      ),
    );
  }
}

// ── Input & Document Widgets ────────────────────────────────────────────────

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Color(0xFF1E1330),
        ),
      ),
    );
  }
}

class _InputBox extends StatelessWidget {
  const _InputBox({
    required this.controller,
    required this.hintText,
    this.keyboardType,
    this.obscureText = false,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.suffixIcon,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final TextInputType? keyboardType;
  final bool obscureText;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1E1330),
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: Color(0xFF8B8498),
        ),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDCD6E3)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDCD6E3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
    );
  }
}

class _DocumentUploadTile extends StatelessWidget {
  const _DocumentUploadTile({
    required this.title,
    required this.uploadedFileName,
    required this.onUpload,
  });

  final String title;
  final String? uploadedFileName;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final uploaded = uploadedFileName != null && uploadedFileName!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: uploaded ? const Color(0xFFECFDF5) : const Color(0xFFFAFAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: uploaded
              ? const Color(0xFF86EFAC)
              : const Color(0xFFE2DCE9),
          width: 1.2,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E1330),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  uploaded
                      ? 'Uploaded: $uploadedFileName'
                      : 'Tap Upload to attach clear photo',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: uploaded
                        ? const Color(0xFF15803D)
                        : const Color(0xFF7B7288),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: onUpload,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: Color(0xFFCFA5C4), width: 1.2),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
            child: const Text(
              'Upload',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECDD3)),
      ),
      child: Text(
        message,
        style: const TextStyle(
          color: AppColors.danger,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _GradientSubmitButton extends StatelessWidget {
  const _GradientSubmitButton({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: busy ? null : onPressed,
        child: Ink(
          height: 52,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE6007A), Color(0xFF7B1678)],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33D61E88),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Center(
            child: busy
                ? const DeliveryLoader.compact(size: 20)
                : Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

// ── Store Picker with Full Store Location ───────────────────────────────────

class _StorePickerField extends StatelessWidget {
  const _StorePickerField({
    required this.stores,
    required this.selectedId,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onChanged,
  });

  final List<StoreOption> stores;
  final String? selectedId;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final ValueChanged<String?> onChanged;

  StoreOption? get _selectedStore {
    for (final s in stores) {
      if (s.id == selectedId) return s;
    }
    return null;
  }

  Future<void> _openPicker(BuildContext context) async {
    if (stores.isEmpty) return;
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StorePickerSheet(
        stores: stores,
        selectedId: selectedId,
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFDCD6E3)),
        ),
        child: const Row(
          children: [
            DeliveryLoader.compact(size: 16, color: AppColors.primary),
            SizedBox(width: 10),
            Text(
              'Loading stores...',
              style: TextStyle(fontSize: 14, color: Color(0xFF8B8498)),
            ),
          ],
        ),
      );
    }

    if (error != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFDCD6E3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: AppColors.danger, size: 20),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Could not load stores.',
                style: TextStyle(fontSize: 13.5, color: Color(0xFF6B627B)),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
    }

    final selected = _selectedStore;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openPicker(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFDCD6E3)),
          ),
          child: Row(
            crossAxisAlignment: selected != null
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Expanded(
                child: selected == null
                    ? const Text(
                        'Select your nearest store',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF8B8498),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1E1330),
                            ),
                          ),
                          if (selected.fullLocation.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              selected.fullLocation,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                color: Color(0xFF6B627B),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Color(0xFF6B627B),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StorePickerSheet extends StatefulWidget {
  const _StorePickerSheet({
    required this.stores,
    required this.selectedId,
  });

  final List<StoreOption> stores;
  final String? selectedId;

  @override
  State<_StorePickerSheet> createState() => _StorePickerSheetState();
}

class _StorePickerSheetState extends State<_StorePickerSheet> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<StoreOption> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.stores;
    return widget.stores.where((s) {
      return s.name.toLowerCase().contains(q) ||
          s.code.toLowerCase().contains(q) ||
          s.fullLocation.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.78;
    final items = _filtered;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE5D2E0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 10, 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Select Assigned Store',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E1330),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Pick the store nearest to your location',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF6B627B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (widget.stores.length > 3)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search store name, area, city or pincode',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    filled: true,
                    fillColor: const Color(0xFFFAF6FA),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFEBDCE7)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFEBDCE7)),
                    ),
                  ),
                ),
              ),
            const Divider(height: 1, color: Color(0xFFF3E6EF)),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final store = items[index];
                  final isSelected = store.id == widget.selectedId;
                  return Material(
                    color: isSelected
                        ? const Color(0xFFFDF0F8)
                        : const Color(0xFFFCF9FB),
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.of(context).pop(store.id),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primary
                                : const Color(0xFFEBDCE7),
                            width: isSelected ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    store.code.isNotEmpty
                                        ? '${store.name} (${store.code})'
                                        : store.name,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1E1330),
                                    ),
                                  ),
                                  if (store.fullLocation.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Padding(
                                          padding: EdgeInsets.only(top: 1.5),
                                          child: Icon(
                                            Icons.location_on_outlined,
                                            size: 15,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            store.fullLocation,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              height: 1.38,
                                              color: Color(0xFF5A4E69),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (isSelected)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.primary,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
