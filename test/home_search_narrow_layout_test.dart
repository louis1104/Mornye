import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

import 'support/search_results_fixture.dart';

/// What the Search tab paints, as text: every painting box with its global
/// rect and paint attributes, in paint order. Layout-only wrappers are left
/// out, so moving code between widgets keeps the fingerprint while any
/// change to the pixels changes it.
String _paintFingerprint(WidgetTester tester) {
  final lines = <String>[];
  String rect(RenderBox box) {
    final r = box.localToGlobal(Offset.zero) & box.size;
    return '${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)} '
        '${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)}';
  }

  void visit(RenderObject object) {
    if (object is RenderBox && object.hasSize) {
      final description = switch (object) {
        RenderParagraph() =>
          'text ${object.text.toStringDeep(minLevel: DiagnosticLevel.info)}',
        RenderDecoratedBox() => 'box ${object.decoration}',
        RenderPhysicalShape() =>
          'shape ${object.color} ${object.elevation} ${object.clipper}',
        RenderPhysicalModel() =>
          'model ${object.color} ${object.elevation} ${object.borderRadius}',
        RenderClipRRect() => 'clip ${object.borderRadius}',
        RenderClipPath() => 'path ${object.clipper}',
        RenderClipOval() => 'oval',
        RenderImage() => 'image',
        RenderOpacity() => 'opacity ${object.opacity}',
        RenderCustomPaint() =>
          'paint ${object.painter?.runtimeType} '
              '${object.foregroundPainter?.runtimeType}',
        _ => null,
      };
      if (description != null) lines.add('${rect(object)} $description');
    }
    object.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(HomeTab)));
  return lines.join('\n');
}

/// SHA-1 of each fingerprint, recorded on the base layout (commit 44cbb57b)
/// before search results gained cover grids and shelves on wide screens, with
/// the Material values re-recorded when sort and view became a grouped
/// toolbar, the Material desktop value when Home took M3's 24dp window
/// margin, the Mornye values when blue became the default accent, and all
/// values after Search became its own tab and Mornye search rows and filter
/// chips dropped content-layer Liquid Glass. Re-recorded when a short window
/// kept its title in the toolbar (landscape phones), Mornye tab titles moved
/// under the status bar and the desktop search bar cleared the title bar.
/// The Mornye phone and tablet values were re-recorded for the reference
/// phone's 20pt margin, 44pt search field and higher tab title.
/// The Material phone, landscape and tablet values were re-recorded for the
/// refreshed look's neutral surfaces, bold type, pills and plain result rows.
/// The Mornye and desktop values, stale since their last recording, were
/// re-recorded with it; that refresh did not change what they paint.
/// The Material phone and landscape values were re-recorded when the result
/// rows became boxed connected runs again; the others did not change.
/// The Material phone, landscape and tablet values were re-recorded when the
/// refreshed look took the scheme's tinted surfaces and selected container
/// back; only colours changed, the others did not change.
/// The Material phone and landscape values were re-recorded when the pinned
/// bar became see-through and took the page's title; the others did not.
/// The Material phone and landscape values were re-recorded when result row
/// boxes gained the press's ink surface, an unclipped, unpainted shape.
/// The Material desktop value was re-recorded when a Material computer took
/// the refreshed theme; the Mornye values did not change.
/// The Material tablet and desktop values were re-recorded when an artist
/// without a picture took the tonal placeholder there; the others did not.
/// The Material phone, tablet and desktop values were re-recorded when every
/// refreshed bar became see-through, header lines only; Mornye did not change.
/// The Material tablet and desktop values were re-recorded when their
/// filter chips took the phone's pill; the phone and Mornye did not change.
/// The Material desktop value was re-recorded when a computer's root header
/// grew 12 dp to rest its title whole; the rows below only moved down.
/// The Material tablet and desktop values were re-recorded when Search took
/// the phone's boxed runs and headings there; the phone and Mornye did not.
/// The Mornye desktop value was re-recorded when a song without a cover took
/// the cover's 4dp clip around its placeholder, for the artwork repair.
/// The Material values were re-recorded when a revealed row's fade became an
/// animated layer; without the old full-opacity lines they are the same.
/// The Material values were re-recorded when the section headings moved to
/// the page title's edge; the Mornye values did not change.
/// The Material values were re-recorded when the provider and Sort buttons
/// took the sizes of Flutter's Expressive buttons, and with them all but the
/// Mornye desktop value when the Tracks filter was named Songs.
/// The Material values were re-recorded when the page's ground moved behind
/// its scaffold, for the colours of an extension's page; the scaffold's own
/// line is the only one that changed.

/// A narrow layout must paint exactly these.
/// A deliberate change to
/// the phone rows records new values; the failure prints the fingerprint.
const _baseFingerprints = {
  'phone Material': '198000561c03eca60455af9828fd86a4e2076305',
  'phone Mornye': '76fe65ffbcfb67a2d56a529b499d26824be02e70',
  'landscape phone Material': '591d0769ac06b689e048933074aed1a50342bd3c',
  'landscape phone Mornye': 'd0dfeb72f651472f89046be9f4068dfa593bab5d',
  'portrait tablet Material': '304a27ee682db3fad58c1ca3277d324595718b38',
  'portrait tablet Mornye': '54bce867a3fe0ab6fb17d4ebbe9651f8f6694505',
  'narrow desktop window Material': '7406eaed04aa3365be89f88cb5d1a29c157c27e8',
  'narrow desktop window Mornye': 'd3b2980a6a943447275f0889b8191f51d60f6f74',
};

void main() {
  for (final mornye in [false, true]) {
    testWidgets('results land where the skeleton had them (Mornye: $mornye)', (
      tester,
    ) async {
      Future<void> search({required bool holdLoading}) => pumpSearchFixture(
        tester,
        size: const Size(411, 900),
        mornye: mornye,
        results: SearchFixtureResults(holdLoading: holdLoading),
        filters: searchFixtureAllFilters,
      );
      await search(holdLoading: true);

      final cover = find.descendant(
        of: find.byType(HomeSearchSkeleton),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SkeletonBox &&
              widget.width == widget.height &&
              widget.width > 40,
        ),
      );
      final loading = tester.getCenter(cover.first).dy;
      final heading = find.descendant(
        of: find.byType(HomeSearchSkeleton),
        matching: find.byWidgetPredicate(
          (widget) => widget is SkeletonBox && widget.height == 16,
        ),
      );
      // The page title's edge.
      final edge = mornye ? 20.0 : 24.0;
      expect(tester.getTopLeft(heading.first).dx, edge);

      await search(holdLoading: false);
      expect(
        tester.getCenter(find.byType(LocalOrNetworkCoverImage).first).dy,
        closeTo(loading, 1),
      );
      expect(tester.getTopLeft(find.text('Artists').last).dx, edge);
    });
  }

  testWidgets('an extension names the common filters in the app language', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('id')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await pumpSearchFixture(
      tester,
      size: const Size(800, 900),
      mornye: true,
      filters: const [
        SearchFilter(id: 'song', label: 'Songs'),
        SearchFilter(id: 'albums', label: 'Albums'),
        SearchFilter(id: 'video', label: 'Videos'),
      ],
    );
    final chips = [
      for (final chip in tester.widgetList<MornyeFilterChip>(
        find.byType(MornyeFilterChip),
      ))
        chip.label,
    ];
    final l10n = lookupAppLocalizations(const Locale('id'));
    expect(chips, [
      l10n.historyFilterAll,
      l10n.searchSongs,
      l10n.searchAlbums,
      'Videos',
    ]);
  });

  for (final (name, size, desktop) in [
    ('phone', const Size(430, 1400), false),
    ('landscape phone', const Size(932, 430), false),
    ('portrait tablet', const Size(800, 1280), false),
    ('narrow desktop window', const Size(820, 1400), true),
  ]) {
    for (final mornye in [false, true]) {
      final key = '$name ${mornye ? 'Mornye' : 'Material'}';
      testWidgets('Search results on a $key paint the base layout', (
        tester,
      ) async {
        await pumpSearchFixture(
          tester,
          size: size,
          mornye: mornye,
          desktop: desktop,
        );
        expect(find.text('Found artist 0'), findsOneWidget);
        // A Mornye computer sets collections as flat rows in columns.
        expect(
          find.byType(SliverGrid),
          desktop && mornye ? findsWidgets : findsNothing,
        );

        final fingerprint = _paintFingerprint(tester);
        final hash = sha1.convert(utf8.encode(fingerprint)).toString();
        final expected = _baseFingerprints[key];
        if (hash != expected) debugPrint('$key: $hash\n$fingerprint');
        expect(hash, expected);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
