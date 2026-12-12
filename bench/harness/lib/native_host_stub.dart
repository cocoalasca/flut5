// The web side of `native_host_io.dart`: settings come with the page's
// address, results go to its console.

Map<String, String> readNativeSettings() => const {};

bool writeNativeResult(String fileName, List<int> bytes) => false;

void exitNativeApp() {}
