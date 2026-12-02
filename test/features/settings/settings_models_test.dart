import 'package:flutter_test/flutter_test.dart';
import 'package:fore/features/settings/application/audit_csv.dart';
import 'package:fore/features/settings/domain/settings_models.dart';
import 'package:fore/features/settings/presentation/team_screens.dart';

TeamMember _member({
  String role = 'staff',
  String job = 'staff',
  bool me = false,
  bool active = true,
}) =>
    TeamMember.fromJson({
      'staff_id': 'x',
      'full_name': 'A',
      'role': role,
      'job_role': job,
      'active': active,
      'is_me': me,
    });

void main() {
  group('quyền', () {
    test('chủ quán luôn có mọi quyền; nhân viên chỉ có quyền được cấp', () {
      final owner = MyPermissions.fromJson({'is_owner': true, 'permissions': {}});
      expect(owner.can('data.export'), isTrue);
      final staff = MyPermissions.fromJson({
        'is_owner': false,
        'permissions': {'inventory.record': true},
      });
      expect(staff.can('inventory.record'), isTrue);
      expect(staff.can('members.manage'), isFalse);
    });

    test('chỉ còn vai trò Nhân viên: giá trị cũ (quản lý, thu ngân) đều là Nhân viên', () {
      expect(JobRole.parse('manager'), JobRole.staff);
      expect(JobRole.parse('cashier'), JobRole.staff);
      expect(JobRole.parse(null).label, 'Nhân viên');
    });
  });

  group('canManageMember: chỉ chủ quán thu hồi được nhân viên', () {
    final owner = MyPermissions.fromJson({'is_owner': true});
    final staff = MyPermissions.fromJson({
      'is_owner': false,
      'permissions': {'members.manage': true},
    });

    test('không ai động vào chủ quán hay chính mình', () {
      expect(canManageMember(owner, _member(role: 'owner')), isFalse);
      expect(canManageMember(owner, _member(me: true)), isFalse);
    });

    test('chủ thu hồi được nhân viên; nhân viên thì không', () {
      expect(canManageMember(owner, _member()), isTrue);
      expect(canManageMember(staff, _member()), isFalse);
    });
  });

  test('tổng quan nhân sự tách đang làm / đã nghỉ', () {
    final t = TeamOverview.fromJson({
      'members': [
        {'staff_id': 'a', 'full_name': 'A', 'role': 'owner', 'active': true},
        {'staff_id': 'b', 'full_name': 'B', 'role': 'staff', 'active': false},
      ],
      'invites': [],
    });
    expect(t.working.map((m) => m.staffId), ['a']);
    expect(t.revoked.map((m) => m.staffId), ['b']);
    expect(t.members.first.roleLabel, 'Chủ quán');
  });

  test('khu vực: chỉ tính bàn đang dùng vào số chỗ', () {
    final a = FloorArea.fromJson({
      'id': 'a',
      'name': 'Tầng trệt',
      'tables': [
        {'id': '1', 'name': 'B01', 'seats': 2, 'active': true},
        {'id': '2', 'name': 'B02', 'seats': 4, 'active': true},
        {'id': '3', 'name': 'B03', 'seats': 6, 'active': false},
      ],
    });
    expect(a.activeTables, 2);
    expect(a.seatTotal, 6);
  });

  test('số điện thoại quán hiển thị lại dạng 0xxx, số lạ giữ nguyên', () {
    expect(localPhone('84901234567'), '0901234567');
    expect(localPhone('842838123456'), '02838123456');
    expect(localPhone('+1 415 555 0101'), '+1 415 555 0101');
    expect(localPhone(null), isNull);
    final p = ShopProfile.fromJson({'id': 'x', 'code': 'Q0001', 'name': 'A', 'phone': '84901234567'});
    expect(p.phone, '0901234567');
  });

  test('hồ sơ quán: nháp gửi đủ trường và giờ mặc định', () {
    final j = const ShopProfileDraft(name: 'Fore', address: '12 Nguyễn Du').toJson();
    expect(j['open_time'], '06:00');
    expect(j['open_daily'], true);
    expect(j['tax_code'], isNull);
  });

  group('CSV nhật ký', () {
    test('có dòng tiêu đề, escape dấu ngoặc kép và dấu phẩy', () {
      final csv = auditCsv([
        AuditEvent(
          id: 1,
          at: DateTime(2026, 11, 8, 9, 41),
          action: 'revoke_member',
          entity: 'staff',
          actorName: 'Chủ, "Minh"',
          detail: const {'name': 'Lan'},
        ),
      ]);
      final lines = csv.trim().split('\r\n');
      expect(lines.first, 'Thời gian,Người thực hiện,Hành động,Đối tượng,Chi tiết');
      expect(lines[1], contains('"2026-11-08 09:41"'));
      expect(lines[1], contains('"Chủ, ""Minh"""'));
      expect(lines[1], contains('Thu hồi thành viên'));
    });

    test('chặn CSV injection: ô bắt đầu bằng = + - @ được thêm dấu nháy', () {
      final csv = auditCsv([
        AuditEvent(id: 1, at: DateTime(2026), action: 'x', entity: '=SUM(A1)', actorName: '+cmd'),
      ]);
      expect(csv, contains('"\'=SUM(A1)"'));
      expect(csv, contains('"\'+cmd"'));
    });

    test('hành động lạ giữ nguyên mã để không che dữ liệu', () {
      expect(auditLabel('mot_hanh_dong_moi'), 'mot_hanh_dong_moi');
    });
  });
}
