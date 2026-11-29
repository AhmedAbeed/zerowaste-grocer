import '../../../features/admin/domain/models/admin_models.dart';
import '../../../features/catalog/domain/models/product.dart';
import '../mock_database.dart';

class AdminMockDataSource {
  final MockDatabase _db = MockDatabase.instance;

  Future<List<AdminBranchSummary>> getBranches() async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getAdminBranches();
  }

  Future<AdminBranchSummary> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.createAdminBranch(
      name: name,
      location: location,
      seedDefaultCatalog: seedDefaultCatalog,
    );
  }

  Future<AdminGlobalAnalytics> getGlobalAnalytics() async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getAdminGlobalAnalytics();
  }

  Future<List<StaffMember>> getBranchStaff(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getBranchStaff(storeId);
  }

  Future<StaffMember> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.updateUserAssignment(userId, role: role, storeId: storeId);
  }

  Future<List<MasterProductItem>> getMasterCatalog() async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getMasterCatalog();
  }

  Future<MasterProductItem> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.createMasterProduct(
      sku: sku,
      name: name,
      category: category,
      unitCost: unitCost,
      unitPrice: unitPrice,
      shelfLifeDays: shelfLifeDays,
      safetyStock: safetyStock,
    );
  }

  Future<BranchCatalogOverview> getBranchCatalog(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getBranchCatalog(storeId);
  }

  Future<BranchCatalogItem> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.addMasterProductToBranch(storeId, masterProductId);
  }

  Future<void> removeProductFromBranch(int storeId, int productId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    _db.removeProductFromBranch(storeId, productId);
  }
}
