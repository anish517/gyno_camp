import '../../models/ocr_scan_result_model.dart';
import '../../models/patient_model.dart';

/// Result of fast offline Yellow Form page classification (used on Android via
/// on-device Latin ML Kit before queueing an image, and in unit tests).
class OfflineFormClassification {
  /// `1` = Page 1 (Front), `2` = Page 2 (Back), `0` = not a Yellow Form / unrecognizable.
  final int detectedPage;

  /// True when Yellow Form printed anchors clearly identify this image as a Yellow Form.
  final bool isYellowForm;

  /// Normalized 5-digit or GC-... Form/Token Number if clearly read from printed/handwritten header.
  final String? formNumber;

  /// Score of Page 1 vs Page 2 printed header/station anchors matched.
  final int p1Score;
  final int p2Score;

  /// Human-readable reason when [isYellowForm] is false.
  final String? reason;

  const OfflineFormClassification({
    required this.detectedPage,
    required this.isYellowForm,
    this.formNumber,
    this.p1Score = 0,
    this.p2Score = 0,
    this.reason,
  });
}

/// Parsed Form/Token Number + Page Identity (Page 1 Front vs Page 2 Back)
/// from QR payloads (`00101|P1`, `BLANK|P2`), printed header tags (`00101 • P1`,
/// `00101-P2`), filenames, or OCR text.
class FormPageIdentity {
  /// Normalized Patient / Form Token ID (e.g. `'00101'` or `'GC-KTM01-2026-00101'`),
  /// or `null` if un-numbered / blank.
  final String? formNumber;

  /// `1` for Page 1 (Front), `2` for Page 2 (Back), or `null` when unknown.
  final int? pageNumber;

  const FormPageIdentity({
    this.formNumber,
    this.pageNumber,
  });

  bool get hasFormNumber => formNumber != null && formNumber!.trim().isNotEmpty;
  bool get hasPageNumber => pageNumber == 1 || pageNumber == 2;

  /// Canonical combined code (e.g. `'00101-P1'`, `'P2'`, `'00101'`, or `''`).
  String get formattedCode {
    if (hasFormNumber && hasPageNumber) {
      return '$formNumber-P$pageNumber';
    }
    if (hasFormNumber) return formNumber!;
    if (hasPageNumber) return 'P$pageNumber';
    return '';
  }

  /// Builds the QR payload printed on Yellow Form Page [page] (`1` or `2`).
  /// Uses `<token>|P1` / `<token>|P2` for numbered forms, and `BLANK|P1` / `BLANK|P2`
  /// for un-numbered blank forms so `|` splitting stays backward-compatible with
  /// existing QR token scanners.
  static String buildQrPayload({
    String? tokenId,
    required int pageNumber,
  }) {
    final safePage = pageNumber == 2 ? 2 : 1;
    final cleanToken = (tokenId ?? '').trim();
    if (cleanToken.isEmpty) {
      return 'BLANK|P$safePage';
    }
    return '$cleanToken|P$safePage';
  }

  /// Parses a QR string, `formPageCode`, token string, or header snippet into
  /// a normalized [FormPageIdentity].
  static FormPageIdentity parse(
    String? raw, {
    String campCode = '',
    int? year,
  }) {
    if (raw == null || raw.trim().isEmpty) {
      return const FormPageIdentity();
    }

    var text = _devanagariToAscii(raw).trim();
    if (text.toLowerCase() == 'null') {
      return const FormPageIdentity();
    }

    int? detectedPage;
    String tokenCandidate = text;

    // 1. Pipe-delimited QR payloads: "00101|P1", "BLANK|P2", "00101|2026-11-27|P1"
    if (text.contains('|')) {
      final parts = text.split('|').map((s) => s.trim()).toList();
      tokenCandidate = parts.first;
      for (final seg in parts.skip(1)) {
        final pMatch = RegExp(
          r'^(?:PAGE\s*|P\s*)?([12])$',
          caseSensitive: false,
        ).firstMatch(seg);
        if (pMatch != null) {
          detectedPage = int.tryParse(pMatch.group(1)!);
          break;
        }
      }
    }

    // 2. Suffix / prefix page markers in combined codes:
    //    "00101-P1", "00101 • P2", "00101 / P1", "00101 (Page 2)", "P1-00101", "BLANK-P2"
    final suffixPageMatch = RegExp(
      r'^(.*?)[\s•·\-_:/\(]+(?:PAGE\s*|PG\s*|P\s*)([12])(?:\s*(?:OF\s*2|/2))?\)?\s*$',
      caseSensitive: false,
    ).firstMatch(tokenCandidate);
    if (suffixPageMatch != null) {
      detectedPage ??= int.tryParse(suffixPageMatch.group(2)!);
      tokenCandidate = suffixPageMatch.group(1)!.trim();
    } else {
      final prefixPageMatch = RegExp(
        r'^(?:PAGE\s*|PG\s*|P\s*)([12])[\s•·\-_:]+(.+)$',
        caseSensitive: false,
      ).firstMatch(tokenCandidate);
      if (prefixPageMatch != null) {
        detectedPage ??= int.tryParse(prefixPageMatch.group(1)!);
        tokenCandidate = prefixPageMatch.group(2)!.trim();
      } else if (RegExp(
        r'^(?:BLANK[\s\-_|•]*)?(?:PAGE\s*|PG\s*|P\s*)([12])$',
        caseSensitive: false,
      ).hasMatch(tokenCandidate)) {
        final onlyPage = RegExp(
          r'([12])$',
        ).firstMatch(tokenCandidate);
        detectedPage ??= int.tryParse(onlyPage?.group(1) ?? '');
        tokenCandidate = '';
      }
    }

    // Treat explicit BLANK placeholder as un-numbered
    if (tokenCandidate.trim().toUpperCase() == 'BLANK') {
      tokenCandidate = '';
    }

    final normalizedForm = tokenCandidate.isEmpty
        ? ''
        : PatientModel.normalizePatientId(
            rawInput: tokenCandidate,
            campCode: campCode,
            year: year,
          );

    return FormPageIdentity(
      formNumber: normalizedForm.isNotEmpty ? normalizedForm : null,
      pageNumber: detectedPage,
    );
  }

  /// Parses filename conventions (e.g. `00101_page2.jpg`, `form_00101_p1.png`,
  /// `yellow_form_sample_page2.jpg`, `front.jpg`, `back.jpg`) as a lightweight
  /// offline hint when available.
  static FormPageIdentity parseFromFilePath(String? path) {
    if (path == null || path.trim().isEmpty) {
      return const FormPageIdentity();
    }
    // Strip directory and extension
    final baseName = path
        .split(RegExp(r'[/\\]'))
        .last
        .replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');
    final lower = baseName.toLowerCase();

    int? page;
    if (RegExp(r'(?:^|[_\-\s\.])(?:page\s*1|pg\s*1|p1|front)(?:$|[_\-\s\.])')
        .hasMatch(lower)) {
      page = 1;
    } else if (RegExp(
      r'(?:^|[_\-\s\.])(?:page\s*2|pg\s*2|p2|back)(?:$|[_\-\s\.])',
    ).hasMatch(lower)) {
      page = 2;
    }

    String? formNumber;
    // Only extract explicit 5-digit form tokens (00001..99999) or GC-... tokens from filenames,
    // avoiding generic camera timestamps like IMG_20261127_120000 or random UUIDs.
    final gcMatch = RegExp(
      r'(GC-[A-Za-z0-9]+-\d{4}-\d{5})',
      caseSensitive: false,
    ).firstMatch(baseName);
    if (gcMatch != null) {
      final norm = PatientModel.normalizePatientId(rawInput: gcMatch.group(1)!);
      if (norm.isNotEmpty) formNumber = norm;
    } else {
      final fiveDigitMatches = RegExp(
        r'(?:^|[_\-\s])(\d{5})(?:$|[_\-\s])',
      ).allMatches(baseName).toList();
      if (fiveDigitMatches.length == 1) {
        final candidate = fiveDigitMatches.first.group(1)!;
        final norm = PatientModel.normalizePatientId(rawInput: candidate);
        if (norm.isNotEmpty) formNumber = norm;
      }
    }

    return FormPageIdentity(formNumber: formNumber, pageNumber: page);
  }

  /// Infers whether an [OcrScanResultModel] represents Page 1 (Front) or Page 2 (Back)
  /// using explicit `detectedPage` / `formPageCode` metadata combined with
  /// unmistakable Page-1-exclusive vs Page-2-exclusive clinical field signatures.
  static int? inferPageNumber(OcrScanResultModel scan) {
    int p1Score = 0;
    int p2Score = 0;

    final demo = scan.demographics;
    final obs = scan.obstetrics;
    final vitals = scan.vitals;
    final pop = scan.popStaging;

    bool hasStr(dynamic v) {
      final s = v?.toString().trim() ?? '';
      return s.isNotEmpty && s.toLowerCase() != 'null';
    }

    // ── Page 1 (Front) exclusive signals ──
    if (hasStr(demo['firstName'])) p1Score += 3;
    if (hasStr(demo['surname'])) p1Score += 3;
    if (demo['age'] is int && (demo['age'] as int) > 0) p1Score += 2;
    if (hasStr(demo['mobile'])) p1Score += 2;
    if (hasStr(demo['municipality']) || hasStr(demo['district'])) p1Score += 2;
    if (hasStr(demo['relativeName']) || hasStr(demo['maritalStatus'])) {
      p1Score += 2;
    }
    if (demo['reasonsForVisit'] is List &&
        (demo['reasonsForVisit'] as List).isNotEmpty) {
      p1Score += 3;
    }
    if (hasStr(scan.treatmentLevel)) p1Score += 2;
    if (obs['deliveries'] != null ||
        obs['livingChildren'] != null ||
        obs['abortions'] != null) {
      p1Score += 3;
    }
    if (obs['clinicalComplaints'] is List &&
        (obs['clinicalComplaints'] as List).isNotEmpty) {
      p1Score += 3;
    }
    if (hasStr(scan.anamnesisDate)) p1Score += 2;

    final rawUpper = scan.rawText.toUpperCase();
    if (rawUpper.contains('PAGE 1 (FRONT)') ||
        rawUpper.contains('PATIENT REGISTRATION & ANAMNESIS') ||
        rawUpper.contains('SECTION A: PATIENT DEMOGRAPHICS')) {
      p1Score += 4;
    }

    // ── Page 2 (Back) exclusive signals ──
    if (vitals['systolicBp'] != null || vitals['diastolicBp'] != null) {
      p2Score += 3;
    }
    if (vitals['pulseRate'] != null ||
        vitals['pulse'] != null ||
        vitals['spo2'] != null ||
        vitals['bloodGlucose'] != null ||
        vitals['glucose'] != null) {
      p2Score += 2;
    }
    if (hasStr(vitals['urineTest']) ||
        hasStr(vitals['pregnancyTest']) ||
        hasStr(vitals['ecg'])) {
      p2Score += 2;
    }
    if (pop['uterusInside'] != null || hasStr(pop['pelvicFloorTone'])) {
      p2Score += 3;
    }
    if (pop['anteriorStage'] != null ||
        pop['middleStage'] != null ||
        pop['posteriorStage'] != null ||
        pop['highestPopStage'] != null) {
      p2Score += 4;
    }
    if (scan.diagnoses.isNotEmpty) p2Score += 4;
    if (scan.medications.isNotEmpty) p2Score += 4;
    if (scan.counseling.isNotEmpty) p2Score += 2;
    if (scan.ringPessary ||
        hasStr(scan.pessaryType) ||
        scan.ringPessarySize != null) {
      p2Score += 3;
    }
    if (hasStr(scan.surgicalReferral) || hasStr(scan.followUpDestination)) {
      p2Score += 2;
    }
    if (hasStr(scan.examiningDoctor) ||
        scan.attendingDoctors.isNotEmpty ||
        hasStr(scan.examiningNurse) ||
        scan.attendingNurses.isNotEmpty) {
      p2Score += 2;
    }
    if (hasStr(scan.examDate) ||
        hasStr(scan.labTestDate) ||
        hasStr(scan.conclusionDate) ||
        hasStr(scan.treatmentDate) ||
        hasStr(scan.outtakeDate)) {
      p2Score += 2;
    }
    if (rawUpper.contains('PAGE 2 (BACK)') ||
        rawUpper.contains('CLINICAL ASSESSMENT & EXAMINATION') ||
        rawUpper.contains('STATION 2: POP') ||
        rawUpper.contains('POINT-OF-CARE LABS') ||
        rawUpper.contains('POP ANTERIOR') ||
        rawUpper.contains('CONFIRMED DIAGNOSES')) {
      p2Score += 4;
    }

    // Check explicit detectedPage / formPageCode first
    int? explicit = scan.detectedPage;
    if (explicit != 0 && explicit != 1 && explicit != 2) {
      final codeIdentity = parse(demo['formPageCode']?.toString());
      explicit = codeIdentity.pageNumber;
    }

    if (explicit == 0) {
      // Preserve explicit "not a Yellow Form" signal unless unmistakable Page 1/2
      // clinical fields strongly contradict it.
      if (p1Score >= 4 && p2Score == 0) return 1;
      if (p2Score >= 4 && p1Score == 0) return 2;
      return 0;
    }
    if (explicit == 1) {
      // Only override explicit=1 if Page 2 clinical signals overwhelmingly dominate and Page 1 has zero
      if (p2Score >= 4 && p1Score == 0) return 2;
      return 1;
    }
    if (explicit == 2) {
      if (p1Score >= 4 && p2Score == 0) return 1;
      return 2;
    }

    if (p1Score > 0 && p2Score == 0) return 1;
    if (p2Score > 0 && p1Score == 0) return 2;
    if (p1Score >= p2Score + 3) return 1;
    if (p2Score >= p1Score + 3) return 2;

    if (scan.pageNumber == 1 || scan.pageNumber == 2) {
      return scan.pageNumber;
    }
    return null;
  }

  /// Returns `true` when [scan] contains at least one meaningful extracted
  /// demographic, obstetric, vitals, POP, diagnosis, medication, referral,
  /// clinician, or form-token field (used to guard bulk auto-commit against
  /// completely blank forms or unreadable/unrelated photos).
  static bool hasMeaningfulExtractedData(OcrScanResultModel scan) {
    bool hasStr(dynamic v) {
      final s = v?.toString().trim() ?? '';
      return s.isNotEmpty &&
          s.toLowerCase() != 'null' &&
          s != '—' &&
          s != '-';
    }

    final demo = scan.demographics;
    final obs = scan.obstetrics;
    final vitals = scan.vitals;
    final pop = scan.popStaging;

    // Demographics / Patient identity
    if (hasStr(demo['firstName']) ||
        hasStr(demo['surname']) ||
        hasStr(demo['mobile']) ||
        hasStr(demo['relativeName']) ||
        hasStr(demo['contactPerson']) ||
        hasStr(demo['contactMobile'])) {
      return true;
    }
    final age = demo['age'];
    if (age is num && age > 0) return true;
    if (demo['reasonsForVisit'] is List &&
        (demo['reasonsForVisit'] as List).isNotEmpty) {
      return true;
    }
    if (demo['consentTreatment'] == true ||
        demo['consentStoreMedicalInfo'] == true) {
      return true;
    }
    if (hasStr(scan.treatmentLevel)) return true;

    // Station 1: Obstetric & complaints
    if (obs['deliveries'] != null ||
        obs['livingChildren'] != null ||
        obs['abortions'] != null) {
      return true;
    }
    if (obs['clinicalComplaints'] is List &&
        (obs['clinicalComplaints'] as List).isNotEmpty) {
      return true;
    }

    // Station 2: POP & physical exam
    if (pop['uterusInside'] != null ||
        hasStr(pop['pelvicFloorTone']) ||
        pop['anteriorStage'] != null ||
        pop['middleStage'] != null ||
        pop['posteriorStage'] != null ||
        pop['highestPopStage'] != null ||
        hasStr(pop['vulvaRemarks']) ||
        hasStr(pop['vaginaRemarks']) ||
        hasStr(pop['cervixRemarks']) ||
        hasStr(pop['uterusRemarks'])) {
      return true;
    }

    // Station 3: Vitals & labs
    if (vitals['systolicBp'] != null ||
        vitals['diastolicBp'] != null ||
        vitals['pulseRate'] != null ||
        vitals['pulse'] != null ||
        vitals['spo2'] != null ||
        vitals['bloodGlucose'] != null ||
        vitals['glucose'] != null ||
        hasStr(vitals['urineTest']) ||
        hasStr(vitals['pregnancyTest']) ||
        hasStr(vitals['ecg'])) {
      return true;
    }

    // Stations 4–6: Diagnoses, treatment, follow-up, notes
    if (scan.diagnoses.isNotEmpty ||
        scan.medications.isNotEmpty ||
        scan.counseling.isNotEmpty ||
        scan.ringPessary ||
        hasStr(scan.pessaryType) ||
        scan.ringPessarySize != null ||
        hasStr(scan.surgicalReferral) ||
        hasStr(scan.followUpDestination) ||
        hasStr(scan.clinicalNotes)) {
      return true;
    }

    // Do NOT treat a pre-printed form token alone (with zero handwritten/ticked data)
    // as meaningful extracted clinical content — prevents blank pre-numbered forms
    // from auto-committing empty ghost patients during bulk sync.
    return false;
  }

  /// Fast offline Yellow Form page classifier operating on raw Latin OCR text
  /// (e.g. Android ML Kit ~250ms pre-check before queueing a snapped photo).
  ///
  /// Matches printed English headers/station anchors on the Nepal MoHP Yellow Form
  /// (including the updated Page 2 layout with banner removed and Token + P2 + Stations 2-6).
  static OfflineFormClassification classifyOfflineYellowFormText(
    String rawText, {
    String campCode = '',
  }) {
    final normalized = _devanagariToAscii(rawText).trim();
    if (normalized.isEmpty) {
      return const OfflineFormClassification(
        detectedPage: 0,
        isYellowForm: false,
        reason: 'No readable form text detected (photo may be blank, blurry, or not a Yellow Form).',
      );
    }

    final upper = normalized.toUpperCase();
    int p1Score = 0;
    int p2Score = 0;
    int sharedScore = 0;

    // Shared Yellow Form anchors
    if (upper.contains('WOMEN FOR WOMEN') || upper.contains('SODESI')) {
      sharedScore += 2;
    }
    if (RegExp(r'\bTOKEN\b').hasMatch(upper)) {
      sharedScore += 1;
    }

    // Page 1 (Front) printed anchors
    const p1Anchors = <String, int>{
      'PATIENT REGISTRATION': 4,
      'PAGE 1 (FRONT)': 4,
      'SECTION A': 3,
      'PATIENT DEMOGRAPHICS': 4,
      'FIRST NAME': 2,
      'RELATIVE NAME': 2,
      'MOBILE W': 2,
      'MARITAL STATUS': 2,
      'SECTION B': 3,
      'REASON FOR GYNOCAMP': 4,
      'REASON FOR VISIT': 3,
      'CONSENT FOR TREATMENT': 3,
      'CONSENT FOR STORAGE': 3,
      'STATION 1': 3,
      'ANAMNESIS': 3,
      'NR DELIVERIES': 2,
      'SOMETHING HANGING OUT': 2,
    };
    for (final entry in p1Anchors.entries) {
      if (upper.contains(entry.key)) p1Score += entry.value;
    }
    if (RegExp(r'\bP1\b').hasMatch(upper)) p1Score += 2;

    // Page 2 (Back) printed anchors (works with or without Page 2 top banner)
    const p2Anchors = <String, int>{
      'PAGE 2 (BACK)': 4,
      'CLINICAL ASSESSMENT': 3,
      'STATION 2': 3,
      'POP & PHYSICAL': 4,
      'PHYSICAL EXAMINATION': 3,
      'PELVIC FLOOR MUSCLE': 3,
      'POP COMPARTMENT': 4,
      'POP ANTERIOR': 3,
      'STATION 3': 3,
      'POINT-OF-CARE': 3,
      'URINE TEST': 2,
      'PREGNANCY TEST': 2,
      'BLOOD PRESSURE': 2,
      'STATION 4': 3,
      'CONFIRMED DIAGNOSES': 4,
      'BACTERIAL VAGINOSIS': 2,
      'STATION 5': 3,
      'TREATMENT & PRESCRIPTIONS': 4,
      'PESSARY': 2,
      'STATION 6': 3,
      'DISCHARGE': 2,
      'DATA ENTRY OPERATOR': 2,
      'EXAMINING DOCTOR': 2,
    };
    for (final entry in p2Anchors.entries) {
      if (upper.contains(entry.key)) p2Score += entry.value;
    }
    if (RegExp(r'\bP2\b').hasMatch(upper)) p2Score += 2;

    // Try extracting a 5-digit Token or GC-... form number if clearly printed
    String? formNumber;
    final gcMatch = RegExp(
      r'\b(GC-[A-Z0-9]+-\d{4}-\d{5})\b',
    ).firstMatch(upper);
    if (gcMatch != null) {
      final norm = PatientModel.normalizePatientId(
        rawInput: gcMatch.group(1)!,
        campCode: campCode,
      );
      if (norm.isNotEmpty) formNumber = norm;
    } else {
      final tokMatch = RegExp(
        r'(?:PATIENT\s*ID|TOKEN(?:\s*NO\.?|\s*ID)?)\s*[:#\-]?\s*([0-9][0-9\s]{3,8}[0-9])',
      ).firstMatch(upper);
      if (tokMatch != null) {
        final digitsOnly = tokMatch.group(1)!.replaceAll(RegExp(r'\D'), '');
        if (digitsOnly.length >= 4 && digitsOnly.length <= 5) {
          final norm = PatientModel.normalizePatientId(
            rawInput: digitsOnly.padLeft(5, '0'),
            campCode: campCode,
          );
          if (norm.isNotEmpty) formNumber = norm;
        }
      }
    }

    final maxPageScore = p1Score >= p2Score ? p1Score : p2Score;
    final isYellowForm = maxPageScore >= 3 || (maxPageScore >= 2 && sharedScore >= 2);
    if (!isYellowForm) {
      return OfflineFormClassification(
        detectedPage: 0,
        isYellowForm: false,
        formNumber: formNumber,
        p1Score: p1Score,
        p2Score: p2Score,
        reason: 'This photo does not appear to be a Nepal MoHP Yellow Form.',
      );
    }

    final int page;
    if (p1Score > p2Score) {
      page = 1;
    } else if (p2Score > p1Score) {
      page = 2;
    } else {
      page = 0;
    }

    return OfflineFormClassification(
      detectedPage: page,
      isYellowForm: true,
      formNumber: formNumber,
      p1Score: p1Score,
      p2Score: p2Score,
    );
  }

  /// Extracts the normalized Form / Token Number from an [OcrScanResultModel]
  /// if present on the page (returns `null` when blank/unfilled).
  static String? extractFormNumber(
    OcrScanResultModel scan, {
    String campCode = '',
  }) {
    final demo = scan.demographics;
    final rawCandidates = <String?>[
      demo['formPageCode']?.toString(),
      demo['patientTokenId']?.toString(),
      demo['patientId']?.toString(),
    ];
    for (final c in rawCandidates) {
      if (c == null || c.trim().isEmpty) continue;
      final parsed = parse(c, campCode: campCode);
      if (parsed.hasFormNumber) return parsed.formNumber;
    }
    return null;
  }

  static String _devanagariToAscii(String input) {
    const dev = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
    var out = input;
    for (int i = 0; i < dev.length; i++) {
      out = out.replaceAll(dev[i], i.toString());
    }
    return out;
  }
}
