import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerowaste_grocer/core/config/app_config.dart';
import 'package:zerowaste_grocer/core/mock/mock_database.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/core/network/dio_client.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/presentation/auth_providers.dart';
import 'package:zerowaste_grocer/features/messaging/data/repositories/remote_messaging_repository.dart';
import 'package:zerowaste_grocer/features/messaging/domain/models/chat_models.dart';
import 'package:zerowaste_grocer/features/messaging/presentation/screens/chat_thread_screen.dart';
import 'package:zerowaste_grocer/features/messaging/presentation/screens/inbox_screen.dart';
import 'package:zerowaste_grocer/main.dart';

import 'support/mock_provider_overrides.dart';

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

  tearDown(() {
    MockDatabase.instance.resetMessaging();
    MockDatabase.instance.clearCurrentUser();
  });

  group('Group 3: Two-Way Messaging, Managers Group & RBAC', () {
    testWidgets('Store Manager sees Managers Group and DMs, Clerk is excluded from Managers Group', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockRepositoryOverrides,
            currentUserProvider.overrideWith((ref) => manager1),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar Broadcast icon replaced with Messages button
      expect(find.byTooltip('Broadcasts'), findsNothing);
      expect(find.byTooltip('Messages'), findsOneWidget);

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      expect(find.byType(InboxScreen), findsOneWidget);
      expect(find.text('Managers Group'), findsOneWidget);
      expect(find.text('Enterprise Admin'), findsOneWidget);
      expect(find.text('Metro Downtown Clerk'), findsOneWidget);
    });

    testWidgets('Clerk accesses Inbox, chats 1-to-1 with Manager, and receives simulated mock reply', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => clerk1),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      // Clerk must NOT see Managers Group or Enterprise Admin in Inbox
      expect(find.text('Managers Group'), findsNothing);
      expect(find.text('Enterprise Admin'), findsNothing);
      expect(find.text('Metro Downtown Manager'), findsOneWidget);

      // Verify New Chat contact picker only lists Store #1 Manager
      await tester.tap(find.text('New Chat'));
      await tester.pumpAndSettle();
      expect(find.text('Start Direct Conversation'), findsOneWidget);
      expect(find.text('Metro Downtown Manager'), findsWidgets);
      expect(find.text('Enterprise Admin'), findsNothing);
      expect(find.text('Suburban Supercenter Manager'), findsNothing);

      // Tap Store #1 Manager contact to open 1-to-1 chat
      await tester.tap(find.text('Metro Downtown Manager').last);
      await tester.pumpAndSettle();

      expect(find.byType(ChatThreadScreen), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        'Dock A milk batch temperatures logged at 3C.',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('Dock A milk batch temperatures logged at 3C.'),
        findsOneWidget,
      );

      // Wait for simulated incoming reply from Manager in mock mode
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Got it, thanks!'),
        findsOneWidget,
      );
    });

    testWidgets('Enterprise Admin posts Managers Circular from Branches screen into Managers Group', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(useMockData: true)),
            currentUserProvider.overrideWith((ref) => adminUser),
          ],
          child: const ZeroWasteGrocerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Stores'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Post Managers Circular'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).first,
        'All branches: prioritize avocado markdowns before 4 PM.',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Post Circular'));
      await tester.pumpAndSettle();

      expect(find.text('Circular posted to Managers Group!'), findsOneWidget);

      await tester.tap(find.byTooltip('Messages'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Managers Group'));
      await tester.pumpAndSettle();

      expect(
        find.text('All branches: prioritize avocado markdowns before 4 PM.'),
        findsOneWidget,
      );
      expect(find.text('OFFICIAL CIRCULAR'), findsWidgets);
    });

    test('MockDatabase & RemoteMessagingRepository strictly enforce 403 messaging RBAC', () async {
      final db = MockDatabase.instance;

      // Clerk cannot open Managers Group, DM Admin, or DM Store #2 Manager
      expect(
        () => db.getThreadMessages(1, user: clerk1),
        throwsA(isA<BranchForbiddenException>()),
      );
      expect(
        () => db.getOrCreateDirectThread('USR-000', user: clerk1),
        throwsA(isA<BranchForbiddenException>()),
      );
      expect(
        () => db.getOrCreateDirectThread('USR-201', user: clerk1),
        throwsA(isA<BranchForbiddenException>()),
      );
      // Store Manager cannot spoof circular flag in Managers Group
      expect(
        () => db.sendChatMessage(
          1,
          body: 'Unauthorized circular',
          isCircular: true,
          user: manager1,
        ),
        throwsA(isA<BranchForbiddenException>()),
      );

      // Remote repository maps /messages endpoints and propagates 403 cleanly
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(currentUserProvider.notifier).state = clerk1;

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _FakeMessagingAdapter();
      final repo = RemoteMessagingRepository(dio: dio);

      final threads = await repo.getThreads(storeId: 1);
      expect(threads.length, 1);
      expect(threads.first.type, ChatThreadType.direct);

      final contacts = await repo.getContacts(storeId: 1);
      expect(contacts.single.role, 'manager');

      final sent = await repo.sendMessage(2, body: 'Hello Manager');
      expect(sent.body, 'Hello Manager');
      expect(sent.isMine, isTrue);

      await expectLater(
        () => repo.getMessages(1),
        throwsA(isA<BranchForbiddenException>()),
      );
      await expectLater(
        () => repo.getOrCreateDirectThread('USR-000'),
        throwsA(isA<BranchForbiddenException>()),
      );
    });
  });
}

class _FakeMessagingAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final bodyStr = options.data is Map ? jsonEncode(options.data) : '{}';
    final bodyMap = jsonDecode(bodyStr) as Map<String, dynamic>;

    if (path.endsWith('/messages/1') || bodyMap['recipient_user_id'] == 'USR-000') {
      return ResponseBody.fromString(
        jsonEncode({'detail': 'Access denied: unauthorized messaging target.'}),
        403,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/messages/threads') && options.method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': 2,
            'thread_type': 'DIRECT',
            'group_key': null,
            'title': 'Metro Downtown Manager',
            'subtitle': 'Manager • Metro Downtown Branch',
            'store_id': 1,
            'store_name': 'Metro Downtown Branch',
            'unread_count': 1,
            'last_message': 'Verify Dock A dairy expiry',
            'last_message_sender': 'Metro Downtown Manager',
            'last_message_at': '2026-11-29T12:00:00',
            'last_message_is_circular': false,
            'participants': [],
          }
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/messages/contacts')) {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'user_id': '101',
            'name': 'Metro Downtown Manager',
            'role': 'manager',
            'store_id': 1,
            'store_name': 'Metro Downtown Branch',
            'email': 'manager1@zerowaste.com',
          }
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    if (path.endsWith('/messages/2/send')) {
      return ResponseBody.fromString(
        jsonEncode({
          'id': 99,
          'thread_id': 2,
          'sender_id': '103',
          'sender_name': 'Metro Downtown Clerk',
          'sender_role': 'clerk',
          'body': bodyMap['body'],
          'is_circular': false,
          'created_at': '2026-11-29T12:05:00',
          'is_mine': true,
        }),
        201,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }

    return ResponseBody.fromString('{}', 404);
  }
}
