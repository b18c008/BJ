import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'update_platform.dart' as platform;

const _build = int.fromEnvironment('BJ_BUILD', defaultValue: 0);
const _version = String.fromEnvironment('BJ_VERSION', defaultValue: 'dev');

class BjUpdateButton extends StatefulWidget {
  const BjUpdateButton({super.key});

  @override
  State<BjUpdateButton> createState() => _BjUpdateButtonState();
}

class _BjUpdateButtonState extends State<BjUpdateButton>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _busy = false;
  int? _shown;
  DateTime? _lastCheck;
  bool get _enabled => kReleaseMode && platform.supported && _build > 0;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_check());
    });
    _timer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (mounted) unawaited(_check());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_enabled) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        (_lastCheck == null ||
            DateTime.now().difference(_lastCheck!) >
                const Duration(minutes: 1))) {
      unawaited(_check());
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _check({bool manual = false}) async {
    if (!_enabled || _busy || !mounted) return;
    if (!manual &&
        (ModalRoute.of(context)?.isCurrent != true ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed)) {
      return;
    }
    setState(() => _busy = true);
    _lastCheck = DateTime.now();
    try {
      final manifest = await platform.latest();
      final version = manifest['version'];
      final build = manifest['build'];
      if (manifest['schema'] != 1 ||
          version is! String ||
          !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version) ||
          build is! int ||
          build <= 0) {
        throw const FormatException('Invalid update manifest');
      }
      if (!mounted) return;
      if (build <= _build) {
        if (manual) _message('目前已是最新版本 V$_version');
        return;
      }
      final files = manifest['files'];
      if (files is! Map) throw const FormatException('Missing files');
      final asset = files[platform.platformName];
      if (asset is! Map ||
          asset['name'] is! String ||
          asset['sha256'] is! String ||
          asset['size'] is! int) {
        throw const FormatException('Invalid asset');
      }
      if (!manual &&
          (_shown == build ||
              ModalRoute.of(context)?.isCurrent != true ||
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed)) {
        return;
      }
      _shown = build;
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('發現新版 V$version'),
          content: Text(
            '目前：V$_version（$_build）\n新版：V$version（$build）\n\n'
            '請先儲存筆記。Windows 版會關閉後自動安裝並重新開啟；'
            'Android 需要允許此來源並確認安裝。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('稍後'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('下載並更新'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      final progress = ValueNotifier<double>(0);
      final navigator = Navigator.of(context, rootNavigator: true);
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('正在下載並驗證更新'),
            content: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (_, value, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: value),
                  const SizedBox(height: 12),
                  Text('${(value * 100).round()}%'),
                ],
              ),
            ),
          ),
        ),
      );
      unawaited(navigator.push(route));
      String path;
      try {
        path = await platform.download(
          version,
          asset['name'] as String,
          asset['sha256'] as String,
          asset['size'] as int,
          (v) => progress.value = v,
        );
      } finally {
        if (navigator.mounted && route.isActive) navigator.removeRoute(route);
        // Wait until the dialog is no longer using the notifier.
        await route.completed;
        progress.dispose();
      }
      if (!mounted) return;
      final result = await platform.install(path);
      if (result == 'permission') {
        _message('請允許此來源安裝，返回後按右上角「檢查更新」再次安裝。');
      } else {
        _message('已開啟安裝程式，請完成更新。');
      }
    } catch (_) {
      if (manual || _shown != null) {
        _message('無法完成更新，請確認網路或稍後重試。原版資料不會因此刪除。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    return IconButton(
      tooltip: '檢查更新（V$_version）',
      onPressed: _busy ? null : () => unawaited(_check(manual: true)),
      icon: const Icon(Icons.system_update_alt),
    );
  }
}
