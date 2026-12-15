import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/album_wheel_provider.dart';
import 'package:mornye/widgets/album_related_shelves.dart'
    show openLibraryAlbum;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_artwork.dart';

const _rowExtent = 96.0;
const _coverSize = 72.0;

/// Records on a wheel: the person first picks a genre, then turns a wheel of
/// random albums of it, round like vinyl, and opens the one in the middle.
/// The albums come from the feeds of Discover.
class AlbumWheelScreen extends ConsumerStatefulWidget {
  const AlbumWheelScreen({super.key, this.library = false});

  /// Starts on the downloaded library instead of the feeds.
  final bool library;

  @override
  ConsumerState<AlbumWheelScreen> createState() => _AlbumWheelScreenState();
}

class _AlbumWheelScreenState extends ConsumerState<AlbumWheelScreen> {
  final _random = math.Random();

  /// Whether the wheel turns the downloaded library, not the feeds.
  late bool _library = widget.library;

  /// Whether a genre, or any, has been picked: the wheel shows then.
  bool _picked = false;
  String? _genreKey;
  String _genreName = '';
  List<WheelAlbum> _order = const [];
  int _index = 0;
  FixedExtentScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _choose(String? key, String name) async {
    final List<WheelAlbum> found;
    if (_library) {
      try {
        found = await ref.read(libraryWheelAlbumsProvider(key).future);
      } on Object {
        return;
      }
    } else {
      found = ref.read(albumWheelPoolProvider).albumsOf(key);
    }
    if (!mounted) return;
    final albums = [...found]..shuffle(_random);
    _controller?.dispose();
    setState(() {
      _picked = true;
      _genreKey = key;
      _genreName = name;
      _order = albums;
      _index = 0;
      _controller = FixedExtentScrollController();
    });
  }

  void _shuffle() {
    final albums = [..._order]..shuffle(_random);
    setState(() {
      _order = albums;
      _index = 0;
    });
    _controller?.jumpToItem(0);
  }

  void _open(WheelAlbum album) {
    final entry = album.library;
    if (entry != null) {
      openLibraryAlbum(context, entry);
      return;
    }
    navigateToAlbum(
      context,
      albumName: album.name,
      albumId: album.id,
      artistName: album.artist,
      coverUrl: album.coverUrl,
      extensionId: album.extensionId,
    );
  }

  void _turnTo(int index) {
    _controller?.animateToItem(
      index,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final pool = ref.watch(albumWheelPoolProvider);
    return Scaffold(
      backgroundColor: scheme.surface,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.4, 0.1),
            radius: 1.0,
            colors: [
              scheme.primaryContainer.withValues(alpha: 0.4),
              scheme.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Row(
                  children: [
                    AppIconButton(
                      icon: const AppIcon(Icons.arrow_back),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    Expanded(
                      child: Text(
                        l10n.albumWheelTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (_picked)
                      ActionChip(
                        avatar: const AppIcon(Icons.tune, size: 18),
                        label: Text(_genreName),
                        tooltip: l10n.albumWheelChangeGenre,
                        onPressed: () => setState(() => _picked = false),
                      ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
              Expanded(
                child: _picked
                    ? _wheel(context)
                    : _GenrePicker(
                        genres: _library
                            ? ref.watch(libraryWheelGenresProvider).value ??
                                  const []
                            : pool.genres,
                        total: _library ? null : pool.albums.length,
                        library: _library,
                        onSource: (library) =>
                            setState(() => _library = library),
                        onChosen: _choose,
                        anyName: l10n.albumWheelAnyGenre,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wheel(BuildContext context) {
    final l10n = context.l10n;
    final controller = _controller;
    if (controller == null || _order.isEmpty) {
      return _Message(text: l10n.albumWheelEmpty);
    }
    return Column(
      children: [
        Expanded(
          child: ListWheelScrollView.useDelegate(
            controller: controller,
            itemExtent: _rowExtent,
            diameterRatio: 2.4,
            perspective: 0.004,
            useMagnifier: true,
            magnification: 1.12,
            overAndUnderCenterOpacity: 0.5,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: (index) {
              HapticFeedback.selectionClick();
              setState(() => _index = index);
            },
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: _order.length,
              builder: (context, index) => _WheelRow(
                album: _order[index],
                selected: index == _index,
                onTap: () =>
                    index == _index ? _open(_order[index]) : _turnTo(index),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
          child: Row(
            children: [
              Expanded(
                child: ExpressiveButton(
                  onPressed: () =>
                      _open(_order[_index.clamp(0, _order.length - 1)]),
                  icon: const Icon(Icons.album_outlined),
                  child: Text(l10n.albumWheelOpenAlbum),
                ),
              ),
              const SizedBox(width: 12),
              AppIconButton.filledTonal(
                icon: const AppIcon(Icons.shuffle),
                tooltip: l10n.albumWheelShuffle,
                onPressed: _shuffle,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// The genres the feeds cover, most albums first, before the wheel turns.
class _GenrePicker extends StatelessWidget {
  const _GenrePicker({
    required this.genres,
    required this.total,
    required this.library,
    required this.onSource,
    required this.onChosen,
    required this.anyName,
  });

  final List<WheelGenre> genres;

  /// How many albums "anything" holds, when that is known.
  final int? total;
  final bool library;
  final ValueChanged<bool> onSource;
  final void Function(String? key, String name) onChosen;
  final String anyName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Text(
          context.l10n.albumWheelPickGenre,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(context.l10n.homeModeDiscover),
              selected: !library,
              onSelected: (_) => onSource(false),
            ),
            ChoiceChip(
              label: Text(context.l10n.albumWheelLibrary),
              selected: library,
              onSelected: (_) => onSource(true),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (!library && total == 0)
          Text(context.l10n.albumWheelEmpty)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                backgroundColor: scheme.primaryContainer,
                label: Text(total == null ? anyName : '$anyName · $total'),
                onPressed: () => onChosen(null, anyName),
              ),
              for (final genre in genres.take(60))
                ActionChip(
                  backgroundColor: genre.depth == 0
                      ? scheme.secondaryContainer
                      : null,
                  label: Text('${genre.name} · ${genre.count}'),
                  onPressed: () => onChosen(genre.key, genre.name),
                ),
            ],
          ),
      ],
    );
  }
}

class _WheelRow extends StatelessWidget {
  const _WheelRow({
    required this.album,
    required this.selected,
    required this.onTap,
  });

  final WheelAlbum album;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
        child: Row(
          children: [
            _Record(album: album, scheme: scheme),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: (selected ? text.titleMedium : text.bodyLarge)
                        ?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                  ),
                  if (album.artist.isNotEmpty)
                    Text(
                      album.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round cover with a spindle hole, as a record.
class _Record extends StatelessWidget {
  const _Record({required this.album, required this.scheme});

  final WheelAlbum album;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: _coverSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: 0.2),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: ClipOval(
                child: PlayerArtwork(
                  artUri: album.coverUrl,
                  colorScheme: scheme,
                  cacheWidth: 256,
                  iconSize: 28,
                ),
              ),
            ),
            SizedBox.square(
              dimension: _coverSize * 0.16,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surface,
                  border: Border.all(color: scheme.outlineVariant),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
