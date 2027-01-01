import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../links.dart';
import '../native.dart' as native;

/// A reminder's message or other text, to select text in and with links to click.
class MessageText extends StatefulWidget {
  final String message;
  const MessageText(this.message, {super.key});
  @override
  State<MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<MessageText> {
  // Kept, as the text would lose its selection if they changed.
  late List<({String text, GestureRecognizer? tap})> _parts = _read();

  List<({String text, GestureRecognizer? tap})> _read() => [
    for (final (:text, :link) in findLinks(widget.message))
      (
        text: text,
        tap: link == null
            ? null
            : (TapGestureRecognizer()..onTap = () => _open('$link')),
      ),
  ];

  Future<void> _open(String link) async {
    if (await native.openLink(link) || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("The link couldn't be opened.")),
    );
  }

  void _forget() {
    for (final p in _parts) {
      p.tap?.dispose();
    }
  }

  @override
  void didUpdateWidget(MessageText old) {
    super.didUpdateWidget(old);
    if (old.message == widget.message) return;
    _forget();
    _parts = _read();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return SelectableText.rich(
      TextSpan(
        children: [
          for (final p in _parts)
            TextSpan(
              text: p.text,
              recognizer: p.tap,
              style: p.tap == null
                  ? null
                  : TextStyle(
                      color: color,
                      decoration: TextDecoration.underline,
                      decorationColor: color,
                    ),
            ),
        ],
      ),
    );
  }
}
