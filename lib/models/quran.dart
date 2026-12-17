class QuranData {
  final String title;
  final String edition;
  final List<Surah> surahs;

  final Map<int, List<Ayah>> _juzCache = {};

  QuranData({
    required this.title,
    required this.edition,
    required List<Surah> surahs,
  }) : surahs = List.unmodifiable(surahs);

  factory QuranData.fromJson(Map<String, dynamic> json) {
    final meta = (json['meta'] as Map?) ?? const <String, dynamic>{};
    final rawSurahs = (json['surahs'] as List?) ?? const <dynamic>[];
    final surahs = <Surah>[];

    for (final item in rawSurahs) {
      final map = item as Map;
      final number = (map['n'] as num).toInt();
      final rawAyahs = (map['a'] as List?) ?? const <dynamic>[];
      final ayahs = <Ayah>[];

      for (var i = 0; i < rawAyahs.length; i++) {
        final pair = rawAyahs[i] as List;
        final text = pair[0] as String;
        final page = (pair[1] as num).toInt();
        ayahs.add(Ayah(
          number: i + 1,
          surah: number,
          text: text,
          page: page,
          juz: juzForPage(page),
        ));
      }

      surahs.add(Surah(
        number: number,
        name: (map['name'] as String?) ?? '',
        basmala: map['b'] as String?,
        ayahs: ayahs,
      ));
    }

    return QuranData(
      title: (meta['title'] as String?) ?? 'القرآن الكريم',
      edition: (meta['edition'] as String?) ?? 'qalun',
      surahs: surahs,
    );
  }

  static int juzForPage(int page) {
    if (page >= 581) return 30;
    return ((page - 1) ~/ 20) + 1;
  }

  int get ayahCount => surahs.fold<int>(0, (sum, s) => sum + s.ayahs.length);

  Surah surah(int number) => surahs[number - 1];

  List<Ayah> inJuz(int juz) {
    final cached = _juzCache[juz];
    if (cached != null) return cached;
    final result = <Ayah>[];
    for (final s in surahs) {
      for (final a in s.ayahs) {
        if (a.juz == juz) result.add(a);
      }
    }
    final list = List<Ayah>.unmodifiable(result);
    _juzCache[juz] = list;
    return list;
  }
}

class Surah {
  final int number;
  final String name;
  final String? basmala;
  final List<Ayah> ayahs;

  Surah({
    required this.number,
    required this.name,
    required this.basmala,
    required List<Ayah> ayahs,
  }) : ayahs = List.unmodifiable(ayahs);

  int get juz => ayahs.isEmpty ? 1 : ayahs.first.juz;
}

class Ayah {
  final int number;
  final int surah;
  final String text;
  final int page;
  final int juz;

  const Ayah({
    required this.number,
    required this.surah,
    required this.text,
    required this.page,
    required this.juz,
  });

  String get reference => '$surah:$number';
}
