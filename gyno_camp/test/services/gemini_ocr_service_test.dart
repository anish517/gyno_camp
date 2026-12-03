import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:gyno_camp/core/constants/app_constants.dart';
import 'package:gyno_camp/core/services/gemini_ocr_service.dart';
import 'package:gyno_camp/models/ocr_scan_result_model.dart';
import 'package:gyno_camp/repositories/audit_repository.dart';
import 'package:gyno_camp/repositories/ocr_repository.dart';
import 'package:gyno_camp/repositories/patient_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gyno_camp/core/database/database_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final sampleImg = File('test_samples/sample_yellow_form_filled_page1.jpg');
    if (!sampleImg.existsSync()) {
      sampleImg.parent.createSync(recursive: true);
      sampleImg.writeAsBytesSync(base64Decode('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA='));
    }
  });

  /// Builds a client wired to a fake GynoCamp server (the proxy), never to Google.
  GeminiOcrService buildService(http.Client client) => GeminiOcrService(
        httpClient: client,
        baseUrl: 'http://test-server:8080',
        deviceFingerprint: 'TESTFINGERPRINT0123456789ABCDEF',
        deviceSecret: 'a' * 64,
      );

  /// Server proxy success envelope: the extracted JSON is returned as `text`.
  http.Response proxyOk(Map<String, dynamic> extracted) => http.Response(
        jsonEncode({'success': true, 'text': jsonEncode(extracted)}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  group('GeminiOcrService Unit Tests', () {
    test('parses mock Gemini multimodal JSON response correctly', () async {
      final mockJsonResponse = {
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'pageNumber': 1,
                    'demographics': {
                      'patientTokenId': 'GC-KTM01-2026-001',
                      'firstName': 'MAYA',
                      'surname': 'TAMANG',
                      'age': 44,
                      'maritalStatus': 'married',
                      'relativeName': 'SOM BAHADUR TAMANG',
                      'mobile': '9841987654',
                      'maritalAge': 18,
                      'contactPerson': 'BISHAL TAMANG',
                      'contactMobile': '9851234567',
                      'province': 'BAGMATI',
                      'district': 'KATHMANDU',
                      'municipality': 'BUDHANILKANTHA',
                      'ward': '04',
                      'reasonsForVisit': [
                        'Something Hanging Out / Prolapse (पाठेघर खस्ने)',
                        'Vaginal Discharge / Itching (स्राव / खटिरा)',
                        'Problems Passing Urine (पिसाब सम्बन्धी समस्या)',
                        'Menstrual Problem (महिनावारी सम्बन्धी समस्या)'
                      ],
                      'consentTreatment': true,
                      'consentStoreMedicalInfo': true
                    },
                    'obstetrics': {
                      'deliveries': 3,
                      'livingChildren': 3,
                      'abortions': 0,
                      'complaintsDuration': '> 1 year',
                      'clinicalComplaints': [
                        'Lower Abdominal Pain',
                        'White / Foul Discharge',
                        'Pelvic Heaviness',
                        'Mass Per Vagina'
                      ]
                    },
                    'popStaging': {
                      'uterusInside': false,
                      'pelvicFloorTone': 'hypertonic',
                      'anteriorStage': 2,
                      'middleStage': 3,
                      'posteriorStage': 1,
                      'highestPopStage': 3,
                      'cervixRemarks': 'Erosion, contact bleeding',
                      'vaginaRemarks': 'Mild atrophic vaginitis, discharge'
                    },
                    'vitals': {
                      'systolicBp': 130,
                      'diastolicBp': 85,
                      'pulseRate': 78,
                      'spo2': 98,
                      'bloodGlucose': 115,
                      'urineTest': 'Protein+, Glucose+',
                      'pregnancyTest': 'Negative'
                    },
                    'diagnoses': ['candid infection'],
                    'medications': ['metronidazol'],
                    'ringPessary': true,
                    'ringPessarySize': 65,
                    'surgeryDone': false,
                    'followUpNeeded': true,
                    'followUpDestination': 'GynaeSupport Nurse in 2 weeks',
                    'surgicalReferral': 'Scheer Memorial Hospital',
                    'clinicalNotes': 'Fitted size 65mm ring pessary. Review at health center in 2 weeks.',
                    'rawSummary': 'Maya Tamang, 44y, P3L3A0, POP Stage 3, Ring Pessary 65mm fitted'
                  })
                }
              ]
            }
          }
        ]
      };

      final mockClient = MockClient((request) async {
        // Must talk to OUR server proxy, never directly to Google.
        expect(request.url.toString(), 'http://test-server:8080/api/ocr/extract');
        expect(request.url.host, isNot(contains('googleapis')));
        expect(request.headers['Content-Type'], 'application/json');
        expect(request.headers['X-Device-Fingerprint'], 'TESTFINGERPRINT0123456789ABCDEF');
        expect(request.headers['X-Device-Secret'], 'a' * 64);
        // No provider key may ever be sent from the client.
        expect(request.headers.keys.map((k) => k.toLowerCase()), isNot(contains('x-goog-api-key')));
        expect(request.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));

        final bodyJson = jsonDecode(request.body) as Map<String, dynamic>;
        expect(bodyJson['imageBase64'], isNotEmpty);
        expect(bodyJson['mimeType'], anyOf('image/jpeg', 'image/png'));
        expect(bodyJson['pageNumber'], 1);
        // Prompt and model config are owned by the server, not the client.
        expect(bodyJson.containsKey('contents'), false);
        expect(bodyJson.containsKey('generationConfig'), false);

        final text = mockJsonResponse['candidates'] as List;
        final extractedText = ((text[0] as Map)['content'] as Map)['parts'][0]['text'] as String;
        return http.Response(
          jsonEncode({'success': true, 'text': extractedText}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = buildService(mockClient);

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      final result = await service.extractFromImage(sampleFile, pageNumber: 1);

      expect(result.ocrEngine, AppConstants.ocrEngineGeminiFlash);
      expect(result.pageNumber, 1);
      expect(result.isSimulated, false);
      // Demographics strictly matching Yellow Form Page 1
      expect(result.demographics['firstName'], 'MAYA');
      expect(result.demographics['surname'], 'TAMANG');
      expect(result.demographics['age'], 44);
      expect(result.demographics['maritalStatus'], 'married');
      expect(result.demographics['relativeName'], 'SOM BAHADUR TAMANG');
      expect(result.demographics['mobile'], '9841987654');
      expect(result.demographics['maritalAge'], 18);
      expect(result.demographics['contactPerson'], 'BISHAL TAMANG');
      expect(result.demographics['contactMobile'], '9851234567');
      expect(result.demographics['province'], 'Bagmati');
      expect(result.demographics['district'], 'Kathmandu');
      expect(result.demographics['municipality'], 'BUDHANILKANTHA');
      expect(result.demographics['ward'], '04');
      expect(result.demographics['reasonsForVisit'], contains('something hanging out'));
      expect(result.surgeryDone, false);
      expect(result.ringPessary, true);
      expect(result.ringPessarySize, 65);
      expect(result.demographics['consentTreatment'], true);
      expect(result.demographics['consentStoreMedicalInfo'], true);
      // Verify NO phantom fields
      expect(result.demographics.containsKey('casteEthnicity'), false);
      expect(result.demographics.containsKey('education'), false);
      expect(result.demographics.containsKey('occupation'), false);

      // Station 1: Obstetrics
      expect(result.obstetrics['deliveries'], 3);
      expect(result.obstetrics['livingChildren'], 3);
      expect(result.obstetrics['abortions'], 0);
      expect(result.obstetrics['complaintsDuration'], '> 1 year');
      expect(result.obstetrics['clinicalComplaints'], contains('Mass Per Vagina'));
      expect(result.obstetrics.containsKey('gravida'), false);

      // Station 2: POP Staging
      expect(result.popStaging['uterusInside'], false);
      expect(result.popStaging['pelvicFloorTone'], 'hypertonic');
      expect(result.popStaging['anteriorStage'], 2);
      expect(result.popStaging['middleStage'], 3);
      expect(result.popStaging['posteriorStage'], 1);
      expect(result.popStaging['highestPopStage'], 3);

      // Station 3: Vitals
      expect(result.vitals['systolicBp'], 130);
      expect(result.vitals['diastolicBp'], 85);
      expect(result.vitals['pulseRate'], 78);
      expect(result.vitals['spo2'], 98);
      expect(result.vitals['bloodGlucose'], 115);
      expect(result.vitals['urineTest'], contains('Protein+'));
      expect(result.vitals.containsKey('respiratoryRate'), false);
      expect(result.vitals.containsKey('temperature'), false);

      // Station 4: Diagnoses & Station 5: Meds
      expect(result.diagnoses, contains('candid infection'));
      expect(result.medications, contains('metronidazol'));
      expect(result.ringPessary, true);
      expect(result.ringPessarySize, 65);

      // Station 6: Referral
      expect(result.surgicalReferral, 'Scheer Memorial Hospital');
      expect(result.followUpDestination, 'GynaeSupport Nurse in 2 weeks');
      expect(result.overallConfidence, greaterThanOrEqualTo(0.90));
      expect(result.rawText, contains('AUTOMATED FORM OCR'));
      expect(result.rawText.toUpperCase(), isNot(contains('GEMINI')));
      expect(result.rawText.toUpperCase(), isNot(contains('GOOGLE')));
      expect(
        const GeminiOcrException('network down', statusCode: 503).toString().toUpperCase(),
        isNot(contains('GEMINI')),
      );
    });

    test('preserves distinct intakeDate and anamnesisDate across single-page and merged scans', () async {
      final sampleBytes = File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync();
      final p1Service = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 1,
        'intakeDate': '2083-07-19',
        'anamnesisDate': '2083-07-20',
        'demographics': {'firstName': 'PABITRA', 'surname': 'MAGAR'},
        'obstetrics': {'deliveries': 2, 'livingChildren': 2, 'abortions': 0},
      })));
      final p2Service = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 2,
        'examDate': '2083-07-21',
        'labTestDate': '2083-07-22',
        'conclusionDate': '2083-07-23',
        'treatmentDate': '2083-07-24',
        'outtakeDate': '2083-07-25',
      })));

      final p1 = await p1Service.extractFromBytes(sampleBytes, pageNumber: 1);
      final p2 = await p2Service.extractFromBytes(sampleBytes, pageNumber: 2);
      expect(p1.intakeDate, '2083-07-19');
      expect(p1.anamnesisDate, '2083-07-20');
      expect(p1.effectiveAnamnesisDate, '2083-07-20');
      expect(p1.demographics['anamnesisDate'], '2083-07-20');
      expect(p1.rawText, contains('Anamnesis Date: 2083-07-20 BS'));

      final merged = OcrScanResultModel.merge(p1, p2);
      expect(merged.intakeDate, '2083-07-19');
      expect(merged.anamnesisDate, '2083-07-20');
      expect(merged.effectiveAnamnesisDate, '2083-07-20');
      expect(merged.demographics['anamnesisDate'], '2083-07-20');
      expect(merged.examDate, '2083-07-21');
      expect(merged.labTestDate, '2083-07-22');
      expect(merged.conclusionDate, '2083-07-23');
      expect(merged.treatmentDate, '2083-07-24');
      expect(merged.outtakeDate, '2083-07-25');
    });

    test('reads anamnesisDate nested inside obstetrics and falls back to harmonized intake on blank anamnesis', () async {
      final sampleBytes = File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync();
      final nestedService = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 1,
        'intakeDate': '2083-07-19',
        'obstetrics': {'anamnesisDate': '2083-07-20'},
      })));
      final nested = await nestedService.extractFromBytes(sampleBytes, pageNumber: 1);
      expect(nested.intakeDate, '2083-07-19');
      expect(nested.anamnesisDate, '2083-07-20');

      final p1MisreadMonthNoAnamnesis = OcrScanResultModel(
        pageNumber: 1,
        demographics: const {'intakeDate': '2083-01-19'},
        obstetrics: const {},
        vitals: const {},
        popStaging: const {},
        diagnoses: const [],
        medications: const [],
        intakeDate: '2083-01-19',
        anamnesisDate: null,
        fieldConfidences: const {},
        overallConfidence: 0.9,
        rawText: '',
        scannedAt: DateTime(2026, 11, 17),
      );
      final p2ConfirmedKartik = OcrScanResultModel(
        pageNumber: 2,
        demographics: const {},
        obstetrics: const {},
        vitals: const {},
        popStaging: const {},
        diagnoses: const [],
        medications: const [],
        examDate: '2083-07-19',
        labTestDate: '2083-07-19',
        conclusionDate: '2083-07-19',
        fieldConfidences: const {},
        overallConfidence: 0.9,
        rawText: '',
        scannedAt: DateTime(2026, 11, 17),
      );
      final mergedFallback = OcrScanResultModel.merge(p1MisreadMonthNoAnamnesis, p2ConfirmedKartik);
      expect(mergedFallback.intakeDate, '2083-07-19');
      expect(mergedFallback.anamnesisDate, '2083-07-19');
      expect(mergedFallback.demographics['anamnesisDate'], '2083-07-19');
    });

    test('throws GeminiOcrException with server message on HTTP error status', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'success': false, 'code': 'DEVICE_NOT_APPROVED', 'error': 'This device is not approved for cloud OCR.'}),
          403,
        );
      });

      final service = buildService(mockClient);

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      expect(
        () => service.extractFromImage(sampleFile, pageNumber: 1),
        throwsA(
          isA<GeminiOcrException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.message, 'message', contains('not approved')),
        ),
      );
    });

    test('throws GeminiOcrException when the server is unreachable', () async {
      final mockClient = MockClient((request) async {
        throw http.ClientException('connection refused');
      });
      final service = buildService(mockClient);

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      expect(
        () => service.extractFromImage(sampleFile, pageNumber: 1),
        throwsA(isA<GeminiOcrException>()),
      );
    });

    test('uses fallback offline-sync-device-secret header when SessionService has no secret', () async {
      String? sentSecret;
      final mockClient = MockClient((request) async {
        sentSecret = request.headers['X-Device-Secret'];
        return proxyOk({
          'pageNumber': 1,
          'demographics': {'firstName': 'MAYA', 'surname': 'TAMANG'},
        });
      });
      // No explicit secret and no SessionService instance -> falls back to offline-sync-device-secret.
      final service = GeminiOcrService(
        httpClient: mockClient,
        baseUrl: 'http://test-server:8080',
        deviceFingerprint: 'FP',
      );

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      final res = await service.extractFromImage(sampleFile, pageNumber: 1);
      expect(sentSecret, 'offline-sync-device-secret');
      expect(res.demographics['firstName'], 'MAYA');
    });

    test('preserves null and empty strings on blank/unfilled cloud OCR JSON instead of injecting defaults', () async {
      final sampleBytes = File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync();
      final blankService = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 1,
        'demographics': {
          'firstName': 'SITA',
          'surname': 'SHARMA',
          'age': 29,
          'maritalStatus': null,
          'relationType': null,
          'relativeSurname': null,
          'province': null,
          'district': null,
          'municipality': null,
          'ward': null,
          'consentTreatment': null,
          'consentStoreMedicalInfo': null,
        },
        'obstetrics': {
          'deliveries': null,
          'livingChildren': null,
          'abortions': null,
          'complaintsDuration': null,
        },
        'popStaging': {
          'uterusInside': null,
          'pelvicFloorTone': null,
          'anteriorStage': null,
          'middleStage': null,
          'posteriorStage': null,
          'highestPopStage': null,
          'vulvaRemarks': null,
          'vaginaRemarks': null,
          'cervixRemarks': null,
          'uterusRemarks': null,
        },
        'vitals': {
          'urineTest': null,
          'pregnancyTest': null,
        },
      })));

      final res = await blankService.extractFromBytes(sampleBytes, pageNumber: 1);
      expect(res.demographics['maritalStatus'], isNull);
      expect(res.demographics['relativeType'], isNull);
      expect(res.demographics['relativeSurname'], equals(''));
      expect(res.demographics['province'], equals(''));
      expect(res.demographics['district'], equals(''));
      expect(res.demographics['consentTreatment'], isNull);
      expect(res.demographics['consentStoreMedicalInfo'], isNull);
      expect(res.obstetrics['deliveries'], isNull);
      expect(res.obstetrics['livingChildren'], isNull);
      expect(res.obstetrics['abortions'], isNull);
      expect(res.popStaging['uterusInside'], isNull);
      expect(res.popStaging['pelvicFloorTone'], isNull);
      expect(res.popStaging['anteriorStage'], isNull);
      expect(res.popStaging['middleStage'], isNull);
      expect(res.popStaging['posteriorStage'], isNull);
      expect(res.popStaging['highestPopStage'], isNull);
      expect(res.vitals['urineTest'], isNull);
      expect(res.vitals['pregnancyTest'], isNull);
    });
  });

  group('OcrRepository Dual-Engine Strategy Tests', () {
    late Database testDb;
    late DatabaseService dbService;
    late AuditRepository auditRepo;
    late PatientRepository patientRepo;

    setUp(() async {
      testDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      dbService = DatabaseService();
      await dbService.initializeTestDb(testDb);
      auditRepo = AuditRepository(databaseService: dbService);
      patientRepo = PatientRepository(databaseService: dbService, auditRepository: auditRepo);
    });

    tearDown(() async {
      await testDb.close();
    });

    test('in AUTO mode, uses Gemini when available', () async {
      final mockGeminiSuccess = MockClient((request) async {
        return proxyOk({
          'pageNumber': 1,
          'demographics': {'firstName': 'Gita', 'surname': 'Rai', 'age': 42},
          'obstetrics': {},
          'vitals': {},
          'popStaging': {},
          'diagnoses': [],
          'medications': [],
          'rawSummary': 'Gita Rai 42y',
        });
      });

      final geminiService = buildService(mockGeminiSuccess);
      final ocrRepo = OcrRepository(
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: geminiService,
      );

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      final result = await ocrRepo.processImageScan(
        sampleFile,
        pageNumber: 1,
        engineMode: OcrEngineMode.auto,
      );

      expect(result.ocrEngine, AppConstants.ocrEngineGeminiFlash);
      expect(result.demographics['firstName'], 'Gita');
      expect(result.demographics['surname'], 'Rai');
    });

    test('in AUTO mode, automatically falls back to ML Kit when Gemini fails (offline fallback)', () async {
      final mockGeminiFailing = MockClient((request) async {
        return http.Response('Service Unavailable', 503);
      });

      final geminiService = buildService(mockGeminiFailing);
      final ocrRepo = OcrRepository(
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: geminiService,
      );

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      final result = await ocrRepo.processImageScan(
        sampleFile,
        pageNumber: 1,
        engineMode: OcrEngineMode.auto,
      );

      // Successfully returned result via fallback rather than throwing
      expect(result.demographics, isNotNull);
      expect(
        result.ocrEngine == AppConstants.ocrEngineMlKitOffline || result.ocrEngine == AppConstants.ocrEngineSimulation,
        isTrue,
      );
    });

    test('in OFFLINE_ONLY mode, directly uses ML Kit without calling Gemini', () async {
      bool geminiWasCalled = false;
      final mockGemini = MockClient((request) async {
        geminiWasCalled = true;
        return http.Response('Should not be called', 500);
      });

      final geminiService = buildService(mockGemini);
      final ocrRepo = OcrRepository(
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: geminiService,
      );

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      final result = await ocrRepo.processImageScan(
        sampleFile,
        pageNumber: 1,
        engineMode: OcrEngineMode.offlineOnly,
      );

      expect(geminiWasCalled, false);
      expect(
        result.ocrEngine == AppConstants.ocrEngineMlKitOffline || result.ocrEngine == AppConstants.ocrEngineSimulation,
        isTrue,
      );
    });

    test('in STRICT ONLINE_GEMINI mode, throws error if Gemini fails', () async {
      final mockGeminiFailing = MockClient((request) async {
        return http.Response('Unauthorized', 401);
      });

      final geminiService = buildService(mockGeminiFailing);
      final ocrRepo = OcrRepository(
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: geminiService,
      );

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      expect(
        () => ocrRepo.processImageScan(
          sampleFile,
          pageNumber: 1,
          engineMode: OcrEngineMode.onlineGemini,
        ),
        throwsA(isA<GeminiOcrException>()),
      );
    });

    test('commitVerifiedScan records ocrEngine in cryptographic audit log', () async {
      final mockGeminiSuccess = MockClient((request) async {
        return proxyOk({
          'pageNumber': 1,
          'demographics': {'firstName': 'Sunita', 'surname': 'Gurung', 'age': 34, 'ward': '02'},
          'obstetrics': {},
          'vitals': {'systolicBp': 118, 'diastolicBp': 78},
          'popStaging': {'stage': 2, 'highestPopStage': 2},
          'diagnoses': ['POP Stage II'],
          'medications': ['Pelvic Floor Muscle Training'],
          'rawSummary': 'Sunita Gurung',
        });
      });

      final geminiService = buildService(mockGeminiSuccess);
      final ocrRepo = OcrRepository(
        patientRepository: patientRepo,
        auditRepository: auditRepo,
        geminiService: geminiService,
      );

      final sampleFile = XFile('test_samples/sample_yellow_form_filled_page1.jpg');
      final scanResult = await ocrRepo.processImageScan(sampleFile, pageNumber: 1);

      final patient = await ocrRepo.commitVerifiedScan(
        verifiedScan: scanResult,
        campId: 'camp-dhading-01',
        campCode: 'DHD01',
        userId: 'usr-nurse-01',
        userName: 'Pooja Thapa',
        deviceId: 'dev-tab-02',
      );

      expect(patient.fullName, 'Sunita Gurung');

      // Verify audit log has ocrEngine recorded
      final logs = await auditRepo.getRecentLogs();
      final ocrAudit = logs.firstWhere((l) => l.action == AppConstants.auditActionPatientRegisteredViaOcr);
      expect(ocrAudit.detailsJson, contains('"ocrEngine":"gemini_flash"'));
    });

    test('normalizes handwritten Devanagari/string numbers, fuzzy Nepal districts, and medication/diagnosis spellings', () async {
      final mockClient = MockClient((request) async {
        return proxyOk({
          'pageNumber': 1,
          'detectedPage': 1,
          'demographics': {
            'patientTokenId': '००१२३',
            'firstName': 'SITA',
            'surname': 'THAPA',
            'age': '४२',
            'maritalAge': '19 yrs',
            'mobile': '९८४१ १२३४५६',
            'ward': '०५',
            'district': 'SINDHUPALCHOWK',
            'municipality': 'CHAUTARA',
          },
          'obstetrics': {
            'deliveries': '३',
            'livingChildren': '2',
            'abortions': '१',
          },
          'vitals': {
            'systolicBp': '128 mmHg',
            'diastolicBp': '84',
            'pulseRate': '७६ bpm',
            'spo2': '98%',
            'bloodGlucose': '११२ mg/dL',
          },
          'popStaging': {
            'anteriorStage': '2',
            'highestPopStage': '२',
          },
          'ringPessary': true,
          'ringPessarySize': '65 mm',
          'diagnoses': ['candidiasis', 'uterine fibroid'],
          'medications': ['clotrimazole', 'metronidazole', 'ciprofloxacin'],
        });
      });

      final service = buildService(mockClient);
      final res = await service.extractFromBytes(
        File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync(),
        pageNumber: 1,
      );

      expect(res.demographics['patientId'], '00123');
      expect(res.demographics['age'], 42);
      expect(res.demographics['maritalAge'], 19);
      expect(res.demographics['mobile'], '9841123456');
      expect(res.demographics['ward'], '05');
      expect(res.demographics['district'], 'Sindhupalchok');
      expect(res.demographics['province'], 'Bagmati');
      expect(res.obstetrics['deliveries'], 3);
      expect(res.obstetrics['livingChildren'], 2);
      expect(res.obstetrics['abortions'], 1);
      expect(res.vitals['systolicBp'], 128);
      expect(res.vitals['diastolicBp'], 84);
      expect(res.vitals['pulseRate'], 76);
      expect(res.vitals['spo2'], 98);
      expect(res.vitals['bloodGlucose'], 112);
      expect(res.popStaging['anteriorStage'], 2);
      expect(res.popStaging['highestPopStage'], 2);
      expect(res.ringPessarySize, 65);
      expect(res.diagnoses, containsAll(['candid infection', 'myoma']));
      expect(
        res.medications,
        containsAll(['clotrimazol (canesten)', 'metronidazol', 'ciproflox']),
      );
    });

    test('flags low popStaging confidence when Station 4 highestPopStage conflicts with Station 2 compartments', () async {
      final mockClient = MockClient((request) async {
        return proxyOk({
          'pageNumber': 2,
          'detectedPage': 2,
          'popStaging': {
            'anteriorStage': 0,
            'middleStage': 0,
            'posteriorStage': 0,
            'highestPopStage': 1,
          },
          'clinicalNotes': 'No visible prolapse found. Stress incontinence, exercises taught.',
        });
      });

      final service = buildService(mockClient);
      final res = await service.extractFromBytes(
        File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync(),
        pageNumber: 2,
      );

      expect(res.popStaging['highestPopStage'], 1);
      expect(res.fieldConfidences['popStaging'], lessThan(0.65));
      expect(res.fieldConfidences['anteriorStage'], lessThan(0.65));
    });

    test('strips hallucinated complaints from Page 2 and drops empty complaintDetails placeholders', () async {
      final sampleBytes = File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync();
      final p1Service = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 1,
        'detectedPage': 1,
        'demographics': {
          'firstName': 'RADHA',
          'surname': 'POUDEL',
          'reasonsForVisit': ['something hanging out'],
        },
        'obstetrics': {
          'deliveries': 3,
          'livingChildren': 3,
          'abortions': 0,
          'complaintsDuration': 'null',
          'clinicalComplaints': ['urine'],
          'complaintDetails': [
            {'complaint': 'prolapse', 'subOptions': [], 'duration': null, 'remarks': 'null'},
            {
              'complaint': 'urine',
              'subOptions': ['stress'],
              'duration': '> 1 year',
              'remarks': 'leaks on cough',
            },
          ],
        },
      })));

      // Simulate Gemini Page 2 hallucinating prolapse into clinicalComplaints from POP anterior stage 1
      final p2Service = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 2,
        'detectedPage': 2,
        'demographics': {
          'reasonsForVisit': ['something hanging out'],
        },
        'obstetrics': {
          'complaintsDuration': '> 1 year',
          'clinicalComplaints': ['prolapse'],
          'complaintDetails': [
            {'complaint': 'prolapse', 'subOptions': [], 'duration': '> 1 year', 'remarks': ''},
          ],
        },
        'popStaging': {
          'anteriorStage': 1,
          'middleStage': 0,
          'posteriorStage': 0,
          'highestPopStage': 1,
        },
      })));

      final p1 = await p1Service.extractFromBytes(sampleBytes, pageNumber: 1);
      final p2 = await p2Service.extractFromBytes(sampleBytes, pageNumber: 2);

      expect(p1.obstetrics['complaintsDuration'], '');
      expect(p1.obstetrics['clinicalComplaints'], equals(['urine']));
      expect((p1.obstetrics['complaintDetails'] as Map).containsKey('prolapse'), isFalse);
      expect((p1.obstetrics['complaintDetails'] as Map).containsKey('urine'), isTrue);

      expect(p2.demographics['reasonsForVisit'], isEmpty);
      expect(p2.obstetrics['clinicalComplaints'], isEmpty);
      expect(p2.obstetrics['complaintDetails'], isEmpty);
      expect(p2.obstetrics['complaintsDuration'], '');

      final merged = OcrScanResultModel.merge(p1, p2);
      expect(merged.demographics['reasonsForVisit'], equals(['something hanging out']));
      expect(merged.obstetrics['clinicalComplaints'], equals(['urine']));
      expect((merged.obstetrics['complaintDetails'] as Map).containsKey('prolapse'), isFalse);
    });

    test('Yellow Form OCR ignores stray surgeryDone/surgeryType values from response JSON', () async {
      final sampleBytes = File('test_samples/sample_yellow_form_filled_page1.jpg').readAsBytesSync();
      final service = buildService(MockClient((_) async => proxyOk({
        'pageNumber': 2,
        'detectedPage': 2,
        'demographics': <String, dynamic>{},
        'popStaging': {
          'surgeryDone': true,
          'surgeryType': 'Open surgery',
        },
        'surgeryDone': true,
        'surgeryType': 'Open surgery',
      })));

      final res = await service.extractFromBytes(sampleBytes, pageNumber: 2);
      expect(res.surgeryDone, isFalse);
      expect(res.surgeryType, isNull);
      expect(res.popStaging['surgeryDone'], isFalse);
      expect(res.popStaging['surgeryType'], isNull);
    });
  });
}
