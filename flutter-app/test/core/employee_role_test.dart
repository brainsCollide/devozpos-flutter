import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/employee_role.dart';
import 'package:devoz_pos/shared/utilities/labels.dart';

EmployeeDto _employeeWithRole(String role) => EmployeeDto.fromJson({
      'id': 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
      'name': 'Karyawan',
      'role': role,
      'active': true,
      'pin_hash': '',
    });

void main() {
  group('EmployeeRole', () {
    test('maps exactly the three backend role values', () {
      expect(EmployeeRole.values.map((role) => role.value).toList(), ['owner', 'kasir', 'pelayan']);
      expect(EmployeeRole.tryParse('owner'), EmployeeRole.owner);
      expect(EmployeeRole.tryParse('kasir'), EmployeeRole.kasir);
      expect(EmployeeRole.tryParse('pelayan'), EmployeeRole.pelayan);
    });

    test('does not invent aliases or roles outside the backend contract', () {
      expect(EmployeeRole.tryParse('waiter'), isNull);
      expect(EmployeeRole.tryParse('Pelayan'), isNull);
      expect(EmployeeRole.tryParse('cashier'), isNull);
      expect(EmployeeRole.tryParse(''), isNull);
      expect(EmployeeRole.canOperateRegisterFor('admin'), isFalse, reason: 'unknown roles grant no privileges');
    });

    test('labels match the owner dashboard', () {
      expect(employeeRoleLabel('owner'), 'Owner');
      expect(employeeRoleLabel('kasir'), 'Kasir');
      expect(employeeRoleLabel('pelayan'), 'Pelayan');
      expect(employeeRoleLabel('lainnya'), 'lainnya');
    });

    test('capabilities mirror the backend role rules', () {
      expect(EmployeeRole.owner.canOperateRegister, isTrue);
      expect(EmployeeRole.owner.canTakeOrders, isTrue);
      expect(EmployeeRole.owner.canApprove, isTrue);

      expect(EmployeeRole.kasir.canOperateRegister, isTrue);
      expect(EmployeeRole.kasir.canTakeOrders, isTrue);
      expect(EmployeeRole.kasir.canApprove, isFalse);

      expect(EmployeeRole.pelayan.canOperateRegister, isFalse, reason: 'pelayan cannot take payments or run shifts');
      expect(EmployeeRole.pelayan.canTakeOrders, isTrue, reason: 'pelayan can create orders and add items');
      expect(EmployeeRole.pelayan.canApprove, isFalse);
    });

    test('EmployeeDto recognises owner, kasir and pelayan roles', () {
      for (final role in EmployeeRole.values) {
        final dto = _employeeWithRole(role.value);
        expect(dto.role, role.value, reason: 'raw role value is preserved');
        expect(dto.employeeRole, role);
      }
      expect(_employeeWithRole('kasir').canOperateRegister, isTrue);
      expect(_employeeWithRole('owner').canOperateRegister, isTrue);
      expect(_employeeWithRole('pelayan').canOperateRegister, isFalse);
      expect(_employeeWithRole('lainnya').employeeRole, isNull);
      expect(_employeeWithRole('lainnya').canOperateRegister, isFalse);
    });
  });
}
