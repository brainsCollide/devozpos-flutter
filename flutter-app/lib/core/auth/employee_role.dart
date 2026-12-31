/// Canonical mapping of the backend employee roles (`lib/employees.ts` in
/// `devoz-pos-web`): `owner`, `kasir`, `pelayan`.
///
/// The values are matched exactly as stored by the API. Unknown values are
/// left unstyled and grant no privileges.
enum EmployeeRole {
  owner(
    'owner',
    'Owner',
    canOperateRegister: true,
    canTakeOrders: true,
    canApprove: true,
  ),
  kasir(
    'kasir',
    'Kasir',
    canOperateRegister: true,
    canTakeOrders: true,
    canApprove: false,
  ),
  pelayan(
    'pelayan',
    'Pelayan',
    canOperateRegister: false,
    canTakeOrders: true,
    canApprove: false,
  );

  const EmployeeRole(
    this.value,
    this.label, {
    required this.canOperateRegister,
    required this.canTakeOrders,
    required this.canApprove,
  });

  /// Exact `employees[].role` value returned by the backend.
  final String value;

  /// Indonesian display label, matching the owner dashboard.
  final String label;

  /// Payments, shifts, and cash movements (`kasir` or `owner` on the server).
  final bool canOperateRegister;

  /// `order.create` and `order.add_items` (any active employee).
  final bool canTakeOrders;

  /// Voids, refunds, and discounts (`owner` approval required by the server).
  final bool canApprove;

  static EmployeeRole? tryParse(String value) => switch (value) {
        'owner' => EmployeeRole.owner,
        'kasir' => EmployeeRole.kasir,
        'pelayan' => EmployeeRole.pelayan,
        _ => null,
      };

  static String labelFor(String value) => tryParse(value)?.label ?? value;

  static bool canOperateRegisterFor(String value) =>
      tryParse(value)?.canOperateRegister ?? false;
}
