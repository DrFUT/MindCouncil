import 'package:flutter/widgets.dart';

import 'package:mind_council/services/council_controller.dart';

/// 把状态中心注入整棵组件树。依赖它的页面会在 ChangeNotifier 通知时重建。
class CouncilScope extends InheritedNotifier<CouncilController> {
  const CouncilScope({
    Key? key,
    required CouncilController controller,
    required Widget child,
  }) : super(key: key, notifier: controller, child: child);

  static CouncilController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<CouncilScope>();
    assert(scope != null, 'CouncilScope 未在组件树中找到');
    return scope!.notifier!;
  }
}
