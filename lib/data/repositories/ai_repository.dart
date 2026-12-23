import '../db.dart';

/// AI dialogue and message data repository interface
abstract class AIRepository {
  // ============================================
  // Conversation operations
  // ============================================

  /// Query global active conversations (not restricted by ledger)
  Future<Conversation?> getActiveConversation();

  /// Get session by ID
  Future<Conversation?> getConversationById(int id);

  /// Create new session
  Future<int> createConversation(ConversationsCompanion conversation);

  /// Update session
  Future<void> updateConversation(Conversation conversation);

  /// Delete session
  Future<void> deleteConversation(int id);

  // ============================================
  // Message operations
  // ============================================

  /// Get all messages for a session
  Stream<List<Message>> watchMessages(int conversationId);

  /// Get single message
  Future<Message?> getMessageById(int id);

  /// Create message
  Future<int> createMessage(MessagesCompanion message);

  /// Update message
  Future<void> updateMessage(Message message);

  /// Delete all messages in a session
  Future<void> deleteMessagesByConversation(int conversationId);

  /// Delete single message
  Future<void> deleteMessage(int id);

  /// Get message by transaction ID
  Future<Message?> getMessageByTransactionId(int transactionId);
}
