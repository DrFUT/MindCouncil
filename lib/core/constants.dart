/// 全局常量：版本、存储键、权力边界与议事引擎标识。
///
/// 默认引擎为本地模拟脚本；用户显式配置 OpenAI-compatible 模型并切换后
/// 才会调用真实大模型。两种引擎都必须在界面上明确标注，避免误导用户。
class AppConstants {
  static const String appName = '主脑议会';
  static const String appNameEn = 'Mind Council';
  /// v0.5.2 只是圆桌议会界面的版本标记，数据层未变（schemaVersion 仍为 2）。
  static const String version = '0.5.2';
  // v0.2.1 新增的 votes 是可选字段，旧记录缺字段时读为空列表即可兼容，
  // 无需数据迁移，因此存储键与 schemaVersion 都不变；v0.3.0 只增加更新器，
  // 不触碰会议记录结构；v0.4.0 只增加「加密备份」，备份是额外产物、
  // 不改动已落盘的 AppState 结构，因此 schemaVersion 继续为 2。
  static const int schemaVersion = 2;

  /// 保持 v1 键名不变：v0.1.0 用户升级后，历史会议、裁定与议员资料无损恢复。
  static const String storageKey = 'mind_council.state.v1';

  /// 非敏感的模型配置（绝不包含 API Key）。
  static const String aiConfigKey = 'mind_council.ai_config.v2';

  /// API Key 在 Android 安全存储中的键。
  static const String apiKeySecureKey = 'mind_council.api_key.v2';

  static const String simulationLabel = '模拟议事 · 本地脚本，未调用真实 AI';
  static const String simulationShort = '模拟议事';

  static const String realAiLabel = '真实 AI 议事 · 已调用大模型';
  static const String realAiShort = '真实 AI';
  static const String aiDisclosure =
      '议事内容由大语言模型生成，未经外部事实核查，可能不准确；议员立场只是模型生成的观点，不代表客观事实。';
  static const String realVoteDisclaimer =
      'AI 议员的立场是模型生成的观点，不代表客观事实，也不构成统计意义上的投票结果。';

  static const String powerBoundary =
      '议会只提供建议，最终决定权始终属于你。原型不会自动付款、发送消息或执行任何现实操作。';

  static const String acceptanceNotice =
      '接受建议仅代表你认可这项建议，不代表系统已执行或将要执行任何现实操作。事件仍由你自行决定是否落实。';

  static const String voteDisclaimer = '议员立场由本地脚本模拟，不代表客观事实，也不构成统计意义上的投票结果。';
}
