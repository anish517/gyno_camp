import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, Platform;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../constants/app_constants.dart';
import '../constants/clinical_constants.dart';
import '../security/security_service.dart';
import '../services/session_service.dart';
import 'database_tables.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  Database? _db;

  /// True once the SQLite database connection has been opened (or injected for tests).
  bool get hasOpenDatabase => _db != null;

  /// Allows setting an external database (e.g. sqflite_common_ffi in-memory DB for unit testing)
  void setDatabaseForTesting(Database db) {
    _db = db;
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    final String path;
    if (kIsWeb) {
      path = AppConstants.databaseName;
    } else if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      final supportDir = await getApplicationSupportDirectory();
      await Directory(supportDir.path).create(recursive: true);
      path = p.join(supportDir.path, AppConstants.databaseName);
    } else {
      final dbPath = await getDatabasesPath();
      path = p.join(dbPath, AppConstants.databaseName);
    }

    return await openDatabase(
      path,
      version: AppConstants.databaseVersion,
      onCreate: (db, version) async {
        await _createDb(db);
        await _seedInitialData(db);
      },
      onOpen: (db) async {
        await _ensureAllColumnsExist(db);
      },
    );
  }

  Future<void> _ensureAllColumnsExist(Database db) async {
    final columnsByTable = <String, List<Map<String, String>>>{
      DatabaseTables.tableUsers: [
        {'name': 'password_hash', 'def': 'password_hash TEXT'},
        {'name': 'pin_hash', 'def': 'pin_hash TEXT'},
        {'name': 'updated_at', 'def': 'updated_at TEXT'},
      ],
      DatabaseTables.tableCamps: [
        {'name': 'tenant_id', 'def': "tenant_id TEXT DEFAULT 'tenant_default'"},
        {'name': 'organization_name', 'def': "organization_name TEXT DEFAULT 'Outreach Health Center'"},
        {'name': 'province', 'def': "province TEXT DEFAULT 'Bagmati'"},
        {'name': 'doctor_name', 'def': "doctor_name TEXT DEFAULT ''"},
        {'name': 'doctor_names', 'def': "doctor_names TEXT DEFAULT ''"},
        {'name': 'show_doctor_on_forms', 'def': 'show_doctor_on_forms INTEGER DEFAULT 0'},
        {'name': 'nurse_names', 'def': "nurse_names TEXT DEFAULT ''"},
        {'name': 'show_nurse_on_forms', 'def': 'show_nurse_on_forms INTEGER DEFAULT 0'},
      ],
      DatabaseTables.tablePatients: [
        {'name': 'tenant_id', 'def': "tenant_id TEXT DEFAULT 'tenant_default'"},
        {'name': 'province', 'def': "province TEXT DEFAULT 'Bagmati'"},
        {'name': 'treatment_level', 'def': "treatment_level TEXT DEFAULT ''"},
      ],
      DatabaseTables.tableClinicalVisits: [
        {'name': 'tenant_id', 'def': "tenant_id TEXT DEFAULT 'tenant_default'"},
        {'name': 'is_follow_up', 'def': 'is_follow_up INTEGER DEFAULT 0'},
        {'name': 'follow_up_notes', 'def': 'follow_up_notes TEXT'},
        {'name': 'surgery_done', 'def': 'surgery_done INTEGER DEFAULT 0'},
        {'name': 'surgery_type', 'def': 'surgery_type TEXT'},
        {'name': 'attending_doctor_names', 'def': "attending_doctor_names TEXT DEFAULT ''"},
        {'name': 'primary_doctor_name', 'def': "primary_doctor_name TEXT DEFAULT ''"},
        {'name': 'attending_nurse_names', 'def': "attending_nurse_names TEXT DEFAULT ''"},
        {'name': 'primary_nurse_name', 'def': "primary_nurse_name TEXT DEFAULT ''"},
        {'name': 'treatment_level', 'def': "treatment_level TEXT DEFAULT ''"},
        {'name': 'anamnesis_date', 'def': 'anamnesis_date TEXT'},
        {'name': 'exam_date', 'def': 'exam_date TEXT'},
        {'name': 'lab_test_date', 'def': 'lab_test_date TEXT'},
        {'name': 'conclusion_date', 'def': 'conclusion_date TEXT'},
        {'name': 'treatment_date', 'def': 'treatment_date TEXT'},
        {'name': 'outtake_date', 'def': 'outtake_date TEXT'},
      ],
      DatabaseTables.tableAuditLogs: [
        {'name': 'tenant_id', 'def': "tenant_id TEXT DEFAULT 'tenant_default'"},
        {'name': 'previous_hash', 'def': 'previous_hash TEXT'},
      ],
      DatabaseTables.tableLookupItems: [
        {'name': 'tenant_id', 'def': "tenant_id TEXT DEFAULT 'tenant_default'"},
        {'name': 'is_deleted', 'def': 'is_deleted INTEGER DEFAULT 0'},
        {'name': 'sub_category', 'def': 'sub_category TEXT'},
        {'name': 'camp_id', 'def': 'camp_id TEXT'},
        {'name': 'excluded_camp_ids', 'def': 'excluded_camp_ids TEXT'},
        {'name': 'is_synced', 'def': 'is_synced INTEGER DEFAULT 0'},
        {'name': 'updated_at', 'def': 'updated_at TEXT'},
      ],
      DatabaseTables.tableOfflineScanQueue: [
        {'name': 'review_status', 'def': "review_status TEXT DEFAULT 'pending'"},
        {'name': 'committed_patient_uuid', 'def': 'committed_patient_uuid TEXT'},
        {'name': 'committed_patient_id', 'def': 'committed_patient_id TEXT'},
        {'name': 'committed_patient_name', 'def': 'committed_patient_name TEXT'},
        {'name': 'committed_visit_id', 'def': 'committed_visit_id TEXT'},
        {'name': 'extracted_json', 'def': 'extracted_json TEXT'},
      ],
    };

    // Ensure metadata, offline scan queue, and deleted entities queue tables exist before column migrations
    try {
      await db.execute(DatabaseTables.createTableMetadata);
    } catch (_) {}
    try {
      await db.execute(DatabaseTables.createTableOfflineScanQueue);
    } catch (_) {}
    try {
      await db.execute(DatabaseTables.createTableDeletedEntitiesQueue);
    } catch (_) {}

    for (final entry in columnsByTable.entries) {
      final table = entry.key;
      try {
        final tableInfo = await db.rawQuery("PRAGMA table_info($table)");
        final existingColumns = tableInfo
            .map((row) => (row['name'] as String?)?.toLowerCase())
            .whereType<String>()
            .toSet();

        for (final col in entry.value) {
          final colName = col['name']!.toLowerCase();
          if (!existingColumns.contains(colName)) {
            await db.execute("ALTER TABLE $table ADD COLUMN ${col['def']}");
          }
        }
      } catch (_) {
        // Safe to ignore if table does not exist or column could not be added
      }
    }

    // Ensure metadata, offline scan queue, and deleted entities queue tables exist
    try {
      await db.execute(DatabaseTables.createTableMetadata);
    } catch (_) {}
    try {
      await db.execute(DatabaseTables.createTableOfflineScanQueue);
    } catch (_) {}
    try {
      await db.execute(DatabaseTables.createTableDeletedEntitiesQueue);
    } catch (_) {}

    // One-time migration: turn show_nurse_on_forms OFF by default for existing camps that have no nurses assigned
    try {
      final migratedRows = await db.query(
        DatabaseTables.tableMetadata,
        where: 'key = ?',
        whereArgs: ['nurse_default_off_migrated_v1'],
        limit: 1,
      );
      if (migratedRows.isEmpty) {
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableCamps} SET show_nurse_on_forms = 0 WHERE nurse_names IS NULL OR TRIM(nurse_names) = ''",
        );
        await db.insert(
          DatabaseTables.tableMetadata,
          {
            'key': 'nurse_default_off_migrated_v1',
            'value': 'true',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}

    // One-time migration: turn show_doctor_on_forms OFF by default for existing camps that have no doctors assigned
    try {
      final migratedDocRows = await db.query(
        DatabaseTables.tableMetadata,
        where: 'key = ?',
        whereArgs: ['doctor_default_off_migrated_v1'],
        limit: 1,
      );
      if (migratedDocRows.isEmpty) {
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableCamps} SET show_doctor_on_forms = 0 WHERE (doctor_names IS NULL OR TRIM(doctor_names) = '') AND (doctor_name IS NULL OR TRIM(doctor_name) = '')",
        );
        // Also normalize any stored sticky default roster that had showDoctorOnForms: true with no doctors assigned
        try {
          final rosterRows = await db.query(
            DatabaseTables.tableMetadata,
            columns: ['value'],
            where: 'key = ?',
            whereArgs: [DatabaseTables.metaKeyDefaultCampRoster],
            limit: 1,
          );
          if (rosterRows.isNotEmpty) {
            final rawJson = rosterRows.first['value'] as String?;
            if (rawJson != null && rawJson.trim().isNotEmpty) {
              final decoded = jsonDecode(rawJson);
              if (decoded is Map<String, dynamic>) {
                final rawDocs = decoded['doctorNames'];
                final hasDocs = rawDocs is List &&
                    rawDocs.any((d) => d.toString().trim().isNotEmpty);
                if (!hasDocs && decoded['showDoctorOnForms'] == true) {
                  decoded['showDoctorOnForms'] = false;
                  await db.insert(
                    DatabaseTables.tableMetadata,
                    {
                      'key': DatabaseTables.metaKeyDefaultCampRoster,
                      'value': jsonEncode(decoded),
                      'updated_at': DateTime.now().toUtc().toIso8601String(),
                    },
                    conflictAlgorithm: ConflictAlgorithm.replace,
                  );
                }
              }
            }
          }
        } catch (_) {}
        await db.insert(
          DatabaseTables.tableMetadata,
          {
            'key': 'doctor_default_off_migrated_v1',
            'value': 'true',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}

    // Sanitize any legacy stray codes like single-letter "k" or placeholders
    try {
      final legacyItems = await db.rawQuery(
        "SELECT id, label_en, code FROM ${DatabaseTables.tableLookupItems} WHERE LENGTH(TRIM(code)) <= 1 OR LOWER(code) = 'k'",
      );
      for (final item in legacyItems) {
        final id = item['id'] as String;
        final label = (item['label_en'] as String? ?? '').trim();
        final cleanSlug = label.isNotEmpty
            ? label.toLowerCase().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_').replaceAll(RegExp(r'_+'), '_')
            : 'item_$id';
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableLookupItems} SET code = ? WHERE id = ?",
          [cleanSlug, id],
        );
      }
    } catch (_) {}


    // Migrate legacy hardcoded doctor name to generic SaaS Admin identity
    try {
      await db.rawUpdate(
        "UPDATE ${DatabaseTables.tableUsers} SET name = 'System Administrator (Super Admin)' WHERE id = 'usr-superadmin-01' AND name = 'Dr. Aarav Sharma (Lead Gynecologist)'",
      );
    } catch (_) {}

    // Migrate legacy hardcoded organization names in SQLite to unified tenant identity
    try {
      final savedOrg = SessionService.current?.getOrganizationName();
      final effectiveOrg = (savedOrg != null &&
              savedOrg.trim().isNotEmpty &&
              !AppConstants.isLegacyDefaultOrganization(savedOrg))
          ? savedOrg.trim()
          : 'NEPAL';
      await db.rawUpdate(
        "UPDATE ${DatabaseTables.tableUsers} SET tenant_name = ? WHERE tenant_name = 'Nepal Health Outreach Network' OR tenant_name = 'Outreach Health Center' OR tenant_name = 'Community Health Outreach'",
        [effectiveOrg],
      );
      await db.rawUpdate(
        "UPDATE ${DatabaseTables.tableCamps} SET organization_name = ? WHERE organization_name = 'Nepal Health Outreach Network' OR organization_name = 'Community Health Outreach Mission'",
        [effectiveOrg],
      );
    } catch (_) {}

    // Guarantee bootstrap Super Admin has valid credentials in SQLite
    try {
      final adminPassHash = SecurityService.hashSha256('admin123');
      final adminPinHash = SecurityService.hashPin('1234');

      final adminCheck = await db.query(
        DatabaseTables.tableUsers,
        where: 'LOWER(email) = ? OR id = ?',
        whereArgs: ['admin@gynocamp.org', 'usr-superadmin-01'],
        limit: 1,
      );

      if (adminCheck.isEmpty) {
        const bootstrapEpoch = '2020-01-01T00:00:00.000Z';
        await db.insert(
          DatabaseTables.tableUsers,
          {
            'id': 'usr-superadmin-01',
            'name': 'System Administrator (Super Admin)',
            'email': 'admin@gynocamp.org',
            'phone': '9851000001',
            'role': AppConstants.roleSuperAdmin,
            'is_active': 1,
            'last_login_at': bootstrapEpoch,
            'assigned_camp_ids': '',
            'tenant_id': 'tenant_default',
            'tenant_name': 'Nepal Health Outreach Network',
            'password_hash': adminPassHash,
            'pin_hash': adminPinHash,
            'updated_at': bootstrapEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableUsers} SET role = ?, is_active = 1 WHERE (LOWER(email) = 'admin@gynocamp.org' OR id = 'usr-superadmin-01')",
          [AppConstants.roleSuperAdmin],
        );
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableUsers} SET password_hash = ?, pin_hash = ? WHERE (LOWER(email) = 'admin@gynocamp.org' OR id = 'usr-superadmin-01') AND (password_hash IS NULL OR password_hash = '' OR pin_hash IS NULL OR pin_hash = '')",
          [adminPassHash, adminPinHash],
        );
      }
    } catch (_) {}

    // Backfill sub_category for diagnoses and medicines
    try {
      for (final entry in ClinicalConstants.diagnosisCategoryMap.entries) {
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableLookupItems} SET sub_category = ? WHERE category = 'diagnosis' AND LOWER(label_en) = LOWER(?) AND (sub_category IS NULL OR sub_category = '')",
          [entry.value, entry.key],
        );
      }
      for (final entry in ClinicalConstants.medicationCategoryMap.entries) {
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableLookupItems} SET sub_category = ? WHERE category = 'medicine' AND LOWER(label_en) = LOWER(?) AND (sub_category IS NULL OR sub_category = '')",
          [entry.value, entry.key],
        );
      }
      for (final entry in ClinicalConstants.visitReasonNepali.entries) {
        await db.rawUpdate(
          "UPDATE ${DatabaseTables.tableLookupItems} SET label_ne = ? WHERE category = 'visit_reason' AND (LOWER(label_en) = LOWER(?) OR code = ?)",
          [entry.value, entry.key, entry.key.toLowerCase().replaceAll(' ', '_')],
        );
      }
    } catch (_) {}

    // One-time auto-purge of non-standard and test lookup entities
    try {
      final purgeMeta = await db.query(
        DatabaseTables.tableMetadata,
        where: 'key = ?',
        whereArgs: ['lookup_standard_purged_v2'],
      );
      if (purgeMeta.isEmpty) {
        final canonicalDiag = ClinicalConstants.defaultDiagnoses.map((d) => d.toLowerCase().trim()).toSet();
        final canonicalMed = ClinicalConstants.defaultMedications.map((m) => m.toLowerCase().trim()).toSet();
        final canonicalHosp = ClinicalConstants.referralHospitals.map((h) => h.toLowerCase().trim()).toSet();
        final canonicalReasons = ClinicalConstants.visitReasonOptions.keys.map((r) => r.toLowerCase().trim()).toSet();
        final canonicalComplaints = ClinicalConstants.defaultChiefComplaints.map((c) => c['en']!.toLowerCase().trim()).toSet();

        final rows = await db.query(DatabaseTables.tableLookupItems);
        for (final r in rows) {
          final id = r['id'] as String;
          final category = (r['category'] as String? ?? '').toLowerCase().trim();
          final labelEn = (r['label_en'] as String? ?? '').toLowerCase().trim();

          bool isStandard = false;
          if (category == 'diagnosis' && canonicalDiag.contains(labelEn)) {
            isStandard = true;
          } else if (category == 'medicine' && canonicalMed.contains(labelEn)) {
            isStandard = true;
          } else if (category == 'referral_hospital' && canonicalHosp.contains(labelEn)) {
            isStandard = true;
          } else if (category == 'visit_reason' && canonicalReasons.contains(labelEn)) {
            isStandard = true;
          } else if (category == 'chief_complaint' && canonicalComplaints.contains(labelEn)) {
            isStandard = true;
          }

          if (!isStandard) {
            await db.delete(
              DatabaseTables.tableLookupItems,
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }

        await db.insert(
          DatabaseTables.tableMetadata,
          {
            'key': 'lookup_standard_purged_v2',
            'value': 'true',
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}

    // One-time migration: rename abbreviated 'Model Hosp' to full 'Model Hospital'
    // across lookup_items and saved clinical_visits.
    try {
      final renameMeta = await db.query(
        DatabaseTables.tableMetadata,
        where: 'key = ?',
        whereArgs: ['model_hospital_rename_v1'],
      );
      if (renameMeta.isEmpty) {
        await db.rawUpdate('''
          UPDATE ${DatabaseTables.tableLookupItems}
          SET label_en = 'Model Hospital',
              label_ne = CASE
                WHEN LOWER(TRIM(COALESCE(label_ne, ''))) IN ('', 'model hosp', 'model hosp.')
                THEN 'Model Hospital'
                ELSE label_ne
              END,
              code = CASE
                WHEN LOWER(TRIM(COALESCE(code, ''))) = 'model_hosp'
                THEN 'model_hospital'
                ELSE code
              END
          WHERE category = 'referral_hospital'
            AND LOWER(TRIM(label_en)) IN ('model hosp', 'model hosp.');
        ''');

        await db.rawUpdate('''
          UPDATE ${DatabaseTables.tableClinicalVisits}
          SET surgical_referral = 'Model Hospital'
          WHERE LOWER(TRIM(COALESCE(surgical_referral, ''))) IN ('model hosp', 'model hosp.');
        ''');

        // Deduplicate if both 'Model Hosp' (now renamed) and 'Model Hospital' existed
        final hospRows = await db.query(
          DatabaseTables.tableLookupItems,
          where: "category = 'referral_hospital' AND LOWER(TRIM(label_en)) = 'model hospital'",
          orderBy: 'sort_order ASC, id ASC',
        );
        if (hospRows.length > 1) {
          for (var i = 1; i < hospRows.length; i++) {
            await db.delete(
              DatabaseTables.tableLookupItems,
              where: 'id = ?',
              whereArgs: [hospRows[i]['id']],
            );
          }
        }

        await db.insert(
          DatabaseTables.tableMetadata,
          {
            'key': 'model_hospital_rename_v1',
            'value': 'true',
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    } catch (_) {}
  }


  Future<void> _createDb(Database db) async {
    await db.execute(DatabaseTables.createTableUsers);
    await db.execute(DatabaseTables.createTableDevices);
    await db.execute(DatabaseTables.createTableCamps);
    await db.execute(DatabaseTables.createTablePatients);
    await db.execute(DatabaseTables.createTableClinicalVisits);
    await db.execute(DatabaseTables.createTableAuditLogs);
    await db.execute(DatabaseTables.createTableLookupItems);
    await db.execute(DatabaseTables.createTableMetadata);
    await db.execute(DatabaseTables.createTableOfflineScanQueue);
    await db.execute(DatabaseTables.createTableDeletedEntitiesQueue);

    for (final indexQuery in DatabaseTables.createIndexes) {
      await db.execute(indexQuery);
    }
  }

  /// Manually trigger tables creation and seeding on an injected test database
  Future<void> initializeTestDb(Database db) async {
    _db = db;
    await _createDb(db);
    await _seedInitialData(db);
    await _ensureAllColumnsExist(db);
  }

  Future<void> _seedInitialData(Database db) async {
    // 1. Seed initial users for all 3 roles (SaaS multi-tenant defaults)
    // Use fixed bootstrap epoch timestamp so any real user credential change on
    // central cloud or another device is recognized as newer than unedited defaults.
    const bootstrapEpoch = '2020-01-01T00:00:00.000Z';
    final now = DateTime.now().toIso8601String();
    await db.insert(DatabaseTables.tableUsers, {
      'id': 'usr-superadmin-01',
      'name': 'System Administrator (Super Admin)',
      'email': 'admin@gynocamp.org',
      'phone': '9851000001',
      'role': AppConstants.roleSuperAdmin,
      'is_active': 1,
      'last_login_at': bootstrapEpoch,
      'assigned_camp_ids': 'camp-ktm-01,camp-dhn-02',
      'tenant_id': 'tenant_default',
      'tenant_name': 'Nepal Health Outreach Network',
      'password_hash': SecurityService.hashSha256('admin123'),
      'pin_hash': SecurityService.hashPin('1234'),
      'updated_at': bootstrapEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    // Demo accounts and the sample camp exist only in debug/test builds. Release
    // builds (dev and production servers) start with the Super Admin alone:
    // every device seeding these and syncing them up is how demo staff ended up
    // on production.
    if (!kReleaseMode) {
      await db.insert(DatabaseTables.tableUsers, {
        'id': 'usr-datataker-01',
        'name': 'Sita Sharma (Field Nurse)',
        'email': 'sita@gynocamp.org',
        'phone': '9841234567',
        'role': AppConstants.roleDataTaker,
        'is_active': 1,
        'last_login_at': bootstrapEpoch,
        'assigned_camp_ids': 'camp-ktm-01',
        'tenant_id': 'tenant_default',
        'tenant_name': 'Community Health Outreach',
        'password_hash': SecurityService.hashSha256('nurse123'),
        'pin_hash': SecurityService.hashPin('1234'),
        'updated_at': bootstrapEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      await db.insert(DatabaseTables.tableUsers, {
        'id': 'usr-dataanalyst-01',
        'name': 'Bikash Adhikari',
        'email': 'analyst@gynocamp.org',
        'phone': '9860123456',
        'role': AppConstants.roleDataAnalyst,
        'is_active': 1,
        'last_login_at': bootstrapEpoch,
        'assigned_camp_ids': '',
        'tenant_id': 'tenant_default',
        'tenant_name': 'Community Health Outreach',
        'password_hash': SecurityService.hashSha256('analyst123'),
        'pin_hash': SecurityService.hashPin('1234'),
        'updated_at': bootstrapEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      await db.insert(DatabaseTables.tableUsers, {
        'id': 'usr-staff-01',
        'name': 'Ramesh Poudel (Staff Coordinator)',
        'email': 'staff@gynocamp.org',
        'phone': '9851099999',
        'role': AppConstants.roleStaff,
        'is_active': 1,
        'last_login_at': bootstrapEpoch,
        'assigned_camp_ids': '',
        'tenant_id': 'tenant_default',
        'tenant_name': 'Community Health Outreach',
        'password_hash': SecurityService.hashSha256('staff123'),
        'pin_hash': SecurityService.hashPin('1234'),
        'updated_at': bootstrapEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);

      // 2. Seed active sample camp
      await db.insert(DatabaseTables.tableCamps, {
        'id': 'camp-ktm-01',
        'camp_code': 'KTM01',
        'name': 'Outreach Gyno Health Camp',
        'province': 'Bagmati',
        'district': 'Kathmandu',
        'municipality': 'Budhanilkantha Municipality',
        'ward': '03',
        'venue': 'Primary Health Care Center',
        'start_date': DateTime.now()
            .subtract(const Duration(days: 1))
            .toIso8601String(),
        'end_date': DateTime.now().add(const Duration(days: 3)).toIso8601String(),
        'status': AppConstants.campStatusOpen,
        'assigned_staff_ids': 'usr-datataker-01,usr-superadmin-01',
        'total_patients_registered': 0,
        'tenant_id': 'tenant_default',
        'organization_name': 'Community Health Outreach Mission',
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // 3. Seed default diagnoses from Yellow Form
    int sortIdx = 0;
    for (final diag in ClinicalConstants.defaultDiagnoses) {
      sortIdx++;
      await db.insert(DatabaseTables.tableLookupItems, {
        'id': 'diag-$sortIdx',
        'category': 'diagnosis',
        'sub_category': ClinicalConstants.diagnosisCategoryMap[diag] ?? 'General / Other',
        'code': diag.toLowerCase().replaceAll(' ', '_'),
        'label_en': diag,
        'label_ne': _getNepaliDiagnosisName(diag),
        'is_active': 1,
        'sort_order': sortIdx,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // 4. Seed default medicines from Yellow Form
    sortIdx = 0;
    for (final med in ClinicalConstants.defaultMedications) {
      sortIdx++;
      await db.insert(DatabaseTables.tableLookupItems, {
        'id': 'med-$sortIdx',
        'category': 'medicine',
        'sub_category': ClinicalConstants.medicationCategoryMap[med] ?? 'Other / Custom',
        'code': med.toLowerCase().replaceAll(' ', '_'),
        'label_en': med,
        'label_ne': med,
        'is_active': 1,
        'sort_order': sortIdx,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // 5. Seed default referral hospitals (Surgical Referral Centers)
    sortIdx = 0;
    for (final hosp in ClinicalConstants.referralHospitals) {
      sortIdx++;
      await db.insert(DatabaseTables.tableLookupItems, {
        'id': 'hosp-$sortIdx',
        'category': 'referral_hospital',
        'code': hosp.toLowerCase().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_'),
        'label_en': hosp,
        'label_ne': hosp,
        'is_active': 1,
        'sort_order': sortIdx,
        'tenant_id': 'tenant_default',
        'is_deleted': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // 6. Seed default visit reasons from Yellow Form Page 1
    sortIdx = 0;
    for (final entry in ClinicalConstants.visitReasonNepali.entries) {
      sortIdx++;
      await db.insert(DatabaseTables.tableLookupItems, {
        'id': 'reason-$sortIdx',
        'category': 'visit_reason',
        'sub_category': 'Reason for Visit',
        'code': entry.key.toLowerCase().replaceAll(' ', '_'),
        'label_en': entry.key,
        'label_ne': entry.value,
        'is_active': 1,
        'sort_order': sortIdx,
        'tenant_id': 'tenant_default',
        'is_deleted': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // 7. Seed default chief complaints from Yellow Form Page 1
    final defaultComplaints = [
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
    sortIdx = 0;
    for (final c in defaultComplaints) {
      sortIdx++;
      await db.insert(DatabaseTables.tableLookupItems, {
        'id': 'complaint-$sortIdx',
        'category': 'chief_complaint',
        'sub_category': c['sub'],
        'code': c['en']!.toLowerCase().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_'),
        'label_en': c['en']!,
        'label_ne': c['ne']!,
        'is_active': 1,
        'sort_order': sortIdx,
        'tenant_id': 'tenant_default',
        'is_deleted': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // Mark default lookups as seeded for tenant_default
    await db.insert(DatabaseTables.tableMetadata, {
      'key': 'lookup_defaults_seeded_tenant_default',
      'value': 'true',
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // 6. Demo administrative workstation (debug/test builds only; real devices
    //    register themselves and are approved by an admin).
    if (!kReleaseMode) {
      await db.insert(DatabaseTables.tableDevices, {
        'device_id': 'dev-admin-workstation',
        'device_name': 'Central Command Workstation (Admin)',
        'model': 'Medical Outreach Terminal',
        'hardware_fingerprint': SecurityService.generateDeviceFingerprint(brand: 'Admin', model: 'Console', serial: 'ADMIN-001'),
        'status': AppConstants.deviceStatusApproved,
        'registered_by_user_id': 'usr-superadmin-01',
        'registered_by_name': 'System Administrator (Super Admin)',
        'registered_at': now,
        'approved_by_user_id': 'usr-superadmin-01',
        'approved_at': now,
        'tenant_id': 'tenant_default',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

  }

  static String _getNepaliDiagnosisName(String en) {
    switch (en.toLowerCase()) {
      case 'bacterial vaginosis':
        return 'ब्याक्टेरियल संक्रमण';
      case 'candid infection':
        return 'कन्डिडा (ढुसी) संक्रमण';
      case 'trichomonas':
        return 'ट्राइकोमोनियासिस';
      case 'pid':
        return 'तल्लो पेटको सुजन (PID)';
      case 'cervicitis':
        return 'पाठेघरको मुखको सुजन';
      case 'stress incontinence':
        return 'खोक्दा/हाँस्दा पिसाब चुहिने समस्या';
      case 'urge incontinence':
        return 'पिसाब थाम्न नसक्ने समस्या';
      case 'weak pelvic floor muscle':
        return 'पेल्भिक मांसपेशी कमजोर';
      case 'pregnancy':
        return 'गर्भावस्था';
      default:
        return en;
    }
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
  }

  Future<Map<String, dynamic>> exportDatabaseSnapshot() async {
    final db = await database;
    final camps = await db.query(DatabaseTables.tableCamps);
    final users = await db.query(DatabaseTables.tableUsers);
    final devices = await db.query(DatabaseTables.tableDevices);
    final patients = await db.query(DatabaseTables.tablePatients);
    final clinicalVisits = await db.query(DatabaseTables.tableClinicalVisits);
    final lookups = await db.query(DatabaseTables.tableLookupItems);
    final auditLogs = await db.query(DatabaseTables.tableAuditLogs);

    return {
      'exported_at': DateTime.now().toIso8601String(),
      'version': AppConstants.databaseVersion,
      'app': AppConstants.appName,
      'tables': {
        DatabaseTables.tableCamps: camps,
        DatabaseTables.tableUsers: users.map((u) {
          final copy = Map<String, dynamic>.from(u);
          copy.remove('password_hash');
          copy.remove('pin_hash');
          return copy;
        }).toList(),
        DatabaseTables.tableDevices: devices,
        DatabaseTables.tablePatients: patients,
        DatabaseTables.tableClinicalVisits: clinicalVisits,
        DatabaseTables.tableLookupItems: lookups,
        DatabaseTables.tableAuditLogs: auditLogs,
      },
    };
  }

  /// Restores SQLite database from a previously exported snapshot.
  /// Runs inside an atomic transaction to ensure zero partial corruption.
  Future<Map<String, int>> restoreDatabaseSnapshot(Map<String, dynamic> snapshot) async {
    if (!snapshot.containsKey('tables') || snapshot['tables'] is! Map) {
      throw const FormatException('Invalid backup snapshot format: missing "tables" object');
    }

    final tables = snapshot['tables'] as Map<String, dynamic>;
    final db = await database;
    final Map<String, int> restoredCounts = {};

    await db.transaction((txn) async {
      for (final entry in tables.entries) {
        final tableName = entry.key;
        final rows = entry.value;

        if (rows is List) {
          int count = 0;
          for (final row in rows) {
            if (row is Map) {
              final rowMap = Map<String, dynamic>.from(row);
              await txn.insert(
                tableName,
                rowMap,
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
              count++;
            }
          }
          restoredCounts[tableName] = count;
        }
      }
    });

    return restoredCounts;
  }

  /// Removes locally queued deletion tombstones that the server confirmed deleting.
  /// Falls back to [pushedIds] when [confirmedIds] is null (legacy mock/server compatibility).
  Future<void> purgeConfirmedDeletedTombstones(
    DatabaseExecutor executor, {
    required String entityType,
    required List<String> pushedIds,
    required List<String>? confirmedIds,
  }) async {
    final idsToRemove = confirmedIds ?? pushedIds;
    for (final id in idsToRemove) {
      await executor.delete(
        DatabaseTables.tableDeletedEntitiesQueue,
        where: 'entity_type = ? AND (entity_id = ? OR id = ?)',
        whereArgs: [entityType, id, id],
      );
    }
  }

  /// Reads all tombstoned deleted camp IDs from `sync_metadata` (`deleted_camp_ids`).
  Future<Set<String>> getDeletedCampIds(DatabaseExecutor executor) async {
    try {
      final meta = await executor.query(
        DatabaseTables.tableMetadata,
        where: "key = 'deleted_camp_ids'",
      );
      if (meta.isNotEmpty) {
        final val = meta.first['value'] as String? ?? '';
        return val.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
      }
    } catch (e) {
      debugPrint('[DatabaseService] Error reading deleted_camp_ids: $e');
    }
    return {};
  }

  /// Merges [campIds] into `sync_metadata` (`deleted_camp_ids`) and returns the full set.
  Future<Set<String>> addDeletedCampIds(
    DatabaseExecutor executor,
    Iterable<String> campIds,
  ) async {
    final existing = await getDeletedCampIds(executor);
    final cleaned = campIds.map((s) => s.trim()).where((s) => s.isNotEmpty);
    if (cleaned.isEmpty) return existing;
    existing.addAll(cleaned);
    try {
      await executor.insert(
        DatabaseTables.tableMetadata,
        {
          'key': 'deleted_camp_ids',
          'value': existing.join(','),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[DatabaseService] Error saving deleted_camp_ids: $e');
    }
    return existing;
  }

  /// Removes a single [campId] from `sync_metadata` (`deleted_camp_ids`).
  Future<void> removeDeletedCampId(DatabaseExecutor executor, String campId) async {
    try {
      final existing = await getDeletedCampIds(executor);
      if (!existing.remove(campId.trim())) return;
      await executor.insert(
        DatabaseTables.tableMetadata,
        {
          'key': 'deleted_camp_ids',
          'value': existing.join(','),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[DatabaseService] Error clearing deleted_camp_ids: $e');
    }
  }
}
