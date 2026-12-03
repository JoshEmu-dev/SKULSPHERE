import 'user_role.dart';

/// Profile stored at Firestore `users/{uid}`.
/// Student: add  studentId: "stu_001"
/// Parent:  add  childIds: ["stu_001", "stu_002"]
///
/// {
///   displayName: "Jane Doe",
///   email: "jane@school.com",
///   roles: ["teacher", "classTeacher"],   // one or many
///   active: true,
///   organizationId: "org_123",            // required for every role except platformOwner
///   campusId: "campus_1"                  // optional
/// }
class AppUser {
  AppUser({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.roles,
    required this.active,
    this.organizationId,
    this.campusId,
    this.studentId,
    this.childIds = const [],
  });

  final String uid;
  final String email;
  final String displayName;
  final List<UserRole> roles;
  final bool active;
  final String? organizationId;
  final String? campusId;

  /// For role `student`: the students/{id} record this login belongs to.
  final String? studentId;

  /// For role `parent`: every students/{id} this guardian may see.
  final List<String> childIds;

  factory AppUser.fromMap(String uid, Map<String, dynamic> data,
      {String fallbackEmail = ''}) {
    final raw = <dynamic>[
      ...(data['roles'] as List? ?? const []),
      if (data['role'] != null) data['role'],
    ];
    final roles = <UserRole>[];
    for (final item in raw) {
      final role = UserRole.fromId(item?.toString());
      if (role != null && !roles.contains(role)) roles.add(role);
    }
    return AppUser(
      uid: uid,
      email: (data['email'] as String?) ?? fallbackEmail,
      displayName: (data['displayName'] as String?) ?? fallbackEmail,
      roles: roles,
      active: data['active'] == true,
      organizationId: data['organizationId'] as String?,
      campusId: data['campusId'] as String?,
      studentId: data['studentId'] as String?,
      childIds: [
        for (final c in (data['childIds'] as List? ?? const [])) c.toString()
      ],
    );
  }

  /// Why this user can't enter the app, or null if they can.
  String? get blockedReason {
    if (!active) return 'Your account has been deactivated.';
    if (roles.isEmpty) return 'No role has been assigned to your account.';
    final needsSchool = roles.any((r) => !r.isPlatformLevel);
    if (needsSchool && organizationId == null) {
      return 'Your account is not linked to a school yet.';
    }
    if (roles.contains(UserRole.student) && studentId == null) {
      return 'Your account is not linked to a student record yet.';
    }
    if (roles.contains(UserRole.parent) && childIds.isEmpty) {
      return 'Your account is not linked to any child yet.';
    }
    return null;
  }
}