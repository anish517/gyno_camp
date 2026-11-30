import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:gyno_camp/core/services/http_central_api_service.dart';
import 'package:gyno_camp/core/services/sse_sync_service.dart';

void main() {
  group('SseSyncService Tests', () {
    test('connect establishes connection and triggers callback on sync_update', () async {
      final streamController = StreamController<List<int>>();
      final completer = Completer<Map<String, dynamic>>();

      final mockClient = MockClient.streaming((request, bodyStream) async {
        expect(request.url.path, '/api/events');
        expect(request.url.queryParameters['deviceId'], 'dev-test-1');
        expect(request.headers['Accept'], 'text/event-stream');

        return http.StreamedResponse(
          streamController.stream,
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });

      final apiService = HttpCentralApiService(
        baseUrl: 'http://localhost:8080',
        client: mockClient,
      );

      final sseService = SseSyncService(
        apiService: apiService,
        deviceId: 'dev-test-1',
        clientFactory: () => mockClient,
        onSyncEvent: (eventData) {
          if (!completer.isCompleted) {
            completer.complete(eventData);
          }
        },
      );

      await sseService.connect();
      expect(sseService.isConnected, isTrue);

      // Send a connected event
      streamController.add(utf8.encode('event: connected\ndata: {"status":"connected"}\n\n'));

      // Send a heartbeat event
      streamController.add(utf8.encode('event: heartbeat\ndata: {"time":"2026-09-23T00:00:00Z"}\n\n'));

      // Send a sync_update event
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"push","patients":1}\n\n'));

      final receivedData = await completer.future.timeout(const Duration(seconds: 3));
      expect(receivedData['action'], 'push');
      expect(receivedData['patients'], 1);

      sseService.dispose();
      await streamController.close();
      expect(sseService.isConnected, isFalse);
    });

    test('reconnect cleanly re-establishes stream without marking service disposed', () async {
      var connectionCount = 0;
      final controllers = <StreamController<List<int>>>[];

      http.Client buildClient() {
        return MockClient.streaming((request, bodyStream) async {
          connectionCount++;
          final sc = StreamController<List<int>>();
          controllers.add(sc);
          return http.StreamedResponse(sc.stream, 200);
        });
      }

      final apiService = HttpCentralApiService(baseUrl: 'http://localhost:8080');
      final sseService = SseSyncService(
        apiService: apiService,
        deviceId: 'dev-test-reconnect',
        clientFactory: buildClient,
      );

      await sseService.connect();
      expect(sseService.isConnected, isTrue);
      expect(connectionCount, 1);

      await sseService.reconnect();
      expect(sseService.isConnected, isTrue);
      expect(connectionCount, 2);

      sseService.dispose();
      for (final sc in controllers) {
        await sc.close();
      }
    });

    test('reconnect scheduled on non-200 server response', () async {
      final mockClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('Internal Server Error')),
          500,
        );
      });

      final apiService = HttpCentralApiService(
        baseUrl: 'http://localhost:8080',
        client: mockClient,
      );

      final sseService = SseSyncService(
        apiService: apiService,
        deviceId: 'dev-test-2',
        clientFactory: () => mockClient,
      );

      await sseService.connect();
      expect(sseService.isConnected, isFalse);

      sseService.dispose();
    });

    test('dispose cleans up timers and stream subscription', () async {
      final streamController = StreamController<List<int>>();

      final mockClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          streamController.stream,
          200,
        );
      });

      final apiService = HttpCentralApiService(
        baseUrl: 'http://localhost:8080',
        client: mockClient,
      );

      final sseService = SseSyncService(
        apiService: apiService,
        deviceId: 'dev-test-3',
        clientFactory: () => mockClient,
      );

      await sseService.connect();
      expect(sseService.isConnected, isTrue);

      sseService.dispose();
      expect(sseService.isConnected, isFalse);
      await streamController.close();
    });

    test('updateDeviceId updates query parameter and reconnects when connected', () async {
      final seenDeviceIds = <String>[];
      final controllers = <StreamController<List<int>>>[];

      http.Client buildClient() {
        return MockClient.streaming((request, bodyStream) async {
          seenDeviceIds.add(request.url.queryParameters['deviceId'] ?? '');
          final sc = StreamController<List<int>>();
          controllers.add(sc);
          return http.StreamedResponse(sc.stream, 200);
        });
      }

      final apiService = HttpCentralApiService(baseUrl: 'http://localhost:8080');
      final sseService = SseSyncService(
        apiService: apiService,
        deviceId: 'dev-local',
        clientFactory: buildClient,
      );

      await sseService.connect();
      expect(seenDeviceIds, ['dev-local']);

      sseService.updateDeviceId('dev-registered-01');
      await Future.delayed(const Duration(milliseconds: 50));

      expect(sseService.deviceId, 'dev-registered-01');
      expect(seenDeviceIds, ['dev-local', 'dev-registered-01']);

      sseService.dispose();
      for (final sc in controllers) {
        await sc.close();
      }
    });

    test('ignores device/user metadata events and empty push broadcasts', () async {
      final streamController = StreamController<List<int>>();
      final received = <Map<String, dynamic>>[];

      final mockClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(streamController.stream, 200);
      });

      final sseService = SseSyncService(
        apiService: HttpCentralApiService(baseUrl: 'http://localhost:8080', client: mockClient),
        deviceId: 'dev-test-filter',
        clientFactory: () => mockClient,
        onSyncEvent: received.add,
      );

      await sseService.connect();

      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"device_upsert","device_id":"dev-other","status":"APPROVED"}\n\n'));
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"device_approved","device_id":"dev-other"}\n\n'));
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"user_upsert","user_id":"usr-1"}\n\n'));
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"push","patients":0,"visits":0,"deleted_patients":0,"deleted_visits":0,"camps":0}\n\n'));
      await Future.delayed(const Duration(milliseconds: 80));

      expect(received, isEmpty);

      // Now send a real deletion notification — must fire immediately
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"patient_delete","patient_id":"pat-1"}\n\n'));
      await Future.delayed(const Duration(milliseconds: 80));

      expect(received.length, 1);
      expect(received.single['action'], 'patient_delete');

      sseService.dispose();
      await streamController.close();
    });

    test('coalesces rapid burst data SSE events into leading + one trailing pull', () async {
      final streamController = StreamController<List<int>>();
      final received = <Map<String, dynamic>>[];

      final mockClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(streamController.stream, 200);
      });

      final sseService = SseSyncService(
        apiService: HttpCentralApiService(baseUrl: 'http://localhost:8080', client: mockClient),
        deviceId: 'dev-test-coalesce',
        clientFactory: () => mockClient,
        onSyncEvent: received.add,
      );

      await sseService.connect();

      // Send 3 rapid real data pushes within milliseconds
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"push","patients":1,"seq":1}\n\n'));
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"push","patients":1,"seq":2}\n\n'));
      streamController.add(utf8.encode('event: sync_update\ndata: {"action":"push","patients":1,"seq":3}\n\n'));
      await Future.delayed(const Duration(milliseconds: 100));

      // Leading fired immediately; trailing waits for cooldown window
      expect(received.length, 1);
      expect(received.first['seq'], 1);

      // Clean dispose cancels trailing timer cleanly without firing after dispose
      sseService.dispose();
      await streamController.close();
      await Future.delayed(const Duration(milliseconds: 50));
      expect(received.length, 1);
    });
  });
}
