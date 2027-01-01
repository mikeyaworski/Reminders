// Checks the encryption of the platform it runs on against values from another
// implementation (Node's). Run it from the client folder, on any device:
// flutter run -d windows -t tool/check_crypto.dart
// It ends by printing "CRYPTO OK" or "CRYPTO FAILED". It forgets the key of the
// installed app, which then has to log in again.
import 'package:flutter/widgets.dart';
import 'package:reminders/native.dart' as native;

const _login = 'ChJi9ey0MIJU7N4WZrE1VdY4EodPRmoEmevSr+5Pb10=';
const _wrap = 'nmKaALczYF9kwb/tOlgSxZl+JszlbSLVAc1bzu5H0YE=';
const _wrapped =
    'CQkJCQkJCQkJCQkJY6pUCy7VJXy9TlwxQnEM2685yBOxYl1X4sySgIvE7CX9SRWik/PxUVidzUaHtHUp';
const _sealed =
    'CQkJCQkJCQkJCQkJcEYg4NuC4ZE/7noYkoLG/6TcAp1AnZtmYsd/ZqEhfSRLo8FIUk0=';
const _text = 'Wäter 🌱 the plants';

void _expect(String what, Object? actual, Object? expected) {
  if (actual != expected) throw '$what: got $actual';
}

Future<bool> _fails(Future<void> Function() work) async {
  try {
    await work();
    return false;
  } catch (_) {
    return true;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  try {
    final keys = await native.derive('mike', 'pässword 🔔 long');
    _expect('login key', keys.login, _login);
    _expect('wrap key', keys.wrap, _wrap);

    await native.unlock(_wrap, _wrapped);
    _expect('key kept', await native.hasKey(), true);
    final changed = _sealed.replaceRange(20, 21, 'A');
    final texts = await native.open([_sealed, changed, 'x', '']);
    _expect('decrypted', texts.join('|'), '$_text|null|null|null');
    final sealed = await native.seal(_text);
    _expect('new nonce', sealed == await native.seal(_text), false);
    _expect('round trip', (await native.open([sealed])).single, _text);

    final other = await native.derive('mike', 'another');
    _expect(
      'wrong password fails',
      await _fails(() => native.unlock(other.wrap, _wrapped)),
      true,
    );
    final rewrapped = await native.rewrap(_wrap, other.wrap, _wrapped);
    await native.unlock(other.wrap, rewrapped);
    _expect('same key', (await native.open([_sealed])).single, _text);

    final fresh = await native.newWrappedKey(_wrap);
    await native.unlock(_wrap, fresh);
    _expect('different key', (await native.open([_sealed])).single, null);
    await native.forget();
    _expect('forgotten', await native.hasKey(), false);
    debugPrint('CRYPTO OK');
  } catch (e) {
    debugPrint('CRYPTO FAILED: $e');
  }
}
