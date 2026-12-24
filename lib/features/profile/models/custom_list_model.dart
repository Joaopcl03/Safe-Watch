/// Lista personalizada criada pelo usuário (ex: "urgentes", "filme urgente").
class CustomListModel {
  const CustomListModel({
    required this.id,
    required this.name,
    this.itemIds = const [],
    this.fallbackPosters = const [],
    this.createdAt,
  });

  factory CustomListModel.fromJson(Map<String, dynamic> json) {
    return CustomListModel(
      id: (json['id'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      itemIds: (json['itemIds'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      fallbackPosters: (json['fallbackPosters'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .where((u) => u.isNotEmpty)
          .toList(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }

  final String id;
  final String name;
  final List<String> itemIds;
  final List<String> fallbackPosters;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'itemIds': itemIds,
      'fallbackPosters': fallbackPosters,
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    };
  }

  CustomListModel copyWith({
    String? id,
    String? name,
    List<String>? itemIds,
    List<String>? fallbackPosters,
    DateTime? createdAt,
  }) {
    return CustomListModel(
      id: id ?? this.id,
      name: name ?? this.name,
      itemIds: itemIds ?? this.itemIds,
      fallbackPosters: fallbackPosters ?? this.fallbackPosters,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CustomListModel && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
