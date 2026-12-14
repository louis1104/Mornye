import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/home_layout.dart';

void main() {
  group('extension feeds section', () {
    test('ships off, as the other optional sections do', () {
      expect(HomeLayout.offByDefault, contains(HomeSection.extensionFeeds));
      const layout = HomeLayout();

      expect(layout.shows(HomeSection.extensionFeeds), isFalse);
      expect(
        layout
            .withVisible(HomeSection.extensionFeeds, true)
            .shows(HomeSection.extensionFeeds),
        isTrue,
      );
    });

    test('takes its shipped place after the new releases', () {
      final sections = const HomeLayout().sections;

      expect(
        sections.indexOf(HomeSection.extensionFeeds),
        sections.indexOf(HomeSection.newReleases) + 1,
      );
    });
  });

  group('feeds of single extensions', () {
    test('show until the extension is turned off', () {
      const layout = HomeLayout();
      final off = layout.withFeedVisible('some.extension', false);

      expect(layout.showsFeed('some.extension'), isTrue);
      expect(off.showsFeed('some.extension'), isFalse);
      expect(off.showsFeed('other.extension'), isTrue);
      expect(
        off.withFeedVisible('some.extension', true).showsFeed('some.extension'),
        isTrue,
      );
    });

    test('turning one back on leaves the default layout', () {
      final layout = const HomeLayout()
          .withFeedVisible('some.extension', false)
          .withFeedVisible('some.extension', true);

      expect(layout.isDefault, isTrue);
    });

    test('are not sections and leave the section order alone', () {
      final layout = const HomeLayout().withFeedVisible(
        'some.extension',
        false,
      );

      expect(layout.sections, HomeSection.values);
      expect(layout.isDefault, isFalse);
    });

    test('are kept when the sections are reordered', () {
      final layout = const HomeLayout()
          .withFeedVisible('some.extension', false)
          .withOrder(HomeSection.values.reversed.toList());

      expect(layout.showsFeed('some.extension'), isFalse);
    });

    test('survive saving and reading the layout', () {
      final saved = const HomeLayout()
          .withFeedVisible('some.extension', false)
          .toJson();
      final read = HomeLayout.fromJson(saved);

      expect(read.showsFeed('some.extension'), isFalse);
      expect(read.showsFeed('other.extension'), isTrue);
    });
  });
}
