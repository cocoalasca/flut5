import 'package:flutter/widgets.dart';

import 'bench_runner_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(BenchRunnerApp(config: BenchConfig.fromEnvironment()));
}
