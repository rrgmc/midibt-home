import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:update_check/update_check.dart';
import 'package:url_launcher/url_launcher.dart';

/// The link the notice opens: this platform's download, else the release page. On iOS the
/// release page, since the `.ipa` installs only through a sideloading tool.
String updateLink(Update update) =>
    Platform.isIOS ? update.url : update.downloadUrl;

/// The release notes as plain text: Markdown headings and list markers dropped.
String plainNotes(String markdown) => markdown
    .split('\n')
    .map((line) => line.trimRight())
    .where((line) => line.isNotEmpty && !line.startsWith('#'))
    .map((line) => line.replaceFirst(RegExp(r'^\s*[-*]\s+'), '• '))
    .join('\n');

/// Tells the user a newer release is out, with its notes and a download link.
class UpdateNoticeCard extends StatelessWidget {
  const UpdateNoticeCard({
    super.key,
    required this.update,
    required this.onSkip,
    required this.onLater,
  });

  final Update update;
  final Future<void> Function() onSkip;
  final VoidCallback onLater;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(updateLink(update)),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!opened) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Could not open ${update.url}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notes = plainNotes(update.notes);
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update_outlined,
                  size: 20,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'MIDIBT Home ${update.version} is available',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                notes,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(onPressed: onLater, child: const Text('Later')),
                  TextButton(
                    onPressed: onSkip,
                    child: const Text('Skip this version'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _open(context),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Download'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
