/// Modelo de membro do elenco retornado pelo TMDB (`credits.cast`).
class CastMemberModel {
  const CastMemberModel({
    required this.id,
    required this.name,
    this.character = '',
    this.profilePath = '',
  });

  factory CastMemberModel.fromTmdbJson(Map<String, dynamic> json) {
    return CastMemberModel(
      id: json['id'] as int? ?? 0,
      name: (json['name'] ?? '') as String,
      character: (json['character'] ?? '') as String,
      profilePath: (json['profile_path'] ?? '') as String,
    );
  }

  final int id;
  final String name;
  final String character;
  final String profilePath;

  String get fullProfileUrl {
    if (profilePath.isEmpty) return '';
    if (profilePath.startsWith('http')) return profilePath;
    return 'https://image.tmdb.org/t/p/w185$profilePath';
  }
}
