import 'dart:convert';
import '../core/constants/clinical_constants.dart';
import '../core/utils/nepali_date_helper.dart';
import 'doctor_profile.dart';
import 'nurse_profile.dart';

class PatientModel {
  final String id; // UUID
  final String patientId; // Auto-generated human-readable ID: GC-[CampCode]-[Year]-[Seq]
  final String campId;
  final String campCode;
  final DateTime intakeDate;
  
  // Demographics (Yellow Form Page 1)
  final String firstName;
  final String surname;
  final int age;
  final String? spouseOrFatherName; // Father if age < 20, Husband if age >= 20
  final String? relationshipType; // 'Father', 'Husband', 'Mother', 'Guardian', 'Other'
  final String mobile;
  final String province;
  final String district;
  final String municipality;
  final String ward;
  final String? contactPerson;
  final String? contactMobile;
  final String maritalStatus; // 'married', 'widow', 'unmarried', 'divorced'
  final int? maritalAge;

  // Primary reasons for visit (multi-select checkboxes from Yellow Form)
  final List<String> reasonsForVisit;
  
  // Consents
  final bool consentTreatment;
  final bool consentStoreMedicalInfo;

  // Metadata & Sync State
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String createdByUserId;
  final String createdByDeviceId;
  final String tenantId;
  final bool isSynced;
  final DateTime? syncedAt;

  /// Transient fields — populated by repository JOIN, not stored in DB.
  final bool hasClinicalVisit;
  final bool? hasStation1;
  final bool? hasStation2;
  final bool? hasStation3To6;
  final bool isFollowUp;
  final int? highestPopStage;
  final List<String> diagnoses;
  final bool? surgeryDone;
  final String? surgeryType;
  final String? primaryDoctorName;
  final List<String> attendingDoctorNames;
  final String? primaryNurseName;
  final List<String> attendingNurseNames;
  final List<String> medications;
  final String? customMedication;
  final List<String> counseling;
  final String? pessaryType;
  final String? pessarySize;
  final String? surgicalReferral;
  final String? treatmentLevel;
  final List<String> clinicalComplaints;

  const PatientModel({
    required this.id,
    required this.patientId,
    required this.campId,
    required this.campCode,
    required this.intakeDate,
    required this.firstName,
    required this.surname,
    required this.age,
    this.spouseOrFatherName,
    this.relationshipType,
    required this.mobile,
    this.province = 'Bagmati',
    this.district = '',
    this.municipality = '',
    required this.ward,
    this.contactPerson,
    this.contactMobile,
    this.maritalStatus = 'married',
    this.maritalAge,
    this.reasonsForVisit = const [],
    this.consentTreatment = true,
    this.consentStoreMedicalInfo = true,
    required this.createdAt,
    this.updatedAt,
    required this.createdByUserId,
    required this.createdByDeviceId,
    this.tenantId = 'tenant_default',
    this.isSynced = false,
    this.syncedAt,
    this.hasClinicalVisit = false,
    this.hasStation1,
    this.hasStation2,
    this.hasStation3To6,
    this.isFollowUp = false,
    this.highestPopStage,
    this.diagnoses = const [],
    this.surgeryDone,
    this.surgeryType,
    this.primaryDoctorName,
    this.attendingDoctorNames = const [],
    this.primaryNurseName,
    this.attendingNurseNames = const [],
    this.medications = const [],
    this.customMedication,
    this.counseling = const [],
    this.pessaryType,
    this.pessarySize,
    this.surgicalReferral,
    this.treatmentLevel,
    this.clinicalComplaints = const [],
  });

  /// Normalizes consultation / treatment level to canonical keys ('counseling' or 'gyno_checkup')
  static String? normalizeTreatmentLevel(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');
    if (clean.isEmpty || clean == 'none' || clean == 'unassigned' || clean == 'null') return null;
    if (clean.contains('counsel') || clean.contains('council') || clean.contains('काउन्सिलिङ')) {
      return 'counseling';
    }
    if (clean.contains('gyno') || clean.contains('full') || clean.contains('checkup') || clean.contains('गाइनो') || clean.contains('पूर्ण')) {
      return 'gyno_checkup';
    }
    return clean;
  }

  String get fullName => '$firstName $surname'.trim();

  /// True when the recorded guardian is the patient's Father rather than Husband/Guardian.
  /// Respects explicit [relationshipType] first and avoids treating blank OCR age (`0`) as `< 20`.
  bool get isFatherGuardian {
    final rel = relationshipType?.trim().toLowerCase() ?? '';
    if (rel == 'father') return true;
    if (rel == 'husband' || rel == 'mother' || rel == 'guardian' || rel == 'other') return false;
    final m = maritalStatus.trim().toLowerCase();
    if (m == 'unmarried') return true;
    if (m == 'married' || m == 'widow' || m == 'divorced') return false;
    return age > 0 && age < 20;
  }

  /// Display header for the family/guardian column (e.g. "Father's Name", "Husband's Name", "Guardian's Name").
  String get guardianRoleLabel {
    final rel = relationshipType?.trim() ?? '';
    final relLower = rel.toLowerCase();
    if (relLower == 'father') return "Father's Name";
    if (relLower == 'husband') return "Husband's Name";
    if (relLower == 'mother') return "Mother's Name";
    if (relLower == 'guardian') return "Guardian's Name";
    if (rel.isNotEmpty && relLower != 'null' && relLower != 'other') {
      return "$rel's Name";
    }
    final m = maritalStatus.trim().toLowerCase();
    if (m == 'unmarried') return "Father's Name";
    if (m == 'married' || m == 'widow' || m == 'divorced') return "Husband's Name";
    if (age > 0 && age < 20) return "Father's Name";
    if (age >= 20) return "Husband's Name";
    return "Guardian's Name";
  }

  /// Short role title for compact info rows ("Father", "Husband", "Mother", "Guardian").
  String get guardianShortRoleLabel {
    final rel = relationshipType?.trim() ?? '';
    final relLower = rel.toLowerCase();
    if (relLower == 'father') return 'Father';
    if (relLower == 'husband') return 'Husband';
    if (relLower == 'mother') return 'Mother';
    if (relLower == 'guardian') return 'Guardian';
    if (rel.isNotEmpty && relLower != 'null') return rel;
    final m = maritalStatus.trim().toLowerCase();
    if (m == 'unmarried') return 'Father';
    if (m == 'married' || m == 'widow' || m == 'divorced') return 'Husband';
    if (age > 0 && age < 20) return 'Father';
    if (age >= 20) return 'Husband';
    return 'Guardian';
  }

  /// Station 1 (Intake & Anamnesis) completion indicator.
  bool get hasStation1Completed =>
      hasStation1 ??
      (reasonsForVisit.isNotEmpty || clinicalComplaints.isNotEmpty || hasClinicalVisit);

  /// Station 2 (Pelvic Examination & POP Staging) completion indicator.
  bool get hasStation2Completed =>
      hasStation2 ?? (highestPopStage != null);

  /// Stations 3–6 (Labs/Vitals, Conclusion/Diagnosis, Treatment & Outtake) completion indicator.
  bool get hasStation3To6Completed =>
      hasStation3To6 ??
      (diagnoses.isNotEmpty ||
          medications.isNotEmpty ||
          (customMedication?.trim().isNotEmpty ?? false) ||
          counseling.isNotEmpty ||
          (pessaryType?.trim().isNotEmpty ?? false) ||
          (pessarySize?.trim().isNotEmpty ?? false) ||
          (surgicalReferral?.trim().isNotEmpty ?? false) ||
          surgeryDone == true);
  bool get isCounseling {
    final norm = normalizeTreatmentLevel(treatmentLevel);
    return norm == 'counseling' || norm == 'council_level';
  }
  bool get isGynocheckup {
    final norm = normalizeTreatmentLevel(treatmentLevel);
    return norm == 'gyno_checkup' || norm == 'full_check_up';
  }
  bool get isCouncilLevel => isCounseling;
  bool get isFullCheckUp => isGynocheckup;
  bool get isUnassigned => !isCounseling && !isGynocheckup;
  String get consultationLabel => isCounseling ? 'Counseling' : (isGynocheckup ? 'Gynocheckup' : 'Unassigned');
  String get treatmentLabel => consultationLabel;

  /// Aggregated list of treatments, medications, pessary fittings, and counseling
  List<String> get treatments {
    final list = ClinicalConstants.combineUniqueMedications(medications, customMedication);
    if (pessarySize != null && pessarySize!.trim().isNotEmpty) {
      list.add('Pessary: ${pessaryType ?? "Ring"} ${ClinicalConstants.formatPessarySize(pessarySize)}');
    } else if (pessaryType != null && pessaryType!.trim().isNotEmpty) {
      list.add('Pessary: $pessaryType');
    }
    if (counseling.isNotEmpty) list.addAll(counseling);
    if (surgicalReferral != null && surgicalReferral!.trim().isNotEmpty) {
      list.add('Referral: $surgicalReferral');
    }
    return list;
  }

  /// Checks duplicate criteria according to specifications:
  /// Match mobile OR (match full name + age +/- 1 + ward + father/husband)
  bool matchesDuplicateCriteria({
    required String testMobile,
    required String testFirstName,
    required String testSurname,
    required int testAge,
    required String testWard,
    String? testSpouseOrFather,
  }) {
    // Exact phone match (if provided)
    if (mobile.isNotEmpty && testMobile.isNotEmpty && mobile == testMobile) {
      return true;
    }

    // Name + Ward + Age match
    final nameMatches = (firstName.toLowerCase() == testFirstName.toLowerCase()) &&
        (surname.toLowerCase() == testSurname.toLowerCase());
    final ageNear = (age - testAge).abs() <= 1;
    final wardMatches = ward.trim() == testWard.trim();

    if (nameMatches && wardMatches && ageNear) {
      if (spouseOrFatherName != null && testSpouseOrFather != null) {
        if (spouseOrFatherName!.toLowerCase().trim() == testSpouseOrFather.toLowerCase().trim()) {
          return true;
        }
      } else {
        return true;
      }
    }

    return false;
  }

  PatientModel copyWith({
    String? id,
    String? patientId,
    String? campId,
    String? campCode,
    DateTime? intakeDate,
    String? firstName,
    String? surname,
    int? age,
    String? spouseOrFatherName,
    String? relationshipType,
    String? mobile,
    String? province,
    String? district,
    String? municipality,
    String? ward,
    String? contactPerson,
    String? contactMobile,
    String? maritalStatus,
    int? maritalAge,
    List<String>? reasonsForVisit,
    bool? consentTreatment,
    bool? consentStoreMedicalInfo,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdByUserId,
    String? createdByDeviceId,
    String? tenantId,
    bool? isSynced,
    DateTime? syncedAt,
    bool? hasClinicalVisit,
    bool? hasStation1,
    bool? hasStation2,
    bool? hasStation3To6,
    bool? isFollowUp,
    int? highestPopStage,
    List<String>? diagnoses,
    bool? surgeryDone,
    String? surgeryType,
    String? primaryDoctorName,
    List<String>? attendingDoctorNames,
    String? primaryNurseName,
    List<String>? attendingNurseNames,
    List<String>? medications,
    String? customMedication,
    List<String>? counseling,
    String? pessaryType,
    String? pessarySize,
    String? surgicalReferral,
    String? treatmentLevel,
    List<String>? clinicalComplaints,
    bool clearTreatmentLevel = false,
    bool clearMaritalAge = false,
  }) {
    return PatientModel(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      campId: campId ?? this.campId,
      campCode: campCode ?? this.campCode,
      intakeDate: intakeDate ?? this.intakeDate,
      firstName: firstName ?? this.firstName,
      surname: surname ?? this.surname,
      age: age ?? this.age,
      spouseOrFatherName: spouseOrFatherName ?? this.spouseOrFatherName,
      relationshipType: relationshipType ?? this.relationshipType,
      mobile: mobile ?? this.mobile,
      province: province ?? this.province,
      district: district ?? this.district,
      municipality: municipality ?? this.municipality,
      ward: ward ?? this.ward,
      contactPerson: contactPerson ?? this.contactPerson,
      contactMobile: contactMobile ?? this.contactMobile,
      maritalStatus: maritalStatus ?? this.maritalStatus,
      maritalAge: clearMaritalAge ? null : (maritalAge ?? this.maritalAge),
      reasonsForVisit: reasonsForVisit ?? this.reasonsForVisit,
      consentTreatment: consentTreatment ?? this.consentTreatment,
      consentStoreMedicalInfo: consentStoreMedicalInfo ?? this.consentStoreMedicalInfo,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByDeviceId: createdByDeviceId ?? this.createdByDeviceId,
      tenantId: tenantId ?? this.tenantId,
      isSynced: isSynced ?? this.isSynced,
      syncedAt: syncedAt ?? this.syncedAt,
      hasClinicalVisit: hasClinicalVisit ?? this.hasClinicalVisit,
      hasStation1: hasStation1 ?? this.hasStation1,
      hasStation2: hasStation2 ?? this.hasStation2,
      hasStation3To6: hasStation3To6 ?? this.hasStation3To6,
      isFollowUp: isFollowUp ?? this.isFollowUp,
      highestPopStage: highestPopStage ?? this.highestPopStage,
      diagnoses: diagnoses ?? this.diagnoses,
      surgeryDone: surgeryDone ?? this.surgeryDone,
      surgeryType: surgeryType ?? this.surgeryType,
      primaryDoctorName: primaryDoctorName ?? this.primaryDoctorName,
      attendingDoctorNames: attendingDoctorNames ?? this.attendingDoctorNames,
      primaryNurseName: primaryNurseName ?? this.primaryNurseName,
      attendingNurseNames: attendingNurseNames ?? this.attendingNurseNames,
      medications: medications ?? this.medications,
      customMedication: customMedication ?? this.customMedication,
      counseling: counseling ?? this.counseling,
      pessaryType: pessaryType ?? this.pessaryType,
      pessarySize: pessarySize ?? this.pessarySize,
      surgicalReferral: surgicalReferral ?? this.surgicalReferral,
      treatmentLevel: clearTreatmentLevel ? null : (normalizeTreatmentLevel(treatmentLevel) ?? normalizeTreatmentLevel(this.treatmentLevel)),
      clinicalComplaints: clinicalComplaints ?? this.clinicalComplaints,
    );
  }

  /// Generates the standard 5-digit numeric Patient ID (e.g., '00001').
  /// Optional [campCode] and [year] parameters are retained for call-site compatibility.
  static String generatePatientId({
    String campCode = '',
    required int sequenceNumber,
    int? year,
  }) {
    final safeSeq = sequenceNumber < 1 ? 1 : sequenceNumber;
    return safeSeq.toString().padLeft(5, '0');
  }

  /// Returns true when [id] is a human-readable Patient Token ID (5-digit numeric or legacy GC-*)
  /// rather than an internal record UUID.
  static bool isHumanTokenId(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(r'^\d{1,8}$').hasMatch(trimmed) ||
        trimmed.toUpperCase().startsWith('GC-');
  }

  /// Checks if a string conforms to a valid Patient ID format:
  /// - 5+ digit numeric ID (e.g., '00001', '100000'), OR
  /// - Legacy historical GC-[CAMP]-[YEAR]-[5 DIGITS] / GC-* token
  static bool isValidPatientIdFormat(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(r'^\d{5,}$').hasMatch(trimmed) ||
        RegExp(r'^GC-[A-Za-z0-9_-]+-\d{4}-\d{5}$', caseSensitive: false).hasMatch(trimmed) ||
        RegExp(r'^GC-[A-Za-z0-9_-]{2,}$', caseSensitive: false).hasMatch(trimmed);
  }

  /// Normalizes Devanagari digits (०-९) to ASCII digits (0-9)
  static String _devanagariToAscii(String input) {
    const dev = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
    var out = input;
    for (int i = 0; i < dev.length; i++) {
      out = out.replaceAll(dev[i], i.toString());
    }
    return out;
  }

  /// Normalizes raw input from OCR or manual entry into canonical 5-digit format ('00042'),
  /// while preserving existing historical 'GC-...' IDs untouched.
  /// - Returns '' if input is blank or unfilled boxes (signaling automatic sequential generation).
  /// - Converts numeric sequence (e.g., '42', '00042', '४२', '0 0 0 4 2') into '00042'.
  /// - Preserves valid historical 'GC-[CODE]-[YEAR]-[SEQ]' strings as 'GC-[CODE]-[YEAR]-[5-DIGIT-SEQ]'.
  static String normalizePatientId({
    required String rawInput,
    String campCode = '',
    int? year,
  }) {
    var clean = _devanagariToAscii(rawInput).trim();
    if (clean.isEmpty || clean.toLowerCase() == 'null' || clean == '—' || clean == '-') return '';

    // Strip unfilled character box glyphs (□, ☐, [ ])
    clean = clean.replaceAll(RegExp(r'[□☐▣▢]+|\[\s*\]'), '').trim();
    if (clean.isEmpty) return '';

    // Strip optional "|visitDate" or "|P1"/"|P2" suffix from QR codes (e.g. "00042|2026-11-25", "00101|P1", "BLANK|P2")
    if (clean.contains('|')) {
      clean = clean.split('|').first.trim();
    }

    // Strip common OCR/form label prefixes like "Token No:", "Patient ID:", "Form No:", "बिरामी टोकन नं:", etc.
    clean = clean.replaceFirst(
      RegExp(
        r'^(encounter\s*token\s*id|patient\s*token\s*id|patient\s*id|form\s*no\.?|form\s*id|form|token\s*no\.?|token\s*id|token|reg\.?\s*no\.?|बिरामी\s*टोकन\s*(?:नं\.?)?|टोकन\s*(?:नं\.?)?|id|no\.?|#)\s*[:#\-]?\s*',
        caseSensitive: false,
      ),
      '',
    ).trim();
    if (clean.isEmpty) return '';

    // Strip trailing or leading Yellow Form page tags (e.g., "00101-P1", "00101 • P2", "GC-KTM01-2026-00042-P1")
    clean = clean.replaceFirst(
      RegExp(
        r'[\s•·\-_:/\(]+(?:page\s*|pg\s*|p\s*)[12](?:\s*(?:of\s*2|/2))?\)?\s*$',
        caseSensitive: false,
      ),
      '',
    ).trim();
    clean = clean.replaceFirst(
      RegExp(r'^(?:page\s*|pg\s*|p\s*)[12][\s•·\-_:]+', caseSensitive: false),
      '',
    ).trim();
    if (clean.isEmpty ||
        RegExp(
          r'^(?:blank|p\s*1|p\s*2|page\s*1|page\s*2)$',
          caseSensitive: false,
        ).hasMatch(clean)) {
      return '';
    }

    // Reject accidental YYYY-MM-DD BS/AD date reads (e.g. '2083-07-19' or '2026-11-25')
    if (RegExp(r'^20\d{2}[\s/\-]\d{1,2}[\s/\-]\d{1,2}(\s*BS)?$', caseSensitive: false).hasMatch(clean)) {
      return '';
    }

    // Collapse spaced pure digits from segmented boxes (e.g., '0 0 0 4 2' -> '00042')
    if (RegExp(r'^\d(\s+\d){1,7}$').hasMatch(clean)) {
      clean = clean.replaceAll(RegExp(r'\s+'), '');
    }

    // Normalize slashes and spaces around separators into hyphens
    var upper = clean.toUpperCase().replaceAll(RegExp(r'[\s/\\]+'), '-').replaceAll(RegExp(r'-+'), '-');
    upper = upper.replaceAll(RegExp(r'^-+|-+$'), '');
    if (upper.isEmpty) return '';

    // 1. Preserve historical 'GC-...' records untouched when explicitly prefixed with 'GC-'
    if (upper.startsWith('GC-')) {
      // Unfilled template prefix like 'GC-KTM01-2026' or 'GC-2026' with no sequence -> treat as blank
      if (RegExp(r'^GC-([A-Za-z0-9_]+-)?20\d{2}$').hasMatch(upper)) {
        return '';
      }
      // Short 'GC-42' -> normalize to 5-digit '00042'
      final gcDigitsOnly = RegExp(r'^GC-(\d{1,8})$').firstMatch(upper);
      if (gcDigitsOnly != null) {
        final seq = int.tryParse(gcDigitsOnly.group(1)!) ?? 1;
        return generatePatientId(sequenceNumber: seq);
      }
      // Full historical 'GC-[CODE]-[YEAR]-[SEQ]' -> keep canonical 'GC-...' without migrating
      final effectiveYear = year ?? DateTime.now().year;
      final matchHistorical = RegExp(r'^GC-([A-Za-z0-9_]+)-(\d{2,4})-(\d{1,6})$').firstMatch(upper);
      if (matchHistorical != null) {
        final code = matchHistorical.group(1)!;
        var yr = int.tryParse(matchHistorical.group(2)!) ?? effectiveYear;
        if (yr < 100) {
          yr = 2000 + yr;
        }
        final seqNum = int.tryParse(matchHistorical.group(3)!) ?? 1;
        return 'GC-$code-$yr-${seqNum.toString().padLeft(5, '0')}';
      }
      return upper;
    }

    // 2. Pure numeric input (e.g., '42', '00042', '100000') -> 5-digit zero-padded string
    final digitsOnly = upper.replaceAll(RegExp(r'[^0-9]'), '');
    if (upper == digitsOnly && digitsOnly.isNotEmpty) {
      // Guard against 10-digit Nepali mobile phone numbers (96xxxxxxxx / 97xxxxxxxx / 98xxxxxxxx)
      if (digitsOnly.length == 10 &&
          (digitsOnly.startsWith('96') || digitsOnly.startsWith('97') || digitsOnly.startsWith('98'))) {
        return '';
      }
      // Reject garbled 9+ digit numbers that aren't valid 5-8 digit patient token sequences
      if (digitsOnly.length > 8) {
        return '';
      }
      if (digitsOnly.length <= 8) {
        final seq = int.tryParse(digitsOnly);
        if (seq != null && seq > 0) {
          return generatePatientId(sequenceNumber: seq);
        }
        if (seq == 0) return '';
      }
    }

    // 3. Partial camp/year + sequence without 'GC-' (e.g., 'KTM01-0012' or '2026-0015') -> extract 5-digit sequence
    final matchTrailingSeq = RegExp(r'^[A-Za-z0-9_]+-(\d{1,8})$').firstMatch(upper);
    if (matchTrailingSeq != null) {
      final seqNum = int.tryParse(matchTrailingSeq.group(1)!);
      if (seqNum != null && seqNum > 0) {
        return generatePatientId(sequenceNumber: seqNum);
      }
    }

    final matchLeadingSeq = RegExp(r'^(\d{1,8})-20\d{2}$').firstMatch(upper);
    if (matchLeadingSeq != null) {
      final seqNum = int.tryParse(matchLeadingSeq.group(1)!);
      if (seqNum != null && seqNum > 0) {
        return generatePatientId(sequenceNumber: seqNum);
      }
    }

    return upper;
  }

  static String _encodeListColumn(List<String> items) {
    final cleaned = items.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (cleaned.isEmpty) return '';
    if (cleaned.any((e) => e.contains(',') || e.startsWith('['))) {
      return jsonEncode(cleaned);
    }
    return cleaned.join(',');
  }

  static List<String> _decodeListColumn(dynamic raw, {List<String> Function(String)? splitter}) {
    if (raw == null) return [];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return [];
    if (str.startsWith('[')) {
      try {
        final decoded = jsonDecode(str);
        if (decoded is List) {
          return decoded.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
        }
      } catch (_) {}
    }
    final parts = splitter != null ? splitter(str) : str.split(',');
    return parts.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patient_id': patientId,
      'camp_id': campId,
      'camp_code': campCode,
      'intake_date': NepaliDateHelper.formatCalendarDateForStorage(intakeDate),
      'first_name': firstName,
      'surname': surname,
      'age': age,
      'spouse_or_father_name': spouseOrFatherName,
      'relationship_type': relationshipType,
      'mobile': mobile,
      'province': province,
      'district': district,
      'municipality': municipality,
      'ward': ward,
      'contact_person': contactPerson,
      'contact_mobile': contactMobile,
      'marital_status': maritalStatus,
      'marital_age': maritalAge,
      'reasons_for_visit': _encodeListColumn(reasonsForVisit),
      'consent_treatment': consentTreatment ? 1 : 0,
      'consent_store_medical_info': consentStoreMedicalInfo ? 1 : 0,
      'treatment_level': normalizeTreatmentLevel(treatmentLevel),
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt?.toUtc().toIso8601String(),
      'created_by_user_id': createdByUserId,
      'created_by_device_id': createdByDeviceId,
      'tenant_id': tenantId,
      'is_synced': isSynced ? 1 : 0,
      'synced_at': syncedAt?.toUtc().toIso8601String(),
    };
  }

  factory PatientModel.fromMap(Map<String, dynamic> map) {
    return PatientModel(
      id: map['id'] as String,
      patientId: map['patient_id'] as String,
      campId: map['camp_id'] as String,
      campCode: map['camp_code'] as String? ?? '',
      intakeDate: NepaliDateHelper.parseStoredCalendarDate(map['intake_date']) ?? DateTime.now(),
      firstName: map['first_name'] as String,
      surname: map['surname'] as String,
      age: map['age'] as int,
      spouseOrFatherName: map['spouse_or_father_name'] as String?,
      relationshipType: map['relationship_type'] as String?,
      mobile: map['mobile'] as String? ?? '',
      province: map['province'] as String? ?? 'Bagmati',
      district: map['district'] as String? ?? '',
      municipality: map['municipality'] as String? ?? '',
      ward: map['ward'] as String? ?? '',
      contactPerson: map['contact_person'] as String?,
      contactMobile: map['contact_mobile'] as String?,
      maritalStatus: map['marital_status'] as String? ?? '',
      maritalAge: map['marital_age'] as int?,
      reasonsForVisit: _decodeListColumn(map['reasons_for_visit']),
      consentTreatment: (map['consent_treatment'] is int)
          ? (map['consent_treatment'] as int) == 1
          : (map['consent_treatment'] as bool? ?? true),
      consentStoreMedicalInfo: (map['consent_store_medical_info'] is int)
          ? (map['consent_store_medical_info'] as int) == 1
          : (map['consent_store_medical_info'] as bool? ?? true),
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
      updatedAt: map['updated_at'] != null ? DateTime.tryParse(map['updated_at'] as String) : null,
      createdByUserId: map['created_by_user_id'] as String? ?? '',
      createdByDeviceId: map['created_by_device_id'] as String? ?? '',
      tenantId: map['tenant_id'] as String? ?? 'tenant_default',
      isSynced: (map['is_synced'] is int)
          ? (map['is_synced'] as int) == 1
          : (map['is_synced'] as bool? ?? false),
      syncedAt: map['synced_at'] != null ? DateTime.tryParse(map['synced_at'] as String) : null,
      // Transient JOIN columns — present when loaded via getPatientsByCamp
      hasClinicalVisit: (map['has_clinical_visit'] as int? ?? 0) == 1,
      hasStation1: map.containsKey('has_station_1')
          ? ((map['has_station_1'] as int? ?? 0) == 1 || map['has_station_1'] == true)
          : null,
      hasStation2: map.containsKey('has_station_2')
          ? ((map['has_station_2'] as int? ?? 0) == 1 || map['has_station_2'] == true)
          : null,
      hasStation3To6: map.containsKey('has_station_3_to_6')
          ? ((map['has_station_3_to_6'] as int? ?? 0) == 1 || map['has_station_3_to_6'] == true)
          : null,
      isFollowUp: (map['is_follow_up'] as int? ?? 0) == 1 || map['is_follow_up'] == true,
      highestPopStage: map['highest_pop_stage'] as int?,
      diagnoses: map['diagnoses'] != null
          ? (map['diagnoses'] is String
              ? (() {
                  try {
                    final decoded = jsonDecode(map['diagnoses'] as String);
                    if (decoded is List) return decoded.map((e) => e.toString()).toList();
                  } catch (_) {}
                  return (map['diagnoses'] as String).split(',').where((s) => s.isNotEmpty).toList();
                })()
              : (map['diagnoses'] as List).map((e) => e.toString()).toList())
          : const [],
      surgeryDone: map['surgery_done'] != null ? (map['surgery_done'] == 1 || map['surgery_done'] == true) : null,
      surgeryType: map['surgery_type'] as String?,
      primaryDoctorName: (map['primary_doctor_name'] as String?)?.trim().isNotEmpty == true
          ? (map['primary_doctor_name'] as String).trim()
          : null,
      attendingDoctorNames: () {
        final list = _decodeListColumn(map['attending_doctor_names'], splitter: DoctorProfile.splitList);
        if (list.isNotEmpty) return list;
        final prim = (map['primary_doctor_name'] as String?)?.trim() ?? '';
        return prim.isNotEmpty ? [prim] : const <String>[];
      }(),
      primaryNurseName: (map['primary_nurse_name'] as String?)?.trim().isNotEmpty == true
          ? (map['primary_nurse_name'] as String).trim()
          : null,
      attendingNurseNames: () {
        final list = _decodeListColumn(map['attending_nurse_names'], splitter: NurseProfile.splitList);
        if (list.isNotEmpty) return list;
        final prim = (map['primary_nurse_name'] as String?)?.trim() ?? '';
        return prim.isNotEmpty ? [prim] : const <String>[];
      }(),
      medications: map['medications'] != null
          ? (map['medications'] is String
              ? (() {
                  try {
                    final decoded = jsonDecode(map['medications'] as String);
                    if (decoded is List) return decoded.map((e) => e.toString()).toList();
                  } catch (_) {}
                  return (map['medications'] as String).split(',').where((s) => s.isNotEmpty).toList();
                })()
              : (map['medications'] as List).map((e) => e.toString()).toList())
          : const [],
      customMedication: map['custom_medication'] as String?,
      counseling: map['counseling'] != null
          ? (map['counseling'] is String
              ? (() {
                  try {
                    final decoded = jsonDecode(map['counseling'] as String);
                    if (decoded is List) return decoded.map((e) => e.toString()).toList();
                  } catch (_) {}
                  return (map['counseling'] as String).split(',').where((s) => s.isNotEmpty).toList();
                })()
              : (map['counseling'] as List).map((e) => e.toString()).toList())
          : const [],
      pessaryType: map['pessary_type'] as String?,
      pessarySize: map['pessary_size'] as String?,
      surgicalReferral: map['surgical_referral'] as String?,
      treatmentLevel: normalizeTreatmentLevel(map['treatment_level'] as String?),
      clinicalComplaints: (map['anamnesis_json'] ?? map['anamnesis_complaints']) != null
          ? (() {
              final raw = map['anamnesis_json'] ?? map['anamnesis_complaints'];
              if (raw is String && raw.trim().isNotEmpty) {
                try {
                  final decoded = jsonDecode(raw);
                  if (decoded is Map) {
                    final out = <String>{};
                    if (decoded['clinicalComplaints'] is List) {
                      out.addAll((decoded['clinicalComplaints'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty));
                    }
                    if (decoded['reasons'] is List) {
                      out.addAll((decoded['reasons'] as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty));
                    }
                    return out.toList();
                  }
                  if (decoded is List) {
                    return decoded.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
                  }
                } catch (_) {}
                return raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
              }
              return const <String>[];
            })()
          : const [],
    );
  }
}
