import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../bin/gemini_proxy.dart';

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

GeminiProxy _proxy(
  http.Client client, {
  String? key = 'SERVER_SIDE_KEY',
  List<String>? models,
}) =>
    GeminiProxy(
      client: client,
      apiKeyProvider: () => key,
      models: models ?? const ['model-a', 'model-b'],
      retryDelay: (_) => Duration.zero,
    );

void main() {
  group('OcrRateLimiter', () {
    test('blocks after the per-window limit and reports Retry-After', () {
      final limiter = OcrRateLimiter(maxPerWindow: 3, window: const Duration(minutes: 10), maxPerDay: 100);
      final t0 = DateTime(2026, 1, 1, 10);

      expect(limiter.tryAcquire('dev:1', now: t0), isNull);
      expect(limiter.tryAcquire('dev:1', now: t0.add(const Duration(seconds: 1))), isNull);
      expect(limiter.tryAcquire('dev:1', now: t0.add(const Duration(seconds: 2))), isNull);

      final wait = limiter.tryAcquire('dev:1', now: t0.add(const Duration(minutes: 1)));
      expect(wait, isNotNull);
      expect(wait!.inMinutes, inInclusiveRange(8, 9));

      // A different device is unaffected.
      expect(limiter.tryAcquire('dev:2', now: t0), isNull);
      // Once the window passes the device may proceed again.
      expect(limiter.tryAcquire('dev:1', now: t0.add(const Duration(minutes: 11))), isNull);
    });

    test('enforces the daily cap', () {
      final limiter = OcrRateLimiter(maxPerWindow: 1000, window: const Duration(minutes: 10), maxPerDay: 5);
      final t0 = DateTime(2026, 1, 1, 0);
      for (var i = 0; i < 5; i++) {
        expect(limiter.tryAcquire('dev:1', now: t0.add(Duration(hours: i))), isNull);
      }
      final wait = limiter.tryAcquire('dev:1', now: t0.add(const Duration(hours: 6)));
      expect(wait, isNotNull);
      expect(limiter.tryAcquire('dev:1', now: t0.add(const Duration(hours: 25))), isNull);
    });

    test('check does not record, record does', () {
      final limiter = OcrRateLimiter(maxPerWindow: 1, window: const Duration(minutes: 10), maxPerDay: 10);
      final t0 = DateTime(2026, 1, 1);
      expect(limiter.check('ip:1', now: t0), isNull);
      expect(limiter.check('ip:1', now: t0), isNull);
      limiter.record('ip:1', now: t0);
      expect(limiter.check('ip:1', now: t0.add(const Duration(seconds: 1))), isNotNull);
    });
  });

  group('GeminiProxy', () {
    test('reports not configured and refuses to call upstream without a key', () async {
      var called = false;
      final proxy = _proxy(MockClient((_) async {
        called = true;
        return _geminiOk('{}');
      }), key: '   ');

      expect(proxy.isConfigured, false);
      await expectLater(
        proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1),
        throwsA(isA<GeminiProxyException>()
            .having((e) => e.statusCode, 'status', 503)
            .having((e) => e.code, 'code', 'OCR_NOT_CONFIGURED')),
      );
      expect(called, false);
    });

    test('sends the server-held key and server-owned prompt upstream, returns model text', () async {
      late http.Request seen;
      final proxy = _proxy(MockClient((request) async {
        seen = request;
        return _geminiOk('{"pageNumber":2}');
      }));

      final text = await proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/png', pageNumber: 2);

      expect(text, '{"pageNumber":2}');
      expect(seen.url.host, 'generativelanguage.googleapis.com');
      expect(seen.url.path, contains('model-a'));
      expect(seen.headers['x-goog-api-key'], 'SERVER_SIDE_KEY');
      final body = jsonDecode(seen.body) as Map<String, dynamic>;
      final parts = (body['contents'] as List).first['parts'] as List;
      expect(parts[0]['text'], contains('Target Page: Page 2'));
      expect(parts[1]['inline_data']['mime_type'], 'image/png');
      expect(parts[1]['inline_data']['data'], 'AAAA');
      expect(body['generationConfig']['temperature'], 0.0);
      expect(body['generationConfig']['responseMimeType'], 'application/json');
      expect(body['generationConfig']['mediaResolution'], 'MEDIA_RESOLUTION_HIGH');
      expect(body['generationConfig']['maxOutputTokens'], 32768);
      expect(body['generationConfig']['thinkingConfig'], {'thinkingLevel': 'medium'});
    });

    test('retries and fails over when a model returns truncated MAX_TOKENS JSON at HTTP 200', () async {
      final calledModels = <String>[];
      final proxy = _proxy(MockClient((request) async {
        calledModels.add(request.url.path);
        if (request.url.path.contains('model-a')) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'finishReason': 'MAX_TOKENS',
                  'content': {
                    'parts': [
                      {'text': '{"detectedPage": 1, "demographics": {"firstName": "MAYA'},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return _geminiOk('{"detectedPage":1,"pageNumber":1}');
      }));

      final text = await proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1);
      expect(text, '{"detectedPage":1,"pageNumber":1}');
      expect(calledModels.where((p) => p.contains('model-a')).length, 2);
      expect(calledModels.where((p) => p.contains('model-b')).length, 1);
    });

    test('uses active Gemini 4 Hydrogen -> Gemini 3.8 Flash chain with zero deprecated 2.5 models', () {
      expect(
        GeminiProxy.defaultModels,
        equals([
          'gemini-4-hydrogen',
          'gemini-3.8-flash',
          'gemini-3.5-flash-lite',
          'gemini-flash-latest',
        ]),
      );
      expect(
        GeminiProxy.defaultModels.any((m) => m.startsWith('gemini-2.5')),
        isFalse,
      );
    });

    test('skips internal thought parts from Gemini 4 / 3.8 reasoning responses and returns clean JSON', () async {
      final proxy = _proxy(MockClient((_) async => http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'thought': true,
                        'text': 'Inspecting segmented boxes and crossed-out marital status checkbox...',
                      },
                      {
                        'text': '```json\n{"detectedPage":1,"pageNumber":1}\n```',
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          )));

      final text = await proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1);
      expect(text, '{"detectedPage":1,"pageNumber":1}');
    });

    test('retries transient 503 then fails over to the next model', () async {
      final urls = <String>[];
      final proxy = _proxy(MockClient((request) async {
        urls.add(request.url.path);
        if (request.url.path.contains('model-a')) {
          return http.Response('overloaded', 503);
        }
        return _geminiOk('{"ok":true}');
      }));

      final text = await proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1);

      expect(text, '{"ok":true}');
      expect(urls.where((u) => u.contains('model-a')).length, 2); // 2 attempts
      expect(urls.where((u) => u.contains('model-b')).length, 1);
    });

    test('maps persistent 429 to a generic busy error', () async {
      final proxy = _proxy(MockClient((_) async => http.Response('quota exceeded', 429)));
      await expectLater(
        proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1),
        throwsA(isA<GeminiProxyException>()
            .having((e) => e.statusCode, 'status', 503)
            .having((e) => e.code, 'code', 'OCR_BUSY')),
      );
    });

    test('never leaks upstream error body or the API key to callers', () async {
      final proxy = _proxy(MockClient((_) async => http.Response(
            'SECRET_UPSTREAM_BODY key=SERVER_SIDE_KEY API key not valid',
            400,
          )));

      try {
        await proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1);
        fail('expected GeminiProxyException');
      } on GeminiProxyException catch (e) {
        expect(e.statusCode, 502);
        expect(e.message, isNot(contains('SECRET_UPSTREAM_BODY')));
        expect(e.message, isNot(contains('SERVER_SIDE_KEY')));
        expect(e.toString(), isNot(contains('SERVER_SIDE_KEY')));
      }
    });

    test('network failure becomes a generic 502', () async {
      final proxy = _proxy(MockClient((_) async => throw http.ClientException('socket down')));
      await expectLater(
        proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1),
        throwsA(isA<GeminiProxyException>().having((e) => e.code, 'code', 'OCR_NETWORK')),
      );
    });

    test('rejects invalid input before calling upstream', () async {
      var called = false;
      final proxy = _proxy(MockClient((_) async {
        called = true;
        return _geminiOk('{}');
      }));

      Future<void> expectCode(Future<String> f, int status) => expectLater(
            f,
            throwsA(isA<GeminiProxyException>().having((e) => e.statusCode, 'status', status)),
          );

      await expectCode(proxy.extractText(imageBase64: 'AAAA', mimeType: 'text/html', pageNumber: 1), 400);
      await expectCode(proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 9), 400);
      await expectCode(proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: -1), 400);
      await expectCode(proxy.extractText(imageBase64: '', mimeType: 'image/jpeg', pageNumber: 1), 413);
      await expectCode(
        proxy.extractText(
          imageBase64: 'A' * (GeminiProxy.maxImageBase64Chars + 1),
          mimeType: 'image/jpeg',
          pageNumber: 1,
        ),
        413,
      );
      expect(called, false);
    });

    test('empty or malformed model output is a generic 502', () async {
      final proxy = _proxy(MockClient((_) async => http.Response(jsonEncode({'candidates': []}), 200)));
      await expectLater(
        proxy.extractText(imageBase64: 'AAAA', mimeType: 'image/jpeg', pageNumber: 1),
        throwsA(isA<GeminiProxyException>().having((e) => e.statusCode, 'status', 502)),
      );
    });

    test('prompt reflects auto-detect vs specific page', () {
      final proxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      expect(proxy.buildPrompt(0), contains('Target Page: Auto-detect'));
      expect(proxy.buildPrompt(0), contains('"pageNumber": 1 or 2'));
      expect(proxy.buildPrompt(1), contains('Target Page: Page 1'));
      expect(proxy.buildPrompt(1), contains('"pageNumber": 1,'));
    });

    test('prompt explicitly extracts Anamnesis Date independently from Intake Date', () {
      final proxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      for (final page in [0, 1]) {
        final prompt = proxy.buildPrompt(page);
        expect(prompt, contains('"Anamnesis Date:" -> anamnesisDate'));
        expect(prompt, contains('"anamnesisDate":'));
        expect(prompt, contains('do NOT copy Page 1 "Date / मिति" (intakeDate) into Station 1 "Anamnesis Date:"'));
      }
    });

    test('prompt enforces left-to-right POP box indexing and Station 6 clinical-note non-override', () {
      final proxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      for (final page in [0, 2]) {
        final prompt = proxy.buildPrompt(page);
        expect(prompt, contains('box 1 = stage 0, box 2 = stage 1'));
        expect(prompt, contains('STRICTLY to the stage label printed to its RIGHT'));
        expect(prompt, contains('No visible prolapse found.'));
      }
    });

    test('prompt enforces Section B vs Station 1 isolation and Page 2 empty anamnesis rule', () {
      final proxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      for (final page in [0, 1, 2]) {
        final prompt = proxy.buildPrompt(page);
        expect(prompt, contains('CRITICAL SECTION B vs STATION 1 ISOLATION RULES'));
        expect(prompt, contains('NEVER copy, mirror, or infer checked items from Section B'));
        expect(prompt, contains('PAGE 2 ISOLATION RULE (CRITICAL)'));
        expect(prompt, contains('NEVER emit empty placeholder objects'));
      }
    });

    test('Yellow Form JSON schema omits surgeryDone and surgeryType', () {
      final proxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      for (final page in [0, 1, 2]) {
        final prompt = proxy.buildPrompt(page);
        expect(prompt, isNot(contains('"surgeryDone"')));
        expect(prompt, isNot(contains('"surgeryType"')));
      }
    });

    test('fails over immediately on TimeoutException without retrying the slow model twice', () async {
      final called = <String>[];
      final proxy = GeminiProxy(
        client: MockClient((request) async {
          called.add(request.url.path);
          if (request.url.path.contains('model-a')) {
            throw TimeoutException('model-a stalled');
          }
          return _geminiOk('{"detectedPage":1,"pageNumber":1}');
        }),
        apiKeyProvider: () => 'SERVER_SIDE_KEY',
        models: const ['model-a', 'model-b'],
        retryDelay: (_) => Duration.zero,
      );

      final text = await proxy.extractText(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 1,
      );
      expect(text, '{"detectedPage":1,"pageNumber":1}');
      expect(called.where((p) => p.contains('model-a')).length, 1);
      expect(called.where((p) => p.contains('model-b')).length, 1);
    });

    test('maps persistent upstream timeouts to structured 504 OCR_TIMEOUT inside deadline budget', () async {
      final proxy = GeminiProxy(
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 80));
          return _geminiOk('{}');
        }),
        apiKeyProvider: () => 'SERVER_SIDE_KEY',
        models: const ['model-a', 'model-b', 'model-c'],
        requestTimeout: const Duration(milliseconds: 20),
        totalDeadline: const Duration(milliseconds: 45),
        retryDelay: (_) => Duration.zero,
      );

      expect(proxy.requestTimeout, const Duration(milliseconds: 20));
      final defaultProxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      expect(defaultProxy.requestTimeout, const Duration(seconds: 35));
      expect(defaultProxy.totalDeadline, const Duration(seconds: 95));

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

    test('extractTextWithMeta reports exact winning model and degraded mode', () async {
      var calls = 0;
      final proxy = _proxy(MockClient((req) async {
        calls++;
        if (calls == 1) {
          return http.Response('{"error":{"message":"thinkingConfig not supported"}}', 400);
        }
        return _geminiOk('{"detectedPage":1,"uncertainFields":[]}');
      }));

      final meta = await proxy.extractTextWithMeta(
        imageBase64: 'AAAA',
        mimeType: 'image/jpeg',
        pageNumber: 1,
      );
      expect(meta.model, 'model-a');
      expect(meta.mode, 'highRes');
      expect(meta.text, '{"detectedPage":1,"uncertainFields":[]}');
    });

    test('prompt aligns exact Section B printed labels, 3-col Station 4 order, open-top comb slots, and uncertainFields', () {
      final proxy = _proxy(MockClient((_) async => _geminiOk('{}')));
      final p1 = proxy.buildPrompt(1);
      final p2 = proxy.buildPrompt(2);

      expect(p1, contains('ACTIVE TARGET PAGE FOCUS: This upload is expected to be PAGE 1 (FRONT)'));
      expect(p2, contains('ACTIVE TARGET PAGE FOCUS: This upload is expected to be PAGE 2 (BACK)'));
      expect(p1, contains('"discharge and or itching (योनी स्राव / चिलाउने)"'));
      expect(p1, contains('"pain (तल्लो पेट / कम्मर दुखाई)"'));
      expect(p1, contains('"checkup (सामान्य जाँच)"'));
      expect(p1, contains('open-top ICR comb slots'));
      expect(p1, contains('7 single-row checkboxes: [ ] Koshi  [ ] Madhesh  [ ] Bagmati  [ ] Gandaki  [ ] Lumbini  [ ] Karnali  [ ] Sudurpashchim'));
      expect(p2, contains('Col 1: "atrophy vagina", "bacterial vaginosis"'));
      expect(p2, contains('Col 2: "cervical carcinoma", "condylomata"'));
      expect(p2, contains('Col 3: "stress incontinence", "urge incontinence"'));
      expect(p2, contains('"uncertainFields":'));
      expect(p2, contains('"weak, hypertonic"'));
    });
  });
}
