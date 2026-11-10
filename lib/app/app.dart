import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/shell/app_shell.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_theme.dart';

class MindCouncilApp extends StatelessWidget {
  const MindCouncilApp({super.key, required this.controller});

  final CouncilController controller;

  @override
  Widget build(BuildContext context) {
    final theme = buildMindCouncilTheme();
    return CouncilScope(
      controller: controller,
      child: MaterialApp(
        title: '${AppConstants.appName} ${AppConstants.appNameEn}',
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        home: const AppShell(),
      ),
    );
  }
}
