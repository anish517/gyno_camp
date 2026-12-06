import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

import '../../bin/claude_proxy.dart';
import '../../bin/gemini_proxy.dart';

http.Response _claudeOk(String text, {String stopReason = 'end_turn'}) =>
    http.Response(
      jsonEncode({
        'id': 'msg_test_1',
        'type': 'message',
        'role': 'assistant',
        'stop_reason': stopReason,
        'content': [
          {'type': 'text', 'text': text},
        ],
      }),
      200,
    );

http.Response _geminiOk(String text) => http.Response(
  jsonEncode({
    'candidates': [
      {
        'content': {
          'parts': [
            {'text': text},
          ],
        },
      },
    ],
  }),
  200,
);

ClaudeProxy _claudeProxy(
  http.Client client, {
  String? key = 'sk-ant-test-secret-key',
  List<String>? models,
  Duration requestTimeout = const Duration(seconds: 30),
  Duration totalDeadline = const Duration(seconds: 45),
}) => ClaudeProxy(
  client: client,
  apiKeyProvider: () => key,
  models: models ?? const ['claude-model-a', 'claude-model-b'],
  requestTimeout: requestTimeout,
  totalDeadline: totalDeadline,
  retryDelay: (_) => Duration.zero,
);

String _buildOversizedNoisyJpegBase64() {
  // Overlapping rectangles on a 2100x2100 canvas at quality 99 stay well below
  // maxImageBase64Chars (8 MB) while reliably shrinking when resized to <= 2000px.
  final image = img.Image(width: 2100, height: 2100);
  img.fill(image, color: img.ColorRgb8(245, 240, 220));
  final rng = Random(42);
  for (var i = 0; i < 400; i++) {
    final x1 = rng.nextInt(1900);
    final y1 = rng.nextInt(1900);
    final w = 40 + rng.nextInt(200);
    final h = 40 + rng.nextInt(200);
    img.fillRect(
      image,
      x1: x1,
      y1: y1,
      x2: x1 + w,
      y2: y1 + h,
      color: img.ColorRgb8(
        rng.nextInt(255),
        rng.nextInt(255),
        rng.nextInt(255),
      ),
    );
  }
  return base64Encode(img.encodeJpg(image, quality: 99));
}

void main() {
  group('ClaudeProxy', () {
    test(
      'reports not configured and refuses upstream call without API key',
      () async {
        var called = false;
        final proxy = _claudeProxy(
          MockClient((_) async {
            called = true;
            return _claudeOk('{}');
          }),
          key: '   ',
        );

        expect(proxy.isConfigured, isFalse);
        await expectLater(
          proxy.extractText(
            imageBase64: 'AAAA',
            mimeType: 'image/jpeg',
            pageNumber: 1,
          ),
          throwsA(
            isA<GeminiProxyException>()
                .having((e) => e.statusCode, 'statusCode', 503)
                .having((e) => e.code, 'code', 'OCR_NOT_CONFIGURED'),
          ),
        );
        expect(called, isFalse);
      },
    );

    test('fails fast without network call when key is an apikey_ Key ID instead of sk-ant- secret', () async {
      var called = false;
      final proxy = _claudeProxy(
        MockClient((_) async {
          called = true;
          return _claudeOk('{}');
        }),
        key: 'apikey_01ExampleKeyIdNotSecret',
      );

      await expectLater(
        proxy.extractText(
          imageBase64: 'AAAA',
          mimeType: 'image/jpeg',
          pageNumber: 1,
        ),
        throwsA(
          isA<GeminiProxyException>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.code, 'code', 'OCR_UPSTREAM'),
        ),
      );
      expect(called, isFalse);
    });

    test(
      'validates mimeType, pageNumber, and imageBase64 before calling upstream',
      () async {
        var called = false;
        final proxy = _claudeProxy(
          MockClient((_) async {
            called = true;
            return _claudeOk('{}');
          }),
        );

        Future<void> expectStatus(
          Future<String> future,
          int status,
          String code,
        ) => expectLater(
          future,
          throwsA(
            isA<GeminiProxyException>()
                .having((e) => e.statusCode, 'statusCode', status)
                .having((e) => e.code, 'code', code),
          ),
        );

        await expectStatus(
          proxy.extractText(
            imageBase64: 'AAAA',
            mimeType: 'text/plain',
            pageNumber: 1,
          ),
          400,
          'BAD_MIME',
        );
        await expectStatus(
          proxy.extractText(
            imageBase64: 'AAAA',
            mimeType: 'image/jpeg',
            pageNumber: 3,
          ),
          400,
          'BAD_PAGE',
        );
        await expectStatus(
          proxy.extractText(
            imageBase64: '',
            mimeType: 'image/jpeg',
            pageNumber: 1,
          ),
          413,
          'BAD_IMAGE',
        );
        await expectStatus(
          proxy.extractText(
            imageBase64: 'A' * (GeminiProxy.maxImageBase64Chars + 1),
            mimeType: 'image/jpeg',
            pageNumber: 1,
          ),
          413,
          'BAD_IMAGE',
        );
        expect(called, isFalse);
      },
    );

    test('sends Anthropic headers, image block, shared prompt, and structured json_schema', () async {
      late http.Request captured;
      final proxy = _claudeProxy(
        MockClient((req) async {
          captured = req;
          return _claudeOk('{"detectedPage":1,"pageNumber":1}');
        }),
      );

      final res = await proxy.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/png',
        pageNumber: 1,
      );

      expect(res.text, '{"detectedPage":1,"pageNumber":1}');
      expect(res.provider, 'claude');
      expect(res.model, 'claude-model-a');
      expect(res.usedFallback, isFalse);

      expect(captured.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(captured.headers['x-api-key'], 'sk-ant-test-secret-key');
      expect(
        captured.headers['anthropic-version'],
        ClaudeProxy.anthropicVersion,
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['model'], 'claude-model-a');
      expect(body['output_config']['format']['type'], 'json_schema');
      expect(
        body['output_config']['format']['schema']['additionalProperties'],
        isFalse,
      );
      expect(
        (body['output_config']['format']['schema']['required'] as List),
        contains('uncertainFields'),
      );

      final content = body['messages'][0]['content'] as List<dynamic>;
      expect(content[0]['type'], 'image');
      expect(content[0]['source']['media_type'], 'image/png');
      expect(content[0]['source']['data'], 'AAAA');
      expect(content[1]['type'], 'text');
      expect(
        content[1]['text'],
        GeminiProxy(apiKeyProvider: () => null).buildPrompt(1),
      );
    });

    test(
      'uses active Claude Sonnet 5.5 -> Haiku 5.5 default chain and 45s budget',
      () {
        final proxy = ClaudeProxy(
          client: MockClient((_) async => _claudeOk('{}')),
          apiKeyProvider: () => 'sk-ant-key',
        );
        expect(ClaudeProxy.defaultModels, [
          'claude-sonnet-5-5',
          'claude-haiku-5-5',
        ]);
        expect(proxy.models, ['claude-sonnet-5-5', 'claude-haiku-5-5']);
        expect(proxy.requestTimeout, const Duration(seconds: 30));
        expect(proxy.totalDeadline, const Duration(seconds: 45));
      },
    );

    test('gracefully drops output_config and retries same model when schema is rejected', () async {
      final seenSchemas = <bool>[];
      final seenModels = <String>[];
      final proxy = _claudeProxy(
        MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          seenModels.add(body['model'] as String);
          final hasSchema = body.containsKey('output_config');
          seenSchemas.add(hasSchema);
          if (hasSchema) {
            return http.Response(
              '{"error":{"message":"output_config json_schema not supported"}}',
              400,
            );
          }
          return _claudeOk('```json\n{"detectedPage":2}\n```');
        }),
      );

      final text = await proxy.extractText(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 2,
      );
      expect(text, '{"detectedPage":2}');
      expect(seenModels, ['claude-model-a', 'claude-model-a']);
      expect(seenSchemas, [true, false]);
    });

    test(
      'auto-resizes image server-side once when Anthropic rejects payload size',
      () async {
        final largeBase64 = _buildOversizedNoisyJpegBase64();
        final payloadLengths = <int>[];
        final proxy = _claudeProxy(
          MockClient((req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final data =
                body['messages'][0]['content'][0]['source']['data'] as String;
            payloadLengths.add(data.length);
            if (payloadLengths.length == 1) {
              return http.Response(
                '{"error":{"message":"image exceeds 5 MB maximum"}}',
                413,
              );
            }
            final resizedBytes = base64Decode(data);
            final decoded = img.decodeImage(resizedBytes);
            expect(decoded, isNotNull);
            expect(decoded!.width <= 2000 && decoded.height <= 2000, isTrue);
            return _claudeOk('{"detectedPage":1}');
          }),
        );

        final text = await proxy.extractText(
          imageBase64: largeBase64,
          mimeType: 'image/jpeg',
          pageNumber: 1,
        );
        expect(text, '{"detectedPage":1}');
        expect(payloadLengths.length, 2);
        expect(payloadLengths[1], lessThan(payloadLengths[0]));
      },
    );

    test(
      'retries max_tokens or malformed JSON and fails over to next model',
      () async {
        final calls = <String>[];
        final proxy = _claudeProxy(
          MockClient((req) async {
            final model =
                (jsonDecode(req.body) as Map<String, dynamic>)['model']
                    as String;
            calls.add(model);
            if (model == 'claude-model-a') {
              return _claudeOk('{"detectedPage":1', stopReason: 'max_tokens');
            }
            return _claudeOk('{"detectedPage":1,"pageNumber":1}');
          }),
        );

        final res = await proxy.extractTextWithMeta(
          imageBase64: 'AAAA',
          mimeType: 'image/jpeg',
          pageNumber: 1,
        );
        expect(res.text, '{"detectedPage":1,"pageNumber":1}');
        expect(res.model, 'claude-model-b');
        expect(calls.where((m) => m == 'claude-model-a').length, 2);
        expect(calls.where((m) => m == 'claude-model-b').length, 1);
      },
    );

    test('retries 429/529, fails over immediately on 404, and maps persistent busy to 503', () async {
      final visited = <String>[];
      final proxy = _claudeProxy(
        MockClient((req) async {
          final model =
              (jsonDecode(req.body) as Map<String, dynamic>)['model'] as String;
          visited.add(model);
          if (model == 'claude-model-a') {
            return http.Response('not_found_error', 404);
          }
          return http.Response('overloaded_error', 529);
        }),
      );

      await expectLater(
        proxy.extractText(
          imageBase64: 'AAAA',
          mimeType: 'image/jpeg',
          pageNumber: 1,
        ),
        throwsA(
          isA<GeminiProxyException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having((e) => e.code, 'code', 'OCR_BUSY'),
        ),
      );
      expect(visited.where((m) => m == 'claude-model-a').length, 1);
      expect(visited.where((m) => m == 'claude-model-b').length, 2);
    });

    test(
      '401 fails fast without trying second model and never leaks API key',
      () async {
        final visited = <String>[];
        final proxy = _claudeProxy(
          MockClient((req) async {
            final model =
                (jsonDecode(req.body) as Map<String, dynamic>)['model']
                    as String;
            visited.add(model);
            return http.Response(
              'invalid x-api-key sk-ant-test-secret-key',
              401,
            );
          }),
        );

        try {
          await proxy.extractText(
            imageBase64: 'AAAA',
            mimeType: 'image/jpeg',
            pageNumber: 1,
          );
          fail('expected GeminiProxyException');
        } on GeminiProxyException catch (e) {
          expect(e.statusCode, 502);
          expect(e.code, 'OCR_UPSTREAM');
          expect(e.message, isNot(contains('sk-ant-test-secret-key')));
          expect(e.toString(), isNot(contains('sk-ant-test-secret-key')));
        }
        expect(visited, ['claude-model-a']);
      },
    );

    test('maps persistent upstream timeouts to 504 OCR_TIMEOUT', () async {
      final proxy = _claudeProxy(
        MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          return _claudeOk('{}');
        }),
        requestTimeout: const Duration(milliseconds: 15),
        totalDeadline: const Duration(milliseconds: 35),
      );

      await expectLater(
        proxy.extractText(
          imageBase64: 'AAAA',
          mimeType: 'image/jpeg',
          pageNumber: 1,
        ),
        throwsA(
          isA<GeminiProxyException>()
              .having((e) => e.statusCode, 'statusCode', 504)
              .having((e) => e.code, 'code', 'OCR_TIMEOUT'),
        ),
      );
    });
  });

  group('OcrProviderRouter', () {
    test('parses OCR_PROVIDER env strings with safe gemini default', () {
      expect(OcrProviderRouter.parse(null), OcrProvider.gemini);
      expect(OcrProviderRouter.parse(''), OcrProvider.gemini);
      expect(OcrProviderRouter.parse('gemini'), OcrProvider.gemini);
      expect(OcrProviderRouter.parse('unknown'), OcrProvider.gemini);
      expect(OcrProviderRouter.parse('claude'), OcrProvider.claude);
      expect(
        OcrProviderRouter.parse('claude_then_gemini'),
        OcrProvider.claudeThenGemini,
      );
      expect(
        OcrProviderRouter.parse('claude-gemini'),
        OcrProvider.claudeThenGemini,
      );
    });

    test('gemini mode calls only GeminiProxy', () async {
      var claudeCalls = 0;
      var geminiCalls = 0;
      final router = OcrProviderRouter(
        provider: OcrProvider.gemini,
        claude: _claudeProxy(
          MockClient((_) async {
            claudeCalls++;
            return _claudeOk('{"from":"claude"}');
          }),
        ),
        gemini: GeminiProxy(
          client: MockClient((_) async {
            geminiCalls++;
            return _geminiOk('{"from":"gemini"}');
          }),
          apiKeyProvider: () => 'GEMINI_KEY',
          models: const ['g-model'],
          retryDelay: (_) => Duration.zero,
        ),
      );

      final res = await router.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 1,
      );
      expect(res.text, '{"from":"gemini"}');
      expect(res.provider, 'gemini');
      expect(res.model, 'g-model');
      expect(res.mode, 'highRes+thinking');
      expect(res.usedFallback, isFalse);
      expect(claudeCalls, 0);
      expect(geminiCalls, 1);
    });

    test(
      'claude mode calls only ClaudeProxy and never falls back to Gemini',
      () async {
        var geminiCalls = 0;
        final router = OcrProviderRouter(
          provider: OcrProvider.claude,
          claude: _claudeProxy(
            MockClient((_) async => http.Response('busy', 529)),
          ),
          gemini: GeminiProxy(
            client: MockClient((_) async {
              geminiCalls++;
              return _geminiOk('{"from":"gemini"}');
            }),
            apiKeyProvider: () => 'GEMINI_KEY',
            models: const ['g-model'],
            retryDelay: (_) => Duration.zero,
          ),
        );

        await expectLater(
          router.extractTextWithMeta(
            imageBase64: 'AAAA',
            mimeType: 'image/jpeg',
            pageNumber: 1,
          ),
          throwsA(
            isA<GeminiProxyException>().having(
              (e) => e.code,
              'code',
              'OCR_BUSY',
            ),
          ),
        );
        expect(geminiCalls, 0);
      },
    );

    test('claude_then_gemini prefers Claude and falls back to capped geminiFallback on upstream failure', () async {
      var primaryGeminiCalls = 0;
      var fallbackGeminiCalls = 0;
      var failClaude = false;

      final router = OcrProviderRouter(
        provider: OcrProvider.claudeThenGemini,
        claude: _claudeProxy(
          MockClient((_) async {
            if (failClaude) return http.Response('overloaded', 529);
            return _claudeOk('{"from":"claude"}');
          }),
        ),
        gemini: GeminiProxy(
          client: MockClient((_) async {
            primaryGeminiCalls++;
            return _geminiOk('{"from":"gemini-primary"}');
          }),
          apiKeyProvider: () => 'GEMINI_KEY',
          models: const ['g-model'],
          retryDelay: (_) => Duration.zero,
        ),
        geminiFallback: GeminiProxy(
          client: MockClient((_) async {
            fallbackGeminiCalls++;
            return _geminiOk('{"from":"gemini-fallback"}');
          }),
          apiKeyProvider: () => 'GEMINI_KEY',
          models: const ['g-model'],
          totalDeadline: const Duration(seconds: 50),
          retryDelay: (_) => Duration.zero,
        ),
      );

      final okClaude = await router.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 1,
      );
      expect(okClaude.text, '{"from":"claude"}');
      expect(okClaude.provider, 'claude');
      expect(okClaude.usedFallback, isFalse);
      expect(primaryGeminiCalls, 0);
      expect(fallbackGeminiCalls, 0);

      failClaude = true;
      final fallbackRes = await router.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 1,
      );
      expect(fallbackRes.text, '{"from":"gemini-fallback"}');
      expect(fallbackRes.provider, 'gemini');
      expect(fallbackRes.model, 'g-model');
      expect(fallbackRes.mode, 'highRes+thinking');
      expect(fallbackRes.usedFallback, isTrue);
      expect(primaryGeminiCalls, 0);
      expect(fallbackGeminiCalls, 1);
    });

    test('claude_then_gemini falls back cleanly when Claude key is an apikey_ ID and never falls back on BAD_MIME', () async {
      var fallbackGeminiCalls = 0;
      final router = OcrProviderRouter(
        provider: OcrProvider.claudeThenGemini,
        claude: _claudeProxy(
          MockClient((_) async => _claudeOk('{}')),
          key: 'apikey_01ExampleKeyIdNotSecret',
        ),
        gemini: GeminiProxy(
          client: MockClient((_) async => _geminiOk('{}')),
          apiKeyProvider: () => 'GEMINI_KEY',
          models: const ['g-model'],
          retryDelay: (_) => Duration.zero,
        ),
        geminiFallback: GeminiProxy(
          client: MockClient((_) async {
            fallbackGeminiCalls++;
            return _geminiOk('{"from":"gemini-fallback"}');
          }),
          apiKeyProvider: () => 'GEMINI_KEY',
          models: const ['g-model'],
          retryDelay: (_) => Duration.zero,
        ),
      );

      final res = await router.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 1,
      );
      expect(res.provider, 'gemini');
      expect(res.usedFallback, isTrue);
      expect(fallbackGeminiCalls, 1);

      // BAD_MIME must propagate immediately without hitting fallback Gemini.
      await expectLater(
        router.extractTextWithMeta(
          imageBase64: 'AAAA',
          mimeType: 'application/pdf',
          pageNumber: 1,
        ),
        throwsA(
          isA<GeminiProxyException>().having((e) => e.code, 'code', 'BAD_MIME'),
        ),
      );
      expect(fallbackGeminiCalls, 1);
    });

    test('ClaudeProxy supports optional extended thinking and gracefully drops it on 400 rejection', () async {
      final seenPayloads = <Map<String, dynamic>>[];
      final proxy = ClaudeProxy(
        client: MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          seenPayloads.add(body);
          if (body.containsKey('thinking')) {
            return http.Response(
              '{"error":{"message":"thinking budget_tokens unsupported"}}',
              400,
            );
          }
          return _claudeOk('{"detectedPage":2,"uncertainFields":[]}');
        }),
        apiKeyProvider: () => 'sk-ant-test-secret-key',
        models: const ['claude-model-a'],
        thinkingBudgetTokens: 2048,
        retryDelay: (_) => Duration.zero,
      );

      final res = await proxy.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 2,
      );
      expect(res.model, 'claude-model-a');
      expect(res.mode, 'schema');
      expect(seenPayloads.length, 2);
      expect(seenPayloads[0]['thinking'], {
        'type': 'enabled',
        'budget_tokens': 2048,
      });
      expect(seenPayloads[0].containsKey('temperature'), isFalse);
      expect(seenPayloads[1].containsKey('thinking'), isFalse);
      expect(seenPayloads[1].containsKey('temperature'), isFalse);
    });
  });
}
