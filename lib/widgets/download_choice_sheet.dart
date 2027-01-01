import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart' show normalizeRemoteHttpUrl;
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/download_from/last_quality.dart';
import 'package:mornye/widgets/sheet_pages.dart';

/// The menu that asks how a song is downloaded, in two plain steps: where
/// from, then how good. Both have an answer already (the extension a
/// download takes on its own, and the quality picked last time from it), the
/// summary says what the button will do, and nothing downloads until it is
/// pressed.
class DownloadChoiceSheet extends ConsumerStatefulWidget {
  const DownloadChoiceSheet({
    super.key,
    required this.title,
    this.artist,
    this.cover,
    this.recommended,
    required this.onPicked,
  });

  /// The song, or what the download holds when it is more than one.
  final String title;
  final String? artist;

  /// The song's cover, read over http.
  final String? cover;

  /// The extension the caller would take the song from.
  final String? recommended;

  /// Told when Download is pressed; the sheet closes after it.
  final void Function(String quality, String service) onPicked;

  /// Asks, and runs [onSelect] once Download was pressed; true then. It is
  /// the next page of [flow], or of a menu that waits for one.
  static Future<bool> show(
    BuildContext context, {
    SheetFlow? flow,
    required String title,
    String? artist,
    String? cover,
    String? recommended,
    required void Function(String quality, String service) onSelect,
  }) async {
    (String, String)? picked;
    DownloadChoiceSheet sheet() => DownloadChoiceSheet(
      title: title,
      artist: artist,
      cover: normalizeRemoteHttpUrl(cover),
      recommended: recommended,
      onPicked: (quality, service) => picked = (quality, service),
    );
    if (flow != null) {
      await flow.step<void>((_) => sheet()).ask();
    } else if (SheetPagesController.takeOver<void>((_) => sheet())
        case final page?) {
      await page;
    } else if (isDesktopPlatform || MediaQuery.sizeOf(context).width >= 700) {
      await showAppDialog<void>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          constraints: const BoxConstraints(maxWidth: 520),
          child: sheet(),
        ),
      );
    } else {
      await showAppModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: MediaQuery.sizeOf(context).height * .92,
        ),
        builder: (_) => sheet(),
      );
    }
    if (picked case (final quality, final service)) {
      onSelect(quality, service);
      return true;
    }
    return false;
  }

  @override
  ConsumerState<DownloadChoiceSheet> createState() =>
      _DownloadChoiceSheetState();
}

class _DownloadChoiceSheetState extends ConsumerState<DownloadChoiceSheet> {
  String? _service;

  /// What was picked by hand for the service chosen; null follows the usual.
  String? _quality;

  List<Extension> get _sources =>
      ref.read(extensionProvider).downloadProviders();

  /// The extension a download takes on its own, empty without any.
  String get _usual => resolveEffectiveDownloadService(
    ref.read(settingsProvider).defaultService,
    ref.read(extensionProvider),
    recommendedService: widget.recommended,
  );

  @override
  void initState() {
    super.initState();
    _service = _usual;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sources.forEach(_ask);
    });
  }

  /// Asks the service of [extension] whether it answers.
  void _ask(Extension extension) {
    if (!extension.hasServiceHealth) return;
    unawaited(
      ref.read(extensionProvider.notifier).checkExtensionHealth(extension.id),
    );
  }

  void _chooseSource(Extension extension) {
    if (_service == extension.id) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _service = extension.id;
      _quality = null;
    });
    _ask(extension);
  }

  /// The quality the download takes: the one picked here, else the one of
  /// the last download from [source], else the saved quality, else the first
  /// the source offers.
  String? _qualityOf(Extension source) {
    final ids = [for (final option in source.qualityOptions) option.id];
    if (ids.isEmpty) return null;
    for (final id in [
      _quality,
      ref.watch(lastQualityProvider)[source.id],
      ref.watch(settingsProvider.select((s) => s.audioQuality)),
    ]) {
      if (id != null && ids.contains(id)) return id;
    }
    return ids.first;
  }

  void _download(Extension source) {
    final quality = _qualityOf(source);
    unawaited(HapticFeedback.lightImpact());
    if (quality != null) {
      ref.read(lastQualityProvider.notifier).remember(source.id, quality);
    }
    // A source without a choice of qualities downloads at the saved one.
    widget.onPicked(
      quality ?? ref.read(settingsProvider).audioQuality,
      source.id,
    );
    if (SheetPageScope.innerOf(context) != null) {
      SheetFlow.answer(context);
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Leaves for the store of extensions, when the app has one.
  void _browse() {
    final navigator = Navigator.of(context);
    if (ShellNavigationService.requestTab(ShellTab.repository)) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      extensionProvider.select((s) => (s.extensions, s.providerPriority)),
    );
    final health = ref.watch(
      extensionProvider.select((state) => state.healthStatuses),
    );
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final sources = _sources;
    // One that was added or taken away meanwhile.
    if (!sources.any((e) => e.id == _service)) _service = _usual;
    final source = sources.where((e) => e.id == _service).firstOrNull;
    final qualityId = source == null ? null : _qualityOf(source);
    final options = source?.qualityOptions ?? const <QualityOption>[];
    final chosen = options.where((o) => o.id == qualityId).firstOrNull;
    final summary = source == null
        ? null
        : chosen == null
        ? l10n.downloadChooseSummarySaved(source.displayName)
        : l10n.downloadChooseSummary(
            qualityOptionDisplay(context, chosen).label,
            source.displayName,
          );
    final last = source == null
        ? null
        : ref.watch(lastQualityProvider)[source.id];

    Widget heading(String number, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 11,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              number,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    // On a page of a menu the way back is in the header, as on every page.
    final inner = SheetPageScope.innerOf(context) != null;
    final artist = widget.artist;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inner) ...[
            const AppSheetHandle(),
            SheetPageHeader(
              title: widget.title,
              subtitle: artist == null || artist.isEmpty ? null : artist,
            ),
          ] else
            _Header(
              title: widget.title,
              artist: widget.artist,
              cover: widget.cover,
            ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading('1', l10n.downloadChooseSource),
                  if (sources.isEmpty)
                    _NoSources(
                      onAdd:
                          ref.watch(
                            settingsProvider.select(
                              (s) => s.showExtensionStore,
                            ),
                          )
                          ? _browse
                          : null,
                    )
                  else
                    for (final extension in sources)
                      _ChoiceRow(
                        key: ValueKey('source-${extension.id}'),
                        selected: extension.id == _service,
                        leading: _SourceIcon(path: extension.iconPath),
                        title: extension.displayName,
                        subtitle: _status(
                          context,
                          extension,
                          health[extension.id]?.status,
                        ),
                        tag: extension.id == widget.recommended
                            ? l10n.choiceRecommended
                            : null,
                        onTap: () => _chooseSource(extension),
                      ),
                  if (source != null) ...[
                    heading('2', l10n.downloadChooseQuality),
                    if (options.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                        child: Text(
                          l10n.downloadNoQualityChoices,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    for (final option in options)
                      _ChoiceRow(
                        key: ValueKey('quality-${option.id}'),
                        selected: option.id == qualityId,
                        leading: Icon(
                          qualityOptionDisplay(context, option).icon,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        title: qualityOptionDisplay(context, option).label,
                        subtitle: qualityOptionDisplay(
                          context,
                          option,
                        ).description,
                        tag: option.id == last
                            ? l10n.downloadChooseLastUsed
                            : null,
                        onTap: () => setState(() => _quality = option.id),
                      ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (summary != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      summary,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                FilledButton.icon(
                  key: const ValueKey('download-choice-button'),
                  onPressed: source == null ? null : () => _download(source),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(l10n.dialogDownload),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// What a service says about itself in words, instead of a coloured dot.
  String? _status(BuildContext context, Extension extension, String? status) {
    if (!extension.hasServiceHealth) return null;
    final l10n = context.l10n;
    return switch (status) {
      'online' => l10n.extensionHealthServiceOnline,
      'degraded' => l10n.extensionHealthServiceDegraded,
      'offline' => l10n.extensionHealthServiceOffline,
      _ => l10n.extensionHealthServiceUnknown,
    };
  }
}

/// The song the download is for.
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.artist,
    required this.cover,
  });

  final String title;
  final String? artist;
  final String? cover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final side = 56 * MediaQuery.devicePixelRatioOf(context);
    final fallback = Container(
      width: 56,
      height: 56,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, color: scheme.onSurfaceVariant),
    );
    final subtitle = artist;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: cover == null
                ? fallback
                : Image.network(
                    cover!,
                    width: 56,
                    height: 56,
                    cacheWidth: side.ceil(),
                    cacheHeight: side.ceil(),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback,
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One answer to pick among a few, marked by a filled circle.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    super.key,
    required this.selected,
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.tag,
  });

  final bool selected;
  final Widget leading;
  final String title;
  final String? subtitle;

  /// A word beside the title, such as what was picked last time.
  final String? tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer.withValues(alpha: .5)
                : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              SizedBox(width: 28, child: Center(child: leading)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (tag != null)
                          Text(
                            tag!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                      ],
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? scheme.primary : scheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An extension's own icon, or a plain glyph without one.
class _SourceIcon extends StatelessWidget {
  const _SourceIcon({this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.cloud_download_outlined,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final path = this.path;
    if (path == null) return fallback;
    final cache = (24 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.file(
        File(path),
        width: 24,
        height: 24,
        cacheWidth: cache,
        cacheHeight: cache,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// What stands in the place of the sources while there is none.
class _NoSources extends StatelessWidget {
  const _NoSources({required this.onAdd});

  /// Opens the store; null where the app has none.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.extensionsNoDownloadProvider),
          const SizedBox(height: 4),
          Text(
            l10n.storeAddRepoDescription,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (onAdd != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.downloadFromAdd),
            ),
          ],
        ],
      ),
    );
  }
}

/// Icon, localized label and description of a download quality option.
({IconData icon, String label, String description}) qualityOptionDisplay(
  BuildContext context,
  QualityOption quality,
) {
  final l10n = context.l10n;
  final id = quality.id.toUpperCase();
  return switch (id) {
    'LOSSLESS' => (
      icon: Icons.music_note,
      label: l10n.qualityFlacLossless,
      description: l10n.qualityFlacLosslessSubtitle,
    ),
    'HI_RES' => (
      icon: Icons.high_quality,
      label: l10n.qualityHiResFlac,
      description: l10n.qualityHiResFlacSubtitle,
    ),
    'HI_RES_LOSSLESS' => (
      icon: Icons.four_k,
      label: l10n.qualityHiResFlacMax,
      description: l10n.qualityHiResFlacMaxSubtitle,
    ),
    _ => (
      icon: id.startsWith('MP3_') || id == 'MP3'
          ? Icons.audiotrack
          : id.startsWith('OPUS_') || id == 'OPUS'
          ? Icons.graphic_eq
          : Icons.music_note,
      label: quality.label,
      description: quality.description ?? '',
    ),
  };
}
