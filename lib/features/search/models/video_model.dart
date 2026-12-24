/// Modelo de vídeo/trailer retornado pelo TMDB (`videos.results`).
class VideoModel {
  const VideoModel({
    required this.key,
    required this.name,
    this.site = 'YouTube',
    this.type = 'Trailer',
  });

  factory VideoModel.fromTmdbJson(Map<String, dynamic> json) {
    return VideoModel(
      key: (json['key'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      site: (json['site'] ?? '') as String,
      type: (json['type'] ?? '') as String,
    );
  }

  final String key;
  final String name;
  final String site;
  final String type;

  bool get isYouTube => site.toLowerCase() == 'youtube' && key.isNotEmpty;

  String get youtubeUrl => 'https://www.youtube.com/watch?v=$key';
}
