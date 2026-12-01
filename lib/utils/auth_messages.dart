/// ログイン・登録の画面で、入力の確かめと、失敗したときの文言をまとめる
///
/// 文言はデザイン定義書の「文言」に合わせる（何が起きたかと、どうすればよいか）
library;

/// パスワードの最小の文字数（Firebase Authentication の決まり）
const int minPasswordLength = 6;

/// メールアドレスの形の確かめ（細かな形までは見ず、「名前@ドメイン.なにか」になっているか）
final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

/// メールアドレスの入力を確かめる。問題が無ければ null、あれば入力欄の下に出す文言を返す
String? validateEmail(String email) {
  final value = email.trim();
  if (value.isEmpty) return 'メールアドレスを入力してください';
  if (!_emailPattern.hasMatch(value)) return 'メールアドレスの形が正しくありません';
  return null;
}

/// パスワードの入力を確かめる。登録のときは文字数も確かめる
String? validatePassword(String password, {required bool isRegistration}) {
  if (password.isEmpty) return 'パスワードを入力してください';
  if (isRegistration && password.length < minPasswordLength) {
    return 'パスワードは $minPasswordLength 文字以上にしてください';
  }
  return null;
}

/// ログイン・登録の失敗の理由（Firebase Authentication のエラーコード）を、画面に出す文言にする
///
/// メールアドレス・パスワードの欄に関わる失敗は [AuthFailure.field] で、どの欄の下に出すかを返す
AuthFailure authFailureOf(String code, {required bool isRegistration}) {
  switch (code) {
    case 'invalid-email':
      return const AuthFailure('メールアドレスの形が正しくありません', field: AuthField.email);
    case 'weak-password':
      return const AuthFailure('パスワードは $minPasswordLength 文字以上にしてください',
          field: AuthField.password);
    case 'invalid-credential':
    case 'wrong-password':
    case 'user-not-found':
    case 'INVALID_LOGIN_CREDENTIALS':
      return const AuthFailure(
          'メールアドレスかパスワードが違います。Google で登録した場合は、「Google でログイン」を使ってください。');
    case 'email-already-in-use':
      return const AuthFailure(
          'このメールアドレスはすでに登録されています。ログインするか、Google で登録した場合は「Google でログイン」を使ってください。');
    case 'user-disabled':
      return const AuthFailure('このアカウントは使えなくなっています。');
    case 'too-many-requests':
      return const AuthFailure('何度も失敗したため、しばらくログインできません。時間をおいて、もう一度お試しください。');
    case 'network-request-failed':
      return const AuthFailure('通信できませんでした。通信環境を確かめて、もう一度お試しください。');
    case 'operation-not-allowed':
      return const AuthFailure(
          'メールアドレスでのログインは、いまは使えません。「Google でログイン」を使ってください。');
    default:
      return AuthFailure(isRegistration
          ? 'アカウントを作成できませんでした。もう一度お試しください。'
          : 'ログインできませんでした。もう一度お試しください。');
  }
}

/// 失敗の文言をどこに出すか
enum AuthField { email, password }

/// 画面に出す失敗の文言（[field] があればその入力欄の下、無ければスナックバーに出す）
class AuthFailure {
  const AuthFailure(this.message, {this.field});

  final String message;
  final AuthField? field;
}
