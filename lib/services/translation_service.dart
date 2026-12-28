import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/airports.dart';

/// Translates portal text and user-pasted snippets to Arabic using:
/// 1) Instant built-in aviation & Algeria airport glossary (works offline)
/// 2) In-memory cache
/// 3) Google GTX endpoint with MyMemory fallback
class TranslationService {
  TranslationService._();

  static final TranslationService instance = TranslationService._();

  final Map<String, String> _cache = <String, String>{};
  final http.Client _client = http.Client();

  static final Map<String, String> _normalizedGlossary = <String, String>{
    for (final entry in kInstantArabicGlossary.entries)
      _normalize(entry.key): entry.value,
  };

  static final RegExp _arabicChars =
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');
  static final RegExp _nonArabicLetters = RegExp(
    r'[A-Za-z\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF\u0900-\u097F\u3040-\u30FF\u4E00-\u9FFF\uAC00-\uD7AF]',
  );

  static String _normalize(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  /// Looks up a phrase in the instant offline glossary.
  String? lookupInstant(String raw) {
    final norm = _normalize(raw);
    if (norm.isEmpty) return null;
    return _normalizedGlossary[norm];
  }

  /// Returns true if the text is worth translating into Arabic.
  bool needsArabicTranslation(String raw) {
    final text = raw.trim();
    if (text.length < 2) return false;
    if (RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(text)) {
      return false;
    }
    // Skip pure airport codes like ALG, ORN, DZD, EUR, numbers, dates
    if (RegExp(r'^[A-Z0-9\s:.,/\-+]+$').hasMatch(text) && text.length <= 6) {
      return false;
    }

    if (lookupInstant(text) != null) return true;

    final nonArCount = _nonArabicLetters.allMatches(text).length;
    if (nonArCount == 0) return false;

    final arCount = _arabicChars.allMatches(text).length;
    // Skip text that is already predominantly Arabic.
    if (arCount > 0 && arCount >= nonArCount) return false;

    return true;
  }

  /// Translates [raw] to Arabic. Returns `null` if skipped or all lookups fail.
  Future<String?> translateToArabic(String raw, {bool forceOnline = false}) async {
    final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;

    if (!forceOnline) {
      final instant = lookupInstant(text);
      if (instant != null) return instant;
      if (!needsArabicTranslation(text)) return null;
    }

    final cached = _cache[text];
    if (cached != null) return cached;

    String? result = await _translateViaGoogleGtx(text);
    result ??= await _translateViaMyMemory(text);

    if (result != null && result.trim().isNotEmpty) {
      final cleaned = result.trim();
      if (_cache.length > 500) {
        _cache.remove(_cache.keys.first);
      }
      _cache[text] = cleaned;
      return cleaned;
    }
    return null;
  }

  Future<String?> _translateViaGoogleGtx(String text) async {
    try {
      final uri = Uri.https(
        'translate.googleapis.com',
        '/translate_a/single',
        <String, String>{
          'client': 'gtx',
          'sl': 'auto',
          'tl': 'ar',
          'dt': 't',
          'q': text,
        },
      );
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
        return null;
      }

      final buffer = StringBuffer();
      for (final chunk in decoded[0] as List) {
        if (chunk is List && chunk.isNotEmpty && chunk[0] != null) {
          buffer.write(chunk[0].toString());
        }
      }
      final out = buffer.toString().trim();
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _translateViaMyMemory(String text) async {
    try {
      final uri = Uri.https(
        'api.mymemory.translated.net',
        '/get',
        <String, String>{
          'q': text,
          'langpair': 'autodetect|ar',
        },
      );
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded['responseData'];
      if (data is! Map<String, dynamic>) return null;
      final out = data['translatedText']?.toString().trim();
      return (out == null || out.isEmpty) ? null : out;
    } catch (_) {
      return null;
    }
  }
}
