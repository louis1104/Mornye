import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('ExtensionFeeds');

/// How long a feed is kept before its extension is asked again: every two
/// hours, when the app opens or comes back to the foreground, so the rows the
/// extensions draw at random change through the day.
const extensionFeedRefreshInterval = Duration(hours: 2);

/// How long after a failed read the feed is asked again.
const extensionFeedRetryInterval = Duration(hours: 1);

const _cacheKey = 'extension_feeds_cache_v1';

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
/// a slow or failing extension does not hold back the others.
///
/// What a feed returned is kept on the phone with the time it was read, so
/// Home opens with it at once and asks the extension again only when it is
/// more than two hours old ([extensionFeedRefreshInterval]). Nothing is read until
/// something reads this provider, and a Home feed set to Off makes no
/// requests.
class ExtensionFeedsNotifier extends Notifier<ExtensionFeedsState> {
  /// When each feed was last read, from the phone or from its extension.
  final Map<String, DateTime> _loadedAt = {};

  /// The feeds whose last read failed; they are asked again sooner.
  final Set<String> _failed = {};

  Future<void>? _restoring;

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
    // The first read has no change to listen to: restore what the phone
    // kept, then start from the extensions that are there.
    _restoring = _restore();
    unawaited(
      _restoring!.then((_) {
        if (ref.mounted) _sync(ref.read(homeFeedExtensionsProvider));
      }),
    );
    return const ExtensionFeedsState();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || !ref.mounted) return;
      final saved = jsonDecode(raw);
      if (saved is! Map<String, dynamic>) return;
      final restored = <String, List<ExploreSection>>{};
      for (final entry in saved.entries) {
        final value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        final time = value['t'];
        final sections = value['sections'];
        if (time is! int || sections is! List) continue;
        restored[entry.key] = [
          for (final section in sections)
            if (section is Map<String, dynamic>)
              ExploreSection.fromJson(section),
        ];
        _loadedAt[entry.key] = DateTime.fromMillisecondsSinceEpoch(time);
      }
      if (restored.isEmpty || !ref.mounted) return;
      state = ExtensionFeedsState(
        sections: {...restored, ...state.sections},
        loading: state.loading,
      );
    } catch (error) {
      // A damaged copy only costs one read from the extensions.
      _log.w('Saved extension feeds could not be read: $error');
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = <String, Object?>{
        for (final entry in state.sections.entries)
          if (_loadedAt[entry.key] case final time?)
            entry.key: {
              't': time.millisecondsSinceEpoch,
              'sections': [for (final section in entry.value) section.toJson()],
            },
      };
      await prefs.setString(_cacheKey, jsonEncode(saved));
    } catch (error) {
      _log.w('Extension feeds could not be saved: $error');
    }
  }

  bool _isDue(String id, DateTime now) {
    final loadedAt = _loadedAt[id];
    if (loadedAt == null) return true;
    final interval = _failed.contains(id)
        ? extensionFeedRetryInterval
        : extensionFeedRefreshInterval;
    return now.difference(loadedAt) >= interval;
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
      if (_isDue(id, now)) unawaited(_load(id));
    }
  }

  /// Reads the feeds that are more than two hours old, once the saved ones are
  /// back. The app calls it when it opens and when it returns to the
  /// foreground.
  Future<void> refreshIfStale() async {
    await _restoring;
    if (ref.mounted) _sync(ref.read(homeFeedExtensionsProvider));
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
    // The last good shelves stay after a failure, which is read again after
    // [extensionFeedRetryInterval].
    if (loaded == null) {
      _failed.add(id);
    } else {
      _failed.remove(id);
    }
    _loadedAt[id] = DateTime.now();
    state = ExtensionFeedsState(
      sections: loaded == null
          ? state.sections
          : {...state.sections, id: loaded},
      loading: {...state.loading}..remove(id),
    );
    if (loaded != null) unawaited(_save());
  }

  /// Reads every feed again now, whatever its age.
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

/// One section of an extension's feed, as a shelf of Discover.
class ExtensionFeedShelf {
  const ExtensionFeedShelf(this.extensionId, this.section);

  final String extensionId;
  final ExploreSection section;

  /// What keeps the shelf's place in Home's layout: the extension and the
  /// section's own address, or its title when the section has none.
  String get slotName => HomeLayout.shelfName(
    extensionId,
    section.uri.isNotEmpty ? section.uri : section.title,
  );
}

/// Every shelf the loaded feeds hold, whether the person hid it or not, of
/// each extension that is not turned off, in the order the extensions are
/// listed. Edit Home lists these.
final extensionFeedShelvesProvider = Provider<List<ExtensionFeedShelf>>((ref) {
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

/// The shelves Discover shows: those of [extensionFeedShelvesProvider] that
/// the person has not hidden.
final homeExtensionFeedsProvider = Provider<List<ExtensionFeedShelf>>((ref) {
  final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
  return [
    for (final shelf in ref.watch(extensionFeedShelvesProvider))
      if (layout.showsShelf(shelf.slotName)) shelf,
  ];
});
