import 'dart:convert';

import 'package:chang_app/features/assistant/data/assistant_repository.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'LAN retry keeps message identity, authenticates and only appends chat',
    () async {
      const user = '11111111-1111-4111-8111-111111111111';
      const conversation = '22222222-2222-4222-8222-222222222222';
      const message = '33333333-3333-4333-8333-333333333333';
      final appended = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          Object? result;
          if (request.url.path == '/auth/v1/signup') {
            result = {
              'access_token': 'demo-access-token',
              'refresh_token': 'demo-refresh-token',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': user,
                'aud': 'authenticated',
                'is_anonymous': true,
                'app_metadata': <String, dynamic>{},
                'user_metadata': <String, dynamic>{},
                'created_at': '2026-12-04T00:00:00Z',
              },
            };
          } else {
            expect(request.method, 'POST');
            expect(
              request.url.path,
              '/rest/v1/rpc/append_assistant_user_message',
            );
            appended.add(jsonDecode(request.body) as Map<String, dynamic>);
            result = <String, dynamic>{};
          }
          return http.Response(
            jsonEncode(result),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      var attempts = 0;
      final local = MockClient((request) async {
        expect(
          request.url.toString(),
          'http://192.168.1.82:8080/assistant/replies',
        );
        expect(request.headers['Authorization'], 'Bearer demo-access-token');
        expect(jsonDecode(request.body), {
          'conversation_id': conversation,
          'message_id': message,
        });
        if (++attempts == 1) throw http.ClientException('Laptop unavailable');
        return http.Response(
          jsonEncode({
            'message': {
              'id': message,
              'conversation_id': conversation,
              'role': 'assistant',
              'content': 'Bạn muốn học lúc nào?',
              'created_at': '2026-12-04T10:00:00Z',
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      addTearDown(local.close);
      final repo = AssistantRepository(
        client,
        InboxRepository(client),
        localApiBaseUrl: 'http://192.168.1.82:8080',
        localHttpClient: local,
      );
      Future<AssistantMessage> send() => repo.send(
        conversationId: conversation,
        messageId: message,
        text: 'Giúp mình ôn TOEIC',
      );
      await expectLater(send(), throwsA(isA<AssistantException>()));
      expect((await send()).text, 'Bạn muốn học lúc nào?');
      expect(attempts, 2);
      expect(appended, hasLength(2));
      expect(appended[0], appended[1]);
      expect(appended.first['p_content'], 'Giúp mình ôn TOEIC');
    },
  );
}
