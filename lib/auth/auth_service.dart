import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'app_user.dart';

class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  User? get currentUser => _auth.currentUser;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Plain sign-in. Authorization (role, active, school) is decided by the
  /// AuthGate from the user's profile, so there is no sign-in/sign-out race.
  Future<void> signIn({required String email, required String password}) {
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Live profile. Deactivating a user or changing their roles takes effect
  /// immediately without them having to sign in again.
  Stream<AppUser?> profileStream(User user) async* {
    await for (final snap
    in _firestore.collection('users').doc(user.uid).snapshots()) {
      if (snap.exists) {
        yield AppUser.fromMap(user.uid, snap.data() ?? {},
            fallbackEmail: user.email ?? '');
        continue;
      }

      // Legacy fallback: your existing platformOwners/{uid} documents keep
      // working until you migrate them into `users`.
      final legacy =
      await _firestore.collection('platformOwners').doc(user.uid).get();
      final data = legacy.data();
      if (legacy.exists &&
          data != null &&
          data['role'] == 'platformOwner' &&
          data['active'] == true) {
        yield AppUser.fromMap(
          user.uid,
          {...data, 'roles': ['platformOwner']},
          fallbackEmail: user.email ?? '',
        );
      } else {
        yield null;
      }
    }
  }

  Future<void> signOut() => _auth.signOut();

  Future<void> sendPasswordReset(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }
}