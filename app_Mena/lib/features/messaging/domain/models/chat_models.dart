/// Distinguishes multi-user channels (Managers Group) from 1-to-1 chats.
enum ChatThreadType {
  group,
  direct,
}

/// Authorized recipient selectable when opening a direct 1-to-1 chat.
class ChatContact {
  const ChatContact({
    required this.userId,
    required this.name,
    required this.role,
    required this.email,
    this.storeId,
    this.storeName,
  });

  final String userId;
  final String name;
  final String role;
  final int? storeId;
  final String? storeName;
  final String email;

  String get roleLabel {
    switch (role.toLowerCase()) {
      case 'admin':
        return 'Enterprise Admin';
      case 'manager':
        return 'Store Manager';
      case 'auditor':
        return 'Inventory Auditor';
      case 'clerk':
        return 'Inventory Clerk';
      default:
        return role;
    }
  }
}

/// Summary of a user participating in a conversation thread.
class ChatParticipantSummary {
  const ChatParticipantSummary({
    required this.userId,
    required this.name,
    required this.role,
    this.storeId,
  });

  final String userId;
  final String name;
  final String role;
  final int? storeId;
}

/// Single message inside a direct or Managers Group conversation.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    required this.body,
    required this.createdAt,
    this.isCircular = false,
    this.isMine = false,
  });

  final int id;
  final int threadId;
  final String senderId;
  final String senderName;
  final String senderRole;
  final String body;
  final bool isCircular;
  final DateTime createdAt;
  final bool isMine;

  ChatMessage copyWith({
    int? id,
    int? threadId,
    String? senderId,
    String? senderName,
    String? senderRole,
    String? body,
    bool? isCircular,
    DateTime? createdAt,
    bool? isMine,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      threadId: threadId ?? this.threadId,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderRole: senderRole ?? this.senderRole,
      body: body ?? this.body,
      isCircular: isCircular ?? this.isCircular,
      createdAt: createdAt ?? this.createdAt,
      isMine: isMine ?? this.isMine,
    );
  }
}

/// Conversation thread listed in the user's Inbox.
class ChatThread {
  const ChatThread({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    this.groupKey,
    this.storeId,
    this.storeName,
    this.unreadCount = 0,
    this.lastMessage,
    this.lastMessageSender,
    this.lastMessageAt,
    this.lastMessageIsCircular = false,
    this.participants = const [],
  });

  final int id;
  final ChatThreadType type;
  final String? groupKey;
  final String title;
  final String subtitle;
  final int? storeId;
  final String? storeName;
  final int unreadCount;
  final String? lastMessage;
  final String? lastMessageSender;
  final DateTime? lastMessageAt;
  final bool lastMessageIsCircular;
  final List<ChatParticipantSummary> participants;

  bool get isManagersGroup =>
      groupKey == 'managers_group' || type == ChatThreadType.group;

  ChatThread copyWith({
    int? id,
    ChatThreadType? type,
    String? groupKey,
    String? title,
    String? subtitle,
    int? storeId,
    String? storeName,
    int? unreadCount,
    String? lastMessage,
    String? lastMessageSender,
    DateTime? lastMessageAt,
    bool? lastMessageIsCircular,
    List<ChatParticipantSummary>? participants,
  }) {
    return ChatThread(
      id: id ?? this.id,
      type: type ?? this.type,
      groupKey: groupKey ?? this.groupKey,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      storeId: storeId ?? this.storeId,
      storeName: storeName ?? this.storeName,
      unreadCount: unreadCount ?? this.unreadCount,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageSender: lastMessageSender ?? this.lastMessageSender,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      lastMessageIsCircular:
          lastMessageIsCircular ?? this.lastMessageIsCircular,
      participants: participants ?? this.participants,
    );
  }
}
