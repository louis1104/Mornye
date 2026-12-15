import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:mornye/utils/logger.dart';
import 'package:xml/xml.dart';

final _log = AppLogger('MusicArticles');

/// A music magazine's public feed.
class MusicArticleFeed {
  const MusicArticleFeed({
    required this.id,
    required this.name,
    required this.url,
    this.language = 'en',
  });

  final String id;
  final String name;
  final String url;

  /// The language its articles are written in, as a two-letter code.
  final String language;
}

/// The magazines Home reads from. A feed that cannot be read is skipped.
const defaultMusicArticleFeeds = [
  MusicArticleFeed(
    id: 'quietus',
    name: 'The Quietus',
    url: 'https://thequietus.com/feed',
  ),
  MusicArticleFeed(
    id: 'mixmag',
    name: 'Mixmag',
    url: 'https://mixmag.net/rss.xml',
  ),
  MusicArticleFeed(
    id: 'fact',
    name: 'FACT',
    url: 'https://www.factmag.com/feed/',
  ),
  MusicArticleFeed(
    id: 'best-fit',
    name: 'The Line of Best Fit',
    url: 'https://www.thelineofbestfit.com/feed',
  ),
  MusicArticleFeed(
    id: 'daily',
    name: 'Bandcamp Daily',
    url: 'https://daily.bandcamp.com/feed',
  ),
  MusicArticleFeed(
    id: 'clash',
    name: 'Clash',
    url: 'https://www.clashmusic.com/feed/',
  ),
  MusicArticleFeed(
    id: 'npr',
    name: 'NPR Music',
    url: 'https://feeds.npr.org/1039/rss.xml',
  ),
  MusicArticleFeed(
    id: 'dj-mag',
    name: 'DJ Mag',
    url: 'https://djmag.com/feed',
  ),
  MusicArticleFeed(
    id: 'magic',
    name: 'Magic RPM',
    url: 'https://www.magicrpm.com/feed/',
    language: 'fr',
  ),
  MusicArticleFeed(
    id: 'tsugi',
    name: 'Tsugi',
    url: 'https://tsugi.fr/feed/',
    language: 'fr',
  ),
];

/// One article of a music magazine, to open in the browser.
class MusicArticle {
  const MusicArticle({
    required this.title,
    required this.url,
    required this.source,
    required this.published,
    this.imageUrl,
    this.summary = '',
    this.language = 'en',
  });

  final String title;
  final String url;

  /// The magazine's name.
  final String source;
  final DateTime published;
  final String? imageUrl;

  /// A short plain-text teaser, possibly empty.
  final String summary;
  final String language;
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

final _rfc822 = RegExp(
  r'^(?:[A-Za-z]{3},?\s+)?(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+'
  r'(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(GMT|UTC|UT|Z|[+-]\d{4})?',
);

/// A feed date, RFC 822 as RSS has it or ISO 8601 as Atom has it; null when
/// it is neither.
DateTime? parseFeedDate(String? text) {
  final value = text?.trim() ?? '';
  if (value.isEmpty) return null;
  final match = _rfc822.firstMatch(value);
  if (match != null) {
    final month = _months[match.group(2)!.toLowerCase()];
    if (month == null) return null;
    var date = DateTime.utc(
      int.parse(match.group(3)!),
      month,
      int.parse(match.group(1)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
      int.tryParse(match.group(6) ?? '') ?? 0,
    );
    final zone = match.group(7) ?? '';
    if (zone.length == 5 && (zone.startsWith('+') || zone.startsWith('-'))) {
      final minutes =
          int.parse(zone.substring(1, 3)) * 60 + int.parse(zone.substring(3));
      date = zone.startsWith('+')
          ? date.subtract(Duration(minutes: minutes))
          : date.add(Duration(minutes: minutes));
    }
    return date;
  }
  return DateTime.tryParse(value)?.toUtc();
}

String _plain(String markup) => html
    .parseFragment(markup)
    .text!
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _shortened(String text, int limit) {
  if (text.length <= limit) return text;
  final cut = text.substring(0, limit);
  final space = cut.lastIndexOf(' ');
  return '${space > limit * 0.6 ? cut.substring(0, space) : cut}…';
}

final _imageFile = RegExp(r'\.(?:jpe?g|png|webp|gif|avif)(?:\?|$)');
final _notAPicture = RegExp(r'pixel|tracking|beacon|1x1|undefined|spacer');

String? _httpUrl(String? value) {
  final url = value?.trim() ?? '';
  final scheme = Uri.tryParse(url)?.scheme;
  return scheme == 'https' || scheme == 'http' ? url : null;
}

final _imageTag = RegExp(r'<img\b[^>]*>', caseSensitive: false);
final _attribute = RegExp(r'([\w:-]+)\s*=\s*(?:"([^"]*)"|' "'([^']*)')");

/// The first real picture in a piece of markup: not a tracking pixel. Read
/// with patterns, since a full article's markup is long.
String? _imageIn(String? markup) {
  if (markup == null || !markup.contains('<img')) return null;
  for (final tag in _imageTag.allMatches(markup).take(8)) {
    final attributes = {
      for (final match in _attribute.allMatches(tag.group(0)!))
        match.group(1)!.toLowerCase(): match.group(2) ?? match.group(3) ?? '',
    };
    final url = _httpUrl(_decoded(attributes['src'] ?? attributes['data-src']));
    if (url == null || _notAPicture.hasMatch(url.toLowerCase())) continue;
    final width = int.tryParse(attributes['width'] ?? '');
    final height = int.tryParse(attributes['height'] ?? '');
    if ((width != null && width <= 2) || (height != null && height <= 2)) {
      continue;
    }
    return url;
  }
  return null;
}

String? _decoded(String? value) => value?.replaceAll('&amp;', '&');

String? _imageOf(XmlElement item, {String? body, String? content}) {
  for (final element in item.childElements) {
    final name = element.name.qualified;
    final url = _httpUrl(element.getAttribute('url'));
    if (url == null) continue;
    final type = (element.getAttribute('type') ?? '').toLowerCase();
    final medium = (element.getAttribute('medium') ?? '').toLowerCase();
    final pictureLike =
        type.startsWith('image') ||
        medium == 'image' ||
        (type.isEmpty && medium.isEmpty && _imageFile.hasMatch(url));
    if ((name == 'enclosure' || name == 'media:content') && pictureLike) {
      return url;
    }
    if (name == 'media:thumbnail') return url;
  }
  return _imageIn(content) ?? _imageIn(body);
}

String? _linkOf(XmlElement item) {
  for (final link in item.findElements('link')) {
    final rel = link.getAttribute('rel');
    final href = _httpUrl(link.getAttribute('href'));
    if (href != null && (rel == null || rel == 'alternate')) return href;
    final text = _httpUrl(link.innerText);
    if (text != null) return text;
  }
  return _httpUrl(item.getElement('guid')?.innerText);
}

final _strayEntity = RegExp(
  r'&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)[A-Za-z][A-Za-z0-9]*;',
);
final _bareAmpersand = RegExp(r'&(?![A-Za-z#][A-Za-z0-9]*;)');

/// [body] without what makes a feed invalid XML more often than not: HTML
/// entities XML does not know, as "&nbsp;", and ampersands that stand alone.
String _repaired(String body) => body
    .replaceAll(_strayEntity, ' ')
    .replaceAll(_bareAmpersand, '&amp;');

XmlDocument? _document(String body) {
  try {
    return XmlDocument.parse(body);
  } on XmlException {
    try {
      return XmlDocument.parse(_repaired(body));
    } on XmlException {
      return null;
    }
  }
}

/// The articles of a feed's [body] (RSS or Atom); none when it cannot be
/// read. A chart entry, as "1. Artist - Song", is not an article.
List<MusicArticle> parseMusicFeed(String body, MusicArticleFeed feed) {
  final document = _document(body);
  if (document == null) return const [];
  final articles = <MusicArticle>[];
  final items = [
    ...document.findAllElements('item'),
    ...document.findAllElements('entry'),
  ];
  for (final item in items) {
    final title = _plain(item.getElement('title')?.innerText ?? '');
    final url = _linkOf(item);
    if (title.isEmpty || url == null) continue;
    if (RegExp(r'^\d{1,3}\.\s').hasMatch(title)) continue;
    final published =
        parseFeedDate(item.getElement('pubDate')?.innerText) ??
        parseFeedDate(item.getElement('dc:date')?.innerText) ??
        parseFeedDate(item.getElement('published')?.innerText) ??
        parseFeedDate(item.getElement('updated')?.innerText);
    if (published == null) continue;
    final description =
        item.getElement('description')?.innerText ??
        item.getElement('summary')?.innerText;
    final content =
        item.getElement('content:encoded')?.innerText ??
        item.getElement('content')?.innerText;
    final summary = _plain(description ?? '')
        .replaceAll(RegExp(r'The post .* appeared first on .*$'), '')
        .trim();
    articles.add(
      MusicArticle(
        title: title,
        url: url,
        source: feed.name,
        published: published,
        imageUrl: _imageOf(item, body: description, content: content),
        summary: _shortened(summary, 160),
        language: feed.language,
      ),
    );
  }
  return articles;
}

/// [parseMusicFeed] in an isolate of its own. This is a function with
/// nothing else in its scope, so that the closure carries only the text and
/// the feed, which an isolate can be sent.
Future<List<MusicArticle>> _parseOffThread(
  String body,
  MusicArticleFeed feed,
) => Isolate.run(() => parseMusicFeed(body, feed));

/// Reads music magazines' feeds and puts their newest articles in one list.
class MusicArticlesService {
  MusicArticlesService({http.Client? client, DateTime Function()? now})
    : _client = client,
      _now = now ?? DateTime.now;

  final http.Client? _client;
  final DateTime Function() _now;

  /// The newest articles of [feeds], one magazine after another so that no
  /// magazine fills the top: the newest of each first, then the second
  /// newest of each, and so on. Throws when no feed could be read.
  Future<List<MusicArticle>> latest({
    List<MusicArticleFeed> feeds = defaultMusicArticleFeeds,
    Duration maxAge = const Duration(days: 21),
    int perFeed = 6,
  }) async {
    final answers = await Future.wait([
      for (final feed in feeds) _read(feed),
    ]);
    if (answers.every((answer) => answer == null)) {
      throw StateError('No music feed could be read');
    }
    final now = _now().toUtc();
    final perSource = <List<MusicArticle>>[];
    final seen = <String>{};
    for (final answer in answers) {
      final fresh = [
        for (final article in answer ?? const <MusicArticle>[])
          if (now.difference(article.published) <= maxAge &&
              article.published.difference(now) < const Duration(days: 1) &&
              seen.add(article.url))
            article,
      ]..sort((a, b) => b.published.compareTo(a.published));
      if (fresh.isNotEmpty) perSource.add(fresh.take(perFeed).toList());
    }
    final rounds = <MusicArticle>[];
    for (var round = 0; round < perFeed; round++) {
      final inRound = [
        for (final list in perSource)
          if (round < list.length) list[round],
      ]..sort((a, b) => b.published.compareTo(a.published));
      rounds.addAll(inRound);
    }
    return rounds;
  }

  Future<List<MusicArticle>?> _read(MusicArticleFeed feed) async {
    final client = _client ?? http.Client();
    try {
      final response = await client
          .get(
            Uri.parse(feed.url),
            headers: const {
              'Accept': 'application/rss+xml, application/xml, text/xml, */*',
              'User-Agent': 'Mozilla/5.0 (compatible; MornyeFeedReader/1.0)',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      // Long feeds are read off the interface's thread.
      return await _parseOffThread(body, feed);
    } catch (error) {
      _log.d('Feed ${feed.name} unreadable: $error');
      return null;
    } finally {
      if (_client == null) client.close();
    }
  }
}
