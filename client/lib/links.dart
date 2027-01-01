final _link = RegExp(r'(https?://|www\.)[^\s<>"]+', caseSensitive: false);

/// Splits a message into plain text and links. [link] is null for the former.
List<({String text, Uri? link})> findLinks(String message) {
  final parts = <({String text, Uri? link})>[];
  var at = 0;
  for (final m in _link.allMatches(message)) {
    final text = _withoutEnd(m[0]!);
    final uri = Uri.tryParse(m[1]!.contains(':') ? text : 'https://$text');
    if (uri == null || !uri.host.contains(RegExp('[a-z0-9]'))) continue;
    if (m.start > at) {
      parts.add((text: message.substring(at, m.start), link: null));
    }
    parts.add((text: text, link: uri));
    at = m.start + text.length;
  }
  if (at < message.length) parts.add((text: message.substring(at), link: null));
  return parts;
}

/// The link in a message, if there is exactly one. Links.kt does the same.
Uri? onlyLink(String message) {
  final links = {for (final p in findLinks(message)) ?p.link};
  return links.length == 1 ? links.first : null;
}

/// Leaves out what belongs to the sentence around the link.
String _withoutEnd(String link) {
  while (true) {
    final last = link[link.length - 1];
    final closes =
        last == ')' &&
        ')'.allMatches(link).length > '('.allMatches(link).length;
    if (!closes && !".,;:!?'*]".contains(last)) return link;
    link = link.substring(0, link.length - 1);
  }
}
