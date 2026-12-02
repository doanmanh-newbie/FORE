/// Mã màn nguồn của câu trả lời (khớp `SourceCode` của Edge Function owner-assistant).
enum AssistantSourceCode {
  tongQuan('tong_quan'),
  doiSoat('doi_soat'),
  thucDon('thuc_don'),
  kho('kho'),
  khoHaoHut('kho_hao_hut'),
  khoNguyenLieu('kho_nguyen_lieu'),
  khoTuan('kho_tuan'),
  nhanVien('nhan_vien'),
  nhatKy('nhat_ky');

  const AssistantSourceCode(this.wire);
  final String wire;

  static AssistantSourceCode? fromWire(Object? value) {
    for (final code in values) {
      if (code.wire == value) return code;
    }
    return null;
  }
}

class AssistantSource {
  const AssistantSource({required this.code, required this.label});
  final AssistantSourceCode code;
  final String label;
}

class AssistantFact {
  const AssistantFact({required this.label, required this.value});
  final String label;
  final String value;
}

class AssistantReply {
  const AssistantReply({
    required this.answer,
    required this.sources,
    required this.facts,
    required this.verified,
  });

  /// Nguồn có mã lạ bị bỏ (nút Mở không hiện), câu trả lời vẫn hiện.
  factory AssistantReply.fromJson(Map<String, dynamic> json) {
    final sources = <AssistantSource>[];
    for (final row in (json['sources'] as List<dynamic>? ?? const [])) {
      if (row is! Map) continue;
      final code = AssistantSourceCode.fromWire(row['code']);
      if (code == null) continue;
      sources.add(AssistantSource(code: code, label: '${row['label'] ?? ''}'));
    }
    final facts = (json['facts'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .where((row) => row['label'] is String && row['value'] is String)
        .map((row) => AssistantFact(
            label: row['label'] as String, value: row['value'] as String))
        .toList(growable: false);
    return AssistantReply(
      answer: '${json['answer'] ?? ''}',
      sources: List.unmodifiable(sources),
      facts: facts,
      verified: json['verified'] == true,
    );
  }

  final String answer;
  final List<AssistantSource> sources;
  final List<AssistantFact> facts;
  final bool verified;
}

/// Một lượt trong hội thoại: câu của chủ quán, hoặc câu trả lời của trợ lý.
class AssistantTurn {
  const AssistantTurn({required this.fromUser, required this.text, this.reply});
  final bool fromUser;
  final String text;
  final AssistantReply? reply;
}

/// Lỗi trợ lý đã đổi sang câu tiếng Việt hiển thị được.
class AssistantFailure implements Exception {
  const AssistantFailure(this.code, this.message);
  final String code;
  final String message;

  static const messages = <String, String>{
    'QUOTA_EXCEEDED': 'Hôm nay quán đã dùng hết lượt hỏi, mai hỏi tiếp nhé.',
    'AI_BUSY': 'Trợ lý đang bận, thử lại sau ít phút.',
    'AI_UNAVAILABLE':
        'Trợ lý tạm ngưng, các phần khác của app vẫn dùng bình thường.',
    'OWNER_ONLY': 'Chỉ chủ quán dùng được trợ lý.',
    'NETWORK': 'Không có kết nối mạng.',
  };

  factory AssistantFailure.fromCode(String code) =>
      AssistantFailure(code, messages[code] ?? messages['AI_UNAVAILABLE']!);

  @override
  String toString() => 'AssistantFailure($code)';
}
