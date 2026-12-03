/// Indian identity / vehicle field validators for partner registration.
class IndianValidators {
  const IndianValidators._();

  /// Removes spaces / hyphens / slashes for comparison.
  static String compact(String value) =>
      value.toUpperCase().replaceAll(RegExp(r'[\s\-/]'), '');

  /// Indian vehicle registration: e.g. `TS09AB1234`, `AP16CA1234`, `MH12DE1433`.
  /// Also accepts Bharat series: `22BH1234AA`.
  static bool isValidVehicleNumber(String value) {
    final v = compact(value);
    if (v.isEmpty) return false;
    final standard = RegExp(r'^[A-Z]{2}[0-9]{1,2}[A-Z]{1,3}[0-9]{4}$');
    final bharat = RegExp(r'^[0-9]{2}BH[0-9]{4}[A-Z]{1,2}$');
    return standard.hasMatch(v) || bharat.hasMatch(v);
  }

  static String? vehicleError(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return 'Enter your vehicle number.';
    if (!isValidVehicleNumber(raw)) {
      return 'Enter a valid Indian vehicle number (e.g. TS09AB1234).';
    }
    return null;
  }

  /// PAN: `AAAAA9999A` — 5 letters, 4 digits, 1 letter.
  static bool isValidPan(String value) {
    final v = compact(value);
    return RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(v);
  }

  static String? panError(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return 'Enter your PAN Card number.';
    if (!isValidPan(raw)) {
      return 'Enter a valid PAN (e.g. ABCDE1234F).';
    }
    return null;
  }

  /// Driving Licence: typically 15 chars — `TS0920110012345`
  /// (2-letter state + 2-digit RTO + 4-digit year + 7-digit serial).
  static bool isValidLicenceNumber(String value) {
    final v = compact(value);
    if (v.length < 10 || v.length > 16) return false;
    // Standard Indian DL format (most common).
    if (RegExp(r'^[A-Z]{2}[0-9]{13}$').hasMatch(v)) return true;
    // Slightly shorter / older variants used by some states.
    if (RegExp(r'^[A-Z]{2}[0-9]{2}[0-9A-Z]{8,12}$').hasMatch(v)) return true;
    return false;
  }

  static String? licenceError(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return 'Enter your Driving Licence number.';
    if (!isValidLicenceNumber(raw)) {
      return 'Enter a valid Indian DL number (e.g. TS09 20110012345).';
    }
    return null;
  }
}
