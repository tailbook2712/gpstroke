import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// 認証サービス（Google、メールアドレスとパスワード + Firebase Auth）
class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    clientId: Platform.isIOS
        ? '36151156004-etv39ssbnr8hv9p09jpdmhn3dfl1gfjq.apps.googleusercontent.com'
        : null,
  );
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// 現在ログイン中のユーザー
  User? get currentUser => _auth.currentUser;

  /// ユーザーIDを取得（未ログイン時はnull）
  String? get userId => _auth.currentUser?.uid;

  /// ログイン状態の変化を監視するストリーム
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Googleアカウントでサインイン
  ///
  /// キャンセルしたときは null を返す（google_sign_in がキャンセルを null にする）。
  /// 通信できないなどで失敗したときは、例外をそのまま投げる（画面でキャンセルと分けて伝えるため）
  Future<User?> signInWithGoogle() async {
    // Googleサインインフローを開始
    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      // ユーザーがサインインをキャンセルした場合
      print('⚠ Googleサインインがキャンセルされました');
      return null;
    }

    // Google認証情報を取得
    final GoogleSignInAuthentication googleAuth =
        await googleUser.authentication;

    // Firebase用の認証情報を作成
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    // Firebaseでサインイン
    final UserCredential userCredential = await _auth.signInWithCredential(
      credential,
    );
    final User? user = userCredential.user;

    if (user != null) {
      // Firestoreにユーザー情報を保存・更新
      await _saveUserToFirestore(user);
      print('✅ Googleサインイン成功: ${user.displayName} (${user.uid})');
    }

    return user;
  }

  /// メールアドレスとパスワードでログイン
  ///
  /// 失敗したときは [FirebaseAuthException] を投げる（code で理由が分かる）
  Future<User?> signInWithEmail(String email, String password) async {
    final userCredential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = userCredential.user;
    if (user != null) await _saveUserToFirestore(user);
    return user;
  }

  /// メールアドレスとパスワードでアカウントを作る（作ると、そのままログインした状態になる）
  ///
  /// 失敗したときは [FirebaseAuthException] を投げる（code で理由が分かる）
  Future<User?> registerWithEmail(String email, String password) async {
    final userCredential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = userCredential.user;
    if (user != null) await _saveUserToFirestore(user);
    return user;
  }

  /// パスワードを再設定するためのリンクを、メールで送る（メールは日本語）
  ///
  /// 登録されていないメールアドレスでも、Firebase の設定によっては失敗にならない
  /// （登録の有無を他人に知られないため）
  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.setLanguageCode('ja');
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  /// サインアウト
  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
      await _auth.signOut();
      print('✅ サインアウトしました');
    } catch (e) {
      print('❌ サインアウトエラー: $e');
    }
  }

  /// Firestoreにユーザー情報を保存
  Future<void> _saveUserToFirestore(User user) async {
    try {
      await _db.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'displayName': user.displayName,
        'email': user.email,
        'photoURL': user.photoURL,
        'lastLoginAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      print('✅ ユーザー情報をFirestoreに保存しました');
    } catch (e) {
      print('❌ ユーザー情報の保存エラー: $e');
    }
  }
}
