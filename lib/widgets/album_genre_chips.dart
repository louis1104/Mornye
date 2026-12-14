import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/genre_taxonomy.dart';

/// The genres of an album's songs as chips under the song list, each with
/// its place in the genre list, such as `Rock › Alternative Rock ›
/// Shoegaze`. A chip opens that genre's songs.
class AlbumGenreChips extends StatelessWidget {
  const AlbumGenreChips({
    super.key,
    required this.genres,
    required this.onOpen,
  });

  /// The album's genres, most listed first ([genreLabelsOfTags]).
  final List<GenreLabel> genres;

  /// Opens the Library songs of a genre.
  final void Function(GenreLabel genre) onOpen;

  @override
  Widget build(BuildContext context) {
    final inset = 16 + wideListInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final genre in genres.take(4))
            ActionChip(
              key: ValueKey('album_genre_${genre.key}'),
              label: Text(genre.pathLabel),
              onPressed: () => onOpen(genre),
            ),
        ],
      ),
    );
  }
}
