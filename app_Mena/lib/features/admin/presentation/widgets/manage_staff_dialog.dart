import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../messaging/presentation/messaging_providers.dart';
import '../../domain/models/admin_models.dart';
import '../admin_providers.dart';

/// Modal allowing Enterprise Admin to inspect branch staff, change roles,
/// and reassign staff members across branches.
class ManageStaffDialog extends ConsumerStatefulWidget {
  const ManageStaffDialog({
    super.key,
    required this.branch,
  });

  final AdminBranchSummary branch;

  @override
  ConsumerState<ManageStaffDialog> createState() => _ManageStaffDialogState();
}

class _ManageStaffDialogState extends ConsumerState<ManageStaffDialog> {
  String? _updatingUserId;

  Future<void> _updateStaff(
    StaffMember member, {
    String? newRole,
    int? newStoreId,
  }) async {
    setState(() => _updatingUserId = member.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ref
          .read(adminRepositoryProvider)
          .updateUserAssignment(
            member.id,
            role: newRole,
            storeId: newStoreId,
          );
      ref.invalidate(branchStaffProvider(widget.branch.id));
      if (newStoreId != null && newStoreId != widget.branch.id) {
        ref.invalidate(branchStaffProvider(newStoreId));
      }
      ref.invalidate(adminBranchesProvider);
      ref.invalidate(chatThreadsProvider);

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Updated ${updated.fullName}: ${updated.roleLabel}'
            '${updated.storeName != null ? " (${updated.storeName})" : ""}',
          ),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to update staff member: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingUserId = null);
      }
    }
  }

  Future<void> _openCreateCustomUserDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String selectedRole = 'clerk';
    bool isCreating = false;
    String? formError;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.person_add_alt_1_rounded, color: AppColors.forestGreen),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Add Custom Staff User',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        enabled: !isCreating,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          hintText: 'e.g., Maya Lin',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: emailCtrl,
                        enabled: !isCreating,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          hintText: 'maya.lin@zerowaste.com',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final trimmed = v?.trim() ?? '';
                          if (trimmed.isEmpty || !trimmed.contains('@')) {
                            return 'Enter a valid email';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: passwordCtrl,
                        enabled: !isCreating,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          hintText: 'Minimum 4 characters',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.trim().length < 4)
                            ? 'Min 4 characters'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selectedRole,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Branch Role',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'manager', child: Text('Store Manager')),
                          DropdownMenuItem(value: 'clerk', child: Text('Inventory Clerk')),
                          DropdownMenuItem(value: 'auditor', child: Text('Inventory Auditor')),
                        ],
                        onChanged: isCreating
                            ? null
                            : (val) {
                                if (val != null) {
                                  setDialogState(() => selectedRole = val);
                                }
                              },
                      ),
                      if (formError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          formError!,
                          style: TextStyle(color: ctx.criticalColor, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isCreating ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isCreating
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() {
                          isCreating = true;
                          formError = null;
                        });
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          final created = await ref
                              .read(adminRepositoryProvider)
                              .createStaffUser(
                                fullName: nameCtrl.text.trim(),
                                email: emailCtrl.text.trim().toLowerCase(),
                                password: passwordCtrl.text.trim(),
                                role: selectedRole,
                                storeId: widget.branch.id,
                              );
                          ref.invalidate(branchStaffProvider(widget.branch.id));
                          ref.invalidate(adminBranchesProvider);
                          ref.invalidate(chatThreadsProvider);
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Created ${created.fullName} (${created.roleLabel})',
                              ),
                              backgroundColor: AppColors.safe,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        } catch (e) {
                          setDialogState(() {
                            isCreating = false;
                            formError = e.toString();
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forestGreen,
                  foregroundColor: Colors.white,
                ),
                child: isCreating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Create User'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteStaff(StaffMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Staff Account?'),
        content: Text(
          'Deactivate ${member.fullName} (${member.email}) and remove them from ${widget.branch.name} group chats?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.critical,
              foregroundColor: Colors.white,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _updatingUserId = member.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminRepositoryProvider).deleteStaffUser(member.id);
      ref.invalidate(branchStaffProvider(widget.branch.id));
      ref.invalidate(adminBranchesProvider);
      ref.invalidate(chatThreadsProvider);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Removed ${member.fullName} from branch staff'),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to remove user: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingUserId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffAsync = ref.watch(branchStaffProvider(widget.branch.id));
    final branchesAsync = ref.watch(adminBranchesProvider);
    final branches = branchesAsync.valueOrNull ?? const <AdminBranchSummary>[];

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(Icons.manage_accounts_rounded, color: context.primaryBrand),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Manage Staff',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  widget.branch.name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.normal,
                    color: context.textSecondaryColor,
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: _openCreateCustomUserDialog,
            icon: const Icon(Icons.person_add_rounded, size: 18),
            label: const Text('Add Custom User'),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        height: 390,
        child: staffAsync.when(
          data: (staff) {
            if (staff.isEmpty) {
              return Center(
                child: Text(
                  'No staff accounts currently assigned to ${widget.branch.name}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondaryColor),
                ),
              );
            }

            return ListView.separated(
              itemCount: staff.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final member = staff[idx];
                final isBusy = _updatingUserId == member.id;
                final currentBranchValue = branches.any((b) => b.id == member.storeId)
                    ? member.storeId
                    : widget.branch.id;

                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.surfaceColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.cardBorderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor:
                                context.primaryBrand.withValues(alpha: 0.14),
                            child: Icon(
                              Icons.person_rounded,
                              size: 18,
                              color: context.primaryBrand,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  member.fullName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  member.email,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.textSecondaryColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          if (isBusy)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else if (member.role != 'admin')
                            IconButton(
                              tooltip: 'Remove Staff Member',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                              ),
                              color: context.criticalColor,
                              onPressed: () => _confirmDeleteStaff(member),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('role-${member.id}-${member.role}'),
                              initialValue: const {'manager', 'auditor', 'clerk'}
                                      .contains(member.role)
                                  ? member.role
                                  : 'clerk',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Role',
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'manager',
                                  child: Text('Manager'),
                                ),
                                DropdownMenuItem(
                                  value: 'auditor',
                                  child: Text('Auditor'),
                                ),
                                DropdownMenuItem(
                                  value: 'clerk',
                                  child: Text('Clerk'),
                                ),
                              ],
                              onChanged: isBusy
                                  ? null
                                  : (val) {
                                      if (val != null && val != member.role) {
                                        _updateStaff(member, newRole: val);
                                      }
                                    },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              key: ValueKey(
                                  'store-${member.id}-$currentBranchValue'),
                              initialValue: currentBranchValue,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Branch',
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                              ),
                              items: branches
                                  .map(
                                    (b) => DropdownMenuItem<int>(
                                      value: b.id,
                                      child: Text(
                                        b.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(growable: false),
                              onChanged: (isBusy || branches.isEmpty)
                                  ? null
                                  : (val) {
                                      if (val != null && val != member.storeId) {
                                        _updateStaff(member, newStoreId: val);
                                      }
                                    },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Text(
              'Failed to load branch staff: $e',
              style: TextStyle(color: context.criticalColor),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
