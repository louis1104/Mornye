import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/music_articles_service.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:url_launcher/url_launcher.dart';

/// A row of music articles to scroll through. A card shows the article's
/// picture, its title and its magazine; a tap opens the article in the
/// browser.
class MusicArticlesShelf extends StatelessWidget {
  const MusicArticlesShelf({
    super.key,
    required this.articles,
    required this.inset,
    this.cardWidth = 232,
  });

  final List<MusicArticle> articles;

  /// The margin before the first card and after the last.
  final double inset;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final pictureHeight = cardWidth * 9 / 16;
    return SizedBox(
      height: pictureHeight + 96 * textScale.clamp(1, 1.4),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: inset),
        itemCount: articles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) => MusicArticleCard(
          article: articles[index],
          width: cardWidth,
          pictureHeight: pictureHeight,
        ),
      ),
    );
  }
}

/// One article: picture or a tinted tile with the magazine's initial, then
/// the title, then the magazine and the day.
class MusicArticleCard extends StatelessWidget {
  const MusicArticleCard({
    super.key,
    required this.article,
    required this.width,
    required this.pictureHeight,
  });

  final MusicArticle article;
  final double width;
  final double pictureHeight;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final uri = Uri.tryParse(article.url);
    var opened = false;
    if (uri != null) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened) {
      // Nothing can open the page: the link goes to the clipboard instead,
      // and is shown either way.
      try {
        await Clipboard.setData(ClipboardData(text: article.url));
      } catch (_) {
        // A device without a clipboard still gets the address on screen.
      }
      messenger?.showSnackBar(SnackBar(content: Text(article.url)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final day = DateFormat.MMMd(locale).format(article.published.toLocal());
    final image = article.imageUrl;
    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        label: '${article.title}, ${article.source}',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: width,
                  height: pictureHeight,
                  child: image == null
                      ? _SourceTile(source: article.source)
                      : CachedCoverImage(
                          imageUrl: image,
                          width: width,
                          height: pictureHeight,
                          memCacheWidth: (width * 2).round(),
                          // A picture that cannot load gives way to the
                          // magazine's tile.
                          errorWidget: (_, _, _) =>
                              _SourceTile(source: article.source),
                          placeholder: (_, _) =>
                              ColoredBox(color: colorScheme.surfaceContainer),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                article.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${article.source} · $day',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The stand-in for an article without a picture: a tint taken from the
/// magazine's name, with its initial.
class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tints = [
      colorScheme.primaryContainer,
      colorScheme.secondaryContainer,
      colorScheme.tertiaryContainer,
      colorScheme.surfaceContainerHighest,
    ];
    final tint = tints[source.codeUnits.fold<int>(0, (a, b) => a + b) % 4];
    final initial = source.trim().isEmpty
        ? '♪'
        : source.trim().substring(0, 1).toUpperCase();
    return ColoredBox(
      color: tint,
      child: Center(
        child: Text(
          initial,
          style: Theme.of(context).textTheme.displaySmall?.copyWith(
            color: colorScheme.onSurface.withValues(alpha: 0.55),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
