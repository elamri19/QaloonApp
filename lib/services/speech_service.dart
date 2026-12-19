import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'local_streaming_asr.dart';

/// واجهة موحّدة للتعرف الصوتي:
/// - الافتراضي: محرك قرآن محلي متدفق [LocalStreamingAsr] بلا إنترنت.
/// - الاحتياطي: `speech_to_text` إن تعذر تهيئة النموذج المحلي.
class SpeechService {
  final LocalStreamingAsr _local = LocalStreamingAsr();
  final stt.SpeechToText _stt = stt.SpeechToText();

  /// ينتظر المحرك الاحتياطي هذه المدة قبل إعلان نهاية الجملة.
  static const Duration pauseFor = Duration(seconds: 30);

  /// الحد الأعلى للاستماع المتواصل قبل إعادة تشغيل المحرك الاحتياطي.
  static const Duration listenFor = Duration(minutes: 10);

  /// إعادة تشغيل فورية بعد توقف مؤقت للالتقاط الأنفاس أو بين الآيات.
  static const Duration restartDelay = Duration(milliseconds: 100);

  bool _ready = false;
  bool _useLocal = true;
  String _localeId = 'ar-TN';
  String? _initError;
  void Function(String status)? _statusListener;

  bool get usesLocalModel => _useLocal;
  bool get isListening => _useLocal ? _local.isListening : _stt.isListening;
  bool get ready => _ready;
  String get localeId => _localeId;
  String? get initError => _initError;
  String get engineLabel => _useLocal
      ? 'محرك القرآن المحلي (Sherpa/Zipformer)'
      : 'محرك النظام الاحتياطي (speech_to_text)';
  String get statusLabel {
    if (!_ready && _initError != null) return 'فشل التهيئة: $_initError';
    if (!_ready) return 'المحرك غير مهيأ بعد';
    return engineLabel;
  }

  Future<bool> init({void Function(String message)? onError}) async {
    if (_ready) return true;

    String? localError;
    final localOk = await _local.init(onError: (m) => localError = m);
    _useLocal = localOk;

    if (!_useLocal) {
      final ok = await _stt.initialize(
        onError: (error) => onError?.call(error.errorMsg),
        onStatus: (status) => _statusListener?.call(status),
      );
      if (!ok) {
        _initError = localError ?? 'الميكروفون/المحرك غير متاح. تحقق من الأذونات.';
        onError?.call(_initError!);
        return false;
      }
      _initError = localError; // local failed, but fallback ok

      final locales = await _stt.locales();
      for (final id in <String>['ar-TN', 'ar-SA', 'ar-EG', 'ar-MA', 'ar']) {
        final found = locales.where((l) => l.localeId == id).toList();
        if (found.isNotEmpty) {
          _localeId = found.first.localeId;
          break;
        }
      }
    }

    _ready = true;
    return true;
  }

  Future<bool> start({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
  }) async {
    onStatus?.call('loading-model');
    final ok = await init(onError: onError);
    if (!ok) return false;

    if (_useLocal) {
      return _local.start(onText: onText, onStatus: onStatus, onError: onError);
    }
    return _listen(
      onText: onText,
      onStatus: onStatus,
      onError: onError,
      restart: false,
    );
  }

  /// عند اكتمال آية: يُعاد ضبط مخزن النموذج من غير إغلاق الميكروفون،
  /// أو يُعاد تشغيل المحرك الاحتياطي بعد ١٠٠ ملّي ثانية.
  Future<bool> restart({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
  }) async {
    if (_useLocal) {
      if (!_local.isListening) {
        return start(onText: onText, onStatus: onStatus, onError: onError);
      }
      return _local.resetStream();
    }
    return _listen(
      onText: onText,
      onStatus: onStatus,
      onError: onError,
      restart: true,
    );
  }

  Future<bool> _listen({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
    required bool restart,
  }) async {
    _statusListener = onStatus;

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
    await _local.stop();
    if (_stt.isListening) await _stt.stop();
  }

  Future<void> cancel() async {
    await _local.cancel();
    if (_stt.isListening) await _stt.cancel();
  }

  Future<void> dispose() async {
    await _local.dispose();
    await _stt.cancel();
  }
}
