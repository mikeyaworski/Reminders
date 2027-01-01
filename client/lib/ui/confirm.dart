import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Asks before something is deleted.
Future<bool> confirmDelete(
  BuildContext context,
  String title, {
  String? details,
  String action = 'Delete',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: details == null
            ? null
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Text(
                  details,
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(foregroundColor: Grays.faint),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            autofocus: true,
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.black,
              iconColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline_rounded),
            label: Text(action),
          ),
        ],
      ),
    ) ??
    false;
