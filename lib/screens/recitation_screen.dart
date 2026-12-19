import 'dart:async';

import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../controllers/recitation_controller.dart';
import '../data/quran_repository.dart';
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
    this.autoDetect = false,
  });

  final QuranData data;
  final List<Ayah> ayahs;
  final String title;
  final bool dark;
  final VoidCallback onThemeToggle;
  /// عند true تبدأ الجلسة باكتشاف السورة/الآية من التلاوة نفسها.
  final bool autoDetect;

  @override
  State<RecitationScreen> createState() => _RecitationScreenState();
}

class _RecitationScreenState extends State<RecitationScreen> {
  late RecitationController _controller;
  final SpeechService _speech = SpeechService();
  final ScrollController _scroll = ScrollController();
  final GlobalKey _currentKey = GlobalKey();

  String? _error;
  String? _info;
  String _liveText = '';
  String _engineStatus = 'لم يبدأ المحرك بعد';
  int _lastCurrent = 0;

  /// الجلسة تبقى نشطة بين الآيات؛ لا يُغلق الميكروفون إلا يدوياً أو بنهاية السورة.
  bool _sessionActive = false;
  bool _restarting = false;
  bool _ignoreUntilReset = false;
  Timer? _restartTimer;

  /// كل جلسة تبدأ باكتشاف موضع التلاوة؛ ينتهي الاكتشاف بأول تطابق،
  /// أو بالعودة للمطابقة المتسلسلة بعد بضع كلمات في الوضع المقيّد بالسورة.
  bool _detecting = true;
  bool _detectBusy = false;
  bool _detectGlobal = false;
  QuranSearchIndex? _index;
  final List<String> _detectBuffer = <String>[];

  bool get _waitingForDetection => _detecting && _controller.words.isEmpty;
  bool get _sessionComplete => !_waitingForDetection && _controller.isFinished;

  /// الوضع العادي يقيّد البحث بالسور الواقعة في نطاق الجلسة تفادياً للقفز
  /// إلى الفاتحة بمجرد نطق البسملة. التسميع الحر يبحث في كل المصحف.
  Set<int>? get _detectSurahs {
    if (!_detecting || _detectGlobal) return null;
    return _controller.ayahs.map((a) => a.surah).toSet();
  }

  @override
  void initState() {
    super.initState();
    _detectGlobal = widget.autoDetect || widget.ayahs.isEmpty;
    _detecting = true;
    _controller = RecitationController(
      widget.ayahs,
      title: widget.title,
    );
    _controller.addListener(_onControllerChanged);
    _info = _detectGlobal
        ? 'ابدأ التلاوة من أي موضع في المصحف وسأكتشف الآية تلقائياً...'
        : 'ابدأ التلاوة وسأكتشف موضعك في هذه السورة تلقائياً...';
    unawaited(_ensureIndex());
    // التسميع الحر يبدأ الاستماع فوراً؛ في الوضع المقيّد يبدأ المستخدم بالميكروفون.
    if (_detectGlobal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_sessionActive) unawaited(_toggleListening());
      });
    }
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});

    if (_sessionActive && _sessionComplete) {
      unawaited(_stopSession());
      return;
    }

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
    _restartTimer?.cancel();
    _sessionActive = false;
    unawaited(WakelockPlus.disable());
    _controller.removeListener(_onControllerChanged);
    unawaited(_speech.dispose());
    _scroll.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<QuranSearchIndex> _ensureIndex() async {
    final existing = _index;
    if (existing != null) return existing;
    final built = await QuranRepository.instance.searchIndex();
    _index = built;
    return built;
  }

  /// المحركان يُرجعان النص تراكمياً، لذلك نستبدل المخزن لا نُضيف إليه.
  void _pushDetectTokens(String text) {
    final tokens = ArabicNormalizer.words(text);
    if (tokens.isEmpty) return;
    _detectBuffer
      ..clear()
      ..addAll(tokens);
    if (_detectBuffer.length > 24) {
      _detectBuffer.removeRange(0, _detectBuffer.length - 24);
    }
  }

  Future<void> _tryDetect(String text) async {
    if (_detectBusy) return;
    _detectBusy = true;
    try {
      _pushDetectTokens(text);
      if (_detectBuffer.length < 3) return;

      final index = await _ensureIndex();
      if (!mounted) return;
      final match = index.find(
        _detectBuffer,
        minScore: 0.80,
        surahs: _detectSurahs,
      );
      if (match == null) return; // ننتظر مزيداً من الكلام قبل الحكم

      final surah = widget.data.surah(match.surah);
      final startAyahIndex =
          (match.ayah - 1).clamp(0, surah.ayahs.length - 1).toInt();
      final ayahs = surah.ayahs.sublist(startAyahIndex);

      final old = _controller;
      final controller = RecitationController(
        ayahs,
        title: 'سورة ${surah.name}',
      );
      // اكشف فقط الكلمات التي نطقها القارئ فعلاً، والباقي يبقى مسطّراً.
      final reveal = (match.wordOffset + match.matchedWords)
          .clamp(0, controller.words.length)
          .toInt();
      controller.revealWords(reveal);

      if (!mounted) {
        old.dispose();
        controller.dispose();
        return;
      }
      setState(() {
        _detecting = false;
        _detectBuffer.clear();
        _info = 'تم اكتشاف سورة ${surah.name} آية ${ar(match.ayah)} — واصل التلاوة';
        old.removeListener(_onControllerChanged);
        old.dispose();
        _controller = controller;
        _controller.addListener(_onControllerChanged);
        _lastCurrent = _controller.currentAyah;
      });

      // أعد ضبط مخزن المحرك ليبدأ من الكلمة التالية من غير إغلاق الميكروفون.
      _ignoreUntilReset = true;
      _scheduleRestart(force: true);
    } finally {
      _detectBusy = false;
    }
  }

  /// يتيح للمستخدم طلب الاكتشاف من أي موضع أثناء جلسة عادية.
  Future<void> _enableGlobalDetection() async {
    if (!mounted) return;
    setState(() {
      _detecting = true;
      _detectGlobal = true;
      _detectBuffer.clear();
      _detectBusy = false;
      _error = null;
      _info = 'ابدأ التلاوة من أي موضع في المصحف وسأكتشف الآية تلقائياً...';
    });
    unawaited(_ensureIndex());
    if (!_sessionActive) {
      await _toggleListening();
    } else {
      _ignoreUntilReset = true;
      _scheduleRestart(force: true);
    }
  }

  void Function(String, bool) get _onText => (text, finalResult) {
        // بين اكتمال الآية وإعادة ضبط مخزن النموذج لا نستقبل نصاً قديماً.
        if (_ignoreUntilReset || !_sessionActive) return;

        final preview = text.trim();
        if (mounted && preview.isNotEmpty && preview != _liveText) {
          setState(() => _liveText = preview);
        }

        if (_detecting) {
          unawaited(_tryDetect(text));
          return;
        }

        final currentBefore = _controller.currentAyah;
        // المحرك المحلي يبث نصاً متدفقاً بلا فواصل، فيُحاذى على مستوى الحروف؛
        // والمحرك الاحتياطي يُطابق على مستوى الكلمات.
        final completedAyah = _speech.usesLocalModel
            ? _controller.feedStream(text)
            : _controller.feed(text, finalResult: finalResult);

        if (!_sessionActive) return;

        if (_sessionComplete) {
          unawaited(_stopSession());
          return;
        }

        // اكتمال آية: أعد تشغيل المحرك فوراً لتفريغ مخزنه المؤقت
        // واستقبال كلمات الآية التالية من الصفر، مع بقاء الواجهة "نشطة".
        if (completedAyah || _controller.currentAyah != currentBefore) {
          _ignoreUntilReset = true;
          _scheduleRestart(force: true);
        }
      };

  void Function(String) get _onStatus => _handleStatus;
  void Function(String) get _onError => _handleError;

  void _handleError(String message) {
    if (mounted) {
      setState(() {
        _error = message;
        _engineStatus = 'خطأ: $message';
      });
    }
    if (_controller.listening) {
      _controller.setListening(false);
    }
    // لا نُنهي الجلسة هنا؛ قد يكون توقفاً مؤقتاً ويعود المحرك تلقائياً.
  }

  void _handleStatus(String status) {
    if (_restarting) return;
    final s = status.toLowerCase();

    if (s.contains('loading')) {
      if (mounted) {
        setState(() {
          _engineStatus = 'جارٍ تجهيز المحرك المحلي...';
          _info = 'جارٍ تجهيز نموذج التلاوة المحلي...';
        });
      }
      return;
    }

    if (s.contains('listening')) {
      _restartTimer?.cancel();
      _restartTimer = null;
      if (mounted) {
        setState(() {
          _error = null;
          _engineStatus = _speech.statusLabel;
          _info = _speech.engineLabel;
        });
      }
      if (!_controller.listening) _controller.setListening(true);
      return;
    }

    if (!_sessionActive) return;

    if (_sessionComplete) {
      unawaited(_stopSession());
      return;
    }

    if (s.contains('done') ||
        s.contains('notlistening') ||
        s.contains('error')) {
      _scheduleRestart();
    }
  }

  /// إعادة تشغيل فورية بعد توقف محرك الصوت أثناء التنفس أو بين الآيات.
  /// عند [force] (اكتمال آية) نعيد التشغيل حتى لو كان هناك مؤقت قائم.
  void _scheduleRestart({bool force = false}) {
    if (!force && (_restartTimer?.isActive ?? false)) return;
    _restartTimer?.cancel();
    _restartTimer = Timer(Duration.zero, () async {
      _restartTimer = null;
      if (!_sessionActive || _sessionComplete) return;
      await _beginListening(restarting: true);
    });
  }

  Future<bool> _beginListening({bool restarting = false}) async {
    _restarting = true;
    if (!restarting && mounted) {
      setState(() => _info = 'جارٍ تجهيز نموذج التلاوة المحلي...');
    }
    final bool started;
    try {
      started = restarting
          ? await _speech.restart(
              onText: _onText,
              onStatus: _onStatus,
              onError: _onError,
            )
          : await _speech.start(
              onText: _onText,
              onStatus: _onStatus,
              onError: _onError,
            );
    } finally {
      _restarting = false;
      _ignoreUntilReset = false;
    }

    if (started && _sessionActive && !_sessionComplete) {
      await WakelockPlus.enable();
      if (!_controller.listening) _controller.setListening(true);
      if (mounted) setState(() => _info = _speech.engineLabel);
    }
    return started;
  }

  Future<void> _toggleListening() async {
    if (_sessionActive) {
      await _stopSession();
      return;
    }

    if (mounted) {
      setState(() {
        _error = null;
        _liveText = '';
        _engineStatus = 'جارٍ تشغيل المحرك...';
      });
    }
    _sessionActive = true;
    final started = await _beginListening();
    if (!started) {
      _sessionActive = false;
      _restartTimer?.cancel();
      _restartTimer = null;
      await WakelockPlus.disable();
      if (mounted) {
        setState(() {
          _engineStatus = _speech.statusLabel;
          _error ??= _speech.initError ?? 'تعذر بدء الاستماع';
        });
      }
    }
  }

  /// الحالة الوحيدة لإغلاق الميكروفون: إيقاف يدوي أو انتهاء آخر آية.
  Future<void> _stopSession() async {
    _sessionActive = false;
    _ignoreUntilReset = false;
    _restartTimer?.cancel();
    _restartTimer = null;
    await WakelockPlus.disable();
    await _speech.cancel();
    if (mounted) {
      if (_controller.listening) _controller.setListening(false);
      setState(() => _engineStatus = _speech.statusLabel);
    }
  }

  Future<void> _restartGame() async {
    await _stopSession();
    _controller.reset();
    if (mounted) {
      setState(() {
        _error = null;
        _liveText = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _controller.words.length;
    final progress = total == 0 ? 0.0 : _controller.cursor / total;

    return Scaffold(
      appBar: AppBar(
        title: Text('ترسيخ • ${_controller.title}'),
        actions: [
          IconButton(
            tooltip: 'اكتشاف حر من أي موضع',
            icon: const Icon(Icons.travel_explore),
            onPressed: () => unawaited(_enableGlobalDetection()),
          ),
          IconButton(
            tooltip: 'إعادة من البداية',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => unawaited(_restartGame()),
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
    final done = _sessionComplete;
    final icon = done
        ? Icons.check_circle
        : _controller.listening
            ? Icons.graphic_eq
            : Icons.info_outline;
    final live = _liveText.isEmpty ? '— (لم يُلتقط نص بعد)' : _liveText;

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
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface.withOpacity(0.65),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: theme.colorScheme.outline.withOpacity(0.2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'المحرك: $_engineStatus',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'الالتقاط الحي: $live',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: theme.colorScheme.onSurface.withOpacity(0.9),
                  ),
                ),
              ],
            ),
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
          if (_info != null && _error == null) ...[
            const SizedBox(height: 6),
            Text(
              _info!,
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSecondaryContainer
                    .withOpacity(0.75),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ayahList(ThemeData theme) {
    if (_waitingForDetection) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.travel_explore,
                  size: 56, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                'ابدأ التلاوة من أي سورة وأي آية؛\nسأكتشف موضعك تلقائياً وأخفي ما لم تقرأه.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      );
    }

    final ayahs = _controller.ayahs;
    if (ayahs.isEmpty) {
      return const Center(child: Text('لا توجد آيات في هذا النطاق'));
    }

    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: ayahs.length,
      itemBuilder: (context, i) {
        final ayah = ayahs[i];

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
                    _ayahMark(i, theme),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// الكلمات المشكّلة كما وردت في نص قالون (وليست النص المجرّد للمطابقة).
  List<String> _wordsOf(int ayahIndex) => _controller.displayWordsOf(ayahIndex);

  bool _isAyahDone(int ayahIndex) {
    final end = _controller.indexOf(ayahIndex, _wordsOf(ayahIndex).length);
    return end <= _controller.cursor;
  }

  Widget _word(int ayahIndex, int wordIndex, ThemeData theme) {
    final text = _wordsOf(ayahIndex)[wordIndex];
    final index = _controller.indexOf(ayahIndex, wordIndex);
    final visible = _controller.isVisible(ayahIndex, wordIndex);

    if (!visible) return _blank(text, theme);

    final hinted = _controller.isHinted(ayahIndex, wordIndex);
    final justSaid = index == _controller.cursor - 1 && !hinted;

    return Text(
      text,
      style: TextStyle(
        fontFamily: 'UthmanicQaloun',
        fontSize: 27,
        height: 1.85,
        color: hinted
            ? Colors.amber
            : justSaid
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface,
        fontWeight: justSaid ? FontWeight.bold : FontWeight.normal,
      ),
    );
  }

  /// فراغ مسطّر خفيف مكان الكلمة قبل نطقها.
  Widget _blank(String word, ThemeData theme) {
    final width = (word.length * 9.0).clamp(34.0, 110.0).toDouble();
    return Container(
      width: width,
      height: 34,
      margin: const EdgeInsets.symmetric(vertical: 3),
      alignment: Alignment.bottomCenter,
      child: Container(
        height: 1.2,
        color: theme.colorScheme.outline.withOpacity(0.35),
      ),
    );
  }

  Widget _ayahMark(int ayahIndex, ThemeData theme) {
    final ayah = _controller.ayahs[ayahIndex];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        ayahMark(ayah.number),
        style: TextStyle(
          fontFamily: 'UthmanicQaloun',
          fontSize: 20,
          height: 1.2,
          color: theme.colorScheme.primary,
        ),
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
                  onTap: () => unawaited(_toggleListening()),
                  child: CircleAvatar(
                    radius: 34,
                    backgroundColor: listening
                        ? Colors.red.shade600
                        : theme.colorScheme.primary,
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
                onPressed: () => unawaited(_restartGame()),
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
