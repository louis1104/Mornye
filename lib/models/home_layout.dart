import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// A part of Home the person can move or hide, in the order Home ships.
/// Settings store the names, so renaming a value drops it from saved layouts.
enum HomeSection {
  /// The download queue at a glance, while another app is the player.
  downloads,

  /// Mornye's banner shelf of the day's mixes and playlists.
  topPicks,

  /// Mornye's shelf of albums played lately.
  recentlyPlayed,
  continueListening,

  /// Episodes and audiobooks started and not finished.
  spokenContinue,
  shortcuts,

  /// Nine Library songs as a grid of covers, each one tap from playing.
  quickPlay,

  /// What the person pinned, where it does not sit among [shortcuts].
  pins,

  /// The attached Link device, while there is one.
  link,

  /// The person's Hi-Res albums, while a DAC or exclusive output plays.
  hiRes,

  /// The Material mixes shelf, which leads the Top Picks on a computer;
  /// Mornye shows the mixes in [topPicks].
  mixes,

  /// The newest albums of the Library.
  newAlbums,

  /// Albums heard through lately, to the last song.
  finishedAlbums,

  /// Library albums of the favorite artists.
  favoriteArtistAlbums,

  /// A pad that picks an album of the Library from where it is touched.
  albumPad,
  recentlyAdded,

  /// The newest episodes of the followed shows.
  newEpisodes,

  /// The favorite live radio stations.
  stations,

  /// Loose ends of the collection: wishlist, albums with gaps and the like.
  unfinished,
  recommended,
  newReleases,

  /// The most played songs, or Library albums without a listening record.
  onRepeat,

  /// Articles of the music magazines, to read in the browser.
  articles,

  /// A second shelf of music reading, from further down the magazines' feeds.
  articlesMore;

  /// Whether the section is one of the shelves of music reading.
  bool get isReading => this == articles || this == articlesMore;

  /// Whether the section belongs to the Discover half of Home, with the
  /// feeds of the extensions, and not to Listen, which holds the person's own
  /// music.
  bool get isDiscover =>
      this == recommended || this == newReleases || isReading;

  /// Whether the section exists at all in the style, with the built-in
  /// [player] or with another app playing, and with the [radio] tab on.
  /// [television] is the Material Home of a TV, whose shelves are all to
  /// play from: tools and status are in its Settings and Library.
  bool availableIn({
    required bool mornye,
    bool player = true,
    bool radio = true,
    bool desktop = false,
    bool ios = false,
    bool television = false,
  }) => switch (this) {
    downloads ||
    topPicks ||
    recentlyPlayed ||
    shortcuts ||
    link ||
    hiRes ||
    unfinished when television => false,
    pins when television => true,
    // A DAC or exclusive output plays only through the app's own player,
    // and iOS has neither.
    hiRes => player && !ios,
    downloads => !player,
    topPicks => mornye,
    recentlyPlayed => mornye && player,
    continueListening || quickPlay => player,
    // They are the Radio tab's shelves: without the tab, Home has none.
    spokenContinue || newEpisodes || stations => player && radio,
    shortcuts => !mornye,
    // Material phones and tablets show the pins among the Shortcuts.
    pins => mornye || desktop,
    mixes => !mornye && player,
    _ => true,
  };
}

/// The two halves of Home, switched at its top.
enum HomeMode {
  /// The person's own music: downloads, the Library and what was played.
  listen,

  /// Music to find: recommendations, new releases and the home feed of each
  /// extension, with a preview on every song and album.
  discover,
}

/// How the person arranged Home. The default value is Home as it ships.
@immutable
class HomeLayout {
  const HomeLayout({
    this.order = const [],
    this.hidden = const {},
    this.shown = const {},
    this.mode = HomeMode.listen,
  });

  /// Sections that ship turned off; Edit Home turns them on.
  static const offByDefault = {HomeSection.unfinished, HomeSection.onRepeat};

  /// Section names in the person's order. Sections missing from it keep
  /// their shipped place; see [sections].
  final List<String> order;

  /// Names of the sections the person turned off.
  final Set<String> hidden;

  /// Names of the [offByDefault] sections the person turned on.
  final Set<String> shown;

  /// The half of Home that shows. Home opens on the one last used.
  final HomeMode mode;

  HomeLayout _with({
    List<String>? order,
    Set<String>? hidden,
    Set<String>? shown,
    HomeMode? mode,
  }) => HomeLayout(
    order: order ?? this.order,
    hidden: hidden ?? this.hidden,
    shown: shown ?? this.shown,
    mode: mode ?? this.mode,
  );

  HomeLayout withMode(HomeMode mode) => _with(mode: mode);

  /// This layout with the sections of the other half of Home turned off, so
  /// the code of one half reads only its own sections.
  HomeLayout only(HomeMode half) {
    final discover = half == HomeMode.discover;
    final away = {
      for (final section in HomeSection.values)
        if (section.isDiscover != discover) section.name,
    };
    return _with(hidden: {...hidden, ...away}, shown: shown.difference(away));
  }

  /// The name [hidden] holds for the feeds of [extensionId] as a whole. A
  /// feed is not a section, so it shares the set without being a
  /// [HomeSection].
  static String feedName(String extensionId) => 'feed:$extensionId';

  /// The name [order] and [hidden] hold for one shelf of an extension's feed,
  /// by the [shelfKey] its section carries. Each shelf is a place of Discover
  /// the person can move and hide, like a section.
  static String shelfName(String extensionId, String shelfKey) =>
      'shelf:$extensionId|$shelfKey';

  static bool _isSlotName(String name) =>
      name.startsWith('shelf:') || name.startsWith('feed:');

  /// Whether the feeds of [extensionId] show in Discover at all. Every
  /// extension shows until the person turns it off.
  bool showsFeed(String extensionId) => !hidden.contains(feedName(extensionId));

  HomeLayout withFeedVisible(String extensionId, bool visible) {
    final name = feedName(extensionId);
    return _with(
      hidden: visible ? ({...hidden}..remove(name)) : {...hidden, name},
    );
  }

  /// Whether the shelf named [name] (see [shelfName]) shows in Discover.
  bool showsShelf(String name) => !hidden.contains(name);

  HomeLayout withShelfVisible(String name, bool visible) =>
      _with(hidden: visible ? ({...hidden}..remove(name)) : {...hidden, name});

  /// The places of Discover in the person's order, as names: the Discover
  /// sections and the shelves named in [shelfNames] (see [shelfName]). A
  /// place the saved order does not name, such as the shelf of an extension
  /// installed later, goes after the place it follows in the shipped order,
  /// with the shelves in the order of [shelfNames] after the sections.
  List<String> discoverSlots(Iterable<String> shelfNames) {
    final shipped = <String>[
      for (final section in HomeSection.values)
        if (section.isDiscover) section.name,
      ...shelfNames,
    ];
    final ordered = <String>[];
    for (final name in order) {
      if (shipped.contains(name) && !ordered.contains(name)) ordered.add(name);
    }
    for (final (index, name) in shipped.indexed) {
      if (ordered.contains(name)) continue;
      var at = 0;
      for (var before = index - 1; before >= 0; before--) {
        final found = ordered.indexOf(shipped[before]);
        if (found >= 0) {
          at = found + 1;
          break;
        }
      }
      ordered.insert(at, name);
    }
    return ordered;
  }

  /// [discoverSlots] with the shelves of music reading set among the shelves
  /// of the feeds, until the person places them: the first after the first
  /// feed shelf, the second after the fourth.
  List<String> discoverSlotsWithReading(Iterable<String> shelfNames) {
    final slots = discoverSlots(shelfNames);
    final shelves = shelfNames.toSet();
    for (final (section, after) in [
      (HomeSection.articles, 1),
      (HomeSection.articlesMore, 4),
    ]) {
      if (order.contains(section.name) || !slots.remove(section.name)) {
        continue;
      }
      final feedSlots = [
        for (final slot in slots)
          if (shelves.contains(slot)) slot,
      ];
      var at = feedSlots.isEmpty
          ? slots.length
          : slots.indexOf(feedSlots[math.min(after, feedSlots.length) - 1]) + 1;
      // The second shelf never comes before the first.
      if (section == HomeSection.articlesMore) {
        at = math.max(at, slots.indexOf(HomeSection.articles.name) + 1);
      }
      slots.insert(at, section.name);
    }
    return slots;
  }

  /// Sets the order of the places of Discover (see [discoverSlots]). Listen
  /// keeps its own order.
  HomeLayout withDiscoverOrder(List<String> slots) => _with(
    order: [
      for (final section in sections)
        if (!section.isDiscover) section.name,
      ...slots,
    ],
  );

  bool get isDefault => order.isEmpty && hidden.isEmpty && shown.isEmpty;

  /// Every section in the person's order. A section the saved order does
  /// not name (a new one, or one a backup lacks) goes after the section it
  /// follows in the shipped order, so it lands where it ships.
  List<HomeSection> get sections {
    final byName = HomeSection.values.asNameMap();
    final ordered = <HomeSection>[];
    for (final name in order) {
      final section = byName[name];
      if (section != null && !ordered.contains(section)) ordered.add(section);
    }
    for (final (index, section) in HomeSection.values.indexed) {
      if (ordered.contains(section)) continue;
      var at = 0;
      for (var before = index - 1; before >= 0; before--) {
        final found = ordered.indexOf(HomeSection.values[before]);
        if (found >= 0) {
          at = found + 1;
          break;
        }
      }
      ordered.insert(at, section);
    }
    return ordered;
  }

  /// [sections] on the Material Home, where [HomeSection.mixes] is the stage
  /// of Top Picks with Continue listening as one of them. It leads Home until
  /// the person sets an order, then stands where they put the first of the
  /// two. Without Top Picks, Continue listening keeps its own place.
  List<HomeSection> get stageSections {
    final sections = this.sections;
    const picks = HomeSection.mixes;
    const resume = HomeSection.continueListening;
    if (order.isNotEmpty && !shows(picks)) return sections;
    final int at;
    if (order.isEmpty) {
      at = sections.indexOf(HomeSection.topPicks) + 1;
    } else {
      final places = [sections.indexOf(picks), sections.indexOf(resume)];
      at = places.first < places.last ? places.first : places.last;
    }
    return sections
      ..remove(picks)
      ..remove(resume)
      ..insertAll(at, const [picks, resume]);
  }

  bool shows(HomeSection section) => offByDefault.contains(section)
      ? shown.contains(section.name)
      : !hidden.contains(section.name);

  /// Sets the order of the Listen sections. Discover keeps its own order,
  /// shelves included.
  HomeLayout withOrder(List<HomeSection> sections) {
    final discover = {
      for (final section in HomeSection.values)
        if (section.isDiscover) section.name,
    };
    return _with(
      order: [
        for (final section in sections)
          if (!section.isDiscover) section.name,
        for (final name in order)
          if (discover.contains(name) || _isSlotName(name)) name,
      ],
    );
  }

  /// [withOrder] for [stageSections]: Continue listening moves with the Top
  /// Picks it is one of.
  HomeLayout withStageOrder(List<HomeSection> sections) {
    if (!shows(HomeSection.mixes)) return withOrder(sections);
    final moved = [...sections]..remove(HomeSection.continueListening);
    return withOrder(
      moved..insert(
        moved.indexOf(HomeSection.mixes) + 1,
        HomeSection.continueListening,
      ),
    );
  }

  HomeLayout withVisible(HomeSection section, bool visible) {
    Set<String> having(Set<String> names, bool has) =>
        has ? {...names, section.name} : ({...names}..remove(section.name));
    return offByDefault.contains(section)
        ? _with(shown: having(shown, visible))
        : _with(hidden: having(hidden, !visible));
  }

  /// Reads a saved layout. Anything unreadable is left out, so a damaged or
  /// newer backup still gives a usable Home.
  factory HomeLayout.fromJson(Map<String, dynamic> json) {
    List<String> names(Object? value) => [
      if (value is List)
        for (final name in value)
          if (name is String) name,
    ];
    return HomeLayout(
      order: names(json['order']),
      hidden: names(json['hidden']).toSet(),
      shown: names(json['shown']).toSet(),
      mode: HomeMode.values.asNameMap()[json['mode']] ?? HomeMode.listen,
    );
  }

  Map<String, dynamic> toJson() => {
    'order': order,
    'hidden': hidden.toList()..sort(),
    'shown': shown.toList()..sort(),
    'mode': mode.name,
  };

  @override
  bool operator ==(Object other) =>
      other is HomeLayout &&
      listEquals(order, other.order) &&
      setEquals(hidden, other.hidden) &&
      setEquals(shown, other.shown) &&
      mode == other.mode;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(order),
    Object.hashAllUnordered(hidden),
    Object.hashAllUnordered(shown),
    mode,
  );
}
