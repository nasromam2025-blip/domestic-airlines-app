import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/airports.dart';
import '../main.dart';
import '../services/translation_service.dart';

/// Modal bottom sheet with page translation controls and a quick free-text translator.
class TranslationSheet extends StatefulWidget {
  const TranslationSheet({
    super.key,
    required this.autoTranslate,
    required this.rtlFixEnabled,
    required this.hasTranslations,
    required this.isTranslating,
    required this.currentLangCode,
    required this.onToggleAutoTranslate,
    required this.onToggleRtlFix,
    required this.onTranslateNow,
    required this.onRestoreOriginal,
    required this.onSwitchLanguage,
  });

  final bool autoTranslate;
  final bool rtlFixEnabled;
  final bool hasTranslations;
  final bool isTranslating;
  final String currentLangCode;
  final ValueChanged<bool> onToggleAutoTranslate;
  final ValueChanged<bool> onToggleRtlFix;
  final VoidCallback onTranslateNow;
  final VoidCallback onRestoreOriginal;
  final ValueChanged<String> onSwitchLanguage;

  @override
  State<TranslationSheet> createState() => _TranslationSheetState();
}

class _TranslationSheetState extends State<TranslationSheet> {
  final TextEditingController _inputController = TextEditingController();
  late bool _autoTranslate;
  late bool _rtlFixEnabled;
  String? _translatedText;
  String? _translateError;
  bool _translatingQuick = false;

  @override
  void initState() {
    super.initState();
    _autoTranslate = widget.autoTranslate;
    _rtlFixEnabled = widget.rtlFixEnabled;
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _translateQuickText() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _translatingQuick = true;
      _translateError = null;
    });

    final result = await TranslationService.instance.translateToArabic(
      text,
      forceOnline: true,
    );

    if (!mounted) return;
    setState(() {
      _translatingQuick = false;
      if (result == null) {
        _translatedText = null;
        _translateError = 'تعذر الترجمة حالياً. تحقق من اتصال الإنترنت وأعد المحاولة.';
      } else {
        _translatedText = result;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final viewInsets = MediaQuery.of(context).viewInsets;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: BrandColors.green.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.translate_rounded,
                      color: BrandColors.green,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الترجمة العربية الذكية',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          'إصلاح الترجمة المختلطة وتحويل المطارات والقوائم للعربية',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Official portal language chips
              Text(
                'لغة الموقع الرسمي',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _LangChip(
                    label: 'العربية',
                    selected: widget.currentLangCode == 'ar',
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSwitchLanguage('ar');
                    },
                  ),
                  _LangChip(
                    label: 'Français',
                    selected: widget.currentLangCode == 'fr',
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSwitchLanguage('fr');
                    },
                  ),
                  _LangChip(
                    label: 'English',
                    selected: widget.currentLangCode == 'en',
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSwitchLanguage('en');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Switches
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ترجمة تلقائية للصفحات الجديدة'),
                subtitle: const Text(
                  'تُطبّق فوراً على نتائج البحث والمطارات والقوائم',
                  style: TextStyle(fontSize: 12),
                ),
                value: _autoTranslate,
                activeThumbColor: BrandColors.green,
                onChanged: (val) {
                  setState(() => _autoTranslate = val);
                  widget.onToggleAutoTranslate(val);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('محاذاة النصوص لليمين (RTL آمن)'),
                subtitle: const Text(
                  'يحافظ على شريط تواريخ الرحلات والتقويم بدون إزاحة أو اختفاء',
                  style: TextStyle(fontSize: 12),
                ),
                value: _rtlFixEnabled,
                activeThumbColor: BrandColors.green,
                onChanged: (val) {
                  setState(() => _rtlFixEnabled = val);
                  widget.onToggleRtlFix(val);
                },
              ),
              const SizedBox(height: 8),

              // Action buttons
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onTranslateNow();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: BrandColors.green,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.g_translate_rounded, size: 19),
                      label: const Text('ترجمة الصفحة الآن'),
                    ),
                  ),
                  if (widget.hasTranslations) ...[
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onRestoreOriginal();
                      },
                      icon: const Icon(Icons.undo_rounded, size: 18),
                      label: const Text('الأصل'),
                    ),
                  ],
                ],
              ),

              const Divider(height: 28),

              // Quick free-text translator
              Text(
                'مترجم سريع للنصوص (فرنسي / إنجليزي ← عربي)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _inputController,
                maxLines: 3,
                minLines: 2,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: 'الصق رسالة حجز أو شروط رحلة بالفرنسية أو الإنجليزية...',
                  hintTextDirection: TextDirection.rtl,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixIcon: IconButton(
                    tooltip: 'لصق',
                    icon: const Icon(Icons.content_paste_rounded),
                    onPressed: () async {
                      final data = await Clipboard.getData('text/plain');
                      if (data?.text != null) {
                        _inputController.text = data!.text!;
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: _translatingQuick ? null : _translateQuickText,
                icon: _translatingQuick
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.translate_rounded, size: 18),
                label: Text(_translatingQuick ? 'جارٍ الترجمة...' : 'ترجمة النص'),
              ),
              if (_translateError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _translateError!,
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ],
              if (_translatedText != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: BrandColors.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: const Border(
                      right: BorderSide(color: BrandColors.green, width: 3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SelectableText(
                        _translatedText!,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: _translatedText!),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('تم نسخ الترجمة إلى الحافظة'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('نسخ'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: BrandColors.green.withValues(alpha: 0.2),
      checkmarkColor: BrandColors.green,
      onSelected: (_) => onTap(),
    );
  }
}

/// Searchable offline reference sheet for all 22 Domestic Airlines airports.
class AirportsGuideSheet extends StatefulWidget {
  const AirportsGuideSheet({super.key});

  @override
  State<AirportsGuideSheet> createState() => _AirportsGuideSheetState();
}

class _AirportsGuideSheetState extends State<AirportsGuideSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtered = kDomesticAirports.where((a) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return a.arabicName.toLowerCase().contains(q) ||
          a.latinName.toLowerCase().contains(q) ||
          a.code.toLowerCase().contains(q) ||
          a.airportArabic.toLowerCase().contains(q) ||
          a.region.toLowerCase().contains(q);
    }).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.connecting_airports_rounded,
                        color: BrandColors.green,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'دليل المطارات (${kDomesticAirports.length} مطاراً)',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        'متاح بدون إنترنت',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: BrandColors.green,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v.trim()),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'ابحث باسم المدينة، المطار، أو رمز IATA...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        'لا توجد نتائج مطابقة لـ "$_query"',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: scheme.outlineVariant),
                      itemBuilder: (context, index) {
                        final airport = filtered[index];
                        return ListTile(
                          leading: Container(
                            width: 52,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: BrandColors.navy.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: const Border(
                                bottom: BorderSide(
                                  color: BrandColors.red,
                                  width: 2,
                                ),
                              ),
                            ),
                            child: Text(
                              airport.code,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: scheme.onSurface,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          title: Text(
                            airport.arabicName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${airport.airportArabic} • ${airport.latinName}',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          trailing: Text(
                            airport.region,
                            style: TextStyle(
                              fontSize: 11,
                              color: BrandColors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: airport.code),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'تم نسخ رمز مطار ${airport.arabicName}: ${airport.code}',
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
