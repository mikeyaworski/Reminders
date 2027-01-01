import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app_model.dart';

const passwordAdvice =
    'Your password encrypts your reminders, and nobody can reset it. If you '
    "forget it, they're lost. Keep it in a password manager.";

/// What is wrong with a new password, if anything. Long ones matter here, as
/// they are all that protects the reminders in a stolen database.
String? newPasswordProblem(String password, String again) =>
    password.length < 12
    ? 'Use a password of at least 12 characters.'
    : password != again
    ? "The passwords aren't the same."
    : null;

class LoginPage extends StatefulWidget {
  final AppModel app;
  const LoginPage({super.key, required this.app});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final _server = TextEditingController(text: widget.app.server);
  late final _username = TextEditingController(text: widget.app.username);
  final _password = TextEditingController(), _again = TextEditingController();
  final _invite = TextEditingController();
  bool _new = false;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    _again.dispose();
    _invite.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final problem = _new
        ? newPasswordProblem(_password.text, _again.text)
        : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final app = widget.app;
      await (_new
          ? app.signUp(
              _server.text,
              _invite.text,
              _username.text,
              _password.text,
            )
          : app.login(_server.text, _username.text, _password.text));
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Text(
                  'Reminders',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                if (!kIsWeb)
                  TextField(
                    controller: _server,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Server',
                      hintText: 'reminders.example.com',
                    ),
                  ),
                if (_new)
                  TextField(
                    controller: _invite,
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Invite code',
                      helperText: 'From whoever runs the server',
                    ),
                  ),
                TextField(
                  controller: _username,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                TextField(
                  controller: _password,
                  obscureText: true,
                  autofillHints: [
                    _new ? AutofillHints.newPassword : AutofillHints.password,
                  ],
                  textInputAction: _new ? TextInputAction.next : null,
                  onSubmitted: _new ? null : (_) => _submit(),
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                if (_new) ...[
                  TextField(
                    controller: _again,
                    obscureText: true,
                    autofillHints: const [AutofillHints.newPassword],
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      labelText: 'Password again',
                    ),
                  ),
                  const Text(passwordAdvice),
                ],
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(_new ? 'Create account' : 'Log in'),
                  ),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _new = !_new;
                          _error = null;
                        }),
                  child: Text(
                    _new ? 'I already have an account' : 'Create an account',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
