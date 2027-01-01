import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import 'theme.dart';
import 'update.dart';

/// What can be set for this device, which the others don't see.
class SettingsDialog extends StatelessWidget {
  final AppModel app;
  const SettingsDialog({super.key, required this.app});

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true, // For small windows.
    title: const Text('Settings'),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Accent color', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 12),
          ValueListenableBuilder(
            valueListenable: app.accent,
            builder: (_, accent, _) => Wrap(
              spacing: 12,
              children: [
                for (final a in Accent.values)
                  IconButton(
                    tooltip: a.label,
                    isSelected: a == accent,
                    style: ButtonStyle(
                      backgroundColor: WidgetStatePropertyAll(a.color),
                      foregroundColor: WidgetStatePropertyAll(a.onColor),
                    ),
                    icon: const SizedBox.square(dimension: 24),
                    selectedIcon: const Icon(Icons.check_rounded),
                    onPressed: () => app.setAccent(a),
                  ),
              ],
            ),
          ),
          if (app.updater case final updater?) ...[
            const SizedBox(height: 20),
            ListenableBuilder(
              listenable: app,
              builder: (_, _) => SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                title: const Text('Check for updates'),
                subtitle: const Text(
                  'Looks for new versions on GitHub and tells you. Nothing is '
                  'downloaded until you say so.',
                ),
                value: app.checkUpdates,
                onChanged: app.setCheckUpdates,
              ),
            ),
            UpdateStatus(app, updater),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}
