import 'package:flutter/material.dart';

import '../data/quran_repository.dart';
import '../models/quran.dart';
import '../utils/format.dart';
import 'reader_screen.dart';
import 'recitation_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.dark,
    required this.onThemeToggle,
  });

  final QuranRepository repository;
  final bool dark;
  final VoidCallback onThemeToggle;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  QuranData? _data;
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.repository.load();
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _openSurah(QuranData data, Surah surah) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ReaderScreen(
        data: data,
        ayahs: surah.ayahs,
        title: 'سورة ${surah.name}',
        dark: widget.dark,
        onThemeToggle: widget.onThemeToggle,
      ),
    ));
  }

  void _openJuz(QuranData data, int juz) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ReaderScreen(
        data: data,
        ayahs: data.inJuz(juz),
        title: 'الجزء ${ar(juz)}',
        dark: widget.dark,
        onThemeToggle: widget.onThemeToggle,
      ),
    ));
  }

  void _quickStart(QuranData data) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RecitationScreen(
        data: data,
        ayahs: data.surah(1).ayahs,
        title: 'سورة الفاتحة',
        dark: widget.dark,
        onThemeToggle: widget.onThemeToggle,
      ),
    ));
  }

  void _freeRecitation(QuranData data) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RecitationScreen(
        data: data,
        ayahs: const <Ayah>[],
        title: 'تسميع حر',
        dark: widget.dark,
        onThemeToggle: widget.onThemeToggle,
        autoDetect: true,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ترسيخ',
          style: TextStyle(
            fontFamily: 'ArefRuqaa',
            fontSize: 30,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: widget.dark ? 'الوضع النهاري' : 'الوضع الليلي',
            icon: Icon(widget.dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onThemeToggle,
          ),
        ],
      ),
      floatingActionButton: _data == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'free-recitation',
                  onPressed: () => _freeRecitation(_data!),
                  icon: const Icon(Icons.travel_explore),
                  label: const Text('تسميع حر (من أي موضع)'),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'fatiha-recitation',
                  onPressed: () => _quickStart(_data!),
                  icon: const Icon(Icons.mic_none),
                  label: const Text('تسميع الفاتحة'),
                ),
              ],
            ),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    final error = _error;
    if (error != null) {
      return Center(child: Text('تعذر تحميل المصحف: $error'));
    }

    final data = _data;
    if (data == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'تسميع القرآن الكريم',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'رواية قالون عن نافع • رسم عثماني',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _stat('${ar(data.surahs.length)} سورة'),
                  _stat('${ar(data.ayahCount)} آية'),
                  _stat('${ar(30)} جزءاً'),
                  _stat('بدون إنترنت'),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: _tabButton(index: 0, label: 'السور', icon: Icons.menu_book),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _tabButton(index: 1, label: 'الأجزاء', icon: Icons.grid_view),
              ),
            ],
          ),
        ),
        Expanded(
          child: _tab == 0
              ? _surahList(data)
              : _juzGrid(data),
        ),
      ],
    );
  }

  Widget _stat(String text) => Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
      );

  Widget _tabButton({required int index, required String label, required IconData icon}) {
    final selected = _tab == index;
    final theme = Theme.of(context);
    return FilledButton.tonal(
      onPressed: () => setState(() => _tab = index),
      style: FilledButton.styleFrom(
        backgroundColor: selected ? theme.colorScheme.primary : null,
        foregroundColor: selected ? theme.colorScheme.onPrimary : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [Icon(icon, size: 18), const SizedBox(width: 6), Text(label)],
      ),
    );
  }

  Widget _surahList(QuranData data) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
      itemCount: data.surahs.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
      itemBuilder: (context, i) {
        final surah = data.surahs[i];
        return ListTile(
          onTap: () => _openSurah(data, surah),
          leading: CircleAvatar(
            radius: 18,
            child: Text(ar(surah.number), style: const TextStyle(fontSize: 13)),
          ),
          title: Text(
            surah.name,
            style: const TextStyle(fontFamily: 'UthmanicQaloun', fontSize: 22),
          ),
          subtitle: Text(
            '${ar(surah.ayahs.length)} آية • الجزء ${ar(surah.juz)}',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.chevron_left),
        );
      },
    );
  }

  Widget _juzGrid(QuranData data) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisExtent: 92,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: 30,
      itemBuilder: (context, i) {
        final juz = i + 1;
        final first = data.inJuz(juz).first;
        return Card(
          child: InkWell(
            onTap: () => _openJuz(data, juz),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'الجزء ${ar(juz)}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Text(
                    '${data.surah(first.surah).name} • ${ar(first.number)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
