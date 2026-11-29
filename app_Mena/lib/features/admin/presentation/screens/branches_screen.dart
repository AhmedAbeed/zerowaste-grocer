import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../messaging/presentation/messaging_providers.dart';
import '../../domain/models/admin_models.dart';
import '../admin_providers.dart';
import '../widgets/manage_branch_catalog_dialog.dart';
import '../widgets/manage_staff_dialog.dart';
import '../widgets/master_catalog_tab.dart';

export '../admin_providers.dart';

/// Comprehensive Branch Control Hub & Global Master Catalog screen for Enterprise Admin.
class BranchesScreen extends ConsumerStatefulWidget {
  const BranchesScreen({super.key});

  @override
  ConsumerState<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends ConsumerState<BranchesScreen> {
  void _openCreateBranchDialog() {
    final nameController = TextEditingController();
    final locationController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool seedDefaultCatalog = true;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.add_business_rounded, color: AppColors.forestGreen),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Create Branch',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: nameController,
                        enabled: !isSaving,
                        decoration: const InputDecoration(
                          labelText: 'Branch Name',
                          hintText: 'e.g., Downtown Metro Superstore',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: locationController,
                        enabled: !isSaving,
                        decoration: const InputDecoration(
                          labelText: 'Location / City',
                          hintText: 'e.g., Block 5, Central Ave',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Pre-seed Standard 15 SKUs',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Populate initial assortment from Global Master Catalog (disable for an empty customizable catalog).',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: seedDefaultCatalog,
                        activeThumbColor: AppColors.forestGreen,
                        onChanged: isSaving
                            ? null
                            : (val) =>
                                setDialogState(() => seedDefaultCatalog = val),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.forestGreen.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Automatically provisions default Manager, Auditor, and Clerk accounts assigned to this new branch.',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.textSecondaryColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        final messenger = ScaffoldMessenger.of(context);
                        setDialogState(() => isSaving = true);
                        try {
                          final created = await ref
                              .read(adminRepositoryProvider)
                              .createBranch(
                                name: nameController.text.trim(),
                                location: locationController.text.trim(),
                                seedDefaultCatalog: seedDefaultCatalog,
                              );
                          ref.invalidate(adminBranchesProvider);
                          ref.invalidate(adminGlobalAnalyticsProvider);
                          ref.invalidate(storesProvider);
                          ref.invalidate(chatThreadsProvider);
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (!mounted) return;
                          _showGeneratedCredentialsDialog(created);
                        } catch (e) {
                          setDialogState(() => isSaving = false);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text('Failed to create branch: $e'),
                              backgroundColor: AppColors.critical,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forestGreen,
                  foregroundColor: Colors.white,
                ),
                child: isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Create Branch'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showGeneratedCredentialsDialog(AdminBranchSummary created) {
    final creds = created.generatedAccounts;
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: AppColors.safe),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Branch & Accounts Created',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${created.name} (#${created.id}) created with ${created.productCount} catalog SKUs and ${creds.length} staff accounts:',
                  style: TextStyle(
                    fontSize: 13,
                    color: context.textSecondaryColor,
                  ),
                ),
                const SizedBox(height: 12),
                ...creds.map(
                  (c) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.surfaceColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.cardBorderColor),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.roleLabel,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: context.primaryBrand,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Email: ${c.email}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              Text(
                                'Password: ${c.defaultPassword}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.textSecondaryColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy ${c.roleLabel} Credentials',
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(
                                text: '${c.email} / ${c.defaultPassword}',
                              ),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content:
                                    Text('Copied ${c.email} credentials'),
                                backgroundColor: AppColors.safe,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (creds.isNotEmpty)
            TextButton.icon(
              onPressed: () {
                final summary = creds
                    .map((c) => '${c.roleLabel}: ${c.email} / ${c.defaultPassword}')
                    .join('\n');
                Clipboard.setData(ClipboardData(text: summary));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Copied all branch credentials'),
                    backgroundColor: AppColors.safe,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              icon: const Icon(Icons.copy_all_rounded, size: 18),
              label: const Text('Copy All'),
            ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.forestGreen,
              foregroundColor: Colors.white,
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _openManagersCircularDialog() {
    final messageController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool isSending = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.campaign_rounded, color: AppColors.forestGreen),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Post Managers Circular',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'This circular is posted directly into the shared Managers Group thread for all Store Managers.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.textSecondaryColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: messageController,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Circular Message',
                        hintText:
                            'e.g., Audit dairy & produce batches before 6 PM closing today.',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSending ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSending
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        final messenger = ScaffoldMessenger.of(context);
                        setDialogState(() => isSending = true);
                        try {
                          await ref
                              .read(chatThreadsProvider.notifier)
                              .postManagersCircular(
                                messageController.text.trim(),
                              );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          messenger.showSnackBar(
                            const SnackBar(
                              content:
                                  Text('Circular posted to Managers Group!'),
                              backgroundColor: AppColors.safe,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        } catch (e) {
                          setDialogState(() => isSending = false);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text('Failed: $e'),
                              backgroundColor: AppColors.critical,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forestGreen,
                  foregroundColor: Colors.white,
                ),
                child: isSending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Post Circular'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final branchesAsync = ref.watch(adminBranchesProvider);
    final globalAsync = ref.watch(adminGlobalAnalyticsProvider);
    final activeStoreId = ref.watch(activeStoreIdProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Branch Control Hub',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.campaign_rounded),
              tooltip: 'Post Managers Circular',
              onPressed: _openManagersCircularDialog,
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh',
              onPressed: () {
                ref.invalidate(adminBranchesProvider);
                ref.invalidate(adminGlobalAnalyticsProvider);
                ref.invalidate(masterCatalogProvider);
              },
            ),
          ],
          bottom: const TabBar(
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(
                icon: Icon(Icons.storefront_rounded, size: 18),
                text: 'Branches',
              ),
              Tab(
                icon: Icon(Icons.inventory_2_rounded, size: 18),
                text: 'Master Catalog',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Branch Control Panel
            RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(adminBranchesProvider);
                ref.invalidate(adminGlobalAnalyticsProvider);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                children: [
                  globalAsync.when(
                    data: (g) => Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: context.primaryBrand.withValues(alpha: 0.28),
                        ),
                      ),
                      color: AppColors.forestGreen.withValues(alpha: 0.08),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.public_rounded,
                                  color: context.primaryBrand,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Global Enterprise Overview',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: context.primaryBrand,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 20,
                              runSpacing: 12,
                              children: [
                                _buildKpiItem(
                                    'Total Stores', '${g.totalStores}'),
                                _buildKpiItem(
                                    'Total SKUs', '${g.totalProducts}'),
                                _buildKpiItem(
                                    'Active Stock', '${g.totalActiveStock}'),
                                _buildKpiItem(
                                    'Saved Food', '${g.totalDivertedKg} kg'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    loading: () => const LinearProgressIndicator(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Retail Store Branches',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  branchesAsync.when(
                    data: (branches) {
                      if (branches.isEmpty) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Text('No branches registered yet.'),
                          ),
                        );
                      }
                      return Column(
                        children: branches
                            .map(
                              (b) => _BranchControlCard(
                                branch: b,
                                isSelected: b.id == activeStoreId,
                                onManageStaff: () {
                                  showDialog<void>(
                                    context: context,
                                    builder: (_) => ManageStaffDialog(branch: b),
                                  );
                                },
                                onManageCatalog: () {
                                  showDialog<void>(
                                    context: context,
                                    builder: (_) =>
                                        ManageBranchCatalogDialog(branch: b),
                                  );
                                },
                                onOpenCatalog: () {
                                  ref
                                      .read(activeStoreIdProvider.notifier)
                                      .state = b.id;
                                  context.go('/catalog');
                                },
                              ),
                            )
                            .toList(growable: false),
                      );
                    },
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (e, _) =>
                        Center(child: Text('Error loading branches: $e')),
                  ),
                ],
              ),
            ),

            // Tab 2: Global Master Catalog Curation
            const MasterCatalogTab(),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openCreateBranchDialog,
          backgroundColor: AppColors.forestGreen,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_business_rounded),
          label: const Text(
            'Create Branch',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );
  }

  Widget _buildKpiItem(String title, String value) {
    return SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: TextStyle(fontSize: 11, color: context.textSecondaryColor),
          ),
        ],
      ),
    );
  }
}

class _BranchControlCard extends StatelessWidget {
  const _BranchControlCard({
    required this.branch,
    required this.isSelected,
    required this.onManageStaff,
    required this.onManageCatalog,
    required this.onOpenCatalog,
  });

  final AdminBranchSummary branch;
  final bool isSelected;
  final VoidCallback onManageStaff;
  final VoidCallback onManageCatalog;
  final VoidCallback onOpenCatalog;

  @override
  Widget build(BuildContext context) {
    final mgr = branch.manager;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: isSelected ? 2 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected ? AppColors.forestGreen : context.cardBorderColor,
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: isSelected
                      ? AppColors.forestGreen
                      : context.primaryBrand.withValues(alpha: 0.14),
                  child: Text(
                    '#${branch.id}',
                    style: TextStyle(
                      color: isSelected ? Colors.white : context.textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        branch.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        branch.location,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.textSecondaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.forestGreen.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Active',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: context.primaryBrand,
                      ),
                    ),
                  ),
              ],
            ),
            const Divider(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.person_outline_rounded,
                  size: 18,
                  color: context.textSecondaryColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    mgr != null
                        ? 'Manager: ${mgr.fullName} (${mgr.email})'
                        : 'Manager: None assigned',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.badge_outlined,
                      size: 17,
                      color: context.textSecondaryColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${branch.staffCount} Staff',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 17,
                      color: context.textSecondaryColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${branch.productCount} SKUs • ${branch.activeStock} Units',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.start,
              children: [
                OutlinedButton.icon(
                  onPressed: onManageStaff,
                  icon: const Icon(Icons.manage_accounts_outlined, size: 16),
                  label: const Text('Manage Staff'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.primaryBrand,
                    side: BorderSide(color: context.primaryBrand),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: onManageCatalog,
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Manage Catalog'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.forestGreen,
                    foregroundColor: Colors.white,
                  ),
                ),
                TextButton.icon(
                  onPressed: onOpenCatalog,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                  label: const Text('View Catalog'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
