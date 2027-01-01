import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/download_choice_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

export 'package:mornye/widgets/download_choice_sheet.dart'
    show qualityOptionDisplay;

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
