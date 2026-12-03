import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_service.dart';
import '../auth/user_role.dart';

class AccountException implements Exception {
  AccountException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Creates logins for other people on Firebase's FREE plan (no Cloud Functions).
///
/// 1. Creates the login through Firebase's sign-up web service. This does NOT
///    sign you out, because it never touches your own session.
/// 2. Saves the person's profile in `users/{uid}`. Firestore rules decide who
///    may do this (platform owner: anyone; school admin: own school, staff and
///    family roles only).
/// 3. Emails the person a link to choose their own password.
class AccountService {
  AccountService._();

  static Future<({String uid, bool emailSent})> createAccount({
    required String email,
    required String displayName,
    required UserRole role,
    required String organizationId,
    String? studentId,
    List<String> childIds = const [],
  }) async {
    final caller = FirebaseAuth.instance.currentUser;
    if (caller == null) throw AccountException('Please sign in again.');

    final cleanEmail = email.trim().toLowerCase();

    // 1. Create the login with a random password nobody knows.
    final signUp = await _identityCall('signUp', {
      'email': cleanEmail,
      'password': _randomPassword(),
      'returnSecureToken': true,
    });
    final uid = signUp['localId'] as String;
    final newUserToken = signUp['idToken'] as String;

    // 2. Save the profile. If this is refused, remove the login again.
    try {
      await FirebaseFirestore.instance.doc('users/$uid').set({
        'displayName': displayName.trim(),
        'email': cleanEmail,
        'roles': [role.id],
        'active': true,
        'organizationId': organizationId,
        if (studentId != null && studentId.isNotEmpty) 'studentId': studentId,
        if (childIds.isNotEmpty) 'childIds': childIds,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': caller.uid,
      });
    } catch (_) {
      try {
        await _identityCall('delete', {'idToken': newUserToken});
      } catch (_) {}
      throw AccountException(
          'You are not allowed to create this account, or the connection failed. Nothing was created.');
    }

    // Audit trail (best effort).
    try {
      await FirebaseFirestore.instance.collection('auditLogs').add({
        'action': 'createUserAccount',
        'targetUid': uid,
        'roles': [role.id],
        'organizationId': organizationId,
        'by': caller.uid,
        'at': FieldValue.serverTimestamp(),
      });
    } catch (_) {}

    // 3. Email a password-setup link. If only this fails, keep the account.
    var emailSent = true;
    try {
      await AuthService.instance.sendPasswordReset(cleanEmail);
    } catch (_) {
      emailSent = false;
    }

    return (uid: uid, emailSent: emailSent);
  }

  static Future<Map<String, dynamic>> _identityCall(
      String endpoint, Map<String, dynamic> body) async {
    final apiKey = Firebase.app().options.apiKey;
    final uri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:$endpoint?key=$apiKey');

    http.Response response;
    try {
      response = await http
          .post(uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw AccountException(
          'Could not reach Firebase. Check your internet connection.');
    }

    Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw AccountException('Unexpected response from Firebase.');
    }

    if (response.statusCode != 200) {
      final code = ((data['error'] as Map?)?['message'] ?? '').toString();
      if (code.contains('EMAIL_EXISTS')) {
        throw AccountException('An account with that email already exists.');
      }
      if (code.contains('INVALID_EMAIL')) {
        throw AccountException('That email address is not valid.');
      }
      if (code.contains('OPERATION_NOT_ALLOWED')) {
        throw AccountException(
            'Email/password sign-in is turned off in Firebase Authentication.');
      }
      throw AccountException('Could not create the login ($code).');
    }
    return data;
  }

  static String _randomPassword() {
    const chars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%';
    final random = Random.secure();
    return List.generate(28, (_) => chars[random.nextInt(chars.length)]).join();
  }
}