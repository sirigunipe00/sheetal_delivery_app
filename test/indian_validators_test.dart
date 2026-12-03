import 'package:flutter_test/flutter_test.dart';
import 'package:sheetal_driver_app/core/indian_validators.dart';

void main() {
  group('IndianValidators.vehicle', () {
    test('accepts standard and Bharat formats', () {
      expect(IndianValidators.isValidVehicleNumber('TS09AB1234'), isTrue);
      expect(IndianValidators.isValidVehicleNumber('TS 09 AB 1234'), isTrue);
      expect(IndianValidators.isValidVehicleNumber('22BH1234AA'), isTrue);
    });

    test('rejects invalid vehicle numbers', () {
      expect(IndianValidators.isValidVehicleNumber('TS45789'), isFalse);
      expect(IndianValidators.isValidVehicleNumber(''), isFalse);
      expect(IndianValidators.vehicleError('TS45789'), isNotNull);
    });
  });

  group('IndianValidators.pan', () {
    test('accepts valid PAN', () {
      expect(IndianValidators.isValidPan('ABCDE1234F'), isTrue);
      expect(IndianValidators.isValidPan('abcde1234f'), isTrue);
    });

    test('rejects invalid PAN', () {
      expect(IndianValidators.isValidPan('ABCD1234F'), isFalse);
      expect(IndianValidators.isValidPan('ABCDE12345'), isFalse);
      expect(IndianValidators.panError('BAD'), isNotNull);
    });
  });

  group('IndianValidators.licence', () {
    test('accepts common DL formats', () {
      expect(IndianValidators.isValidLicenceNumber('TS0920110012345'), isTrue);
      expect(IndianValidators.isValidLicenceNumber('TS09 20110012345'), isTrue);
    });

    test('rejects short or empty DL', () {
      expect(IndianValidators.isValidLicenceNumber('TS09'), isFalse);
      expect(IndianValidators.licenceError(''), isNotNull);
    });
  });
}
