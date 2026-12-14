import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/external_source_link.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens [link] in the app that handles it, or the browser. When nothing
/// opens, the address is copied and the message says so.
Future<void> openExternalSourceLink(
  BuildContext context,
  ExternalSourceLink link,
) async {
  var opened = false;
  try {
    opened = await launchUrl(link.url, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (opened || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: link.url.toString()));
  if (!context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(context.l10n.snackbarUrlCopied(link.serviceName)),
  );
}
