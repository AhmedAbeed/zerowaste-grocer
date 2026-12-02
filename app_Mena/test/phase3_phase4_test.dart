import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/features/admin/presentation/screens/branches_screen.dart';
import 'package:zerowaste_grocer/features/admin/presentation/widgets/manage_staff_dialog.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/messaging/domain/models/chat_models.dart';
import 'package:zerowaste_grocer/features/reorder/presentation/widgets/custom_order_dialog.dart';

void main() {
  const adminUser = AppUser(
    id: 'USR-000',
    name: 'Enterprise Admin',
    role: UserRole.systemAdmin,
    token: 'admin_tok',
    assignedStores: [1, 2, 3],
  );

  const manager1 = AppUser(
    id: 'USR-101',
    name: 'Metro Downtown Manager',
    role: UserRole.storeManager,
    token: 'mgr1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  const clerk1 = AppUser(
    id: 'USR-103',
    name: 'Metro Downtown Clerk',
    role: UserRole.inventoryClerk,
    token: 'clk1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  const auditor1 = AppUser(
    id: 'USR-102',
    name: 'Metro Downtown Auditor',
    role: UserRole.inventoryAuditor,
    token: 'aud1_tok',
    storeId: 1,
    assignedStores: [1],
  );

  tearDown(() {
    MockDatabase.instance.resetAdminState();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Phase 3 & Phase 4 Regression Suite', () {
    testWidgets(
      'CustomOrderDialog shows AI Predicted Demand, Use AI Qty quick-fill, and overstock warning',
      (tester) async {
        MockDatabase.instance.setCurrentUser(manager1);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
              currentUserProvider.overrideWith((ref) => manager1),
            ],
            child: const MaterialApp(
              home: Scaffold(body: CustomOrderDialog()),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(find.text('AI Demand Guidance'), findsOneWidget);
        expect(find.textContaining('Predicted Demand: 46 units'), findsOneWidget);
        expect(find.textContaining('AI Recommended: 33 units'), findsOneWidget);
        expect(find.text('Use AI Qty'), findsOneWidget);

        // Tap quick-fill and verify order quantity becomes 33
        await tester.tap(find.text('Use AI Qty'));
        await tester.pumpAndSettle();
        final qtyField = tester.widget<TextFormField>(find.byType(TextFormField).first);
        expect(qtyField.controller?.text, '33');

        // Enter excessive quantity -> Overstock warning displays
        await tester.enterText(find.byType(TextFormField).first, '90');
        await tester.pumpAndSettle();
        expect(find.textContaining('Overstock warning:'), findsOneWidget);
      },
    );

    test('Accepting markdown alert posts automated Clerk task in Branch Clerks Group only', () {
      final db = MockDatabase.instance;
      db.setCurrentUser(manager1);

      final alerts = db.getAlerts(1, user: manager1);
      expect(alerts, isNotEmpty);
      final targetAlert = alerts.first;

      db.acceptMarkdown(targetAlert.id);

      final clerkThreads = db.getChatThreads(user: clerk1);
      final clerksGroup = clerkThreads.firstWhere(
        (t) => t.groupTier == ChatGroupTier.clerks,
      );
      final clerkMessages = db.getThreadMessages(clerksGroup.id, user: clerk1);
      final expectedTask = clerkMessages.where(
        (m) =>
            m.body.contains(targetAlert.productName) &&
            m.body.contains(targetAlert.batchId ?? targetAlert.id) &&
            m.body.contains('Re-price'),
      );
      expect(expectedTask, isNotEmpty);

      final auditorThreads = db.getChatThreads(user: auditor1);
      final auditorsGroup = auditorThreads.firstWhere(
        (t) => t.groupTier == ChatGroupTier.auditors,
      );
      final auditorMessages =
          db.getThreadMessages(auditorsGroup.id, user: auditor1);
      expect(
        auditorMessages.any((m) => m.body.contains(targetAlert.batchId ?? targetAlert.id)),
        isFalse,
      );
    });

    test('Branch dashboard metrics and batches are strictly isolated per store', () {
      final db = MockDatabase.instance;
      db.setCurrentUser(adminUser);

      final m1 = db.getMetrics(1, user: adminUser);
      final m2 = db.getMetrics(2, user: adminUser);
      final m3 = db.getMetrics(3, user: adminUser);

      expect(
        {(m1.unitsAtRisk, m1.pendingOrders), (m2.unitsAtRisk, m2.pendingOrders), (m3.unitsAtRisk, m3.pendingOrders)}.length,
        3,
      );

      // Verify store-level access denial for Store #1 manager inspecting Store #2
      db.setCurrentUser(manager1);
      expect(
        () => db.getMetrics(2, user: manager1),
        throwsA(isA<BranchForbiddenException>()),
      );
    });

    test('Editing Master SKU syncs name/sku/category/unitCost while preserving branch selling price', () {
      final db = MockDatabase.instance;

      final master = db.createMasterProduct(
        sku: 'PRD-SYNC-01',
        name: 'Sync Test Mango',
        category: ProductCategory.produce,
        unitCost: 1.40,
        unitPrice: 3.20,
        shelfLifeDays: 6,
        safetyStock: 8,
      );
      final assigned = db.addMasterProductToBranch(1, master.id);
      expect(assigned.unitPrice, 3.20);

      final updated = db.updateMasterProduct(
        master.id,
        sku: 'DRY-SYNC-02',
        name: 'Sync Updated Yogurt',
        category: ProductCategory.dairy,
        unitCost: 2.05,
        unitPrice: 4.50,
        shelfLifeDays: 9,
        safetyStock: 10,
      );
      expect(updated.sku, 'DRY-SYNC-02');
      expect(updated.unitCost, 2.05);

      final branchProduct = db
          .getProducts(1, user: adminUser)
          .firstWhere((p) => p.id == assigned.productId);
      expect(branchProduct.name, 'Sync Updated Yogurt');
      expect(branchProduct.sku, 'DRY-SYNC-02');
      expect(branchProduct.category, ProductCategory.dairy);
      expect(branchProduct.unitCost, 2.05);
      // Selling unitPrice on existing branch SKU must remain preserved
      expect(branchProduct.unitPrice, 3.20);

      db.deleteMasterProduct(master.id);
      expect(db.getMasterCatalog().any((m) => m.id == master.id), isFalse);
    });

    testWidgets('Master Catalog Tab allows editing and deleting a Master SKU via UI', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => adminUser),
          ],
          child: const MaterialApp(home: BranchesScreen()),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      // Switch to Master Catalog tab
      await tester.tap(find.text('Master Catalog'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Edit Master SKU'), findsWidgets);
      expect(find.byTooltip('Delete Master SKU'), findsWidgets);

      await tester.tap(find.byTooltip('Edit Master SKU').first);
      await tester.pumpAndSettle();
      expect(find.text('Edit Master Product'), findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);
    });

    testWidgets('ManageStaffDialog supports + Add Custom User and enrolls user in branch group chats', (tester) async {
      final db = MockDatabase.instance;
      db.setCurrentUser(adminUser);

      final branch1 = db.getAdminBranches().first;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => adminUser),
          ],
          child: MaterialApp(
            home: Scaffold(body: ManageStaffDialog(branch: branch1)),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Custom User'));
      await tester.pumpAndSettle();
      expect(find.text('Add Custom Staff User'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name'),
        'Tariq Extra Clerk',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email Address'),
        'tariq.clerk@zerowaste.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'tariq123',
      );
      await tester.tap(find.text('Create User'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      // New user can log in and receives Store 1 Clerks + Master groups
      final customUser = db.authenticate('tariq.clerk@zerowaste.com', 'tariq123');
      expect(customUser.role, UserRole.inventoryClerk);
      expect(customUser.storeId, 1);

      final threads = db.getChatThreads(user: customUser);
      expect(
        threads.map((t) => t.groupKey).toSet(),
        equals({'branch_1_clerks', 'branch_1_master'}),
      );
    });
  });
}
