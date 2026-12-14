import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('ExtensionFeeds');

/// How long a loaded feed is kept before its extension is asked again.
const _feedFreshness = Duration(minutes: 10);

/// Extensions that are on and offer a home feed, in the order they are
/// listed.
final homeFeedExtensionsProvider = Provider<List<Extension>>((ref) {
  final extensions = ref.watch(
    extensionProvider.select((state) => state.extensions),
  );
  return [
    for (final extension in extensions)
      if (extension.enabled && extension.hasHomeFeed) extension,
  ];
});

/// What the home feeds of every extension returned last.
class ExtensionFeedsState {
  const ExtensionFeedsState({
    this.sections = const {},
    this.loading = const {},
  });

  /// The sections each extension's feed returned, by extension id.
  final Map<String, List<ExploreSection>> sections;

  /// The extensions whose feed is being read now.
  final Set<String> loading;
}

/// Reads the home feed of every extension that has one, each on its own, so
/// a slow or failing extension does not hold back the others. The feeds stay
/// in memory and load again when the app starts. Nothing is read until
/// something watches this provider, so a Home that hides the section makes no
/// requests.
class ExtensionFeedsNotifier extends Notifier<ExtensionFeedsState> {
  final Map<String, DateTime> _loadedAt = {};

  @override
  ExtensionFeedsState build() {
    ref.listen(homeFeedExtensionsProvider, (previous, next) => _sync(next));
    // A changed extension setting, such as an API key or a region, changes
    // what its feed returns.
    ref.listen(extensionProvider.select((state) => state.settingsRevisions), (
      previous,
      next,
    ) {
      final ids = {
        for (final extension in ref.read(homeFeedExtensionsProvider))
          extension.id,
      };
      for (final entry in next.entries) {
        if (ids.contains(entry.key) && previous?[entry.key] != entry.value) {
          unawaited(_load(entry.key));
        }
      }
    });
    // The first read has no change to listen to, so start from what is there.
    Future.microtask(() {
      if (ref.mounted) _sync(ref.read(homeFeedExtensionsProvider));
    });
    return const ExtensionFeedsState();
  }

  void _sync(List<Extension> extensions) {
    if (!ref.mounted) return;
    final ids = {for (final extension in extensions) extension.id};
    final kept = {
      for (final entry in state.sections.entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    };
    if (kept.length != state.sections.length) {
      state = ExtensionFeedsState(sections: kept, loading: state.loading);
    }
    // Home feed Off means no feed requests at all.
    if (ref.read(settingsProvider).homeFeedProvider ==
        AppSettings.homeFeedProviderOff) {
      return;
    }
    final now = DateTime.now();
    for (final id in ids) {
      final loadedAt = _loadedAt[id];
      if (loadedAt != null && now.difference(loadedAt) < _feedFreshness) {
        continue;
      }
      unawaited(_load(id));
    }
  }

  Future<void> _load(String id) async {
    if (state.loading.contains(id)) return;
    state = ExtensionFeedsState(
      sections: state.sections,
      loading: {...state.loading, id},
    );
    List<ExploreSection>? loaded;
    try {
      loaded = await readExtensionHomeFeed(id);
    } catch (error) {
      _log.w('Home feed of $id failed: $error');
    }
    if (!ref.mounted) return;
    // A failure is not retried until the feed is stale again, and the last
    // good shelves stay.
    _loadedAt[id] = DateTime.now();
    state = ExtensionFeedsState(
      sections: loaded == null
          ? state.sections
          : {...state.sections, id: loaded},
      loading: {...state.loading}..remove(id),
    );
  }

  /// Reads every feed again.
  Future<void> refresh() async {
    for (final extension in ref.read(homeFeedExtensionsProvider)) {
      unawaited(_load(extension.id));
    }
  }
}

final extensionFeedsProvider =
    NotifierProvider<ExtensionFeedsNotifier, ExtensionFeedsState>(
      ExtensionFeedsNotifier.new,
    );

/// One section of an extension's feed, as a shelf of Home.
class ExtensionFeedShelf {
  const ExtensionFeedShelf(this.extensionId, this.section);

  final String extensionId;
  final ExploreSection section;
}

/// The shelves Home's extension feeds section shows: every loaded section
/// with items, of each extension the person has not turned off, in the order
/// the extensions are listed.
final homeExtensionFeedsProvider = Provider<List<ExtensionFeedShelf>>((ref) {
  final off = ref.watch(
    settingsProvider.select(
      (settings) =>
          settings.homeFeedProvider == AppSettings.homeFeedProviderOff,
    ),
  );
  if (off) return const [];
  final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
  final extensions = ref.watch(homeFeedExtensionsProvider);
  final loaded = ref.watch(extensionFeedsProvider.select((s) => s.sections));
  return [
    for (final extension in extensions)
      if (layout.showsFeed(extension.id))
        for (final section in loaded[extension.id] ?? const <ExploreSection>[])
          if (section.items.isNotEmpty)
            ExtensionFeedShelf(extension.id, section),
  ];
});
