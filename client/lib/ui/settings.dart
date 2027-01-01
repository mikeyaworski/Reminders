import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../native.dart' as native;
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
          const SizedBox(height: 20),
          _Notifications(app),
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

class _Notifications extends StatefulWidget {
  final AppModel app;
  const _Notifications(this.app);
  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  String? _result;

  Future<void> _setHideText(bool on) async {
    String? problem;
    try {
      await widget.app.setHideText(on);
    } catch (e) {
      problem = "This couldn't be changed: ${native.describeError(e)}";
    }
    if (mounted) setState(() => _result = problem);
  }

  Future<void> _test() async {
    final problem = await widget.app.testNotification();
    if (!mounted) return;
    setState(
      () => _result = problem == null
          ? 'Sent. If nothing appeared, check Do Not Disturb and the '
                "system's notification settings."
          : 'It failed: $problem',
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListenableBuilder(
        listenable: widget.app,
        builder: (_, _) => SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          title: const Text('Hide text on the lock screen'),
          subtitle: const Text(
            kIsWeb
                ? "Browsers can't tell when the screen is locked, so their "
                      'notifications then never show the text.'
                : 'Notifications only say that there is a reminder until you '
                      'unlock this device.',
          ),
          value: widget.app.hideText,
          onChanged: _setHideText,
        ),
      ),
      if (!kIsWeb)
        TextButton.icon(
          onPressed: _test,
          icon: const Icon(Icons.notifications_active_outlined),
          label: const Text('Send a test notification'),
        ),
      if (_result != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(_result!, style: const TextStyle(color: Grays.faint)),
        ),
    ],
  );
}
