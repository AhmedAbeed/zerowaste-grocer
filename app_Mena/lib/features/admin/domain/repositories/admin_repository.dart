import '../../../catalog/domain/models/product.dart';
import '../models/admin_models.dart';

abstract class AdminRepository {
  Future<List<AdminBranchSummary>> getBranches();

  Future<AdminBranchSummary> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
  });

  Future<AdminGlobalAnalytics> getGlobalAnalytics();

  Future<List<StaffMember>> getBranchStaff(int storeId);

  Future<StaffMember> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
  });

  Future<List<MasterProductItem>> getMasterCatalog();

  Future<MasterProductItem> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  });

  Future<BranchCatalogOverview> getBranchCatalog(int storeId);

  Future<BranchCatalogItem> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  );

  Future<void> removeProductFromBranch(int storeId, int productId);
}
