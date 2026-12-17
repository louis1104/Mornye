import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/premiumize_provider.dart';
import 'package:mornye/screens/settings/premiumize_library_page.dart';
import 'package:mornye/services/premiumize_client.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Keeps the Premiumize key of this device, uploads the Library to the
/// account and opens what was uploaded.
class PremiumizeSettingsPage extends ConsumerStatefulWidget {
  const PremiumizeSettingsPage({super.key});

  @override
  ConsumerState<PremiumizeSettingsPage> createState() =>
      _PremiumizeSettingsPageState();
}

class _PremiumizeSettingsPageState
    extends ConsumerState<PremiumizeSettingsPage> {
  bool _hasKey = false;
  bool _checking = false;
  String? _checkResult;

  @override
  void initState() {
    super.initState();
    unawaited(_readKey());
  }

  Future<void> _readKey() async {
    final key = await ref.read(premiumizeKeyStoreProvider).read();
    if (mounted) setState(() => _hasKey = key != null);
  }

  Future<void> _editKey() async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    final action = await showDialog<_KeyAction>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.premiumizeKeyTitle),
        content: TextField(
          controller: controller,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: l10n.premiumizeKeyField),
        ),
        actions: [
          if (_hasKey)
            TextButton(
              onPressed: () => Navigator.pop(context, _KeyAction.remove),
              child: Text(l10n.premiumizeKeyRemove),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _KeyAction.save),
            child: Text(l10n.premiumizeKeySave),
          ),
        ],
      ),
    );
    final text = controller.text.trim();
    controller.dispose();
    final store = ref.read(premiumizeKeyStoreProvider);
    if (action == _KeyAction.save && text.isNotEmpty) {
      await store.write(text);
    } else if (action == _KeyAction.remove) {
      await store.delete();
    } else {
      return;
    }
    if (mounted) setState(() => _checkResult = null);
    await _readKey();
  }

  Future<void> _check() async {
    final l10n = context.l10n;
    final key = await ref.read(premiumizeKeyStoreProvider).read();
    if (key == null) {
      setState(() => _checkResult = l10n.premiumizeNeedKey);
      return;
    }
    setState(() => _checking = true);
    final client = PremiumizeClient(apiKey: key);
    String result;
    try {
      final account = await client.account();
      final until = account.premiumUntil;
      result = account.isPremium && until != null
          ? l10n.premiumizeConnectedPremium(
              until.toIso8601String().split('T').first,
            )
          : l10n.premiumizeConnectedFree;
    } on Object catch (error) {
      result = l10n.premiumizeCheckFailed(
        error is PremiumizeException
            ? error.message
            : error.runtimeType.toString(),
      );
    } finally {
      client.close();
    }
    if (mounted) {
      setState(() {
        _checking = false;
        _checkResult = result;
      });
    }
  }

  String _uploadSummary(PremiumizeUploadStatus status) {
    final l10n = context.l10n;
    final error = status.error;
    if (error != null) {
      return l10n.premiumizeUploadStopped(
        error is PremiumizeException ? error.message : error.toString(),
      );
    }
    final result = status.result;
    if (result != null) {
      return l10n.premiumizeUploadDone(
        result.saved,
        result.skipped,
        result.failed,
      );
    }
    return l10n.premiumizeUploadProgress(
      status.progress.done,
      status.progress.total,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final upload = ref.watch(premiumizeUploadProvider);
    final running = upload?.running ?? false;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.premiumizeTitle),
          ...settingsSectionSlivers(
            title: l10n.premiumizeTitle,
            children: [
              SettingsItem(
                icon: Icons.key_outlined,
                title: l10n.premiumizeKeyTitle,
                subtitle: _hasKey
                    ? l10n.premiumizeKeySaved
                    : l10n.premiumizeKeyMissing,
                onTap: _editKey,
              ),
              SettingsItem(
                icon: Icons.cloud_done_outlined,
                title: l10n.premiumizeCheckTitle,
                subtitle: _checkResult,
                onTap: _checking ? null : _check,
              ),
            ],
          ),
          ...settingsSectionSlivers(
            title: l10n.premiumizeUploadTitle,
            children: [
              SettingsItem(
                icon: Icons.cloud_upload_outlined,
                title: running
                    ? l10n.premiumizeUploading
                    : l10n.premiumizeUploadTitle,
                subtitle: upload == null
                    ? l10n.premiumizeUploadSubtitle
                    : _uploadSummary(upload),
                footer: running
                    ? LinearProgressIndicator(
                        value: upload!.progress.total == 0
                            ? null
                            : upload.progress.fraction,
                      )
                    : null,
                trailing: running
                    ? TextButton(
                        onPressed: ref
                            .read(premiumizeUploadProvider.notifier)
                            .cancel,
                        child: Text(l10n.premiumizeUploadCancel),
                      )
                    : null,
                onTap: running
                    ? null
                    : () => unawaited(
                        ref
                            .read(premiumizeUploadProvider.notifier)
                            .uploadLibrary(
                              notificationTitle: l10n.premiumizeUploading,
                            ),
                      ),
              ),
              SettingsItem(
                icon: Icons.cloud_queue_outlined,
                title: l10n.premiumizeBrowseTitle,
                subtitle: l10n.premiumizeBrowseSubtitle,
                onTap: () => pushPage<void>(
                  context,
                  (_) => const PremiumizeLibraryPage(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _KeyAction { save, remove }
