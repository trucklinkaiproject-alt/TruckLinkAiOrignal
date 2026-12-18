import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';


// ══════════════════════════════════════════════════════════════════════════════
// MODEL
// ══════════════════════════════════════════════════════════════════════════════

class ChatMessage {
  final String id;
  final String senderId;
  final String text;
  final DateTime timestamp;
  final bool isRead;

  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    required this.timestamp,
    required this.isRead,
  });

  factory ChatMessage.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return ChatMessage.fromMap(data, doc.id);
  }

  factory ChatMessage.fromMap(Map<String, dynamic> data, [String id = '']) {
    DateTime parsedTimestamp = DateTime.now();
    final rawTimestamp = data['timestamp'] ??
        data['createdAt'] ??
        data['created_at'] ??
        data['sentAt'] ??
        data['time'];

    if (rawTimestamp is Timestamp) {
      parsedTimestamp = rawTimestamp.toDate();
    } else if (rawTimestamp is DateTime) {
      parsedTimestamp = rawTimestamp;
    } else if (rawTimestamp is String) {
      parsedTimestamp = DateTime.tryParse(rawTimestamp) ?? DateTime.now();
    } else if (rawTimestamp is int) {
      parsedTimestamp = DateTime.fromMillisecondsSinceEpoch(rawTimestamp);
    }

    return ChatMessage(
      id: id.isNotEmpty ? id : (data['id'] ?? data['messageId'] ?? '').toString(),
      senderId: (data['senderId'] ?? data['sender_id'] ?? '').toString(),
      text: (data['text'] ?? data['message'] ?? '').toString(),
      timestamp: parsedTimestamp,
      isRead: data['isRead'] as bool? ?? data['is_read'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderId': senderId,
      'text': text,
      'timestamp': Timestamp.fromDate(timestamp),
      'isRead': isRead,
    };
  }

  Map<String, dynamic> toFirestore() {
    return {
      'messageId': id,
      'senderId': senderId,
      'text': text,
      'timestamp': Timestamp.fromDate(timestamp),
      'isRead': isRead,
    };
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// STATE
// ══════════════════════════════════════════════════════════════════════════════

abstract class ChatState {}

class ChatInitial extends ChatState {}

class ChatLoading extends ChatState {}

class ChatLoaded extends ChatState {
  final List<ChatMessage> messages;
  final bool isSending;
  final bool brokerOnline;

  ChatLoaded({
    required this.messages,
    this.isSending = false,
    this.brokerOnline = false,
  });

  ChatLoaded copyWith({
    List<ChatMessage>? messages,
    bool? isSending,
    bool? brokerOnline,
  }) =>
      ChatLoaded(
        messages: messages ?? this.messages,
        isSending: isSending ?? this.isSending,
        brokerOnline: brokerOnline ?? this.brokerOnline,
      );
}

class ChatError extends ChatState {
  final String message;
  ChatError(this.message);
}

/// Generates a deterministic, symmetric conversation ID for any two user UIDs.
/// Regardless of who initiates (A->B or B->A), the conversation ID is identical.
String getDeterministicChatId(String userA, String userB) {
  final cleanA = userA.trim();
  final cleanB = userB.trim();
  if (cleanA.isEmpty && cleanB.isEmpty) return "chat_general";
  if (cleanA.isEmpty) return "chat_$cleanB";
  if (cleanB.isEmpty) return "chat_$cleanA";
  final list = [cleanA, cleanB]..sort();
  return "chat_${list[0]}_${list[1]}";
}

/// Standard helper alias for deterministic conversation ID generation.
String getConversationId(String uid1, String uid2) => getDeterministicChatId(uid1, uid2);

// ══════════════════════════════════════════════════════════════════════════════
// CUBIT
// ══════════════════════════════════════════════════════════════════════════════

class ChatCubit extends Cubit<ChatState> {
  final String chatId;
  final String receiverId;
  final String receiverName;
  final String receiverRole;
  final String orderId;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  StreamSubscription<QuerySnapshot>? _messagesSubscription;

  ChatCubit({
    required this.chatId,
    required this.receiverId,
    this.receiverName = 'User',
    this.receiverRole = 'Broker',
    this.orderId = '',
  }) : super(ChatInitial());

  String get currentUserId => _auth.currentUser?.uid ?? '';

  /// Call once when the page opens.
  void initialize() {
    emit(ChatLoading());

    // Listen ONLY to this conversation's dedicated messages subcollection (limit to latest 50 messages)
    _messagesSubscription = _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots()
        .listen(
          (snapshot) {
            // Reverse so oldest of the 50 is at top, newest at bottom
            final messages =
                snapshot.docs.reversed.map(ChatMessage.fromFirestore).toList();

            final current = state;
            emit(ChatLoaded(
              messages: messages,
              isSending:
                  current is ChatLoaded ? current.isSending : false,
              brokerOnline:
                  current is ChatLoaded ? current.brokerOnline : false,
            ));

            _markMessagesAsRead(snapshot.docs);
          },
          onError: (e, stack) {
            AppLogger.error("Failed to load messages", e, stack, "ChatCubit");
            emit(ChatError('Failed to load messages: $e'));
          },
        );
  }

  String? _cachedSenderRole;

  Future<String> _resolveAuthoritativeRole(String uid, String fallback) async {
    if (uid.isEmpty) return fallback;
    try {
      final driverSnap = await _firestore.collection('Driver').doc(uid).get();
      if (driverSnap.exists) return 'Driver';
      final brokerSnap = await _firestore.collection('Broker').doc(uid).get();
      if (brokerSnap.exists) return 'Broker';
      final userSnap = await _firestore.collection('User').doc(uid).get();
      if (userSnap.exists) {
        final raw = (userSnap.data()?['role'] ?? '').toString().toLowerCase().trim();
        if (raw == 'driver' || raw == 'transporter') return 'Driver';
        if (raw == 'broker') return 'Broker';
        return 'Customer';
      }
    } catch (_) {}
    return fallback;
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final current = state;
    if (current is ChatLoaded) {
      emit(current.copyWith(isSending: true));
    }

    try {
      final msgRef = _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .doc();
      final String messageId = msgRef.id;

      final String senderName = _auth.currentUser?.displayName ?? 'User';
      _cachedSenderRole ??= await _resolveAuthoritativeRole(currentUserId, 'Customer');
      final String senderRole = _cachedSenderRole!;
      final String normalizedReceiverRole = receiverRole.toLowerCase() == 'user' ||
              receiverRole.toLowerCase() == 'shipper'
          ? 'Customer'
          : receiverRole;

      // Update parent conversation document metadata FIRST so that
      // security rules on the messages subcollection validate participants successfully
      final Map<String, dynamic> convData = {
        'chatId': chatId,
        'conversationId': chatId,
        'lastMessage': trimmed,
        'text': trimmed,
        'lastMessageTime': FieldValue.serverTimestamp(),
        'lastMessageTimestamp': FieldValue.serverTimestamp(),
        'timestamp': FieldValue.serverTimestamp(),
        'lastSenderId': currentUserId,
        'lastMessageSenderId': currentUserId,
        'participants': [currentUserId, receiverId],
        'participantIds': [currentUserId, receiverId],
        'participantNames': {
          currentUserId: senderName,
          receiverId: receiverName,
        },
        'participantRoles': {
          currentUserId: senderRole,
          receiverId: normalizedReceiverRole,
        },
        'name_$currentUserId': senderName,
        'name_$receiverId': receiverName,
        'role_$currentUserId': senderRole,
        'role_$receiverId': normalizedReceiverRole,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (orderId.isNotEmpty) {
        convData['orderId'] = orderId;
      }
      if (receiverId.isNotEmpty) {
        convData['unreadCount_$receiverId'] = FieldValue.increment(1);
      }
      convData['unreadCount_$currentUserId'] = 0;

      await _firestore.collection('chats').doc(chatId).set(convData, SetOptions(merge: true));

      await msgRef.set({
        'id': messageId,
        'messageId': messageId,
        'senderId': currentUserId,
        'senderName': senderName,
        'receiverId': receiverId,
        'text': trimmed,
        'timestamp': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': false,
        'orderId': orderId,
        'chatId': chatId,
        'conversationId': chatId,
      });

      // Deterministic notification to receiver
      if (receiverId.isNotEmpty) {
        String targetCollection = 'User';
        final String roleLower = receiverRole.toLowerCase();
        if (roleLower == 'broker') {
          targetCollection = 'Broker';
        } else if (roleLower == 'driver') {
          targetCollection = 'Driver';
        }

        final String notifId = 'chat_msg_$messageId';
        final String orderStr = orderId.isNotEmpty ? "Order: #$orderId\n" : "";
        final String notifBody = "$orderStr$trimmed";

        await NotificationService().sendNotification(
          targetCollection: targetCollection,
          recipientId: receiverId,
          type: NotificationTypes.newMessage,
          title: 'New Message from $senderName',
          body: notifBody,
          notificationId: notifId,
          chatId: chatId,
          orderId: orderId,
          senderId: currentUserId,
          senderName: senderName,
          receiverRole: targetCollection,
        );
      }
    } catch (e, stack) {
      AppLogger.error("Message not sent", e, stack, "ChatCubit");
      emit(ChatError('Message not sent. Please try again.'));
      await Future.delayed(const Duration(seconds: 2));
      if (current is ChatLoaded) emit(current.copyWith(isSending: false));
    } finally {
      final c = state;
      if (c is ChatLoaded) emit(c.copyWith(isSending: false));
    }
  }

  Future<void> _markMessagesAsRead(List<QueryDocumentSnapshot> docs) async {
    try {
      final batch = _firestore.batch();

      for (final doc in docs) {
        final data = doc.data() as Map<String, dynamic>;
        final String sId = (data['senderId'] ?? data['sender_id'] ?? '').toString();
        final bool isRead = data['isRead'] as bool? ?? data['is_read'] as bool? ?? false;
        if (sId.isNotEmpty && sId != currentUserId && !isRead) {
          batch.update(doc.reference, {'isRead': true, 'is_read': true});
        }
      }

      batch.set(
        _firestore.collection('chats').doc(chatId),
        {'unreadCount_$currentUserId': 0},
        SetOptions(merge: true),
      );

      await batch.commit();
    } catch (e, stack) {
      AppLogger.error("Failed to mark messages as read", e, stack, "ChatCubit");
    }
  }

  @override
  Future<void> close() {
    _messagesSubscription?.cancel();
    return super.close();
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// PAGE
// ══════════════════════════════════════════════════════════════════════════════

class BrokerChatPage extends StatelessWidget {
  final String chatId;
  final String? brokerId;
  final String? brokerName;
  final String? receiverId;
  final String? receiverName;
  final String? receiverRole;
  final String? orderId;
  final String? brokerAvatar;
  final bool isDriverMode;

  /// Opt-in Broker Module styling (Broker purple accents). Defaults to false,
  /// so Shipper and Driver conversations keep their existing colours.
  final bool isBrokerMode;

  const BrokerChatPage({
    super.key,
    required this.chatId,
    this.brokerId,
    this.brokerName,
    this.receiverId,
    this.receiverName,
    this.receiverRole,
    this.orderId,
    this.brokerAvatar,
    this.isDriverMode = false,
    this.isBrokerMode = false,
  });

  String get targetId => receiverId ?? brokerId ?? '';
  String get targetName => receiverName ?? brokerName ?? 'User';
  String get targetRole => receiverRole ?? 'Broker';

  @override
  Widget build(BuildContext context) {
    final String currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final String target = targetId;
    final String effectiveChatId = (currentUid.isNotEmpty && target.isNotEmpty)
        ? getDeterministicChatId(currentUid, target)
        : (chatId.isNotEmpty ? chatId : 'chat_general');

    return BlocProvider(
      create: (_) => ChatCubit(
        chatId: effectiveChatId,
        receiverId: target,
        receiverName: targetName,
        receiverRole: targetRole,
        orderId: orderId ?? '',
      )..initialize(),
      child: _BrokerAccentScope(
        isBrokerMode: isBrokerMode && !isDriverMode,
        child: _ChatView(
          brokerName: targetName,
          brokerAvatar: brokerAvatar,
          receiverRole: targetRole,
          isDriverMode: isDriverMode,
        ),
      ),
    );
  }
}

/// Carries the opt-in Broker styling down to the chat's private widgets
/// without changing their constructors.
class _BrokerAccentScope extends InheritedWidget {
  final bool isBrokerMode;

  const _BrokerAccentScope({required this.isBrokerMode, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BrokerAccentScope>()?.isBrokerMode ?? false;

  @override
  bool updateShouldNotify(_BrokerAccentScope oldWidget) =>
      oldWidget.isBrokerMode != isBrokerMode;
}

/// Driver teal-green, Broker indigo, or module accent from HciModulePalette.
Color _chatAccent(BuildContext context, bool isDriverMode) {
  if (isDriverMode) return Appcolors.tertiaryGreen;
  if (_BrokerAccentScope.of(context)) return HciBrand.indigo;
  return HciModulePalette.of(context).accent;
}

// ══════════════════════════════════════════════════════════════════════════════
// INTERNAL VIEW
// ══════════════════════════════════════════════════════════════════════════════

class _ChatView extends StatefulWidget {
  final String brokerName;
  final String? brokerAvatar;
  final String receiverRole;
  final bool isDriverMode;

  const _ChatView({
    required this.brokerName,
    this.brokerAvatar,
    this.receiverRole = 'Broker',
    this.isDriverMode = false,
  });

  @override
  State<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<_ChatView> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _canSend = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final canSend = _controller.text.trim().isNotEmpty;
      if (canSend != _canSend) setState(() => _canSend = canSend);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _handleSend() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    context.read<ChatCubit>().sendMessage(text);
    _controller.clear();
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: _BrokerAppBar(
        brokerName: widget.brokerName,
        brokerAvatar: widget.brokerAvatar,
        receiverRole: widget.receiverRole,
        isDriverMode: widget.isDriverMode,
      ),
      body: HciModuleCanvas(
        child: Column(
          children: [
            // ── Message list ──────────────────────────────────────────
            Expanded(
              child: BlocConsumer<ChatCubit, ChatState>(
                listener: (context, state) {
                  if (state is ChatLoaded) _scrollToBottom();
                  if (state is ChatError) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(state.message),
                        backgroundColor: colorScheme.error,
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    );
                  }
                },
                builder: (context, state) {
                  if (state is ChatLoading) {
                    return Center(
                      child: CircularProgressIndicator(
                        color: _chatAccent(context, widget.isDriverMode),
                      ),
                    );
                  }
                  if (state is ChatLoaded) {
                    if (state.messages.isEmpty) {
                      return _EmptyChat(
                        brokerName: widget.brokerName,
                        receiverRole: widget.receiverRole,
                        isDriverMode: widget.isDriverMode,
                      );
                    }
                    return _MessageList(
                      messages: state.messages,
                      currentUserId:
                          context.read<ChatCubit>().currentUserId,
                      scrollController: _scrollController,
                      isDriverMode: widget.isDriverMode,
                    );
                  }
                  // ChatError handled via listener; show placeholder.
                  return const SizedBox.shrink();
                },
              ),
            ),

            // ── Input bar ─────────────────────────────────────────────
            Divider(height: 1, color: p.border),
            _InputBar(
              controller: _controller,
              canSend: _canSend,
              onSend: _handleSend,
              isDriverMode: widget.isDriverMode,
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// APP BAR
// ══════════════════════════════════════════════════════════════════════════════

class _BrokerAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String brokerName;
  final String? brokerAvatar;
  final String receiverRole;
  final bool isDriverMode;

  const _BrokerAppBar({
    required this.brokerName,
    this.brokerAvatar,
    this.receiverRole = 'Broker',
    this.isDriverMode = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Container(
      decoration: BoxDecoration(
        gradient: p.headerGradient,
        boxShadow: [
          BoxShadow(
            color: p.headerGradient.colors.first.withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        leadingWidth: 42,
        leading: const BackButton(color: Colors.white),
        titleSpacing: 4,
        title: Row(
          children: [
            _BrokerAvatar(
              avatarUrl: brokerAvatar,
              name: brokerName,
              radius: 17,
              isDriverMode: isDriverMode,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    brokerName,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.display(size: 15, weight: FontWeight.w700, color: Colors.white),
                  ),
                  Text(
                    receiverRole,
                    style: AppTextStyles.body(
                      size: 11,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: HciHeaderPill(
              onTap: () {},
              child: const Icon(Icons.phone_outlined, size: 17, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// MESSAGE LIST
// ══════════════════════════════════════════════════════════════════════════════

class _MessageList extends StatelessWidget {
  final List<ChatMessage> messages;
  final String currentUserId;
  final ScrollController scrollController;
  final bool isDriverMode;

  const _MessageList({
    required this.messages,
    required this.currentUserId,
    required this.scrollController,
    this.isDriverMode = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final message = messages[index];
        final isMe = message.senderId == currentUserId;

        // Show a date divider when the date changes.
        final showDivider = index == 0 ||
            !_isSameDay(messages[index - 1].timestamp, message.timestamp);

        return Column(
          children: [
            if (showDivider) _DateDivider(date: message.timestamp),
            _MessageBubble(
              message: message,
              isMe: isMe,
              isDriverMode: isDriverMode,
            ),
          ],
        );
      },
    );
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

// ══════════════════════════════════════════════════════════════════════════════
// MESSAGE BUBBLE
// ══════════════════════════════════════════════════════════════════════════════

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final bool isDriverMode;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    this.isDriverMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final myColor = _chatAccent(context, isDriverMode);

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.74,
        ),
        decoration: BoxDecoration(
          color: isMe ? myColor : p.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMe ? 18 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 18),
          ),
          border: isMe ? null : Border.all(color: p.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? 0.22 : 0.05),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              message.text,
              style: AppTextStyles.body(
                size: 14,
                color: isMe ? Colors.white : p.textPrimary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DateFormat('h:mm a').format(message.timestamp),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: isMe ? Colors.white.withValues(alpha: 0.72) : p.textMuted,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 4),
                  // One grey tick = sent; two blue ticks = read by the
                  // recipient (their ChatCubit flips `isRead` on open).
                  // Driver bubbles are green, so a deep blue keeps the
                  // read ticks visibly blue instead of the old white.
                  Icon(
                    message.isRead ? Icons.done_all : Icons.done,
                    size: isDriverMode ? 15 : 13,
                    color: message.isRead
                        ? (isDriverMode ? const Color(0xFF1E40AF) : Colors.lightBlueAccent)
                        : Colors.white.withValues(alpha: 0.65),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// DATE DIVIDER
// ══════════════════════════════════════════════════════════════════════════════

class _DateDivider extends StatelessWidget {
  final DateTime date;
  const _DateDivider({required this.date});

  String _label() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    if (d == today) return 'Today';
    if (d == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return DateFormat('MMM d, yyyy').format(date);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          const Expanded(child: Divider(color: Color(0xFFE5E7EB))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _label(),
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF9CA3AF),
                fontWeight: FontWeight.w500,
                letterSpacing: 0.3,
              ),
            ),
          ),
          const Expanded(child: Divider(color: Color(0xFFE5E7EB))),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// EMPTY STATE
// ══════════════════════════════════════════════════════════════════════════════

class _EmptyChat extends StatelessWidget {
  final String brokerName;
  final String receiverRole;
  final bool isDriverMode;

  const _EmptyChat({
    required this.brokerName,
    this.receiverRole = 'Broker',
    this.isDriverMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = _chatAccent(context, isDriverMode);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                size: 40,
                color: accent,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Start the conversation',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Send a message to $brokerName ($receiverRole)\nto communicate directly.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF6B7280),
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// INPUT BAR
// ══════════════════════════════════════════════════════════════════════════════

class _InputBar extends StatelessWidget {
  final TextEditingController controller;
  final bool canSend;
  final VoidCallback onSend;
  final bool isDriverMode;

  const _InputBar({
    required this.controller,
    required this.canSend,
    required this.onSend,
    this.isDriverMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return BlocBuilder<ChatCubit, ChatState>(
      builder: (context, state) {
        final sending = state is ChatLoaded && state.isSending;

        return Container(
          color: p.surface,
          padding: EdgeInsets.fromLTRB(
            12,
            10,
            12,
            10 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SafeArea(
            top: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Attachment button
                IconButton(
                  icon: Icon(Icons.attach_file_rounded, color: p.textMuted),
                  onPressed: () {
                    // TODO: handle file/image attachment
                  },
                  tooltip: 'Attach file',
                ),

                // Text field
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.chip,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: p.border),
                    ),
                    child: TextField(
                      controller: controller,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      style: AppTextStyles.body(size: 14, color: p.textPrimary),
                      decoration: InputDecoration(
                        filled: false,
                        hintText: 'Write a message…',
                        hintStyle: AppTextStyles.body(size: 13.5, color: p.textMuted),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onSubmitted: (_) => onSend(),
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                // Send button
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: canSend
                        ? _chatAccent(context, isDriverMode)
                        : p.chip,
                    shape: BoxShape.circle,
                  ),
                  child: sending
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.send_rounded,
                            size: 20,
                            color: canSend ? Colors.white : p.textMuted,
                          ),
                          onPressed: canSend ? onSend : null,
                          tooltip: 'Send',
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// BROKER AVATAR WIDGET (reusable)
// ══════════════════════════════════════════════════════════════════════════════

class _BrokerAvatar extends StatelessWidget {
  final String? avatarUrl;
  final String name;
  final double radius;
  final bool isDriverMode;

  const _BrokerAvatar({
    required this.name,
    this.avatarUrl,
    this.radius = 20,
    this.isDriverMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = _chatAccent(context, isDriverMode);
    final bg = isDriverMode
        ? Appcolors.tertiaryGreen.withValues(alpha: 0.14)
        : (_BrokerAccentScope.of(context)
            ? Appcolors.secondaryPurple.withValues(alpha: 0.14)
            : const Color(0xFFE0E7FF));
    if (avatarUrl != null && avatarUrl!.isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: CachedNetworkImageProvider(avatarUrl!),
        backgroundColor: bg,
      );
    }
    // Initials fallback
    final initials = name.trim().split(' ').take(2).map((w) => w[0]).join();
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        initials.toUpperCase(),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );
  }
}
