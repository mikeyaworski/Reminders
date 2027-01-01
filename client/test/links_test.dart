import 'package:flutter_test/flutter_test.dart';
import 'package:reminders/links.dart';

void main() {
  List<String> links(String s) => [
    for (final p in findLinks(s))
      if (p.link != null) '${p.link}',
  ];

  test('finds links in messages', () {
    expect(links('check https://store.epicgames.com/free-games'), [
      'https://store.epicgames.com/free-games',
    ]);
    expect(links('a www.b.com, (http://c.d/e_(f)). HTTPS://g.h?i=j!'), [
      'https://www.b.com',
      'http://c.d/e_(f)',
      'https://g.h?i=j',
    ]);
    expect(links('javascript:alert(1) file:///c: https:// www. a.b'), isEmpty);
  });

  test('finds the only link', () {
    expect(
      '${onlyLink('see (http://c.d/e). Or http://c.d/e')}',
      'http://c.d/e',
    );
    expect(onlyLink('https://a.b https://c.d'), null);
    expect(onlyLink('none'), null);
  });

  test('keeps all of the text', () {
    for (final s in ['', 'x', 'a https://b.c. d\nwww.e.f', 'https://... z']) {
      expect(findLinks(s).map((p) => p.text).join(), s);
    }
  });
}
