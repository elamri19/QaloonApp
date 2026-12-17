import 'package:flutter_test/flutter_test.dart';
import 'package:tarseekh/utils/arabic_normalizer.dart';

void main() {
  test('يوحّد رسم قالون والتشكيل مع النص المنطوق', () {
    // الألف المُقصّرة (U+0670) تُحذف، ثم تغطي المسافة البسيطة في المطابقة.
    final fromMushaf = ArabicNormalizer.normalize(
      'ࡴ۬لْحَمْدُ لِلهِ رَبِّ ࡴ۬لْعَٰلَمِينَ (1)',
    );
    final fromSpeech = ArabicNormalizer.normalize('الحمد لله رب العالمين');
    expect(
      ArabicNormalizer.distance(fromMushaf, fromSpeech, 2),
      lessThanOrEqualTo(1),
    );
    expect(
      ArabicNormalizer.normalize('بِسْمِ ࡴ۬للَّهِ ࡴ۬لرَّحْمَٰنِ ࡴ۬لرَّحِيمِ'),
      'بسم الله الرحمن الرحيم',
    );
  });

  test('يكافئ الهمزات والصيغ الإملائية الشائعة', () {
    expect(
      ArabicNormalizer.normalize('إِيَّاكَ نَعۡبُدُ وَإِيَّاكَ نَسۡتَعِینُ'),
      ArabicNormalizer.normalize('اياك نعبد واياك نستعين'),
    );
    expect(ArabicNormalizer.words('بسم الله الرحمن الرحيم').length, 4);
  });

  test('مسافة التحرير تتجاهل خطأً بسيطاً', () {
    expect(ArabicNormalizer.distance('الرحمن', 'الرحمان', 2), lessThanOrEqualTo(2));
  });
}
