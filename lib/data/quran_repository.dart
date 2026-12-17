import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/quran.dart';

class QuranRepository {
  QuranRepository._();

  static final QuranRepository instance = QuranRepository._();

  QuranData? _cache;

  Future<QuranData> load() async {
    final cached = _cache;
    if (cached != null) return cached;

    final source = await rootBundle.loadString('assets/quran_qaloon.json');
    final data = await compute(_decode, source);
    _cache = data;
    return data;
  }

  static QuranData _decode(String source) {
    final map = jsonDecode(source) as Map<String, dynamic>;
    return QuranData.fromJson(map);
  }
}
