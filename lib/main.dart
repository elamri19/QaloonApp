import 'package:flutter/material.dart';

import 'app.dart';
import 'services/prefs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPrefs.init();
  runApp(const TarseekhApp());
}
