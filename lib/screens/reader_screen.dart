import 'package:flutter/material.dart';

import '../models/quran.dart';
import '../services/prefs.dart';
import '../utils/format.dart';
import 'recitation_screen.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.data,
    required this.ayahs,
    required this.title,
    required this.dark,
    required this.onThemeToggle,
  });

  final QuranData data;
  final List<Ayah> ayahs;
  final String title;
  final bool dark;
  final VoidCallback onThemeToggle;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late double _fontSize = AppPrefs.fontSize;

  Future<void> _changeFontSize() async {
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) {
        var value = _fontSize;
        return StatefulBuilder(builder: (ctx, setLocal) {
          return AlertDialog(
            title: const Text('حجم خط المصحف'),
            content: Slider(
              min: 18,
              max: 46,
              divisions: 14,
              value: value,
              label: ar(value.round()),
              onChanged: (v) => setLocal(() => value = v),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, value),
                child: const Text('حفظ'),
              ),
            ],
          );
        });
      },
    );

    if (result != null && mounted) {
      await AppPrefs.setFontSize(result);
      setState(() => _fontSize = result);
    }
  }

  void _startRecitation() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RecitationScreen(
        data: widget.data,
        ayahs: widget.ayahs,
        title: widget.title,
        dark: widget.dark,
        onThemeToggle: widget.onThemeToggle,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _buildItems(theme);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'حجم الخط',
            icon: const Icon(Icons.text_fields),
            onPressed: _changeFontSize,
          ),
          IconButton(
            tooltip: widget.dark ? 'الوضع النهاري' : 'الوضع الليلي',
            icon: Icon(widget.dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onThemeToggle,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _startRecitation,
        icon: const Icon(Icons.mic_none),
        label: const Text('ابدأ التسميع'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 100, top: 8),
        itemCount: items.length,
        itemBuilder: (context, i) => items[i],
      ),
    );
  }

  List<Widget> _buildItems(ThemeData theme) {
    final items = <Widget>[];
    final basmala = widget.data.surah(1).basmala;

    var lastSurah = -1;
    var lastPage = -1;

    for (final ayah in widget.ayahs) {
      if (ayah.surah != lastSurah) {
        lastSurah = ayah.surah;
        final surah = widget.data.surah(ayah.surah);
        items.add(_surahHeader(
          'سورة ${surah.name}',
          ayah.surah == 9 ? null : basmala,
          theme,
        ));
      }
      if (ayah.page != lastPage) {
        lastPage = ayah.page;
        items.add(_pageLabel(lastPage, theme));
      }
      items.add(_ayahTile(ayah, theme));
    }

    return items;
  }

  Widget _surahHeader(String title, String? basmala, ThemeData theme) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (basmala != null) ...[
            const SizedBox(height: 8),
            Text(
              basmala,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: 'Qaloon',
                fontSize: _fontSize,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pageLabel(int page, ThemeData theme) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          'صفحة ${ar(page)}',
          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface),
        ),
      ),
    );
  }

  Widget _ayahTile(Ayah ayah, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              ayah.text,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: 'Qaloon',
                fontSize: _fontSize,
                height: 1.85,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 14,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              ar(ayah.number),
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
