import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/music_articles_service.dart';

final musicArticlesServiceProvider = Provider<MusicArticlesService>(
  (ref) => MusicArticlesService(),
);

/// The newest articles of the music magazines, read the first time Discover
/// shows them and again when Discover is refreshed. It fails only when no
/// magazine could be read.
final musicArticlesProvider = FutureProvider<List<MusicArticle>>(
  (ref) => ref.read(musicArticlesServiceProvider).latest(),
);
