import 'package:flutter/material.dart';

import 'package:mind_council/app/app.dart';
import 'package:mind_council/services/council_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = CouncilController();
  // 先恢复本地数据再渲染，保证重启后首页立刻显示历史会议、裁定与模式。
  await controller.init();
  runApp(MindCouncilApp(controller: controller));
}
