// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';
import 'package:postgres/postgres.dart';
import 'claude_proxy.dart';
import 'gemini_proxy.dart';

final Map<String, String> _env = {};

String _getEnv(String key, [String defaultValue = '']) {
  return _env[key] ?? Platform.environment[key] ?? defaultValue;
}

List<String>? _parseCsvEnv(String key) {
  final raw = _getEnv(key).trim();
  if (raw.isEmpty) return null;
  final parsed = raw
      .split(',')
      .map((m) => m.trim())
      .where((m) => m.isNotEmpty)
      .toList();
  return parsed.isNotEmpty ? parsed : null;
}

void _loadEnvFile() {
  final candidates = [
    'server.env',
    'gyno_camp/server.env',
    '../server.env',
    'bin/server.env',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      try {
        final lines = file.readAsLinesSync();
        for (var line in lines) {
          line = line.trim();
          if (line.isEmpty || line.startsWith('#')) continue;
          final eqIdx = line.indexOf('=');
          if (eqIdx > 0) {
            final key = line.substring(0, eqIdx).trim();
            var val = line.substring(eqIdx + 1).trim();
            if ((val.startsWith('"') && val.endsWith('"')) ||
                (val.startsWith("'") && val.endsWith("'"))) {
              val = val.substring(1, val.length - 1);
            }
            if (key.isNotEmpty) {
              _env[key] = val;
            }
          }
        }
        print('✓ Loaded server environment from $path');
        return;
      } catch (e) {
        print('! Warning reading $path: $e');
      }
    }
  }
}

/// GynoCamp Central Cloud Synchronization REST API Server
/// Bridges Central PostgreSQL with Web Browsers (Chrome, Opera) and Android Tablets.
void main(List<String> args) async {
  _loadEnvFile();

  final port = int.tryParse(_getEnv('PORT', '8080')) ?? 8080;
  // HOST=127.0.0.1 keeps the API reachable only through the reverse proxy.
  final host = InternetAddress.tryParse(_getEnv('HOST')) ?? InternetAddress.anyIPv4;

  final pgHost = _getEnv('PGHOST', 'localhost');
  final pgPort = int.tryParse(_getEnv('PGPORT', '5432')) ?? 5432;
  final pgDb = _getEnv('PGDATABASE', 'gynocamp_db');
  final pgUser = _getEnv('PGUSER', 'postgres');
  final pgPassword = _getEnv('PGPASSWORD', 'postgres');

  print('====================================================');
  print(' GynoCamp Central Cloud Synchronization Server');
  print('====================================================');
  print('Target PostgreSQL: $pgUser@$pgHost:$pgPort/$pgDb');

  final server = GynoCampSyncServer(
    pgHost: pgHost,
    pgPort: pgPort,
    pgDatabase: pgDb,
    pgUsername: pgUser,
    pgPassword: pgPassword,
  );

  await server.initialize();

  final httpServer = await HttpServer.bind(host, port);
  print('✓ Central Cloud Sync API listening on http://${httpServer.address.address}:$port');
  print('✓ CORS Enabled: Ready for Chrome, Opera, and Android Tablets');
  print('✓ OCR Provider: ${OcrProviderRouter.parse(_getEnv('OCR_PROVIDER', 'gemini')).name}');
  print('----------------------------------------------------');

  await for (final request in httpServer) {
    await server.handleRequest(request);
  }
}

class GynoCampSyncServer {
  final String pgHost;
  final int pgPort;
  final String pgDatabase;
  final String pgUsername;
  final String pgPassword;

  Connection? _connection;
  bool _isPgConnected = false;

  // SSE (Server-Sent Events) real-time push connections
  final List<_SseClient> _sseClients = [];

  // In-memory fallback cache if PostgreSQL is offline
  final Map<String, Map<String, dynamic>> _memCamps = {};
  final Map<String, Map<String, dynamic>> _memUsers = {};
  final Map<String, Map<String, dynamic>> _memPatients = {};
  final Map<String, Map<String, dynamic>> _memVisits = {};
  final Map<String, Map<String, dynamic>> _memLookups = {};
  final Map<String, Map<String, dynamic>> _memDevices = {};
  final List<Map<String, dynamic>> _memAuditLogs = [];
  final Map<String, String> _memDeletedEntities = {}; // id -> entity_type ('camp', 'user', 'lookup')
  final Map<String, Map<String, dynamic>> _memPasswordResetTokens = {}; // email -> token map

  // Cloud OCR proxies (Gemini & Anthropic keys live ONLY in the server environment)
  late final GeminiProxy _gemini = GeminiProxy(
    apiKeyProvider: () => _getEnv('GEMINI_API_KEY'),
    models: _parseCsvEnv('GEMINI_OCR_MODELS'),
  );
  late final GeminiProxy _geminiFallback = GeminiProxy(
    apiKeyProvider: () => _getEnv('GEMINI_API_KEY'),
    models: _parseCsvEnv('GEMINI_OCR_MODELS'),
    totalDeadline: const Duration(seconds: 50),
  );
  late final OcrProvider _ocrProvider = OcrProviderRouter.parse(
    _getEnv('OCR_PROVIDER', 'gemini'),
  );
  late final ClaudeProxy _claude = ClaudeProxy(
    apiKeyProvider: () => _getEnv('ANTHROPIC_API_KEY'),
    models: _parseCsvEnv('CLAUDE_OCR_MODELS'),
    thinkingBudgetTokens: int.tryParse(_getEnv('CLAUDE_OCR_THINKING_BUDGET')),
    totalDeadline: _ocrProvider == OcrProvider.claudeThenGemini
        ? const Duration(seconds: 45)
        : const Duration(seconds: 90),
  );
  late final OcrProviderRouter _ocrRouter = OcrProviderRouter(
    provider: _ocrProvider,
    gemini: _gemini,
    geminiFallback: _geminiFallback,
    claude: _claude,
  );
  late final OcrRateLimiter _ocrLimiter = OcrRateLimiter(
    maxPerWindow: int.tryParse(_getEnv('OCR_MAX_PER_10MIN')) ?? 1200,
    window: const Duration(minutes: 10),
    maxPerDay: int.tryParse(_getEnv('OCR_MAX_PER_DAY')) ?? 10000,
  );
  final OcrRateLimiter _ocrAuthFailLimiter = OcrRateLimiter(maxPerWindow: 20, window: const Duration(minutes: 10), maxPerDay: 200);
  final Map<String, String> _deviceSecretHashes = {}; // device_id -> sha256(secret) (in-memory fallback)
  static const int _maxOcrBodyBytes = 9 * 1024 * 1024;

  GynoCampSyncServer({
    required this.pgHost,
    required this.pgPort,
    required this.pgDatabase,
    required this.pgUsername,
    required this.pgPassword,
  });

  Future<void> initialize() async {
    await _tryConnectPostgres();
  }

  Future<bool> _tryConnectPostgres() async {
    try {
      _connection = await Connection.open(
        Endpoint(
          host: pgHost,
          port: pgPort,
          database: pgDatabase,
          username: pgUsername,
          password: pgPassword,
        ),
        settings: const ConnectionSettings(
          sslMode: SslMode.disable,
          connectTimeout: Duration(seconds: 4),
          queryTimeout: Duration(seconds: 15),
        ),
      );
      _isPgConnected = true;
      print('✓ Successfully connected to central PostgreSQL database ($pgDatabase).');
      await _ensureTablesExist();
      return true;
    } catch (e) {
      _isPgConnected = false;
      print('! PostgreSQL not reachable at $pgHost:$pgPort ($e).');
      print('! Operating with High-Availability In-Memory Cloud Store.');
      return false;
    }
  }

  /// Auto-reconnect wrapper: checks connection health and reconnects if stale
  Future<bool> _ensurePgConnection() async {
    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute('SELECT 1;');
        return true;
      } catch (_) {
        print('! PostgreSQL connection stale, reconnecting...');
        _isPgConnected = false;
        _connection = null;
      }
    }
    return _tryConnectPostgres();
  }

  Future<void> _ensureTablesExist() async {
    if (!_isPgConnected || _connection == null) return;
    try {
      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS camps (
          id TEXT PRIMARY KEY,
          camp_code TEXT NOT NULL,
          name TEXT NOT NULL,
          district TEXT NOT NULL,
          municipality TEXT,
          ward TEXT,
          venue TEXT,
          start_date TEXT NOT NULL,
          end_date TEXT NOT NULL,
          status TEXT NOT NULL,
          assigned_staff_ids TEXT,
          total_patients_registered INTEGER NOT NULL DEFAULT 0,
          tenant_id TEXT DEFAULT 'tenant_default',
          organization_name TEXT DEFAULT 'Community Health Outreach Mission',
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
          updated_at TIMESTAMPTZ
        );
      ''');

      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS users (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          email TEXT NOT NULL,
          phone TEXT,
          role TEXT NOT NULL,
          is_active INTEGER NOT NULL DEFAULT 1,
          last_login_at TIMESTAMPTZ,
          assigned_camp_ids TEXT,
          tenant_id TEXT DEFAULT 'tenant_default',
          tenant_name TEXT DEFAULT 'Outreach Health Center',
          password_hash TEXT,
          pin_hash TEXT,
          created_at TIMESTAMPTZ DEFAULT NOW(),
          updated_at TIMESTAMPTZ DEFAULT NOW()
        );
      ''');

      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS patients (
          id TEXT PRIMARY KEY,
          patient_id TEXT NOT NULL,
          camp_id TEXT NOT NULL,
          camp_code TEXT NOT NULL,
          intake_date TIMESTAMPTZ NOT NULL,
          first_name TEXT NOT NULL,
          surname TEXT NOT NULL,
          age INTEGER NOT NULL,
          spouse_or_father_name TEXT,
          relationship_type TEXT,
          mobile TEXT,
          province TEXT DEFAULT 'Bagmati',
          district TEXT,
          municipality TEXT,
          ward TEXT NOT NULL,
          contact_person TEXT,
          contact_mobile TEXT,
          marital_status TEXT,
          marital_age INTEGER,
          reasons_for_visit TEXT,
          consent_treatment INTEGER NOT NULL DEFAULT 1,
          consent_store_medical_info INTEGER NOT NULL DEFAULT 1,
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
          updated_at TIMESTAMPTZ,
          created_by_user_id TEXT NOT NULL,
          created_by_device_id TEXT NOT NULL,
          tenant_id TEXT DEFAULT 'tenant_default',
          treatment_level TEXT,
          is_synced INTEGER NOT NULL DEFAULT 1,
          synced_at TIMESTAMPTZ
        );
      ''');

      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS clinical_visits (
          id TEXT PRIMARY KEY,
          patient_id TEXT NOT NULL,
          camp_id TEXT NOT NULL,
          visit_date TIMESTAMPTZ NOT NULL,
          deliveries INTEGER,
          living_children INTEGER,
          abortions INTEGER,
          anamnesis_json TEXT,
          uterus_inside INTEGER,
          vulva_remarks TEXT,
          vagina_remarks TEXT,
          cervix_remarks TEXT,
          uterus_remarks TEXT,
          pelvic_floor_tone TEXT,
          pop_anterior_stage INTEGER,
          pop_middle_stage INTEGER,
          pop_posterior_stage INTEGER,
          highest_pop_stage INTEGER,
          urine_test TEXT,
          pregnancy_test TEXT,
          systolic_bp INTEGER,
          diastolic_bp INTEGER,
          pulse INTEGER,
          spo2 INTEGER,
          glucose INTEGER,
          ecg_notes TEXT,
          diagnoses TEXT,
          counseling TEXT,
          pessary_type TEXT,
          pessary_size TEXT,
          surgical_referral TEXT,
          medications TEXT,
          custom_medication TEXT,
          follow_up_needed INTEGER,
          follow_up_destination TEXT,
          outtake_notes TEXT,
          surgery_done INTEGER DEFAULT 0,
          surgery_type TEXT,
          is_follow_up INTEGER DEFAULT 0,
          follow_up_notes TEXT,
          attending_doctor_names TEXT DEFAULT '',
          primary_doctor_name TEXT DEFAULT '',
          attending_nurse_names TEXT DEFAULT '',
          primary_nurse_name TEXT DEFAULT '',
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
          updated_at TIMESTAMPTZ,
          created_by_user_id TEXT NOT NULL,
          tenant_id TEXT DEFAULT 'tenant_default',
          treatment_level TEXT,
          is_synced INTEGER NOT NULL DEFAULT 1
        );
      ''');

      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS audit_logs (
          id TEXT PRIMARY KEY,
          timestamp TIMESTAMPTZ NOT NULL,
          user_id TEXT NOT NULL,
          user_name TEXT NOT NULL,
          user_role TEXT NOT NULL,
          action TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_id TEXT NOT NULL,
          details_json TEXT,
          device_id TEXT NOT NULL,
          record_hash TEXT NOT NULL,
          previous_hash TEXT,
          tenant_id TEXT DEFAULT 'tenant_default'
        );
      ''');

      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS devices (
          device_id TEXT PRIMARY KEY,
          device_name TEXT NOT NULL,
          model TEXT DEFAULT 'Android Tablet',
          hardware_fingerprint TEXT NOT NULL,
          status TEXT NOT NULL,
          registered_by_user_id TEXT,
          registered_by_name TEXT,
          otp_hash TEXT,
          otp_expires_at TIMESTAMPTZ,
          registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
          approved_at TIMESTAMPTZ,
          approved_by_user_id TEXT,
          pin_hash TEXT,
          tenant_id TEXT DEFAULT 'tenant_default'
        );
      ''');

      // Per-device secret (hash only) used to authenticate cloud-OCR requests.
      await _connection!.execute('ALTER TABLE devices ADD COLUMN IF NOT EXISTS secret_hash TEXT;');

      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS lookup_items (
          id TEXT PRIMARY KEY,
          category TEXT NOT NULL,
          sub_category TEXT,
          code TEXT NOT NULL,
          label_en TEXT NOT NULL,
          label_ne TEXT,
          is_active INTEGER NOT NULL DEFAULT 1,
          sort_order INTEGER NOT NULL DEFAULT 0,
          tenant_id TEXT DEFAULT 'tenant_default',
          camp_id TEXT,
          excluded_camp_ids TEXT,
          is_deleted INTEGER NOT NULL DEFAULT 0
        );
      ''');

      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS surgery_done INTEGER DEFAULT 0;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS surgery_type TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS is_follow_up INTEGER DEFAULT 0;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS follow_up_notes TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS attending_doctor_names TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS primary_doctor_name TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS attending_nurse_names TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS primary_nurse_name TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE patients ADD COLUMN IF NOT EXISTS province TEXT DEFAULT \'Bagmati\';');
      await _connection!.execute('ALTER TABLE patients ADD COLUMN IF NOT EXISTS treatment_level TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS treatment_level TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS anamnesis_date TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS exam_date TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS lab_test_date TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS conclusion_date TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS treatment_date TEXT;');
      await _connection!.execute('ALTER TABLE clinical_visits ADD COLUMN IF NOT EXISTS outtake_date TEXT;');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS sub_category TEXT;');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS is_deleted INTEGER NOT NULL DEFAULT 0;');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS label_ne TEXT;');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS sort_order INTEGER NOT NULL DEFAULT 0;');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS tenant_id TEXT DEFAULT \'tenant_default\';');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS camp_id TEXT;');
      await _connection!.execute('ALTER TABLE lookup_items ADD COLUMN IF NOT EXISTS excluded_camp_ids TEXT;');
      await _connection!.execute('ALTER TABLE camps ADD COLUMN IF NOT EXISTS province TEXT DEFAULT \'Bagmati\';');
      await _connection!.execute('ALTER TABLE camps ADD COLUMN IF NOT EXISTS doctor_name TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE camps ADD COLUMN IF NOT EXISTS doctor_names TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE camps ADD COLUMN IF NOT EXISTS show_doctor_on_forms INTEGER DEFAULT 0;');
      await _connection!.execute('ALTER TABLE camps ALTER COLUMN show_doctor_on_forms SET DEFAULT 0;');
      await _connection!.execute('ALTER TABLE camps ADD COLUMN IF NOT EXISTS nurse_names TEXT DEFAULT \'\';');
      await _connection!.execute('ALTER TABLE camps ADD COLUMN IF NOT EXISTS show_nurse_on_forms INTEGER DEFAULT 0;');
      await _connection!.execute('ALTER TABLE camps ALTER COLUMN show_nurse_on_forms SET DEFAULT 0;');
      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS app_metadata (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      final nurseMigRows = await _connection!.execute(
        "SELECT value FROM app_metadata WHERE key = 'nurse_default_off_migrated_v1' LIMIT 1;",
      );
      if (nurseMigRows.isEmpty) {
        await _connection!.execute(
          "UPDATE camps SET show_nurse_on_forms = 0 WHERE (nurse_names IS NULL OR TRIM(nurse_names) = '') AND show_nurse_on_forms = 1;",
        );
        await _connection!.execute(
          "INSERT INTO app_metadata (key, value, updated_at) VALUES ('nurse_default_off_migrated_v1', 'true', NOW()::text) ON CONFLICT (key) DO NOTHING;",
        );
      }
      final doctorMigRows = await _connection!.execute(
        "SELECT value FROM app_metadata WHERE key = 'doctor_default_off_migrated_v1' LIMIT 1;",
      );
      if (doctorMigRows.isEmpty) {
        await _connection!.execute(
          "UPDATE camps SET show_doctor_on_forms = 0 WHERE (doctor_names IS NULL OR TRIM(doctor_names) = '') AND (doctor_name IS NULL OR TRIM(doctor_name) = '') AND show_doctor_on_forms = 1;",
        );
        await _connection!.execute(
          "INSERT INTO app_metadata (key, value, updated_at) VALUES ('doctor_default_off_migrated_v1', 'true', NOW()::text) ON CONFLICT (key) DO NOTHING;",
        );
      }
      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS deleted_entities (
          id TEXT PRIMARY KEY,
          entity_type TEXT NOT NULL,
          deleted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      ''');
      await _connection!.execute('''
        CREATE TABLE IF NOT EXISTS password_reset_tokens (
          id TEXT PRIMARY KEY,
          email TEXT NOT NULL,
          token_code TEXT NOT NULL,
          expires_at TIMESTAMPTZ NOT NULL,
          attempts INTEGER NOT NULL DEFAULT 0,
          is_used INTEGER NOT NULL DEFAULT 0,
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      ''');
      await _connection!.execute('CREATE INDEX IF NOT EXISTS idx_reset_tokens_email ON password_reset_tokens(email);');
      await _connection!.execute("ALTER TABLE audit_logs ADD COLUMN IF NOT EXISTS tenant_id TEXT DEFAULT 'tenant_default';");
      await _connection!.execute("ALTER TABLE audit_logs ADD COLUMN IF NOT EXISTS record_hash TEXT DEFAULT '';");
      await _connection!.execute("ALTER TABLE audit_logs ADD COLUMN IF NOT EXISTS previous_hash TEXT;");
      await _connection!.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_patients_patient_id ON patients(patient_id);');
      // Drop legacy restrictive fk_visits_patient constraint (which lacked ON UPDATE/DELETE CASCADE
      // and blocked Token ID updates on patients with error 23503).
      await _connection!.execute('ALTER TABLE clinical_visits DROP CONSTRAINT IF EXISTS fk_visits_patient;');
      // Drop legacy defaults on physical exam & POP staging columns so unfilled scans store NULL
      await _connection!.execute('ALTER TABLE clinical_visits ALTER COLUMN uterus_inside DROP DEFAULT;');
      await _connection!.execute('ALTER TABLE clinical_visits ALTER COLUMN pelvic_floor_tone DROP DEFAULT;');
      await _connection!.execute('ALTER TABLE clinical_visits ALTER COLUMN pop_anterior_stage DROP DEFAULT;');
      await _connection!.execute('ALTER TABLE clinical_visits ALTER COLUMN pop_middle_stage DROP DEFAULT;');
      await _connection!.execute('ALTER TABLE clinical_visits ALTER COLUMN pop_posterior_stage DROP DEFAULT;');
      await _connection!.execute('ALTER TABLE clinical_visits ALTER COLUMN highest_pop_stage DROP DEFAULT;');
      await _connection!.execute("UPDATE users SET role = 'SUPER_ADMIN' WHERE id = 'usr-superadmin-01' OR LOWER(email) = 'admin@gynocamp.org';");
      // Auto-migrate legacy organization names in PostgreSQL to unified tenant identity
      await _connection!.execute('''
        UPDATE users
        SET tenant_name = 'NEPAL', updated_at = NOW()
        WHERE tenant_name = 'Nepal Health Outreach Network'
           OR tenant_name = 'Outreach Health Center'
           OR tenant_name = 'Community Health Outreach';
      ''');
      await _connection!.execute('''
        UPDATE camps
        SET organization_name = 'NEPAL'
        -- ✅ FIX: Do NOT touch updated_at here. This migration runs on every server
        -- reconnect; updating updated_at = NOW() would make these camps look artificially
        -- newer than any client's real timestamp, causing Guard A to accept stale central
        -- data as "newer" and overwrite the client's legitimate reopen.
        WHERE organization_name = 'Nepal Health Outreach Network'
           OR organization_name = 'Community Health Outreach Mission';
      ''');
      // Purge any zombie camps that were previously deleted (recorded in deleted_entities)
      await _connection!.execute("DELETE FROM camps WHERE id IN (SELECT id FROM deleted_entities WHERE entity_type = 'camp');");
      // Auto-cleanup any orphaned clinical visits first, then orphaned patients in PostgreSQL
      await _connection!.execute('DELETE FROM clinical_visits WHERE camp_id NOT IN (SELECT id FROM camps);');
      await _connection!.execute('DELETE FROM patients WHERE camp_id NOT IN (SELECT id FROM camps);');
      // Purge stale Token-ID tombstones or tombstones matching currently active patients/visits
      await _connection!.execute('''
        DELETE FROM deleted_entities
        WHERE (entity_type = 'patient' AND (
            id LIKE 'GC-%'
            OR id ~ '^[0-9]{1,8}\$'
            OR id IN (SELECT id FROM patients)
            OR id IN (SELECT patient_id FROM patients)
          ))
           OR (entity_type = 'clinical_visit' AND id IN (SELECT id FROM clinical_visits));
      ''');
      await _seedDefaultLookupsIfEmpty();
      await _purgeNonStandardLookupsFromPostgres();
      print('✓ Verified and initialized all PostgreSQL schema tables.');
    } catch (e) {
      print('! Schema verification note: $e');
    }
  }

  Future<void> _seedDefaultLookupsIfEmpty() async {
    if (!_isPgConnected || _connection == null) return;
    try {
      // 1. Diagnoses (21 Standard Diagnoses from Yellow Form Page 2)
      final diagRow = await _connection!.execute("SELECT COUNT(*) FROM lookup_items WHERE category = 'diagnosis';");
      if ((diagRow.first[0] as int? ?? 0) == 0) {
        final defaultDiagnoses = [
          {'en': 'atrophy vagina', 'sub': 'Neoplasms & Structural'},
          {'en': 'bacterial vaginosis', 'sub': 'Infections & STIs'},
          {'en': 'candid infection', 'sub': 'Infections & STIs'},
          {'en': 'trichomonas', 'sub': 'Infections & STIs'},
          {'en': 'PID', 'sub': 'Infections & STIs'},
          {'en': 'cervicitis', 'sub': 'Infections & STIs'},
          {'en': 'cervical polyp', 'sub': 'Neoplasms & Structural'},
          {'en': 'cervical carcinoma', 'sub': 'Neoplasms & Structural'},
          {'en': 'condylomata', 'sub': 'Infections & STIs'},
          {'en': 'fistula', 'sub': 'Pelvic Floor & Incontinence'},
          {'en': 'infertility', 'sub': 'Endocrine & Reproductive'},
          {'en': 'myoma', 'sub': 'Neoplasms & Structural'},
          {'en': 'cystitis', 'sub': 'Infections & STIs'},
          {'en': 'lichen sclerosis', 'sub': 'Neoplasms & Structural'},
          {'en': 'stress incontinence', 'sub': 'Pelvic Floor & Incontinence'},
          {'en': 'ovarian tumor', 'sub': 'Neoplasms & Structural'},
          {'en': 'urge incontinence', 'sub': 'Pelvic Floor & Incontinence'},
          {'en': 'menstrual disorder', 'sub': 'Endocrine & Reproductive'},
          {'en': 'weak pelvic floor muscle', 'sub': 'Pelvic Floor & Incontinence'},
          {'en': 'pregnancy', 'sub': 'Endocrine & Reproductive'},
          {'en': 'hypertonic pelvic floor muscle', 'sub': 'Pelvic Floor & Incontinence'},
        ];
        int idx = 0;
        for (final d in defaultDiagnoses) {
          idx++;
          final code = d['en']!.toLowerCase().replaceAll(' ', '_');
          await _connection!.execute(
            Sql.named('''
              INSERT INTO lookup_items (id, category, sub_category, code, label_en, label_ne, is_active, sort_order, tenant_id, is_deleted)
              VALUES (@id, 'diagnosis', @sub, @code, @en, @en, 1, @sort, 'tenant_default', 0)
              ON CONFLICT (id) DO NOTHING;
            '''),
            parameters: {
              'id': 'diag-default-$idx',
              'sub': d['sub'],
              'code': code,
              'en': d['en'],
              'sort': idx,
            },
          );
        }
        print('✓ Seeded 21 default diagnoses in PostgreSQL.');
      }

      // 2. Medications (10 Standard Medications from Yellow Form Page 2)
      final medRow = await _connection!.execute("SELECT COUNT(*) FROM lookup_items WHERE category = 'medicine';");
      if ((medRow.first[0] as int? ?? 0) == 0) {
        final defaultMedications = [
          {'en': 'clotrimazol (canesten)', 'sub': 'Antibiotics & Antifungals'},
          {'en': 'estradiol crème', 'sub': 'Hormonal & Steroids'},
          {'en': 'metronidazol', 'sub': 'Antibiotics & Antifungals'},
          {'en': 'doxycycline', 'sub': 'Antibiotics & Antifungals'},
          {'en': 'azithromycin', 'sub': 'Antibiotics & Antifungals'},
          {'en': 'nitrofurantoine', 'sub': 'Antibiotics & Antifungals'},
          {'en': 'medroxyprogesterone', 'sub': 'Hormonal & Steroids'},
          {'en': 'ciproflox', 'sub': 'Antibiotics & Antifungals'},
          {'en': 'mirasin', 'sub': 'Urinary & General'},
          {'en': 'clobetasol', 'sub': 'Hormonal & Steroids'},
        ];
        int idx = 0;
        for (final m in defaultMedications) {
          idx++;
          final code = m['en']!.toLowerCase().replaceAll(' ', '_');
          await _connection!.execute(
            Sql.named('''
              INSERT INTO lookup_items (id, category, sub_category, code, label_en, label_ne, is_active, sort_order, tenant_id, is_deleted)
              VALUES (@id, 'medicine', @sub, @code, @en, @en, 1, @sort, 'tenant_default', 0)
              ON CONFLICT (id) DO NOTHING;
            '''),
            parameters: {
              'id': 'med-default-$idx',
              'sub': m['sub'],
              'code': code,
              'en': m['en'],
              'sort': idx,
            },
          );
        }
        print('✓ Seeded 10 default medications in PostgreSQL.');
      }

      // 3. Referral Hospitals (3 Hospitals from Yellow Form Page 2)
      final hospRow = await _connection!.execute("SELECT COUNT(*) FROM lookup_items WHERE category = 'referral_hospital';");
      if ((hospRow.first[0] as int? ?? 0) == 0) {
        final defaultHospitals = [
          'Scheer Memorial',
          'Model Hospital',
          'loc government',
        ];
        int idx = 0;
        for (final h in defaultHospitals) {
          idx++;
          final code = h.toLowerCase().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
          await _connection!.execute(
            Sql.named('''
              INSERT INTO lookup_items (id, category, sub_category, code, label_en, label_ne, is_active, sort_order, tenant_id, is_deleted)
              VALUES (@id, 'referral_hospital', 'Surgical Referral', @code, @en, @en, 1, @sort, 'tenant_default', 0)
              ON CONFLICT (id) DO NOTHING;
            '''),
            parameters: {
              'id': 'hosp-default-$idx',
              'code': code,
              'en': h,
              'sort': idx,
            },
          );
        }
        print('✓ Seeded 3 default referral hospitals in PostgreSQL.');
      }

      final complaintRow = await _connection!.execute("SELECT COUNT(*) FROM lookup_items WHERE category = 'chief_complaint';");
      if ((complaintRow.first[0] as int? ?? 0) == 0) {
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
        int idx = 0;
        for (final c in defaultComplaints) {
          idx++;
          final code = c['en']!.toLowerCase().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
          await _connection!.execute(
            Sql.named('''
              INSERT INTO lookup_items (id, category, sub_category, code, label_en, label_ne, is_active, sort_order, tenant_id, is_deleted)
              VALUES (@id, 'chief_complaint', @sub, @code, @en, @ne, 1, @sort, 'tenant_default', 0)
              ON CONFLICT (id) DO NOTHING;
            '''),
            parameters: {
              'id': 'complaint-default-$idx',
              'sub': c['sub'],
              'code': code,
              'en': c['en'],
              'ne': c['ne'],
              'sort': idx,
            },
          );
        }
        print('✓ Seeded default chief complaints in PostgreSQL.');
      }

      final defaultReasons = [
        {'en': 'something hanging out', 'ne': 'पाठेघर खस्ने'},
        {'en': 'discharge and or itching', 'ne': 'योनी स्राव / चिलाउने'},
        {'en': 'problems passing urine', 'ne': 'पिसाब सम्बन्धी समस्या'},
        {'en': 'problems passing stool', 'ne': 'दिसा सम्बन्धी समस्या'},
        {'en': 'menstrual problem', 'ne': 'महिनावारी सम्बन्धी समस्या'},
        {'en': 'infertility', 'ne': 'बाँझोपन'},
        {'en': 'pain', 'ne': 'तल्लो पेट / कम्मर दुखाई'},
        {'en': 'checkup', 'ne': 'सामान्य जाँच'},
      ];

      final reasonCount = await _connection!.execute("SELECT COUNT(*) FROM lookup_items WHERE category = 'visit_reason';");
      if ((reasonCount.first[0] as int? ?? 0) == 0) {
        int idx = 0;
        for (final r in defaultReasons) {
          idx++;
          final code = r['en']!.toLowerCase().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
          await _connection!.execute(
            Sql.named('''
              INSERT INTO lookup_items (id, category, sub_category, code, label_en, label_ne, is_active, sort_order, tenant_id, is_deleted)
              VALUES (@id, 'visit_reason', 'Reason for Visit', @code, @en, @ne, 1, @sort, 'tenant_default', 0)
              ON CONFLICT (id) DO NOTHING;
            '''),
            parameters: {
              'id': 'reason-default-$idx',
              'code': code,
              'en': r['en'],
              'ne': r['ne'],
              'sort': idx,
            },
          );
        }
        print('✓ Seeded default visit reasons in PostgreSQL.');
      }

      // Backfill and clean any existing visit_reason label_ne records in PostgreSQL
      for (final r in defaultReasons) {
        await _connection!.execute(
          Sql.named('''
            UPDATE lookup_items
            SET label_ne = @ne
            WHERE category = 'visit_reason' AND LOWER(label_en) = LOWER(@en);
          '''),
          parameters: {
            'en': r['en'],
            'ne': r['ne'],
          },
        );
      }
    } catch (e) {
      print('! Seeding lookups note: $e');
    }
  }

  Future<void> _purgeNonStandardLookupsFromPostgres() async {
    if (!_isPgConnected || _connection == null) return;
    try {
      await _connection!.execute('''
        DELETE FROM lookup_items
        WHERE NOT (
          (category = 'diagnosis' AND LOWER(label_en) IN (
            'atrophy vagina', 'bacterial vaginosis', 'candid infection', 'trichomonas', 'pid',
            'cervicitis', 'cervical polyp', 'cervical carcinoma', 'condylomata', 'fistula',
            'infertility', 'myoma', 'cystitis', 'lichen sclerosis', 'stress incontinence',
            'ovarian tumor', 'urge incontinence', 'menstrual disorder', 'weak pelvic floor muscle',
            'pregnancy', 'hypertonic pelvic floor muscle'
          ))
          OR
          (category = 'medicine' AND LOWER(label_en) IN (
            'clotrimazol (canesten)', 'estradiol crème', 'metronidazol', 'doxycycline',
            'azithromycin', 'nitrofurantoine', 'medroxyprogesterone', 'ciproflox', 'mirasin', 'clobetasol'
          ))
          OR
          (category = 'referral_hospital' AND LOWER(label_en) IN (
            'scheer memorial', 'scheer memorial hospital', 'model hosp', 'model hospital', 'loc government', 'local government hospital'
          ))
          OR
          (category = 'visit_reason' AND LOWER(label_en) IN (
            'something hanging out', 'discharge and or itching', 'problems passing urine',
            'problems passing stool', 'menstrual problem', 'infertility', 'pain', 'checkup'
          ))
          OR
          (category = 'chief_complaint' AND LOWER(label_en) IN (
            'something hanging out', 'discharge / itching', 'discharge and or itching',
            'problems passing urine', 'problems passing stool', 'menstrual problem',
            'infertility', 'lower abdomen pain', 'lower back pain', 'checkup'
          ))
        );
      ''');

      await _connection!.execute("UPDATE lookup_items SET label_en = 'Scheer Memorial' WHERE category = 'referral_hospital' AND LOWER(label_en) IN ('scheer memorial hospital');");
      await _connection!.execute("UPDATE lookup_items SET label_en = 'Model Hospital', label_ne = CASE WHEN LOWER(TRIM(COALESCE(label_ne, ''))) IN ('', 'model hosp', 'model hosp.') THEN 'Model Hospital' ELSE label_ne END, code = CASE WHEN LOWER(TRIM(COALESCE(code, ''))) = 'model_hosp' THEN 'model_hospital' ELSE code END WHERE category = 'referral_hospital' AND LOWER(TRIM(label_en)) IN ('model hosp', 'model hosp.');");
      await _connection!.execute("UPDATE lookup_items SET label_en = 'loc government' WHERE category = 'referral_hospital' AND LOWER(label_en) IN ('local government hospital');");
      await _connection!.execute("UPDATE clinical_visits SET surgical_referral = 'Model Hospital' WHERE LOWER(TRIM(COALESCE(surgical_referral, ''))) IN ('model hosp', 'model hosp.');");

      await _connection!.execute('''
        DELETE FROM lookup_items a USING lookup_items b
        WHERE a.id > b.id AND a.category = b.category AND LOWER(a.label_en) = LOWER(b.label_en);
      ''');

      _memLookups.clear();
      print('✓ Purged all non-standard and test lookup items from PostgreSQL central database.');
    } catch (e) {
      print('! Lookup cleanup note: $e');
    }
  }

  Future<void> handleRequest(HttpRequest request) async {
    // 1. Universal CORS Configuration for Cross-Browser & Cross-Origin Requests
    request.response.headers.set('Access-Control-Allow-Origin', '*');
    request.response.headers.set('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
    request.response.headers.set('Access-Control-Allow-Headers', '*');
    request.response.headers.set('Access-Control-Max-Age', '86400');
    request.response.headers.set('Content-Type', 'application/json; charset=utf-8');

    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }

    final path = request.uri.path;
    try {
      if (path != '/api/events') {
        await _ensurePgConnection();
      }

      if (request.method == 'GET' && (path == '/' || path == '/health' || path == '/api/status')) {
        await _handleHealth(request);
      } else if (request.method == 'POST' && path == '/api/sync/push') {
        await _handleSyncPush(request);
      } else if (request.method == 'GET' && path == '/api/sync/pull') {
        await _handleSyncPull(request);
      } else if (request.method == 'GET' && path == '/api/camps') {
        await _handleGetCamps(request);
      } else if (request.method == 'POST' && path == '/api/camps') {
        await _handlePostCamp(request);
      } else if (request.method == 'DELETE' && path == '/api/camps') {
        await _handleDeleteCamp(request);
      } else if (request.method == 'DELETE' && path == '/api/patients') {
        await _handleDeletePatient(request);
      } else if (request.method == 'DELETE' && path == '/api/clinical_visits') {
        await _handleDeleteClinicalVisit(request);
      } else if (request.method == 'DELETE' && path == '/api/lookups') {
        await _handleDeleteLookup(request);
      } else if (request.method == 'GET' && path == '/api/users') {
        await _handleGetUsers(request);
      } else if (request.method == 'POST' && path == '/api/users') {
        await _handlePostUser(request);
      } else if (request.method == 'DELETE' && path == '/api/users') {
        await _handleDeleteUser(request);
      } else if (request.method == 'GET' && path == '/api/devices') {
        await _handleGetDevices(request);
      } else if (request.method == 'GET' && path == '/api/devices/check') {
        await _handleCheckDevice(request);
      } else if (request.method == 'POST' && path == '/api/devices') {
        await _handlePostDevice(request);
      } else if (request.method == 'POST' && path == '/api/devices/approve') {
        await _handleApproveDevice(request);
      } else if (request.method == 'POST' && path == '/api/devices/revoke') {
        await _handleRevokeDevice(request);
      } else if (request.method == 'POST' && path == '/api/ocr/extract') {
        await _handleOcrExtract(request);
      } else if (request.method == 'POST' && path == '/api/tenant/rename') {
        await _handleRenameTenant(request);
      } else if (request.method == 'POST' && path == '/api/auth/forgot-password') {
        await _handleForgotPassword(request);
      } else if (request.method == 'POST' && path == '/api/auth/verify-reset-code') {
        await _handleVerifyResetCode(request);
      } else if (request.method == 'POST' && path == '/api/auth/reset-password') {
        await _handleResetPassword(request);
      } else if (request.method == 'GET' && path == '/api/events') {
        await _handleSseEvents(request);
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(jsonEncode({'error': 'Endpoint not found', 'path': path}));
        await request.response.close();
      }
    } catch (e, st) {
      print('Error processing $path: $e\n$st');
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(jsonEncode({'error': e.toString()}));
      await request.response.close();
    }
  }

  Future<void> _handleHealth(HttpRequest request) async {
    // Retry connecting to PostgreSQL if disconnected
    if (!_isPgConnected) {
      await _tryConnectPostgres();
    }

    final countCamps = _isPgConnected
        ? (await _connection!.execute('SELECT COUNT(*) FROM camps')).first[0]
        : _memCamps.length;
    final countPatients = _isPgConnected
        ? (await _connection!.execute('SELECT COUNT(*) FROM patients')).first[0]
        : _memPatients.length;

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({
      'status': 'online',
      'service': 'GynoCamp Central Cloud Synchronization API',
      'postgres_connected': _isPgConnected,
      'database': pgDatabase,
      'timestamp': DateTime.now().toIso8601String(),
      'metrics': {
        'total_camps': countCamps,
        'total_patients': countPatients,
      },
    }));
    await request.response.close();
  }

  Future<void> _handleSyncPush(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final data = jsonDecode(body) as Map<String, dynamic>;

    final patients = (data['patients'] as List<dynamic>?) ?? [];
    final visits = (data['clinical_visits'] as List<dynamic>?) ?? [];
    final auditLogs = (data['audit_logs'] as List<dynamic>?) ?? [];
    final camps = (data['camps'] as List<dynamic>?) ?? [];
    final users = (data['users'] as List<dynamic>?) ?? [];
    final deletedPatientIds = ((data['deleted_patient_ids'] as List<dynamic>?) ?? [])
        .map((e) => e.toString())
        .where((s) => s.isNotEmpty)
        .toList();
    final deletedVisitIds = ((data['deleted_visit_ids'] as List<dynamic>?) ?? [])
        .map((e) => e.toString())
        .where((s) => s.isNotEmpty)
        .toList();

    final syncedPatientIds = <String>[];
    final syncedVisitIds = <String>[];
    final syncedAuditLogIds = <String>[];
    final syncedLookupIds = <String>[];

    // Ensure DB connection
    if (!_isPgConnected) {
      await _tryConnectPostgres();
    }

    // 0. Process Lookup Items (medicines, diagnoses, etc.)
    final lookupItems = (data['lookup_items'] as List<dynamic>?) ?? [];
    for (final l in lookupItems) {
      final map = l as Map<String, dynamic>;
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      _memLookups[id] = map;
      if (_isPgConnected && _connection != null) {
        try {
          await _connection!.execute(
            Sql.named('''
              INSERT INTO lookup_items (id, category, sub_category, code, label_en, label_ne, is_active, sort_order, tenant_id, camp_id, excluded_camp_ids, is_deleted)
              VALUES (@id, @category, @sub_category, @code, @label_en, @label_ne, @is_active, @sort_order, @tenant_id, @camp_id, @excluded_camp_ids, @is_deleted)
              ON CONFLICT (id) DO UPDATE SET
                category = EXCLUDED.category,
                sub_category = EXCLUDED.sub_category,
                code = EXCLUDED.code,
                label_en = EXCLUDED.label_en,
                label_ne = EXCLUDED.label_ne,
                is_active = EXCLUDED.is_active,
                sort_order = EXCLUDED.sort_order,
                tenant_id = EXCLUDED.tenant_id,
                camp_id = EXCLUDED.camp_id,
                excluded_camp_ids = EXCLUDED.excluded_camp_ids,
                is_deleted = EXCLUDED.is_deleted;
            '''),
            parameters: {
              'id': id,
              'category': map['category'] ?? 'unknown',
              'sub_category': map['sub_category'],
              'code': map['code'] ?? id,
              'label_en': map['label_en'] ?? '',
              'label_ne': map['label_ne'],
              'is_active': map['is_active'] ?? 1,
              'sort_order': map['sort_order'] ?? 0,
              'tenant_id': map['tenant_id'] ?? 'tenant_default',
              'camp_id': map['camp_id'],
              'excluded_camp_ids': map['excluded_camp_ids'],
              'is_deleted': map['is_deleted'] ?? 0,
            },
          );
          syncedLookupIds.add(id);
        } catch (_) {}
      } else {
        syncedLookupIds.add(id);
      }
    }

    // 1. Process Camps (never resurrect a camp deleted through the API)
    final deletedCampIds = camps.isEmpty ? <String>{} : await _deletedIds('camp');
    for (final c in camps) {
      final map = c as Map<String, dynamic>;
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty || deletedCampIds.contains(id)) {
        print('! Ignoring pushed camp $id: it was deleted on the central server.');
        continue;
      }
      final status = (map['status']?.toString() ?? 'DRAFT').toUpperCase();
      map['status'] = status;

      final previousStored = _memCamps[id];
      final utcNow = DateTime.now().toUtc().toIso8601String();
      final incomingUpdatedAt = map['updated_at']?.toString();
      final effectiveUpdatedAt = (incomingUpdatedAt != null && incomingUpdatedAt.isNotEmpty)
          ? incomingUpdatedAt
          : (map['created_at']?.toString() ?? utcNow);
      if (previousStored != null) {
        final storedUpdated = DateTime.tryParse(previousStored['updated_at']?.toString() ?? '')?.toUtc();
        final incomingUpdated = DateTime.tryParse(effectiveUpdatedAt)?.toUtc();
        if (storedUpdated != null &&
            incomingUpdated != null &&
            storedUpdated.isAfter(incomingUpdated)) {
          continue;
        }
      }
      map['updated_at'] = effectiveUpdatedAt;
      _memCamps[id] = map;

      // Multi-camp support: Do not auto-close other camps on the server.
      // Multiple camps manage their own independent lifecycle.

      if (_isPgConnected && _connection != null) {
        try {
          await _connection!.execute(
            Sql.named('''
              INSERT INTO camps (
                id, camp_code, name, province, district, municipality, ward, venue,
                start_date, end_date, status, assigned_staff_ids, total_patients_registered,
                tenant_id, organization_name, doctor_name, doctor_names, show_doctor_on_forms, nurse_names, show_nurse_on_forms, created_at, updated_at
              ) VALUES (
                @id, @camp_code, @name, @province, @district, @municipality, @ward, @venue,
                @start_date, @end_date, @status, @assigned_staff_ids, @total_patients_registered,
                @tenant_id, @organization_name, @doctor_name, @doctor_names, @show_doctor_on_forms, @nurse_names, @show_nurse_on_forms, @created_at::timestamptz, @updated_at::timestamptz
              )
              ON CONFLICT (id) DO UPDATE SET
                camp_code = EXCLUDED.camp_code,
                name = EXCLUDED.name,
                province = EXCLUDED.province,
                district = EXCLUDED.district,
                municipality = EXCLUDED.municipality,
                ward = EXCLUDED.ward,
                venue = EXCLUDED.venue,
                start_date = EXCLUDED.start_date,
                end_date = EXCLUDED.end_date,
                status = EXCLUDED.status,
                assigned_staff_ids = EXCLUDED.assigned_staff_ids,
                total_patients_registered = EXCLUDED.total_patients_registered,
                tenant_id = EXCLUDED.tenant_id,
                organization_name = EXCLUDED.organization_name,
                doctor_name = EXCLUDED.doctor_name,
                doctor_names = EXCLUDED.doctor_names,
                show_doctor_on_forms = EXCLUDED.show_doctor_on_forms,
                nurse_names = EXCLUDED.nurse_names,
                show_nurse_on_forms = EXCLUDED.show_nurse_on_forms,
                updated_at = COALESCE(EXCLUDED.updated_at, NOW())
              WHERE camps.updated_at IS NULL
                 OR EXCLUDED.updated_at::timestamptz >= camps.updated_at;
            '''),
            parameters: {
              'id': id,
              'camp_code': map['camp_code'] ?? 'KTM01',
              'name': map['name'] ?? '',
              'province': map['province'] ?? 'Bagmati',
              'district': map['district'] ?? '',
              'municipality': map['municipality'],
              'ward': map['ward'],
              'venue': map['venue'],
              'start_date': map['start_date'] ?? utcNow,
              'end_date': map['end_date'] ?? utcNow,
              'status': (map['status']?.toString() ?? 'DRAFT').toUpperCase(),
              'assigned_staff_ids': map['assigned_staff_ids'],
              'total_patients_registered': map['total_patients_registered'] ?? 0,
              'tenant_id': map['tenant_id'] ?? 'tenant_default',
              'organization_name': map['organization_name'] ?? 'Nepal Health Outreach Network',
              'doctor_name': map['doctor_name'] ?? '',
              'doctor_names': map['doctor_names'] ?? '',
              'show_doctor_on_forms': (map['show_doctor_on_forms'] is bool)
                  ? (map['show_doctor_on_forms'] == true ? 1 : 0)
                  : (map['show_doctor_on_forms'] ??
                      (((map['doctor_names']?.toString().trim().isNotEmpty ?? false) ||
                              (map['doctor_name']?.toString().trim().isNotEmpty ?? false))
                          ? 1
                          : 0)),
              'nurse_names': map['nurse_names'] ?? '',
              'show_nurse_on_forms': (map['show_nurse_on_forms'] is bool)
                  ? (map['show_nurse_on_forms'] == true ? 1 : 0)
                  : (map['show_nurse_on_forms'] ?? ((map['nurse_names']?.toString().trim().isNotEmpty ?? false) ? 1 : 0)),
              'created_at': map['created_at'] ?? utcNow,
              'updated_at': effectiveUpdatedAt,
            },
          );
        } catch (e) {
          print('Error upserting camp $id in push: $e');
        }
      }
    }

    // 2. Process Users (never resurrect a user deleted through the API)
    final deletedUserIds = users.isEmpty ? <String>{} : await _deletedIds('user');
    for (final u in users) {
      final map = u as Map<String, dynamic>;
      final id = map['id']?.toString() ?? '';
      if (deletedUserIds.contains(id)) {
        print('! Ignoring pushed user $id: it was deleted on the central server.');
        continue;
      }
      _memUsers[id] = map;
      if (_isPgConnected && _connection != null) {
        try {
          await _connection!.execute(
            Sql.named('''
              INSERT INTO users (id, name, email, phone, role, is_active, last_login_at, assigned_camp_ids, tenant_id, tenant_name, password_hash, pin_hash, updated_at)
              VALUES (@id, @name, @email, @phone, @role, @is_active, @last_login_at, @assigned_camp_ids, @tenant_id, @tenant_name, @password_hash, @pin_hash, @updated_at::timestamptz)
              ON CONFLICT (id) DO UPDATE SET
                name = EXCLUDED.name,
                email = EXCLUDED.email,
                phone = EXCLUDED.phone,
                role = EXCLUDED.role,
                is_active = EXCLUDED.is_active,
                last_login_at = COALESCE(EXCLUDED.last_login_at, users.last_login_at),
                assigned_camp_ids = EXCLUDED.assigned_camp_ids,
                tenant_id = EXCLUDED.tenant_id,
                tenant_name = EXCLUDED.tenant_name,
                password_hash = COALESCE(NULLIF(EXCLUDED.password_hash, ''), users.password_hash),
                pin_hash = COALESCE(NULLIF(EXCLUDED.pin_hash, ''), users.pin_hash),
                updated_at = CASE
                  WHEN EXCLUDED.password_hash IS NOT NULL AND EXCLUDED.password_hash != '' AND EXCLUDED.password_hash != users.password_hash
                  THEN NOW()  -- credential changed: stamp NOW() so clients know this is fresh
                  ELSE GREATEST(EXCLUDED.updated_at::timestamptz, users.updated_at)
                END;
            '''),
            parameters: {
              'id': id,
              'name': map['name'] ?? '',
              'email': map['email'] ?? '',
              'phone': map['phone'],
              'role': map['role'] ?? 'data_taker',
              'is_active': map['is_active'] ?? 1,
              'last_login_at': map['last_login_at'],
              'assigned_camp_ids': map['assigned_camp_ids'],
              'tenant_id': map['tenant_id'] ?? 'tenant_default',
              'tenant_name': map['tenant_name'] ?? 'Nepal Health Outreach Network',
              'password_hash': map['password_hash'],
              'pin_hash': map['pin_hash'],
              'updated_at': map['updated_at'] ?? DateTime.now().toUtc().toIso8601String(),
            },
          );
        } catch (e) {
          print('Error upserting user $id in push: $e');
        }
      }
    }

    // 3. Process Patients
    final reassignedPatientIds = <String, String>{};
    final tokenRemapInPush = <String, String>{};

    for (final p in patients) {
      final map = Map<String, dynamic>.from(p as Map<String, dynamic>);
      final id = map['id']?.toString() ?? '';
      final patientTokenId = map['patient_id']?.toString() ?? '';
      var effectivePatientTokenId =
          (patientTokenId.isNotEmpty ? patientTokenId : id);

      if (_isPgConnected && _connection != null) {
        try {
          // Offline multi-tablet collision guard (Option 1 — Sync Auto-Bump):
          // If another patient UUID already owns effectivePatientTokenId, auto-bump this incoming
          // patient to the next available global 5-digit ID instead of failing on idx_patients_patient_id.
          final ownerRows = await _connection!.execute(
            Sql.named('SELECT id FROM patients WHERE LOWER(patient_id) = LOWER(@pid) LIMIT 1;'),
            parameters: {'pid': effectivePatientTokenId},
          );
          if (ownerRows.isNotEmpty && ownerRows.first[0]?.toString() != id) {
            final maxRows = await _connection!.execute(
              "SELECT COALESCE(MAX(CAST(patient_id AS BIGINT)), 0) FROM patients WHERE patient_id ~ '^[0-9]+\$';",
            );
            int nextSeq =
                ((maxRows.isNotEmpty ? (maxRows.first[0] as num?)?.toInt() : null) ?? 0) + 1;
            while (true) {
              final candidate = nextSeq.toString().padLeft(5, '0');
              final check = await _connection!.execute(
                Sql.named('SELECT 1 FROM patients WHERE LOWER(patient_id) = LOWER(@cand) LIMIT 1;'),
                parameters: {'cand': candidate},
              );
              if (check.isEmpty) {
                if (patientTokenId.isNotEmpty) {
                  tokenRemapInPush[patientTokenId.toLowerCase()] = candidate;
                }
                effectivePatientTokenId = candidate;
                reassignedPatientIds[id] = candidate;
                map['patient_id'] = candidate;
                break;
              }
              nextSeq++;
            }
          }

          final pushUtcNow = DateTime.now().toUtc().toIso8601String();
          map['updated_at'] = pushUtcNow;
          _memPatients[id] = map;
          _memDeletedEntities.remove(id);
          if (effectivePatientTokenId.isNotEmpty) {
            _memDeletedEntities.remove(effectivePatientTokenId);
          }

          // Check if this patient UUID previously had a different Token ID (patient_id)
          // so we can cascade the Token ID change to clinical_visits and avoid FK 23503 errors.
          String? previousPatientTokenId;
          final prevRows = await _connection!.execute(
            Sql.named('SELECT patient_id FROM patients WHERE id = @id LIMIT 1;'),
            parameters: {'id': id},
          );
          if (prevRows.isNotEmpty) {
            previousPatientTokenId = prevRows.first[0]?.toString();
          }

          if (previousPatientTokenId != null &&
              previousPatientTokenId.isNotEmpty &&
              previousPatientTokenId != effectivePatientTokenId) {
            await _connection!.execute(
              'ALTER TABLE clinical_visits DROP CONSTRAINT IF EXISTS fk_visits_patient;',
            );
          }

          await _connection!.execute(
            Sql.named('''
              INSERT INTO patients (
                id, patient_id, camp_id, camp_code, intake_date, first_name, surname, age,
                spouse_or_father_name, relationship_type, mobile, province, district, municipality, ward,
                contact_person, contact_mobile, marital_status, marital_age,
                reasons_for_visit, consent_treatment, consent_store_medical_info,
                treatment_level,
                created_at, updated_at, created_by_user_id, created_by_device_id, tenant_id, is_synced, synced_at
              ) VALUES (
                @id, @patient_id, @camp_id, @camp_code, @intake_date, @first_name, @surname, @age,
                @spouse_or_father_name, @relationship_type, @mobile, @province, @district, @municipality, @ward,
                @contact_person, @contact_mobile, @marital_status, @marital_age,
                @reasons_for_visit, @consent_treatment, @consent_store_medical_info,
                @treatment_level,
                @created_at, NOW(), @created_by_user_id, @created_by_device_id, @tenant_id, 1, NOW()
              )
              ON CONFLICT (id) DO UPDATE SET
                patient_id = EXCLUDED.patient_id,
                camp_id = EXCLUDED.camp_id,
                camp_code = EXCLUDED.camp_code,
                intake_date = EXCLUDED.intake_date,
                first_name = EXCLUDED.first_name,
                surname = EXCLUDED.surname,
                age = EXCLUDED.age,
                spouse_or_father_name = EXCLUDED.spouse_or_father_name,
                relationship_type = EXCLUDED.relationship_type,
                mobile = EXCLUDED.mobile,
                province = EXCLUDED.province,
                district = EXCLUDED.district,
                municipality = EXCLUDED.municipality,
                ward = EXCLUDED.ward,
                contact_person = EXCLUDED.contact_person,
                contact_mobile = EXCLUDED.contact_mobile,
                marital_status = EXCLUDED.marital_status,
                marital_age = EXCLUDED.marital_age,
                reasons_for_visit = EXCLUDED.reasons_for_visit,
                consent_treatment = EXCLUDED.consent_treatment,
                consent_store_medical_info = EXCLUDED.consent_store_medical_info,
                treatment_level = EXCLUDED.treatment_level,
                updated_at = NOW(),
                synced_at = NOW();
            '''),
            parameters: {
              'id': id,
              'patient_id': effectivePatientTokenId,
              'camp_id': map['camp_id'] ?? '',
              'camp_code': map['camp_code'] ?? 'KTM01',
              'intake_date': map['intake_date'] ?? DateTime.now().toIso8601String(),
              'first_name': map['first_name'] ?? '',
              'surname': map['surname'] ?? '',
              'age': map['age'] ?? 0,
              'spouse_or_father_name': map['spouse_or_father_name'],
              'relationship_type': map['relationship_type'],
              'mobile': map['mobile'],
              'province': map['province'] ?? '',
              'district': map['district'],
              'municipality': map['municipality'],
              'ward': map['ward'] ?? '',
              'contact_person': map['contact_person'],
              'contact_mobile': map['contact_mobile'],
              'marital_status': map['marital_status'] ?? '',
              'marital_age': map['marital_age'],
              'reasons_for_visit': map['reasons_for_visit'],
              'consent_treatment': (map['consent_treatment'] is bool)
                  ? (map['consent_treatment'] == true ? 1 : 0)
                  : (map['consent_treatment'] ?? 1),
              'consent_store_medical_info': (map['consent_store_medical_info'] is bool)
                  ? (map['consent_store_medical_info'] == true ? 1 : 0)
                  : (map['consent_store_medical_info'] ?? 1),
              'created_at': map['created_at'] ?? DateTime.now().toIso8601String(),
              'created_by_user_id': map['created_by_user_id'] ?? '',
              'created_by_device_id': map['created_by_device_id'] ?? '',
              'tenant_id': map['tenant_id'] ?? 'tenant_default',
              'treatment_level': map['treatment_level'],
            },
          );

          // Cascade any Token ID (patient_id) update to clinical_visits so visits stay linked
          if (previousPatientTokenId != null &&
              previousPatientTokenId.isNotEmpty &&
              previousPatientTokenId != effectivePatientTokenId) {
            await _connection!.execute(
              Sql.named('''
                UPDATE clinical_visits
                SET patient_id = @new_pid, updated_at = NOW()
                WHERE patient_id = @old_pid OR patient_id = @id;
              '''),
              parameters: {
                'new_pid': effectivePatientTokenId,
                'old_pid': previousPatientTokenId,
                'id': id,
              },
            );
          }

          await _connection!.execute(
            Sql.named("DELETE FROM deleted_entities WHERE entity_type = 'patient' AND (id = @id OR id = @patient_id);"),
            parameters: {'id': id, 'patient_id': effectivePatientTokenId},
          );
          syncedPatientIds.add(id);
        } catch (e) {
          print('Error inserting patient $id: $e');
        }
      } else {
        // In-memory mode collision auto-bump
        final hasMemCollision = _memPatients.values.any(
          (existing) =>
              existing['id']?.toString() != id &&
              (existing['patient_id']?.toString() ?? '').toLowerCase() ==
                  effectivePatientTokenId.toLowerCase(),
        );
        if (hasMemCollision) {
          int maxMemSeq = 0;
          for (final existing in _memPatients.values) {
            final tok = existing['patient_id']?.toString().trim() ?? '';
            if (RegExp(r'^\d+$').hasMatch(tok)) {
              final seq = int.tryParse(tok) ?? 0;
              if (seq > maxMemSeq) maxMemSeq = seq;
            }
          }
          int nextSeq = maxMemSeq + 1;
          while (_memPatients.values.any(
            (existing) =>
                (existing['patient_id']?.toString() ?? '').toLowerCase() ==
                nextSeq.toString().padLeft(5, '0').toLowerCase(),
          )) {
            nextSeq++;
          }
          final candidate = nextSeq.toString().padLeft(5, '0');
          if (patientTokenId.isNotEmpty) {
            tokenRemapInPush[patientTokenId.toLowerCase()] = candidate;
          }
          effectivePatientTokenId = candidate;
          reassignedPatientIds[id] = candidate;
          map['patient_id'] = candidate;
        }
        map['updated_at'] = DateTime.now().toUtc().toIso8601String();
        _memPatients[id] = map;
        _memDeletedEntities.remove(id);
        if (effectivePatientTokenId.isNotEmpty) {
          _memDeletedEntities.remove(effectivePatientTokenId);
        }
        syncedPatientIds.add(id);
      }
    }

    // Recalculate total_patients_registered on camps
    if (_isPgConnected && _connection != null && patients.isNotEmpty) {
      try {
        await _connection!.execute('''
          UPDATE camps 
          SET total_patients_registered = (
            SELECT COUNT(*) FROM patients WHERE patients.camp_id = camps.id
          );
        ''');
      } catch (e) {
        print('Error recalculating total_patients_registered: $e');
      }
    }

    // 4. Process Clinical Visits
    for (final v in visits) {
      final map = Map<String, dynamic>.from(v as Map<String, dynamic>);
      final id = map['id']?.toString() ?? '';
      final rawVisitPid = map['patient_id']?.toString() ?? '';
      if (rawVisitPid.isNotEmpty) {
        final remappedPid = tokenRemapInPush[rawVisitPid.toLowerCase()];
        if (remappedPid != null) {
          map['patient_id'] = remappedPid;
        }
      }
      map['updated_at'] = DateTime.now().toUtc().toIso8601String();
      _memVisits[id] = map;
      _memDeletedEntities.remove(id);

      if (_isPgConnected && _connection != null) {
        try {
          await _connection!.execute(
            Sql.named('''
              INSERT INTO clinical_visits (
                id, patient_id, camp_id, visit_date, deliveries, living_children, abortions,
                anamnesis_json, uterus_inside, vulva_remarks, vagina_remarks, cervix_remarks,
                uterus_remarks, pelvic_floor_tone, pop_anterior_stage, pop_middle_stage,
                pop_posterior_stage, highest_pop_stage, urine_test, pregnancy_test,
                systolic_bp, diastolic_bp, pulse, spo2, glucose, ecg_notes, diagnoses,
                counseling, pessary_type, pessary_size, surgical_referral, medications,
                custom_medication, follow_up_needed, follow_up_destination, outtake_notes,
                surgery_done, surgery_type, is_follow_up, follow_up_notes, attending_doctor_names, primary_doctor_name,
                attending_nurse_names, primary_nurse_name,
                treatment_level,
                anamnesis_date, exam_date, lab_test_date, conclusion_date, treatment_date, outtake_date,
                created_at, updated_at, created_by_user_id, tenant_id, is_synced
              ) VALUES (
                @id, @patient_id, @camp_id, @visit_date, @deliveries, @living_children, @abortions,
                @anamnesis_json, @uterus_inside, @vulva_remarks, @vagina_remarks, @cervix_remarks,
                @uterus_remarks, @pelvic_floor_tone, @pop_anterior_stage, @pop_middle_stage,
                @pop_posterior_stage, @highest_pop_stage, @urine_test, @pregnancy_test,
                @systolic_bp, @diastolic_bp, @pulse, @spo2, @glucose, @ecg_notes, @diagnoses,
                @counseling, @pessary_type, @pessary_size, @surgical_referral, @medications,
                @custom_medication, @follow_up_needed, @follow_up_destination, @outtake_notes,
                @surgery_done, @surgery_type, @is_follow_up, @follow_up_notes, @attending_doctor_names, @primary_doctor_name,
                @attending_nurse_names, @primary_nurse_name,
                @treatment_level,
                @anamnesis_date, @exam_date, @lab_test_date, @conclusion_date, @treatment_date, @outtake_date,
                @created_at, NOW(), @created_by_user_id, @tenant_id, 1
              )
              ON CONFLICT (id) DO UPDATE SET
                patient_id = EXCLUDED.patient_id,
                camp_id = EXCLUDED.camp_id,
                visit_date = EXCLUDED.visit_date,
                deliveries = EXCLUDED.deliveries,
                living_children = EXCLUDED.living_children,
                abortions = EXCLUDED.abortions,
                anamnesis_json = EXCLUDED.anamnesis_json,
                uterus_inside = EXCLUDED.uterus_inside,
                vulva_remarks = EXCLUDED.vulva_remarks,
                vagina_remarks = EXCLUDED.vagina_remarks,
                cervix_remarks = EXCLUDED.cervix_remarks,
                uterus_remarks = EXCLUDED.uterus_remarks,
                pelvic_floor_tone = EXCLUDED.pelvic_floor_tone,
                pop_anterior_stage = EXCLUDED.pop_anterior_stage,
                pop_middle_stage = EXCLUDED.pop_middle_stage,
                pop_posterior_stage = EXCLUDED.pop_posterior_stage,
                highest_pop_stage = EXCLUDED.highest_pop_stage,
                urine_test = EXCLUDED.urine_test,
                pregnancy_test = EXCLUDED.pregnancy_test,
                systolic_bp = EXCLUDED.systolic_bp,
                diastolic_bp = EXCLUDED.diastolic_bp,
                pulse = EXCLUDED.pulse,
                spo2 = EXCLUDED.spo2,
                glucose = EXCLUDED.glucose,
                ecg_notes = EXCLUDED.ecg_notes,
                diagnoses = EXCLUDED.diagnoses,
                counseling = EXCLUDED.counseling,
                medications = EXCLUDED.medications,
                custom_medication = EXCLUDED.custom_medication,
                pessary_type = EXCLUDED.pessary_type,
                pessary_size = EXCLUDED.pessary_size,
                surgical_referral = EXCLUDED.surgical_referral,
                surgery_done = EXCLUDED.surgery_done,
                surgery_type = EXCLUDED.surgery_type,
                follow_up_needed = EXCLUDED.follow_up_needed,
                follow_up_destination = EXCLUDED.follow_up_destination,
                outtake_notes = EXCLUDED.outtake_notes,
                is_follow_up = EXCLUDED.is_follow_up,
                follow_up_notes = EXCLUDED.follow_up_notes,
                attending_doctor_names = EXCLUDED.attending_doctor_names,
                primary_doctor_name = EXCLUDED.primary_doctor_name,
                attending_nurse_names = EXCLUDED.attending_nurse_names,
                primary_nurse_name = EXCLUDED.primary_nurse_name,
                treatment_level = EXCLUDED.treatment_level,
                anamnesis_date = EXCLUDED.anamnesis_date,
                exam_date = EXCLUDED.exam_date,
                lab_test_date = EXCLUDED.lab_test_date,
                conclusion_date = EXCLUDED.conclusion_date,
                treatment_date = EXCLUDED.treatment_date,
                outtake_date = EXCLUDED.outtake_date,
                updated_at = NOW();
            '''),
            parameters: {
              'id': id,
              'patient_id': map['patient_id'] ?? '',
              'camp_id': map['camp_id'] ?? '',
              'visit_date': map['visit_date'] ?? DateTime.now().toIso8601String(),
              'deliveries': map['deliveries'],
              'living_children': map['living_children'],
              'abortions': map['abortions'],
              'anamnesis_json': map['anamnesis_json'],
              'uterus_inside': map['uterus_inside'],
              'vulva_remarks': map['vulva_remarks'],
              'vagina_remarks': map['vagina_remarks'],
              'cervix_remarks': map['cervix_remarks'],
              'uterus_remarks': map['uterus_remarks'],
              'pelvic_floor_tone': map['pelvic_floor_tone'],
              'pop_anterior_stage': map['pop_anterior_stage'],
              'pop_middle_stage': map['pop_middle_stage'],
              'pop_posterior_stage': map['pop_posterior_stage'],
              'highest_pop_stage': map['highest_pop_stage'],
              'urine_test': map['urine_test'],
              'pregnancy_test': map['pregnancy_test'],
              'systolic_bp': map['systolic_bp'],
              'diastolic_bp': map['diastolic_bp'],
              'pulse': map['pulse'],
              'spo2': map['spo2'],
              'glucose': map['glucose'],
              'ecg_notes': map['ecg_notes'],
              'diagnoses': map['diagnoses'],
              'counseling': map['counseling'],
              'pessary_type': map['pessary_type'],
              'pessary_size': map['pessary_size'],
              'surgical_referral': map['surgical_referral'],
              'medications': map['medications'],
              'custom_medication': map['custom_medication'],
              'follow_up_needed': (map['follow_up_needed'] is bool)
                  ? (map['follow_up_needed'] == true ? 1 : 0)
                  : (map['follow_up_needed'] ?? 0),
              'follow_up_destination': map['follow_up_destination'],
              'outtake_notes': map['outtake_notes'],
              'surgery_done': (map['surgery_done'] is bool)
                  ? (map['surgery_done'] == true ? 1 : 0)
                  : (map['surgery_done'] ?? 0),
              'surgery_type': map['surgery_type'],
              'is_follow_up': (map['is_follow_up'] is bool)
                  ? (map['is_follow_up'] == true ? 1 : 0)
                  : (map['is_follow_up'] ?? 0),
              'follow_up_notes': map['follow_up_notes'],
              'attending_doctor_names': map['attending_doctor_names'] ?? '',
              'primary_doctor_name': (map['primary_doctor_name']?.toString().trim().isNotEmpty == true)
                  ? map['primary_doctor_name'].toString().trim()
                  : null,
              'attending_nurse_names': map['attending_nurse_names'] ?? '',
              'primary_nurse_name': (map['primary_nurse_name']?.toString().trim().isNotEmpty == true)
                  ? map['primary_nurse_name'].toString().trim()
                  : null,
              'created_at': map['created_at'] ?? DateTime.now().toIso8601String(),
              'created_by_user_id': map['created_by_user_id'] ?? '',
              'tenant_id': map['tenant_id'] ?? 'tenant_default',
              'treatment_level': map['treatment_level'],
              'anamnesis_date': map['anamnesis_date'],
              'exam_date': map['exam_date'],
              'lab_test_date': map['lab_test_date'],
              'conclusion_date': map['conclusion_date'],
              'treatment_date': map['treatment_date'],
              'outtake_date': map['outtake_date'],
            },
          );
          await _connection!.execute(
            Sql.named("DELETE FROM deleted_entities WHERE entity_type = 'clinical_visit' AND id = @id;"),
            parameters: {'id': id},
          );
          syncedVisitIds.add(id);
        } catch (e) {
          print('Error inserting clinical visit $id: $e');
        }
      } else {
        syncedVisitIds.add(id);
      }
    }

    // 4b. Process Deleted Patients & Visits
    final confirmedDeletedPatientIds = <String>[];
    for (final delPid in deletedPatientIds) {
      if (await _deletePatientById(delPid)) {
        confirmedDeletedPatientIds.add(delPid);
      }
    }

    final confirmedDeletedVisitIds = <String>[];
    for (final delVid in deletedVisitIds) {
      if (await _deleteVisitById(delVid)) {
        confirmedDeletedVisitIds.add(delVid);
      }
    }

    if (confirmedDeletedPatientIds.isNotEmpty) {
      await _recalculateCampPatientCounts();
    }

    // 5. Process Audit Logs (persisted to PostgreSQL)
    for (final a in auditLogs) {
      final map = a as Map<String, dynamic>;
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      _memAuditLogs.add(map);

      if (_isPgConnected && _connection != null) {
        try {
          await _connection!.execute(
            Sql.named('''
              INSERT INTO audit_logs (
                id, timestamp, user_id, user_name, user_role, action, entity_type, entity_id, details_json, device_id, record_hash, previous_hash, tenant_id
              ) VALUES (
                @id, @timestamp, @user_id, @user_name, @user_role, @action, @entity_type, @entity_id, @details_json, @device_id, @record_hash, @previous_hash, @tenant_id
              )
              ON CONFLICT (id) DO NOTHING;
            '''),
            parameters: {
              'id': id,
              'timestamp': map['timestamp'] ?? DateTime.now().toIso8601String(),
              'user_id': map['user_id'] ?? '',
              'user_name': map['user_name'] ?? '',
              'user_role': map['user_role'] ?? '',
              'action': map['action'] ?? '',
              'entity_type': map['entity_type'] ?? '',
              'entity_id': map['entity_id'] ?? '',
              'details_json': map['details_json'],
              'device_id': map['device_id'] ?? '',
              'record_hash': map['record_hash'] ?? map['log_hash'] ?? '',
              'previous_hash': map['previous_hash'],
              'tenant_id': map['tenant_id'] ?? 'tenant_default',
            },
          );
          syncedAuditLogIds.add(id);
        } catch (e) {
          print('Error inserting audit log $id: $e');
        }
      } else {
        syncedAuditLogIds.add(id);
      }
    }

    final pushServerUtc = DateTime.now().toUtc().toIso8601String();
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({
      'success': true,
      'server_timestamp': pushServerUtc,
      'synced_patient_ids': syncedPatientIds,
      'synced_visit_ids': syncedVisitIds,
      'synced_audit_log_ids': syncedAuditLogIds,
      'synced_lookup_ids': syncedLookupIds,
      'deleted_patient_ids': confirmedDeletedPatientIds,
      'deleted_visit_ids': confirmedDeletedVisitIds,
      'reassigned_patient_ids': reassignedPatientIds,
      'conflict_entity_ids': [],
      'message': 'Successfully committed ${syncedPatientIds.length} patients, ${syncedVisitIds.length} visits, and ${syncedLookupIds.length} lookups to central cloud.',
    }));
    await request.response.close();

    // Broadcast SSE event to all connected clients so they pull immediately.
    // Skip the broadcast when nothing was actually committed — an empty push
    // from a client's periodic timer would otherwise echo back to every other
    // client and start a cascade of unnecessary syncs.
    final pushDeviceId = data['device_id']?.toString() ?? '';
    final totalCommitted = syncedPatientIds.length +
        syncedVisitIds.length +
        confirmedDeletedPatientIds.length +
        confirmedDeletedVisitIds.length +
        camps.length;
    if (totalCommitted > 0) {
      _broadcastSseEvent('sync_update', {
        'action': 'push',
        'patients': syncedPatientIds.length,
        'visits': syncedVisitIds.length,
        'deleted_patients': confirmedDeletedPatientIds.length,
        'deleted_visits': confirmedDeletedVisitIds.length,
        'camps': camps.length,
        'timestamp': pushServerUtc,
      }, excludeDeviceId: pushDeviceId);
    }
  }

  Future<void> _handleSyncPull(HttpRequest request) async {
    if (!_isPgConnected) {
      await _tryConnectPostgres();
    }

    final tenantId = request.uri.queryParameters['tenant_id'];
    final since = request.uri.queryParameters['since'];

    final campsList = <Map<String, dynamic>>[];
    final usersList = <Map<String, dynamic>>[];
    final lookupList = <Map<String, dynamic>>[];
    final patientsList = <Map<String, dynamic>>[];
    final visitsList = <Map<String, dynamic>>[];

    final hasTenant = tenantId != null && tenantId.isNotEmpty && tenantId != 'global';
    final parsedSinceUtc = (since != null && since.isNotEmpty)
        ? DateTime.tryParse(since)?.toUtc()
        : null;
    final hasSince = parsedSinceUtc != null;
    final normalizedSinceIso = parsedSinceUtc?.toIso8601String();

    if (_isPgConnected && _connection != null) {
      try {
        // Camps (never return camps recorded as deleted in deleted_entities)
        String campSql = '''
          SELECT id, camp_code, name, district, municipality, ward, venue,
                 start_date, end_date, status, assigned_staff_ids, total_patients_registered,
                 tenant_id, organization_name, created_at, updated_at, province, doctor_name, doctor_names,
                 show_doctor_on_forms, nurse_names, show_nurse_on_forms
          FROM camps
        ''';
        final campConditions = <String>[
          "id NOT IN (SELECT id FROM deleted_entities WHERE entity_type = 'camp')",
        ];
        final campParams = <String, dynamic>{};
        if (hasTenant) {
          campConditions.add("(tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global')");
          campParams['tenant_id'] = tenantId;
        }
        if (hasSince) {
          campConditions.add("(updated_at >= @since::timestamptz OR created_at >= @since::timestamptz)");
          campParams['since'] = normalizedSinceIso;
        }
        if (campConditions.isNotEmpty) {
          campSql += ' WHERE ${campConditions.join(' AND ')}';
        }
        campSql += ' ORDER BY created_at DESC, camp_code ASC;';

        final campRows = await _connection!.execute(
          Sql.named(campSql),
          parameters: campParams,
        );
        for (final row in campRows) {
          campsList.add({
            'id': row[0],
            'camp_code': row[1],
            'name': row[2],
            'district': row[3],
            'municipality': row[4],
            'ward': row[5],
            'venue': row[6],
            'start_date': row[7]?.toString(),
            'end_date': row[8]?.toString(),
            'status': row[9],
            'assigned_staff_ids': row[10],
            'total_patients_registered': row[11],
            'tenant_id': row[12],
            'organization_name': row[13],
            'created_at': row[14]?.toString(),
            'updated_at': row[15]?.toString(),
            'province': row[16] ?? 'Bagmati',
            'doctor_name': row[17] ?? '',
            'doctor_names': row[18] ?? '',
            'show_doctor_on_forms': row[19] is int
                ? row[19]
                : (row[19] == true
                    ? 1
                    : (row[19] == false
                        ? 0
                        : (((row[18]?.toString().trim().isNotEmpty ?? false) ||
                                (row[17]?.toString().trim().isNotEmpty ?? false))
                            ? 1
                            : 0))),
            'nurse_names': row[20] ?? '',
            'show_nurse_on_forms': row[21] is int ? row[21] : (row[21] == true ? 1 : 0),
          });
        }

        // Users (return password_hash and pin_hash for offline authentication)
        String userSql = '''
          SELECT id, name, email, phone, role, is_active, last_login_at,
                 assigned_camp_ids, tenant_id, tenant_name, password_hash, pin_hash, updated_at
          FROM users
        ''';
        final userParams = <String, dynamic>{};
        if (hasTenant) {
          userSql += " WHERE (tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global')";
          userParams['tenant_id'] = tenantId;
        }
        userSql += ' ORDER BY name ASC;';

        final userRows = await _connection!.execute(
          Sql.named(userSql),
          parameters: userParams,
        );
        for (final row in userRows) {
          usersList.add({
            'id': row[0],
            'name': row[1],
            'email': row[2],
            'phone': row[3],
            'role': row[4],
            'is_active': row[5],
            'last_login_at': row[6]?.toString(),
            'assigned_camp_ids': row[7],
            'tenant_id': row[8],
            'tenant_name': row[9],
            'password_hash': row[10],
            'pin_hash': row[11],
            'updated_at': row[12]?.toString(),
          });
        }

        // Patients
        String patientSql = '''
          SELECT id, patient_id, camp_id, camp_code, intake_date,
                 first_name, surname, age, spouse_or_father_name, relationship_type,
                 mobile, COALESCE(province, 'Bagmati'), district, municipality, ward, contact_person, contact_mobile,
                 marital_status, marital_age, reasons_for_visit,
                 consent_treatment, consent_store_medical_info,
                 created_at, updated_at, created_by_user_id, created_by_device_id,
                 tenant_id, is_synced, synced_at, treatment_level
          FROM patients
        ''';
        final patientConditions = <String>['camp_id IN (SELECT id FROM camps)'];
        final patientParams = <String, dynamic>{};
        if (hasTenant) {
          patientConditions.add("(tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global')");
          patientParams['tenant_id'] = tenantId;
        }
        if (hasSince) {
          patientConditions.add("(updated_at >= @since::timestamptz OR created_at >= @since::timestamptz)");
          patientParams['since'] = normalizedSinceIso;
        }
        if (patientConditions.isNotEmpty) {
          patientSql += ' WHERE ${patientConditions.join(' AND ')}';
        }
        patientSql += ' ORDER BY intake_date DESC;';

        final patientRows = await _connection!.execute(
          Sql.named(patientSql),
          parameters: patientParams,
        );
        for (final row in patientRows) {
          patientsList.add({
            'id': row[0],
            'patient_id': row[1],
            'camp_id': row[2],
            'camp_code': row[3],
            'intake_date': row[4]?.toString(),
            'first_name': row[5],
            'surname': row[6],
            'age': row[7],
            'spouse_or_father_name': row[8],
            'relationship_type': row[9],
            'mobile': row[10],
            'province': row[11] ?? 'Bagmati',
            'district': row[12],
            'municipality': row[13],
            'ward': row[14],
            'contact_person': row[15],
            'contact_mobile': row[16],
            'marital_status': row[17],
            'marital_age': row[18],
            'reasons_for_visit': row[19],
            'consent_treatment': row[20],
            'consent_store_medical_info': row[21],
            'created_at': row[22]?.toString(),
            'updated_at': row[23]?.toString(),
            'created_by_user_id': row[24],
            'created_by_device_id': row[25],
            'tenant_id': row[26],
            'is_synced': 1,
            'synced_at': row[28]?.toString(),
            'treatment_level': row[29]?.toString(),
          });
        }

        // Clinical Visits
        String visitSql = '''
          SELECT id, patient_id, camp_id, visit_date, deliveries, living_children, abortions,
                 anamnesis_json, uterus_inside, vulva_remarks, vagina_remarks, cervix_remarks,
                 uterus_remarks, pelvic_floor_tone, pop_anterior_stage, pop_middle_stage,
                 pop_posterior_stage, highest_pop_stage, urine_test, pregnancy_test,
                 systolic_bp, diastolic_bp, pulse, spo2, glucose, ecg_notes, diagnoses,
                 counseling, pessary_type, pessary_size, surgical_referral, medications,
                 custom_medication, follow_up_needed, follow_up_destination, outtake_notes,
                 created_at, updated_at, created_by_user_id, tenant_id,
                 COALESCE(surgery_done, 0), surgery_type,
                 COALESCE(is_follow_up, 0), follow_up_notes, attending_doctor_names, primary_doctor_name,
                 attending_nurse_names, primary_nurse_name, treatment_level,
                 anamnesis_date, exam_date, lab_test_date, conclusion_date, treatment_date, outtake_date
          FROM clinical_visits
        ''';
        final visitConditions = <String>['camp_id IN (SELECT id FROM camps)'];
        final visitParams = <String, dynamic>{};
        if (hasTenant) {
          visitConditions.add("(tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global')");
          visitParams['tenant_id'] = tenantId;
        }
        if (hasSince) {
          visitConditions.add("(updated_at >= @since::timestamptz OR created_at >= @since::timestamptz)");
          visitParams['since'] = normalizedSinceIso;
        }
        if (visitConditions.isNotEmpty) {
          visitSql += ' WHERE ${visitConditions.join(' AND ')}';
        }
        visitSql += ' ORDER BY visit_date DESC, created_at DESC;';

        final visitRows = await _connection!.execute(
          Sql.named(visitSql),
          parameters: visitParams,
        );
        for (final row in visitRows) {
          visitsList.add({
            'id': row[0],
            'patient_id': row[1],
            'camp_id': row[2],
            'visit_date': row[3]?.toString(),
            'deliveries': row[4],
            'living_children': row[5],
            'abortions': row[6],
            'anamnesis_json': row[7],
            'uterus_inside': row[8],
            'vulva_remarks': row[9],
            'vagina_remarks': row[10],
            'cervix_remarks': row[11],
            'uterus_remarks': row[12],
            'pelvic_floor_tone': row[13],
            'pop_anterior_stage': row[14],
            'pop_middle_stage': row[15],
            'pop_posterior_stage': row[16],
            'highest_pop_stage': row[17],
            'urine_test': row[18],
            'pregnancy_test': row[19],
            'systolic_bp': row[20],
            'diastolic_bp': row[21],
            'pulse': row[22],
            'spo2': row[23],
            'glucose': row[24],
            'ecg_notes': row[25],
            'diagnoses': row[26],
            'counseling': row[27],
            'pessary_type': row[28],
            'pessary_size': row[29],
            'surgical_referral': row[30],
            'medications': row[31],
            'custom_medication': row[32],
            'follow_up_needed': row[33],
            'follow_up_destination': row[34],
            'outtake_notes': row[35],
            'created_at': row[36]?.toString(),
            'updated_at': row[37]?.toString(),
            'created_by_user_id': row[38],
            'tenant_id': row[39],
            'surgery_done': row[40] is int ? row[40] : (row[40] == true ? 1 : 0),
            'surgery_type': row[41]?.toString(),
            'is_follow_up': row[42] is int ? row[42] : (row[42] == true ? 1 : 0),
            'follow_up_notes': row[43]?.toString(),
            'attending_doctor_names': row[44]?.toString() ?? '',
            'primary_doctor_name': (row[45]?.toString().trim().isNotEmpty == true) ? row[45].toString().trim() : null,
            'attending_nurse_names': row[46]?.toString() ?? '',
            'primary_nurse_name': (row[47]?.toString().trim().isNotEmpty == true) ? row[47].toString().trim() : null,
            'treatment_level': row[48]?.toString(),
            'anamnesis_date': row[49]?.toString(),
            'exam_date': row[50]?.toString(),
            'lab_test_date': row[51]?.toString(),
            'conclusion_date': row[52]?.toString(),
            'treatment_date': row[53]?.toString(),
            'outtake_date': row[54]?.toString(),
            'is_synced': 1,
          });
        }

        // Lookup items (now fully includes camp_id and excluded_camp_ids!)
        String lookupSql = '''
          SELECT id, category, sub_category, code, label_en, label_ne,
                 is_active, sort_order, tenant_id, is_deleted, camp_id, excluded_camp_ids
          FROM lookup_items
          WHERE is_deleted = 0
        ''';
        final lookupParams = <String, dynamic>{};
        if (hasTenant) {
          lookupSql += " AND (tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global')";
          lookupParams['tenant_id'] = tenantId;
        }
        lookupSql += ' ORDER BY category ASC, sort_order ASC;';

        final lookupRows = await _connection!.execute(
          Sql.named(lookupSql),
          parameters: lookupParams,
        );
        for (final row in lookupRows) {
          lookupList.add({
            'id': row[0],
            'category': row[1],
            'sub_category': row[2],
            'code': row[3],
            'label_en': row[4],
            'label_ne': row[5],
            'is_active': row[6],
            'sort_order': row[7],
            'tenant_id': row[8],
            'is_deleted': row[9],
            'camp_id': row[10],
            'excluded_camp_ids': row[11],
          });
        }
      } catch (e) {
        print('Error pulling from PG: $e');
      }
    }

    final deletedCampIds = <String>[];
    final deletedUserIds = <String>[];
    final deletedLookupIds = <String>[];
    final deletedPatientIds = <String>[];
    final deletedVisitIds = <String>[];

    if (_isPgConnected && _connection != null) {
      try {
        final deletedRows = await _connection!.execute('SELECT id, entity_type FROM deleted_entities;');
        for (final row in deletedRows) {
          final id = row[0]?.toString() ?? '';
          final type = row[1]?.toString() ?? '';
          if (id.isEmpty) continue;
          if (type == 'camp') deletedCampIds.add(id);
          if (type == 'user') deletedUserIds.add(id);
          if (type == 'lookup') deletedLookupIds.add(id);
          if (type == 'patient' && !_isHumanTokenId(id)) deletedPatientIds.add(id);
          if (type == 'clinical_visit') deletedVisitIds.add(id);
        }
      } catch (e) {
        print('Error pulling deleted_entities from PG: $e');
      }
    }

    _memDeletedEntities.forEach((id, type) {
      if (type == 'camp' && !deletedCampIds.contains(id)) deletedCampIds.add(id);
      if (type == 'user' && !deletedUserIds.contains(id)) deletedUserIds.add(id);
      if (type == 'lookup' && !deletedLookupIds.contains(id)) deletedLookupIds.add(id);
      if (type == 'patient' && !_isHumanTokenId(id) && !deletedPatientIds.contains(id)) deletedPatientIds.add(id);
      if (type == 'clinical_visit' && !deletedVisitIds.contains(id)) deletedVisitIds.add(id);
    });

    // Merge in-memory records only if PostgreSQL is not connected
    bool matchesInMemorySince(Map<String, dynamic> record) {
      if (parsedSinceUtc == null) return true;
      final upd = DateTime.tryParse(record['updated_at']?.toString() ?? '')?.toUtc();
      final crt = DateTime.tryParse(record['created_at']?.toString() ?? '')?.toUtc();
      if (upd != null && !upd.isBefore(parsedSinceUtc)) return true;
      if (crt != null && !crt.isBefore(parsedSinceUtc)) return true;
      return upd == null && crt == null;
    }

    if (!_isPgConnected) {
      if (campsList.isEmpty) {
        final activeMemCamps = _memCamps.values.where(
          (c) => !deletedCampIds.contains(c['id']?.toString() ?? '') && matchesInMemorySince(c),
        );
        campsList.addAll(
          hasTenant
              ? activeMemCamps.where((c) =>
                  c['tenant_id'] == tenantId ||
                  c['tenant_id'] == 'tenant_default' ||
                  c['tenant_id'] == 'global')
              : activeMemCamps,
        );
      }
      if (usersList.isEmpty) {
        usersList.addAll(hasTenant ? _memUsers.values.where((u) => u['tenant_id'] == tenantId || u['tenant_id'] == 'tenant_default' || u['tenant_id'] == 'global') : _memUsers.values);
      }
      if (patientsList.isEmpty) {
        final activeMemPatients = _memPatients.values.where(matchesInMemorySince);
        patientsList.addAll(hasTenant ? activeMemPatients.where((p) => p['tenant_id'] == tenantId || p['tenant_id'] == 'tenant_default' || p['tenant_id'] == 'global') : activeMemPatients);
      }
      if (visitsList.isEmpty) {
        final activeMemVisits = _memVisits.values.where(matchesInMemorySince);
        visitsList.addAll(hasTenant ? activeMemVisits.where((v) => v['tenant_id'] == tenantId || v['tenant_id'] == 'tenant_default' || v['tenant_id'] == 'global') : activeMemVisits);
      }
      if (lookupList.isEmpty) {
        final activeMem = _memLookups.values.where((l) => (l['is_deleted'] ?? 0) == 0);
        lookupList.addAll(hasTenant ? activeMem.where((l) => l['tenant_id'] == tenantId || l['tenant_id'] == 'tenant_default' || l['tenant_id'] == 'global') : activeMem);
      }
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({
      'success': true,
      'server_timestamp': DateTime.now().toUtc().toIso8601String(),
      'camps': campsList,
      'users': usersList,
      'lookup_items': lookupList,
      'patients': patientsList,
      'clinical_visits': visitsList,
      'deleted_camp_ids': deletedCampIds,
      'deleted_user_ids': deletedUserIds,
      'deleted_lookup_ids': deletedLookupIds,
      'deleted_patient_ids': deletedPatientIds,
      'deleted_visit_ids': deletedVisitIds,
      'message': 'Pulled ${campsList.length} camps, ${usersList.length} staff, ${patientsList.length} patients from cloud.',
    }));
    await request.response.close();
  }

  Future<void> _handleGetCamps(HttpRequest request) async {
    final tenantId = request.uri.queryParameters['tenant_id'];
    final hasTenant = tenantId != null && tenantId.isNotEmpty && tenantId != 'global';
    final list = <Map<String, dynamic>>[];
    if (_isPgConnected && _connection != null) {
      try {
        String sql = 'SELECT id, camp_code, name, district, municipality, ward, venue, '
            'start_date, end_date, status, assigned_staff_ids, total_patients_registered, '
            'tenant_id, organization_name, created_at, updated_at, province, doctor_name, doctor_names, '
            'show_doctor_on_forms, nurse_names, show_nurse_on_forms '
            'FROM camps '
            "WHERE id NOT IN (SELECT id FROM deleted_entities WHERE entity_type = 'camp') ";
        final params = <String, dynamic>{};
        if (hasTenant) {
          sql += "AND (tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global') ";
          params['tenant_id'] = tenantId;
        }
        sql += 'ORDER BY updated_at DESC NULLS LAST, created_at DESC;';

        final rows = await _connection!.execute(
          Sql.named(sql),
          parameters: params,
        );
        for (final row in rows) {
          list.add({
            'id': row[0],
            'camp_code': row[1],
            'name': row[2],
            'district': row[3],
            'municipality': row[4],
            'ward': row[5],
            'venue': row[6],
            'start_date': row[7]?.toString(),
            'end_date': row[8]?.toString(),
            'status': row[9],
            'assigned_staff_ids': row[10],
            'total_patients_registered': row[11],
            'tenant_id': row[12],
            'organization_name': row[13],
            'created_at': row[14]?.toString(),
            'updated_at': row[15]?.toString(),
            'province': row[16] ?? 'Bagmati',
            'doctor_name': row[17] ?? '',
            'doctor_names': row[18] ?? '',
            'show_doctor_on_forms': row[19] is int
                ? row[19]
                : (row[19] == true
                    ? 1
                    : (row[19] == false
                        ? 0
                        : (((row[18]?.toString().trim().isNotEmpty ?? false) ||
                                (row[17]?.toString().trim().isNotEmpty ?? false))
                            ? 1
                            : 0))),
            'nurse_names': row[20] ?? '',
            'show_nurse_on_forms': row[21] is int ? row[21] : (row[21] == true ? 1 : 0),
          });
        }
      } catch (e) {
        print('Error fetching camps from Postgres: $e');
      }
    }
    if (!_isPgConnected && list.isEmpty) {
      final activeMemCamps = _memCamps.values.where(
        (c) => _memDeletedEntities[c['id']?.toString() ?? ''] != 'camp',
      );
      list.addAll(
        hasTenant
            ? activeMemCamps.where((c) =>
                c['tenant_id'] == tenantId ||
                c['tenant_id'] == 'tenant_default' ||
                c['tenant_id'] == 'global')
            : activeMemCamps,
      );
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode(list));
    await request.response.close();
  }

  Future<void> _handlePostCamp(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final id = map['id']?.toString() ?? 'camp-${DateTime.now().millisecondsSinceEpoch}';
    map['id'] = id;
    if ((await _deletedIds('camp')).contains(id)) {
      _memCamps.remove(id);
      if (_isPgConnected && _connection != null) {
        try {
          await _connection!.execute(
            Sql.named('DELETE FROM camps WHERE id = @id;'),
            parameters: {'id': id},
          );
        } catch (_) {}
      }
      print('! Ignoring POST /api/camps for deleted camp $id.');
      request.response.statusCode = HttpStatus.gone;
      request.response.write(jsonEncode({'error': 'Camp $id was deleted and cannot be re-created.'}));
      await request.response.close();
      return;
    }
    final status = (map['status']?.toString() ?? 'DRAFT').toUpperCase();
    map['status'] = status;

    // ✅ FIX: Capture the previously-stored value BEFORE mutating _memCamps.
    // _memCamps stores map references — assigning _memCamps[id] = map first would
    // make `previousStored` point to the same incoming object, breaking the comparison.
    final previousStored = _memCamps[id];

    final utcNow = DateTime.now().toUtc().toIso8601String();
    // ✅ FIX: Preserve the client's own updated_at timestamp instead of re-stamping
    // with server NOW(). Re-stamping made every incoming write look "newest", so a
    // stale CLOSED copy from any device could always win over a legitimate reopen.
    final incomingUpdatedAt = map['updated_at']?.toString();
    final effectiveUpdatedAt = (incomingUpdatedAt != null && incomingUpdatedAt.isNotEmpty)
        ? incomingUpdatedAt
        : utcNow;

    // ✅ FIX: Reject stale in-memory writes (newer-wins for _memCamps).
    if (previousStored != null) {
      final storedUpdated = DateTime.tryParse(previousStored['updated_at']?.toString() ?? '')?.toUtc();
      final incomingUpdated = DateTime.tryParse(effectiveUpdatedAt)?.toUtc();
      if (storedUpdated != null &&
          incomingUpdated != null &&
          storedUpdated.isAfter(incomingUpdated)) {
        // Incoming is older than what we already have — reject without broadcasting.
        print('[server] Rejected stale POST /api/camps $id: incoming=${incomingUpdated.toIso8601String()} stored=${storedUpdated.toIso8601String()}');
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode(previousStored));
        await request.response.close();
        return;
      }
    }
    map['updated_at'] = effectiveUpdatedAt;
    _memCamps[id] = map;

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            INSERT INTO camps (
              id, camp_code, name, province, district, municipality, ward, venue,
              start_date, end_date, status, assigned_staff_ids, total_patients_registered,
              tenant_id, organization_name, doctor_name, doctor_names, show_doctor_on_forms, nurse_names, show_nurse_on_forms, created_at, updated_at
            ) VALUES (
              @id, @camp_code, @name, @province, @district, @municipality, @ward, @venue,
              @start_date, @end_date, @status, @assigned_staff_ids, @total_patients_registered,
              @tenant_id, @organization_name, @doctor_name, @doctor_names, @show_doctor_on_forms, @nurse_names, @show_nurse_on_forms, @created_at::timestamptz, @updated_at::timestamptz
            )
            ON CONFLICT (id) DO UPDATE SET
              camp_code = EXCLUDED.camp_code,
              name = EXCLUDED.name,
              province = EXCLUDED.province,
              district = EXCLUDED.district,
              municipality = EXCLUDED.municipality,
              ward = EXCLUDED.ward,
              venue = EXCLUDED.venue,
              start_date = EXCLUDED.start_date,
              end_date = EXCLUDED.end_date,
              status = EXCLUDED.status,
              assigned_staff_ids = EXCLUDED.assigned_staff_ids,
              total_patients_registered = EXCLUDED.total_patients_registered,
              tenant_id = EXCLUDED.tenant_id,
              organization_name = EXCLUDED.organization_name,
              doctor_name = EXCLUDED.doctor_name,
              doctor_names = EXCLUDED.doctor_names,
              show_doctor_on_forms = EXCLUDED.show_doctor_on_forms,
              nurse_names = EXCLUDED.nurse_names,
              show_nurse_on_forms = EXCLUDED.show_nurse_on_forms,
              updated_at = EXCLUDED.updated_at
            -- ✅ FIX: Only update when the incoming row is actually newer.
            -- This prevents a stale CLOSED push (with an older timestamp) from
            -- overwriting a legitimate OPEN that was already stored on the server.
            WHERE camps.updated_at IS NULL
               OR EXCLUDED.updated_at::timestamptz >= camps.updated_at;
          '''),
          parameters: {
            'id': id,
            'camp_code': map['camp_code'] ?? 'KTM01',
            'name': map['name'] ?? '',
            'province': map['province'] ?? 'Bagmati',
            'district': map['district'] ?? '',
            'municipality': map['municipality'],
            'ward': map['ward'],
            'venue': map['venue'],
            'start_date': map['start_date'] ?? utcNow,
            'end_date': map['end_date'] ?? utcNow,
            'status': status,
            'assigned_staff_ids': map['assigned_staff_ids'],
            'total_patients_registered': map['total_patients_registered'] ?? 0,
            'tenant_id': map['tenant_id'] ?? 'tenant_default',
            'organization_name': map['organization_name'] ?? 'NEPAL',
            'doctor_name': map['doctor_name'] ?? '',
            'doctor_names': map['doctor_names'] ?? '',
            'show_doctor_on_forms': (map['show_doctor_on_forms'] is bool)
                ? (map['show_doctor_on_forms'] == true ? 1 : 0)
                : (map['show_doctor_on_forms'] ??
                    (((map['doctor_names']?.toString().trim().isNotEmpty ?? false) ||
                            (map['doctor_name']?.toString().trim().isNotEmpty ?? false))
                        ? 1
                        : 0)),
            'nurse_names': map['nurse_names'] ?? '',
            'show_nurse_on_forms': (map['show_nurse_on_forms'] is bool)
                ? (map['show_nurse_on_forms'] == true ? 1 : 0)
                : (map['show_nurse_on_forms'] ?? ((map['nurse_names']?.toString().trim().isNotEmpty ?? false) ? 1 : 0)),
            'created_at': map['created_at'] ?? utcNow,
            'updated_at': effectiveUpdatedAt,
          },
        );

        // Synchronize users.assigned_camp_ids with camp's assigned_staff_ids in Postgres
        final assignedStaffList = (map['assigned_staff_ids']?.toString() ?? '')
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet();

        final userRows = await _connection!.execute('SELECT id, assigned_camp_ids FROM users;');
        for (final uRow in userRows) {
          final uId = uRow[0]?.toString() ?? '';
          final rawCamps = (uRow[1]?.toString() ?? '')
              .split(',')
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toSet();
          bool changed = false;
          if (assignedStaffList.contains(uId)) {
            if (!rawCamps.contains(id)) {
              rawCamps.add(id);
              changed = true;
            }
          } else {
            if (rawCamps.contains(id)) {
              rawCamps.remove(id);
              changed = true;
            }
          }
          if (changed) {
            await _connection!.execute(
              Sql.named('UPDATE users SET assigned_camp_ids = @camps, updated_at = NOW() WHERE id = @id;'),
              parameters: {'camps': rawCamps.join(','), 'id': uId},
            );
          }
        }
      } catch (e) {
        print('Error saving camp or synchronizing users to Postgres: $e');
      }
    }

    final assignedStaffList = (map['assigned_staff_ids']?.toString() ?? '')
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    for (final u in _memUsers.values) {
      final uId = u['id']?.toString() ?? '';
      final rawCamps = (u['assigned_camp_ids']?.toString() ?? '')
          .split(',')
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty)
          .toSet();
      if (assignedStaffList.contains(uId)) {
        rawCamps.add(id);
      } else {
        rawCamps.remove(id);
      }
      u['assigned_camp_ids'] = rawCamps.join(',');
    }

    request.response.statusCode = HttpStatus.created;
    request.response.write(jsonEncode(map));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'camp_upsert', 'camp_id': id, 'timestamp': DateTime.now().toIso8601String()});
  }

  Future<void> _handleDeleteCamp(HttpRequest request) async {
    final id = request.uri.queryParameters['id'] ?? '';
    if (id.isNotEmpty) {
      _memCamps.remove(id);
      _memDeletedEntities[id] = 'camp';
      _memPatients.removeWhere((_, p) => p['camp_id'] == id);
      _memVisits.removeWhere((_, v) => v['camp_id'] == id);
      for (final u in _memUsers.values) {
        final rawCamps = (u['assigned_camp_ids']?.toString() ?? '')
            .split(',')
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty && c != id)
            .toList();
        u['assigned_camp_ids'] = rawCamps.join(',');
      }
      if (_isPgConnected && _connection != null) {
        try {
          // Delete related records first to satisfy foreign key constraints
          await _connection!.execute(
            Sql.named('DELETE FROM clinical_visits WHERE camp_id = @id'),
            parameters: {'id': id},
          );
          await _connection!.execute(
            Sql.named('DELETE FROM patients WHERE camp_id = @id'),
            parameters: {'id': id},
          );
          await _connection!.execute(
            Sql.named('DELETE FROM camps WHERE id = @id'),
            parameters: {'id': id},
          );
          await _connection!.execute(
            Sql.named('''
              INSERT INTO deleted_entities (id, entity_type, deleted_at)
              VALUES (@id, 'camp', NOW())
              ON CONFLICT (id) DO UPDATE SET entity_type = 'camp', deleted_at = NOW();
            '''),
            parameters: {'id': id},
          );
          final userRows = await _connection!.execute('SELECT id, assigned_camp_ids FROM users;');
          for (final uRow in userRows) {
            final uId = uRow[0]?.toString() ?? '';
            final rawCamps = (uRow[1]?.toString() ?? '')
                .split(',')
                .map((c) => c.trim())
                .where((c) => c.isNotEmpty)
                .toList();
            if (rawCamps.remove(id)) {
              await _connection!.execute(
                Sql.named('UPDATE users SET assigned_camp_ids = @camps, updated_at = NOW() WHERE id = @id;'),
                parameters: {'camps': rawCamps.join(','), 'id': uId},
              );
            }
          }
          // Auto-cleanup any orphaned patients or clinical visits in PG
          await _connection!.execute('DELETE FROM patients WHERE camp_id NOT IN (SELECT id FROM camps);');
          await _connection!.execute('DELETE FROM clinical_visits WHERE camp_id NOT IN (SELECT id FROM camps);');
          print('✓ Central Server deleted camp and associated records: $id');
        } catch (e) {
          print('Error deleting camp $id in Postgres: $e');
        }
      }
    }
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'camp_delete', 'camp_id': id, 'timestamp': DateTime.now().toIso8601String()});
  }

  Future<void> _handleGetUsers(HttpRequest request) async {
    final tenantId = request.uri.queryParameters['tenant_id'];
    final hasTenant = tenantId != null && tenantId.isNotEmpty && tenantId != 'global';
    final list = <Map<String, dynamic>>[];
    if (_isPgConnected && _connection != null) {
      try {
        String sql = 'SELECT id, name, email, phone, role, is_active, last_login_at, assigned_camp_ids, tenant_id, tenant_name, password_hash, pin_hash, updated_at FROM users ';
        final params = <String, dynamic>{};
        if (hasTenant) {
          sql += "WHERE (tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global') ";
          params['tenant_id'] = tenantId;
        }
        sql += 'ORDER BY name ASC;';

        final rows = await _connection!.execute(
          Sql.named(sql),
          parameters: params,
        );
        for (final row in rows) {
          final uid = row[0]?.toString() ?? '';
          final uemail = row[2]?.toString().toLowerCase().trim() ?? '';
          final urole = (uid == 'usr-superadmin-01' || uemail == 'admin@gynocamp.org') ? 'SUPER_ADMIN' : row[4];
          list.add({
            'id': row[0],
            'name': row[1],
            'email': row[2],
            'phone': row[3],
            'role': urole,
            'is_active': row[5],
            'last_login_at': row[6]?.toString(),
            'assigned_camp_ids': row[7],
            'tenant_id': row[8],
            'tenant_name': row[9],
            'password_hash': row[10],
            'pin_hash': row[11],
            'updated_at': row[12]?.toString(),
          });
        }
      } catch (_) {}
    }
    if (!_isPgConnected && list.isEmpty) {
      final memList = hasTenant ? _memUsers.values.where((u) => u['tenant_id'] == tenantId || u['tenant_id'] == 'tenant_default' || u['tenant_id'] == 'global') : _memUsers.values;
      for (final u in memList) {
        final uCopy = Map<String, dynamic>.from(u);
        final uid = uCopy['id']?.toString() ?? '';
        final uemail = uCopy['email']?.toString().toLowerCase().trim() ?? '';
        if (uid == 'usr-superadmin-01' || uemail == 'admin@gynocamp.org') {
          uCopy['role'] = 'SUPER_ADMIN';
        }
        list.add(uCopy);
      }
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode(list));
    await request.response.close();
  }

  /// Ids deleted through the API (camps, users, lookups). A client that still
  /// holds such a record locally must not bring it back by pushing it again.
  Future<Set<String>> _deletedIds(String entityType) async {
    final ids = {
      for (final e in _memDeletedEntities.entries)
        if (e.value == entityType) e.key,
    };
    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named('SELECT id FROM deleted_entities WHERE entity_type = @type;'),
          parameters: {'type': entityType},
        );
        ids.addAll(rows.map((r) => r[0].toString()));
      } catch (e) {
        print('Error reading deleted_entities ($entityType): $e');
      }
    }
    return ids;
  }

  Future<void> _handlePostUser(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final id = map['id']?.toString() ?? 'usr-${DateTime.now().millisecondsSinceEpoch}';
    final isRootAdmin = id == 'usr-superadmin-01' || (map['email']?.toString().toLowerCase().trim() == 'admin@gynocamp.org');
    final roleVal = isRootAdmin ? 'SUPER_ADMIN' : (map['role'] ?? 'data_taker');
    map['role'] = roleVal;
    map['id'] = id;
    if ((await _deletedIds('user')).contains(id)) {
      request.response.statusCode = HttpStatus.gone;
      request.response.write(jsonEncode({'error': 'User $id was deleted and cannot be re-created.'}));
      await request.response.close();
      return;
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    map['updated_at'] = (map['updated_at'] != null && map['updated_at'].toString().isNotEmpty)
        ? map['updated_at']
        : nowIso;
    _memUsers[id] = map;

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            INSERT INTO users (id, name, email, phone, role, is_active, last_login_at, assigned_camp_ids, tenant_id, tenant_name, password_hash, pin_hash, updated_at)
            VALUES (@id, @name, @email, @phone, @role, @is_active, @last_login_at, @assigned_camp_ids, @tenant_id, @tenant_name, @password_hash, @pin_hash, @updated_at::timestamptz)
            ON CONFLICT (id) DO UPDATE SET
              name = EXCLUDED.name,
              email = EXCLUDED.email,
              phone = EXCLUDED.phone,
              role = EXCLUDED.role,
              is_active = EXCLUDED.is_active,
              last_login_at = COALESCE(EXCLUDED.last_login_at, users.last_login_at),
              assigned_camp_ids = EXCLUDED.assigned_camp_ids,
              tenant_id = EXCLUDED.tenant_id,
              tenant_name = EXCLUDED.tenant_name,
              password_hash = COALESCE(NULLIF(EXCLUDED.password_hash, ''), users.password_hash),
              pin_hash = COALESCE(NULLIF(EXCLUDED.pin_hash, ''), users.pin_hash),
              updated_at = CASE
                WHEN EXCLUDED.password_hash IS NOT NULL AND EXCLUDED.password_hash != '' AND EXCLUDED.password_hash != users.password_hash
                THEN NOW()  -- credential changed: stamp NOW() so clients know this is fresh
                ELSE GREATEST(EXCLUDED.updated_at::timestamptz, users.updated_at)
              END;
          '''),
          parameters: {
            'id': id,
            'name': map['name'] ?? '',
            'email': map['email'] ?? '',
            'phone': map['phone'],
            'role': roleVal,
            'is_active': map['is_active'] ?? 1,
            'last_login_at': map['last_login_at'],
            'assigned_camp_ids': map['assigned_camp_ids'],
            'tenant_id': map['tenant_id'] ?? 'tenant_default',
            'tenant_name': map['tenant_name'] ?? 'NEPAL',
            'password_hash': map['password_hash'],
            'pin_hash': map['pin_hash'],
            'updated_at': map['updated_at'],
          },
        );
      } catch (_) {}
    }

    request.response.statusCode = HttpStatus.created;
    request.response.write(jsonEncode(map));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'user_upsert', 'user_id': id, 'timestamp': DateTime.now().toIso8601String()});
  }

  Future<void> _handleDeleteUser(HttpRequest request) async {
    final userId = request.uri.queryParameters['id'] ?? '';
    if (userId.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': 'Missing user id parameter'}));
      await request.response.close();
      return;
    }

    _memUsers.remove(userId);
    _memDeletedEntities[userId] = 'user';

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('DELETE FROM users WHERE id = @id;'),
          parameters: {'id': userId},
        );
        await _connection!.execute(
          Sql.named("INSERT INTO deleted_entities (id, entity_type, deleted_at) VALUES (@id, 'user', NOW()) ON CONFLICT (id) DO NOTHING;"),
          parameters: {'id': userId},
        );
      } catch (_) {}
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'deleted_user_id': userId}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'user_delete', 'user_id': userId, 'timestamp': DateTime.now().toIso8601String()});
  }

  Future<void> _handleDeleteLookup(HttpRequest request) async {
    final id = request.uri.queryParameters['id'] ?? '';
    if (id.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': 'Missing lookup id parameter'}));
      await request.response.close();
      return;
    }

    _memLookups.remove(id);
    _memDeletedEntities[id] = 'lookup';

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('DELETE FROM lookup_items WHERE id = @id;'),
          parameters: {'id': id},
        );
        await _connection!.execute(
          Sql.named("INSERT INTO deleted_entities (id, entity_type, deleted_at) VALUES (@id, 'lookup', NOW()) ON CONFLICT (id) DO NOTHING;"),
          parameters: {'id': id},
        );
      } catch (e) {
        print('Error deleting lookup item $id: $e');
      }
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'deleted_lookup_id': id}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'lookup_delete', 'lookup_id': id, 'timestamp': DateTime.now().toIso8601String()});
  }

  static bool _isHumanTokenId(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return false;
    return trimmed.toUpperCase().startsWith('GC-') ||
        RegExp(r'^\d{1,8}$').hasMatch(trimmed);
  }

  /// Deletes a patient (and associated clinical visits + tombstone) in both
  /// in-memory store and PostgreSQL. Returns false only if PostgreSQL deletion fails.
  Future<bool> _deletePatientById(String delPid) async {
    if (delPid.isEmpty) return false;
    final isTokenId = _isHumanTokenId(delPid);
    final memPat = _memPatients[delPid];
    final memTokenId = memPat?['patient_id']?.toString();

    if (_isPgConnected && _connection != null) {
      try {
        final existingRows = await _connection!.execute(
          Sql.named('SELECT patient_id FROM patients WHERE id = @id LIMIT 1;'),
          parameters: {'id': delPid},
        );
        final pgTokenId = existingRows.isNotEmpty ? existingRows.first[0]?.toString() : null;
        if (existingRows.isNotEmpty || !isTokenId) {
          if (pgTokenId != null && pgTokenId.isNotEmpty) {
            await _connection!.execute(
              Sql.named('DELETE FROM clinical_visits WHERE patient_id = @id OR LOWER(patient_id) = LOWER(@token_id);'),
              parameters: {'id': delPid, 'token_id': pgTokenId},
            );
          } else {
            await _connection!.execute(
              Sql.named('DELETE FROM clinical_visits WHERE patient_id = @id;'),
              parameters: {'id': delPid},
            );
          }
          await _connection!.execute(
            Sql.named('DELETE FROM patients WHERE id = @id;'),
            parameters: {'id': delPid},
          );
          if (!isTokenId) {
            await _connection!.execute(
              Sql.named('''
                INSERT INTO deleted_entities (id, entity_type, deleted_at)
                VALUES (@id, 'patient', NOW())
                ON CONFLICT (id) DO UPDATE SET entity_type = 'patient', deleted_at = NOW();
              '''),
              parameters: {'id': delPid},
            );
          }
        } else {
          // Never persist reusable GC-* Token IDs into deleted_entities
          await _connection!.execute(
            Sql.named('''
              DELETE FROM clinical_visits
              WHERE LOWER(patient_id) = LOWER(@id)
                AND NOT EXISTS (SELECT 1 FROM patients p WHERE LOWER(p.patient_id) = LOWER(@id));
            '''),
            parameters: {'id': delPid},
          );
        }
      } catch (e) {
        print('Error deleting patient $delPid: $e');
        return false;
      }
    }

    if (memPat != null || !isTokenId) {
      _memPatients.remove(delPid);
      _memVisits.removeWhere((_, v) =>
          v['patient_id'] == delPid ||
          (memTokenId != null && memTokenId.isNotEmpty && v['patient_id'] == memTokenId));
      if (!isTokenId) {
        _memDeletedEntities[delPid] = 'patient';
      }
    } else {
      final hasActiveOwner = _memPatients.values.any(
        (p) => (p['patient_id']?.toString() ?? '').toLowerCase() == delPid.toLowerCase(),
      );
      if (!hasActiveOwner) {
        _memVisits.removeWhere(
          (_, v) => (v['patient_id']?.toString() ?? '').toLowerCase() == delPid.toLowerCase(),
        );
      }
    }
    return true;
  }

  /// Deletes a clinical visit and records its tombstone in both memory and PostgreSQL.
  Future<bool> _deleteVisitById(String delVid) async {
    if (delVid.isEmpty) return false;
    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('DELETE FROM clinical_visits WHERE id = @id;'),
          parameters: {'id': delVid},
        );
        await _connection!.execute(
          Sql.named('''
            INSERT INTO deleted_entities (id, entity_type, deleted_at)
            VALUES (@id, 'clinical_visit', NOW())
            ON CONFLICT (id) DO UPDATE SET entity_type = 'clinical_visit', deleted_at = NOW();
          '''),
          parameters: {'id': delVid},
        );
      } catch (e) {
        print('Error deleting clinical visit $delVid: $e');
        return false;
      }
    }
    _memVisits.remove(delVid);
    _memDeletedEntities[delVid] = 'clinical_visit';
    return true;
  }

  Future<void> _recalculateCampPatientCounts() async {
    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute('''
          UPDATE camps 
          SET total_patients_registered = (
            SELECT COUNT(*) FROM patients WHERE patients.camp_id = camps.id
          );
        ''');
      } catch (_) {}
    }
  }

  Future<void> _handleDeletePatient(HttpRequest request) async {
    final id = request.uri.queryParameters['id']?.trim() ?? '';
    if (id.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': 'Missing patient id'}));
      await request.response.close();
      return;
    }
    final ok = await _deletePatientById(id);
    if (!ok) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(jsonEncode({'success': false, 'error': 'Failed to delete patient'}));
      await request.response.close();
      return;
    }
    await _recalculateCampPatientCounts();
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'deleted_patient_id': id}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {
      'action': 'patient_delete',
      'patient_id': id,
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _handleDeleteClinicalVisit(HttpRequest request) async {
    final id = request.uri.queryParameters['id']?.trim() ?? '';
    if (id.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': 'Missing clinical visit id'}));
      await request.response.close();
      return;
    }
    final ok = await _deleteVisitById(id);
    if (!ok) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(jsonEncode({'success': false, 'error': 'Failed to delete clinical visit'}));
      await request.response.close();
      return;
    }
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'deleted_visit_id': id}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {
      'action': 'visit_delete',
      'visit_id': id,
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _handleRenameTenant(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final tenantId = map['tenant_id']?.toString() ?? 'tenant_default';
    final orgName = (map['organization_name']?.toString() ?? '').trim();
    if (orgName.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': 'organization_name cannot be empty'}));
      await request.response.close();
      return;
    }

    final utcNow = DateTime.now().toUtc().toIso8601String();

    // 1. Update in-memory cache
    _memUsers.forEach((_, u) {
      if (u['tenant_id'] == tenantId || u['tenant_id'] == 'tenant_default' || u['tenant_id'] == 'global') {
        u['tenant_name'] = orgName;
        u['updated_at'] = utcNow;
      }
    });
    _memCamps.forEach((_, c) {
      if (c['tenant_id'] == tenantId || c['tenant_id'] == 'tenant_default' || c['tenant_id'] == 'global') {
        c['organization_name'] = orgName;
        c['updated_at'] = utcNow;
      }
    });

    // 2. Update PostgreSQL database
    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            UPDATE users
            SET tenant_name = @org_name, updated_at = NOW()
            WHERE tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global';
          '''),
          parameters: {'org_name': orgName, 'tenant_id': tenantId},
        );
        await _connection!.execute(
          Sql.named('''
            UPDATE camps
            SET organization_name = @org_name, updated_at = NOW()
            WHERE tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global';
          '''),
          parameters: {'org_name': orgName, 'tenant_id': tenantId},
        );
        print('✓ Central Cloud PostgreSQL: Tenant "$tenantId" renamed to "$orgName" across all users and camps.');
      } catch (e) {
        print('! Error in _handleRenameTenant: $e');
      }
    }

    // 3. Broadcast SSE update so connected clients refresh
    _broadcastSseEvent('sync_update', {'entity': 'tenant', 'action': 'rename', 'organization_name': orgName});

    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'success': true, 'organization_name': orgName}));
    await request.response.close();
  }

  Future<void> _handleGetDevices(HttpRequest request) async {
    final tenantId = request.uri.queryParameters['tenant_id'];
    final hasTenant = tenantId != null && tenantId.isNotEmpty && tenantId != 'global';
    final list = <Map<String, dynamic>>[];
    if (_isPgConnected && _connection != null) {
      try {
        String sql = 'SELECT device_id, device_name, model, hardware_fingerprint, status, '
            'registered_by_user_id, registered_by_name, otp_hash, otp_expires_at, '
            'registered_at, approved_at, approved_by_user_id, pin_hash, tenant_id '
            'FROM devices ';
        final params = <String, dynamic>{};
        if (hasTenant) {
          sql += "WHERE (tenant_id = @tenant_id OR tenant_id = 'tenant_default' OR tenant_id = 'global') ";
          params['tenant_id'] = tenantId;
        }
        sql += 'ORDER BY registered_at DESC;';

        final rows = await _connection!.execute(
          Sql.named(sql),
          parameters: params,
        );
        for (final row in rows) {
          list.add({
            'device_id': row[0],
            'device_name': row[1],
            'model': row[2],
            'hardware_fingerprint': row[3],
            'status': row[4],
            'registered_by_user_id': row[5],
            'registered_by_name': row[6],
            'otp_hash': row[7],
            'otp_expires_at': row[8]?.toString(),
            'registered_at': row[9]?.toString(),
            'approved_at': row[10]?.toString(),
            'approved_by_user_id': row[11],
            'pin_hash': row[12],
            'tenant_id': row[13],
          });
        }
      } catch (e) {
        print('Error querying devices from PostgreSQL: $e');
      }
    }
    // Merge any memory devices if not already present
    final memList = hasTenant ? _memDevices.values.where((d) => d['tenant_id'] == tenantId || d['tenant_id'] == 'tenant_default' || d['tenant_id'] == 'global') : _memDevices.values;
    for (final memDev in memList) {
      if (!list.any((d) => d['device_id'] == memDev['device_id'])) {
        list.add(memDev);
      }
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode(list));
    await request.response.close();
  }

  Future<void> _handleCheckDevice(HttpRequest request) async {
    final fp = request.uri.queryParameters['fingerprint'];
    if (fp == null || fp.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': 'Missing fingerprint query parameter'}));
      await request.response.close();
      return;
    }

    Map<String, dynamic>? found;
    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named(
            'SELECT device_id, device_name, model, hardware_fingerprint, status, '
            'registered_by_user_id, registered_by_name, otp_hash, otp_expires_at, '
            'registered_at, approved_at, approved_by_user_id, pin_hash, tenant_id '
            'FROM devices WHERE hardware_fingerprint = @fp LIMIT 1;'
          ),
          parameters: {'fp': fp},
        );
        if (rows.isNotEmpty) {
          final row = rows.first;
          found = {
            'device_id': row[0],
            'device_name': row[1],
            'model': row[2],
            'hardware_fingerprint': row[3],
            'status': row[4],
            'registered_by_user_id': row[5],
            'registered_by_name': row[6],
            'otp_hash': row[7],
            'otp_expires_at': row[8]?.toString(),
            'registered_at': row[9]?.toString(),
            'approved_at': row[10]?.toString(),
            'approved_by_user_id': row[11],
            'pin_hash': row[12],
            'tenant_id': row[13],
          };
        }
      } catch (e) {
        print('Error checking device in Postgres: $e');
      }
    }

    found ??= _memDevices.values.firstWhere(
      (d) => d['hardware_fingerprint'] == fp,
      orElse: () => {},
    );

    if (found.isEmpty) {
      request.response.statusCode = HttpStatus.ok;
      request.response.write(jsonEncode({
        'found': false,
        'status': 'unregistered',
        'message': 'Device not found or pending registration',
        'fingerprint': fp,
      }));
    } else {
      request.response.statusCode = HttpStatus.ok;
      request.response.write(jsonEncode(found));
    }
    await request.response.close();
  }

  Future<void> _handlePostDevice(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final deviceId = map['device_id']?.toString() ?? 'dev-${DateTime.now().millisecondsSinceEpoch}';
    map['device_id'] = deviceId;
    _memDevices[deviceId] = map;

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            INSERT INTO devices (
              device_id, device_name, model, hardware_fingerprint, status,
              registered_by_user_id, registered_by_name, otp_hash, otp_expires_at,
              registered_at, approved_at, approved_by_user_id, pin_hash, tenant_id
            ) VALUES (
              @device_id, @device_name, @model, @hardware_fingerprint, @status,
              @registered_by_user_id, @registered_by_name, @otp_hash, @otp_expires_at,
              @registered_at, @approved_at, @approved_by_user_id, @pin_hash, @tenant_id
            )
            ON CONFLICT (device_id) DO UPDATE SET
              device_name = EXCLUDED.device_name,
              model = EXCLUDED.model,
              hardware_fingerprint = EXCLUDED.hardware_fingerprint,
              status = EXCLUDED.status,
              registered_by_user_id = EXCLUDED.registered_by_user_id,
              registered_by_name = EXCLUDED.registered_by_name,
              otp_hash = EXCLUDED.otp_hash,
              otp_expires_at = EXCLUDED.otp_expires_at,
              approved_at = EXCLUDED.approved_at,
              approved_by_user_id = EXCLUDED.approved_by_user_id,
              pin_hash = EXCLUDED.pin_hash;
          '''),
          parameters: {
            'device_id': deviceId,
            'device_name': map['device_name'] ?? 'Field Tablet',
            'model': map['model'] ?? 'Android Tablet',
            'hardware_fingerprint': map['hardware_fingerprint'] ?? '',
            'status': map['status'] ?? 'PENDING_APPROVAL',
            'registered_by_user_id': map['registered_by_user_id'],
            'registered_by_name': map['registered_by_name'],
            'otp_hash': map['otp_hash'],
            'otp_expires_at': map['otp_expires_at'],
            'registered_at': map['registered_at'] ?? DateTime.now().toIso8601String(),
            'approved_at': map['approved_at'],
            'approved_by_user_id': map['approved_by_user_id'],
            'pin_hash': map['pin_hash'],
            'tenant_id': map['tenant_id'] ?? 'tenant_default',
          },
        );
      } catch (e) {
        print('Error inserting/updating device in Postgres: $e');
      }
    }

    // Bind the device's OCR secret AFTER the row exists (first write wins; later callers cannot overwrite it).
    final presentedSecret = request.headers.value('x-device-secret')?.trim() ?? '';
    if (presentedSecret.length >= 32) {
      await _bindDeviceSecret(deviceId, _hashDeviceSecret(presentedSecret));
    }

    print('✓ Central Server registered/updated device: $deviceId (${map['device_name']}, status: ${map['status']})');
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode(map));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'device_upsert', 'device_id': deviceId, 'status': map['status'], 'timestamp': DateTime.now().toIso8601String()});
  }

  Future<void> _handleApproveDevice(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final deviceId = map['device_id']?.toString() ?? '';
    final adminUserId = map['approved_by_user_id']?.toString() ?? 'admin';
    final nowIso = DateTime.now().toIso8601String();

    if (_memDevices.containsKey(deviceId)) {
      _memDevices[deviceId]!['status'] = 'APPROVED';
      _memDevices[deviceId]!['approved_at'] = nowIso;
      _memDevices[deviceId]!['approved_by_user_id'] = adminUserId;
    }

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            UPDATE devices
            SET status = 'APPROVED', approved_at = NOW(), approved_by_user_id = @admin_id
            WHERE device_id = @id;
          '''),
          parameters: {
            'id': deviceId,
            'admin_id': adminUserId,
          },
        );
      } catch (e) {
        print('Error approving device in Postgres: $e');
      }
    }

    print('✓ Central Server approved device $deviceId by admin $adminUserId');
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'device_id': deviceId, 'status': 'APPROVED'}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'device_approved', 'device_id': deviceId, 'timestamp': DateTime.now().toIso8601String()});
  }

  Future<void> _handleRevokeDevice(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final deviceId = map['device_id']?.toString() ?? '';

    if (_memDevices.containsKey(deviceId)) {
      _memDevices[deviceId]!['status'] = 'REVOKED';
    }

    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            UPDATE devices
            SET status = 'REVOKED'
            WHERE device_id = @id;
          '''),
          parameters: {'id': deviceId},
        );
      } catch (e) {
        print('Error revoking device in Postgres: $e');
      }
    }

    print('✓ Central Server revoked device $deviceId');
    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'device_id': deviceId, 'status': 'REVOKED'}));
    await request.response.close();
    _broadcastSseEvent('sync_update', {'action': 'device_revoked', 'device_id': deviceId, 'timestamp': DateTime.now().toIso8601String()});
  }

  // ============================================================
  //  Cloud OCR proxy (Gemini) - device authenticated
  // ============================================================

  String _hashDeviceSecret(String secret) =>
      sha256.convert(utf8.encode('gynocamp_device_secret:$secret')).toString();

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// First-write-wins binding of a device secret hash.
  Future<bool> _bindDeviceSecret(String deviceId, String hash) async {
    var bound = false;
    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named('UPDATE devices SET secret_hash = @h WHERE device_id = @id AND secret_hash IS NULL RETURNING device_id;'),
          parameters: {'h': hash, 'id': deviceId},
        );
        bound = rows.isNotEmpty;
      } catch (e) {
        print('! [server] Error binding device secret in PG: $e');
      }
    }
    if (!_deviceSecretHashes.containsKey(deviceId)) {
      _deviceSecretHashes[deviceId] = hash;
      bound = true;
    }
    return bound;
  }

  /// Looks up a device by hardware fingerprint for OCR authentication.
  Future<Map<String, String?>?> _lookupDeviceForOcrAuth(String fingerprint) async {
    String? deviceId;
    String? status;
    String? secretHash;

    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named('SELECT device_id, status, secret_hash FROM devices WHERE hardware_fingerprint = @fp LIMIT 1;'),
          parameters: {'fp': fingerprint},
        );
        if (rows.isNotEmpty) {
          deviceId = rows.first[0]?.toString();
          status = rows.first[1]?.toString();
          secretHash = rows.first[2]?.toString();
        }
      } catch (e) {
        print('! [server] Error looking up device for OCR auth: $e');
      }
    }

    if (deviceId == null) {
      for (final d in _memDevices.values) {
        if (d['hardware_fingerprint']?.toString() == fingerprint) {
          deviceId = d['device_id']?.toString();
          status = d['status']?.toString();
          break;
        }
      }
    }
    if (deviceId == null) return null;
    secretHash ??= _deviceSecretHashes[deviceId];
    return {'device_id': deviceId, 'status': status, 'secret_hash': secretHash};
  }

  Future<void> _ocrReply(HttpRequest request, int status, Map<String, dynamic> body, {Map<String, String>? headers}) async {
    request.response.statusCode = status;
    headers?.forEach((k, v) => request.response.headers.set(k, v));
    request.response.write(jsonEncode(body));
    await request.response.close();
  }

  Future<void> _handleOcrExtract(HttpRequest request) async {
    final started = DateTime.now();
    final remoteIp = request.connectionInfo?.remoteAddress.address ?? 'unknown';

    // Throttle clients that keep failing authentication.
    final blockedFor = _ocrAuthFailLimiter.check('ip:$remoteIp');
    if (blockedFor != null) {
      await _ocrReply(
        request,
        HttpStatus.tooManyRequests,
        {'success': false, 'code': 'RATE_LIMITED', 'error': 'Too many failed attempts. Try again later.'},
        headers: {'Retry-After': blockedFor.inSeconds.clamp(1, 86400).toString()},
      );
      return;
    }

    Future<void> deny(int status, String code, String message) async {
      _ocrAuthFailLimiter.record('ip:$remoteIp');
      await _ocrReply(request, status, {'success': false, 'code': code, 'error': message});
    }

    // 1. Authenticate the calling device (before reading any body).
    final fingerprint = request.headers.value('x-device-fingerprint')?.trim() ?? '';
    final secret = request.headers.value('x-device-secret')?.trim() ?? '';
    if (fingerprint.isEmpty || secret.length < 32) {
      await deny(HttpStatus.unauthorized, 'DEVICE_CREDENTIALS_REQUIRED', 'Device credentials are required.');
      return;
    }
    if (request.contentLength > _maxOcrBodyBytes) {
      await _ocrReply(request, HttpStatus.requestEntityTooLarge, {'success': false, 'code': 'TOO_LARGE', 'error': 'Image is too large.'});
      return;
    }

    final device = await _lookupDeviceForOcrAuth(fingerprint);
    if (device == null || device['status']?.toUpperCase() != 'APPROVED') {
      await deny(HttpStatus.forbidden, 'DEVICE_NOT_APPROVED', 'This device is not approved for OCR digitization.');
      return;
    }

    final deviceId = device['device_id']!;
    final presentedHash = _hashDeviceSecret(secret);
    final storedHash = device['secret_hash'];
    if (storedHash == null || storedHash.isEmpty) {
      // Trust-on-first-use for devices approved before secrets existed.
      await _bindDeviceSecret(deviceId, presentedHash);
      print('✓ [ocr] Bound OCR secret for pre-existing approved device $deviceId');
    } else if (!_constantTimeEquals(storedHash, presentedHash)) {
      await deny(HttpStatus.unauthorized, 'DEVICE_SECRET_INVALID', 'Invalid device credentials.');
      return;
    }

    // 2. Per-device rate limit.
    final wait = _ocrLimiter.tryAcquire('dev:$deviceId');
    if (wait != null) {
      final retrySec = wait.inSeconds.clamp(1, 86400);
      await _ocrReply(
        request,
        HttpStatus.tooManyRequests,
        {
          'success': false,
          'code': 'RATE_LIMITED',
          'retryAfterSeconds': retrySec,
          'error': 'OCR rate limit reached for this device. Auto-retry in ${retrySec}s.',
        },
        headers: {'Retry-After': retrySec.toString()},
      );
      return;
    }

    // 3. Read body with a hard size cap.
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > _maxOcrBodyBytes) {
        await _ocrReply(request, HttpStatus.requestEntityTooLarge, {'success': false, 'code': 'TOO_LARGE', 'error': 'Image is too large.'});
        return;
      }
      builder.add(chunk);
    }

    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(builder.takeBytes())) as Map<String, dynamic>;
    } catch (_) {
      await _ocrReply(request, HttpStatus.badRequest, {'success': false, 'code': 'BAD_REQUEST', 'error': 'Invalid JSON body.'});
      return;
    }

    final imageBase64 = data['imageBase64'];
    final mimeType = data['mimeType'];
    final pageNumber = data['pageNumber'];
    if (imageBase64 is! String || mimeType is! String || pageNumber is! int) {
      await _ocrReply(request, HttpStatus.badRequest, {'success': false, 'code': 'BAD_REQUEST', 'error': 'imageBase64, mimeType and pageNumber are required.'});
      return;
    }

    // 4. Call the configured Cloud OCR provider with server-held key(s).
    try {
      final extraction = await _ocrRouter.extractTextWithMeta(
        imageBase64: imageBase64,
        mimeType: mimeType,
        pageNumber: pageNumber,
      );
      final ms = DateTime.now().difference(started).inMilliseconds;
      final modelTag = extraction.model != null ? ' model=${extraction.model}' : '';
      final modeTag = extraction.mode != null ? ' mode=${extraction.mode}' : '';
      final fallbackTag = extraction.usedFallback ? ' (fallback)' : '';
      // Never log image bytes or extracted patient data.
      print(
        '✓ [ocr] device=$deviceId page=$pageNumber provider=${extraction.provider}'
        '$modelTag$modeTag$fallbackTag ok in ${ms}ms',
      );
      await _ocrReply(request, HttpStatus.ok, {'success': true, 'text': extraction.text});
    } on GeminiProxyException catch (e) {
      print('! [ocr] device=$deviceId page=$pageNumber failed: ${e.code}');
      await _ocrReply(request, e.statusCode, {'success': false, 'code': e.code, 'error': e.message});
    } catch (e) {
      print('! [ocr] device=$deviceId unexpected error: ${e.runtimeType}');
      await _ocrReply(request, HttpStatus.internalServerError, {'success': false, 'code': 'OCR_ERROR', 'error': 'OCR service failed.'});
    }
  }

  // ============================================================
  //  Staff Authentication & Password Reset (SMTP) Infrastructure
  // ============================================================

  Future<void> _handleForgotPassword(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final rawEmail = map['email']?.toString() ?? '';
    final email = rawEmail.trim().toLowerCase();

    if (email.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'Please provide a valid staff email address.'}));
      await request.response.close();
      return;
    }

    // 1. Verify that email belongs to an ACTIVE registered staff member
    Map<String, dynamic>? staffUser;
    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named('SELECT id, name, email, is_active FROM users WHERE LOWER(email) = LOWER(@email) LIMIT 1;'),
          parameters: {'email': email},
        );
        if (rows.isNotEmpty) {
          staffUser = {
            'id': rows.first[0]?.toString(),
            'name': rows.first[1]?.toString() ?? 'Staff Member',
            'email': rows.first[2]?.toString() ?? email,
            'is_active': (rows.first[3] is int) ? (rows.first[3] as int) == 1 : (rows.first[3] as bool? ?? true),
          };
        }
      } catch (e) {
        print('! [server] Error looking up staff user in PG: $e');
      }
    }

    if (staffUser == null) {
      for (final u in _memUsers.values) {
        if (u['email']?.toString().trim().toLowerCase() == email) {
          staffUser = {
            'id': u['id']?.toString(),
            'name': u['name']?.toString() ?? 'Staff Member',
            'email': u['email']?.toString() ?? email,
            'is_active': (u['is_active'] is int) ? (u['is_active'] as int) == 1 : (u['is_active'] as bool? ?? true),
          };
          break;
        }
      }
    }

    if (staffUser == null) {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write(jsonEncode({
        'success': false,
        'error': 'No registered staff account found with this email. Only active personnel can reset passwords.',
      }));
      await request.response.close();
      return;
    }

    if (staffUser['is_active'] != true) {
      request.response.statusCode = HttpStatus.forbidden;
      request.response.write(jsonEncode({
        'success': false,
        'error': 'This staff account has been deactivated or suspended. Please contact your Super Administrator.',
      }));
      await request.response.close();
      return;
    }

    // 2. Generate 6-digit numeric OTP
    final rng = Random.secure();
    final code = (100000 + rng.nextInt(900000)).toString();
    final tokenId = 'tok-${DateTime.now().millisecondsSinceEpoch}';
    final expiresAt = DateTime.now().toUtc().add(const Duration(minutes: 15));

    // Store in memory
    _memPasswordResetTokens[email] = {
      'id': tokenId,
      'email': email,
      'token_code': code,
      'expires_at': expiresAt.toIso8601String(),
      'attempts': 0,
      'is_used': 0,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

    // Store in PostgreSQL
    if (_isPgConnected && _connection != null) {
      try {
        await _connection!.execute(
          Sql.named('''
            INSERT INTO password_reset_tokens (id, email, token_code, expires_at, attempts, is_used, created_at)
            VALUES (@id, @email, @code, @expires_at::timestamptz, 0, 0, NOW());
          '''),
          parameters: {
            'id': tokenId,
            'email': email,
            'code': code,
            'expires_at': expiresAt.toIso8601String(),
          },
        );
      } catch (e) {
        print('! [server] Error saving reset token to PostgreSQL: $e');
      }
    }

    // 3. Send email via SMTP
    final smtpHost = _getEnv('SMTP_HOST', 'smtp.gmail.com');
    final smtpPort = int.tryParse(_getEnv('SMTP_PORT', '587')) ?? 587;
    var smtpUser = _getEnv('SMTP_USER');
    var smtpPass = _getEnv('SMTP_PASSWORD');
    final smtpFromName = _getEnv('SMTP_FROM_NAME', 'GynoCamp Security Network');
    final smtpFromEmail = _getEnv('SMTP_FROM_EMAIL', smtpUser.isNotEmpty ? smtpUser : 'no-reply@gynocamp.org');
    final smtpSecure = (_getEnv('SMTP_SECURE', 'false')).toLowerCase() == 'true' || smtpPort == 465;

    // Auto-fix: If user supplied display name as SMTP_USER instead of email for Gmail, fallback to smtpFromEmail
    if (!smtpUser.contains('@') && smtpFromEmail.contains('@') && smtpHost.toLowerCase().contains('gmail')) {
      smtpUser = smtpFromEmail;
    }
    // Auto-fix: Strip spaces from Google App Password if present
    if (smtpHost.toLowerCase().contains('gmail')) {
      smtpPass = smtpPass.replaceAll(' ', '');
    }

    bool emailSent = false;
    String? emailError;

    if (smtpUser.isNotEmpty && smtpPass.isNotEmpty) {
      try {
        final SmtpServer smtpServer;
        if (smtpHost.toLowerCase().contains('gmail')) {
          smtpServer = gmail(smtpUser, smtpPass);
        } else {
          smtpServer = SmtpServer(
            smtpHost,
            port: smtpPort,
            ssl: smtpSecure,
            username: smtpUser,
            password: smtpPass,
            allowInsecure: true,
          );
        }

        final staffName = staffUser['name']?.toString() ?? 'Staff Member';
        final message = Message()
          ..from = Address(smtpFromEmail, smtpFromName)
          ..recipients.add(email)
          ..subject = 'GynoCamp Security Code: $code'
          ..text = 'Hello $staffName,\n\nYour GynoCamp password reset verification code is: $code\nThis code will expire in 15 minutes.\n\nIf you did not request this, please contact your administrator.'
          ..html = _generateResetEmailHtml(code, staffName);

        await send(message, smtpServer);
        emailSent = true;
        print('✓ [SMTP] Password reset code sent to $email successfully ($smtpHost:$smtpPort).');
      } catch (e) {
        emailError = e.toString();
        print('! [SMTP Error] Failed to send email to $email: $e');
      }
    } else {
      print('! [SMTP Notice] SMTP_USER or SMTP_PASSWORD not set in environment.');
      print('! [SMTP Dev OTP] Security reset code for $email: $code');
      emailSent = true;
    }

    if (!emailSent && emailError != null) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(jsonEncode({
        'success': false,
        'error': 'Failed to deliver verification email via SMTP ($emailError). Please check server SMTP credentials.',
      }));
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({
      'success': true,
      'message': 'A 6-digit verification code has been sent to $email.',
      'expires_in_minutes': 15,
      if (smtpUser.isEmpty || smtpPass.isEmpty) 'dev_code': code,
    }));
    await request.response.close();
  }

  Future<void> _handleVerifyResetCode(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final email = (map['email']?.toString() ?? '').trim().toLowerCase();
    final code = (map['code']?.toString() ?? '').trim();

    if (email.isEmpty || code.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'Email and verification code are required.'}));
      await request.response.close();
      return;
    }

    Map<String, dynamic>? tokenRecord;
    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named('''
            SELECT id, token_code, expires_at, attempts, is_used
            FROM password_reset_tokens
            WHERE LOWER(email) = LOWER(@email)
            ORDER BY created_at DESC
            LIMIT 1;
          '''),
          parameters: {'email': email},
        );
        if (rows.isNotEmpty) {
          final row = rows.first;
          tokenRecord = {
            'id': row[0]?.toString(),
            'token_code': row[1]?.toString(),
            'expires_at': row[2]?.toString(),
            'attempts': row[3] is int ? row[3] as int : int.tryParse(row[3].toString()) ?? 0,
            'is_used': (row[4] is int) ? (row[4] as int) == 1 : (row[4] as bool? ?? false),
          };
        }
      } catch (e) {
        print('! [server] Error checking reset token in PG: $e');
      }
    }

    tokenRecord ??= _memPasswordResetTokens[email];

    if (tokenRecord == null) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'No active reset request found for this email.'}));
      await request.response.close();
      return;
    }

    final isUsed = tokenRecord['is_used'] == true || tokenRecord['is_used'] == 1;
    if (isUsed) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'This code has already been used. Please request a new code.'}));
      await request.response.close();
      return;
    }

    final expiresAtStr = tokenRecord['expires_at']?.toString();
    final expiresAt = expiresAtStr != null ? DateTime.tryParse(expiresAtStr)?.toUtc() : null;
    if (expiresAt != null && DateTime.now().toUtc().isAfter(expiresAt)) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'This verification code has expired. Please request a new code.'}));
      await request.response.close();
      return;
    }

    int attempts = tokenRecord['attempts'] is int ? tokenRecord['attempts'] as int : int.tryParse(tokenRecord['attempts'].toString()) ?? 0;
    if (attempts >= 5) {
      request.response.statusCode = HttpStatus.tooManyRequests;
      request.response.write(jsonEncode({'success': false, 'error': 'Too many failed attempts. For security, please request a new code.'}));
      await request.response.close();
      return;
    }

    final storedCode = tokenRecord['token_code']?.toString() ?? '';
    if (storedCode != code) {
      attempts++;
      tokenRecord['attempts'] = attempts;
      if (_memPasswordResetTokens.containsKey(email)) {
        _memPasswordResetTokens[email]!['attempts'] = attempts;
      }
      if (_isPgConnected && _connection != null && tokenRecord['id'] != null) {
        try {
          await _connection!.execute(
            Sql.named('UPDATE password_reset_tokens SET attempts = @attempts WHERE id = @id;'),
            parameters: {'attempts': attempts, 'id': tokenRecord['id']},
          );
        } catch (_) {}
      }
      final remaining = 5 - attempts;
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({
        'success': false,
        'error': 'Incorrect code. $remaining attempt${remaining == 1 ? '' : 's'} remaining.',
      }));
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({'success': true, 'message': 'Verification code verified successfully.'}));
    await request.response.close();
  }

  Future<void> _handleResetPassword(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final map = jsonDecode(body) as Map<String, dynamic>;
    final email = (map['email']?.toString() ?? '').trim().toLowerCase();
    final code = (map['code']?.toString() ?? '').trim();
    final newPassword = (map['new_password']?.toString() ?? '').trim();
    final newPin = (map['new_pin']?.toString() ?? '').trim();

    if (email.isEmpty || code.isEmpty || newPassword.isEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'Email, code, and new password are required.'}));
      await request.response.close();
      return;
    }

    if (newPassword.length < 6) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'Password must be at least 6 characters long.'}));
      await request.response.close();
      return;
    }

    // Verify token validity again
    Map<String, dynamic>? tokenRecord;
    if (_isPgConnected && _connection != null) {
      try {
        final rows = await _connection!.execute(
          Sql.named('''
            SELECT id, token_code, expires_at, is_used
            FROM password_reset_tokens
            WHERE LOWER(email) = LOWER(@email)
            ORDER BY created_at DESC
            LIMIT 1;
          '''),
          parameters: {'email': email},
        );
        if (rows.isNotEmpty) {
          final row = rows.first;
          tokenRecord = {
            'id': row[0]?.toString(),
            'token_code': row[1]?.toString(),
            'expires_at': row[2]?.toString(),
            'is_used': (row[3] is int) ? (row[3] as int) == 1 : (row[3] as bool? ?? false),
          };
        }
      } catch (e) {
        print('! [server] Error verifying token record in PG: $e');
      }
    }

    tokenRecord ??= _memPasswordResetTokens[email];

    if (tokenRecord == null ||
        tokenRecord['token_code']?.toString() != code ||
        tokenRecord['is_used'] == true ||
        tokenRecord['is_used'] == 1) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'Invalid or already consumed reset code.'}));
      await request.response.close();
      return;
    }

    final expiresAtStr = tokenRecord['expires_at']?.toString();
    final expiresAt = expiresAtStr != null ? DateTime.tryParse(expiresAtStr)?.toUtc() : null;
    if (expiresAt != null && DateTime.now().toUtc().isAfter(expiresAt)) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'success': false, 'error': 'Verification code has expired. Please request a new one.'}));
      await request.response.close();
      return;
    }

    // Hash the new password & optional PIN
    final passHash = sha256.convert(utf8.encode(newPassword)).toString();
    final pinHash = newPin.isNotEmpty
        ? sha256.convert(utf8.encode('gyno_camp_salt_2026:$newPin:gyno_camp_salt_2026')).toString()
        : null;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    String? matchedUserId;

    // Update in-memory users cache
    for (final u in _memUsers.values) {
      if (u['email']?.toString().trim().toLowerCase() == email) {
        u['password_hash'] = passHash;
        if (pinHash != null) u['pin_hash'] = pinHash;
        u['updated_at'] = nowIso;
        matchedUserId = u['id']?.toString();
        break;
      }
    }

    if (_memPasswordResetTokens.containsKey(email)) {
      _memPasswordResetTokens[email]!['is_used'] = 1;
    }

    // Update PostgreSQL
    if (_isPgConnected && _connection != null) {
      try {
        final updateSql = pinHash != null
            ? '''
              UPDATE users
              SET password_hash = @pass,
                  pin_hash = @pin,
                  updated_at = NOW()
              WHERE LOWER(email) = LOWER(@email)
              RETURNING id;
            '''
            : '''
              UPDATE users
              SET password_hash = @pass,
                  updated_at = NOW()
              WHERE LOWER(email) = LOWER(@email)
              RETURNING id;
            ''';

        final params = <String, dynamic>{
          'pass': passHash,
          'email': email,
        };
        if (pinHash != null) params['pin'] = pinHash;

        final updateRows = await _connection!.execute(
          Sql.named(updateSql),
          parameters: params,
        );
        if (updateRows.isNotEmpty) {
          matchedUserId ??= updateRows.first[0]?.toString();
        }

        if (tokenRecord['id'] != null) {
          await _connection!.execute(
            Sql.named('UPDATE password_reset_tokens SET is_used = 1 WHERE id = @id;'),
            parameters: {'id': tokenRecord['id']},
          );
        }
      } catch (e) {
        print('! [server] Error updating user password in PostgreSQL: $e');
      }
    }

    print('✓ [server] Password reset completed successfully for staff: $email (User ID: $matchedUserId)');

    // Broadcast SSE sync so all active tablets / client browsers pull updated user credential
    if (matchedUserId != null) {
      _broadcastSseEvent('sync_update', {
        'action': 'user_upsert',
        'user_id': matchedUserId,
        'timestamp': nowIso,
      });
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.write(jsonEncode({
      'success': true,
      'message': 'Password has been successfully updated. You may now sign in with your new credentials.',
    }));
    await request.response.close();
  }

  String _generateResetEmailHtml(String code, String recipientName) {
    final digits = code.trim().split('');
    final digitsHtml = digits.map((d) => '''
      <td width="38" height="46" align="center" valign="middle" style="background-color: #F1F5F9; border: 2px solid #CBD5E1; border-radius: 8px; font-family: 'Courier New', Courier, monospace; font-size: 26px; font-weight: 800; color: #1E0A38; text-align: center; padding: 0;">
        $d
      </td>
    ''').join('');

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Password Reset Verification Code</title>
</head>
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #F8FAFC; margin: 0; padding: 16px; color: #1E293B;">
  <div style="max-width: 500px; margin: 0 auto; background: #FFFFFF; border-radius: 12px; border: 1px solid #E2E8F0; overflow: hidden; box-shadow: 0 4px 6px -1px rgba(0, 0, 0, 0.05);">
    <div style="background: linear-gradient(135deg, #1E0A38 0%, #4A154B 100%); padding: 24px 20px; text-align: center;">
      <h1 style="color: #FFFFFF; font-size: 20px; margin: 0; font-weight: 800; letter-spacing: -0.5px;">GynoCamp Health Outreach</h1>
      <p style="color: #E2E8F0; font-size: 12.5px; margin: 6px 0 0 0;">Secure Staff Authentication Portal</p>
    </div>
    <div style="padding: 24px 20px;">
      <h2 style="font-size: 17px; font-weight: 700; color: #0F172A; margin-top: 0;">Password Reset Request</h2>
      <p style="font-size: 14px; line-height: 1.5; color: #475569;">Hello $recipientName,</p>
      <p style="font-size: 14px; line-height: 1.5; color: #475569;">
        We received a request to reset the password for your GynoCamp staff account. Use the verification code below to authorize your password change:
      </p>
      <div style="text-align: center; margin: 24px 0;">
        <table align="center" border="0" cellpadding="0" cellspacing="6" style="margin: 0 auto; border-collapse: separate;">
          <tr>
            $digitsHtml
          </tr>
        </table>
        <div style="margin-top: 10px; font-size: 12px; color: #64748B;">
          Plain text code: <strong style="color: #1E0A38; font-family: monospace; letter-spacing: 2px;">$code</strong>
        </div>
      </div>
      <p style="font-size: 13px; color: #64748B; line-height: 1.5;">
        ⏳ <strong>Security Note:</strong> This verification code will expire in <strong>15 minutes</strong> and can only be used once.
      </p>
      <div style="margin-top: 20px; padding: 12px 16px; background-color: #FEF2F2; border-left: 4px solid #EF4444; border-radius: 4px;">
        <p style="font-size: 12px; color: #991B1B; margin: 0; line-height: 1.4;">
          If you did not request this password reset, please ignore this email or notify your Super Administrator immediately.
        </p>
      </div>
    </div>
    <div style="background-color: #F8FAFC; padding: 14px 20px; border-top: 1px solid #E2E8F0; text-align: center;">
      <p style="font-size: 11px; color: #94A3B8; margin: 0;">
        Nepal Gynaecological Camp Management System • Outreach Health Center
      </p>
    </div>
  </div>
</body>
</html>
''';
  }

  // ============================================================
  //  SSE (Server-Sent Events) Real-Time Push Infrastructure
  // ============================================================

  /// Handle a new SSE client connection. Keeps the response open.
  Future<void> _handleSseEvents(HttpRequest request) async {
    final deviceId = request.uri.queryParameters['deviceId'] ?? 'unknown';
    print('→ SSE client connected: deviceId=$deviceId');

    request.response.bufferOutput = false;
    request.response.headers.set('Content-Type', 'text/event-stream; charset=utf-8');
    request.response.headers.set('Cache-Control', 'no-cache, no-transform');
    request.response.headers.set('Connection', 'keep-alive');
    request.response.headers.set('Access-Control-Allow-Origin', '*');
    request.response.headers.set('Access-Control-Allow-Headers', '*');
    request.response.headers.set('Access-Control-Allow-Methods', 'GET, OPTIONS');

    // Send initial heartbeat
    request.response.write('event: connected\ndata: {"status":"connected","server_time":"${DateTime.now().toUtc().toIso8601String()}"}\n\n');

    final client = _SseClient(deviceId: deviceId, response: request.response);
    _sseClients.add(client);

    // Keep connection alive with periodic heartbeats
    final heartbeat = Stream.periodic(const Duration(seconds: 15), (count) => count);
    final heartbeatSub = heartbeat.listen((_) {
      try {
        request.response.write('event: heartbeat\ndata: {"time":"${DateTime.now().toUtc().toIso8601String()}"}\n\n');
      } catch (_) {
        // Client disconnected
      }
    });

    // Wait for client disconnect
    request.response.done.then((_) {
      _sseClients.remove(client);
      heartbeatSub.cancel();
      print('← SSE client disconnected: deviceId=$deviceId (${_sseClients.length} remaining)');
    }).catchError((_) {
      _sseClients.remove(client);
      heartbeatSub.cancel();
    });
  }

  /// Broadcast an SSE event to all connected clients, optionally excluding the sender
  void _broadcastSseEvent(String eventType, Map<String, dynamic> data, {String? excludeDeviceId}) {
    final payload = 'event: $eventType\ndata: ${jsonEncode(data)}\n\n';
    final deadClients = <_SseClient>[];

    for (final client in _sseClients) {
      if (excludeDeviceId != null && client.deviceId == excludeDeviceId) continue;
      try {
        client.response.write(payload);
      } catch (_) {
        deadClients.add(client);
      }
    }

    // Clean up dead connections
    for (final dead in deadClients) {
      _sseClients.remove(dead);
    }

    if (_sseClients.isNotEmpty || deadClients.isNotEmpty) {
      print('📡 SSE broadcast: $eventType → ${_sseClients.length} clients (${deadClients.length} cleaned)');
    }
  }
}

/// Represents a connected SSE client
class _SseClient {
  final String deviceId;
  final HttpResponse response;

  _SseClient({required this.deviceId, required this.response});
}
