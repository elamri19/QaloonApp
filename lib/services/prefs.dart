import 'package:shared_preferences/shared_preferences.dart';

class AppPrefs {
  static SharedPreferences? _instance;

  static Future<void> init() async {
    _instance ??= await SharedPreferences.getInstance();
  }

  static SharedPreferences get _i => _instance!;

  static bool get dark => _i.getBool('dark') ?? false;
  static Future<bool> setDark(bool value) => _i.setBool('dark', value);

  static double get fontSize =>
      (_i.getDouble('font') ?? 28.0).clamp(26.0, 40.0).toDouble();
  static Future<bool> setFontSize(double value) => _i.setDouble('font', value);

  static String get locale => _i.getString('locale') ?? 'ar-TN';
  static Future<bool> setLocale(String value) => _i.setString('locale', value);
}
