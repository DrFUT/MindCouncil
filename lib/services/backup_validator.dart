import 'dart:convert';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/backup_manifest.dart';

/// 载荷校验问题码。分「致命」与「警告」两级：
/// * 致命 = 数据自相矛盾或被拼装过，拒绝导入；
/// * 警告 = 历史引用缺失（议员被删过），照常导入但不静默。
enum BackupValidationCode {
  payloadNotJson('解密后的内容不是 JSON'),
  payloadNotObject('解密后的内容不是 JSON 对象'),
  jsonTooDeep('备份内容嵌套过深'),
  stateMissing('备份内缺少主状态'),
  stateNotObject('主状态不是 JSON 对象'),
  payloadVersionUnsupported('备份内的数据版本不受支持'),
  schemaVersionMismatch('备份头与载荷的数据版本不一致'),
  seededFalse('备份声明自己不是完整数据（seeded = false）'),
  membersEmpty('备份内没有任何议员，恢复后会被重新播种覆盖'),
  containerNotList('记录容器不是数组'),
  containerTooLarge('记录条数超出上限'),
  itemNotObject('记录条目不是 JSON 对象'),
  countsMismatch('记录条数与备份头声明不一致'),
  duplicateMemberId('议员 id 重复'),
  duplicateExpertId('专家 id 重复'),
  duplicateCommitteeId('委员会 id 重复'),
  duplicateSessionId('会议 id 重复'),
  duplicateSpeechId('同一会议内发言 id 重复'),
  duplicateDecisionId('决议 id 重复'),
  duplicateProposalId('提案 id 重复'),
  voteSpeechMissing('表决引用了本会议内不存在的发言'),
  voteMemberMissing('表决来自已不存在的议员'),
  speakerMissing('发言来自已不存在的讲者'),
  decisionSessionMissing('决议引用了不存在的会议'),
  proposalSessionMissing('提案引用了不存在的会议'),
  participantMissing('会议参与者已不存在'),
  expertMissing('会议专家已不存在'),
  committeeMissing('会议委员会已不存在'),
  artIdInvalid('形象标识不是合法值'),
  aiConfigNotObject('模型配置不是 JSON 对象');

  const BackupValidationCode(this.message);

  final String message;
}

class BackupValidationIssue {
  const BackupValidationIssue(this.code, {this.fatal = true, this.detail});

  final BackupValidationCode code;
  final bool fatal;
  final String? detail;

  String get message =>
      detail == null ? code.message : '${code.message}（$detail）';

  @override
  String toString() =>
      'BackupValidationIssue(${code.name}${fatal ? '' : ', warn'})';
}

/// 校验结果：通过的载荷会被解析成 [AppState]，未通过则只有问题列表。
class BackupValidationResult {
  BackupValidationResult({
    required this.issues,
    required this.counts,
    this.state,
    this.aiConfig,
  });

  final List<BackupValidationIssue> issues;
  final BackupCounts counts;
  final AppState? state;
  final Map<String, dynamic>? aiConfig;

  List<BackupValidationIssue> get fatalIssues =>
      issues.where((BackupValidationIssue i) => i.fatal).toList();

  List<BackupValidationIssue> get warnings =>
      issues.where((BackupValidationIssue i) => !i.fatal).toList();

  bool get isValid => fatalIssues.isEmpty && state != null;

  String get summary => fatalIssues.isEmpty
      ? '校验通过'
      : fatalIssues.map((BackupValidationIssue i) => i.message).join('；');
}

/// 保留字：这些 `speakerId` 不是真实议员/专家，而是程序内置角色。
/// 校验引用完整性时必须排除，否则所有模拟会议都会被判成「引用了不存在的议员」。
const Set<String> _reservedSpeakerIds = <String>{'chair', 'user', 'core'};

/// `artId` 会被拼进 `assets/mindlings/{artId}_{state}.png`，
/// 因此只允许字母数字下划线——`../`、`/`、`.` 一律不可能通过。
final RegExp _artIdPattern = RegExp(r'^[A-Za-z0-9_]{1,32}$');

/// 解密后的载荷校验器。
///
/// 只做校验与解析，不写盘、不改任何状态——这样导入流程可以先「预览」再「确认」，
/// 用户在真正覆盖数据之前就能看到里面有多少场会议、有哪些警告。
class BackupValidator {
  const BackupValidator();

  /// [payloadBytes] 是解密后的 UTF-8 JSON 字节；
  /// [manifest] 是备份头，用于交叉核对条数与数据版本（防止「头里写 12 场、
  /// 载荷只有 3 场」这种拼装攻击）。
  BackupValidationResult validate({
    required List<int> payloadBytes,
    required BackupManifest manifest,
  }) {
    final List<BackupValidationIssue> issues = <BackupValidationIssue>[];

    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(payloadBytes));
    } on Object {
      return BackupValidationResult(
        issues: const <BackupValidationIssue>[
          BackupValidationIssue(BackupValidationCode.payloadNotJson),
        ],
        counts: const BackupCounts(),
      );
    }

    if (decoded is! Map) {
      return BackupValidationResult(
        issues: const <BackupValidationIssue>[
          BackupValidationIssue(BackupValidationCode.payloadNotObject),
        ],
        counts: const BackupCounts(),
      );
    }
    final Map<String, dynamic> payload = Map<String, dynamic>.from(decoded);

    if (_depthOf(payload) > BackupConfig.maxJsonDepth) {
      return BackupValidationResult(
        issues: const <BackupValidationIssue>[
          BackupValidationIssue(BackupValidationCode.jsonTooDeep),
        ],
        counts: const BackupCounts(),
      );
    }

    final Object? rawState = payload['state'];
    if (rawState == null) {
      return BackupValidationResult(
        issues: const <BackupValidationIssue>[
          BackupValidationIssue(BackupValidationCode.stateMissing),
        ],
        counts: const BackupCounts(),
      );
    }
    if (rawState is! Map) {
      return BackupValidationResult(
        issues: const <BackupValidationIssue>[
          BackupValidationIssue(BackupValidationCode.stateNotObject),
        ],
        counts: const BackupCounts(),
      );
    }
    final Map<String, dynamic> stateJson = Map<String, dynamic>.from(rawState);

    // ── 数据结构版本：载荷自述 与 备份头声明 必须一致且不超前 ──────
    final int schemaVersion =
        stateJson['schemaVersion'] is int ? stateJson['schemaVersion'] as int : 0;
    if (schemaVersion < 1) {
      issues.add(
        const BackupValidationIssue(
          BackupValidationCode.payloadVersionUnsupported,
          detail: 'schemaVersion 缺失',
        ),
      );
    } else if (schemaVersion > AppConstants.schemaVersion) {
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.payloadVersionUnsupported,
          detail: '载荷为 v$schemaVersion，本版本最高 v${AppConstants.schemaVersion}',
        ),
      );
    } else if (schemaVersion != manifest.dataSchemaVersion) {
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.schemaVersionMismatch,
          detail: '备份头声明 v${manifest.dataSchemaVersion}，载荷实际 v$schemaVersion',
        ),
      );
    }

    // ── 播种标记：v0.4.0 最关键的一条 ──────────────────────
    // 状态若 seeded=false 或 members 为空，下次冷启动 CouncilController.init()
    // 会直接重新播种，把刚导入的会议全冲掉。宁可拒绝导入，也不能让用户
    // 看到「导入成功，但会议都没了」。
    if (stateJson['seeded'] != true) {
      issues.add(const BackupValidationIssue(BackupValidationCode.seededFalse));
    }

    // ── 容器结构 ─────────────────────────────────────────
    final List<Map<String, dynamic>> members =
        _container(stateJson['members'], 'members', issues) ??
        const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> experts =
        _container(stateJson['experts'], 'experts', issues) ??
        const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> committees =
        _container(stateJson['committees'], 'committees', issues) ??
        const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> sessions =
        _container(stateJson['sessions'], 'sessions', issues) ??
        const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> proposals =
        _container(stateJson['proposals'], 'proposals', issues) ??
        const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> decisions =
        _container(stateJson['decisions'], 'decisions', issues) ??
        const <Map<String, dynamic>>[];

    if (members.isEmpty) {
      issues.add(const BackupValidationIssue(BackupValidationCode.membersEmpty));
    }

    // ── id 唯一性 ────────────────────────────────────────
    final Set<String> memberIds = _uniqueIds(
      members,
      BackupValidationCode.duplicateMemberId,
      issues,
    );
    final Set<String> expertIds = _uniqueIds(
      experts,
      BackupValidationCode.duplicateExpertId,
      issues,
    );
    final Set<String> committeeIds = _uniqueIds(
      committees,
      BackupValidationCode.duplicateCommitteeId,
      issues,
    );
    final Set<String> sessionIds = _uniqueIds(
      sessions,
      BackupValidationCode.duplicateSessionId,
      issues,
    );
    _uniqueIds(
      decisions,
      BackupValidationCode.duplicateDecisionId,
      issues,
    );
    _uniqueIds(
      proposals,
      BackupValidationCode.duplicateProposalId,
      issues,
    );

    // ── 会议内部：发言 / 表决 ────────────────────────────
    int speechTotal = 0;
    int voteTotal = 0;
    for (final Map<String, dynamic> session in sessions) {
      final String label = session['id']?.toString() ?? '(未知会议)';

      final List<Map<String, dynamic>> speeches =
          _container(session['speeches'], 'speeches', issues, allowNull: true) ??
          const <Map<String, dynamic>>[];
      final Set<String> speechIds = _uniqueIds(
        speeches,
        BackupValidationCode.duplicateSpeechId,
        issues,
        scope: label,
      );
      speechTotal += speeches.length;

      final List<Map<String, dynamic>> votes =
          _container(session['votes'], 'votes', issues, allowNull: true) ??
          const <Map<String, dynamic>>[];
      voteTotal += votes.length;

      for (final Map<String, dynamic> vote in votes) {
        final String speechId = vote['speechId']?.toString() ?? '';
        if (speechId.isEmpty || !speechIds.contains(speechId)) {
          // 表决找不到对应发言 = 数据自相矛盾，致命。
          issues.add(
            BackupValidationIssue(
              BackupValidationCode.voteSpeechMissing,
              detail: '会议 $label 的表决指向发言 '
                  '${speechId.isEmpty ? '(空)' : speechId}',
            ),
          );
        }
        final String memberId = vote['memberId']?.toString() ?? '';
        if (memberId.isNotEmpty && !memberIds.contains(memberId)) {
          // 议员被删过属历史事实，告警即可：表决卡仍显示当时记录的姓名。
          issues.add(
            BackupValidationIssue(
              BackupValidationCode.voteMemberMissing,
              fatal: false,
              detail: '会议 $label 的表决来自 $memberId（该议员已不存在）',
            ),
          );
        }
        _checkArtId(vote['artId'], issues, '会议 $label 的表决');
      }

      for (final Map<String, dynamic> speech in speeches) {
        final String speakerId = speech['speakerId']?.toString() ?? '';
        if (speakerId.isNotEmpty &&
            !_reservedSpeakerIds.contains(speakerId) &&
            !memberIds.contains(speakerId) &&
            !expertIds.contains(speakerId)) {
          issues.add(
            BackupValidationIssue(
              BackupValidationCode.speakerMissing,
              fatal: false,
              detail: '会议 $label 的发言来自 $speakerId（该讲者已不存在）',
            ),
          );
        }
        _checkArtId(speech['artId'], issues, '会议 $label 的发言');
      }

      _warnMissingIds(
        session['participantIds'],
        memberIds,
        BackupValidationCode.participantMissing,
        issues,
        '会议 $label 的参与者',
      );
      _warnMissingIds(
        session['expertIds'],
        expertIds,
        BackupValidationCode.expertMissing,
        issues,
        '会议 $label 的专家',
      );
      _warnMissingIds(
        session['committeeIds'],
        committeeIds,
        BackupValidationCode.committeeMissing,
        issues,
        '会议 $label 的委员会',
      );
    }

    for (final Map<String, dynamic> member in members) {
      _checkArtId(member['artId'], issues, '议员 ${member['id']}');
    }

    // ── 跨容器引用 ───────────────────────────────────────
    // R4/R5/R6 由程序在同一事务内写入，正常数据不可能断；
    // 断了说明备份被篡改或拼装过，必须拒绝而不是「尽力修复」。
    for (final Map<String, dynamic> decision in decisions) {
      final String sessionId = decision['sessionId']?.toString() ?? '';
      if (sessionId.isEmpty || !sessionIds.contains(sessionId)) {
        issues.add(
          BackupValidationIssue(
            BackupValidationCode.decisionSessionMissing,
            detail: '决议 ${decision['id']} → 会议 '
                '${sessionId.isEmpty ? '(空)' : sessionId}',
          ),
        );
      }
    }
    for (final Map<String, dynamic> proposal in proposals) {
      final String sessionId = proposal['sessionId']?.toString() ?? '';
      if (sessionId.isEmpty) continue;
      if (!sessionIds.contains(sessionId)) {
        issues.add(
          BackupValidationIssue(
            BackupValidationCode.proposalSessionMissing,
            detail: '提案 ${proposal['id']} → 会议 $sessionId',
          ),
        );
      }
    }

    // ── 条数交叉核对 ─────────────────────────────────────
    final BackupCounts actual = BackupCounts(
      members: members.length,
      experts: experts.length,
      committees: committees.length,
      sessions: sessions.length,
      speeches: speechTotal,
      votes: voteTotal,
      proposals: proposals.length,
      decisions: decisions.length,
    );
    if (actual != manifest.counts) {
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.countsMismatch,
          detail: '备份头 ${manifest.counts.sessions} 场 / '
              '${manifest.counts.speeches} 条发言 / ${manifest.counts.votes} 份表决，'
              '载荷实际 ${actual.sessions} / ${actual.speeches} / ${actual.votes}',
        ),
      );
    }

    // ── 模型配置（非敏感，可选） ──────────────────────────
    Map<String, dynamic>? aiConfig;
    final Object? rawAiConfig = payload['aiConfig'];
    if (rawAiConfig is Map) {
      aiConfig = Map<String, dynamic>.from(rawAiConfig);
    } else if (rawAiConfig != null) {
      issues.add(
        const BackupValidationIssue(
          BackupValidationCode.aiConfigNotObject,
          fatal: false,
        ),
      );
    }

    if (issues.any((BackupValidationIssue i) => i.fatal)) {
      return BackupValidationResult(issues: issues, counts: actual);
    }

    // ── 结构解析：真正能构造出 AppState 才算通过 ──────────
    AppState? state;
    try {
      state = AppState.fromJson(stateJson);
    } on Object catch (error) {
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.stateNotObject,
          detail: '主状态无法解析：$error',
        ),
      );
    }

    return BackupValidationResult(
      issues: issues,
      counts: actual,
      state: state,
      aiConfig: aiConfig,
    );
  }

  List<Map<String, dynamic>>? _container(
    Object? raw,
    String field,
    List<BackupValidationIssue> issues, {
    bool allowNull = false,
  }) {
    if (raw == null) {
      if (allowNull) return null;
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.containerNotList,
          detail: '$field 缺失',
        ),
      );
      return null;
    }
    if (raw is! List) {
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.containerNotList,
          detail: field,
        ),
      );
      return null;
    }
    if (raw.length > BackupConfig.maxRecordsPerContainer) {
      issues.add(
        BackupValidationIssue(
          BackupValidationCode.containerTooLarge,
          detail: '$field 有 ${raw.length} 条',
        ),
      );
      return null;
    }
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final Object? item in raw) {
      if (item is! Map) {
        issues.add(
          BackupValidationIssue(
            BackupValidationCode.itemNotObject,
            detail: field,
          ),
        );
        return null;
      }
      out.add(Map<String, dynamic>.from(item));
    }
    return out;
  }

  Set<String> _uniqueIds(
    List<Map<String, dynamic>> items,
    BackupValidationCode code,
    List<BackupValidationIssue> issues, {
    String? scope,
  }) {
    final Set<String> ids = <String>{};
    for (final Map<String, dynamic> item in items) {
      final String id = item['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      if (!ids.add(id)) {
        issues.add(
          BackupValidationIssue(
            code,
            detail: scope == null ? id : '$scope 内 $id',
          ),
        );
      }
    }
    return ids;
  }

  void _checkArtId(
    Object? raw,
    List<BackupValidationIssue> issues,
    String label,
  ) {
    final String artId = raw?.toString() ?? '';
    if (artId.isEmpty) return;
    if (_artIdPattern.hasMatch(artId)) return;
    issues.add(
      BackupValidationIssue(
        BackupValidationCode.artIdInvalid,
        detail: '$label 的形象标识「$artId」非法',
      ),
    );
  }

  void _warnMissingIds(
    Object? raw,
    Set<String> known,
    BackupValidationCode code,
    List<BackupValidationIssue> issues,
    String label,
  ) {
    if (raw is! List) return;
    for (final Object? value in raw) {
      final String id = value?.toString() ?? '';
      if (id.isEmpty || known.contains(id)) continue;
      issues.add(
        BackupValidationIssue(
          code,
          fatal: false,
          detail: '$label 中 $id 已不存在',
        ),
      );
    }
  }

  /// 迭代计算嵌套深度，避免递归在恶意深层 JSON 上爆栈。
  int _depthOf(Object? value) {
    int maxDepth = 0;
    final List<(Object?, int)> queue = <(Object?, int)>[(value, 1)];
    int guard = 0;
    while (queue.isNotEmpty) {
      final (Object?, int) pair = queue.removeLast();
      final Object? node = pair.$1;
      final int depth = pair.$2;
      if (depth > maxDepth) maxDepth = depth;
      if (maxDepth > BackupConfig.maxJsonDepth) return maxDepth;
      if (++guard > 500000) return BackupConfig.maxJsonDepth + 1;
      if (node is Map) {
        for (final Object? child in node.values) {
          queue.add((child, depth + 1));
        }
      } else if (node is List) {
        for (final Object? child in node) {
          queue.add((child, depth + 1));
        }
      }
    }
    return maxDepth;
  }
}
