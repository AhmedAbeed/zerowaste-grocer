import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../domain/models/chat_models.dart';
import '../messaging_providers.dart';

/// Displays active Managers Group & 1-to-1 direct messaging threads for the current user.
class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final useMock = ref.read(appConfigProvider).useMockData;
      if (!useMock) {
        _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          if (mounted) {
            ref.read(chatThreadsProvider.notifier).refresh();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _openNewChatPicker() async {
    ref.invalidate(chatContactsProvider);
    final selectedContact = await showModalBottomSheet<ChatContact>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) => const _ContactsPickerSheet(),
    );
    if (selectedContact == null || !mounted) return;

    try {
      final thread = await ref
          .read(chatThreadsProvider.notifier)
          .startDirectChat(selectedContact.userId);
      if (mounted) {
        context.push('/messages/${thread.id}');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open chat: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final threadsAsync = ref.watch(chatThreadsProvider);
    final user = ref.watch(currentUserProvider);
    final canSeeGroup = user?.role == UserRole.systemAdmin ||
        user?.role == UserRole.storeManager;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Messages & Inbox',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Inbox',
            onPressed: () => ref.read(chatThreadsProvider.notifier).refresh(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(chatThreadsProvider.notifier).refresh(),
        child: threadsAsync.when(
          data: (threads) {
            if (threads.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 80),
                  Icon(
                    Icons.forum_outlined,
                    size: 64,
                    color: context.textSecondaryColor.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      'No Conversations Yet',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      canSeeGroup
                          ? 'Start a 1-to-1 chat with your branch team or leadership.'
                          : 'Tap New Chat below to message your Store Manager.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.textSecondaryColor),
                    ),
                  ),
                ],
              );
            }

            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: threads.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final thread = threads[index];
                return _ThreadTile(
                  thread: thread,
                  onTap: () => context.push('/messages/${thread.id}'),
                );
              },
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 80),
              Center(
                child: Text(
                  'Failed to load messages: $e',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.criticalColor),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(chatThreadsProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewChatPicker,
        backgroundColor: AppColors.forestGreen,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_comment_rounded),
        label: const Text(
          'New Chat',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

class _ThreadTile extends StatelessWidget {
  const _ThreadTile({
    required this.thread,
    required this.onTap,
  });

  final ChatThread thread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isGroup = thread.isManagersGroup;
    final hasUnread = thread.unreadCount > 0;
    final preview = thread.lastMessage != null && thread.lastMessage!.isNotEmpty
        ? (thread.lastMessageSender != null && isGroup
            ? '${thread.lastMessageSender}: ${thread.lastMessage}'
            : thread.lastMessage!)
        : 'No messages yet';

    return Card(
      elevation: isGroup ? 2 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isGroup
              ? context.primaryBrand.withValues(alpha: 0.45)
              : context.cardBorderColor,
          width: isGroup ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: isGroup
                    ? context.primaryBrand.withValues(alpha: 0.16)
                    : AppColors.mint.withValues(alpha: 0.14),
                child: Icon(
                  isGroup ? Icons.groups_rounded : Icons.person_rounded,
                  color: context.primaryBrand,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            thread.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight:
                                  hasUnread ? FontWeight.bold : FontWeight.w600,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatChatTimestamp(thread.lastMessageAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: hasUnread
                                ? context.primaryBrand
                                : context.textSecondaryColor,
                            fontWeight:
                                hasUnread ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      thread.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: context.textSecondaryColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (thread.lastMessageIsCircular) ...[
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  context.warningColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'CIRCULAR',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: context.warningColor,
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: hasUnread
                                  ? context.textColor
                                  : context.textSecondaryColor,
                              fontWeight:
                                  hasUnread ? FontWeight.w500 : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (hasUnread)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.forestGreen,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              thread.unreadCount > 99
                                  ? '99+'
                                  : '${thread.unreadCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactsPickerSheet extends ConsumerWidget {
  const _ContactsPickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contactsAsync = ref.watch(chatContactsProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.people_alt_outlined, color: context.primaryBrand),
                const SizedBox(width: 8),
                Text(
                  'Start Direct Conversation',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: context.textColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Contacts are scoped to your role & authorized branch.',
              style: TextStyle(fontSize: 12, color: context.textSecondaryColor),
            ),
            const SizedBox(height: 12),
            contactsAsync.when(
              data: (contacts) {
                if (contacts.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text('No authorized direct contacts available.'),
                    ),
                  );
                }
                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: contacts.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final contact = contacts[idx];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              context.primaryBrand.withValues(alpha: 0.14),
                          child: Icon(
                            Icons.person_outline_rounded,
                            color: context.primaryBrand,
                          ),
                        ),
                        title: Text(
                          contact.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          contact.storeName != null
                              ? '${contact.roleLabel} • ${contact.storeName}'
                              : contact.roleLabel,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).pop(contact),
                      );
                    },
                  ),
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Unable to load contacts: $e',
                  style: TextStyle(color: context.criticalColor),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
