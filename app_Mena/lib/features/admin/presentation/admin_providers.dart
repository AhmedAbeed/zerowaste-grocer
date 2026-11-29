import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_admin_repository.dart';
import '../../../core/network/dio_client.dart';
import '../data/repositories/remote_admin_repository.dart';
import '../domain/models/admin_models.dart';
import '../domain/repositories/admin_repository.dart';

/// Repository provider switching between live FastAPI Admin endpoints and [MockDatabase].
final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockAdminRepository();
  }
  final dio = ref.watch(dioProvider);
  return RemoteAdminRepository(dio: dio);
});

/// Admin branch control summaries (manager, staff count, SKU count, stock).
final adminBranchesProvider =
    FutureProvider<List<AdminBranchSummary>>((ref) async {
  return ref.watch(adminRepositoryProvider).getBranches();
});

/// Aggregated enterprise-wide analytics KPIs.
final adminGlobalAnalyticsProvider =
    FutureProvider<AdminGlobalAnalytics>((ref) async {
  return ref.watch(adminRepositoryProvider).getGlobalAnalytics();
});

/// Staff members assigned to a specific branch [storeId].
final branchStaffProvider =
    FutureProvider.autoDispose.family<List<StaffMember>, int>((ref, storeId) {
  return ref.watch(adminRepositoryProvider).getBranchStaff(storeId);
});

/// Global Master Catalog SKUs managed by Enterprise Admin.
final masterCatalogProvider =
    FutureProvider<List<MasterProductItem>>((ref) async {
  return ref.watch(adminRepositoryProvider).getMasterCatalog();
});

/// Branch-specific product assortment & available master catalog additions.
final branchCatalogProvider = FutureProvider.autoDispose
    .family<BranchCatalogOverview, int>((ref, storeId) {
  return ref.watch(adminRepositoryProvider).getBranchCatalog(storeId);
});
