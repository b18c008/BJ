bool get supported => false;
String get platformName => '';
Future<Map<String, dynamic>> latest() async => <String, dynamic>{};
Future<String> download(
  String version,
  String name,
  String hash,
  int size,
  void Function(double) progress,
) async => throw UnsupportedError('Unsupported platform');
Future<String> install(String path) async =>
    throw UnsupportedError('Unsupported platform');
