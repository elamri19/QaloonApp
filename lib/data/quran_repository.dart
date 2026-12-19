import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/quran.dart';
import '../utils/arabic_normalizer.dart';

class QuranRepository {
  QuranRepository._();

  static final QuranRepository instance = QuranRepository._();

  QuranData? _cache;
  QuranSearchIndex? _index;

  Future<QuranData> load() async {
    final cached = _cache;
    if (cached != null) return cached;

    final source = await rootBundle.loadString('assets/quran_qaloon.json');
    final data = await compute(_decode, source);
    _cache = data;
    return data;
  }

  Future<QuranSearchIndex> searchIndex() async {
    final cached = _index;
    if (cached != null) return cached;
    final data = await load();
    final index = await compute(_buildIndex, data);
    _index = index;
    return index;
  }

  static QuranData _decode(String source) {
    final map = jsonDecode(source) as Map<String, dynamic>;
    return QuranData.fromJson(map);
  }

  static QuranSearchIndex _buildIndex(QuranData data) => QuranSearchIndex(data);
}

/// نتيجة اكتشاف آية من التلاوة الحرة.
class QuranMatch {
  const QuranMatch({
    required this.surah,
    required this.ayah,
    required this.wordOffset,
    required this.matchedWords,
    required this.score,
  });

  final int surah;
  final int ayah;
  final int wordOffset; // أول كلمة مطابقة داخل الآية
  final int matchedWords;
  final double score;
}

class _AyahEntry {
  const _AyahEntry({
    required this.surah,
    required this.ayah,
    required this.words,
    required this.keys,
  });

  final int surah;
  final int ayah;
  final List<String> words; // normalized
  final List<String> keys; // phoneme keys for fuzzy compare
}

/// فهرس بحث سريع في الذاكرة لكل آيات المصحف (قالون).
class QuranSearchIndex {
  QuranSearchIndex(QuranData data) {
    final entries = <_AyahEntry>[];
    final gramIndex = <String, List<int>>{};

    var id = 0;
    for (final s in data.surahs) {
      for (final a in s.ayahs) {
        final words = ArabicNormalizer.words(a.text);
        if (words.isEmpty) continue;
        final keys = words.map(ArabicNormalizer.phonemeKey).toList(growable: false);
        entries.add(_AyahEntry(
          surah: s.number,
          ayah: a.number,
          words: List<String>.unmodifiable(words),
          keys: List<String>.unmodifiable(keys),
        ));

        // فهرس n-gram (ثنائي/ثلاثي حروف) لكل كلمة لتصفية المرشحين بسرعة.
        final seen = <String>{};
        for (final key in keys) {
          for (final g in _gramsOf(key)) {
            if (!seen.add(g)) continue;
            (gramIndex[g] ??= <int>[]).add(id);
          }
        }
        id++;
      }
    }
    _entries = List<_AyahEntry>.unmodifiable(entries);
    _gramIndex = gramIndex;
  }

  late final List<_AyahEntry> _entries;
  late final Map<String, List<int>> _gramIndex;

  static List<String> _gramsOf(String key) {
    if (key.isEmpty) return const <String>[];
    if (key.length <= 2) return <String>[key];
    final grams = <String>[];
    for (var i = 0; i < key.length - 2; i++) {
      grams.add(key.substring(i, i + 3));
    }
    return grams;
  }

  static const List<String> _openings = <String>[
    'اعوذباللهمنالشيطانالرجيم',
    'بسماللهالرحمنالرحيم',
  ];

  static const List<List<String>> _openingWords = <List<String>>[
    <String>['اعوذ', 'بالله', 'من', 'الشيطان', 'الرجيم'],
    <String>['بسم', 'الله', 'الرحمن', 'الرحيم'],
  ];

  /// يبحث عن أفضل موضع في المصحف يطابق [spoken].
  ///
  /// يعمل مع الكلمات المفصولة (المحرك الاحتياطي) ومع الحروف المتصلة التي
  /// يُخرجها نموذج CTC المحلي. [surahs] يقيّد البحث بنطاق السور إن لزم.
  QuranMatch? find(
    List<String> spoken, {
    double minScore = 0.80,
    Iterable<int>? surahs,
  }) {
    if (spoken.isEmpty) return null;

    // استعاذة/بسملة تُقال غالباً قبل الآية؛ لا تُعدّ جزءاً من موضع التلاوة.
    var words = spoken;
    for (final prefix in _openingWords) {
      if (_startsWithWords(words, prefix)) words = words.sublist(prefix.length);
    }

    final compact = words.join();
    var chars = ArabicNormalizer.phonemeChars(compact).join();
    for (final opening in _openings) {
      final key = ArabicNormalizer.phonemeKey(opening);
      if (chars.startsWith(key)) chars = chars.substring(key.length);
    }
    if (chars.length < 8) return null; // أقل من ثلاث كلمات تقريباً

    // المسار الحرفي هو الأساس: النموذج المحلي لا يُخرج فواصل بين الكلمات.
    final charMatch = _findChars(chars, minScore: minScore, surahs: surahs);
    if (words.length < 3) return charMatch;

    // إن كانت الفواصل موثوقة نفحص المسار الكلمي أيضاً ونأخذ الأفضل.
    final wordMatch = _findWords(words, minScore: minScore, surahs: surahs);
    if (wordMatch == null) return charMatch;
    if (charMatch == null) return wordMatch;
    if (wordMatch.matchedWords >= charMatch.matchedWords &&
        wordMatch.score >= charMatch.score) {
      return wordMatch;
    }
    return charMatch;
  }

  QuranMatch? _findWords(
    List<String> spoken, {
    required double minScore,
    Iterable<int>? surahs,
  }) {
    if (spoken.length < 3) return null;
    // استخدم آخر نافذة معقولة من الكلام لتسريع المطابقة.
    final tail = spoken.length > 18 ? spoken.sublist(spoken.length - 18) : spoken;
    final spokenKeys = tail.map(ArabicNormalizer.phonemeKey).toList(growable: false);

    // مرشحون من الفهرس المقلوب: الآيات التي تشترك في n-grams مع كلام المستخدم.
    final scores = <int, int>{};
    for (final key in spokenKeys) {
      final seenGram = <String>{};
      for (final g in _gramsOf(key)) {
        if (!seenGram.add(g)) continue;
        final ids = _gramIndex[g];
        if (ids == null) continue;
        for (final id in ids) {
          scores[id] = (scores[id] ?? 0) + 1;
        }
      }
    }

    List<int> candidateIds;
    if (scores.isEmpty) {
      candidateIds = List<int>.generate(_entries.length, (i) => i);
    } else {
      final sorted = scores.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      // خذ أفضل المرشحين؛ يكفي بضع مئات لفحص دقيق.
      candidateIds = sorted.take(400).map((e) => e.key).toList(growable: false);
    }

    QuranMatch? best;
    for (final id in candidateIds) {
      final entry = _entries[id];
      if (surahs != null && !surahs.contains(entry.surah)) continue;
      final m = _matchEntry(entry, tail, spokenKeys, minScore);
      if (m == null) continue;
      if (best == null ||
          m.matchedWords > best.matchedWords ||
          (m.matchedWords == best.matchedWords && m.score > best.score)) {
        best = m;
      }
      // تطابق ممتاز مبكر (نادر) يمكن الاكتفاء به.
      if (best.matchedWords >= tail.length && best.score >= 0.95) break;
    }
    return best;
  }

  /// البحث الحرفي: يُطابق سلسلة الحروف المنطوقة بحروف كلمات قالون.
  QuranMatch? _findChars(
    String chars, {
    required double minScore,
    Iterable<int>? surahs,
  }) {
    final scores = <int, int>{};
    for (var i = 0; i + 3 <= chars.length; i++) {
      final ids = _gramIndex[chars.substring(i, i + 3)];
      if (ids == null) continue;
      for (final id in ids) {
        scores[id] = (scores[id] ?? 0) + 1;
      }
    }

    Iterable<int> candidates;
    if (scores.isEmpty) {
      candidates = List<int>.generate(_entries.length, (i) => i);
    } else {
      final sorted = scores.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      candidates = sorted.take(500).map((e) => e.key);
    }

    QuranMatch? best;
    for (final id in candidates) {
      final entry = _entries[id];
      if (surahs != null && !surahs.contains(entry.surah)) continue;
      final m = _matchChars(entry, chars, minScore);
      if (m == null) continue;
      if (best == null ||
          m.matchedWords > best.matchedWords ||
          (m.matchedWords == best.matchedWords && m.score > best.score)) {
        best = m;
      }
      if (best.matchedWords >= 8 && best.score >= 0.95) break;
    }
    return best;
  }

  QuranMatch? _matchChars(_AyahEntry entry, String chars, double minScore) {
    final keys = entry.keys;
    QuranMatch? best;

    // جرّب كل كلمة داخل الآية كبداية محتملة للتلاوة.
    for (var start = 0; start < keys.length; start++) {
      var p = 0; // موضعنا في الحروف المنطوقة
      var ai = start;
      var matched = 0;
      var compared = 0;
      var lastMatched = start - 1;

      while (ai < keys.length && p < chars.length) {
        final expected = keys[ai];
        if (expected.isEmpty) {
          ai++;
          continue;
        }

        // جرّب موضع الكلمة مع تسامح محدود بحرف أو حرفين دخيلين.
        var bestPos = -1;
        var bestSim = 0.0;
        final maxShift = expected.length <= 3 ? 1 : 2;
        for (var shift = 0;
            shift <= maxShift && p + shift + expected.length <= chars.length;
            shift++) {
          final sim = _similarity(
            chars.substring(p + shift, p + shift + expected.length),
            expected,
          );
          if (sim > bestSim) {
            bestSim = sim;
            bestPos = p + shift;
          }
        }
        final threshold = expected.length <= 3 ? 0.85 : 0.75;
        final threshold = expected.length <= 3 ? 0.75 : 0.65;
        if (bestPos >= 0 && bestSim >= threshold) {
          matched++;
          compared++;
          lastMatched = ai;
          ai++;
          p = bestPos + expected.length;
          continue;
        }

        // كلمة سقطت في التعرف: تجاوزها داخل الآية مرة واحدة.
        if (ai + 1 < keys.length) {
          final next = keys[ai + 1];
          if (p + next.length <= chars.length &&
              _similarity(chars.substring(p, p + next.length), next) >=
                  (next.length <= 3 ? 0.85 : 0.75)) {
            ai++;
            compared++;
            continue;
          }
        }

        compared++;
        p++;
        ai++;
        if (compared - matched > 2) break;
      }

      if (matched < 3) continue;
      final span = lastMatched - start + 1;
      final score = matched / (span > compared ? span : compared);
      if (score < minScore) continue;

      final candidate = QuranMatch(
        surah: entry.surah,
        ayah: entry.ayah,
        wordOffset: start,
        matchedWords: matched,
        score: score,
      );
      if (best == null ||
          candidate.matchedWords > best.matchedWords ||
          (candidate.matchedWords == best.matchedWords &&
              candidate.score > best.score)) {
        best = candidate;
      }
    }
    return best;
  }

  static bool _startsWithWords(List<String> words, List<String> prefix) {
    if (words.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (words[i] != prefix[i]) return false;
    }
    return true;
  }

  static double _similarity(String a, String b) {
    if (a == b) return 1.0;
    final maxLen = a.length > b.length ? a.length : b.length;
    if (maxLen == 0) return 0.0;
    final d = ArabicNormalizer.distance(a, b, maxLen);
    return 1.0 - (d / maxLen);
  }

  QuranMatch? _matchEntry(
    _AyahEntry entry,
    List<String> spoken,
    List<String> spokenKeys,
    double minScore,
  ) {
    final w = entry.words;
    final k = entry.keys;
    if (w.isEmpty) return null;

    QuranMatch? best;
    // جرّب كل موضع بداية محتمل داخل الآية.
    for (var start = 0; start < w.length; start++) {
      // مواءمة greedy: امشِ على كلمات الآية من start وقابلها بكلمات المنطوق.
      var si = 0;
      var ai = start;
      var matched = 0;
      var compared = 0;
      var lastMatchedAyah = start - 1;

      while (ai < w.length && si < spoken.length) {
        final ok = _wordMatch(w[ai], k[ai], spoken[si], spokenKeys[si]);
        if (ok) {
          matched++;
          compared++;
          lastMatchedAyah = ai;
          ai++;
          si++;
          continue;
        }
        // حاول تخطّي كلمة منطوقة زائدة (ضجيج/تردد) مرة واحدة.
        if (si + 1 < spoken.length &&
            _wordMatch(w[ai], k[ai], spoken[si + 1], spokenKeys[si + 1])) {
          si++; // تخطّي كلمة منطوقة دخيلة
          compared++;
          continue;
        }
        // حاول تخطّي كلمة من الآية لم يلتقطها الصوت مرة واحدة.
        if (ai + 1 < w.length &&
            _wordMatch(w[ai + 1], k[ai + 1], spoken[si], spokenKeys[si])) {
          ai++; // كلمة آية فائتة
          compared++;
          continue;
        }
        // عدم تطابق: أنهِ هذه المحاذاة.
        compared++;
        si++;
        ai++;
        // بعد أول عدم تطابق صريح، لا نسمح بثغرات طويلة.
        if (compared - matched > 2) break;
      }

      if (matched < 3) continue;
      // اشترط أن تكون الكلمات المتطابقة متتالية فعلياً في المنطوق بنسبة كافية.
      final span = (lastMatchedAyah - start + 1).clamp(1, 999);
      final score = matched / (span > compared ? span : compared);
      if (score < minScore) continue;
      // يجب أن يغطي التطابق 3 كلمات متتالية على الأقل داخل الآية.
      if (lastMatchedAyah - start + 1 < 3 && matched < 3) continue;

      final candidate = QuranMatch(
        surah: entry.surah,
        ayah: entry.ayah,
        wordOffset: start,
        matchedWords: matched,
        score: score,
      );
      if (best == null ||
          candidate.matchedWords > best.matchedWords ||
          (candidate.matchedWords == best.matchedWords &&
              candidate.score > best.score)) {
        best = candidate;
      }
    }
    return best;
  }

  static bool _wordMatch(
    String ayahWord,
    String ayahKey,
    String spoken,
    String spokenKey,
  ) {
    if (ayahWord == spoken || ayahKey == spokenKey) return true;
    if (ayahKey.isEmpty || spokenKey.isEmpty) return false;

    final maxLen =
        ayahKey.length > spokenKey.length ? ayahKey.length : spokenKey.length;
    // كلمات قصيرة (<=3 أحرف) تحتاج دقة أعلى؛ الطويلة تسمح بتسامح أكبر.
    final threshold = maxLen <= 3 ? 0.75 : 0.65;
    final maxDist = ((1.0 - threshold) * maxLen).ceil();
    final d = ArabicNormalizer.distance(ayahKey, spokenKey, maxDist);
    if (d > maxDist) return false;
    final sim = 1.0 - (d / maxLen);
    return sim >= threshold;
  }
}
