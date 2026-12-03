import '../auth/user_role.dart';
import 'bursar_workspace.dart';
import 'class_teacher_workspace.dart';
import 'dos_workspace.dart';
import 'parent_workspace.dart';
import 'platform_owner_workspace.dart';
import 'school_admin_workspace.dart';
import 'student_workspace.dart';
import 'teacher_workspace.dart';
import 'workspace_config.dart';

export 'workspace_config.dart';

/// Which file controls which role. You normally never edit this file;
/// edit the role's own *_workspace.dart file instead.
WorkspaceConfig workspaceFor(UserRole role) => switch (role) {
  UserRole.platformOwner => platformOwnerWorkspace,
  UserRole.schoolAdmin => schoolAdminWorkspace,
  UserRole.dos => dosWorkspace,
  UserRole.bursar => bursarWorkspace,
  UserRole.classTeacher => classTeacherWorkspace,
  UserRole.teacher => teacherWorkspace,
  UserRole.student => studentWorkspace,
  UserRole.parent => parentWorkspace,
};