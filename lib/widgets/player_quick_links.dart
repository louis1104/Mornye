import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';

/// A heart that loves the song, and buttons that open its album and its
/// artist, for a player that has no menu for them. A station keeps its star.
class PlayerQuickLinks extends ConsumerWidget {
  const PlayerQuickLinks({
    super.key,
    required this.mediaItem,
    required this.color,
    this.iconSize = 22,
  });

  final MediaItem mediaItem;
  final Color color;
  final double iconSize;

  Widget _link(
    String tooltip,
    IconData icon,
    VoidCallback onTap,
  ) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: InkResponse(
        radius: iconSize,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: iconSize, color: color),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final album = (mediaItem.album ?? '').trim();
    final artist = (mediaItem.artist ?? '').trim();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (artist.isNotEmpty)
          _link(
            artist,
            CupertinoIcons.person_crop_circle,
            () => openPlayingArtist(context, ref, mediaItem),
          ),
        if (album.isNotEmpty)
          _link(
            album,
            CupertinoIcons.square_stack,
            () => openPlayingAlbum(
              context,
              ref,
              mediaItem: mediaItem,
              source: mediaItem.extras?['source']?.toString() ?? '',
            ),
          ),
        PlayerFavoriteSlot(
          mediaItem: mediaItem,
          heart: true,
          color: color,
          iconSize: iconSize,
          padding: const EdgeInsets.all(6),
        ),
      ],
    );
  }
}
