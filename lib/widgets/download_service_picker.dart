import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/widgets/download_choice_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

/// Where every download starts: asks where from and how good, and runs the
/// answer. The menu itself is [DownloadChoiceSheet].
abstract final class DownloadServicePicker {
  /// Asks for one song, whose [coverUrl] shows in the menu, or for several,
  /// of whose [covers] the first one shows. It is the next page of [flow] or
  /// of the menu it is chosen in, and true once [onSelect] ran.
  static Future<bool> show(
    BuildContext context, {
    SheetFlow? flow,
    String? trackName,
    String? artistName,
    String? coverUrl,
    Iterable<String?>? covers,
    String? recommendedService,
    required void Function(String quality, String service) onSelect,
  }) => DownloadChoiceSheet.show(
    context,
    flow: flow,
    title: trackName ?? context.l10n.downloadFrom,
    artist: artistName,
    cover: [
      coverUrl,
      ...?covers,
    ].where((cover) => cover != null && cover.isNotEmpty).firstOrNull,
    recommended: recommendedService,
    onSelect: onSelect,
  );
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
