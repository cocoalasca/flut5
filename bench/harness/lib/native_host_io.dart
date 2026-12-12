import 'dart:io';

/// The settings of a native run, written like a web page's query string.
Map<String, String> readNativeSettings() =>
    Uri.splitQueryString(Platform.environment['BENCH_SETTINGS'] ?? '');

/// Saves a result where the runner asked for it. `false` when it didn't, and
/// the result has to be printed.
bool writeNativeResult(String fileName, List<int> bytes) {
  final folder = Platform.environment['BENCH_RESULTS'];
  if (folder == null) return false;
  File('$folder/$fileName').writeAsBytesSync(bytes);
  return true;
}

void exitNativeApp() => exit(0);
