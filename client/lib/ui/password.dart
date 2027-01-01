import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_model.dart';
import 'login.dart';

class PasswordDialog extends StatefulWidget {
  final AppModel app;
  const PasswordDialog({super.key, required this.app});
  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _current = TextEditingController(), _password = TextEditingController();
  final _again = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final problem = newPasswordProblem(_password.text, _again.text);
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.app.changePassword(_current.text, _password.text);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change password'),
    scrollable: true,
    content: SizedBox(
      width: 380,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const SizedBox(height: 0),
          for (final (field, label) in [
            (_current, 'Current password'),
            (_password, 'New password'),
            (_again, 'New password again'),
          ])
            TextField(
              controller: field,
              obscureText: true,
              autofocus: field == _current,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(labelText: label),
            ),
          const Text('$passwordAdvice Other devices have to log in again.'),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: const Text('Change'),
      ),
    ],
  );
}
