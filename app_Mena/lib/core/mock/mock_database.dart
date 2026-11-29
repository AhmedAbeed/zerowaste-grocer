import 'package:dio/dio.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/features/admin/domain/models/admin_models.dart';
import 'package:zerowaste_grocer/features/alerts/domain/models/spoilage_alert.dart';
import 'package:zerowaste_grocer/features/analytics/domain/models/waste_metrics.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/messaging/domain/models/chat_models.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';

/// Pre-configured seeded account record inside [MockDatabase].
class MockUserAccount {
  const MockUserAccount({
    required this.id,
    required this.email,
    required this.password,
    required this.name,
    required this.role,
    this.storeId,
    this.assignedStores = const [],
    this.acceptedPasswords = const [],
  });

  final String id;
  final String email;
  final String password;
  final String name;
  final UserRole role;
  final int? storeId;
  final List<int> assignedStores;
  final List<String> acceptedPasswords;

  bool matchesPassword(String candidate) {
    return candidate == password || acceptedPasswords.contains(candidate);
  }

  AppUser toAppUser({required String token}) {
    return AppUser(
      id: id,
      name: name,
      role: role,
      token: token,
      storeId: storeId,
      assignedStores: assignedStores,
    );
  }
}

/// Singleton in-memory mock database that maintains consistent,
/// mutable state across all features for ZeroWaste Grocer.
class MockDatabase {
  MockDatabase._() {
    _initialize();
  }

  static final MockDatabase instance = MockDatabase._();

  // Stores
  final List<Store> _stores = [];

  // Pre-configured accounts (mutable for dynamic branch creation & staff management)
  final List<MockUserAccount> _users = [];
  int _nextMockUserSeq = 400;

  // Global Master Catalog (mutable for Enterprise Admin curation)
  final List<Product> _masterCatalog = [];
  int _nextBranchProductId = 1000;

  // Currently authenticated mock session user (for standalone mock repository tests)
  AppUser? _currentUser;

  AppUser? get currentUser => _currentUser;

  void setCurrentUser(AppUser? user) {
    _currentUser = user;
  }

  void clearCurrentUser() {
    _currentUser = null;
  }

  List<MockUserAccount> get seededUsers => List.unmodifiable(_users);

  // Products per store: storeId -> List<Product>
  late final Map<int, List<Product>> _productsByStore;

  // Batches: productId -> List<ProductBatch>
  late final Map<int, List<ProductBatch>> _batchesByProduct;

  // Predicted demand per product for batch alert evaluation
  late final Map<int, int> _productBatchPredictedDemand;

  // Recommendations per store: storeId -> List<Recommendation>
  late final Map<int, List<Recommendation>> _recommendationsByStore;

  // Dismissed recommendation product IDs per store: storeId -> Set<int>
  late final Map<int, Set<int>> _dismissedRecommendationsByStore;

  // Approved & manual order history per store: storeId -> List<ApprovedOrder>
  late final Map<int, List<ApprovedOrder>> _approvedOrdersByStore;

  int _nextOrderId = 100;

  // Alerts per store: storeId -> List<SpoilageAlert>
  late final Map<int, List<SpoilageAlert>> _alertsByStore;

  // Sales points (30 days)
  late final Map<int, List<SalesPoint>> _salesPointsByStore;

  // Category waste units: storeId -> Map<ProductCategory, int>
  late final Map<int, Map<ProductCategory, int>> _categoryWasteByStore;

  // Two-way internal messaging state (replaces legacy one-way broadcasts)
  final List<_MockChatThread> _chatThreads = [];
  final Map<int, List<ChatMessage>> _chatMessagesByThread = {};
  int _nextThreadId = 1;
  int _nextMessageId = 1;

  void _seedCoreStoresAndUsers() {
    _stores
      ..clear()
      ..addAll(const [
        Store(
          id: 1,
          name: 'Metro Downtown Branch',
          location: '101 Grand Ave, Central Metro',
        ),
        Store(
          id: 2,
          name: 'Suburban Supercenter',
          location: '450 Valley Blvd, Westside Suburbs',
        ),
        Store(
          id: 3,
          name: 'Harbor Organic Market',
          location: '72 Ocean View Dr, Marina Bay',
        ),
      ]);

    _users
      ..clear()
      ..addAll(const [
        MockUserAccount(
          id: 'USR-000',
          email: 'admin@zerowaste.com',
          password: 'password123',
          acceptedPasswords: ['admin123'],
          name: 'Enterprise Admin',
          role: UserRole.systemAdmin,
          storeId: null,
          assignedStores: [1, 2, 3],
        ),
        // Store #1 (Metro Downtown)
        MockUserAccount(
          id: 'USR-101',
          email: 'manager1@zerowaste.com',
          password: 'password123',
          name: 'Metro Downtown Manager',
          role: UserRole.storeManager,
          storeId: 1,
          assignedStores: [1],
        ),
        MockUserAccount(
          id: 'USR-102',
          email: 'auditor1@zerowaste.com',
          password: 'password123',
          name: 'Metro Downtown Auditor',
          role: UserRole.inventoryAuditor,
          storeId: 1,
          assignedStores: [1],
        ),
        MockUserAccount(
          id: 'USR-103',
          email: 'clerk1@zerowaste.com',
          password: 'password123',
          name: 'Metro Downtown Clerk',
          role: UserRole.inventoryClerk,
          storeId: 1,
          assignedStores: [1],
        ),
        // Store #2 (Suburban Supercenter)
        MockUserAccount(
          id: 'USR-201',
          email: 'manager2@zerowaste.com',
          password: 'password123',
          name: 'Suburban Supercenter Manager',
          role: UserRole.storeManager,
          storeId: 2,
          assignedStores: [2],
        ),
        MockUserAccount(
          id: 'USR-202',
          email: 'auditor2@zerowaste.com',
          password: 'password123',
          name: 'Suburban Supercenter Auditor',
          role: UserRole.inventoryAuditor,
          storeId: 2,
          assignedStores: [2],
        ),
        MockUserAccount(
          id: 'USR-203',
          email: 'clerk2@zerowaste.com',
          password: 'password123',
          name: 'Suburban Supercenter Clerk',
          role: UserRole.inventoryClerk,
          storeId: 2,
          assignedStores: [2],
        ),
        // Store #3 (Harbor Organic Market)
        MockUserAccount(
          id: 'USR-301',
          email: 'manager3@zerowaste.com',
          password: 'password123',
          name: 'Harbor Organic Manager',
          role: UserRole.storeManager,
          storeId: 3,
          assignedStores: [3],
        ),
        MockUserAccount(
          id: 'USR-302',
          email: 'auditor3@zerowaste.com',
          password: 'password123',
          name: 'Harbor Organic Auditor',
          role: UserRole.inventoryAuditor,
          storeId: 3,
          assignedStores: [3],
        ),
        MockUserAccount(
          id: 'USR-303',
          email: 'clerk3@zerowaste.com',
          password: 'password123',
          name: 'Harbor Organic Clerk',
          role: UserRole.inventoryClerk,
          storeId: 3,
          assignedStores: [3],
        ),
      ]);
    _nextMockUserSeq = 400;
  }

  void _initialize() {
    _seedCoreStoresAndUsers();

    // Master list of 15 products across 4 categories (Produce, Dairy, Bakery, Butchery)
    final masterProducts = <Product>[
      // Produce (4 products)
      const Product(
        id: 1,
        sku: 'PRD-AVO-01',
        name: 'Organic Hass Avocados',
        category: ProductCategory.produce,
        unitCost: 1.20,
        unitPrice: 2.49,
        shelfLifeDays: 5,
        safetyStock: 15,
        currentStock: 28,
      ),
      const Product(
        id: 2,
        sku: 'PRD-SPN-02',
        name: 'Baby Spinach 200g',
        category: ProductCategory.produce,
        unitCost: 1.10,
        unitPrice: 2.99,
        shelfLifeDays: 6,
        safetyStock: 12,
        currentStock: 18,
      ),
      const Product(
        id: 3,
        sku: 'PRD-APL-03',
        name: 'Honeycrisp Apples 1kg',
        category: ProductCategory.produce,
        unitCost: 1.50,
        unitPrice: 3.49,
        shelfLifeDays: 14,
        safetyStock: 20,
        currentStock: 35,
      ),
      const Product(
        id: 4,
        sku: 'PRD-TOM-04',
        name: 'Roma Tomatoes 500g',
        category: ProductCategory.produce,
        unitCost: 0.90,
        unitPrice: 1.99,
        shelfLifeDays: 7,
        safetyStock: 14,
        currentStock: 24,
      ),

      // Dairy (4 products)
      const Product(
        id: 5,
        sku: 'DAY-MLK-05',
        name: 'Whole Milk 1 Gallon',
        category: ProductCategory.dairy,
        unitCost: 2.10,
        unitPrice: 3.89,
        shelfLifeDays: 10,
        safetyStock: 15,
        currentStock: 25,
      ),
      const Product(
        id: 6,
        sku: 'DAY-YOG-06',
        name: 'Greek Yogurt Plain 500g',
        category: ProductCategory.dairy,
        unitCost: 1.80,
        unitPrice: 3.49,
        shelfLifeDays: 12,
        safetyStock: 12,
        currentStock: 20,
      ),
      const Product(
        id: 7,
        sku: 'DAY-BUT-07',
        name: 'Organic Salted Butter 250g',
        category: ProductCategory.dairy,
        unitCost: 2.50,
        unitPrice: 4.99,
        shelfLifeDays: 30,
        safetyStock: 10,
        currentStock: 16,
      ),
      const Product(
        id: 8,
        sku: 'DAY-CHD-08',
        name: 'Sharp Cheddar Block 200g',
        category: ProductCategory.dairy,
        unitCost: 3.20,
        unitPrice: 5.99,
        shelfLifeDays: 45,
        safetyStock: 8,
        currentStock: 14,
      ),

      // Bakery (4 products)
      const Product(
        id: 9,
        sku: 'BAK-SRD-09',
        name: 'Artisanal Sourdough Loaf',
        category: ProductCategory.bakery,
        unitCost: 1.50,
        unitPrice: 4.49,
        shelfLifeDays: 3,
        safetyStock: 8,
        currentStock: 12,
      ),
      const Product(
        id: 10,
        sku: 'BAK-CRS-10',
        name: 'Butter Croissants 4-Pack',
        category: ProductCategory.bakery,
        unitCost: 2.20,
        unitPrice: 4.99,
        shelfLifeDays: 2,
        safetyStock: 6,
        currentStock: 10,
      ),
      const Product(
        id: 11,
        sku: 'BAK-WGB-11',
        name: 'Whole Grain Sandwich Bread',
        category: ProductCategory.bakery,
        unitCost: 1.40,
        unitPrice: 3.79,
        shelfLifeDays: 5,
        safetyStock: 10,
        currentStock: 16,
      ),
      const Product(
        id: 12,
        sku: 'BAK-BRC-12',
        name: 'Cinnamon Brioche Buns',
        category: ProductCategory.bakery,
        unitCost: 1.80,
        unitPrice: 4.29,
        shelfLifeDays: 3,
        safetyStock: 6,
        currentStock: 9,
      ),

      // Butchery (3 products)
      const Product(
        id: 13,
        sku: 'BTC-RBX-13',
        name: 'Grass-fed Ribeye Steak 350g',
        category: ProductCategory.butchery,
        unitCost: 8.50,
        unitPrice: 16.99,
        shelfLifeDays: 4,
        safetyStock: 6,
        currentStock: 11,
      ),
      const Product(
        id: 14,
        sku: 'BTC-CHK-14',
        name: 'Organic Chicken Breast 500g',
        category: ProductCategory.butchery,
        unitCost: 4.20,
        unitPrice: 8.99,
        shelfLifeDays: 4,
        safetyStock: 10,
        currentStock: 18,
      ),
      const Product(
        id: 15,
        sku: 'BTC-GBF-15',
        name: 'Lean Ground Beef 90/10 500g',
        category: ProductCategory.butchery,
        unitCost: 5.00,
        unitPrice: 9.49,
        shelfLifeDays: 3,
        safetyStock: 8,
        currentStock: 14,
      ),
    ];

    _masterCatalog
      ..clear()
      ..addAll(masterProducts);
    _nextBranchProductId = 1000;

    // Seed products for each store
    _productsByStore = {
      1: List<Product>.from(_masterCatalog),
      2: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 1.2).round())).toList(),
      3: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 0.9).round())).toList(),
    };

    final now = DateTime.now();

    // Batches with a mix of expiring within 2 days and fresh inventory
    _batchesByProduct = {
      1: [
        ProductBatch(
          id: 'B-AVO-101',
          productId: 1,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: 18,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: 'B-AVO-102',
          productId: 1,
          receivedDate: now.subtract(const Duration(days: 2)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: 10,
          discountPct: 0.0,
        ),
      ],
      // Product 2: Expiring in 1 day with surplus (remaining 10, predicted demand 4) -> Alert candidate!
      2: [
        ProductBatch(
          id: 'B-SPN-201',
          productId: 2,
          receivedDate: now.subtract(const Duration(days: 4)),
          expirationDate: now.add(const Duration(days: 1)),
          remainingQty: 10,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: 'B-SPN-202',
          productId: 2,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 5)),
          remainingQty: 8,
          discountPct: 0.0,
        ),
      ],
      3: [
        ProductBatch(
          id: 'B-APL-301',
          productId: 3,
          receivedDate: now.subtract(const Duration(days: 2)),
          expirationDate: now.add(const Duration(days: 12)),
          remainingQty: 35,
          discountPct: 0.0,
        ),
      ],
      4: [
        ProductBatch(
          id: 'B-TOM-401',
          productId: 4,
          receivedDate: now.subtract(const Duration(days: 3)),
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: 24,
          discountPct: 0.0,
        ),
      ],
      5: [
        ProductBatch(
          id: 'B-MLK-501',
          productId: 5,
          receivedDate: now.subtract(const Duration(days: 3)),
          expirationDate: now.add(const Duration(days: 7)),
          remainingQty: 25,
          discountPct: 0.0,
        ),
      ],
      6: [
        ProductBatch(
          id: 'B-YOG-601',
          productId: 6,
          receivedDate: now.subtract(const Duration(days: 4)),
          expirationDate: now.add(const Duration(days: 8)),
          remainingQty: 20,
          discountPct: 0.0,
        ),
      ],
      7: [
        ProductBatch(
          id: 'B-BUT-701',
          productId: 7,
          receivedDate: now.subtract(const Duration(days: 5)),
          expirationDate: now.add(const Duration(days: 25)),
          remainingQty: 16,
          discountPct: 0.0,
        ),
      ],
      8: [
        ProductBatch(
          id: 'B-CHD-801',
          productId: 8,
          receivedDate: now.subtract(const Duration(days: 10)),
          expirationDate: now.add(const Duration(days: 35)),
          remainingQty: 14,
          discountPct: 0.0,
        ),
      ],
      // Product 9: Expiring in 2 days with surplus (remaining 6, predicted demand 2) -> Alert candidate!
      9: [
        ProductBatch(
          id: 'B-SRD-901',
          productId: 9,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 2)),
          remainingQty: 6,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: 'B-SRD-902',
          productId: 9,
          receivedDate: now,
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: 6,
          discountPct: 0.0,
        ),
      ],
      // Product 10: Expiring in 1 day with surplus (remaining 7, predicted demand 3) -> Alert candidate!
      10: [
        ProductBatch(
          id: 'B-CRS-1001',
          productId: 10,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 1)),
          remainingQty: 7,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: 'B-CRS-1002',
          productId: 10,
          receivedDate: now,
          expirationDate: now.add(const Duration(days: 2)),
          remainingQty: 3,
          discountPct: 0.0,
        ),
      ],
      11: [
        ProductBatch(
          id: 'B-WGB-1101',
          productId: 11,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: 16,
          discountPct: 0.0,
        ),
      ],
      12: [
        ProductBatch(
          id: 'B-BRC-1201',
          productId: 12,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: 9,
          discountPct: 0.0,
        ),
      ],
      13: [
        ProductBatch(
          id: 'B-RBX-1301',
          productId: 13,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: 11,
          discountPct: 0.0,
        ),
      ],
      // Product 14: Expiring in 2 days with surplus (remaining 8, predicted demand 3) -> Alert candidate!
      14: [
        ProductBatch(
          id: 'B-CHK-1401',
          productId: 14,
          receivedDate: now.subtract(const Duration(days: 2)),
          expirationDate: now.add(const Duration(days: 2)),
          remainingQty: 8,
          discountPct: 0.0,
        ),
        ProductBatch(
          id: 'B-CHK-1402',
          productId: 14,
          receivedDate: now,
          expirationDate: now.add(const Duration(days: 4)),
          remainingQty: 10,
          discountPct: 0.0,
        ),
      ],
      15: [
        ProductBatch(
          id: 'B-GBF-1501',
          productId: 15,
          receivedDate: now.subtract(const Duration(days: 1)),
          expirationDate: now.add(const Duration(days: 3)),
          remainingQty: 14,
          discountPct: 0.0,
        ),
      ],
    };

    // Predicted demand for batch surplus calculation
    _productBatchPredictedDemand = {
      2: 4,
      9: 2,
      10: 3,
      14: 3,
    };

    // Derive initial alerts from batches where daysToExpiry <= 2 AND predictedDemand < remainingQty
    _alertsByStore = {
      1: _deriveAlertsForStore(1),
      2: _deriveAlertsForStore(2),
      3: _deriveAlertsForStore(3),
    };

    // 10 recommendations per store with believable XAI reasons and drivers
    _recommendationsByStore = {
      1: _buildRecommendationsForStore(1),
      2: _buildRecommendationsForStore(2),
      3: _buildRecommendationsForStore(3),
    };

    _dismissedRecommendationsByStore = {
      1: <int>{},
      2: <int>{},
      3: <int>{},
    };

    _approvedOrdersByStore = {
      1: <ApprovedOrder>[],
      2: <ApprovedOrder>[],
      3: <ApprovedOrder>[],
    };

    // 30 days of sales points
    _salesPointsByStore = {
      1: _generateSalesSeries(base: 3800.0),
      2: _generateSalesSeries(base: 4500.0),
      3: _generateSalesSeries(base: 3200.0),
    };

    // Category waste units
    _categoryWasteByStore = {
      1: {
        ProductCategory.produce: 42,
        ProductCategory.dairy: 28,
        ProductCategory.bakery: 35,
        ProductCategory.butchery: 16,
      },
      2: {
        ProductCategory.produce: 55,
        ProductCategory.dairy: 34,
        ProductCategory.bakery: 40,
        ProductCategory.butchery: 22,
      },
      3: {
        ProductCategory.produce: 36,
        ProductCategory.dairy: 22,
        ProductCategory.bakery: 28,
        ProductCategory.butchery: 12,
      },
    };

    _seedMessaging();
  }

  // --- Alert Derivation ---
  List<SpoilageAlert> _deriveAlertsForStore(int storeId) {
    final alerts = <SpoilageAlert>[];
    final now = DateTime.now();

    for (final entry in _batchesByProduct.entries) {
      final productId = entry.key;
      final batches = entry.value;
      final predictedDemand = _productBatchPredictedDemand[productId] ?? 999;

      for (final batch in batches) {
        final diffDays = batch.expirationDate.difference(now).inDays;
        if (diffDays <= 2 && batch.remainingQty > predictedDemand) {
          final product = _findProduct(storeId, productId);
          final discount = diffDays <= 1 ? 0.40 : 0.25;

          alerts.add(
            SpoilageAlert(
              id: 'ALT-$storeId-${batch.id}',
              batchId: batch.id,
              productId: productId,
              productName: product?.name ?? 'Product #$productId',
              daysToExpiry: diffDays < 0 ? 0 : diffDays,
              remainingQty: batch.remainingQty,
              predictedDemand: predictedDemand,
              suggestedDiscountPct: discount,
              status: AlertStatus.open,
            ),
          );
        }
      }
    }
    return alerts;
  }

  // --- Recommendation Construction (10 items per store) ---
  List<Recommendation> _buildRecommendationsForStore(int storeId) {
    return [
      Recommendation(
        productId: 1,
        productName: 'Organic Hass Avocados',
        category: ProductCategory.produce,
        currentStock: _findProduct(storeId, 1)?.currentStock ?? 28,
        safetyStock: 15,
        predictedDemand: 46,
        recommendedQty: 33,
        approvedQty: 33,
        status: RecommendationStatus.pending,
        xaiReason: 'Sunny weekend forecast expected to drive guacamole and brunch demand (+35%).',
        xaiDrivers: const [
          XaiDriver(label: 'Weekend Weather', impactPct: 22.0),
          XaiDriver(label: 'Foot Traffic Surge', impactPct: 13.0),
        ],
      ),
      Recommendation(
        productId: 2,
        productName: 'Baby Spinach 200g',
        category: ProductCategory.produce,
        currentStock: _findProduct(storeId, 2)?.currentStock ?? 18,
        safetyStock: 12,
        predictedDemand: 28,
        recommendedQty: 22,
        approvedQty: 22,
        status: RecommendationStatus.pending,
        xaiReason: 'Midweek health & salad trend with high turnover history.',
        xaiDrivers: const [
          XaiDriver(label: 'Health Trend Promotion', impactPct: 16.0),
          XaiDriver(label: 'Historical Sell-Through', impactPct: 12.0),
        ],
      ),
      Recommendation(
        productId: 3,
        productName: 'Honeycrisp Apples 1kg',
        category: ProductCategory.produce,
        currentStock: _findProduct(storeId, 3)?.currentStock ?? 35,
        safetyStock: 20,
        predictedDemand: 52,
        recommendedQty: 37,
        approvedQty: 37,
        status: RecommendationStatus.pending,
        xaiReason: 'Autumn harvest seasonal peak and school lunchbox demand surge.',
        xaiDrivers: const [
          XaiDriver(label: 'Harvest Seasonality', impactPct: 24.0),
          XaiDriver(label: 'Family Basket Size', impactPct: 10.0),
        ],
      ),
      Recommendation(
        productId: 5,
        productName: 'Whole Milk 1 Gallon',
        category: ProductCategory.dairy,
        currentStock: _findProduct(storeId, 5)?.currentStock ?? 25,
        safetyStock: 15,
        predictedDemand: 54,
        recommendedQty: 44,
        approvedQty: 44,
        status: RecommendationStatus.pending,
        xaiReason: 'Bi-weekly residential restocking cycle with minimal demand elasticity.',
        xaiDrivers: const [
          XaiDriver(label: 'Household Restock Cycle', impactPct: 20.0),
          XaiDriver(label: 'Baseline Stability', impactPct: 14.0),
        ],
      ),
      Recommendation(
        productId: 6,
        productName: 'Greek Yogurt Plain 500g',
        category: ProductCategory.dairy,
        currentStock: _findProduct(storeId, 6)?.currentStock ?? 20,
        safetyStock: 12,
        predictedDemand: 36,
        recommendedQty: 28,
        approvedQty: 28,
        status: RecommendationStatus.pending,
        xaiReason: 'Breakfast pantry demand climbing ahead of upcoming long weekend.',
        xaiDrivers: const [
          XaiDriver(label: 'Breakfast Staples Surge', impactPct: 18.0),
          XaiDriver(label: 'Long Weekend Multiplier', impactPct: 9.0),
        ],
      ),
      Recommendation(
        productId: 9,
        productName: 'Artisanal Sourdough Loaf',
        category: ProductCategory.bakery,
        currentStock: _findProduct(storeId, 9)?.currentStock ?? 12,
        safetyStock: 8,
        predictedDemand: 28,
        recommendedQty: 24,
        approvedQty: 24,
        status: RecommendationStatus.pending,
        xaiReason: 'Morning commuter foot traffic and rain forecast stimulating bakery purchases.',
        xaiDrivers: const [
          XaiDriver(label: 'Commuter Morning Peak', impactPct: 19.0),
          XaiDriver(label: 'Rainfall Comfort Multiplier', impactPct: 11.0),
        ],
      ),
      Recommendation(
        productId: 10,
        productName: 'Butter Croissants 4-Pack',
        category: ProductCategory.bakery,
        currentStock: _findProduct(storeId, 10)?.currentStock ?? 10,
        safetyStock: 6,
        predictedDemand: 22,
        recommendedQty: 18,
        approvedQty: 18,
        status: RecommendationStatus.pending,
        xaiReason: 'Saturday brunch crowd driving quick early morning stock-out risk.',
        xaiDrivers: const [
          XaiDriver(label: 'Weekend Brunch Traffic', impactPct: 26.0),
          XaiDriver(label: 'Coffee Pairing Effect', impactPct: 14.0),
        ],
      ),
      Recommendation(
        productId: 13,
        productName: 'Grass-fed Ribeye Steak 350g',
        category: ProductCategory.butchery,
        currentStock: _findProduct(storeId, 13)?.currentStock ?? 11,
        safetyStock: 6,
        predictedDemand: 25,
        recommendedQty: 20,
        approvedQty: 20,
        status: RecommendationStatus.pending,
        xaiReason: 'Sunny outdoor barbecue conditions forecasted across the metro area.',
        xaiDrivers: const [
          XaiDriver(label: 'Outdoor Grilling Weather', impactPct: 30.0),
          XaiDriver(label: 'Payday Weekend Index', impactPct: 15.0),
        ],
      ),
      Recommendation(
        productId: 14,
        productName: 'Organic Chicken Breast 500g',
        category: ProductCategory.butchery,
        currentStock: _findProduct(storeId, 14)?.currentStock ?? 18,
        safetyStock: 10,
        predictedDemand: 40,
        recommendedQty: 32,
        approvedQty: 32,
        status: RecommendationStatus.pending,
        xaiReason: 'High weekly meal-prep staple demand following fitness gym partnership promo.',
        xaiDrivers: const [
          XaiDriver(label: 'Local Event Promotion', impactPct: 20.0),
          XaiDriver(label: 'Meal-Prep Baseline', impactPct: 12.0),
        ],
      ),
      Recommendation(
        productId: 15,
        productName: 'Lean Ground Beef 90/10 500g',
        category: ProductCategory.butchery,
        currentStock: _findProduct(storeId, 15)?.currentStock ?? 14,
        safetyStock: 8,
        predictedDemand: 32,
        recommendedQty: 26,
        approvedQty: 26,
        status: RecommendationStatus.pending,
        xaiReason: 'Aisle 3 taco/pasta discount promotion stimulating cross-merchandised ground beef.',
        xaiDrivers: const [
          XaiDriver(label: 'Cross-Category Promo', impactPct: 21.0),
          XaiDriver(label: 'Taco Tuesday Baseline', impactPct: 11.0),
        ],
      ),
    ];
  }

  List<SalesPoint> _generateSalesSeries({required double base}) {
    final now = DateTime.now();
    final points = <SalesPoint>[];

    for (int i = 29; i >= 0; i--) {
      final date = now.subtract(Duration(days: i));
      final dayOfWeek = date.weekday;
      final isWeekend = dayOfWeek == DateTime.saturday || dayOfWeek == DateTime.sunday;
      final weekendMultiplier = isWeekend ? 1.35 : 1.0;
      final variation = (i % 5 - 2) * 80.0;

      final predicted = (base * weekendMultiplier) + variation;
      final actual = predicted + ((i % 3 - 1) * 65.0);

      points.add(
        SalesPoint(
          date: date,
          actual: double.parse(actual.toStringAsFixed(2)),
          predicted: double.parse(predicted.toStringAsFixed(2)),
        ),
      );
    }
    return points;
  }

  Product? _findProduct(int storeId, int productId) {
    final list = _productsByStore[storeId] ?? _productsByStore[1] ?? [];
    for (final p in list) {
      if (p.id == productId) return p;
    }
    return null;
  }

  // --- Authentication & Authorization Helpers ---

  static const Map<String, ({String targetEmail, List<String> extraPasswords})> _legacyEmailAliases = {
    'manager@zerowaste.com': (targetEmail: 'manager1@zerowaste.com', extraPasswords: []),
    'auditor@zerowaste.com': (targetEmail: 'auditor1@zerowaste.com', extraPasswords: ['auditor123']),
    'clerk@zerowaste.com': (targetEmail: 'clerk1@zerowaste.com', extraPasswords: ['clerk123']),
  };

  AppUser authenticate(String email, String password) {
    final normalized = email.trim().toLowerCase();
    final alias = _legacyEmailAliases[normalized];
    final lookupEmail = alias?.targetEmail ?? normalized;

    final account = _users.where((u) => u.email.toLowerCase() == lookupEmail).firstOrNull;
    final validLegacyPassword = alias != null && alias.extraPasswords.contains(password);
    if (account == null || (!account.matchesPassword(password) && !validLegacyPassword)) {
      final req = RequestOptions(path: '/auth/login');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 401,
          data: {'detail': 'Invalid email or password'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Invalid email or password',
      );
    }

    final user = account.toAppUser(
      token: 'jwt_mock_${account.id}_${DateTime.now().millisecondsSinceEpoch}',
    );
    _currentUser = user;
    return user;
  }

  /// Validates that [user] (or [_currentUser] if omitted) is authorized to access [storeId].
  /// Simulates the backend HTTP 403 Forbidden error if an unauthorized store is requested.
  void ensureStoreAccess(int storeId, {AppUser? user, String? path}) {
    final actor = user ?? _currentUser;
    if (actor != null && !actor.canAccessStore(storeId)) {
      throw BranchForbiddenException.forStore(storeId, path: path);
    }
    if (!_productsByStore.containsKey(storeId)) {
      throw BranchForbiddenException.forStore(storeId, path: path);
    }
  }

  // --- Public Read APIs ---

  List<Store> getStores({AppUser? user}) {
    final actor = user ?? _currentUser;
    if (actor == null || actor.role == UserRole.systemAdmin) {
      return List.unmodifiable(_stores);
    }
    final allowed = actor.effectiveAssignedStores;
    if (allowed.isEmpty) {
      return const [];
    }
    return List.unmodifiable(_stores.where((s) => allowed.contains(s.id)));
  }

  List<Product> getProducts(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/stores/$storeId/inventory');
    return List.unmodifiable(_productsByStore[storeId] ?? const []);
  }

  List<ProductBatch> getBatches(int productId, {AppUser? user}) {
    return List.unmodifiable(_batchesByProduct[productId] ?? []);
  }

  List<Recommendation> getRecommendations(int storeId, [DateTime? targetDate, AppUser? user]) {
    ensureStoreAccess(storeId, user: user, path: '/replenishment/recommendations');
    final list = _recommendationsByStore[storeId] ?? const [];
    final dismissed = _dismissedRecommendationsByStore[storeId] ?? const <int>{};
    return List.unmodifiable(list.where((r) => !dismissed.contains(r.productId)));
  }

  List<ApprovedOrder> getApprovedOrders(int storeId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/replenishment/orders');
    return List.unmodifiable(_approvedOrdersByStore[storeId] ?? const []);
  }

  List<SpoilageAlert> getAlerts(int storeId) {
    return List.unmodifiable(_alertsByStore[storeId] ?? _alertsByStore[1] ?? []);
  }

  List<SalesPoint> getSalesSeries(int storeId) {
    return List.unmodifiable(_salesPointsByStore[storeId] ?? _salesPointsByStore[1] ?? []);
  }

  List<CategoryWaste> getCategoryWaste(int storeId) {
    final wasteMap = _categoryWasteByStore[storeId] ?? _categoryWasteByStore[1] ?? {};
    return wasteMap.entries
        .map((e) => CategoryWaste(category: e.key, units: e.value))
        .toList(growable: false);
  }

  /// Dashboard metrics dynamically computed from current mock state
  WasteMetrics getMetrics(int storeId) {
    final alerts = _alertsByStore[storeId] ?? _alertsByStore[1] ?? [];
    final recommendations = _recommendationsByStore[storeId] ?? _recommendationsByStore[1] ?? [];

    // Units at risk and exposure from active open alerts
    int unitsAtRisk = 0;
    double projectedExposure = 0.0;

    for (final alert in alerts) {
      if (alert.status == AlertStatus.open) {
        unitsAtRisk += alert.remainingQty;
        final product = _findProduct(storeId, alert.productId);
        final cost = product?.unitCost ?? 2.0;
        projectedExposure += (alert.remainingQty * cost);
      }
    }

    // Pending orders count from active (non-dismissed) recommendations
    final dismissed = _dismissedRecommendationsByStore[storeId] ?? const <int>{};
    final pendingOrders = recommendations
        .where((r) => r.status == RecommendationStatus.pending && !dismissed.contains(r.productId))
        .length;

    // Computed sustainability metrics
    final acceptedUnits = alerts
        .where((a) => a.status == AlertStatus.accepted)
        .fold<int>(0, (sum, a) => sum + a.remainingQty);
    const kgPerUnitAssumption = 0.35; // assumption, not measured
    final kgSaved = acceptedUnits * kgPerUnitAssumption;
    final co2Saved = kgSaved * 2.5; // assumption

    return WasteMetrics(
      unitsAtRisk: unitsAtRisk,
      projectedExposure: double.parse(projectedExposure.toStringAsFixed(2)),
      pendingOrders: pendingOrders,
      kgSaved: double.parse(kgSaved.toStringAsFixed(1)),
      co2Saved: double.parse(co2Saved.toStringAsFixed(1)),
    );
  }

  // --- Public Mutation APIs (mutates state in memory) ---

  void submitAudit(int storeId, List<AuditEntry> entries, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/inventory/audit');
    final currentProducts = _productsByStore[storeId] ?? [];
    final updatedList = <Product>[];

    for (final product in currentProducts) {
      final entry = entries.where((e) => e.productId == product.id).firstOrNull;
      if (entry != null) {
        updatedList.add(product.copyWith(currentStock: entry.onHandQty));
        // Add spoiled units to category waste
        if (entry.spoiledQty > 0) {
          final wasteMap = _categoryWasteByStore[storeId];
          if (wasteMap != null) {
            wasteMap[product.category] = (wasteMap[product.category] ?? 0) + entry.spoiledQty;
          }
        }
      } else {
        updatedList.add(product);
      }
    }
    _productsByStore[storeId] = updatedList;
  }

  bool approveRecommendations(ApprovalRequest request, {AppUser? user}) {
    ensureStoreAccess(request.storeId, user: user, path: '/replenishment/approve');
    final currentList = _recommendationsByStore[request.storeId] ?? [];
    final updatedList = <Recommendation>[];
    final historyList = _approvedOrdersByStore.putIfAbsent(request.storeId, () => <ApprovedOrder>[]);
    final now = DateTime.now();
    final delivery = now.add(const Duration(days: 1));

    for (final rec in currentList) {
      final item = request.items.where((i) => i.productId == rec.productId).firstOrNull;
      if (item != null) {
        final isOverridden = item.overrideReason != null && item.overrideReason!.isNotEmpty;
        updatedList.add(
          rec.copyWith(
            approvedQty: item.finalQty,
            status: isOverridden ? RecommendationStatus.overridden : RecommendationStatus.approved,
          ),
        );
        historyList.insert(
          0,
          ApprovedOrder(
            orderId: _nextOrderId++,
            productId: rec.productId,
            productName: rec.productName,
            category: rec.category,
            quantity: item.finalQty,
            orderDate: now,
            deliveryDate: delivery,
            status: 'APPROVED',
            reason: isOverridden ? item.overrideReason! : 'Approved AI recommendation',
            isManual: false,
          ),
        );
      } else {
        updatedList.add(rec);
      }
    }
    _recommendationsByStore[request.storeId] = updatedList;
    return true;
  }

  void dismissRecommendation(int storeId, int productId, {AppUser? user}) {
    ensureStoreAccess(storeId, user: user, path: '/replenishment/dismiss');
    _dismissedRecommendationsByStore.putIfAbsent(storeId, () => <int>{}).add(productId);
  }

  ApprovedOrder submitCustomOrder(CustomOrderRequest request, {AppUser? user}) {
    ensureStoreAccess(request.storeId, user: user, path: '/replenishment/custom-order');
    if (request.quantity <= 0) {
      final req = RequestOptions(path: '/replenishment/custom-order');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: {'detail': 'Order quantity must be greater than 0.'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Order quantity must be greater than 0.',
      );
    }

    final product = _findProduct(request.storeId, request.productId);
    if (product == null) {
      final req = RequestOptions(path: '/replenishment/custom-order');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 404,
          data: {'detail': 'Product #${request.productId} not found in branch #${request.storeId}.'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Product not found.',
      );
    }

    final now = DateTime.now();
    final note = (request.notes ?? '').trim();
    final order = ApprovedOrder(
      orderId: _nextOrderId++,
      productId: product.id,
      productName: product.name,
      category: product.category,
      quantity: request.quantity,
      orderDate: now,
      deliveryDate: now.add(const Duration(days: 1)),
      status: 'APPROVED',
      reason: note.isNotEmpty ? 'Manual On-Demand Order: $note' : 'Manual On-Demand Order',
      isManual: true,
    );
    _approvedOrdersByStore.putIfAbsent(request.storeId, () => <ApprovedOrder>[]).insert(0, order);
    return order;
  }

  void resetRecommendations() {
    for (final storeId in _recommendationsByStore.keys) {
      _recommendationsByStore[storeId] = _recommendationsByStore[storeId]!
          .map((r) => r.copyWith(status: RecommendationStatus.pending))
          .toList();
    }
    for (final set in _dismissedRecommendationsByStore.values) {
      set.clear();
    }
    for (final list in _approvedOrdersByStore.values) {
      list.clear();
    }
  }

  void acceptMarkdown(String alertId) {
    for (final storeId in _alertsByStore.keys) {
      final list = _alertsByStore[storeId] ?? [];
      final index = list.indexWhere((a) => a.id == alertId);
      if (index != -1) {
        final alert = list[index];
        list[index] = alert.copyWith(
          status: AlertStatus.accepted,
          appliedDiscountPct: alert.suggestedDiscountPct,
        );

        // Apply discount to the matching product batch
        final batches = _batchesByProduct[alert.productId] ?? [];
        for (int b = 0; b < batches.length; b++) {
          if (batches[b].expirationDate.difference(DateTime.now()).inDays <= 2) {
            batches[b] = batches[b].copyWith(discountPct: alert.suggestedDiscountPct);
          }
        }
        break;
      }
    }
  }

  void dismissAlert(String alertId) {
    for (final storeId in _alertsByStore.keys) {
      final list = _alertsByStore[storeId] ?? [];
      list.removeWhere((a) => a.id == alertId || a.batchId == alertId);
    }
  }

  // --- Runtime Mock Demo Helpers (Admin Branches, Broadcasts, Incoming Batches) ---

  void addIncomingBatch({
    required int storeId,
    required int productId,
    required String batchId,
    required int quantity,
    required DateTime expirationDate,
    AppUser? user,
  }) {
    ensureStoreAccess(storeId, user: user, path: '/batches/incoming');
    final cleanBatchId = batchId.trim();
    final duplicateExists = _batchesByProduct.values.any(
      (list) => list.any((b) => b.id.toLowerCase() == cleanBatchId.toLowerCase()),
    );
    if (duplicateExists) {
      final req = RequestOptions(path: '/batches/incoming');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 409,
          data: {'detail': 'Batch ID already exists'},
        ),
        type: DioExceptionType.badResponse,
        message: 'Batch ID already exists',
      );
    }

    final existingBatches = _batchesByProduct.putIfAbsent(productId, () => []);
    existingBatches.add(
      ProductBatch(
        id: cleanBatchId,
        productId: productId,
        receivedDate: DateTime.now(),
        expirationDate: expirationDate,
        remainingQty: quantity,
        discountPct: 0.0,
      ),
    );

    final storeProducts = _productsByStore[storeId];
    if (storeProducts != null) {
      _productsByStore[storeId] = storeProducts
          .map((p) => p.id == productId ? p.copyWith(currentStock: p.currentStock + quantity) : p)
          .toList();
    }
  }

  // --- Group 4: Admin Branch Control Hub, Auto-Seeding, Staff & Master Catalog ---

  void resetAdminState() {
    _seedCoreStoresAndUsers();
    final initialMaster = _masterCatalog.take(15).toList(growable: false);
    _masterCatalog
      ..clear()
      ..addAll(initialMaster);
    _nextBranchProductId = 1000;
    _productsByStore
      ..clear()
      ..addAll({
        1: List<Product>.from(_masterCatalog),
        2: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 1.2).round())).toList(),
        3: _masterCatalog.map((p) => p.copyWith(currentStock: (p.currentStock * 0.9).round())).toList(),
      });
    _recommendationsByStore.removeWhere((k, _) => k > 3);
    _alertsByStore.removeWhere((k, _) => k > 3);
    _salesPointsByStore.removeWhere((k, _) => k > 3);
    _categoryWasteByStore.removeWhere((k, _) => k > 3);
    resetMessaging();
  }

  List<AdminBranchSummary> getAdminBranches() {
    return _stores.map((store) {
      final products = _productsByStore[store.id] ?? const [];
      final activeStock = products.fold<int>(0, (sum, p) => sum + p.currentStock);
      final staffCount = _users.where((u) => u.storeId == store.id).length;
      final manager = _users
          .where((u) => u.role == UserRole.storeManager && u.storeId == store.id)
          .firstOrNull;
      return AdminBranchSummary(
        id: store.id,
        name: store.name,
        location: store.location,
        manager: manager == null
            ? null
            : AdminBranchManager(
                id: manager.id,
                username: manager.email.split('@').first,
                fullName: manager.name,
                email: manager.email,
              ),
        staffCount: staffCount,
        productCount: products.length,
        activeStock: activeStock,
      );
    }).toList(growable: false);
  }

  AdminGlobalAnalytics getAdminGlobalAnalytics() {
    int totalProducts = 0;
    int totalStock = 0;
    for (final store in _stores) {
      final prods = _productsByStore[store.id] ?? const [];
      totalProducts += prods.length;
      totalStock += prods.fold<int>(0, (sum, p) => sum + p.currentStock);
    }
    return AdminGlobalAnalytics(
      totalStores: _stores.length,
      totalProducts: totalProducts,
      totalActiveStock: totalStock,
      totalDivertedKg: double.parse((totalStock * 0.45).toStringAsFixed(1)),
    );
  }

  AdminBranchSummary createAdminBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
  }) {
    final branchName = name.trim();
    final branchLocation = location.trim();
    final nextId = (_stores.map((s) => s.id).fold<int>(0, (a, b) => a > b ? a : b)) + 1;
    _stores.add(Store(id: nextId, name: branchName, location: branchLocation));

    // Auto-seed Manager, Auditor, and Clerk with unique branch emails
    const defaultPassword = 'password123';
    final specs = [
      (prefix: 'manager', role: UserRole.storeManager),
      (prefix: 'auditor', role: UserRole.inventoryAuditor),
      (prefix: 'clerk', role: UserRole.inventoryClerk),
    ];

    final generated = <GeneratedStaffCredential>[];
    for (final spec in specs) {
      var username = '${spec.prefix}_$nextId';
      var email = '$username@zerowaste.com';
      var suffix = 1;
      while (_users.any((u) => u.email.toLowerCase() == email.toLowerCase())) {
        username = '${spec.prefix}_${nextId}_$suffix';
        email = '$username@zerowaste.com';
        suffix++;
      }
      final roleTitle =
          '${spec.prefix[0].toUpperCase()}${spec.prefix.substring(1)}';
      final fullName = '$branchName $roleTitle';
      final newUser = MockUserAccount(
        id: 'USR-${_nextMockUserSeq++}',
        email: email,
        password: defaultPassword,
        name: fullName,
        role: spec.role,
        storeId: nextId,
        assignedStores: [nextId],
      );
      _users.add(newUser);
      if (spec.role == UserRole.storeManager) {
        _chatThreads
            .where((t) => t.groupKey == _managersGroupKey)
            .firstOrNull
            ?.participantIds
            .add(newUser.id);
      }
      generated.add(
        GeneratedStaffCredential(
          role: spec.prefix,
          username: username,
          email: email,
          defaultPassword: defaultPassword,
          fullName: fullName,
        ),
      );
    }

    // Update Admin's global store list cleanly
    final adminIdx = _users.indexWhere((u) => u.role == UserRole.systemAdmin);
    if (adminIdx >= 0) {
      final admin = _users[adminIdx];
      _users[adminIdx] = MockUserAccount(
        id: admin.id,
        email: admin.email,
        password: admin.password,
        acceptedPasswords: admin.acceptedPasswords,
        name: admin.name,
        role: admin.role,
        storeId: admin.storeId,
        assignedStores: _stores.map((s) => s.id).toList(growable: false),
      );
    }

    _productsByStore[nextId] = seedDefaultCatalog
        ? _masterCatalog.map((p) => p.copyWith()).toList()
        : <Product>[];
    _recommendationsByStore[nextId] = seedDefaultCatalog
        ? _buildRecommendationsForStore(nextId)
        : <Recommendation>[];
    _alertsByStore[nextId] = const [];
    _salesPointsByStore[nextId] = _generateSalesSeries(base: 1400.0);
    _categoryWasteByStore[nextId] = {
      ProductCategory.produce: 0,
      ProductCategory.dairy: 0,
      ProductCategory.bakery: 0,
      ProductCategory.butchery: 0,
    };

    final products = _productsByStore[nextId] ?? const [];
    final activeStock = products.fold<int>(0, (sum, p) => sum + p.currentStock);
    final mgr = _users
        .where((u) => u.role == UserRole.storeManager && u.storeId == nextId)
        .firstOrNull;

    return AdminBranchSummary(
      id: nextId,
      name: branchName,
      location: branchLocation,
      manager: mgr == null
          ? null
          : AdminBranchManager(
              id: mgr.id,
              username: mgr.email.split('@').first,
              fullName: mgr.name,
              email: mgr.email,
            ),
      staffCount: 3,
      productCount: products.length,
      activeStock: activeStock,
      generatedAccounts: generated,
    );
  }

  List<StaffMember> getBranchStaff(int storeId) {
    final storeName =
        _stores.where((s) => s.id == storeId).firstOrNull?.name;
    return _users
        .where((u) => u.storeId == storeId)
        .map(
          (u) => StaffMember(
            id: u.id,
            username: u.email.split('@').first,
            email: u.email,
            fullName: u.name,
            role: _roleToCanonical(u.role),
            storeId: u.storeId,
            storeName: storeName,
          ),
        )
        .toList(growable: false);
  }

  UserRole _parseRoleString(String role) {
    switch (role.trim().toLowerCase()) {
      case 'manager':
      case 'storemanager':
        return UserRole.storeManager;
      case 'auditor':
      case 'inventoryauditor':
        return UserRole.inventoryAuditor;
      case 'clerk':
      case 'inventoryclerk':
      default:
        return UserRole.inventoryClerk;
    }
  }

  StaffMember updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
  }) {
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx < 0) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail: 'User $userId not found.',
      );
    }
    final existing = _users[idx];
    if (existing.role == UserRole.systemAdmin) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail: 'Enterprise Admin account cannot be reassigned.',
      );
    }

    final nextRole = role != null ? _parseRoleString(role) : existing.role;
    final nextStoreId = storeId ?? existing.storeId;
    if (nextStoreId != null && !_stores.any((s) => s.id == nextStoreId)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/users/$userId'),
        detail: 'Target branch #$nextStoreId not found.',
      );
    }

    final updated = MockUserAccount(
      id: existing.id,
      email: existing.email,
      password: existing.password,
      acceptedPasswords: existing.acceptedPasswords,
      name: existing.name,
      role: nextRole,
      storeId: nextStoreId,
      assignedStores: nextStoreId != null ? [nextStoreId] : const [],
    );
    _users[idx] = updated;

    final group = _chatThreads
        .where((t) => t.groupKey == _managersGroupKey)
        .firstOrNull;
    if (group != null) {
      if (nextRole == UserRole.storeManager) {
        group.participantIds.add(updated.id);
      } else {
        group.participantIds.remove(updated.id);
      }
    }

    final storeName = nextStoreId != null
        ? _stores.where((s) => s.id == nextStoreId).firstOrNull?.name
        : null;
    return StaffMember(
      id: updated.id,
      username: updated.email.split('@').first,
      email: updated.email,
      fullName: updated.name,
      role: _roleToCanonical(updated.role),
      storeId: updated.storeId,
      storeName: storeName,
    );
  }

  List<MasterProductItem> getMasterCatalog() {
    return _masterCatalog
        .map(
          (p) => MasterProductItem(
            id: p.id,
            sku: p.sku,
            name: p.name,
            category: p.category,
            unitCost: p.unitCost,
            unitPrice: p.unitPrice,
            shelfLifeDays: p.shelfLifeDays,
            safetyStock: p.safetyStock,
          ),
        )
        .toList(growable: false);
  }

  MasterProductItem createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) {
    final cleanSku = sku.trim().toUpperCase();
    final cleanName = name.trim();
    if (_masterCatalog.any((p) => p.sku.toUpperCase() == cleanSku)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/admin/master-catalog'),
        detail: 'SKU $cleanSku already exists in the Global Master Catalog.',
      );
    }

    final nextId =
        (_masterCatalog.map((p) => p.id).fold<int>(0, (a, b) => a > b ? a : b)) +
            1;
    final created = Product(
      id: nextId,
      sku: cleanSku,
      name: cleanName,
      category: category,
      unitCost: unitCost,
      unitPrice: unitPrice,
      shelfLifeDays: shelfLifeDays,
      safetyStock: safetyStock,
      currentStock: 0,
    );
    _masterCatalog.add(created);

    return MasterProductItem(
      id: created.id,
      sku: created.sku,
      name: created.name,
      category: created.category,
      unitCost: created.unitCost,
      unitPrice: created.unitPrice,
      shelfLifeDays: created.shelfLifeDays,
      safetyStock: created.safetyStock,
    );
  }

  BranchCatalogOverview getBranchCatalog(int storeId) {
    final store = _stores.where((s) => s.id == storeId).firstOrNull;
    if (store == null) {
      throw BranchForbiddenException.forStore(
        storeId,
        path: '/admin/branches/$storeId/catalog',
      );
    }

    final branchProducts = _productsByStore[storeId] ?? const [];
    final assignedSkus = branchProducts.map((p) => p.sku.toUpperCase()).toSet();

    final assigned = branchProducts
        .map(
          (p) => BranchCatalogItem(
            productId: p.id,
            sku: p.sku,
            name: p.name,
            category: p.category,
            unitCost: p.unitCost,
            unitPrice: p.unitPrice,
            shelfLifeDays: p.shelfLifeDays,
            safetyStock: p.safetyStock,
            currentStock: p.currentStock,
          ),
        )
        .toList(growable: false);

    final available = _masterCatalog
        .where((mp) => !assignedSkus.contains(mp.sku.toUpperCase()))
        .map(
          (mp) => MasterProductItem(
            id: mp.id,
            sku: mp.sku,
            name: mp.name,
            category: mp.category,
            unitCost: mp.unitCost,
            unitPrice: mp.unitPrice,
            shelfLifeDays: mp.shelfLifeDays,
            safetyStock: mp.safetyStock,
          ),
        )
        .toList(growable: false);

    return BranchCatalogOverview(
      storeId: store.id,
      storeName: store.name,
      assignedItems: assigned,
      availableMasterItems: available,
    );
  }

  BranchCatalogItem addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) {
    final master =
        _masterCatalog.where((m) => m.id == masterProductId).firstOrNull;
    if (master == null) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/branches/$storeId/catalog'),
        detail: 'Master product #$masterProductId not found.',
      );
    }

    final branchList = _productsByStore.putIfAbsent(storeId, () => []);
    if (branchList.any((p) => p.sku.toUpperCase() == master.sku.toUpperCase())) {
      throw BranchForbiddenException(
        requestOptions:
            RequestOptions(path: '/admin/branches/$storeId/catalog'),
        detail: 'SKU ${master.sku} is already assigned to branch #$storeId.',
      );
    }

    final idInUse = branchList.any((p) => p.id == master.id);
    final newProduct = master.copyWith(
      id: idInUse ? _nextBranchProductId++ : master.id,
      currentStock: 0,
    );
    branchList.add(newProduct);

    return BranchCatalogItem(
      productId: newProduct.id,
      sku: newProduct.sku,
      name: newProduct.name,
      category: newProduct.category,
      unitCost: newProduct.unitCost,
      unitPrice: newProduct.unitPrice,
      shelfLifeDays: newProduct.shelfLifeDays,
      safetyStock: newProduct.safetyStock,
      currentStock: newProduct.currentStock,
    );
  }

  void removeProductFromBranch(int storeId, int productId) {
    final branchList = _productsByStore[storeId];
    if (branchList == null) return;
    branchList.removeWhere((p) => p.id == productId);
    final recs = _recommendationsByStore[storeId];
    if (recs != null) {
      _recommendationsByStore[storeId] =
          recs.where((r) => r.productId != productId).toList();
    }
  }

  // --- Group 3: Two-Way Internal Messaging & Managers Group ---

  static const String _managersGroupKey = 'managers_group';

  void resetMessaging() {
    _chatThreads.clear();
    _chatMessagesByThread.clear();
    _nextThreadId = 1;
    _nextMessageId = 1;
    _seedMessaging();
  }

  String _roleToCanonical(UserRole role) {
    switch (role) {
      case UserRole.systemAdmin:
        return 'admin';
      case UserRole.storeManager:
        return 'manager';
      case UserRole.inventoryAuditor:
        return 'auditor';
      case UserRole.inventoryClerk:
        return 'clerk';
    }
  }

  MockUserAccount _resolveChatActor({AppUser? user}) {
    final sessionUser = user ?? _currentUser;
    if (sessionUser == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/threads'),
        detail: 'Authentication required to access messages.',
      );
    }

    if (sessionUser.role != UserRole.systemAdmin &&
        sessionUser.effectiveAssignedStores.isEmpty) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/threads'),
        detail: 'User has no branch assignment.',
      );
    }

    final byId = _users.where((u) => u.id == sessionUser.id).firstOrNull;
    if (byId != null) return byId;

    if (sessionUser.role == UserRole.systemAdmin) {
      return _users.firstWhere((u) => u.role == UserRole.systemAdmin);
    }

    final primaryStore = sessionUser.effectiveAssignedStores.first;
    final byRoleAndStore = _users
        .where((u) => u.role == sessionUser.role && u.storeId == primaryStore)
        .firstOrNull;
    if (byRoleAndStore != null) return byRoleAndStore;

    return MockUserAccount(
      id: sessionUser.id,
      email: '${sessionUser.id.toLowerCase()}@zerowaste.com',
      password: '',
      name: sessionUser.name,
      role: sessionUser.role,
      storeId: primaryStore,
      assignedStores: sessionUser.effectiveAssignedStores,
    );
  }

  ({bool allowed, int? storeId, String errorDetail}) _canPairChat(
    MockUserAccount actor,
    MockUserAccount target,
  ) {
    if (actor.id == target.id) {
      return (
        allowed: false,
        storeId: null,
        errorDetail: 'Cannot start a conversation with yourself.',
      );
    }

    final pairRoles = {actor.role, target.role};
    if (pairRoles.contains(UserRole.systemAdmin) &&
        pairRoles.contains(UserRole.storeManager)) {
      final mgr = actor.role == UserRole.storeManager ? actor : target;
      if (mgr.storeId == null) {
        return (
          allowed: false,
          storeId: null,
          errorDetail: 'Store Manager does not have an assigned branch.',
        );
      }
      return (allowed: true, storeId: mgr.storeId, errorDetail: '');
    }

    if (pairRoles.contains(UserRole.storeManager) &&
        (pairRoles.contains(UserRole.inventoryClerk) ||
            pairRoles.contains(UserRole.inventoryAuditor))) {
      if (actor.storeId == null || target.storeId == null) {
        return (
          allowed: false,
          storeId: null,
          errorDetail: 'User has no branch assignment.',
        );
      }
      if (actor.storeId != target.storeId) {
        return (
          allowed: false,
          storeId: null,
          errorDetail:
              'Access denied: cross-branch direct messaging between branch #${actor.storeId} and branch #${target.storeId} is forbidden.',
        );
      }
      return (allowed: true, storeId: actor.storeId, errorDetail: '');
    }

    return (
      allowed: false,
      storeId: null,
      errorDetail:
          'Access denied: clerks and auditors may only message their branch Store Manager.',
    );
  }

  _MockChatThread _createOrFindDirectThreadInternal(
    MockUserAccount a,
    MockUserAccount b,
    int? storeId,
  ) {
    for (final t in _chatThreads) {
      if (t.type == ChatThreadType.direct &&
          t.participantIds.contains(a.id) &&
          t.participantIds.contains(b.id)) {
        return t;
      }
    }
    final created = _MockChatThread(
      id: _nextThreadId++,
      type: ChatThreadType.direct,
      groupKey: null,
      title: '${a.name} & ${b.name}',
      storeId: storeId,
      participantIds: {a.id, b.id},
      updatedAt: DateTime.now(),
    );
    _chatThreads.add(created);
    _chatMessagesByThread[created.id] = [];
    return created;
  }

  void _appendSeedMessage(
    _MockChatThread thread, {
    required MockUserAccount sender,
    required String body,
    required DateTime at,
    bool isCircular = false,
  }) {
    final msg = ChatMessage(
      id: _nextMessageId++,
      threadId: thread.id,
      senderId: sender.id,
      senderName: sender.name,
      senderRole: _roleToCanonical(sender.role),
      body: body,
      isCircular: isCircular,
      createdAt: at,
      isMine: false,
    );
    _chatMessagesByThread.putIfAbsent(thread.id, () => []).add(msg);
    thread.updatedAt = at;
  }

  void _seedMessaging() {
    final admin = _users.firstWhere((u) => u.role == UserRole.systemAdmin);
    final managerAndAdminIds = _users
        .where((u) => u.role == UserRole.systemAdmin || u.role == UserRole.storeManager)
        .map((u) => u.id)
        .toSet();

    final now = DateTime.now();
    final managersGroup = _MockChatThread(
      id: _nextThreadId++,
      type: ChatThreadType.group,
      groupKey: _managersGroupKey,
      title: 'Managers Group',
      storeId: null,
      participantIds: managerAndAdminIds,
      updatedAt: now.subtract(const Duration(hours: 1)),
    );
    _chatThreads.add(managersGroup);
    _chatMessagesByThread[managersGroup.id] = [];

    final mgr1 = _users.firstWhere((u) => u.email == 'manager1@zerowaste.com');
    _appendSeedMessage(
      managersGroup,
      sender: admin,
      body:
          'Circular: Expect +20% produce & dairy traffic this weekend. Review markdown candidates twice daily.',
      at: now.subtract(const Duration(hours: 5)),
      isCircular: true,
    );
    _appendSeedMessage(
      managersGroup,
      sender: admin,
      body:
          'Circular: Cold-chain expiry audits must be submitted before 6 PM across Branches #1, #2, and #3.',
      at: now.subtract(const Duration(hours: 2)),
      isCircular: true,
    );
    _appendSeedMessage(
      managersGroup,
      sender: mgr1,
      body:
          'Metro Downtown acknowledged — morning dairy & produce markdown alerts are already reviewed.',
      at: now.subtract(const Duration(hours: 1)),
    );

    // Admin <-> Store #1 Manager private escalation thread
    final dmAdminMgr1 = _createOrFindDirectThreadInternal(admin, mgr1, mgr1.storeId);
    _appendSeedMessage(
      dmAdminMgr1,
      sender: admin,
      body: 'Metro Downtown check-in: any high-spoilage SKUs needing extra weekend markdowns?',
      at: now.subtract(const Duration(minutes: 45)),
    );

    // Store #1, #2, #3 operational Manager <-> Clerk & Auditor starter threads
    for (final storeId in [1, 2, 3]) {
      final mgr = _users.where((u) => u.role == UserRole.storeManager && u.storeId == storeId).firstOrNull;
      final clk = _users.where((u) => u.role == UserRole.inventoryClerk && u.storeId == storeId).firstOrNull;
      final aud = _users.where((u) => u.role == UserRole.inventoryAuditor && u.storeId == storeId).firstOrNull;
      if (mgr != null && clk != null) {
        final t = _createOrFindDirectThreadInternal(mgr, clk, storeId);
        _appendSeedMessage(
          t,
          sender: mgr,
          body: 'Please verify incoming dairy batch expiry dates on Dock A and log them in Catalog.',
          at: now.subtract(const Duration(minutes: 30)),
        );
      }
      if (mgr != null && aud != null) {
        final t = _createOrFindDirectThreadInternal(mgr, aud, storeId);
        _appendSeedMessage(
          t,
          sender: mgr,
          body: 'Let me know once today\'s produce & bakery closing audit counts are posted.',
          at: now.subtract(const Duration(minutes: 18)),
        );
      }
    }
  }

  ChatThread _toPublicThread(_MockChatThread raw, MockUserAccount actor) {
    final msgs = _chatMessagesByThread[raw.id] ?? const <ChatMessage>[];
    final lastMsg = msgs.isEmpty ? null : msgs.last;
    final lastReadAt = raw.lastReadAtByUser[actor.id];
    final unread = msgs.where((m) {
      if (m.senderId == actor.id) return false;
      if (lastReadAt == null) return true;
      return m.createdAt.isAfter(lastReadAt);
    }).length;

    final storeName = raw.storeId != null
        ? _stores.where((s) => s.id == raw.storeId).firstOrNull?.name
        : null;

    final participants = raw.participantIds
        .map((pid) => _users.where((u) => u.id == pid).firstOrNull)
        .whereType<MockUserAccount>()
        .map(
          (u) => ChatParticipantSummary(
            userId: u.id,
            name: u.name,
            role: _roleToCanonical(u.role),
            storeId: u.storeId,
          ),
        )
        .toList(growable: false);

    String title = raw.title;
    String subtitle = 'Enterprise Admin & All Branch Managers';
    if (raw.type == ChatThreadType.direct) {
      final peer = participants.where((p) => p.userId != actor.id).firstOrNull;
      if (peer != null) {
        title = peer.name;
        final roleText =
            peer.role.isEmpty ? '' : '${peer.role[0].toUpperCase()}${peer.role.substring(1)}';
        subtitle = storeName != null ? '$roleText • $storeName' : roleText;
      }
    }

    return ChatThread(
      id: raw.id,
      type: raw.type,
      groupKey: raw.groupKey,
      title: title,
      subtitle: subtitle,
      storeId: raw.storeId,
      storeName: storeName,
      unreadCount: unread,
      lastMessage: lastMsg?.body,
      lastMessageSender: lastMsg?.senderName,
      lastMessageAt: lastMsg?.createdAt ?? raw.updatedAt,
      lastMessageIsCircular: lastMsg?.isCircular ?? false,
      participants: participants,
    );
  }

  _MockChatThread _requireAuthorizedThread(
    int threadId,
    MockUserAccount actor, {
    required String path,
  }) {
    final raw = _chatThreads.where((t) => t.id == threadId).firstOrNull;
    if (raw == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: path),
        detail: 'Conversation thread #$threadId not found.',
      );
    }

    if (raw.type == ChatThreadType.group || raw.groupKey == _managersGroupKey) {
      if (actor.role != UserRole.systemAdmin && actor.role != UserRole.storeManager) {
        throw BranchForbiddenException(
          requestOptions: RequestOptions(path: path),
          detail:
              'Access denied: only Store Managers and Enterprise Admin can access Managers Group.',
        );
      }
      raw.participantIds.add(actor.id);
      return raw;
    }

    if (!raw.participantIds.contains(actor.id)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: path),
        detail: 'Access denied: you are not a participant of this conversation.',
      );
    }

    if (actor.role != UserRole.systemAdmin && raw.storeId != null) {
      ensureStoreAccess(raw.storeId!, user: _currentUser, path: path);
    }
    return raw;
  }

  List<ChatThread> getChatThreads({int? storeId, AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    if (storeId != null && actor.role != UserRole.systemAdmin) {
      ensureStoreAccess(storeId, user: user ?? _currentUser, path: '/messages/threads');
    }

    final visible = <_MockChatThread>[];
    for (final t in _chatThreads) {
      if (t.type == ChatThreadType.group || t.groupKey == _managersGroupKey) {
        if (actor.role != UserRole.systemAdmin && actor.role != UserRole.storeManager) {
          continue;
        }
        t.participantIds.add(actor.id);
        visible.add(t);
        continue;
      }

      if (!t.participantIds.contains(actor.id)) continue;
      if (storeId != null && t.storeId != storeId) continue;
      visible.add(t);
    }

    final list = visible.map((t) => _toPublicThread(t, actor)).toList();
    list.sort((a, b) {
      if (a.isManagersGroup != b.isManagersGroup) {
        return a.isManagersGroup ? -1 : 1;
      }
      final at = a.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return list;
  }

  List<ChatContact> getChatContacts({int? storeId, AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    if (storeId != null && actor.role != UserRole.systemAdmin) {
      ensureStoreAccess(storeId, user: user ?? _currentUser, path: '/messages/contacts');
    }

    final contacts = <ChatContact>[];
    for (final candidate in _users) {
      final check = _canPairChat(actor, candidate);
      if (!check.allowed) continue;
      if (storeId != null && check.storeId != storeId) continue;
      final storeName = candidate.storeId != null
          ? _stores.where((s) => s.id == candidate.storeId).firstOrNull?.name
          : 'Enterprise HQ';
      contacts.add(
        ChatContact(
          userId: candidate.id,
          name: candidate.name,
          role: _roleToCanonical(candidate.role),
          storeId: candidate.storeId,
          storeName: storeName,
          email: candidate.email,
        ),
      );
    }
    return contacts;
  }

  ChatThread getOrCreateDirectThread(String recipientUserId, {AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    final target = _users
        .where((u) => u.id == recipientUserId || u.email == recipientUserId)
        .firstOrNull;
    if (target == null) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/threads'),
        detail: 'Recipient user $recipientUserId not found.',
      );
    }

    final check = _canPairChat(actor, target);
    if (!check.allowed) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/threads'),
        detail: check.errorDetail,
      );
    }
    if (actor.role != UserRole.systemAdmin && check.storeId != null) {
      ensureStoreAccess(check.storeId!, user: user ?? _currentUser, path: '/messages/threads');
    }

    final thread = _createOrFindDirectThreadInternal(actor, target, check.storeId);
    return _toPublicThread(thread, actor);
  }

  List<ChatMessage> getThreadMessages(int threadId, {AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    final thread = _requireAuthorizedThread(
      threadId,
      actor,
      path: '/messages/$threadId',
    );
    final rawMsgs = _chatMessagesByThread[thread.id] ?? const <ChatMessage>[];
    if (rawMsgs.isNotEmpty) {
      final latest = rawMsgs.last.createdAt;
      final now = DateTime.now();
      thread.lastReadAtByUser[actor.id] = now.isAfter(latest) ? now : latest;
    } else {
      thread.lastReadAtByUser[actor.id] = DateTime.now();
    }
    return rawMsgs
        .map((m) => m.copyWith(isMine: m.senderId == actor.id))
        .toList(growable: false);
  }

  ChatMessage sendChatMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
    AppUser? user,
  }) {
    final clean = body.trim();
    if (clean.isEmpty) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/$threadId/send'),
        detail: 'Message body cannot be empty.',
      );
    }

    final actor = _resolveChatActor(user: user);
    final thread = _requireAuthorizedThread(
      threadId,
      actor,
      path: '/messages/$threadId/send',
    );

    if (isCircular &&
        (actor.role != UserRole.systemAdmin || thread.groupKey != _managersGroupKey)) {
      throw BranchForbiddenException(
        requestOptions: RequestOptions(path: '/messages/$threadId/send'),
        detail: 'Only Enterprise Admin can post circulars in the Managers Group.',
      );
    }

    final now = DateTime.now();
    final msg = ChatMessage(
      id: _nextMessageId++,
      threadId: thread.id,
      senderId: actor.id,
      senderName: actor.name,
      senderRole: _roleToCanonical(actor.role),
      body: clean,
      isCircular: isCircular,
      createdAt: now,
      isMine: true,
    );
    _chatMessagesByThread.putIfAbsent(thread.id, () => []).add(msg);
    thread.updatedAt = now;
    thread.lastReadAtByUser[actor.id] = now;
    return msg;
  }

  void markThreadRead(int threadId, {AppUser? user}) {
    final actor = _resolveChatActor(user: user);
    final thread = _requireAuthorizedThread(
      threadId,
      actor,
      path: '/messages/$threadId/read',
    );
    final rawMsgs = _chatMessagesByThread[thread.id] ?? const <ChatMessage>[];
    final now = DateTime.now();
    thread.lastReadAtByUser[actor.id] = rawMsgs.isNotEmpty && rawMsgs.last.createdAt.isAfter(now)
        ? rawMsgs.last.createdAt
        : now;
  }

  /// Generates a realistic simulated peer reply in mock mode for live demos.
  ChatMessage? simulateIncomingReply(
    int threadId, {
    required String promptText,
    AppUser? user,
  }) {
    final actor = _resolveChatActor(user: user);
    final raw = _chatThreads.where((t) => t.id == threadId).firstOrNull;
    if (raw == null) return null;

    final peerId = raw.participantIds.where((id) => id != actor.id).firstOrNull;
    final peer = peerId != null ? _users.where((u) => u.id == peerId).firstOrNull : null;
    if (peer == null) return null;

    final replyText = switch (peer.role) {
      UserRole.systemAdmin =>
        'Enterprise HQ received your update ("$promptText") — approved to proceed with branch prioritization.',
      UserRole.storeManager =>
        'Got it, thanks! Reviewing the branch dashboard now and coordinating floor follow-up.',
      UserRole.inventoryClerk =>
        'Understood — checking Dock A batches and shelf expiry tags right away.',
      UserRole.inventoryAuditor =>
        'Copy that — verifying the on-hand shelf quantities for this SKU now.',
    };

    final now = DateTime.now();
    final msg = ChatMessage(
      id: _nextMessageId++,
      threadId: raw.id,
      senderId: peer.id,
      senderName: peer.name,
      senderRole: _roleToCanonical(peer.role),
      body: replyText,
      isCircular: false,
      createdAt: now,
      isMine: false,
    );
    _chatMessagesByThread.putIfAbsent(raw.id, () => []).add(msg);
    raw.updatedAt = now;
    return msg;
  }
}

class _MockChatThread {
  _MockChatThread({
    required this.id,
    required this.type,
    required this.groupKey,
    required this.title,
    required this.storeId,
    required this.participantIds,
    required this.updatedAt,
  });

  final int id;
  final ChatThreadType type;
  final String? groupKey;
  final String title;
  final int? storeId;
  final Set<String> participantIds;
  DateTime updatedAt;
  final Map<String, DateTime> lastReadAtByUser = {};
}
