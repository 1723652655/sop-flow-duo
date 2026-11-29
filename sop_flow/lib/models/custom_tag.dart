/// 自定义体感与认知状态标签（custom_tags 表）。
class TagPolarity {
  static const pos = 'pos'; // 正向 / 绿
  static const neg = 'neg'; // 负向 / 红
  static const neu = 'neu'; // 中性 / 灰蓝

  static const all = [pos, neg, neu];

  static String label(String polarity) => switch (polarity) {
        pos => '正向',
        neg => '负向',
        neu => '中性',
        _ => '未知',
      };
}

class CustomTag {
  final int id;
  final String name;
  final String polarity;
  final int useCount;
  final DateTime? lastUsedAt;
  final bool isArchived;

  const CustomTag({
    required this.id,
    required this.name,
    required this.polarity,
    this.useCount = 0,
    this.lastUsedAt,
    this.isArchived = false,
  });

  factory CustomTag.fromMap(Map<String, dynamic> map) => CustomTag(
        id: map['id'] as int,
        name: map['name'] as String,
        polarity: map['polarity'] as String,
        useCount: (map['use_count'] as int?) ?? 0,
        lastUsedAt: map['last_used_at'] != null
            ? DateTime.tryParse(map['last_used_at'] as String)
            : null,
        isArchived: ((map['is_archived'] as int?) ?? 0) == 1,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'polarity': polarity,
        'use_count': useCount,
        'last_used_at': lastUsedAt?.toIso8601String(),
        'is_archived': isArchived ? 1 : 0,
      };

  CustomTag copyWith({
    String? name,
    String? polarity,
    int? useCount,
    DateTime? lastUsedAt,
    bool? isArchived,
  }) =>
      CustomTag(
        id: id,
        name: name ?? this.name,
        polarity: polarity ?? this.polarity,
        useCount: useCount ?? this.useCount,
        lastUsedAt: lastUsedAt ?? this.lastUsedAt,
        isArchived: isArchived ?? this.isArchived,
      );
}
