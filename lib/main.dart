import 'package:flutter/material.dart';

import 'package:mind_council/app/app.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = CouncilController();
  // 先恢复本地数据再渲染，保证重启后首页立刻显示历史会议、裁定与模式。
  await controller.init();
  // 启动检查只在生产入口注入：受「自动检查」开关与 12 小时频率限制约束，
  // 只查清单不下载，失败静默，不影响 App 正常使用。
  runApp(
    MindCouncilApp(controller: controller, updateService: UpdateService()),
  );
}
