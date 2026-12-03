import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_student_assessment_app/services/admin_password.dart';

void main() {
  test('no built-in admin password in the source: an empty one never unlocks', () {
    // Tests run without --dart-define-from-file, like a build that forgot it.
    expect(kDefaultAdminPassword, isEmpty);
    expect(isBuiltInAdminPassword(''), isFalse);
    expect(isBuiltInAdminPassword('admin'), isFalse);
  });
}
