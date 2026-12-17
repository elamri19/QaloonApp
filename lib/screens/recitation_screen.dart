import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/recitation_controller.dart';
import '../models/quran.dart';
import '../services/speech_service.dart';
import '../utils/arabic_normalizer.dart';
import '../utils/format.dart';

class RecitationScreen extends StatefulWidget {
  const RecitationScreen({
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
  State<RecitationScreen> createState() => _RecitationScreenState();
}

class _RecitationScreenState extends State<RecitationScreen> {
  late final RecitationController _controller;
  late final List<List<String>> _wordCache;
  final SpeechService _speech = SpeechService();
  final ScrollController _scroll = ScrollController();
  final GlobalKey _currentKey = GlobalKey();

  String? _error;
  int _lastCurrent = 0;

  @override
  void initState() {
    super.initState();
    _controller = RecitationController(widget.ayahs, title: widget.title);
    _wordCache = [
      for (final ayah in widget.ayahs) ArabicNormalizer.words(ayah.text),
    ];
    _controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
    if (_controller.currentAyah != _lastCurrent) {
      _lastCurrent = _controller.currentAyah;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _currentKey.currentContext;
        if (context != null) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 280),
            alignment: 0.25,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    unawaited(_speech.cancel());
    _scroll.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleListening() async {
    if (_speech.isListening) {
      await _speech.stop();
      _controller.setListening(false);
      return;
    }

    if (mounted) setState(() => _error = null);
    final started = await _speech.start(
      onText: (text, finalResult) =>
          _controller.feed(text, finalResult: finalResult),
      onStatus: (status) {
        final s = status.toLowerCase();
        if (s.contains('done') ||
            s.contains('notlistening') ||
            s.contains('error')) {
          _controller.setListening(false);
        } else if (s.contains('listening')) {
          _controller.setListening(true);
        }
      },
      onError: (message) {
        if (mounted) setState(() => _error = message);
        _controller.setListening(false);
      },
    );

    if (started && mounted) _controller.setListening(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _controller.words.length;
    final progress = total == 0 ? 0.0 : _controller.cursor / total;

    return Scaffold(
      appBar: AppBar(
        title: Text('تسميع • ${widget.title}'),
        actions: [
          IconButton(
            tooltip: 'إعادة من البداية',
            icon: const Icon(Icons.restart_alt),
            onPressed: () {
              unawaited(_speech.cancel());
              _controller.reset();
            },
          ),
          IconButton(
            tooltip: widget.dark ? 'الوضع النهاري' : 'الوضع الليلي',
            icon: Icon(widget.dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onThemeToggle,
          ),
        ],
      ),
      body: Column(
        children: [
          LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            color: theme.colorScheme.primary,
          ),
          _statusBar(theme),
          Expanded(child: _ayahList(theme)),
          _controls(theme),
        ],
      ),
    );
  }

  Widget _statusBar(ThemeData theme) {
    final done = _controller.isFinished;
    final icon = done
        ? Icons.check_circle
        : _controller.listening
            ? Icons.graphic_eq
            : Icons.info_outline;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon,
                  color: theme.colorScheme.onSecondaryContainer, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _controller.status,
                  style: TextStyle(
                      color: theme.colorScheme.onSecondaryContainer),
                ),
              ),
              Text(
                '${ar(_controller.cursor)}/${ar(_controller.words.length)}',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ayahList(ThemeData theme) {
    if (widget.ayahs.isEmpty) {
      return const Center(child: Text('لا توجد آيات في هذا النطاق'));
    }

    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: widget.ayahs.length,
      itemBuilder: (context, i) {
        final ayah = widget.ayahs[i];

        if (i > _controller.currentAyah) {
          return Card(
            child: ListTile(
              title: Text(
                'آية ${ar(ayah.number)} مخفية',
                style: TextStyle(color: theme.colorScheme.outline),
              ),
              subtitle: Text(
                'سورة ${widget.data.surah(ayah.surah).name}',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          );
        }

        return Card(
          key: i == _controller.currentAyah ? _currentKey : null,
          color: i == _controller.currentAyah
              ? theme.colorScheme.surfaceContainerHighest
              : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (_isAyahDone(i)) ...[
                      Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      'سورة ${widget.data.surah(ayah.surah).name} • آية ${ar(ayah.number)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  textDirection: TextDirection.rtl,
                  spacing: 7,
                  runSpacing: 3,
                  children: [
                    for (var w = 0; w < _wordsOf(i).length; w++)
                      _word(i, w, theme),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<String> _wordsOf(int ayahIndex) => _wordCache[ayahIndex];

  bool _isAyahDone(int ayahIndex) {
    final end = _controller.indexOf(ayahIndex, _wordsOf(ayahIndex).length);
    return end <= _controller.cursor;
  }

  Widget _word(int ayahIndex, int wordIndex, ThemeData theme) {
    final text = _wordsOf(ayahIndex)[wordIndex];
    final index = _controller.indexOf(ayahIndex, wordIndex);
    final visible = _controller.isVisible(ayahIndex, wordIndex);

    if (!visible) {
      final length = text.length.clamp(2, 7).toInt();
      return Text(
        '_' * length,
        style: TextStyle(
          fontFamily: 'Qaloon',
          fontSize: 19,
          color: theme.colorScheme.onSurface.withOpacity(0.22),
        ),
      );
    }

    final hinted = _controller.isHinted(ayahIndex, wordIndex);
    final justSaid = index == _controller.cursor - 1 && !hinted;

    return Text(
      text,
      style: TextStyle(
        fontFamily: 'Qaloon',
        fontSize: 25,
        height: 1.3,
        color: hinted
            ? Colors.amber
            : justSaid
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface,
        fontWeight: justSaid ? FontWeight.bold : FontWeight.normal,
      ),
    );
  }

  Widget _controls(ThemeData theme) {
    final listening = _controller.listening;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.10),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _control(
                icon: Icons.lightbulb_outline,
                label: 'تلميح',
                onPressed: _controller.hint,
              ),
              AnimatedScale(
                scale: listening ? 1.1 : 1.0,
                duration: const Duration(milliseconds: 180),
                child: InkWell(
                  onTap: _toggleListening,
                  child: CircleAvatar(
                    radius: 34,
                    backgroundColor:
                        listening ? Colors.red.shade600 : theme.colorScheme.primary,
                    child: Icon(
                      listening ? Icons.stop : Icons.mic,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                ),
              ),
              _control(
                icon: Icons.replay,
                label: 'إعادة',
                onPressed: _controller.repeatAyah,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _control({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(height: 3),
            Text(label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
