import 'package:flutter_test/flutter_test.dart';
import 'package:reminders/api.dart';
import 'package:reminders/times.dart';

void main() {
  final now = DateTime(2026, 12, 31, 15, 0);

  test('reads delays', () {
    expect(parseDelay('10 minutes'), const Duration(minutes: 10));
    expect(parseDelay('in 2h'), const Duration(hours: 2));
    expect(parseDelay('1 hour and 30 min'), const Duration(minutes: 90));
    expect(parseDelay('1.5 hours'), const Duration(minutes: 90));
    expect(parseDelay('2w 1d'), const Duration(days: 15));
    for (final bad in ['', '10', 'soon', '10 apples', '0 min', '10 months']) {
      expect(parseDelay(bad), null, reason: bad);
    }
  });

  test('reads times', () {
    expect(parseTime('20 min', now), DateTime(2026, 12, 31, 15, 20));
    expect(parseTime('18:30', now), DateTime(2026, 12, 31, 18, 30));
    expect(parseTime('6:30 pm', now), DateTime(2026, 12, 31, 18, 30));
    expect(parseTime('9:00', now), DateTime(2027, 1, 1, 9));
    expect(parseTime('12am', now), DateTime(2027, 1, 1));
    expect(parseTime('tomorrow at 9:00', now), DateTime(2027, 1, 1, 9));
    expect(parseTime('today 14:00', now), DateTime(2026, 12, 31, 14));
    expect(parseTime('2027-02-03 7:05', now), DateTime(2027, 2, 3, 7, 5));
    for (final bad in [
      '',
      '10',
      '25:00',
      '13pm',
      '2027-02-30 9:00',
      'tomorrow',
      '9:00m',
    ]) {
      expect(parseTime(bad, now), null, reason: bad);
    }
    expect(parseTime(typedTime(now), DateTime(2020)), now);
  });

  test('keeps the seconds of an edited time', () {
    final t = DateTime(2027, 1, 2, 3, 4, 5);
    expect(parseTime(typedTime(t), now), t);
  });

  test('describes intervals and waits', () {
    expect(describeInterval(86400), 'Every day');
    expect(describeInterval(5400), 'Every 90 minutes');
    expect(describeInterval(7), 'Every 7 seconds');
    expect(describeWait(const Duration(minutes: 200)), 'in 3 h 20 min');
  });

  test('only allows plain HTTP in private networks', () {
    expect(
      parseServer('reminders.example.com/x'),
      'https://reminders.example.com',
    );
    expect(parseServer('localhost:4000'), 'http://localhost:4000');
    expect(parseServer('http://192.168.1.5:4000'), 'http://192.168.1.5:4000');
    expect(parseServer('100.100.1.1:4000'), 'http://100.100.1.1:4000');
    for (final bad in [
      '',
      'http://example.com',
      'http://10.evil.com',
      'ftp://x',
    ]) {
      expect(() => parseServer(bad), throwsA(isA<ApiException>()), reason: bad);
    }
  });
}
