import '../../domain/models/chat_models.dart';

class ChatContactModel extends ChatContact {
  const ChatContactModel({
    required super.userId,
    required super.name,
    required super.role,
    required super.email,
    super.storeId,
    super.storeName,
  });

  factory ChatContactModel.fromJson(Map<String, dynamic> json) {
    return ChatContactModel(
      userId: (json['user_id'] ?? '').toString(),
      name: json['name'] as String? ?? '',
      role: json['role'] as String? ?? 'clerk',
      storeId: (json['store_id'] as num?)?.toInt(),
      storeName: json['store_name'] as String?,
      email: json['email'] as String? ?? '',
    );
  }
}

class ChatParticipantModel extends ChatParticipantSummary {
  const ChatParticipantModel({
    required super.userId,
    required super.name,
    required super.role,
    super.storeId,
  });

  factory ChatParticipantModel.fromJson(Map<String, dynamic> json) {
    return ChatParticipantModel(
      userId: (json['user_id'] ?? '').toString(),
      name: json['name'] as String? ?? '',
      role: json['role'] as String? ?? '',
      storeId: (json['store_id'] as num?)?.toInt(),
    );
  }
}

class ChatMessageModel extends ChatMessage {
  const ChatMessageModel({
    required super.id,
    required super.threadId,
    required super.senderId,
    required super.senderName,
    required super.senderRole,
    required super.body,
    required super.createdAt,
    super.isCircular,
    super.isMine,
  });

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: (json['id'] as num).toInt(),
      threadId: (json['thread_id'] as num).toInt(),
      senderId: (json['sender_id'] ?? '').toString(),
      senderName: json['sender_name'] as String? ?? 'Staff',
      senderRole: json['sender_role'] as String? ?? '',
      body: json['body'] as String? ?? '',
      isCircular: json['is_circular'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? DateTime.now(),
      isMine: json['is_mine'] as bool? ?? false,
    );
  }
}

class ChatThreadModel extends ChatThread {
  const ChatThreadModel({
    required super.id,
    required super.type,
    required super.title,
    required super.subtitle,
    super.groupKey,
    super.storeId,
    super.storeName,
    super.unreadCount,
    super.lastMessage,
    super.lastMessageSender,
    super.lastMessageAt,
    super.lastMessageIsCircular,
    super.participants,
  });

  factory ChatThreadModel.fromJson(Map<String, dynamic> json) {
    final rawType = (json['thread_type'] as String? ?? 'DIRECT').toUpperCase();
    final rawParticipants = (json['participants'] as List<dynamic>?) ?? const [];

    return ChatThreadModel(
      id: (json['id'] as num).toInt(),
      type: rawType == 'GROUP' ? ChatThreadType.group : ChatThreadType.direct,
      groupKey: json['group_key'] as String?,
      title: json['title'] as String? ?? 'Conversation',
      subtitle: json['subtitle'] as String? ?? '',
      storeId: (json['store_id'] as num?)?.toInt(),
      storeName: json['store_name'] as String?,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      lastMessage: json['last_message'] as String?,
      lastMessageSender: json['last_message_sender'] as String?,
      lastMessageAt: json['last_message_at'] != null
          ? DateTime.tryParse(json['last_message_at'] as String)
          : null,
      lastMessageIsCircular: json['last_message_is_circular'] as bool? ?? false,
      participants: rawParticipants
          .whereType<Map<String, dynamic>>()
          .map(ChatParticipantModel.fromJson)
          .toList(growable: false),
    );
  }
}
