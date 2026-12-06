import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gyno_camp/core/services/gemini_ocr_service.dart';
import 'package:gyno_camp/core/services/pdf_report_service.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

/// Injects a valid little-endian EXIF APP1 Orientation tag right after JPEG SOI (0xFFD8).
Uint8List _injectExifOrientation(Uint8List jpegBytes, int orientation) {
  expect(jpegBytes.length, greaterThan(2));
  expect(jpegBytes[0], 0xFF);
  expect(jpegBytes[1], 0xD8);
  // Minimal APP1 Exif segment: "Exif\0\0" + TIFF header "II" (49 49 2A 00 08 00 00 00)
  // + IFD0 (1 entry: tag 0x0112, type SHORT=3, count=1, value=orientation) + nextIFD=0
  final exifBody = Uint8List.fromList([
    0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
    0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, // TIFF LE header, IFD0 @ offset 8
    0x01, 0x00, // 1 IFD entry
    0x12, 0x01, // Tag 0x0112 (Orientation)
    0x03, 0x00, // Type SHORT (3)
    0x01, 0x00, 0x00, 0x00, // Count 1
    orientation & 0xFF, (orientation >> 8) & 0xFF, 0x00, 0x00, // Value
    0x00, 0x00, 0x00, 0x00, // Next IFD = 0
  ]);
  final segLen = exifBody.length + 2;
  final out = BytesBuilder()
    ..add([0xFF, 0xD8])
    ..add([0xFF, 0xE1, (segLen >> 8) & 0xFF, segLen & 0xFF])
    ..add(exifBody)
    ..add(jpegBytes.sublist(2));
  return out.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EXIF Orientation Detection & Baking', () {
    test('detects rotated EXIF Orientation tags without full decode and ignores upright/PNG images', () {
      final rawImg = img.Image(width: 120, height: 60);
      img.fill(rawImg, color: img.ColorRgb8(255, 250, 220));
      final baseJpg = Uint8List.fromList(img.encodeJpg(rawImg, quality: 90));
      final basePng = Uint8List.fromList(img.encodePng(rawImg));

      expect(GeminiOcrService.hasNonNormalExifOrientation(baseJpg), isFalse);
      expect(GeminiOcrService.hasNonNormalExifOrientation(basePng), isFalse);
      expect(
        GeminiOcrService.hasNonNormalExifOrientation(_injectExifOrientation(baseJpg, 1)),
        isFalse,
      );
      expect(
        GeminiOcrService.hasNonNormalExifOrientation(_injectExifOrientation(baseJpg, 6)),
        isTrue,
      );
      expect(
        GeminiOcrService.hasNonNormalExifOrientation(_injectExifOrientation(baseJpg, 8)),
        isTrue,
      );
    });

    test('extractFromBytes bakes EXIF rotation even for small (<= 3.5 MB) JPEGs before uploading', () async {
      // Landscape 160x80 with Orientation=6 (90° CW) must arrive upright as 80x160.
      final rawImg = img.Image(width: 160, height: 80);
      img.fill(rawImg, color: img.ColorRgb8(250, 240, 200));
      final rotatedJpg = _injectExifOrientation(
        Uint8List.fromList(img.encodeJpg(rawImg, quality: 90)),
        6,
      );
      expect(rotatedJpg.length, lessThan(3500000));

      Uint8List? uploadedBytes;
      final service = GeminiOcrService(
        baseUrl: 'http://localhost:8080',
        deviceFingerprint: 'dev-test',
        deviceSecret: 'secret',
        httpClient: MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          uploadedBytes = base64Decode(body['imageBase64'] as String);
          return http.Response(
            jsonEncode({
              'success': true,
              'text': jsonEncode({
                'pageNumber': 1,
                'detectedPage': 1,
                'demographics': {'firstName': 'MAYA'},
                'uncertainFields': <String>[],
              }),
            }),
            200,
          );
        }),
      );

      await service.extractFromBytes(rotatedJpg, pageNumber: 1);
      expect(uploadedBytes, isNotNull);
      expect(GeminiOcrService.hasNonNormalExifOrientation(uploadedBytes!), isFalse);
      final decodedUploaded = img.decodeImage(uploadedBytes!);
      expect(decodedUploaded, isNotNull);
      expect(decodedUploaded!.width, 80);
      expect(decodedUploaded.height, 160);
    });
  });

  group('uncertainFields Confidence & Multi-Select pelvicFloorTone', () {
    test('flags model-reported uncertainFields as LOW (0.55) and preserves multi-select pelvicFloorTone', () async {
      final rawImg = img.Image(width: 40, height: 40);
      final jpg = Uint8List.fromList(img.encodeJpg(rawImg, quality: 90));

      final service = GeminiOcrService(
        baseUrl: 'http://localhost:8080',
        deviceFingerprint: 'dev-test',
        deviceSecret: 'secret',
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'success': true,
              'text': jsonEncode({
                'pageNumber': 2,
                'detectedPage': 2,
                'examDate': '2083-07-19',
                'demographics': {
                  'patientTokenId': '00105',
                  'firstName': 'SITA',
                  'surname': 'THAPA',
                },
                'popStaging': {
                  'uterusInside': true,
                  'pelvicFloorTone': 'weak, hypertonic',
                  'anteriorStage': 2,
                  'middleStage': 1,
                  'posteriorStage': 0,
                  'highestPopStage': 2,
                },
                'diagnoses': ['bacterial vaginosis', 'cystitis'],
                'uncertainFields': [
                  'demographics.firstName',
                  'popStaging.anteriorStage',
                  'examDate',
                  'diagnoses',
                ],
              }),
            }),
            200,
          );
        }),
      );

      final result = await service.extractFromBytes(jpg, pageNumber: 2);
      expect(result.popStaging['pelvicFloorTone'], 'weak, hypertonic');
      expect(result.fieldConfidences['firstName'], 0.55);
      expect(result.fieldConfidences['name'], 0.55);
      expect(result.getConfidenceTier('firstName'), 'LOW');
      expect(result.fieldConfidences['anteriorStage'], 0.55);
      expect(result.fieldConfidences['popStaging'], 0.55);
      expect(result.fieldConfidences['date'], 0.55);
      expect(result.fieldConfidences['diagnoses'], 0.55);
      // Unflagged crisp field remains HIGH
      expect(result.getConfidenceTier('surname'), 'HIGH');
      expect(result.overallConfidence, lessThan(0.95));
    });

    test('normalizes Sudurpashchim spelling/truncation/numeric/Devanagari aliases and flags District-vs-Province conflict', () async {
      final rawImg = img.Image(width: 40, height: 40);
      final jpg = Uint8List.fromList(img.encodeJpg(rawImg, quality: 90));

      Future<dynamic> runCase(String rawProvince, String rawDistrict) async {
        final service = GeminiOcrService(
          baseUrl: 'http://localhost:8080',
          deviceFingerprint: 'dev-test',
          deviceSecret: 'secret',
          httpClient: MockClient((_) async {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'success': true,
                  'text': jsonEncode({
                    'pageNumber': 1,
                    'detectedPage': 1,
                    'demographics': {
                      'firstName': 'GITA',
                      'surname': 'BISTA',
                      'province': rawProvince,
                      'district': rawDistrict,
                      'municipality': 'Dhangadhi',
                      'ward': '08',
                    },
                    'uncertainFields': <String>[],
                  }),
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        return service.extractFromBytes(jpg, pageNumber: 1);
      }

      for (final variant in [
        'SUDARPASCH',
        'SUDARPASCHIM',
        'SUDURPASHC',
        '7',
        'P7',
        '७',
        'सुदूरपश्चिम',
      ]) {
        final res = await runCase(variant, 'Kailali');
        expect(res.demographics['province'], 'Sudurpashchim', reason: 'Variant "$variant" must map to Sudurpashchim');
        expect(res.fieldConfidences['location'], 0.95, reason: 'Matching Kailali+Sudurpashchim stays HIGH');
      }

      // Conflict case: Bagmati ticked on paper while District is Kailali (Sudurpashchim)
      // Must preserve visibly ticked 'Bagmati' AND flag province + location as LOW (0.55)
      final conflictRes = await runCase('Bagmati', 'Kailali');
      expect(conflictRes.demographics['province'], 'Bagmati');
      expect(conflictRes.demographics['district'], 'Kailali');
      expect(conflictRes.fieldConfidences['province'], 0.55);
      expect(conflictRes.fieldConfidences['location'], 0.55);
      expect(conflictRes.getConfidenceTier('province'), 'LOW');
    });
  });

  group('Redesigned Yellow Blank Form PDF Geometry (Zero FittedBox Shrink)', () {
    List<double> extractNonUnitScales(Uint8List pdfBytes) {
      final latin = latin1.decode(pdfBytes);
      final objRe = RegExp(r'(\d+)\s+0\s+obj([\s\S]*?)endobj');
      final pageRe = RegExp(r'/Type\s*/Page\b[\s\S]*?/Contents\s+(\d+)\s+0\s+R');
      final objs = {
        for (final m in objRe.allMatches(latin)) m.group(1)!: m.group(2)!,
      };
      final cmRe = RegExp(
        r'(-?\d+(?:\.\d+)?)\s+0\s+0\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+cm',
      );
      final scales = <double>[];
      for (final pm in pageRe.allMatches(latin)) {
        final contentObj = objs[pm.group(1)!] ?? '';
        final sm = RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream').firstMatch(contentObj);
        if (sm == null) continue;
        final raw = latin1.encode(sm.group(1)!);
        final decoded = latin1.decode(zlib.decode(raw));
        for (final cm in cmRe.allMatches(decoded)) {
          final sx = double.tryParse(cm.group(1)!) ?? 1.0;
          final sy = double.tryParse(cm.group(2)!) ?? 1.0;
          if ((sx - 1.0).abs() > 0.001 && sx > 0.2 && sx < 2.0 && (sx - sy).abs() < 0.001) {
            scales.add(sx);
          }
        }
      }
      return scales;
    }

    test('Universal, 3-clinician, and 6-clinician blank Yellow Forms render unscaled (1.0000) on both A4 pages', () async {
      final service = PdfReportService();

      final universalPdf = await service.generatePatientRegistrationFormPdf(
        camp: null,
        blankDoctorLines: true,
        blankNurseLines: true,
      );
      expect(extractNonUnitScales(universalPdf), isEmpty);

      final largeCamp = CampModel(
        id: 'camp-scale-check',
        campCode: 'CHK01',
        name: 'District Outreach Camp',
        province: 'Bagmati',
        district: 'Chitwan',
        municipality: 'Bharatpur',
        ward: '05',
        venue: 'Health Post',
        startDate: DateTime(2026, 11, 20),
        endDate: DateTime(2026, 11, 25),
        doctorNames: const [
          'Dr. Anita Sharma (12345)',
          'Dr. Ram Karki (23456)',
          'Dr. Sita Gurung (34567)',
          'Dr. Hari Poudel (45678)',
          'Dr. Mina Lama (56789)',
          'Dr. Bina Thapa (67890)',
        ],
        showDoctorOnForms: true,
        nurseNames: const [
          'Sita Thapa (11111)',
          'Gita Rai (22222)',
          'Maya Tamang (33333)',
          'Rita Magar (44444)',
          'Kala Limbu (55555)',
          'Pema Sherpa (66666)',
        ],
        showNurseOnForms: true,
        createdAt: DateTime(2026, 11, 1),
      );
      final largeCampPdf = await service.generatePatientRegistrationFormPdf(
        camp: largeCamp,
        allDoctorsChecklist: true,
        allNursesChecklist: true,
      );
      expect(extractNonUnitScales(largeCampPdf), isEmpty);
    });
  });
}
