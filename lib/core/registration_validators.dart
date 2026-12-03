/// Indian document / vehicle validation helpers for partner registration.
class RegistrationValidators {
  const RegistrationValidators._();

  /// Indian vehicle registration number.
  /// Accepts:
  /// - Standard: `TS09AB1234`, `MH12DE1433`
  /// - Older short style: `TS09A1234`
  /// - Bharat series: `22BH1234AA`
  /// Spaces / hyphens are ignored.
  static final RegExp _vehicle = RegExp(
    r'^(?:'
    r'[A-Z]{2}[0-9]{1,2}[A-Z]{1,3}[0-9]{4}' // standard state RTO
    r'|'
    r'[0-9]{2}BH[0-9]{4}[A-Z]{1,2}' // BH series
    r')$',
  );

  /// PAN: 5 letters + 4 digits + 1 letter (e.g. `ABCDE1234F`).
  /// 4th character should be `P` for individuals.
  static final RegExp _pan = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$');

  /// Indian driving licence (state code + RTO + year + serial).
  /// Examples: `TS0920210012345`, `DL0420110149646`
  static final RegExp _licence = RegExp(
    r'^[A-Z]{2}[0-9]{2}[0-9]{4}[0-9]{5,7}$',
  );

  static String normalizeVehicle(String value) =>
      value.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');

  static String normalizePan(String value) =>
      value.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');

  static String normalizeLicence(String value) =>
      value.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');

  /// Returns null when valid, otherwise an error message.
  static String? vehicleNumber(String raw) {
    final value = normalizeVehicle(raw);
    if (value.isEmpty) {
      return 'Enter your vehicle number (e.g. TS09AB1234).';
    }
    if (!_vehicle.hasMatch(value)) {
      return 'Enter a valid Indian vehicle number (e.g. TS09AB1234 or 22BH1234AA).';
    }
    return null;
  }

  static String? panNumber(String raw) {
    final value = normalizePan(raw);
    if (value.isEmpty) {
      return 'Enter your PAN Card number (e.g. ABCDE1234F).';
    }
    if (value.length != 10 || !_pan.hasMatch(value)) {
      return 'Enter a valid PAN (5 letters + 4 digits + 1 letter, e.g. ABCDE1234F).';
    }
    // 4th char for individual PAN is typically P.
    if (value[3] != 'P') {
      return 'Invalid individual PAN. 4th character must be P (e.g. ABCPD1234F).';
    }
    return null;
  }

  static String? licenceNumber(String raw) {
    final value = normalizeLicence(raw);
    if (value.isEmpty) {
      return 'Enter your Driving Licence number.';
    }
    if (!_licence.hasMatch(value)) {
      return 'Enter a valid Indian DL number (e.g. TS09 20210012345).';
    }
    return null;
  }

  static String? password(String value) {
    if (value.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    return null;
  }

  static String? confirmPassword(String password, String confirm) {
    if (confirm.isEmpty) {
      return 'Confirm your password.';
    }
    if (password != confirm) {
      return 'Password and Confirm Password do not match.';
    }
    return null;
  }
}
