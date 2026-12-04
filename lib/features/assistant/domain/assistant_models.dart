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
  const AssistantSource({
    required this.code,
    required this.label,
    this.target,
  });

  final AssistantSourceCode code;
  final String label;
  final String? target;

  Map<String, dynamic> toJson() => {
        'code': code.wire,
        'label': label,
        if (target != null && target!.isNotEmpty) 'target': target,
      };
}

class AssistantFact {
  const AssistantFact({required this.label, required this.value});
  final String label;
  final String value;

  Map<String, dynamic> toJson() => {'label': label, 'value': value};
}

/// Một dòng của câu trả lời; [code] khác null khi dòng (thường là một bước hướng dẫn) kết thúc bằng
/// mã màn dạng `[[doi_soat]]` để app đặt nút "Mở" ngay tại dòng đó.
class AssistantAnswerLine {
  const AssistantAnswerLine({required this.text, this.code});
  final String text;
  final AssistantSourceCode? code;
}

final RegExp _stepMarker = RegExp(r'\[\[\s*([a-z_]+)\s*\]\]');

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
      final rawTarget = row['target'];
      final target = rawTarget is String && rawTarget.trim().isNotEmpty
          ? rawTarget.trim()
          : null;
      sources.add(AssistantSource(
        code: code,
        label: '${row['label'] ?? ''}',
        target: target,
      ));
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

  /// Câu trả lời không còn mã màn (để sao chép, hiển thị lịch sử).
  String get plainAnswer => answer
      .replaceAll(_stepMarker, '')
      .split('\n')
      .map((line) => line.trimRight())
      .join('\n')
      .trim();

  /// Tách câu trả lời theo dòng; dòng có mã màn hợp lệ mang theo [AssistantAnswerLine.code].
  List<AssistantAnswerLine> get lines =>
      [for (final raw in answer.split('\n')) _parseLine(raw)];

  static AssistantAnswerLine _parseLine(String raw) {
    AssistantSourceCode? code;
    for (final m in _stepMarker.allMatches(raw)) {
      code ??= AssistantSourceCode.fromWire(m.group(1));
    }
    return AssistantAnswerLine(
      text: raw.replaceAll(_stepMarker, '').trimRight(),
      code: code,
    );
  }

  /// Mã màn đã có nút "Mở" ngay trong các bước (không lặp lại ở phần Nguồn cuối thẻ).
  Set<AssistantSourceCode> get inlineCodes => {
        for (final line in lines)
          if (line.code != null) line.code!,
      };

  /// Nguồn của một mã màn (nhãn và target), nếu server trả về.
  AssistantSource? sourceFor(AssistantSourceCode code) {
    for (final s in sources) {
      if (s.code == code) return s;
    }
    return null;
  }

  final List<AssistantFact> facts;
  final bool verified;

  Map<String, dynamic> toJson() => {
        'answer': answer,
        'sources': [for (final s in sources) s.toJson()],
        'facts': [for (final f in facts) f.toJson()],
        'verified': verified,
      };
}

/// Một lượt trong hội thoại: câu của chủ quán, hoặc câu trả lời của trợ lý.
class AssistantTurn {
  const AssistantTurn({required this.fromUser, required this.text, this.reply});

  factory AssistantTurn.fromJson(Map<String, dynamic> json) {
    final fromUser = json['fromUser'] == true;
    final rawReply = json['reply'];
    final reply = !fromUser && rawReply is Map
        ? AssistantReply.fromJson(Map<String, dynamic>.from(rawReply))
        : null;
    return AssistantTurn(
      fromUser: fromUser,
      text: '${json['text'] ?? ''}',
      reply: reply,
    );
  }

  final bool fromUser;
  final String text;
  final AssistantReply? reply;

  Map<String, dynamic> toJson() => {
        'fromUser': fromUser,
        'text': text,
        if (reply != null) 'reply': reply!.toJson(),
      };
}

/// Một đoạn hội thoại Hỏi Fore đã lưu trên thiết bị.
class AssistantConversation {
  const AssistantConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
    required this.turns,
  });

  factory AssistantConversation.fromJson(Map<String, dynamic> json) =>
      AssistantConversation(
        id: '${json['id'] ?? ''}',
        title: '${json['title'] ?? ''}',
        updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        turns: [
          for (final item in (json['turns'] as List<dynamic>? ?? const []))
            if (item is Map)
              AssistantTurn.fromJson(Map<String, dynamic>.from(item)),
        ],
      );

  final String id;
  final String title;
  final DateTime updatedAt;
  final List<AssistantTurn> turns;

  AssistantConversation copyWith({
    String? title,
    DateTime? updatedAt,
    List<AssistantTurn>? turns,
  }) =>
      AssistantConversation(
        id: id,
        title: title ?? this.title,
        updatedAt: updatedAt ?? this.updatedAt,
        turns: turns ?? this.turns,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'updatedAt': updatedAt.toIso8601String(),
        'turns': [for (final t in turns) t.toJson()],
      };
}

class InvoiceOcrLine {
  const InvoiceOcrLine({
    required this.rawName,
    this.ingredientId,
    required this.qty,
    this.unitPrice,
    this.unit,
  });

  factory InvoiceOcrLine.fromJson(Map<String, dynamic> json) => InvoiceOcrLine(
        rawName: '${json['raw_name'] ?? ''}',
        ingredientId: json['ingredient_id'] as String?,
        qty: (json['qty'] as num?)?.toInt() ?? 0,
        unitPrice: (json['unit_price'] as num?)?.toInt(),
        unit: json['unit'] as String?,
      );

  final String rawName;
  final String? ingredientId;
  final int qty;
  final int? unitPrice;
  final String? unit;
}

class InvoiceOcrResult {
  const InvoiceOcrResult({
    this.supplierName,
    this.note,
    this.shippingFee = 0,
    required this.lines,
  });

  factory InvoiceOcrResult.fromJson(Map<String, dynamic> json) =>
      InvoiceOcrResult(
        supplierName: json['supplier_name'] as String?,
        note: json['note'] as String?,
        shippingFee: (json['shipping_fee'] as num?)?.toInt() ?? 0,
        lines: [
          for (final row in (json['lines'] as List<dynamic>? ?? const []))
            if (row is Map)
              InvoiceOcrLine.fromJson(Map<String, dynamic>.from(row)),
        ],
      );

  final String? supplierName;
  final String? note;
  final int shippingFee;
  final List<InvoiceOcrLine> lines;
}

/// Lỗi trợ lý đã đổi sang câu tiếng Việt hiển thị được.
class AssistantFailure implements Exception {
  const AssistantFailure(this.code, this.message);
  final String code;
  final String message;

  static const messages = <String, String>{
    'VIP_REQUIRED': 'Hỏi Fore là tính năng VIP. Nạp VIP 50.000đ để sử dụng.',
    'EMAIL_REQUIRED':
        'Tài khoản đăng nhập bằng số điện thoại chưa có email để dùng VIP.',
    'FORBIDDEN': 'Chỉ quản trị viên mới duyệt được yêu cầu VIP.',
    'INPUT_INVALID': 'Email không hợp lệ.',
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

enum VipRequestStatus {
  none,
  pending,
  approved,
  rejected;

  static VipRequestStatus parse(Object? value) => switch (value) {
        'pending' => VipRequestStatus.pending,
        'approved' => VipRequestStatus.approved,
        'rejected' => VipRequestStatus.rejected,
        _ => VipRequestStatus.none,
      };
}

class AssistantAccessStatus {
  const AssistantAccessStatus({
    required this.allowed,
    this.isAdmin = false,
    this.requestStatus = VipRequestStatus.none,
    this.hasEmail = true,
    this.pendingCount = 0,
  });

  factory AssistantAccessStatus.fromJson(Map<String, dynamic> json) =>
      AssistantAccessStatus(
        allowed: json['allowed'] == true,
        isAdmin: json['is_admin'] == true,
        requestStatus: VipRequestStatus.parse(json['request_status']),
        hasEmail: json['has_email'] != false,
        pendingCount: (json['pending_count'] as num?)?.toInt() ?? 0,
      );

  final bool allowed;
  final bool isAdmin;
  final VipRequestStatus requestStatus;
  final bool hasEmail;
  final int pendingCount;
}

class VipRequestEntry {
  const VipRequestEntry({
    required this.email,
    this.shopName = '',
    this.requesterName = '',
    this.note = '',
    this.status = VipRequestStatus.pending,
    this.updatedAt = '',
  });

  factory VipRequestEntry.fromJson(Map<String, dynamic> json) =>
      VipRequestEntry(
        email: '${json['email'] ?? ''}',
        shopName: '${json['shop_name'] ?? ''}',
        requesterName: '${json['requester_name'] ?? ''}',
        note: '${json['note'] ?? ''}',
        status: VipRequestStatus.parse(json['status']),
        updatedAt: '${json['updated_at'] ?? ''}',
      );

  final String email;
  final String shopName;
  final String requesterName;
  final String note;
  final VipRequestStatus status;
  final String updatedAt;
}

class VipEmailEntry {
  const VipEmailEntry({required this.email, this.note = ''});

  factory VipEmailEntry.fromJson(Map<String, dynamic> json) => VipEmailEntry(
        email: '${json['email'] ?? ''}',
        note: '${json['note'] ?? ''}',
      );

  final String email;
  final String note;
}

class VipAdminOverview {
  const VipAdminOverview({
    required this.requests,
    required this.vips,
    this.dailyLimit = 50,
  });

  factory VipAdminOverview.fromJson(Map<String, dynamic> json) =>
      VipAdminOverview(
        requests: [
          for (final row in (json['requests'] as List<dynamic>? ?? const []))
            if (row is Map)
              VipRequestEntry.fromJson(Map<String, dynamic>.from(row)),
        ],
        vips: [
          for (final row in (json['vips'] as List<dynamic>? ?? const []))
            if (row is Map)
              VipEmailEntry.fromJson(Map<String, dynamic>.from(row)),
        ],
        dailyLimit: (json['daily_limit'] as num?)?.toInt() ?? 50,
      );

  final List<VipRequestEntry> requests;
  final List<VipEmailEntry> vips;
  final int dailyLimit;
}
