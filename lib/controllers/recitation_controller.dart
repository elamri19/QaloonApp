import 'package:flutter/foundation.dart';

import '../models/quran.dart';
import '../utils/arabic_normalizer.dart';

/// يدير جلسة التسميع: يطابق المنطوق بآيات قالون كلمة بكلمة،
/// ويكشف الكلمات المطابقة فوراً ويخفي الباقي.
class RecitationController extends ChangeNotifier {
  RecitationController(this.ayahs, {this.title = ''}) {
    _build();
  }

  final List<Ayah> ayahs;
  final String title;

  late final List<String> _words;
  late final List<String> _displayWords;
  late final List<int> _start;
  late final List<int> _end;

  final Set<int> _hinted = <int>{};

  int _cursor = 0;
  int _current = 0;
  int _mistakes = 0;
  bool _listening = false;
  String _status = 'اضغط على الميكروفون لبدء التسميع';

  // حالة الجملة الصوتية الحالية لتجنب احتساب partial results مرتين.
  List<String> _utterance = const <String>[];
  int _accepted = 0;

  // يُرفع عند اكتمال آية لطلب إعادة تشغيل محرك الصوت وتفريغ مخزنه.
  bool _ayahBoundary = false;

  /// النص العثماني المشكّل كما يظهر للمستخدم (للعرض فقط).
  List<String> get displayWords => _displayWords;

  List<String> get words => _words;
  int get cursor => _cursor;
  int get currentAyah => _current;
  int get mistakes => _mistakes;
  bool get listening => _listening;
  String get status => _status;
  bool get isFinished => _cursor >= _words.length;
  bool get hasHint => _hinted.isNotEmpty;

  int indexOf(int ayahIndex, int wordIndex) => _start[ayahIndex] + wordIndex;

  /// كلمات آية بعينها بالتشكيل الكامل، للعرض في وضع التسميع.
  List<String> displayWordsOf(int ayahIndex) =>
      _displayWords.sublist(_start[ayahIndex], _end[ayahIndex]);

  bool isVisible(int ayahIndex, int wordIndex) =>
      indexOf(ayahIndex, wordIndex) < _cursor;

  bool isHinted(int ayahIndex, int wordIndex) =>
      _hinted.contains(indexOf(ayahIndex, wordIndex));

  void _build() {
    _start = List<int>.filled(ayahs.length, 0);
    _end = List<int>.filled(ayahs.length, 0);
    final all = <String>[];
    final shown = <String>[];

    for (var i = 0; i < ayahs.length; i++) {
      final normalized = ArabicNormalizer.words(ayahs[i].text);
      var display = ArabicNormalizer.displayWords(ayahs[i].text);
      if (display.length != normalized.length) display = normalized;

      _start[i] = all.length;
      all.addAll(normalized);
      shown.addAll(display);
      _end[i] = all.length;
    }
    _words = List<String>.unmodifiable(all);
    _displayWords = List<String>.unmodifiable(shown);
  }

  /// يستقبل نتيجة محرك التعرف الصوتي.
  /// يعيد true عندما تكتمل آية ويجب إعادة تشغيل الاستماع لتفريغ مخزن المحرك.
  bool feed(String transcript, {required bool finalResult}) {
    if (isFinished) return false;

    var tokens = ArabicNormalizer.words(transcript);
    tokens = _dropFillers(tokens);
    if (tokens.isEmpty) {
      if (finalResult) _clearUtterance();
      return false;
    }

    var same = 0;
    while (same < tokens.length &&
        same < _utterance.length &&
        tokens[same] == _utterance[same]) {
      same++;
    }

    // قد يعيد المحرك تصحيح بداية الجملة في نتيجة لاحقة؛ نرجع المؤشر قليلاً،
    // لكن لا نرجع أبداً إلى ما قبل بداية الآية الحالية.
    if (same < _accepted) {
      final minCursor = _start[_current];
      final rewind = _accepted - same;
      final target = (_cursor - rewind).clamp(minCursor, _words.length).toInt();
      if (target < _cursor) {
        _cursor = target;
        _hinted.removeWhere((i) => i >= _cursor);
        _accepted = same;
        _syncAyah();
      } else {
        _accepted = same;
      }
    }

    var changed = false;
    final ayahBefore = _current;
    for (var i = same; i < tokens.length && !isFinished; i++) {
      if (_consume(tokens[i], strict: finalResult)) {
        _accepted++;
        changed = true;
        if (_current != ayahBefore) break;
      }
    }

    _utterance = List<String>.unmodifiable(tokens);
    if (finalResult || _ayahBoundary) _clearUtterance();
    if (changed || finalResult || _ayahBoundary) notifyListeners();
    return _ayahBoundary && !isFinished;
  }

  void _clearUtterance() {
    _utterance = const <String>[];
    _accepted = 0;
  }

  bool _consume(String heard, {required bool strict}) {
    if (_cursor >= _words.length) return false;
    final expected = _words[_cursor];

    if (_matches(expected, heard)) {
      _cursor++;
      _hinted.remove(_cursor - 1);
      _status = 'أحسنت، واصل';
      _advanceAyah();
      if (isFinished) _status = 'تمّ التسميع بفضل الله';
      return true;
    }

    if (strict) {
      _mistakes++;
      _status = 'لم تطابق: $heard';
    }
    return false;
  }

  void _advanceAyah() {
    while (_current < ayahs.length - 1 && _cursor >= _end[_current]) {
      _current++;
      _status = 'أحسنت! آية جديدة';
      // إعادة تشغيل المحرك هنا لتفريغ مخزنه المؤقت وبدء الآية التالية من الصفر.
      _ayahBoundary = true;
    }
  }

  void _syncAyah() {
    for (var i = 0; i < ayahs.length; i++) {
      if (_cursor >= _start[i] && _cursor < _end[i]) {
        _current = i;
        return;
      }
    }
    _current = ayahs.isEmpty ? 0 : ayahs.length - 1;
  }

  /// يكشف الكلمة التالية عند النسيان.
  void hint() {
    if (isFinished) return;
    final index = _cursor;
    final ayahBefore = _current;
    _hinted.add(index);
    _cursor = index + 1;
    _status = 'تلميح: ${_words[index]}';
    _advanceAyah();
    if (_current != ayahBefore) _clearUtterance();
    notifyListeners();
  }

  /// يعيد الآية الحالية إلى حالتها المخفية.
  void repeatAyah() {
    if (ayahs.isEmpty) return;
    final start = _start[_current];
    final end = _end[_current];
    _cursor = start;
    _hinted.removeWhere((i) => i >= start && i < end);
    _clearUtterance();
    _ayahBoundary = false;
    _status = 'أعد تسميع الآية ${ayahs[_current].reference}';
    notifyListeners();
  }

  void reset() {
    _cursor = 0;
    _current = 0;
    _hinted.clear();
    _mistakes = 0;
    _clearUtterance();
    _ayahBoundary = false;
    _status = 'اضغط على الميكروفون لبدء التسميع';
    notifyListeners();
  }

  void setListening(bool value) {
    if (_listening == value) return;
    _listening = value;
    if (value) {
      _status = 'أصغي إليك...';
    } else if (!isFinished) {
      // عند اكتمال السورة نُبقي رسالة النجاح ظاهرة ولا نستبدلها.
      _status = 'توقف الاستماع';
    }
    notifyListeners();
  }

  static List<String> _dropFillers(List<String> tokens) {
    var result = tokens;
    const refuge = <String>['اعوذ', 'بالله'];
    const basmala = <String>['بسم', 'الله', 'الرحمن', 'الرحيم'];

    if (_startsWith(result, refuge)) result = result.skip(2).toList();
    if (_startsWith(result, basmala)) result = result.skip(4).toList();
    return result;
  }

  static bool _startsWith(List<String> tokens, List<String> prefix) {
    if (tokens.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (tokens[i] != prefix[i]) return false;
    }
    return true;
  }

  static bool _matches(String expected, String heard) {
    if (expected == heard) return true;
    final tolerance = expected.length > 5 ? 2 : 1;
    if (ArabicNormalizer.distance(expected, heard, tolerance) <= tolerance) {
      return true;
    }
    // تجاهل أداة التعريف في أحد الطرفين.
    final e = expected.startsWith('ال') ? expected.substring(2) : expected;
    final h = heard.startsWith('ال') ? heard.substring(2) : heard;
    return e == h;
  }
}
