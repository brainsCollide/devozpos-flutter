import 'package:devoz_pos/core/auth/employee_role.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

int _asInt(Object? value, String field) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw ValidationException('Medan "$field" dari server tidak valid.');
}

bool _asBool(Object? value, String field) {
  if (value is bool) return value;
  throw ValidationException('Medan "$field" dari server tidak valid.');
}

String _asString(Object? value, String field, {bool allowNull = false}) {
  if (value is String) return value;
  if (value == null && allowNull) return '';
  throw ValidationException('Medan "$field" dari server tidak valid.');
}

DateTime _asDate(Object? value, String field) {
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toUtc();
  }
  throw ValidationException('Medan "$field" dari server tidak valid.');
}

Map<String, dynamic> _asMap(Object? value, String field) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw ValidationException('Medan "$field" dari server tidak valid.');
}

List<Map<String, dynamic>> _asList(Object? value, String field) {
  if (value is! List) throw ValidationException('Medan "$field" dari server tidak valid.');
  return value.map((item) => _asMap(item, field)).toList(growable: false);
}

class LoginResponse {
  const LoginResponse({required this.token});

  final String token;

  factory LoginResponse.fromJson(Map<String, dynamic> json) {
    return LoginResponse(token: _asString(json['token'], 'token'));
  }
}

class OutletDto {
  const OutletDto({
    required this.id,
    required this.name,
    required this.serviceBp,
    required this.taxBp,
    required this.taxInclusive,
    required this.roundTo,
    required this.receiptFooter,
  });

  final String id;
  final String name;
  final int serviceBp;
  final int taxBp;
  final bool taxInclusive;
  final int roundTo;
  final String receiptFooter;

  factory OutletDto.fromJson(Map<String, dynamic> json) {
    return OutletDto(
      id: _asString(json['id'], 'outlet.id'),
      name: _asString(json['name'], 'outlet.name'),
      serviceBp: _asInt(json['service_bp'] ?? 0, 'outlet.service_bp'),
      taxBp: _asInt(json['tax_bp'] ?? 0, 'outlet.tax_bp'),
      taxInclusive: _asBool(json['tax_inclusive'] ?? false, 'outlet.tax_inclusive'),
      roundTo: _asInt(json['round_to'] ?? 1, 'outlet.round_to'),
      receiptFooter: _asString(json['receipt_footer'], 'outlet.receipt_footer', allowNull: true),
    );
  }
}

class DeviceRegistrationDto {
  const DeviceRegistrationDto({required this.id, required this.token});

  final String id;
  final String token;

  factory DeviceRegistrationDto.fromJson(Map<String, dynamic> json) {
    return DeviceRegistrationDto(
      id: _asString(json['id'], 'device.id'),
      token: _asString(json['token'], 'device.token'),
    );
  }
}

class CategoryDto {
  const CategoryDto({required this.id, required this.name, required this.active});

  final String id;
  final String name;
  final bool active;

  factory CategoryDto.fromJson(Map<String, dynamic> json) => CategoryDto(
        id: _asString(json['id'], 'category.id'),
        name: _asString(json['name'], 'category.name'),
        active: _asBool(json['active'] ?? true, 'category.active'),
      );
}

class ProductDto {
  const ProductDto({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.sku,
    required this.price,
    required this.imageUrl,
    required this.active,
  });

  final String id;
  final String? categoryId;
  final String name;
  final String? sku;
  final int price;
  final String? imageUrl;
  final bool active;

  factory ProductDto.fromJson(Map<String, dynamic> json) => ProductDto(
        id: _asString(json['id'], 'product.id'),
        categoryId: json['category_id'] as String?,
        name: _asString(json['name'], 'product.name'),
        sku: json['sku'] as String?,
        price: _asInt(json['price'], 'product.price'),
        imageUrl: json['image_url'] as String?,
        active: _asBool(json['active'] ?? true, 'product.active'),
      );
}

class DiningTableDto {
  const DiningTableDto({
    required this.id,
    required this.outletId,
    required this.area,
    required this.name,
    required this.active,
  });

  final String id;
  final String outletId;
  final String area;
  final String name;
  final bool active;

  factory DiningTableDto.fromJson(Map<String, dynamic> json) => DiningTableDto(
        id: _asString(json['id'], 'table.id'),
        outletId: _asString(json['outlet_id'], 'table.outlet_id'),
        area: _asString(json['area'] ?? '', 'table.area'),
        name: _asString(json['name'], 'table.name'),
        active: _asBool(json['active'] ?? true, 'table.active'),
      );
}

class EmployeeDto {
  const EmployeeDto({
    required this.id,
    required this.name,
    required this.role,
    required this.active,
    required this.pinHash,
  });

  final String id;
  final String name;
  final String role;
  final bool active;
  final String pinHash;

  EmployeeRole? get employeeRole => EmployeeRole.tryParse(role);

  bool get canOperateRegister => employeeRole?.canOperateRegister ?? false;

  factory EmployeeDto.fromJson(Map<String, dynamic> json) => EmployeeDto(
        id: _asString(json['id'], 'employee.id'),
        name: _asString(json['name'], 'employee.name'),
        role: _asString(json['role'], 'employee.role'),
        active: _asBool(json['active'] ?? true, 'employee.active'),
        pinHash: _asString(json['pin_hash'] ?? '', 'employee.pin_hash'),
      );
}

class ModifierGroupDto {
  const ModifierGroupDto({
    required this.id,
    required this.name,
    required this.minSelect,
    required this.maxSelect,
    required this.active,
  });

  final String id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final bool active;

  factory ModifierGroupDto.fromJson(Map<String, dynamic> json) => ModifierGroupDto(
        id: _asString(json['id'], 'modifierGroup.id'),
        name: _asString(json['name'], 'modifierGroup.name'),
        minSelect: _asInt(json['min_select'] ?? 0, 'modifierGroup.min_select'),
        maxSelect: _asInt(json['max_select'] ?? 1, 'modifierGroup.max_select'),
        active: _asBool(json['active'] ?? true, 'modifierGroup.active'),
      );
}

class ModifierDto {
  const ModifierDto({
    required this.id,
    required this.groupId,
    required this.name,
    required this.price,
    required this.active,
  });

  final String id;
  final String groupId;
  final String name;
  final int price;
  final bool active;

  factory ModifierDto.fromJson(Map<String, dynamic> json) => ModifierDto(
        id: _asString(json['id'], 'modifier.id'),
        groupId: _asString(json['group_id'], 'modifier.group_id'),
        name: _asString(json['name'], 'modifier.name'),
        price: _asInt(json['price'] ?? 0, 'modifier.price'),
        active: _asBool(json['active'] ?? true, 'modifier.active'),
      );
}

class ProductGroupDto {
  const ProductGroupDto({required this.productId, required this.groupId});

  final String productId;
  final String groupId;

  factory ProductGroupDto.fromJson(Map<String, dynamic> json) => ProductGroupDto(
        productId: _asString(json['product_id'], 'productGroup.product_id'),
        groupId: _asString(json['group_id'], 'productGroup.group_id'),
      );
}

class IngredientDto {
  const IngredientDto({
    required this.id,
    required this.name,
    required this.unit,
    required this.minQty,
    required this.active,
    required this.stock,
  });

  final String id;
  final String name;
  final String unit;
  final int minQty;
  final bool active;
  final double stock;

  factory IngredientDto.fromJson(Map<String, dynamic> json) {
    final rawStock = json['stock'];
    return IngredientDto(
      id: _asString(json['id'], 'ingredient.id'),
      name: _asString(json['name'], 'ingredient.name'),
      unit: _asString(json['unit'], 'ingredient.unit'),
      minQty: _asInt(json['min_qty'] ?? 0, 'ingredient.min_qty'),
      active: _asBool(json['active'] ?? true, 'ingredient.active'),
      stock: rawStock is num ? rawStock.toDouble() : double.tryParse('$rawStock') ?? 0,
    );
  }
}

class RecipeDto {
  const RecipeDto({required this.productId, required this.ingredientId, required this.qty});

  final String productId;
  final String ingredientId;
  final int qty;

  factory RecipeDto.fromJson(Map<String, dynamic> json) => RecipeDto(
        productId: _asString(json['product_id'], 'recipe.product_id'),
        ingredientId: _asString(json['ingredient_id'], 'recipe.ingredient_id'),
        qty: _asInt(json['qty'], 'recipe.qty'),
      );
}

class ModifierRecipeDto {
  const ModifierRecipeDto({required this.modifierId, required this.ingredientId, required this.qty});

  final String modifierId;
  final String ingredientId;
  final int qty;

  factory ModifierRecipeDto.fromJson(Map<String, dynamic> json) => ModifierRecipeDto(
        modifierId: _asString(json['modifier_id'], 'modifierRecipe.modifier_id'),
        ingredientId: _asString(json['ingredient_id'], 'modifierRecipe.ingredient_id'),
        qty: _asInt(json['qty'], 'modifierRecipe.qty'),
      );
}

class SubscriptionDto {
  const SubscriptionDto({
    required this.plan,
    required this.until,
    required this.graceUntil,
    required this.graceDays,
    required this.state,
    required this.daysLeft,
  });

  final String plan;
  final DateTime until;
  final DateTime graceUntil;
  final int graceDays;
  final String state;
  final int daysLeft;

  bool get isActive => state == 'active';
  bool get isGrace => state == 'grace';
  bool get isExpired => state == 'expired';

  factory SubscriptionDto.fromJson(Map<String, dynamic> json) => SubscriptionDto(
        plan: _asString(json['plan'] ?? '', 'subscription.plan'),
        until: _asDate(json['until'], 'subscription.until'),
        graceUntil: _asDate(json['grace_until'], 'subscription.grace_until'),
        graceDays: _asInt(json['grace_days'] ?? 0, 'subscription.grace_days'),
        state: _asString(json['state'] ?? 'active', 'subscription.state'),
        daysLeft: _asInt(json['days_left'] ?? 0, 'subscription.days_left'),
      );
}

/// Full snapshot returned by `GET sync/pull`.
class CatalogSnapshot {
  const CatalogSnapshot({
    required this.outlet,
    required this.categories,
    required this.products,
    required this.tables,
    required this.employees,
    required this.modifierGroups,
    required this.modifiers,
    required this.productGroups,
    required this.ingredients,
    required this.recipes,
    required this.modifierRecipes,
    required this.subscription,
    required this.raw,
  });

  final OutletDto outlet;
  final List<CategoryDto> categories;
  final List<ProductDto> products;
  final List<DiningTableDto> tables;
  final List<EmployeeDto> employees;
  final List<ModifierGroupDto> modifierGroups;
  final List<ModifierDto> modifiers;
  final List<ProductGroupDto> productGroups;
  final List<IngredientDto> ingredients;
  final List<RecipeDto> recipes;
  final List<ModifierRecipeDto> modifierRecipes;
  final SubscriptionDto subscription;

  /// Original decoded payload; used to compute the catalog version hash.
  final Map<String, dynamic> raw;

  factory CatalogSnapshot.fromJson(Map<String, dynamic> json) {
    return CatalogSnapshot(
      outlet: OutletDto.fromJson(_asMap(json['outlet'], 'outlet')),
      categories: _asList(json['categories'], 'categories').map(CategoryDto.fromJson).toList(growable: false),
      products: _asList(json['products'], 'products').map(ProductDto.fromJson).toList(growable: false),
      tables: _asList(json['tables'], 'tables').map(DiningTableDto.fromJson).toList(growable: false),
      employees: _asList(json['employees'], 'employees').map(EmployeeDto.fromJson).toList(growable: false),
      modifierGroups: _asList(json['modifierGroups'], 'modifierGroups')
          .map(ModifierGroupDto.fromJson)
          .toList(growable: false),
      modifiers: _asList(json['modifiers'], 'modifiers').map(ModifierDto.fromJson).toList(growable: false),
      productGroups:
          _asList(json['productGroups'], 'productGroups').map(ProductGroupDto.fromJson).toList(growable: false),
      ingredients: _asList(json['ingredients'], 'ingredients').map(IngredientDto.fromJson).toList(growable: false),
      recipes: _asList(json['recipes'], 'recipes').map(RecipeDto.fromJson).toList(growable: false),
      modifierRecipes: _asList(json['modifierRecipes'], 'modifierRecipes')
          .map(ModifierRecipeDto.fromJson)
          .toList(growable: false),
      subscription: SubscriptionDto.fromJson(_asMap(json['subscription'], 'subscription')),
      raw: json,
    );
  }
}

class PushOperation {
  const PushOperation({required this.id, required this.type, required this.data});

  final String id;
  final String type;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => {'id': id, 'type': type, 'data': data};
}

class PushResult {
  const PushResult({required this.id, required this.ok, this.status, this.error, this.retry = true});

  final String id;
  final bool ok;
  final String? status;
  final String? error;
  final bool retry;

  bool get isDuplicate => ok && status == 'duplicate';

  factory PushResult.fromJson(Map<String, dynamic> json) {
    return PushResult(
      id: _asString(json['id'], 'result.id'),
      ok: _asBool(json['ok'], 'result.ok'),
      status: json['status'] as String?,
      error: json['error'] as String?,
      retry: json['retry'] as bool? ?? true,
    );
  }
}

class PushResponse {
  const PushResponse({required this.results});

  final List<PushResult> results;

  factory PushResponse.fromJson(Map<String, dynamic> json) {
    return PushResponse(results: _asList(json['results'], 'results').map(PushResult.fromJson).toList());
  }
}
