import '../models/chat_models.dart';

/// Repository contract for two-way internal messaging and Managers Group circulars.
abstract class MessagingRepository {
  Future<List<ChatThread>> getThreads({int? storeId});

  Future<List<ChatContact>> getContacts({int? storeId});

  Future<ChatThread> getOrCreateDirectThread(String recipientUserId);

  Future<List<ChatMessage>> getMessages(int threadId);

  Future<ChatMessage> sendMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
  });

  Future<void> markThreadRead(int threadId);
}
