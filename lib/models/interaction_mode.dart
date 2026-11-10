/// 三种交互模式。
///
/// 模式是「交互规则」，不是三套独立系统：切换模式只改变当前默认交互方式，
/// 不会修改已有决议、用户数据授权或现实执行权限。
enum InteractionMode { councilor, speaker, commander }

extension InteractionModeX on InteractionMode {
  String get id => name;

  String get label => switch (this) {
    InteractionMode.councilor => '议员模式',
    InteractionMode.speaker => '议长模式',
    InteractionMode.commander => '大统领模式',
  };

  String get shortLabel => switch (this) {
    InteractionMode.councilor => '议员',
    InteractionMode.speaker => '议长',
    InteractionMode.commander => '大统领',
  };

  String get userRole => switch (this) {
    InteractionMode.councilor => '议会成员',
    InteractionMode.speaker => '会议主持人',
    InteractionMode.commander => '最高决策者',
  };

  String get description => switch (this) {
    InteractionMode.councilor =>
      '你作为议会成员参与讨论，可以发表观点、参与辩论并表达倾向。AI 议员不会默认你的观点正确，讨论是平等的。',
    InteractionMode.speaker =>
      '你担任会议主持人，确定议程、控制讨论方向、安排发言；AI 议员发表观点并相互质疑，系统只提供纪要草稿。',
    InteractionMode.commander =>
      '你下达研究、调查与制定方案的任务，议会自主召集议员与委员会，并委派 AI 议长主持，最终由你裁定。',
  };

  /// 会议中「主持者」是谁。
  String get chairLabel => switch (this) {
    InteractionMode.councilor => '轮值议长（模拟）',
    InteractionMode.speaker => '你（议长）',
    InteractionMode.commander => '主脑核心 · 委派议长（模拟）',
  };
}

InteractionMode modeFromId(String? id) {
  for (final m in InteractionMode.values) {
    if (m.id == id) return m;
  }
  return InteractionMode.councilor;
}
