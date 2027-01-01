import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/home_layout.dart';

void main() {
  final shelfA = HomeLayout.shelfName('some.extension', 'top-albums');
  final shelfB = HomeLayout.shelfName('other.extension', 'charts');

  group('halves of Home', () {
    test('Home opens on Listen, which is not a change to the layout', () {
      const layout = HomeLayout();

      expect(layout.mode, HomeMode.listen);
      expect(layout.withMode(HomeMode.discover).mode, HomeMode.discover);
      expect(layout.withMode(HomeMode.discover).isDefault, isTrue);
    });

    test('the half in use survives saving and reading', () {
      final saved = const HomeLayout().withMode(HomeMode.discover).toJson();

      expect(HomeLayout.fromJson(saved).mode, HomeMode.discover);
      expect(
        HomeLayout.fromJson(saved),
        const HomeLayout().withMode(HomeMode.discover),
      );
    });

    test(
      'a saved layout without a half, or with an unknown one, is Listen',
      () {
        expect(
          HomeLayout.fromJson({'order': <String>[]}).mode,
          HomeMode.listen,
        );
        expect(
          HomeLayout.fromJson({'mode': 'elsewhere'}).mode,
          HomeMode.listen,
        );
        expect(HomeLayout.fromJson({'mode': 4}).mode, HomeMode.listen);
      },
    );

    test('only the recommendations, releases and reading are Discover', () {
      expect(
        HomeSection.values.where((section) => section.isDiscover).toList(),
        [
          HomeSection.recommended,
          HomeSection.newReleases,
          HomeSection.articles,
          HomeSection.articlesMore,
        ],
      );
    });

    test('each half reads only its own sections', () {
      const layout = HomeLayout();
      final listen = layout.only(HomeMode.listen);
      final discover = layout.only(HomeMode.discover);

      expect(listen.shows(HomeSection.recentlyAdded), isTrue);
      expect(listen.shows(HomeSection.recommended), isFalse);
      expect(listen.shows(HomeSection.newReleases), isFalse);
      expect(discover.shows(HomeSection.recommended), isTrue);
      expect(discover.shows(HomeSection.newReleases), isTrue);
      expect(discover.shows(HomeSection.recentlyAdded), isFalse);
      expect(discover.shows(HomeSection.downloads), isFalse);
    });

    test('a section that ships off stays off in the other half', () {
      final layout = const HomeLayout().withVisible(HomeSection.onRepeat, true);

      expect(layout.only(HomeMode.listen).shows(HomeSection.onRepeat), isTrue);
      expect(
        layout.only(HomeMode.discover).shows(HomeSection.onRepeat),
        isFalse,
      );
    });

    test('seen through a half, the saved layout is not changed', () {
      final layout = const HomeLayout().withVisible(HomeSection.mixes, false);
      layout.only(HomeMode.discover);

      expect(layout.hidden, {HomeSection.mixes.name});
    });
  });

  group('the places of Discover', () {
    test('ship with the sections first and the shelves after them', () {
      expect(const HomeLayout().discoverSlots([shelfA, shelfB]), [
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
        shelfA,
        shelfB,
      ]);
    });

    test('without any shelf are the four sections', () {
      expect(const HomeLayout().discoverSlots(const []), [
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
      ]);
    });

    test('set the reading shelves among the feeds until they are placed', () {
      final shelves = [
        for (var i = 1; i <= 5; i++) HomeLayout.shelfName('ext', 'shelf-$i'),
      ];
      final slots = const HomeLayout().discoverSlotsWithReading(shelves);
      expect(slots, [
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        shelves[0],
        HomeSection.articles.name,
        shelves[1],
        shelves[2],
        shelves[3],
        HomeSection.articlesMore.name,
        shelves[4],
      ]);
      // One shelf only: the reading follows it.
      expect(const HomeLayout().discoverSlotsWithReading([shelfA]), [
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        shelfA,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
      ]);
      // No feed at all: the shipped order.
      expect(
        const HomeLayout().discoverSlotsWithReading(const []),
        const HomeLayout().discoverSlots(const []),
      );
    });

    test('keep the reading shelves where the person put them', () {
      final layout = const HomeLayout().withDiscoverOrder([
        HomeSection.articles.name,
        shelfA,
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
      ]);
      final slots = layout.discoverSlotsWithReading([shelfA, shelfB]);
      expect(slots.first, HomeSection.articles.name);
      expect(slots.toSet(), {
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        shelfA,
        shelfB,
      });
    });

    test('follow the order the person gave, shelves among sections', () {
      final layout = const HomeLayout().withDiscoverOrder([
        shelfB,
        HomeSection.newReleases.name,
        shelfA,
        HomeSection.recommended.name,
      ]);

      expect(layout.discoverSlots([shelfA, shelfB]), [
        shelfB,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
        shelfA,
        HomeSection.recommended.name,
      ]);
    });

    test('put a new shelf after the one before it, and drop a gone one', () {
      final layout = const HomeLayout().withDiscoverOrder([
        shelfA,
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
      ]);
      final fresh = HomeLayout.shelfName('third.extension', 'new');

      // The new shelf follows the shelf before it in the shipped order.
      expect(layout.discoverSlots([shelfA, fresh]), [
        shelfA,
        fresh,
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
      ]);
      // A shelf the extension no longer returns leaves the list.
      expect(layout.discoverSlots(const []), [
        HomeSection.recommended.name,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
      ]);
    });

    test('name every place once, whatever the saved order repeats', () {
      final layout = HomeLayout(
        order: [
          shelfA,
          shelfA,
          'unknown',
          HomeSection.newReleases.name,
          shelfA,
        ],
      );

      expect(layout.discoverSlots([shelfA]), [
        HomeSection.recommended.name,
        shelfA,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
      ]);
    });

    test('moving them leaves the order of Listen alone', () {
      final listened = const HomeLayout().withOrder(
        HomeSection.values.reversed.toList(),
      );
      final listenOrder = listened.sections
          .where((section) => !section.isDiscover)
          .toList();
      final moved = listened.withDiscoverOrder([
        shelfA,
        HomeSection.newReleases.name,
        HomeSection.recommended.name,
      ]);

      expect(
        moved.sections.where((section) => !section.isDiscover).toList(),
        listenOrder,
      );
      expect(moved.sections.toSet(), HomeSection.values.toSet());
      expect(moved.sections.length, HomeSection.values.length);
    });

    test('and moving Listen leaves the order of Discover alone', () {
      final layout = const HomeLayout().withDiscoverOrder([
        shelfB,
        HomeSection.newReleases.name,
        shelfA,
        HomeSection.recommended.name,
      ]);
      final reordered = layout.withOrder(HomeSection.values.reversed.toList());

      expect(reordered.discoverSlots([shelfA, shelfB]), [
        shelfB,
        HomeSection.newReleases.name,
        HomeSection.articles.name,
        HomeSection.articlesMore.name,
        shelfA,
        HomeSection.recommended.name,
      ]);
    });

    test('survive saving and reading the layout', () {
      final layout = const HomeLayout().withDiscoverOrder([
        shelfB,
        HomeSection.recommended.name,
        shelfA,
        HomeSection.newReleases.name,
      ]);
      final read = HomeLayout.fromJson(layout.toJson());

      expect(
        read.discoverSlots([shelfA, shelfB]),
        layout.discoverSlots([shelfA, shelfB]),
      );
    });
  });

  group('shelves of extension feeds', () {
    test('show until the person hides them', () {
      const layout = HomeLayout();
      final hidden = layout.withShelfVisible(shelfA, false);

      expect(layout.showsShelf(shelfA), isTrue);
      expect(hidden.showsShelf(shelfA), isFalse);
      expect(hidden.showsShelf(shelfB), isTrue);
      expect(hidden.withShelfVisible(shelfA, true).isDefault, isTrue);
    });

    test('are named by their extension and their own address', () {
      expect(shelfA, isNot(shelfB));
      expect(HomeLayout.shelfName('some.extension', 'top-albums'), shelfA);
      expect(
        HomeLayout.shelfName('some.extension', 'charts'),
        isNot(HomeLayout.shelfName('other.extension', 'charts')),
      );
    });

    test('are not sections and leave the section order alone', () {
      final layout = const HomeLayout()
          .withShelfVisible(shelfA, false)
          .withDiscoverOrder([shelfA]);

      expect(layout.sections.toSet(), HomeSection.values.toSet());
    });

    test('are kept when their extension is turned off and on again', () {
      const layout = HomeLayout();
      final off = layout.withFeedVisible('some.extension', false);

      expect(off.showsFeed('some.extension'), isFalse);
      expect(off.showsFeed('other.extension'), isTrue);
      expect(off.withFeedVisible('some.extension', true).isDefault, isTrue);
    });

    test('survive saving and reading the layout', () {
      final saved = const HomeLayout()
          .withShelfVisible(shelfA, false)
          .withFeedVisible('other.extension', false)
          .toJson();
      final read = HomeLayout.fromJson(saved);

      expect(read.showsShelf(shelfA), isFalse);
      expect(read.showsShelf(shelfB), isTrue);
      expect(read.showsFeed('other.extension'), isFalse);
    });
  });
}
