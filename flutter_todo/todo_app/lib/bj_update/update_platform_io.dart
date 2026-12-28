import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const _repo = 'https://github.com/b18c008/BJ/releases';
const _allowedHosts = {
  'github.com',
  'release-assets.githubusercontent.com',
  'objects.githubusercontent.com',
  'github-releases.githubusercontent.com',
};
const _channel = MethodChannel('bj/update');
const _timeout = Duration(seconds: 40);
bool get supported => Platform.isWindows || Platform.isAndroid;
String get platformName => Platform.isWindows ? 'windows' : 'android';

Future<HttpClientResponse> _get(HttpClient client, Uri url) async {
  for (var i = 0; i < 8; i++) {
    if (url.scheme != 'https' ||
        !_allowedHosts.contains(url.host) ||
        url.userInfo.isNotEmpty ||
        url.port != 443) {
      throw StateError('Unexpected download server');
    }
    final request = await client.getUrl(url).timeout(_timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, 'BulletJournal-Updater');
    final response = await request.close().timeout(_timeout);
    if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null) throw StateError('Missing redirect');
      await response.drain<void>().timeout(_timeout);
      url = url.resolve(location);
      continue;
    }
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    return response;
  }
  throw StateError('Too many redirects');
}

Future<Map<String, dynamic>> latest() async {
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    final response = await _get(
      client,
      Uri.parse('$_repo/latest/download/update.json'),
    );
    final bytes = <int>[];
    await for (final block in response.timeout(_timeout)) {
      bytes.addAll(block);
      if (bytes.length > 65536) throw StateError('Manifest too large');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) throw StateError('Invalid manifest');
    return decoded;
  } finally {
    client.close(force: true);
  }
}

Future<String> _digest(File f) async =>
    (await sha256.bind(f.openRead()).first).toString();

Future<String> download(
  String version,
  String name,
  String hash,
  int size,
  void Function(double) progress,
) async {
  if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version) ||
      !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash) ||
      size <= 0 ||
      size > 1073741824 ||
      name !=
          (Platform.isWindows
              ? 'BulletJournal-Windows-Setup.exe'
              : 'BulletJournal-Android.apk')) {
    throw StateError('Invalid asset information');
  }
  final temp = await getTemporaryDirectory();
  final dir = await Directory('${temp.path}${Platform.pathSeparator}bj_updates')
      .create(recursive: true);
  final file = File('${dir.path}${Platform.pathSeparator}v$version-$name');
  if (await file.exists() &&
      await file.length() == size &&
      await _digest(file) == hash.toLowerCase()) {
    progress(1);
    return file.path;
  }
  if (await file.exists()) await file.delete();
  final part = File('${file.path}.part');
  final client = HttpClient()..connectionTimeout = _timeout;
  IOSink? sink;
  try {
    final response = await _get(
      client,
      Uri.parse('$_repo/download/v$version/$name'),
    );
    sink = part.openWrite();
    var received = 0;
    await for (final block in response.timeout(_timeout)) {
      received += block.length;
      if (received > size) throw StateError('Download exceeds expected size');
      sink.add(block);
      await sink.flush();
      progress(received / size);
    }
    await sink.close();
    sink = null;
    if (received != size || await _digest(part) != hash.toLowerCase()) {
      throw StateError('SHA-256 or size mismatch');
    }
    await part.rename(file.path);
    return file.path;
  } finally {
    client.close(force: true);
    if (sink != null) await sink.close();
    if (await part.exists()) await part.delete();
  }
}

Future<String> install(String path) async {
  if (Platform.isWindows) {
    // The user already approved the update. The journal is not editable
    // during download. Inno Setup performs the in-place installation.
    await Process.start(path, [
      '/SP-',
      '/SILENT',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
  if (Platform.isAndroid) {
    return await _channel.invokeMethod<String>('install', {'path': path}) ??
        'unknown';
  }
  throw UnsupportedError('Unsupported platform');
}
