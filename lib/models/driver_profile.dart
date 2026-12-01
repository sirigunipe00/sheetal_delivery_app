class DriverProfile {
  const DriverProfile({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.vehicleNumber,
    required this.isOnline,
    required this.verificationStatus,
    required this.phoneVerified,
    this.vehicleType = 'bike',
    this.licenceNumber = '',
    this.profilePhotoUrl,
    this.address = '',
    this.emergencyContact = '',
    this.rejectionReason,
    this.latitude,
    this.longitude,
    this.warehouseId,
  });

  final String id;
  final String fullName;
  final String phone;
  final String email;
  final String vehicleNumber;
  final String vehicleType;
  final String licenceNumber;
  final bool isOnline;
  final String verificationStatus;
  final bool phoneVerified;
  final String? profilePhotoUrl;
  final String address;
  final String emergencyContact;
  final String? rejectionReason;
  final double? latitude;
  final double? longitude;
  final String? warehouseId;

  bool get isApproved => verificationStatus == 'approved';
  bool get isPendingReview => verificationStatus == 'pending_review';
  bool get isRejected => verificationStatus == 'rejected';
  bool get isDraft => verificationStatus == 'draft' || verificationStatus.isEmpty;
  bool get canGoOnline => isApproved && phoneVerified;

  String get verificationLabel {
    switch (verificationStatus) {
      case 'approved':
        return 'Approved';
      case 'pending_review':
        return 'Pending admin review';
      case 'rejected':
        return 'Rejected';
      default:
        return 'Registration incomplete';
    }
  }

  String get firstName {
    final part = fullName.trim().split(RegExp(r'\s+')).first;
    return part.isEmpty ? 'Partner' : part;
  }

  factory DriverProfile.fromMap(Map<String, dynamic> map) {
    return DriverProfile(
      id: map['id']?.toString() ?? '',
      fullName: map['full_name']?.toString() ?? 'Partner',
      phone: map['phone']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      vehicleNumber: map['vehicle_number']?.toString() ?? '',
      vehicleType: map['vehicle_type']?.toString() ?? 'bike',
      licenceNumber: map['licence_number']?.toString() ?? '',
      isOnline: map['is_online'] == true,
      verificationStatus: map['verification_status']?.toString() ?? 'draft',
      phoneVerified: map['phone_verified'] == true,
      profilePhotoUrl: map['profile_photo_url']?.toString(),
      address: map['address']?.toString() ?? '',
      emergencyContact: map['emergency_contact']?.toString() ?? '',
      rejectionReason: map['rejection_reason']?.toString(),
      latitude: _asDouble(map['latitude']),
      longitude: _asDouble(map['longitude']),
      warehouseId: map['warehouse_id']?.toString(),
    );
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}

class StoreOption {
  const StoreOption({
    required this.id,
    required this.code,
    required this.name,
    this.address = '',
    this.city = '',
    this.pincode = '',
  });

  final String id;
  final String code;
  final String name;
  final String address;
  final String city;
  final String pincode;

  String get displayLabel {
    final suffix = city.isNotEmpty ? ' · $city' : '';
    return code.isNotEmpty ? '$name ($code)$suffix' : '$name$suffix';
  }

  String get fullLocation {
    final parts = <String>[];
    final addr = address.trim();
    final c = city.trim();
    final pin = pincode.trim();
    if (addr.isNotEmpty) parts.add(addr);
    if (c.isNotEmpty && !addr.toLowerCase().contains(c.toLowerCase())) {
      parts.add(c);
    }
    if (pin.isNotEmpty && !addr.contains(pin)) {
      if (parts.isNotEmpty) {
        parts[parts.length - 1] = '${parts.last} - $pin';
      } else {
        parts.add(pin);
      }
    }
    return parts.join(', ');
  }

  factory StoreOption.fromMap(Map<String, dynamic> map) {
    return StoreOption(
      id: map['id']?.toString() ?? '',
      code: map['code']?.toString().trim() ?? '',
      name: map['name']?.toString().trim() ?? 'Store',
      address: map['address']?.toString().trim() ?? '',
      city: map['city']?.toString().trim() ?? '',
      pincode: map['pincode']?.toString().trim() ?? '',
    );
  }
}

class DriverRegistrationDraft {
  String fullName = '';
  String phone = '';
  String email = '';
  String password = '';
  String address = '';
  String? warehouseId;
  String emergencyContact = '';
  String vehicleType = 'bike';
  String vehicleNumber = '';
  String licenceNumber = '';
  String panNumber = '';
  final Map<String, String> documentPaths = {};
  String upiId = '';
  String accountHolder = '';
  String accountNumber = '';
  String ifsc = '';
  bool phoneVerified = false;
  bool termsAccepted = false;

  /// Local file paths chosen in the wizard (uploaded on submit).
  String? profilePhotoPath;
  String? licencePhotoPath;
  String? rcPhotoPath;
  String? insurancePhotoPath;
}
