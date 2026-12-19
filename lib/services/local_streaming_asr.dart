import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// محرك تعرف صوتي متدفق يعمل بالكامل داخل الجهاز.
///
/// يبث الميكروفون عينات PCM 16 كيلوهرتز مباشرة إلى نموذج Zipformer CTC
/// مدرَّب على التلاوة القرآنية، فتظهر النتائج كل ~320 ms دون إنترنت
/// ودون إغلاق الميكروفون بين الكلمات أو الآيات.
class LocalStreamingAsr {
  static const int sampleRate = 16000;
  static const int modelBytes = 72705335;
  static const String modelAsset = 'assets/models/zipformer_p_arabic_v3_c16.int8.onnx';
  static const String tokensAsset = 'assets/models/tokens.txt';

  final AudioRecorder _recorder = AudioRecorder();

  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _subscription;

  bool _ready = false;
  bool _active = false;
  String _last = '';

  void Function(String text, bool finalResult)? _onText;
  void Function(String message)? _onError;

  bool get ready => _ready;
  bool get isListening => _active;

  Future<bool> init({void Function(String message)? onError}) async {
    if (_ready) return true;
    try {
      sherpa.initBindings();

      final dir = await getApplicationSupportDirectory();
      final model = File('${dir.path}/quran_zipformer_c16.int8.onnx');
      final tokens = File('${dir.path}/quran_tokens.txt');

      // يُنسخ النموذج مرة واحدة فقط داخل مساحة التطبيق؛ بعدها يعمل بلا إنترنت.
      if (!await model.exists() || await model.length() != modelBytes) {
        final data = await rootBundle.load(modelAsset);
        await model.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }
      if (!await tokens.exists() || await tokens.length() < 100) {
        final data = await rootBundle.load(tokensAsset);
        await tokens.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }

      final cores = Platform.numberOfProcessors;
      final threads = cores >= 8 ? 4 : (cores >= 4 ? 2 : 1);

      final config = sherpa.OnlineRecognizerConfig(
        model: sherpa.OnlineModelConfig(
          zipformer2Ctc: sherpa.OnlineZipformer2CtcModelConfig(
            model: model.path,
          ),
          tokens: tokens.path,
          numThreads: threads,
          debug: false,
        ),
        decodingMethod: 'greedy_search',
        // لا نريد أن يعيد المحرك ضبط النص تلقائياً عند الصمت بين الآيات؛
        // نحن من يعيد ضبطه عند اكتمال كل آية.
        enableEndpoint: false,
      );

      _recognizer = sherpa.OnlineRecognizer(config);
      _stream = _recognizer!.createStream();
      _ready = true;
      return true;
    } catch (e) {
      onError?.call('تعذر تهيئة النموذج المحلي: $e');
      return false;
    }
  }

  Future<bool> start({
    required void Function(String text, bool finalResult) onText,
    void Function(String status)? onStatus,
    void Function(String message)? onError,
  }) async {
    if (!_ready) {
      final ok = await init(onError: onError);
      if (!ok) return false;
    }
    if (_active) return true;

    if (!await _recorder.hasPermission(request: true)) {
      onError?.call('يلزم السماح للميكروفون لتشغيل التسميع.');
      return false;
    }

    _onText = onText;
    _onError = onError;
    _last = '';

    final recognizer = _recognizer;
    if (recognizer == null) return false;
    _stream?.free();
    _stream = recognizer.createStream();

    final pcm = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
        streamBufferSize: 1600, // 100 ms
      ),
    );

    _subscription = pcm.listen(_onPcm, onError: (Object e) {
      _onError?.call('توقف بث الميكروفون: $e');
    });
    _active = true;
    onStatus?.call('listening');
    return true;
  }

  /// يعيد ضبط نتيجة النموذج عند حد الآية من غير لمس الميكروفون.
  /// المكالمة الواحدة [start] تبقى مفتوحة طوال السورة.
  Future<bool> resetStream() async {
    final recognizer = _recognizer;
    if (recognizer == null || !_active) return _active;
    try {
      _stream?.free();
    } catch (_) {
      // تجاهل تحريراً مكرراً؛ النموذج ما زال صالحاً.
    }
    _stream = recognizer.createStream();
    _last = '';
    return true;
  }

  void _onPcm(Uint8List chunk) {
    final recognizer = _recognizer;
    final stream = _stream;
    if (!_active || recognizer == null || stream == null) return;
    if (chunk.isEmpty) return;

    try {
      stream.acceptWaveform(
        samples: _pcm16ToFloat(chunk),
        sampleRate: sampleRate,
      );
      while (recognizer.isReady(stream)) {
        recognizer.decode(stream);
      }
      final text = recognizer.getResult(stream).text.trim();
      if (text.isNotEmpty && text != _last) {
        _last = text;
        _onText?.call(text, false);
      }
    } catch (e) {
      _onError?.call('تعذر متابعة التعرف المحلي: $e');
    }
  }

  static Float32List _pcm16ToFloat(Uint8List bytes) {
    final count = bytes.lengthInBytes ~/ 2;
    final samples = Float32List(count);
    final data = ByteData.view(
      bytes.buffer,
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    for (var i = 0; i < count; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return samples;
  }

  Future<void> stop() => _closeMic();
  Future<void> cancel() => _closeMic();

  Future<void> _closeMic() async {
    _active = false;
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _recorder.stop();
    } catch (_) {
      // الميكروفون قد يكون مغلقاً أصلاً.
    }
    try {
      _stream?.free();
    } catch (_) {}
    _stream = null;
    _last = '';
  }

  Future<void> dispose() async {
    await _closeMic();
    try {
      _recognizer?.free();
    } catch (_) {}
    _recognizer = null;
    _ready = false;
    await _recorder.dispose();
  }
}
