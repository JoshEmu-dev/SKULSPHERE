import 'package:flutter/material.dart';

/// Every kind of user who can sign in to SchoolSphere.
enum UserRole {
  platformOwner('platformOwner', 'Platform Owner',
      Icons.admin_panel_settings_outlined),
  schoolAdmin('schoolAdmin', 'School Admin', Icons.apartment_outlined),
  dos('dos', 'Director of Studies', Icons.menu_book_outlined),
  bursar('bursar', 'Bursar / Accountant',
      Icons.account_balance_wallet_outlined),
  classTeacher('classTeacher', 'Class Teacher', Icons.groups_outlined),
  teacher('teacher', 'Teacher', Icons.co_present_outlined),
  student('student', 'Student', Icons.face_outlined),
  parent('parent', 'Parent / Guardian', Icons.family_restroom_outlined);

  const UserRole(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;

  bool get isPlatformLevel => this == UserRole.platformOwner;

  /// Students and parents only see their own / their children's records.
  bool get isFamilySide => this == UserRole.student || this == UserRole.parent;

  static UserRole? fromId(String? id) {
    if (id == 'accountant') return UserRole.bursar; // alias
    for (final role in values) {
      if (role.id == id) return role;
    }
    return null;
  }
}