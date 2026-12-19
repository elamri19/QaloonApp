/// توحيد النص المنطوق ونص المصحف قبل المقارنة.
///
/// الهدف ليس الإملاء الصحيح، بل جعل صيغة الكلمة متطابقة بين
/// ما يخرج من محرك التعرف الصوتي وما ورد في رسم قالون العثماني.
class ArabicNormalizer {
  // حروف رسم قالون الخاصة (ألف الوصل وأشكالها) => ألف عادية.
  static final RegExp _qaloonAlif = RegExp(r'[\u0870-\u0882]');

  // التشكيل، وعلامات الوقف، وعلامات قالون الإضافية.
  static final RegExp _marks = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0887-\u0888\u08D3-\u08FF\uFE70-\uFEFF]',
  );

  static final RegExp _ayahMarker = RegExp(r'\(\s*\d+\s*\)');
  static final RegExp _hamza = RegExp(r'[أإآٱٲٳء]');
  static final RegExp _punctuation = RegExp(r'[.,!?،؛:؟؛]');
  static final RegExp _lamAlif = RegExp(r'[\uFEF5-\uFEFD]');
  static final RegExp _spaces = RegExp(r'\s+');

  static String normalize(String input) {
    var s = input.replaceAll(_ayahMarker, ' ');
    s = s.replaceAllMapped(_qaloonAlif, (_) => 'ا');
    s = s.replaceAll(_lamAlif, 'لا');
    s = s.replaceAll(_marks, '');

    s = s.replaceAll(_hamza, 'ا');
    s = s.replaceAll('ؤ', 'و');
    s = s.replaceAll('ئ', 'ي');
    s = s.replaceAll('ة', 'ه');
    s = s.replaceAll('ى', 'ي');
    // رسم قالون يستخدم الياء الفارسية في بعض المواضع.
    s = s.replaceAll('\u06CC', 'ي');
    s = s.replaceAll('ـ', '');
    s = s.replaceAll(_punctuation, ' ');

    return s.replaceAll(_spaces, ' ').trim();
  }

  static List<String> words(String input) {
    final text = normalize(input);
    if (text.isEmpty) return const <String>[];
    return text.split(' ').where((w) => w.isNotEmpty).toList(growable: false);
  }

  /// كلمات النص العثماني كما هي (بالتشكيل الكامل) للعرض فقط.
  /// عددها مطابق لعدد [words] لأن التوحيد لا يحذف كلمات، بل يضبط الحروف فقط.
  static List<String> displayWords(String input) {
    final text = input.replaceAll(_ayahMarker, ' ').trim();
    if (text.isEmpty) return const <String>[];
    return text
        .split(_spaces)
        // علامات مثل ۞ لا تُنطق ولا تظهر في كلمات المطابقة، فتُستبعد من العرض.
        .where((w) => w.isNotEmpty && normalize(w).isNotEmpty)
        .toList(growable: false);
  }

  /// الحروف الأساسية التي يخرجها نموذج قرآن CTC كرموز صوتية.
  static const String baseLetters = 'ابتثجحخدذرزسشصضطظعغفقكلمنهوي';

  static const Map<String, String> _phonemeMap = <String, String>{
    'أ': 'ا',
    'إ': 'ا',
    'آ': 'ا',
    'ٱ': 'ا',
    'ٲ': 'ا',
    'ٳ': 'ا',
    'ؤ': 'و',
    'ئ': 'ي',
    'ة': 'ه',
    'ى': 'ي',
    'ں': 'ن',
    '۾': 'م',
    'ڇ': '',
    'ؙ': '',
    'ۜ': '',
    'ۥ': '',
    'ۦ': '',
    '۪': '',
    'ـ': '',
  };

  /// يحوّل أي نص (مخرجات النموذج الصوتية أو كلمة من المصحف) إلى سلسلة
  /// حروف مجرّدة متطابقة، مع ضغط الحروف المكرّرة بسبب التشديد أو المد.
  ///
  /// مثال: "الله" و"اللَّهِ" كلاهما يعطي: ا ل ه.
  static List<String> phonemeChars(String input) {
    final text = normalize(input);
    final out = <String>[];
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final mapped = _phonemeMap[char] ?? char;
      if (mapped.isEmpty || !baseLetters.contains(mapped)) continue;
      if (out.isNotEmpty && out.last == mapped) continue;
      out.add(mapped);
    }
    return out;
  }

  static String phonemeKey(String input) => phonemeChars(input).join();

  /// مسافة التحرير مع إيقاف مبكر؛ كافية لكلمات قصيرة ومتوسطة.
  static int distance(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    if (a == b) return 0;

    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0);
      current[0] = i;
      var rowMin = current[0];

      for (var j = 1; j <= b.length; j++) {
        final substitution = previous[j - 1] +
            (a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1);
        var best = previous[j] + 1;
        final insertion = current[j - 1] + 1;
        if (insertion < best) best = insertion;
        if (substitution < best) best = substitution;
        current[j] = best;
        if (best < rowMin) rowMin = best;
      }

      if (rowMin > max) return max + 1;
      previous = current;
    }
    return previous[b.length];
  }
}
