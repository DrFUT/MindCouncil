import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/settings/update_page.dart';
import 'package:mind_council/features/shell/app_shell.dart';
import 'package:mind_council/services/apk_bridge.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/update_preferences.dart';
import 'package:mind_council/services/update_service.dart';
import 'package:mind_council/theme/app_theme.dart';

class MindCouncilApp extends StatefulWidget {
  const MindCouncilApp({
    super.key,
    required this.controller,
    this.updateService,
  });

  final CouncilController controller;

  /// 启动检查用的更新服务。
  ///
  /// 为空表示**不做启动检查**——测试与不需要网络的场景走这条路，
  /// 避免每次 pump App 都打一次网络。生产环境由 `main.dart` 注入。
  final UpdateService? updateService;

  @override
  State<MindCouncilApp> createState() => _MindCouncilAppState();
}

class _MindCouncilAppState extends State<MindCouncilApp> {
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final UpdateService? service = widget.updateService;
    if (service == null) return;
    // 启动检查只做一次，且在首帧之后：不阻塞启动、不影响会议记录加载。
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkOnce(service));
  }

  /// 启动自检：受「自动检查」开关与 12 小时频率限制约束，只查清单不下载。
  ///
  /// 失败一律静默——网络不可用不应该在用户一打开 App 时弹错误。
  Future<void> _checkOnce(UpdateService service) async {
    final UpdatePreferences prefs = UpdatePreferences();
    try {
      if (!await prefs.autoCheckEnabled()) return;
      final DateTime? last = await prefs.lastCheckAt();
      if (!UpdatePreferences.isAutoCheckDue(last)) return;

      final InstalledAppInfo info = await service.bridge.installedInfo();
      final UpdateCheckResult result = await service.checkForUpdate(
        currentVersionCode: info.versionCode,
        deviceSdkInt: info.sdkInt,
      );
      await prefs.recordCheck(DateTime.now());
      if (!mounted || !result.hasUpdate) return;

      final String version = result.manifest!.versionName;
      _messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('发现新版本 v$version'),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(label: '查看', onPressed: _openUpdatePage),
          ),
        );
    } catch (_) {
      // 启动检查失败不影响 App 的其它功能，也不打扰用户。
    }
  }

  void _openUpdatePage() {
    _navigatorKey.currentState?.push<void>(
      MaterialPageRoute<void>(builder: (_) => const UpdatePage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = buildMindCouncilTheme();
    return CouncilScope(
      controller: widget.controller,
      child: MaterialApp(
        title: '${AppConstants.appName} ${AppConstants.appNameEn}',
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        scaffoldMessengerKey: _messengerKey,
        navigatorKey: _navigatorKey,
        home: const AppShell(),
      ),
    );
  }
}
