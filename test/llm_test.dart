import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/comparisons.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/thread.dart';
import 'package:turncast/model_config.dart';
import 'package:turncast/model_dialog.dart';
import 'package:turncast/remote.dart';

Json fixture() => <String, dynamic>{
  'id': 'test-1',
  'examples': [
    {'answer': '上一场景', 'next': '过去的输入', 'session': 'not-sent'},
  ],
  'prior': [
    {'user': '前文', 'assistant': '上次回复', 'session': 'not-sent'},
  ],
  'prompt': '当前请求',
  'answer': '当前回复',
  'actual': '不应发送的后续输入',
  'suggestion': '本地建议',
  'session': 'private-session',
  'cloud': '旧结果',
  'preference': 'cloud',
};
const finalText = '验证一下。';
const thought = '非正文';
final samples = <Wire, Json>{
  Wire.responses: {
    'status': 'completed',
    'output': [
      {'type': 'reasoning', 'summary': thought},
      {
        'type': 'message',
        'role': 'assistant',
        'content': [
          {'type': 'output_text', 'text': finalText},
        ],
      },
    ],
  },
  Wire.chat: {
    'choices': [
      {
        'message': {
          'role': 'assistant',
          'reasoning_content': thought,
          'content': finalText,
        },
        'finish_reason': 'stop',
      },
      {
        'message': {'role': 'assistant', 'content': 'another'},
      },
    ],
  },
  Wire.messages: {
    'content': [
      {'type': 'thinking', 'thinking': thought},
      {'type': 'text', 'text': '验证'},
      {'type': 'text', 'text': '一下。'},
    ],
    'stop_reason': 'end_turn',
  },
  Wire.gemini: {
    'candidates': [
      {
        'content': {
          'role': 'model',
          'parts': [
            {'thought': true, 'text': thought},
            {'text': finalText},
          ],
        },
        'finishReason': 'STOP',
      },
    ],
  },
  Wire.ollama: {
    'message': {'role': 'assistant', 'thinking': thought, 'content': finalText},
    'done': true,
  },
};

void main() {
  test(
    'Endpoint construction handles provider prefixes and complete endpoints',
    () {
      for (final provider in Provider.values.where(
        (p) => p != Provider.custom,
      )) {
        for (final wire in provider.protocols) {
          final c = provider.preset(wire);
          final url = c.endpoint;
          final direct = ModelConfig(provider, wire, '$url/', c.model);
          expect(direct.endpoint, url);
          expect(url.hasQuery, false);
          expect(url.scheme, c.local ? 'http' : 'https');
        }
      }
      expect(Provider.deepseek.preset().endpoint.path, '/responses');
      expect(
        Provider.deepseek.preset(Wire.messages).endpoint.path,
        '/anthropic/v1/messages',
      );
      expect(Provider.openai.preset().endpoint.path, '/v1/responses');
      expect(Provider.anthropic.preset().endpoint.path, '/v1/messages');
      expect(
        Provider.google.preset().endpoint.path,
        startsWith('/v1beta/models/'),
      );
      expect(Provider.ollama.preset().endpoint.path, '/api/chat');
      expect(Provider.kimi.preset().endpoint.path, '/v1/chat/completions');
      expect(
        Provider.qwen.preset().endpoint.path,
        '/compatible-mode/v1/chat/completions',
      );
      expect(
        Provider.glm.preset().endpoint.path,
        '/api/paas/v4/chat/completions',
      );
      expect(
        const ModelConfig(
          Provider.custom,
          Wire.chat,
          'https://host.example',
          'model',
        ).endpoint.path,
        '/v1/chat/completions',
      );
    },
  );
  test(
    'Only explicit provider origins receive official or cached credentials',
    () {
      final live = Provider.deepseek.preset();
      final access = ModelAccess(
        environment: {'DEEPSEEK_API_KEY': 'env-secret'},
      );
      expect(access.resolve(live), 'env-secret');
      access.remember(live, 'manual-key');
      expect(access.resolve(live), 'manual-key');
      expect(access.resolve(live, 'one-time'), 'one-time');
      for (final address in [
        'https://other.example/v1',
        'https://api.deepseek.com:4433',
        'https://api.deepseek.com/proxy',
        'https://api.deepseek.com.other.example',
      ]) {
        expect(
          access.resolve(
            ModelConfig(Provider.deepseek, Wire.responses, address, live.model),
          ),
          isEmpty,
        );
      }
      expect(access.resolve(Provider.openai.preset()), isEmpty);
      access.forget(live);
      expect(access.resolve(live), 'env-secret');
      for (final bad in [
        'http://other.example/v1',
        'https://key@server.example',
        'https://server.example/v1?key=secret',
        'file:///abc',
        'https://example.com/#key',
        'not an endpoint',
      ]) {
        expect(
          () => ModelConfig(Provider.custom, Wire.chat, bad, 'abc').endpoint,
          throwsFormatException,
        );
      }
      final settings = ModelSettings()
        ..choose(live)
        ..choose(Provider.ollama.preset());
      expect(settings.encode(), isNot(contains('secret')));
      expect(
        ModelSettings.load(settings.encode()).current.provider,
        Provider.ollama,
      );
      expect(
        ModelSettings.load(
          settings.encode(),
        ).forProvider(Provider.deepseek).model,
        'deepseek-flash',
      );
    },
  );
  test(
    'Previous-model comparisons and manual grades remain local, even on link replay',
    () {
      final row = fixture();
      final prompt = predictionPrompt(row);
      final d = <String, dynamic>{
        'links': [row],
      };
      expect(modelTitle(latestComparison(row)!), legacyTitle);
      saveComparison(row, Provider.anthropic.preset(), '新结果', 537);
      expect(priorComparisons(row).single['preference'], 'cloud');
      expect(row.containsKey('preference'), false);
      final again = fixture()
        ..remove('cloud')
        ..remove('preference');
      saveAnalysis(d, again);
      expect(latestComparison(again)!['provider'], 'Anthropic');
      expect(priorComparisons(again).single['text'], '旧结果');
      for (int i = 0; i < 10; i++) {
        saveComparison(again, Provider.ollama.preset(), 'result-$i', 17);
      }
      expect(priorComparisons(again), hasLength(5));
      expect(again['cloud'], 'result-9');
      expect(predictionPrompt(again), prompt);
      for (final sensitive in [
        'private-session',
        'not-sent',
        '旧结果',
        '本地建议',
        '不应发送的后续输入',
      ]) {
        expect(prompt, isNot(contains(sensitive)));
      }
    },
  );
  test(
    'Reject non-final, incomplete or missing answers without exposing server detail',
    () {
      for (final kind in Wire.values) {
        expect(() => parsePrediction(kind, {}), throwsA(isA<ModelFailure>()));
        expect(
          () => parsePrediction(kind, {'error': 'do not expose'}),
          throwsA(
            predicate(
              (e) => e is ModelFailure && !e.message.contains('expose'),
            ),
          ),
        );
      }
      expect(
        () => parsePrediction(Wire.responses, {
          'status': 'incomplete',
          'output_text': 'a',
        }),
        throwsA(isA<ModelFailure>()),
      );
      expect(
        parsePrediction(Wire.chat, {
          'choices': [
            {
              'message': {'content': '<think>hidden</think> ok'},
            },
          ],
        }),
        'ok',
      );
    },
  );
  for (final wire in Wire.values) {
    test('HTTP contract: ${wire.label}', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final prefix = wire == Wire.gemini
          ? 'v1beta'
          : wire == Wire.ollama
          ? 'api'
          : 'v1';
      final config = ModelConfig(
        Provider.custom,
        wire,
        'http://127.0.0.1:${server.port}/$prefix',
        'example-1',
      );
      final prompt = predictionPrompt(fixture());
      final request = requestPrediction(
        config,
        wire == Wire.ollama ? '' : 'test-key',
        prompt,
      );
      final inbound = await server.first;
      final payload =
          jsonDecode(await utf8.decoder.bind(inbound).join()) as Json;
      inbound.response.headers.contentType = ContentType.json;
      inbound.response.add(utf8.encode(jsonEncode(samples[wire])));
      await inbound.response.close();
      expect(await request, finalText);
      expect(inbound.method, 'POST');
      expect(inbound.uri.path, switch (wire) {
        Wire.responses => '/v1/responses',
        Wire.chat => '/v1/chat/completions',
        Wire.messages => '/v1/messages',
        Wire.gemini => '/v1beta/models/example-1:generateContent',
        Wire.ollama => '/api/chat',
      });
      expect(
        inbound.headers.value('authorization'),
        [Wire.responses, Wire.chat].contains(wire) ? 'Bearer test-key' : null,
      );
      expect(
        inbound.headers.value('x-goog-api-key'),
        wire == Wire.gemini ? 'test-key' : null,
      );
      expect(
        inbound.headers.value('x-api-key'),
        wire == Wire.messages ? 'test-key' : null,
      );
      expect(
        inbound.headers.value('anthropic-version'),
        wire == Wire.messages ? '2023-06-01' : null,
      );
      expect(jsonEncode(payload), isNot(contains('test-key')));
      final sent = switch (wire) {
        Wire.responses => payload['input'][0]['content'][0]['text'],
        Wire.gemini => payload['contents'][0]['parts'][0]['text'],
        _ => payload['messages'][0]['content'],
      };
      expect(sent, prompt);
      if (wire == Wire.messages) {
        expect(payload['max_tokens'], greaterThan(0));
      }
      if (wire != Wire.gemini) {
        expect(payload['model'], 'example-1');
        expect(payload['stream'], isFalse);
      }
    });
  }
  test(
    'No credential redirect, no raw error bodies, malformed data and timeouts fail closed',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      int count = 0;
      server.listen((q) async {
        count++;
        await q.drain<void>();
        if (q.uri.path.contains('stall')) return;
        if (q.uri.path.contains('redirect')) {
          q.response.statusCode = 307;
          q.response.headers.set(
            'Location',
            'http://127.0.0.1:${server.port}/wrong',
          );
        } else if (q.uri.path.contains('auth')) {
          q.response.statusCode = 401;
        }
        q.response.write('private text');
        await q.response.close();
      });
      for (final part in ['auth', 'redirect', 'bad', 'stall']) {
        final api = ModelConfig(
          Provider.custom,
          Wire.chat,
          'http://127.0.0.1:${server.port}/$part',
          'model',
        );
        final result = requestPrediction(
          api,
          'test-key',
          'please test',
          timeout: const Duration(milliseconds: 650),
        );
        await expectLater(
          result,
          throwsA(
            predicate(
              (e) =>
                  e is ModelFailure &&
                  !e.message.contains('private text') &&
                  !e.message.contains('test-key'),
            ),
          ),
        );
      }
      expect(count, 4);
    },
  );
}
