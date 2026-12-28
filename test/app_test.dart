import 'package:flutter_test/flutter_test.dart';

import 'package:domestic_airlines_app/data/airports.dart';
import 'package:domestic_airlines_app/screens/home_webview_screen.dart';
import 'package:domestic_airlines_app/services/translation_service.dart';

void main() {
  group('Airport directory', () {
    test('contains all 22 Domestic Airlines airports with unique IATA codes', () {
      expect(kDomesticAirports.length, 22);
      final codes = kDomesticAirports.map((a) => a.code).toSet();
      expect(codes.length, 22);
      expect(codes.containsAll(<String>['ALG', 'ORN', 'CZL', 'TMR', 'DJG', 'BMW']), isTrue);
    });
  });

  group('TranslationService', () {
    final service = TranslationService.instance;

    test('translates broken /B2C/ar labels instantly from offline glossary', () {
      expect(
        service.lookupInstant('Over 12 years on the day of travel'),
        'أكثر من 12 سنة يوم السفر',
      );
      expect(
        service.lookupInstant('Bordj Badji Mokthtar'),
        'برج باجي مختار',
      );
      expect(
        service.lookupInstant('Aller Retour'),
        'ذهاب وعودة',
      );
      expect(
        service.lookupInstant('حجز مرجعي'),
        'رمز الحجز (6 أحرف/أرقام)',
      );
    });

    test('skips URLs, short codes, and pure Arabic sentences', () {
      expect(service.needsArabicTranslation('https://fly.domesticairlines.dz/B2C'), isFalse);
      expect(service.needsArabicTranslation('ALG'), isFalse);
      expect(service.needsArabicTranslation('DZD'), isFalse);
      expect(service.needsArabicTranslation('مرحباً بكم في مطار الجزائر'), isFalse);
      expect(service.needsArabicTranslation('Manage your booking reference'), isTrue);
      expect(service.needsArabicTranslation('Rechercher un vol vers Oran'), isTrue);
    });
  });

  group('URL allowlist', () {
    test('allows Domestic Airlines and Algerian payment gateways in-app', () {
      expect(isAllowedInAppUri(Uri.parse('https://fly.domesticairlines.dz/B2C/ar')), isTrue);
      expect(isAllowedInAppUri(Uri.parse('https://epay.poste.dz/pay')), isTrue);
      expect(isAllowedInAppUri(Uri.parse('https://cibweb.dz/checkout')), isTrue);
      expect(isAllowedInAppUri(Uri.parse('https://satim.dz/payment')), isTrue);
      expect(isAllowedInAppUri(Uri.parse('https://airalgerie.dz/')), isTrue);
    });

    test('blocks unrelated external hosts and non-http schemes from WebView', () {
      expect(isAllowedInAppUri(Uri.parse('https://example.com/')), isFalse);
      expect(isAllowedInAppUri(Uri.parse('tel:+21321000000')), isFalse);
      expect(isAllowedInAppUri(Uri.parse('mailto:info@domesticairlines.dz')), isFalse);
    });
  });
}
