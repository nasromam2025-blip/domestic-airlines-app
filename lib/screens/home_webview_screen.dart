import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../data/airports.dart';
import '../main.dart';
import '../services/notification_service.dart';
import '../services/translation_service.dart';
import '../widgets/app_sheets.dart';

const String kPortalBaseUrl = 'https://fly.domesticairlines.dz/B2C';
const String kHomeUrl = 'https://fly.domesticairlines.dz/B2C/ar';
const String kManageBookingUrl =
    'https://fly.domesticairlines.dz/B2C/ar/ManageBooking';
const String kRetrieveTicketUrl =
    'https://fly.domesticairlines.dz/B2C/ar/RetrieveTicket';

/// Returns true if [uri] belongs to Domestic Airlines or an authorized
/// Algerian payment gateway that should remain inside the in-app WebView.
bool isAllowedInAppUri(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;

  final host = uri.host.toLowerCase();
  if (host.isEmpty) return false;

  const allowedSuffixes = <String>[
    'domesticairlines.dz',
    'airalgerie.dz',
    'satim.dz',
    'cibweb.dz',
    'epay.poste.dz',
    'poste.dz',
  ];

  for (final suffix in allowedSuffixes) {
    if (host == suffix || host.endsWith('.$suffix')) {
      return true;
    }
  }
  return false;
}

class HomeWebViewScreen extends StatefulWidget {
  const HomeWebViewScreen({super.key});

  @override
  State<HomeWebViewScreen> createState() => _HomeWebViewScreenState();
}

class _HomeWebViewScreenState extends State<HomeWebViewScreen> {
  late final WebViewController _controller;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  double _progress = 0;
  bool _initialLoading = true;
  bool _hasError = false;
  bool _isOffline = false;
  bool _autoTranslate = true;
  bool _rtlFixEnabled = true;
  bool _isTranslating = false;
  bool _hasTranslationsOnPage = false;
  String _currentUrl = kHomeUrl;
  String? _errorDescription;
  DateTime? _lastBackPressed;

  static final String _glossaryJson = jsonEncode(kInstantArabicGlossary);
  static final String _airportCodeMapJson = jsonEncode(<String, String>{
    for (final a in kDomesticAirports) a.code: a.arabicName,
  });

  static const String _notificationBridgeScript = '''
(function () {
  if (window.__daNotifyBridged) return;
  window.__daNotifyBridged = true;
  try {
    const NativeNotify = function (title, options) {
      const body = (options && options.body) ? String(options.body) : '';
      if (window.DomesticNotify && window.DomesticNotify.postMessage) {
        window.DomesticNotify.postMessage(JSON.stringify({
          title: String(title || 'الخطوط الجوية الداخلية'),
          body: body
        }));
      }
      this.close = function () {};
    };
    NativeNotify.permission = 'granted';
    NativeNotify.requestPermission = function (cb) {
      if (typeof cb === 'function') cb('granted');
      return Promise.resolve('granted');
    };
    window.Notification = NativeNotify;
  } catch (e) {}
})();
''';

  /// Injects:
  /// 1) Mobile viewport fix (replaces portal's cramped initial-scale=0.8)
  /// 2) Removal of meta[name="google"][content="notranslate"]
  /// 3) Optional RTL direction fix on /B2C/ar (fixing html dir="ltr")
  /// 4) Instant offline glossary replacement for broken labels, buttons,
  ///    placeholders, <option> airports, and Select2 dropdowns
  /// 5) Live MutationObserver + dynamic online translation badge bridge
  static String _buildTranslationBridgeScript() => '''
(function () {
  if (window.__daTranslateReady) return;
  window.__daTranslateReady = true;

  const GLOSSARY_RAW = $_glossaryJson;
  const AIRPORT_CODES = $_airportCodeMapJson;
  const GLOSSARY = Object.create(null);
  for (const k in GLOSSARY_RAW) {
    GLOSSARY[k.replace(/\\s+/g, ' ').trim().toLowerCase()] = GLOSSARY_RAW[k];
  }

  function norm(s) {
    return (s || '').replace(/\\u00a0/g, ' ').replace(/\\s+/g, ' ').trim().toLowerCase();
  }

  function lookupGlossary(s) {
    const n = norm(s);
    if (!n) return null;
    if (GLOSSARY[n]) return GLOSSARY[n];
    // Handle combined airport labels like "Algiers (ALG)" or "Bordj Badji Mokthtar - BMW"
    const m = s.match(/^([A-Za-zÀ-ÿ'\\s-]+?)\\s*[\\(-]\\s*([A-Z]{3})\\s*\\)?\$/);
    if (m && AIRPORT_CODES[m[2]]) {
      return AIRPORT_CODES[m[2]] + ' (' + m[2] + ')';
    }
    return null;
  }

  // Fix cramped mobile viewport and strip notranslate meta tag
  try {
    document.querySelectorAll('meta[name="google"]').forEach(function (m) {
      if ((m.getAttribute('content') || '').toLowerCase().indexOf('notranslate') !== -1) {
        m.remove();
      }
    });
    const vp = document.querySelector('meta[name="viewport"]');
    if (vp) {
      vp.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=3.0');
    }
  } catch (e) {}

  // Inject clean styles for dynamic translation badges & RTL polish
  const styleId = 'da-ar-tr-style';
  if (!document.getElementById(styleId)) {
    const style = document.createElement('style');
    style.id = styleId;
    style.textContent = `
      html[data-da-rtl="1"] {
        direction: rtl;
        text-align: right;
      }
      html[data-da-rtl="1"] input[type="email"],
      html[data-da-rtl="1"] input[type="tel"],
      html[data-da-rtl="1"] input[type="password"],
      html[data-da-rtl="1"] input[name*="email" i],
      html[data-da-rtl="1"] input[name*="pnr" i],
      html[data-da-rtl="1"] input[name*="ref" i] {
        direction: ltr;
        text-align: left;
      }
      html[data-da-rtl="1"] .select2-container,
      html[data-da-rtl="1"] select {
        text-align: right;
      }
      .da-ar-translation {
        display: block;
        direction: rtl;
        text-align: right;
        font-size: 0.86em;
        line-height: 1.45;
        margin-top: 4px;
        padding: 3px 8px;
        border-radius: 7px;
        border-right: 3px solid #4C9D2B;
        background: rgba(76, 157, 43, 0.11);
        color: inherit;
        font-family: system-ui, -apple-system, 'Segoe UI', 'Noto Sans Arabic', sans-serif;
        word-break: break-word;
        white-space: pre-wrap;
      }
    `;
    (document.head || document.documentElement).appendChild(style);
  }

  let nextId = 1;
  let observer = null;
  let debounceTimer = null;
  const arabicRe = /[\\u0600-\\u06FF\\u0750-\\u077F\\u08A0-\\u08FF]/g;
  const foreignRe = /[A-Za-z\\u00C0-\\u024F\\u0370-\\u03FF]/g;
  const skipTags = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'SVG', 'PATH', 'CODE', 'PRE', 'TEXTAREA']);

  window.__daSetRtl = function (enabled) {
    try {
      if (enabled) {
        document.documentElement.setAttribute('dir', 'rtl');
        document.documentElement.setAttribute('data-da-rtl', '1');
      } else {
        document.documentElement.setAttribute('dir', 'ltr');
        document.documentElement.removeAttribute('data-da-rtl');
      }
    } catch (e) {}
  };

  function applyInstantGlossary() {
    let changed = 0;

    // 1. Translate <select><option> items while preserving option.value!
    document.querySelectorAll('option').forEach(function (opt) {
      if (opt.getAttribute('data-da-orig') === null) {
        const raw = (opt.textContent || '').trim();
        const code = (opt.value || '').trim().toUpperCase();
        let ar = lookupGlossary(raw);
        if (!ar && code.length === 3 && AIRPORT_CODES[code]) {
          ar = AIRPORT_CODES[code] + ' (' + code + ')';
        } else if (ar && code.length === 3 && AIRPORT_CODES[code] && ar.indexOf('(' + code + ')') === -1) {
          ar = ar + ' (' + code + ')';
        }
        if (ar && ar !== raw) {
          opt.setAttribute('data-da-orig', raw);
          opt.textContent = ar;
          changed++;
        }
      }
    });

    // 2. Translate Select2 displayed labels & results
    document.querySelectorAll('.select2-selection__rendered, .select2-results__option').forEach(function (el) {
      const raw = (el.textContent || '').replace(/\\u00a0/g, ' ').trim();
      if (!raw || el.getAttribute('data-da-last') === raw) return;
      const ar = lookupGlossary(raw);
      if (ar && ar !== raw) {
        if (!el.getAttribute('data-da-orig')) el.setAttribute('data-da-orig', raw);
        el.textContent = ar;
        el.setAttribute('data-da-last', ar);
        changed++;
      }
    });

    // 3. Translate submit/button input values and placeholders
    document.querySelectorAll('input[type="submit"], input[type="button"], input[placeholder]').forEach(function (el) {
      const ph = el.getAttribute('placeholder');
      if (ph && !el.getAttribute('data-da-orig-ph')) {
        const arPh = lookupGlossary(ph);
        if (arPh && arPh !== ph) {
          el.setAttribute('data-da-orig-ph', ph);
          el.setAttribute('placeholder', arPh);
          changed++;
        }
      }
      if (el.type === 'submit' || el.type === 'button') {
        const val = el.value;
        if (val && !el.getAttribute('data-da-orig-val')) {
          const arVal = lookupGlossary(val);
          if (arVal && arVal !== val) {
            el.setAttribute('data-da-orig-val', val);
            el.value = arVal;
            changed++;
          }
        }
      }
    });

    // 4. Translate exact matching text nodes (labels, nav items, buttons, headings, spans)
    if (document.body) {
      const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      let node;
      while ((node = walker.nextNode())) {
        const parent = node.parentElement;
        if (!parent || skipTags.has(parent.tagName)) continue;
        if (parent.closest('[data-da-tr="1"], option, .select2-selection__rendered, .select2-results__option')) continue;
        const raw = (node.nodeValue || '').replace(/\\u00a0/g, ' ').trim();
        if (!raw || raw.length > 140) continue;
        const ar = lookupGlossary(raw);
        if (ar && ar !== raw) {
          if (!parent.getAttribute('data-da-text-orig') && parent.childNodes.length === 1) {
            parent.setAttribute('data-da-text-orig', raw);
          }
          node.nodeValue = node.nodeValue.replace(raw, ar);
          changed++;
        }
      }
    }

    return changed;
  }

  function needsOnlineTranslation(text) {
    if (!text || text.length < 3 || text.length > 650) return false;
    if (/^https?:\\/\\/\\S+\$/i.test(text)) return false;
    if (/^[A-Z0-9\\s:.,/\\-+]{1,6}\$/.test(text)) return false;
    const f = text.match(foreignRe);
    if (!f || f.length < 2) return false;
    const a = text.match(arabicRe);
    if (a && a.length >= f.length) return false;
    return true;
  }

  function directText(el) {
    let txt = '';
    for (let i = 0; i < el.childNodes.length; i++) {
      const n = el.childNodes[i];
      if (n.nodeType === 3) txt += n.nodeValue;
      else if (n.nodeType === 1 && n.tagName === 'BR') txt += ' ';
      else if (n.nodeType === 1 && n.getAttribute('data-da-tr') !== '1') {
        if (!['STRONG', 'EM', 'B', 'I', 'SMALL'].includes(n.tagName)) return '';
        txt += n.textContent || '';
      }
    }
    return txt.replace(/\\u00a0/g, ' ').replace(/\\s+/g, ' ').trim();
  }

  function isVisible(el) {
    if (!el || !el.getBoundingClientRect) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  window.__daScanAndTranslate = function (isManual) {
    const instantCount = applyInstantGlossary();
    const items = [];
    const nodes = document.querySelectorAll('p, li, div, span, label, h1, h2, h3, h4, td, th, .alert');

    for (let i = 0; i < nodes.length && items.length < 35; i++) {
      const el = nodes[i];
      if (skipTags.has(el.tagName)) continue;
      if (el.getAttribute('data-da-tr') === '1') continue;
      if (el.closest('button, select, .select2-container, [data-da-tr="1"]')) continue;
      if (el.querySelector('[data-da-tr="1"]')) continue;
      if (!isVisible(el)) continue;

      const txt = directText(el);
      if (!needsOnlineTranslation(txt)) continue;

      const prevSrc = el.getAttribute('data-da-src');
      if (prevSrc === txt) continue;

      let id = el.getAttribute('data-da-id');
      if (!id) {
        id = String(nextId++);
        el.setAttribute('data-da-id', id);
      }
      el.setAttribute('data-da-src', txt);
      items.push({ id: id, text: txt });
    }

    if (window.DomesticTranslate && window.DomesticTranslate.postMessage) {
      window.DomesticTranslate.postMessage(JSON.stringify({
        type: 'batch',
        manual: !!isManual,
        instantCount: instantCount,
        items: items
      }));
    }
  };

  window.__daApplyTranslation = function (id, arabicText) {
    try {
      const el = document.querySelector('[data-da-id="' + id + '"]');
      if (!el || !arabicText) return;
      const existing = el.querySelector(':scope > [data-da-tr="1"]');
      if (existing) {
        existing.textContent = arabicText;
        return;
      }
      const badge = document.createElement('span');
      badge.className = 'da-ar-translation';
      badge.setAttribute('data-da-tr', '1');
      badge.setAttribute('dir', 'rtl');
      badge.textContent = arabicText;
      el.appendChild(badge);
    } catch (e) {}
  };

  window.__daClearTranslations = function () {
    document.querySelectorAll('[data-da-tr="1"]').forEach(function (n) { n.remove(); });
    document.querySelectorAll('[data-da-src]').forEach(function (n) { n.removeAttribute('data-da-src'); });
    document.querySelectorAll('option[data-da-orig]').forEach(function (opt) {
      opt.textContent = opt.getAttribute('data-da-orig');
      opt.removeAttribute('data-da-orig');
    });
    document.querySelectorAll('[data-da-orig-ph]').forEach(function (el) {
      el.setAttribute('placeholder', el.getAttribute('data-da-orig-ph'));
      el.removeAttribute('data-da-orig-ph');
    });
    document.querySelectorAll('[data-da-orig-val]').forEach(function (el) {
      el.value = el.getAttribute('data-da-orig-val');
      el.removeAttribute('data-da-orig-val');
    });
    document.querySelectorAll('[data-da-text-orig]').forEach(function (el) {
      el.textContent = el.getAttribute('data-da-text-orig');
      el.removeAttribute('data-da-text-orig');
    });
    document.querySelectorAll('.select2-selection__rendered[data-da-orig], .select2-results__option[data-da-orig]').forEach(function (el) {
      el.textContent = el.getAttribute('data-da-orig');
      el.removeAttribute('data-da-orig');
      el.removeAttribute('data-da-last');
    });
  };

  window.__daSetAutoTranslate = function (enabled) {
    if (observer) {
      observer.disconnect();
      observer = null;
    }
    clearTimeout(debounceTimer);
    if (!enabled) return;

    observer = new MutationObserver(function (mutations) {
      let hasNew = false;
      for (let i = 0; i < mutations.length; i++) {
        const added = mutations[i].addedNodes;
        for (let j = 0; j < added.length; j++) {
          const n = added[j];
          if (n.nodeType === 1 && n.getAttribute && n.getAttribute('data-da-tr') === '1') {
            continue;
          }
          hasNew = true;
          break;
        }
        if (hasNew) break;
      }
      if (!hasNew) return;
      clearTimeout(debounceTimer);
      debounceTimer = setTimeout(function () {
        window.__daScanAndTranslate(false);
      }, 380);
    });

    if (document.body) {
      observer.observe(document.body, { childList: true, subtree: true });
    }
  };
})();
''';

  @override
  void initState() {
    super.initState();
    _initWebView();
    _listenConnectivity();
  }

  void _initWebView() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(BrandColors.navy)
      ..addJavaScriptChannel(
        'DomesticNotify',
        onMessageReceived: _handleJsNotification,
      )
      ..addJavaScriptChannel(
        'DomesticTranslate',
        onMessageReceived: _handleJsTranslate,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _progress = progress / 100.0);
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _hasError = false;
              _errorDescription = null;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _initialLoading = false;
              _progress = 1.0;
            });
            await _injectBridges();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            setState(() {
              _initialLoading = false;
              _hasError = true;
              _errorDescription = error.description;
            });
          },
          onNavigationRequest: (request) async {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.navigate;

            if (uri.scheme == 'about' || uri.scheme == 'data' || uri.scheme == 'blob') {
              return NavigationDecision.navigate;
            }

            if (isAllowedInAppUri(uri)) {
              return NavigationDecision.navigate;
            }

            // Open unrelated external links, tel:, mailto: outside the app
            await _openExternalUri(uri);
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(kHomeUrl));
  }

  Future<void> _listenConnectivity() async {
    final results = await Connectivity().checkConnectivity();
    if (!mounted) return;
    _updateOfflineState(results);

    _connectivitySub =
        Connectivity().onConnectivityChanged.listen((nextResults) {
      if (!mounted) return;
      final wasOffline = _isOffline;
      _updateOfflineState(nextResults);
      if (wasOffline && !_isOffline && _hasError) {
        _reload();
      }
    });
  }

  void _updateOfflineState(List<ConnectivityResult> results) {
    final offline =
        results.isEmpty || results.every((r) => r == ConnectivityResult.none);
    setState(() => _isOffline = offline);
  }

  Future<void> _injectBridges() async {
    try {
      await _controller.runJavaScript(_notificationBridgeScript);
      await _controller.runJavaScript(_buildTranslationBridgeScript());

      final isArabicPortal = _currentLangCode == 'ar';
      await _controller.runJavaScript(
        'window.__daSetRtl(${_rtlFixEnabled && isArabicPortal});',
      );
      await _controller.runJavaScript(
        'window.__daSetAutoTranslate($_autoTranslate);',
      );
      if (_autoTranslate) {
        await _controller.runJavaScript('window.__daScanAndTranslate(false);');
      }
    } catch (_) {}
  }

  Future<void> _handleJsNotification(JavaScriptMessage message) async {
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) return;
      final title = decoded['title']?.toString() ?? 'الخطوط الجوية الداخلية';
      final body = decoded['body']?.toString() ?? '';
      await NotificationService.instance.show(title: title, body: body);
    } catch (_) {}
  }

  Future<void> _handleJsTranslate(JavaScriptMessage message) async {
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['type'] != 'batch') return;

      final isManual = decoded['manual'] == true;
      final instantCount = (decoded['instantCount'] as num?)?.toInt() ?? 0;
      final rawItems = decoded['items'];
      final items = rawItems is List ? rawItems : const <dynamic>[];

      if (instantCount > 0 && mounted) {
        setState(() => _hasTranslationsOnPage = true);
      }

      if (items.isEmpty) {
        if (isManual && mounted) {
          setState(() => _isTranslating = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                instantCount > 0
                    ? 'تمت ترجمة $instantCount عنصراً فورياً إلى العربية'
                    : 'كل النصوص الظاهرة مترجمة بالفعل أو بالعربية',
              ),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() => _isTranslating = true);
      }

      var appliedCount = instantCount;
      for (final item in items) {
        if (item is! Map) continue;
        final id = item['id']?.toString();
        final text = item['text']?.toString();
        if (id == null || text == null || text.trim().isEmpty) continue;

        final translated =
            await TranslationService.instance.translateToArabic(text);
        if (translated == null || !mounted) continue;

        appliedCount++;
        final safeId = jsonEncode(id);
        final safeAr = jsonEncode(translated);
        await _controller.runJavaScript(
          'window.__daApplyTranslation($safeId, $safeAr);',
        );
      }

      if (!mounted) return;
      setState(() {
        _isTranslating = false;
        if (appliedCount > 0) _hasTranslationsOnPage = true;
      });

      if (isManual) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              appliedCount > 0
                  ? 'تمت ترجمة $appliedCount عنصراً إلى العربية'
                  : 'تعذر جلب ترجمات إضافية حالياً',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _isTranslating = false);
    }
  }

  String get _currentLangCode {
    final lower = _currentUrl.toLowerCase();
    if (lower.contains('/b2c/fr')) return 'fr';
    if (lower.contains('/b2c/en')) return 'en';
    return 'ar';
  }

  bool get _isOnManagePage =>
      _currentUrl.toLowerCase().contains('/managebooking');
  bool get _isOnRetrievePage =>
      _currentUrl.toLowerCase().contains('/retrieveticket');

  Future<void> _loadUrl(String url) async {
    setState(() {
      _hasError = false;
      _errorDescription = null;
      _progress = 0.05;
    });
    await _controller.loadRequest(Uri.parse(url));
  }

  Future<void> _reload() async {
    setState(() {
      _hasError = false;
      _errorDescription = null;
      _progress = 0.05;
    });
    await _controller.reload();
  }

  Future<void> _switchPortalLanguage(String code) async {
    final suffix = _isOnManagePage
        ? '/ManageBooking'
        : _isOnRetrievePage
            ? '/RetrieveTicket'
            : '';
    await _loadUrl('$kPortalBaseUrl/$code$suffix');
  }

  Future<void> _triggerPageTranslation() async {
    setState(() => _isTranslating = true);
    try {
      await _injectBridges();
      await _controller.runJavaScript('window.__daScanAndTranslate(true);');
    } catch (_) {
      if (mounted) setState(() => _isTranslating = false);
    }
  }

  Future<void> _restoreOriginalText() async {
    try {
      await _controller.runJavaScript('window.__daClearTranslations();');
      await _controller.runJavaScript('window.__daSetRtl(false);');
      if (mounted) {
        setState(() {
          _hasTranslationsOnPage = false;
          _autoTranslate = false;
        });
      }
      await _controller.runJavaScript('window.__daSetAutoTranslate(false);');
    } catch (_) {}
  }

  Future<void> _openExternalUri(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح الرابط الخارجي')),
      );
    }
  }

  void _showTranslationSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TranslationSheet(
        autoTranslate: _autoTranslate,
        rtlFixEnabled: _rtlFixEnabled,
        hasTranslations: _hasTranslationsOnPage,
        isTranslating: _isTranslating,
        currentLangCode: _currentLangCode,
        onToggleAutoTranslate: (enabled) async {
          setState(() => _autoTranslate = enabled);
          try {
            await _controller.runJavaScript(
              'window.__daSetAutoTranslate($enabled);',
            );
            if (enabled) {
              await _controller.runJavaScript(
                'window.__daScanAndTranslate(false);',
              );
            }
          } catch (_) {}
        },
        onToggleRtlFix: (enabled) async {
          setState(() => _rtlFixEnabled = enabled);
          try {
            await _controller.runJavaScript('window.__daSetRtl($enabled);');
          } catch (_) {}
        },
        onTranslateNow: _triggerPageTranslation,
        onRestoreOriginal: _restoreOriginalText,
        onSwitchLanguage: _switchPortalLanguage,
      ),
    );
  }

  void _showAirportsGuide() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const AirportsGuideSheet(),
    );
  }

  void _showMoreSheet() {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/icon.png',
                      width: 40,
                      height: 40,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الخطوط الجوية الداخلية',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          'بوابة الحجز الرسمية • fly.domesticairlines.dz',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              ListTile(
                leading: const Icon(
                  Icons.translate_rounded,
                  color: BrandColors.green,
                ),
                title: const Text('إعدادات الترجمة والمترجم السريع'),
                subtitle: Text(
                  _autoTranslate ? 'الترجمة التلقائية مفعّلة' : 'الترجمة اليدوية فقط',
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showTranslationSheet();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.connecting_airports_rounded,
                  color: BrandColors.navy,
                ),
                title: const Text('دليل المطارات الجزائرية (22 مطاراً)'),
                subtitle: const Text(
                  'رموز IATA والأسماء بالعربية (يعمل بدون إنترنت)',
                  style: TextStyle(fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showAirportsGuide();
                },
              ),
              ListTile(
                leading: const Icon(Icons.refresh_rounded),
                title: const Text('إعادة تحميل الصفحة'),
                onTap: () {
                  Navigator.pop(ctx);
                  _reload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: const Text('مشاركة الرابط الحالي'),
                onTap: () {
                  Navigator.pop(ctx);
                  SharePlus.instance.share(ShareParams(text: _currentUrl));
                },
              ),
              ListTile(
                leading: const Icon(Icons.open_in_browser_rounded),
                title: const Text('فتح في المتصفح الخارجي'),
                onTap: () {
                  Navigator.pop(ctx);
                  final uri = Uri.tryParse(_currentUrl);
                  if (uri != null) _openExternalUri(uri);
                },
              ),
              const Divider(height: 16),
              Text(
                'تطبيق مساعد غير رسمي يفتح بوابة الحجز الرسمية مباشرةً ويحسّن تجربة الاستخدام والترجمة العربية على الهاتف.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleBackPressed(bool didPop, Object? result) async {
    if (didPop) return;

    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressed == null ||
        now.difference(_lastBackPressed!) > const Duration(seconds: 2)) {
      _lastBackPressed = now;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اضغط رجوع مرة أخرى للخروج من التطبيق'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    await SystemNavigator.pop();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeBook = !_isOnManagePage && !_isOnRetrievePage;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _handleBackPressed,
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Thin offline warning banner
              if (_isOffline && !_hasError)
                Container(
                  width: double.infinity,
                  color: BrandColors.red,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.wifi_off_rounded,
                          color: Colors.white, size: 16),
                      SizedBox(width: 8),
                      Text(
                        'لا يوجد اتصال بالإنترنت — دليل المطارات متاح من "المزيد"',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),

              // Main WebView viewport
              Expanded(
                child: Stack(
                  children: [
                    WebViewWidget(controller: _controller),

                    if (_progress < 1.0 && !_initialLoading && !_hasError)
                      Align(
                        alignment: Alignment.topCenter,
                        child: LinearProgressIndicator(
                          value: _progress,
                          minHeight: 3,
                          color: BrandColors.green,
                          backgroundColor:
                              BrandColors.navy.withValues(alpha: 0.12),
                        ),
                      ),

                    if (_hasError)
                      _ErrorView(
                        isOffline: _isOffline,
                        description: _errorDescription,
                        onRetry: _reload,
                        onOpenAirports: _showAirportsGuide,
                      ),

                    if (_initialLoading && !_hasError) const _SplashOverlay(),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(
                top: BorderSide(color: scheme.outlineVariant, width: 0.8),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: _NavButton(
                    icon: Icons.flight_takeoff_rounded,
                    label: 'حجز رحلة',
                    active: activeBook,
                    activeColor: BrandColors.green,
                    onTap: () => _loadUrl(kHomeUrl),
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.confirmation_number_outlined,
                    label: 'إدارة الحجز',
                    active: _isOnManagePage,
                    activeColor: BrandColors.red,
                    onTap: () => _loadUrl(kManageBookingUrl),
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.receipt_long_rounded,
                    label: 'تذكرتي',
                    active: _isOnRetrievePage,
                    activeColor: BrandColors.navy,
                    onTap: () => _loadUrl(kRetrieveTicketUrl),
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.translate_rounded,
                    label: 'ترجمة',
                    active: _autoTranslate || _isTranslating,
                    activeColor: BrandColors.green,
                    isLoading: _isTranslating,
                    onTap: _showTranslationSheet,
                    onLongPress: _triggerPageTranslation,
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.more_horiz_rounded,
                    label: 'المزيد',
                    active: false,
                    activeColor: scheme.primary,
                    onTap: _showMoreSheet,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.onLongPress,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final color =
        active ? activeColor : Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 22,
                height: 22,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: activeColor,
                  ),
                ),
              )
            else
              Icon(icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplashOverlay extends StatelessWidget {
  const _SplashOverlay();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: BrandColors.navy,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Image.asset(
              'assets/icon.png',
              width: 104,
              height: 104,
              errorBuilder: (_, _, _) => const Icon(
                Icons.flight_takeoff_rounded,
                size: 64,
                color: BrandColors.green,
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'الخطوط الجوية الداخلية',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: 56,
            height: 3,
            decoration: BoxDecoration(
              color: BrandColors.red,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'جارٍ الاتصال بـ fly.domesticairlines.dz وتفعيل الترجمة العربية...',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFD0D5DD),
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 24),
          const SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              strokeWidth: 2.6,
              color: BrandColors.green,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.isOffline,
    required this.onRetry,
    required this.onOpenAirports,
    this.description,
  });

  final bool isOffline;
  final String? description;
  final VoidCallback onRetry;
  final VoidCallback onOpenAirports;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surface,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOffline ? Icons.wifi_off_rounded : Icons.cloud_off_rounded,
            size: 56,
            color: BrandColors.red,
          ),
          const SizedBox(height: 16),
          Text(
            isOffline ? 'لا يوجد اتصال بالإنترنت' : 'تعذر تحميل بوابة الحجز',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isOffline
                ? 'تحقق من اتصال Wi-Fi أو بيانات الهاتف ثم أعد المحاولة.'
                : 'حدث خطأ أثناء الاتصال بموقع fly.domesticairlines.dz.'
                    '${description != null && description!.isNotEmpty ? '\n($description)' : ''}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: BrandColors.green,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onOpenAirports,
            icon: const Icon(Icons.connecting_airports_rounded),
            label: const Text('تصفح دليل المطارات بدون إنترنت'),
          ),
        ],
      ),
    );
  }
}
