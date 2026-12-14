import 'package:flutter/material.dart';

import 'package:mobile_app/src/rust/api/bisindo_engine.dart';
import 'package:mobile_app/src/rust/frb_generated.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  initBisindoSession(windowSize: 6);
  runApp(const BisindoApp());
}
