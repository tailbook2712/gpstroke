import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/utils/auth_messages.dart';

void main() {
  group('メールアドレスの確かめ', () {
    test('空のときと、形が違うときは、入力欄の下に出す文言を返す', () {
      expect(validateEmail(''), 'メールアドレスを入力してください');
      expect(validateEmail('   '), 'メールアドレスを入力してください');
      expect(validateEmail('walk'), 'メールアドレスの形が正しくありません');
      expect(validateEmail('walk@example'), 'メールアドレスの形が正しくありません');
      expect(validateEmail('wa lk@example.com'), 'メールアドレスの形が正しくありません');
    });

    test('正しい形なら null（前後の空白は気にしない）', () {
      expect(validateEmail('walk@example.com'), isNull);
      expect(validateEmail(' walk@example.co.jp '), isNull);
    });
  });

  group('パスワードの確かめ', () {
    test('空のときは、ログインでも登録でも文言を返す', () {
      expect(validatePassword('', isRegistration: false), 'パスワードを入力してください');
      expect(validatePassword('', isRegistration: true), 'パスワードを入力してください');
    });

    test('登録のときだけ、6 文字未満を断る', () {
      expect(validatePassword('12345', isRegistration: true),
          'パスワードは 6 文字以上にしてください');
      expect(validatePassword('123456', isRegistration: true), isNull);
      expect(validatePassword('12345', isRegistration: false), isNull);
    });
  });

  group('失敗の文言', () {
    test('入力欄に関わる失敗は、その欄の下に出す', () {
      expect(authFailureOf('invalid-email', isRegistration: false).field,
          AuthField.email);
      expect(authFailureOf('weak-password', isRegistration: true).field,
          AuthField.password);
    });

    test('メールアドレスかパスワードの誤りは、Google でのログインも案内する', () {
      for (final code in [
        'invalid-credential',
        'wrong-password',
        'user-not-found',
      ]) {
        final failure = authFailureOf(code, isRegistration: false);
        expect(failure.message, contains('メールアドレスかパスワードが違います'));
        expect(failure.message, contains('Google でログイン'));
        expect(failure.field, isNull);
      }
    });

    test('登録済みのメールアドレスは、ログインと Google でのログインを案内する', () {
      final failure =
          authFailureOf('email-already-in-use', isRegistration: true);
      expect(failure.message, contains('すでに登録されています'));
      expect(failure.message, contains('Google でログイン'));
    });

    test('分からない失敗は、ログインと登録で文言を分ける', () {
      expect(authFailureOf('unknown', isRegistration: false).message,
          'ログインできませんでした。もう一度お試しください。');
      expect(authFailureOf('unknown', isRegistration: true).message,
          'アカウントを作成できませんでした。もう一度お試しください。');
    });
  });
}
