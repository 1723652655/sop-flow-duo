/// SOP 分类实体（动态增删改）。
///
/// 分类作为独立一级实体持久化，SOP 通过分类名称（[Sop.category]）引用；
/// 重命名/删除分类时由仓储层级联同步 SOP 的分类显示（见 SopStore）。
class Category {
  final String id;
  final String name;
  final int sortOrder;
  final String colorHex;
  final int defaultDurationMin;
  final bool isArchived;

  const Category({
    required this.id,
    required this.name,
    this.sortOrder = 0,
    this.colorHex = '#3B82F6',
    this.defaultDurationMin = 40,
    this.isArchived = false,
  });

  factory Category.fromMap(Map<String, dynamic> map) => Category(
        id: map['id'] as String,
        name: map['name'] as String,
        sortOrder: (map['sort_order'] as int?) ?? 0,
        colorHex: (map['color_hex'] as String?) ?? '#3B82F6',
        defaultDurationMin: (map['default_duration_min'] as int?) ?? 40,
        isArchived: ((map['is_archived'] as int?) ?? 0) == 1,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'sort_order': sortOrder,
        'color_hex': colorHex,
        'default_duration_min': defaultDurationMin,
        'is_archived': isArchived ? 1 : 0,
      };

  Category copyWith({
    String? name,
    int? sortOrder,
    String? colorHex,
    int? defaultDurationMin,
    bool? isArchived,
  }) =>
      Category(
        id: id,
        name: name ?? this.name,
        sortOrder: sortOrder ?? this.sortOrder,
        colorHex: colorHex ?? this.colorHex,
        defaultDurationMin: defaultDurationMin ?? this.defaultDurationMin,
        isArchived: isArchived ?? this.isArchived,
      );
}
