import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/services/interfaces.dart';

/// 议员记忆的 Mock 实现：种子摘要 + 本机真实会议记录中的发言。
class MockMemoryService implements MemoryService {
  @override
  String summaryFor(CouncilMember member) => member.memorySummary.isEmpty
      ? '暂无记忆摘要。该议员的记忆将在正式版由 MemoryService 提供。'
      : member.memorySummary;

  @override
  String statusFor(CouncilMember member) =>
      member.active ? '${member.currentStatus} · 可参与议事' : '已暂停 · 不会被自动匹配，也不会发言';

  @override
  List<String> historicalQuotes(
    String memberId,
    List<CouncilSession> sessions,
  ) {
    final quotes = <String>[];
    final ordered = List<CouncilSession>.from(sessions)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    for (final session in ordered) {
      for (final speech in session.speeches) {
        if (speech.speakerId != memberId) continue;
        final text = speech.content.length > 46
            ? '${speech.content.substring(0, 46)}…'
            : speech.content;
        quotes.add('${session.title}｜${speech.phase.label}：$text');
        if (quotes.length >= 5) return quotes;
      }
    }
    return quotes;
  }
}
