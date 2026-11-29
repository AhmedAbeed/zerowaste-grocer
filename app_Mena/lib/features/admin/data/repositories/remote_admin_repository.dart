import 'package:dio/dio.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../../catalog/domain/models/product.dart';
import '../../domain/models/admin_models.dart';
import '../../domain/repositories/admin_repository.dart';
import '../datasources/admin_remote_datasource.dart';

class RemoteAdminRepository implements AdminRepository {
  RemoteAdminRepository({required Dio dio})
      : _dataSource = AdminRemoteDataSource(dio);

  final AdminRemoteDataSource _dataSource;

  @override
  Future<List<AdminBranchSummary>> getBranches() =>
      guardApiCall(_dataSource.getBranches);

  @override
  Future<AdminBranchSummary> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
  }) =>
      guardApiCall(
        () => _dataSource.createBranch(
          name: name,
          location: location,
          seedDefaultCatalog: seedDefaultCatalog,
        ),
      );

  @override
  Future<AdminGlobalAnalytics> getGlobalAnalytics() =>
      guardApiCall(_dataSource.getGlobalAnalytics);

  @override
  Future<List<StaffMember>> getBranchStaff(int storeId) =>
      guardApiCall(() => _dataSource.getBranchStaff(storeId));

  @override
  Future<StaffMember> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
  }) =>
      guardApiCall(
        () => _dataSource.updateUserAssignment(
          userId,
          role: role,
          storeId: storeId,
        ),
      );

  @override
  Future<List<MasterProductItem>> getMasterCatalog() =>
      guardApiCall(_dataSource.getMasterCatalog);

  @override
  Future<MasterProductItem> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) =>
      guardApiCall(
        () => _dataSource.createMasterProduct(
          sku: sku,
          name: name,
          category: category,
          unitCost: unitCost,
          unitPrice: unitPrice,
          shelfLifeDays: shelfLifeDays,
          safetyStock: safetyStock,
        ),
      );

  @override
  Future<BranchCatalogOverview> getBranchCatalog(int storeId) =>
      guardApiCall(() => _dataSource.getBranchCatalog(storeId));

  @override
  Future<BranchCatalogItem> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) =>
      guardApiCall(
        () => _dataSource.addMasterProductToBranch(storeId, masterProductId),
      );

  @override
  Future<void> removeProductFromBranch(int storeId, int productId) =>
      guardApiCall(
        () => _dataSource.removeProductFromBranch(storeId, productId),
      );
}
