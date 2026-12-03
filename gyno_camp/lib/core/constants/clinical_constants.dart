class ClinicalConstants {
  // Blood Pressure Validations (mmHg)
  static const int minSystolicWarning = 90;
  static const int maxSystolicWarning = 160;
  static const int minSystolicError = 60;
  static const int maxSystolicError = 260;

  static const int minDiastolicWarning = 60;
  static const int maxDiastolicWarning = 100;
  static const int minDiastolicError = 40;
  static const int maxDiastolicError = 160;

  // Pulse (bpm)
  static const int minPulseWarning = 55;
  static const int maxPulseWarning = 110;
  static const int minPulseError = 35;
  static const int maxPulseError = 220;

  // Oxygen Saturation SpO2 (%)
  static const int minSpO2Warning = 92;
  static const int maxSpO2Warning = 100;
  static const int minSpO2Error = 50;
  static const int maxSpO2Error = 100;

  // Blood Glucose (mg/dL)
  static const int minGlucoseWarning = 70;
  static const int hyperglycemiaScreeningThreshold = 140;
  static const int maxGlucoseWarning = 200;
  static const int minGlucoseError = 30;
  static const int maxGlucoseError = 600;

  // Age Threshold for Duplicate Detection Spouse vs Father
  static const int adultAgeThreshold = 20;

  // Pelvic Floor Muscle Tones
  static const String pelvicFloorNormal = 'normal';
  static const String pelvicFloorWeak = 'weak';
  static const String pelvicFloorHypertonic = 'hypertonic';

  // POP Max Stages
  static const int maxStageAnterior = 3;
  static const int maxStageMiddle = 4;
  static const int maxStagePosterior = 3;
  static const int maxStageHighest = 4;

  // 21 Standard Diagnoses (from Yellow Form)
  static const List<String> defaultDiagnoses = [
    'atrophy vagina',
    'bacterial vaginosis',
    'candid infection',
    'trichomonas',
    'PID',
    'cervicitis',
    'cervical polyp',
    'cervical carcinoma',
    'condylomata',
    'fistula',
    'infertility',
    'myoma',
    'cystitis',
    'lichen sclerosis',
    'stress incontinence',
    'ovarian tumor',
    'urge incontinence',
    'menstrual disorder',
    'weak pelvic floor muscle',
    'pregnancy',
    'hypertonic pelvic floor muscle',
  ];

  // 10 Standard Medications (from Yellow Form)
  static const List<String> defaultMedications = [
    'clotrimazol (canesten)',
    'estradiol crème',
    'metronidazol',
    'doxycycline',
    'azithromycin',
    'nitrofurantoine',
    'medroxyprogesterone',
    'ciproflox',
    'mirasin',
    'clobetasol',
  ];

  // Referral Hospitals (Exact from Yellow Form Page 2)
  static const List<String> referralHospitals = [
    'Scheer Memorial',
    'Model Hospital',
    'loc government',
  ];

  // 9 Chief Complaints (Yellow Form Page 1 Anamnesis Stations)
  static const List<Map<String, String>> defaultChiefComplaints = [
    {'en': 'something hanging out', 'ne': 'पाठेघर खस्ने', 'sub': 'Pelvic Floor & Prolapse'},
    {'en': 'discharge / itching', 'ne': 'सेतो वा गन्हाउने पानी बग्ने / चिलाउने', 'sub': 'Infections & Discharge'},
    {'en': 'problems passing urine', 'ne': 'पिसाब फेर्न समस्या', 'sub': 'Urinary Symptoms'},
    {'en': 'problems passing stool', 'ne': 'दिसा फेर्न समस्या', 'sub': 'Pelvic Floor & Prolapse'},
    {'en': 'menstrual problem', 'ne': 'महिनावारी समस्या', 'sub': 'Reproductive & Sexual'},
    {'en': 'infertility', 'ne': 'निःसन्तान समस्या', 'sub': 'Reproductive & Sexual'},
    {'en': 'lower abdomen pain', 'ne': 'तल्लो पेट दुख्ने', 'sub': 'Pelvic & Abdominal'},
    {'en': 'lower back pain', 'ne': 'कम्मर दुख्ने', 'sub': 'Musculoskeletal & General'},
    {'en': 'checkup', 'ne': 'सामान्य जाँच', 'sub': 'General / Other'},
  ];

  // Specific Counseling Options (Yellow Form Page 2)
  static const List<String> counselingOptions = [
    'weak pelvic floor',
    'POP',
    'stress incontinence',
    'urge incontinence',
    'abdominal pain',
  ];

  // Pessary Types (Yellow Form Page 2)
  static const List<String> pessaryTypes = [
    'ring',
    'ring with support',
    'ring with knob',
  ];

  // Anamnesis Durations (Yellow Form Page 1)
  static const List<String> anamnesisDurations = [
    '< 1month',
    '< 1 year',
    '> 1 year',
    '> 5 years',
    '> 10 years',
  ];

  // Infertility Durations (Yellow Form Page 1 - Clinical threshold starts > 1 year)
  static const List<String> infertilityDurations = [
    '> 1 year',
    '> 5 years',
    '> 10 years',
  ];

  // Discharge Colors (Yellow Form Page 1)
  static const List<String> dischargeColors = [
    'white',
    'yellow',
    'green',
    'grey',
    'smelly',
  ];

  // Urinary Incontinence Types (Yellow Form Page 1)
  static const List<String> urinaryIncontinenceTypes = [
    'stress',
    'urge',
    'continuous flow',
  ];

  // Menstrual Problem Subtypes (Yellow Form Page 1)
  static const List<String> menstrualProblemTypes = [
    'dysmenorrhoea',
    'metrorrhagia',
    'menorrhagia',
    'postmenopausal bleeding',
  ];

  // Previous POP Treatment Options (Yellow Form Page 1)
  static const List<String> previousPopTreatments = [
    'pessary',
    'surgery',
  ];

  // Checkup Sub-Options (Yellow Form Page 1 Station 1)
  static const List<String> checkupSubOptions = [
    'routine screening',
  ];

  // Follow-up Destinations (Yellow Form Page 2)
  static const List<String> followUpDestinations = [
    'Health Post',
    'GynaeSupport Nurse',
  ];

  // Nepal Administrative Divisions
  static const List<String> nepalProvinces = [
    'Koshi',
    'Madhesh',
    'Bagmati',
    'Gandaki',
    'Lumbini',
    'Karnali',
    'Sudurpashchim',
  ];

  // Surgery Types (Station 6 / Outtake / Follow-up)
  static const List<String> surgeryTypes = [
    'Open surgery',
    'Laparoscopy',
    'Vaginal route',
  ];

  // Diagnosis Categories
  static const Map<String, String> diagnosisCategoryMap = {
    'atrophy vagina': 'Neoplasms & Structural',
    'bacterial vaginosis': 'Infections & STIs',
    'candid infection': 'Infections & STIs',
    'trichomonas': 'Infections & STIs',
    'PID': 'Infections & STIs',
    'cervicitis': 'Infections & STIs',
    'cervical polyp': 'Neoplasms & Structural',
    'cervical carcinoma': 'Neoplasms & Structural',
    'condylomata': 'Infections & STIs',
    'fistula': 'Pelvic Floor & Incontinence',
    'infertility': 'Endocrine & Reproductive',
    'myoma': 'Neoplasms & Structural',
    'cystitis': 'Infections & STIs',
    'lichen sclerosis': 'Neoplasms & Structural',
    'stress incontinence': 'Pelvic Floor & Incontinence',
    'ovarian tumor': 'Neoplasms & Structural',
    'urge incontinence': 'Pelvic Floor & Incontinence',
    'menstrual disorder': 'Endocrine & Reproductive',
    'weak pelvic floor muscle': 'Pelvic Floor & Incontinence',
    'pregnancy': 'Endocrine & Reproductive',
    'hypertonic pelvic floor muscle': 'Pelvic Floor & Incontinence',
  };

  static const List<String> diagnosisCategories = [
    'Pelvic Floor & Incontinence',
    'Infections & STIs',
    'Neoplasms & Structural',
    'Endocrine & Reproductive',
    'General / Other',
  ];

  // Medication Categories
  static const Map<String, String> medicationCategoryMap = {
    'clotrimazol (canesten)': 'Antibiotics & Antifungals',
    'estradiol crème': 'Hormonal & Steroids',
    'metronidazol': 'Antibiotics & Antifungals',
    'doxycycline': 'Antibiotics & Antifungals',
    'azithromycin': 'Antibiotics & Antifungals',
    'nitrofurantoine': 'Antibiotics & Antifungals',
    'medroxyprogesterone': 'Hormonal & Steroids',
    'ciproflox': 'Antibiotics & Antifungals',
    'mirasin': 'Urinary & General',
    'clobetasol': 'Hormonal & Steroids',
  };

  static const List<String> medicationCategories = [
    'Antibiotics & Antifungals',
    'Hormonal & Steroids',
    'Urinary & General',
    'Other / Custom',
  ];

  // ── Visit Reason Options (Yellow Form Page 1 Checkboxes) ──────────────────
  // Pure Nepali translation for each canonical visit reason:
  static const Map<String, String> visitReasonNepali = {
    'something hanging out':    'पाठेघर खस्ने',
    'discharge and or itching': 'योनी स्राव / चिलाउने',
    'problems passing urine':   'पिसाब सम्बन्धी समस्या',
    'problems passing stool':   'दिसा सम्बन्धी समस्या',
    'menstrual problem':        'महिनावारी सम्बन्धी समस्या',
    'infertility':              'बाँझोपन',
    'pain':                     'तल्लो पेट / कम्मर दुखाई',
    'checkup':                  'सामान्य जाँच',
  };

  // KEY   = stored value in PatientModel.reasonsForVisit (exact match)
  // VALUE = bilingual display label shown in UI, PDF, and OCR output
  // Format: English (नेपाली)
  static const Map<String, String> visitReasonOptions = {
    'something hanging out':    'something hanging out (पाठेघर खस्ने)',
    'discharge and or itching': 'discharge and or itching (योनी स्राव / चिलाउने)',
    'problems passing urine':   'problems passing urine (पिसाब सम्बन्धी समस्या)',
    'problems passing stool':   'problems passing stool (दिसा सम्बन्धी समस्या)',
    'menstrual problem':        'menstrual problem (महिनावारी सम्बन्धी समस्या)',
    'infertility':              'infertility (बाँझोपन)',
    'pain':                     'pain (तल्लो पेट / कम्मर दुखाई)',
    'checkup':                  'checkup (सामान्य जाँच)',
  };

  /// Returns a trimmed [customMedication] string, or null when blank.
  static String? normalizeCustomMedication(String? raw) {
    final clean = raw?.trim();
    return (clean != null && clean.isNotEmpty) ? clean : null;
  }

  static Set<String> _splitCustomMedicationTokens(String raw) {
    final full = raw.trim().toLowerCase();
    if (full.isEmpty) return const {};
    final tokens = <String>{full};
    for (final part in raw.split(RegExp(r'[,;\n]+'))) {
      final clean = part.trim().toLowerCase();
      if (clean.isNotEmpty) tokens.add(clean);
    }
    return tokens;
  }

  /// Returns [medications] deduplicated case-insensitively and excluding any entry
  /// already present in [customMedication].
  static List<String> deduplicateFormularyMedications(
    List<String> medications,
    String? customMedication,
  ) {
    final customClean = normalizeCustomMedication(customMedication);
    final customTokens = customClean != null
        ? _splitCustomMedicationTokens(customClean)
        : const <String>{};
    final seen = <String>{};
    final result = <String>[];
    for (final m in medications) {
      final clean = m.trim();
      if (clean.isEmpty) continue;
      final low = clean.toLowerCase();
      if (customTokens.contains(low)) continue;
      if (seen.add(low)) result.add(clean);
    }
    return result;
  }

  /// Combines formulary [medications] and [customMedication] without duplicates.
  /// Splits comma/semicolon/newline-separated custom medications so multi-drug
  /// OCR/manual "other medication" entries are counted and displayed individually.
  static List<String> combineUniqueMedications(
    List<String> medications,
    String? customMedication,
  ) {
    final result = <String>[...deduplicateFormularyMedications(medications, customMedication)];
    final seen = result.map((m) => m.trim().toLowerCase()).toSet();
    final customClean = normalizeCustomMedication(customMedication);
    if (customClean != null) {
      for (final part in customClean.split(RegExp(r'[,;\n]+'))) {
        final item = part.trim();
        if (item.isEmpty) continue;
        if (seen.add(item.toLowerCase())) {
          result.add(item);
        }
      }
    }
    return result;
  }

  /// Safely strips outer and nested parenthetical annotations (e.g.
  /// `'PID (तल्लो पेटको सुजन (PID))'` -> `'PID'`,
  /// `'candid infection (कन्डिडा (ढुसी) संक्रमण)'` -> `'candid infection'`).
  static String stripParentheses(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final buffer = StringBuffer();
    int depth = 0;
    for (int i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (ch == '(') {
        depth++;
      } else if (ch == ')') {
        if (depth > 0) depth--;
      } else if (depth == 0) {
        buffer.write(ch);
      }
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Normalizes marital status synonyms from OCR/manual entry into canonical values
  /// (`married`, `unmarried`, `widow`, `divorced`) or `''` if unspecified/blank.
  static String normalizeMaritalStatus(String? raw) {
    if (raw == null) return '';
    final s = raw.trim().toLowerCase();
    if (s.isEmpty || s == 'null' || s == 'n/a' || s == 'na' || s == 'unspecified' || s == 'unknown' || s == '-' || s == '—') {
      return '';
    }
    if (s == 'unmarried' || s == 'single' || s == 'never married' || s.contains('अविवाहित')) {
      return 'unmarried';
    }
    if (s == 'widow' || s == 'widowed' || s.contains('विधवा') || s.contains('एकल')) {
      return 'widow';
    }
    if (s == 'divorced' || s == 'separated' || s.contains('विच्छेद')) {
      return 'divorced';
    }
    if (s == 'married' || s.contains('विवाहित')) {
      return 'married';
    }
    return s;
  }

  /// Normalizes surgical referral hospital strings from OCR/manual entry into
  /// canonical values, rejecting placeholders like `'None'`/`'null'`/`'N/A'`.
  static String? normalizeSurgicalReferral(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim();
    if (clean.isEmpty) return null;
    final base = stripParentheses(clean).toLowerCase().replaceAll('.', '').trim();
    if (base.isEmpty || base == 'none' || base == 'null' || base == 'n/a' || base == 'na' || base == 'nil' || base == 'no' || base == '-' || base == '—') {
      return null;
    }
    if (base == 'model hosp' || base == 'model hospital') return 'Model Hospital';
    if (base == 'scheer memorial' || base == 'scheer memorial hospital' || base.contains('scheer')) {
      return 'Scheer Memorial Hospital';
    }
    if (base == 'loc government' ||
        base == 'local government' ||
        base == 'local government hospital' ||
        base == 'loc government hospital' ||
        base == 'local govt' ||
        base == 'local govt hospital' ||
        base == 'loc gov' ||
        base == 'local gov') {
      return 'Local Government Hospital';
    }
    return clean;
  }

  /// Normalizes Station 1 complaint sub-option spelling/legacy variants
  /// (e.g. `dysmenorroea` -> `dysmenorrhoea`, `routine wellness screening` -> `routine screening`).
  static String normalizeComplaintSubOption(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '';
    final low = clean.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (low == 'dysmenorroea' || low == 'dysmenorrhoea' || low == 'dysmenorrhea') {
      return 'dysmenorrhoea';
    }
    if (low == 'routine screening' ||
        low == 'routine wellness screening' ||
        low == 'wellness screening') {
      return 'routine screening';
    }
    return clean;
  }

  /// Formats a ring pessary size consistently without duplicate `'mm'` suffixes.
  static String formatPessarySize(
    String? rawSize, {
    bool includeUnit = true,
    String fallback = 'Standard',
  }) {
    final clean = rawSize?.trim() ?? '';
    if (clean.isEmpty) return fallback;
    final match = RegExp(r'^(\d+(?:\.\d+)?)\s*(?:mm)?$', caseSensitive: false).firstMatch(clean);
    if (match != null) {
      final numPart = match.group(1)!;
      return includeUnit ? '${numPart}mm' : numPart;
    }
    return clean;
  }

  /// Normalizes a Station 1 complaint string to its canonical key when known,
  /// otherwise returns trimmed lowercase text.
  static String canonicalComplaintKey(String raw) {
    final s = raw.toLowerCase().trim();
    if (s.isEmpty) return '';
    if (s.contains('prolapse') || s.contains('hanging') || s.contains('पाठेघर') || s.contains('mass per vagina')) {
      return 'prolapse';
    }
    if (s.contains('discharge') || s.contains('itching') || s.contains('स्राव') || s.contains('चिलाउने') || s.contains('पानी बग्ने')) {
      return 'discharge';
    }
    if (s.contains('urine') || s.contains('micturition') || s.contains('incontinence') || s.contains('पिसाब')) {
      return 'urine';
    }
    if (s.contains('stool') || s.contains('bowel') || s.contains('दिसा')) {
      return 'stool';
    }
    if (s.contains('menstrual') || s.contains('महिनावारी')) {
      return 'menstrual';
    }
    if (s.contains('infertility') || s.contains('बाँझोपन') || s.contains('निःसन्तान')) {
      return 'infertility';
    }
    if (s == 'lower_abdomen_pain' ||
        s.contains('abdomen') ||
        s.contains('abdominal') ||
        s.contains('pelvic heaviness') ||
        s.contains('तल्लो पेट') ||
        (s.contains('pain') && !s.contains('back'))) {
      return 'lower_abdomen_pain';
    }
    if (s == 'lower_back_pain' || s.contains('back') || s.contains('ढाड') || s.contains('कम्मर')) {
      return 'lower_back_pain';
    }
    if (s.contains('checkup') || s.contains('जाँच')) {
      return 'checkup';
    }
    return raw.trim();
  }

  /// Returns all complaint detail alias keys associated with [complaint].
  static Set<String> complaintDetailAliases(String complaint) {
    final lowerC = complaint.toLowerCase().trim();
    if (lowerC.isEmpty) return const {};
    final withSpaces = lowerC.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    final withUnderscores = lowerC.replaceAll(RegExp(r'[\s\-]+'), '_').trim();
    final aliases = <String>{complaint, lowerC, withSpaces, withUnderscores};
    if (lowerC.contains('hanging') || lowerC.contains('prolapse') || lowerC.contains('mass per vagina')) {
      aliases.addAll(['prolapse', 'something hanging out', 'something_hanging_out']);
    } else if (lowerC.contains('discharge') || lowerC.contains('itching') || lowerC.contains('white') || lowerC.contains('foul')) {
      aliases.addAll(['discharge', 'discharge and or itching', 'discharge_and_or_itching', 'discharge / itching', 'discharge___itching', 'discharge_itching']);
    } else if (lowerC.contains('urine') || lowerC.contains('micturition') || lowerC.contains('incontinence')) {
      aliases.addAll(['urine', 'problems passing urine', 'problems_passing_urine']);
    } else if (lowerC.contains('stool') || lowerC.contains('bowel')) {
      aliases.addAll(['stool', 'problems passing stool', 'problems_passing_stool']);
    } else if (lowerC.contains('menstrual')) {
      aliases.addAll(['menstrual', 'menstrual problem', 'menstrual_problem']);
    } else if (lowerC.contains('infertility')) {
      aliases.addAll(['infertility']);
    } else if (lowerC.contains('abdomen') || lowerC.contains('abdominal') || lowerC.contains('pelvic heaviness')) {
      aliases.addAll(['lower_abdomen_pain', 'lower abdomen pain']);
    } else if (lowerC.contains('back')) {
      aliases.addAll(['lower_back_pain', 'lower back pain']);
    } else if (lowerC == 'pain') {
      aliases.addAll(['pain']);
    } else if (lowerC.contains('checkup')) {
      aliases.addAll(['checkup']);
    }
    return aliases;
  }

  /// Returns true when two complaint keys/labels refer to the same clinical symptom.
  static bool complaintsReferToSameSymptom(String a, String b) {
    final aLow = a.toLowerCase().trim();
    final bLow = b.toLowerCase().trim();
    if (aLow.isEmpty || bLow.isEmpty) return false;
    if (aLow == bLow) return true;
    final ca = canonicalComplaintKey(aLow).toLowerCase();
    final cb = canonicalComplaintKey(bLow).toLowerCase();
    return ca.isNotEmpty && ca == cb;
  }

  /// Folds common diacritics / French-English variants (e.g. `estradiol crème` -> `estradiol cream`)
  /// so formulary medications match and deduplicate accurately across OCR and Master Data.
  static String foldAccents(String input) {
    return input
        .toLowerCase()
        .replaceAll('crème', 'cream')
        .replaceAll(RegExp(r'[àáâãäå]'), 'a')
        .replaceAll(RegExp(r'[èéêë]'), 'e')
        .replaceAll(RegExp(r'[ìíîï]'), 'i')
        .replaceAll(RegExp(r'[òóôõö]'), 'o')
        .replaceAll(RegExp(r'[ùúûü]'), 'u')
        .replaceAll('creme', 'cream');
  }

  static const Set<String> _metaAnamnesisKeys = {
    'clinicalcomplaints',
    'clinical_complaints',
    'complaintsduration',
    'complaints_duration',
    'reasons',
    'new_issues',
    'newissues',
    'visitreasons',
  };

  /// Extracts active, structured Station 1 complaints from an `anamnesis_json` map,
  /// reading both list keys (`clinicalComplaints`, `clinical_complaints`, `reasons`)
  /// and active map-keyed complaint objects (`present: true`, `active: true`, or
  /// meaningful detail fields), while ignoring unchecked (`present: false`/`active: false`)
  /// entries and metadata keys.
  static List<String> extractActiveAnamnesisComplaints(Map<dynamic, dynamic> anamnesis) {
    final active = <String>{};
    final cc = anamnesis['clinicalComplaints'] ?? anamnesis['clinical_complaints'];
    if (cc is List) {
      for (final item in cc) {
        final s = item?.toString().trim().toLowerCase().replaceAll('_', ' ') ?? '';
        if (s.isNotEmpty) active.add(s);
      }
    }
    final reasons = anamnesis['reasons'];
    if (reasons is List) {
      for (final item in reasons) {
        final s = item?.toString().trim().toLowerCase().replaceAll('_', ' ') ?? '';
        if (s.isNotEmpty) active.add(s);
      }
    }
    for (final entry in anamnesis.entries) {
      final kNorm = entry.key.toString().trim().toLowerCase();
      if (_metaAnamnesisKeys.contains(kNorm)) continue;
      if (entry.value is Map) {
        final m = entry.value as Map;
        final isExplicitFalse = m['active'] == false || m['present'] == false;
        final hasDetails = hasMeaningfulComplaintDetail(m);
        if (!isExplicitFalse && (m['active'] == true || m['present'] == true || hasDetails)) {
          final cleanK = kNorm.replaceAll('_', ' ').trim();
          if (cleanK.isNotEmpty) active.add(cleanK);
        }
      }
    }
    return active.toList();
  }

  /// Returns true when a complaint detail map contains actual recorded findings
  /// (duration, remarks, or sub-options), excluding empty placeholder objects.
  static bool hasMeaningfulComplaintDetail(Map<dynamic, dynamic> detail) {
    String cleanStr(dynamic v) {
      final s = v?.toString().trim() ?? '';
      return (s.isEmpty || s.toLowerCase() == 'null') ? '' : s;
    }

    if (cleanStr(detail['duration']).isNotEmpty) return true;
    if (cleanStr(detail['remarks']).isNotEmpty) return true;
    final rawSub = detail['subOption'] ?? detail['subOptions'] ?? detail['options'];
    if (rawSub is List) {
      return rawSub.any((e) => cleanStr(e).isNotEmpty);
    }
    return cleanStr(rawSub).isNotEmpty;
  }
}

