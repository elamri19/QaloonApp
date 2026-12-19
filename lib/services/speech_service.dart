import 'package:speech_to_text/speech_to_text.dart' as stt;

/// غلاف خفيف حول speech_to_text، يختار أفضل لغة عربية متاحة على الجهاز،
/// ويُبقي الاستماع مفتوحاً طوال جلسة التسميع (وضع إملاء مستمر).
class SpeechService {
  final stt.SpeechToText _stt = stt.SpeechToText();

  /// ينتظر المحرك هذه المدة قبل إعلان نهاية الجملة؛ تكفي لأخذ نفس بين الآيات.
  static const Duration pauseFor = Duration(seconds: 30);

  /// الحد الأعلى لاستماع متواصل قبل إعادة تشغيل المحرك تلقائياً.
  static const Duration listenFor = Duration(minutes: 10);

  /// إعادة تشغيل فورية بعد توقف مؤقت للالتقاط الأنفاس أو بين الآيات.
  static const Duration restartDelay = Duration(milliseconds: 100);

  bool _ready = false;
  String _localeId = 'ar-TN';
  void Function(String status)? _statusListener;

  bool get isListening => _stt.isListening;
  bool get ready => _ready;
  String get localeId => _localeId;

  Future<bool> init({void Function(String message)? onError}) async {
    if (_ready) return true;

    _ready = await _stt.initialize(
      onError: (error) => onError?.call(error.errorMsg),
      onStatus: (status) => _statusListener?.call(status),
    );
    if (!_ready) return false;

    final locales = await _stt.locales();
    for (final id in <String>['ar-TN', 'ar-SA', 'ar-EG', 'ar-MA', 'ar']) {
      final found = locales.where((l) => l.localeId == id).toList();
      if (found.isNotEmpty) {
        _localeId = found.first.localeId;
        break;
      }
    }
    return true;
  }

  Future<bool> start({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
  }) =>
      _listen(onText: onText, onStatus: onStatus, onError: onError, restart: false);

  /// يوقف الجلسة الحالية نظيفاً ثم يعيد فتح الميكروفون بعد ١٠٠ ملّي ثانية.
  Future<bool> restart({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
  }) =>
      _listen(onText: onText, onStatus: onStatus, onError: onError, restart: true);

  Future<bool> _listen({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
    required bool restart,
  }) async {
    _statusListener = onStatus;

    if (!_ready) {
      final ok = await init(onError: onError);
      if (!ok) {
        onError?.call('الميكروفون غير متاح. تحقق من الأذونات.');
        return false;
      }
    }

    if (restart) {
      await cancel();
      await Future<void>.delayed(restartDelay);
    }

    await _stt.listen(
      localeId: _localeId,
      partialResults: true,
      cancelOnError: true,
      listenMode: stt.ListenMode.dictation,
      pauseFor: pauseFor,
      listenFor: listenFor,
      onResult: (result) => onText(result.recognizedWords, result.finalResult),
    );
    return true;
  }

  /// يُستخدم فقط مع انتهاء السورة أو إيقاف المستخدم يدوياً.
  Future<void> stop() async {
    if (_stt.isListening) await _stt.stop();
  }

  Future<void> cancel() async {
    if (_stt.isListening) await _stt.cancel();
  }
}
