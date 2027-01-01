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
      '9:00m',
      'today',
      'yesterday',
      '2 hours ago',
      'every friday',
      '1 hour before friday',
      'monday tuesday',
      'friday 9am 5pm',
      'feb 30',
      '13/13',
    ]) {
      expect(parseTime(bad, now), null, reason: bad);
    }
    expect(parseTime(typedTime(now), DateTime(2020)), now);
  });

  // Checked against chrono-node, which Utility-Discord-Bot uses. Unlike there,
  // nothing is in the past. It is a Thursday.
  test('reads times the way people write them', () {
    DateTime at(int y, int m, int d, [int h = 12, int min = 0, int s = 0]) =>
        DateTime(y, m, d, h, min, s);
    final cases = {
      'Friday at 2pm': at(2027, 1, 1, 14),
      'friday': at(2027, 1, 1),
      'next friday 5pm': at(2027, 1, 8, 17),
      'next tuesday at noon': at(2027, 1, 5),
      'friday next week': at(2027, 1, 8),
      'thursday 9am': at(2027, 1, 7, 9),
      'thursday 5pm': at(2026, 12, 31, 17),
      '5pm on friday': at(2027, 1, 1, 17),
      'monday morning': at(2027, 1, 4, 6),
      'December 5th at 5pm': at(2027, 12, 5, 17),
      'July 10th': at(2027, 7, 10),
      '5 Dec 17:30': at(2027, 12, 5, 17, 30),
      'Jan 5, 2028 at 9am': at(2028, 1, 5, 9),
      'Fri, Jan 8 at 3:00 PM': at(2027, 1, 8, 15),
      'may 5pm': at(2027, 5, 1, 17),
      'the 15th': at(2027, 1, 15),
      'the 31st at 9am': at(2027, 1, 31, 9),
      '1/31 5pm': at(2027, 1, 31, 17),
      '25/12/2027': at(2027, 12, 25),
      '2027-01-31': at(2027, 1, 31),
      '2027-01-31T18:30': at(2027, 1, 31, 18, 30),
      'tomorrow': at(2027, 1, 1, 15),
      'tomorrow evening': at(2027, 1, 1, 20),
      'day after tomorrow': at(2027, 1, 2, 15),
      'tonight': at(2026, 12, 31, 22),
      'tonight at 8': at(2026, 12, 31, 20),
      'tonight at 1am': at(2027, 1, 1, 1),
      'midnight': at(2027, 1, 1, 0),
      'next week': at(2027, 1, 7, 15),
      'in 2 months': at(2027, 2, 28, 15),
      'in 1 month and 3 days': at(2027, 2, 3, 15),
      'in a week': at(2027, 1, 7, 15),
      'half an hour': at(2026, 12, 31, 15, 30),
      'an hour and a half': at(2026, 12, 31, 16, 30),
      'in two hours': at(2026, 12, 31, 17),
      '5 days from now': at(2027, 1, 5, 15),
      '2 weeks from friday': at(2027, 1, 15),
      'in 2 days at 5pm': at(2027, 1, 2, 17),
      'call mom at 5pm': at(2026, 12, 31, 17),
      "8 o'clock": at(2027, 1, 1, 8),
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      expect(parseTime(key, now), value, reason: key);
    }
    expect(
      parseTime('2027-06-01 5pm EST', now)!.toUtc(),
      DateTime.utc(2027, 6, 1, 22),
    );
  });

  test('splits several times', () {
    expect(splitTimes('10 min, Friday at 2pm,'), ['10 min', ' Friday at 2pm']);
    expect(splitTimes('Jan 5, 2027 at 9am'), hasLength(1));
    expect(splitTimes('Fri, Jan 8 at 3pm, monday, tuesday'), hasLength(3));
    expect(splitTimes('5 min, 2027-01-31 18:00'), hasLength(2));
  });

  test('reads intervals', () {
    for (final (text, seconds) in [
      ('24 hours', 86400),
      ('1h 30m', 5400),
      ('every 2 weeks', 1209600),
      ('day', 86400),
      ('weekly', 604800),
    ]) {
      expect(parseInterval(text)?.inSeconds, seconds, reason: text);
      expect(parseInterval(typedInterval(seconds))?.inSeconds, seconds);
    }
    expect(parseInterval('friday'), null);
    expect(parseInterval(''), null);
  });

  test('keeps the seconds of an edited time', () {
    final t = DateTime(2027, 1, 2, 3, 4, 5);
    expect(parseTime(typedTime(t), now), t);
  });

  test('describes intervals and waits', () {
    expect(describeInterval(86400), 'Every day');
    expect(describeInterval(5400), 'Every 90 minutes');
    expect(describeInterval(7), 'Every 7 seconds');
    expect(
      describeDuration(
        const Duration(days: 4, hours: 14, minutes: 35, seconds: 52),
      ),
      '4d 14h 35m 52s',
    );
    expect(describeDuration(const Duration(hours: 1, seconds: 5)), '1h 5s');
    expect(describeDuration(const Duration(days: 400)), '1y 35d');
    expect(describeDuration(Duration.zero), '0s');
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
