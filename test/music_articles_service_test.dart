import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/services/music_articles_service.dart';

const _feed = MusicArticleFeed(
  id: 'mag',
  name: 'The Magazine',
  url: 'https://mag.example/feed',
);

String _rss(String items, {String extra = ''}) =>
    '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"
  xmlns:content="http://purl.org/rss/1.0/modules/content/"
  xmlns:media="http://search.yahoo.com/mrss/"
  xmlns:dc="http://purl.org/dc/elements/1.1/">
<channel><title>Magazine</title>$extra$items</channel></rss>''';

void main() {
  group('feed dates', () {
    test('read RSS dates in any zone', () {
      expect(
        parseFeedDate('Mon, 14 Dec 2026 10:30:00 GMT'),
        DateTime.utc(2026, 12, 14, 10, 30),
      );
      expect(
        parseFeedDate('Mon, 14 Dec 2026 12:30:00 +0200'),
        DateTime.utc(2026, 12, 14, 10, 30),
      );
      expect(
        parseFeedDate('14 Dec 2026 08:15 -0500'),
        DateTime.utc(2026, 12, 14, 13, 15),
      );
    });

    test('read the ISO dates of Atom', () {
      expect(
        parseFeedDate('2026-12-14T10:30:00Z'),
        DateTime.utc(2026, 12, 14, 10, 30),
      );
      expect(
        parseFeedDate('2026-12-14T12:30:00+02:00'),
        DateTime.utc(2026, 12, 14, 10, 30),
      );
    });

    test('are nothing when they are neither', () {
      expect(parseFeedDate(null), isNull);
      expect(parseFeedDate('  '), isNull);
      expect(parseFeedDate('yesterday'), isNull);
      expect(parseFeedDate('14 Foo 2026 10:00'), isNull);
    });
  });

  group('a feed', () {
    test('gives the title, link, date, picture and teaser of an item', () {
      final articles = parseMusicFeed(
        _rss('''
<item>
  <title>Fish &amp; Chips: a new record</title>
  <link>https://mag.example/a</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
  <description><![CDATA[<p>The band is <b>back</b> with a long-awaited
  album.</p><p>The post Fish appeared first on The Magazine.</p>
  ]]></description>
  <enclosure url="https://mag.example/a.jpg" type="image/jpeg" length="1"/>
</item>'''),
        _feed,
      );

      expect(articles, hasLength(1));
      final article = articles.single;
      expect(article.title, 'Fish & Chips: a new record');
      expect(article.url, 'https://mag.example/a');
      expect(article.source, 'The Magazine');
      expect(article.published, DateTime.utc(2026, 12, 14, 10, 30));
      expect(article.imageUrl, 'https://mag.example/a.jpg');
      expect(article.summary, 'The band is back with a long-awaited album.');
      expect(article.language, 'en');
    });

    test('takes the picture from the first place that has one', () {
      final articles = parseMusicFeed(
        _rss('''
<item>
  <title>Media</title><link>https://mag.example/1</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
  <media:content url="https://mag.example/1.png" medium="image"/>
</item>
<item>
  <title>Thumbnail</title><link>https://mag.example/2</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
  <media:thumbnail url="https://mag.example/2.jpg"/>
</item>
<item>
  <title>In the text</title><link>https://mag.example/3</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
  <content:encoded><![CDATA[
    <img src="https://mag.example/pixel.gif" width="1" height="1">
    <img data-src="https://mag.example/3.webp" width="600">
  ]]></content:encoded>
</item>
<item>
  <title>A sound, not a picture</title><link>https://mag.example/4</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
  <enclosure url="https://mag.example/4.mp3" type="audio/mpeg" length="1"/>
</item>
<item>
  <title>No picture at all</title><link>https://mag.example/5</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
</item>'''),
        _feed,
      );

      expect(
        [for (final a in articles) a.imageUrl],
        [
          'https://mag.example/1.png',
          'https://mag.example/2.jpg',
          'https://mag.example/3.webp',
          null,
          null,
        ],
      );
    });

    test('falls back to the guid for the link', () {
      final articles = parseMusicFeed(
        _rss('''
<item>
  <title>Guid only</title>
  <guid isPermaLink="true">https://mag.example/guid</guid>
  <dc:date>2026-12-14T10:30:00Z</dc:date>
</item>
<item>
  <title>Not a link</title>
  <guid isPermaLink="false">abc-123</guid>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
</item>'''),
        _feed,
      );

      expect(articles.map((a) => a.url), ['https://mag.example/guid']);
    });

    test('leaves out charts, items without a date and empty titles', () {
      final articles = parseMusicFeed(
        _rss('''
<item>
  <title>1. Artist - Song</title><link>https://mag.example/chart</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
</item>
<item>
  <title>No date</title><link>https://mag.example/nodate</link>
</item>
<item>
  <title>  </title><link>https://mag.example/notitle</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
</item>
<item>
  <title>2026 in review</title><link>https://mag.example/ok</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
</item>'''),
        _feed,
      );

      expect(articles.map((a) => a.title), ['2026 in review']);
    });

    test('reads Atom entries too', () {
      final articles = parseMusicFeed('''<?xml version="1.0"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Magazine</title>
  <entry>
    <title>An entry</title>
    <link rel="self" href="https://mag.example/self"/>
    <link rel="alternate" href="https://mag.example/entry"/>
    <published>2026-12-14T10:30:00Z</published>
    <summary>Short and sweet.</summary>
  </entry>
</feed>''', _feed);

      expect(articles, hasLength(1));
      expect(articles.single.url, 'https://mag.example/entry');
      expect(articles.single.summary, 'Short and sweet.');
      expect(articles.single.published, DateTime.utc(2026, 12, 14, 10, 30));
    });

    test('is read even when it holds entities XML does not know', () {
      final articles = parseMusicFeed(
        _rss('''
<item>
  <title>Rock &amp; Roll&nbsp;now &raquo; today & tomorrow</title>
  <link>https://mag.example/entities</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
</item>'''),
        _feed,
      );

      expect(articles, hasLength(1));
      expect(articles.single.title, contains('Rock & Roll'));
      expect(articles.single.title, contains('today & tomorrow'));
    });

    test('gives nothing when it is not a feed', () {
      expect(parseMusicFeed('<html><body>Not found', _feed), isEmpty);
      expect(parseMusicFeed('', _feed), isEmpty);
      expect(parseMusicFeed(_rss(''), _feed), isEmpty);
    });

    test('shortens a long teaser at a word', () {
      final text = List.filled(60, 'wordy').join(' ');
      final articles = parseMusicFeed(
        _rss('''
<item>
  <title>Long</title><link>https://mag.example/long</link>
  <pubDate>Mon, 14 Dec 2026 10:30:00 GMT</pubDate>
  <description>$text</description>
</item>'''),
        _feed,
      );

      final summary = articles.single.summary;
      expect(summary.length, lessThanOrEqualTo(161));
      expect(summary, endsWith('…'));
      expect(summary, isNot(contains('wor…')));
    });
  });

  group('the latest articles', () {
    final now = DateTime.utc(2026, 12, 15, 12);

    /// [days] days from now, before it when negative.
    DateTime at(num days) => now.add(Duration(minutes: (days * 1440).round()));

    String item(String title, String url, DateTime published) =>
        '''
<item><title>$title</title><link>$url</link>
<pubDate>${_httpDate(published)}</pubDate></item>''';

    MusicArticlesService service(
      Map<String, String?> bodies, {
      List<String>? asked,
    }) => MusicArticlesService(
      now: () => now,
      client: MockClient((request) async {
        asked?.add(request.url.toString());
        final body = bodies[request.url.toString()];
        if (body == null) return http.Response('Not found', 404);
        return http.Response(body, 200);
      }),
    );

    const first = MusicArticleFeed(
      id: 'first',
      name: 'First',
      url: 'https://first.example/feed',
    );
    const second = MusicArticleFeed(
      id: 'second',
      name: 'Second',
      url: 'https://second.example/feed',
      language: 'fr',
    );

    test('alternate between the magazines, the newest first', () async {
      final articles = await service({
        first.url: _rss(
          [
            item('F1', 'https://first.example/1', at(0)),
            item('F2', 'https://first.example/2', at(-1)),
            item('F3', 'https://first.example/3', at(-2)),
          ].join(),
        ),
        second.url: _rss(
          [
            item('S1', 'https://second.example/1', at(-0.5)),
            item('S2', 'https://second.example/2', at(-1.5)),
          ].join(),
        ),
      }).latest(feeds: const [first, second]);

      expect(articles.map((a) => a.title), ['F1', 'S1', 'F2', 'S2', 'F3']);
      expect(articles[1].language, 'fr');
    });

    test('drop what is old, from the future or listed twice', () async {
      final articles = await service({
        first.url: _rss(
          [
            item('Fresh', 'https://first.example/fresh', at(-2)),
            item('Old', 'https://first.example/old', at(-40)),
            item('Future', 'https://first.example/future', at(5)),
            item('Twice', 'https://first.example/twice', at(-3)),
          ].join(),
        ),
        second.url: _rss(
          [
            item('Twice again', 'https://first.example/twice', at(-3)),
            item('Other', 'https://second.example/other', at(-4)),
          ].join(),
        ),
      }).latest(feeds: const [first, second]);

      expect(articles.map((a) => a.title), ['Fresh', 'Other', 'Twice']);
    });

    test('keep only the newest of a magazine', () async {
      final articles = await service({
        first.url: _rss(
          [
            for (var i = 0; i < 9; i++)
              item('F$i', 'https://first.example/$i', at(-i)),
          ].join(),
        ),
      }).latest(feeds: const [first], perFeed: 4);

      expect(articles.map((a) => a.title), ['F0', 'F1', 'F2', 'F3']);
    });

    test('skip a magazine that cannot be read', () async {
      final articles = await service({
        first.url: _rss(item('F1', 'https://first.example/1', at(0))),
        second.url: null,
      }).latest(feeds: const [first, second]);

      expect(articles.map((a) => a.title), ['F1']);
    });

    test('fail when no magazine can be read', () async {
      await expectLater(
        service({}).latest(feeds: const [first, second]),
        throwsStateError,
      );
    });

    test('ask every magazine once', () async {
      final asked = <String>[];
      await service({
        first.url: _rss(item('F1', 'https://first.example/1', at(0))),
        second.url: _rss(item('S1', 'https://second.example/1', at(0))),
      }, asked: asked).latest(feeds: const [first, second]);

      expect(asked..sort(), [first.url, second.url]);
    });

    test('ship with magazines that have a feed address', () {
      expect(defaultMusicArticleFeeds.length, greaterThanOrEqualTo(6));
      final ids = defaultMusicArticleFeeds.map((feed) => feed.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      for (final feed in defaultMusicArticleFeeds) {
        expect(Uri.parse(feed.url).scheme, 'https', reason: feed.name);
        expect(feed.name, isNotEmpty);
        expect(feed.language, hasLength(2));
      }
    });
  });
}

/// A date as an RSS feed writes it, GMT.
String _httpDate(DateTime at) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final utc = at.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[utc.weekday - 1]}, ${two(utc.day)} ${months[utc.month - 1]} '
      '${utc.year} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT';
}
