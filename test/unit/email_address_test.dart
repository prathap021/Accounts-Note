import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/utils/email_address.dart';

void main() {
  group('normalizeEmail', () {
    test('drops the spaces a keyboard adds anywhere, not just at the ends',
        () {
      expect(normalizeEmail(' name@gmail. com '), 'name@gmail.com');
      expect(normalizeEmail('name @ gmail.com'), 'name@gmail.com');
      expect(normalizeEmail('name@gmail.com '), 'name@gmail.com',
          reason: 'a non-breaking space from autofill');
    });

    test('drops invisible characters from a paste or autofill', () {
      expect(normalizeEmail('​name@gmail.com​'), 'name@gmail.com');
      expect(normalizeEmail('﻿name@‍gmail.com'), 'name@gmail.com');
    });

    test('lower-cases it, as Firebase matches without case', () {
      expect(normalizeEmail('Name.Surname@Gmail.COM'), 'name.surname@gmail.com');
    });

    test('turns full-width @ and . into plain ones', () {
      expect(normalizeEmail('name＠gmail．com'), 'name@gmail.com');
      expect(normalizeEmail('name@gmail。com'), 'name@gmail.com');
    });

    test('drops a pasted mailto: and a trailing dot', () {
      expect(normalizeEmail('mailto:name@gmail.com'), 'name@gmail.com');
      expect(normalizeEmail('name@gmail.com.'), 'name@gmail.com');
    });
  });

  group('emailError accepts every kind of real address', () {
    for (final email in [
      'name@gmail.com',
      'first.last@gmail.com',
      'name+bank@gmail.com',
      'Name@GMail.com',
      ' name@gmail. com',
      'user_99@yahoo.co.in',
      'someone@outlook.com',
      'me@icloud.com',
      'a@b.co',
      'staff@mail.example.org',
      'hello@my-company.technology',
      'o\'neil@example.ie',
      'user@xn--80ak6aa92e.com',
      '用户@例子.广告',
    ]) {
      test(email, () => expect(emailError(email), isNull));
    }
  });

  group('emailError refuses what is not an address', () {
    for (final email in [
      '',
      '   ',
      'name',
      'name@',
      '@gmail.com',
      'name@gmail',
      'name@@gmail.com',
      'name@gmail..com',
      '.name@gmail.com',
      'na..me@gmail.com',
      'name@-gmail.com',
      'name@gmail.c',
    ]) {
      test('"$email"', () => expect(emailError(email), isNotNull));
    }
  });
}
