class DatabaseTables {
  // Table names
  static const String tableUsers = 'users';
  static const String tableDevices = 'devices';
  static const String tableCamps = 'camps';
  static const String tablePatients = 'patients';
  static const String tableClinicalVisits = 'clinical_visits';
  static const String tableAuditLogs = 'audit_logs';
  static const String tableLookupItems = 'lookup_items';
  static const String tableMetadata = 'app_metadata';
  static const String tableOfflineScanQueue = 'offline_scan_queue';
  static const String tableDeletedEntitiesQueue = 'deleted_entities_queue';

  // Metadata keys
  static const String metaKeyDefaultCampRoster = 'default_camp_roster_v1';
  static const String metaKeyNextCampCodeSeq = 'next_camp_code_seq_v1';

  // Users Table
  static const String createTableUsers = '''
    CREATE TABLE IF NOT EXISTS $tableUsers (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      email TEXT NOT NULL UNIQUE,
      phone TEXT,
      role TEXT NOT NULL,
      is_active INTEGER NOT NULL DEFAULT 1,
      last_login_at TEXT,
      assigned_camp_ids TEXT,
      tenant_id TEXT DEFAULT 'tenant_default',
      tenant_name TEXT DEFAULT 'Outreach Health Center',
      password_hash TEXT,
      pin_hash TEXT,
      updated_at TEXT
    );
  ''';

  // Devices Table
  static const String createTableDevices = '''
    CREATE TABLE IF NOT EXISTS $tableDevices (
      device_id TEXT PRIMARY KEY,
      device_name TEXT NOT NULL,
      model TEXT,
      hardware_fingerprint TEXT NOT NULL UNIQUE,
      status TEXT NOT NULL,
      registered_by_user_id TEXT,
      registered_by_name TEXT,
      otp_hash TEXT,
      otp_expires_at TEXT,
      registered_at TEXT NOT NULL,
      approved_at TEXT,
      approved_by_user_id TEXT,
      pin_hash TEXT,
      tenant_id TEXT DEFAULT 'tenant_default'
    );
  ''';

  // Camps Table
  static const String createTableCamps = '''
    CREATE TABLE IF NOT EXISTS $tableCamps (
      id TEXT PRIMARY KEY,
      camp_code TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      province TEXT DEFAULT 'Bagmati',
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
      doctor_name TEXT DEFAULT '',
      doctor_names TEXT DEFAULT '',
      show_doctor_on_forms INTEGER DEFAULT 0,
      nurse_names TEXT DEFAULT '',
      show_nurse_on_forms INTEGER DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT
    );
  ''';

  // Patients Table (with duplicate detector indexing)
  static const String createTablePatients = '''
    CREATE TABLE IF NOT EXISTS $tablePatients (
      id TEXT PRIMARY KEY,
      patient_id TEXT NOT NULL UNIQUE,
      camp_id TEXT NOT NULL,
      camp_code TEXT NOT NULL,
      intake_date TEXT NOT NULL,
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
      treatment_level TEXT DEFAULT '',
      created_at TEXT NOT NULL,
      updated_at TEXT,
      created_by_user_id TEXT NOT NULL,
      created_by_device_id TEXT NOT NULL,
      tenant_id TEXT DEFAULT 'tenant_default',
      is_synced INTEGER NOT NULL DEFAULT 0,
      synced_at TEXT
    );
  ''';

  // Clinical Visits Table (All sections of the Yellow Form)
  static const String createTableClinicalVisits = '''
    CREATE TABLE IF NOT EXISTS $tableClinicalVisits (
      id TEXT PRIMARY KEY,
      patient_id TEXT NOT NULL,
      camp_id TEXT NOT NULL,
      visit_date TEXT NOT NULL,
      anamnesis_date TEXT,
      exam_date TEXT,
      lab_test_date TEXT,
      conclusion_date TEXT,
      treatment_date TEXT,
      outtake_date TEXT,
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
      treatment_level TEXT DEFAULT '',
      follow_up_needed INTEGER,
      follow_up_destination TEXT,
      outtake_notes TEXT,
      is_follow_up INTEGER DEFAULT 0,
      follow_up_notes TEXT,
      surgery_done INTEGER DEFAULT 0,
      surgery_type TEXT,
      attending_doctor_names TEXT DEFAULT '',
      primary_doctor_name TEXT DEFAULT '',
      attending_nurse_names TEXT DEFAULT '',
      primary_nurse_name TEXT DEFAULT '',
      created_at TEXT NOT NULL,
      updated_at TEXT,
      created_by_user_id TEXT NOT NULL,
      tenant_id TEXT DEFAULT 'tenant_default',
      is_synced INTEGER NOT NULL DEFAULT 0,
      FOREIGN KEY(patient_id) REFERENCES $tablePatients(patient_id)
    );
  ''';

  // Audit Logs Table
  static const String createTableAuditLogs = '''
    CREATE TABLE IF NOT EXISTS $tableAuditLogs (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      user_name TEXT NOT NULL,
      user_role TEXT NOT NULL,
      action TEXT NOT NULL,
      entity_type TEXT NOT NULL,
      entity_id TEXT,
      details_json TEXT NOT NULL,
      device_id TEXT NOT NULL,
      timestamp TEXT NOT NULL,
      log_hash TEXT NOT NULL,
      previous_hash TEXT,
      tenant_id TEXT DEFAULT 'tenant_default'
    );
  ''';

  // Lookup Items Table
  static const String createTableLookupItems = '''
    CREATE TABLE IF NOT EXISTS $tableLookupItems (
      id TEXT PRIMARY KEY,
      category TEXT NOT NULL,
      sub_category TEXT,
      code TEXT NOT NULL,
      label_en TEXT NOT NULL,
      label_ne TEXT,
      is_active INTEGER NOT NULL DEFAULT 1,
      sort_order INTEGER NOT NULL DEFAULT 0,
      tenant_id TEXT NOT NULL DEFAULT 'tenant_default',
      is_deleted INTEGER NOT NULL DEFAULT 0,
      camp_id TEXT,
      excluded_camp_ids TEXT,
      is_synced INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT
    );
  ''';


  // App Metadata Table for Persistent Seeding Flags and App Config
  static const String createTableMetadata = '''
    CREATE TABLE IF NOT EXISTS $tableMetadata (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
  ''';

  // Offline Scan Queue Table for storing scanned Yellow Form images while offline and for post-sync review/correction
  static const String createTableOfflineScanQueue = '''
    CREATE TABLE IF NOT EXISTS $tableOfflineScanQueue (
      id TEXT PRIMARY KEY,
      camp_id TEXT NOT NULL,
      camp_code TEXT NOT NULL,
      page1_image_base64 TEXT,
      page1_image_path TEXT,
      page2_image_base64 TEXT,
      page2_image_path TEXT,
      patient_token_hint TEXT,
      intake_date_hint TEXT,
      examining_nurse_hint TEXT,
      examining_doctor_hint TEXT,
      status TEXT NOT NULL DEFAULT 'pending',
      review_status TEXT DEFAULT 'pending',
      error_message TEXT,
      committed_patient_uuid TEXT,
      committed_patient_id TEXT,
      committed_patient_name TEXT,
      committed_visit_id TEXT,
      extracted_json TEXT,
      created_by_user_id TEXT NOT NULL,
      created_by_user_name TEXT DEFAULT 'Field Staff',
      created_by_user_role TEXT DEFAULT 'DATA_TAKER',
      device_id TEXT NOT NULL,
      tenant_id TEXT DEFAULT 'tenant_default',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
  ''';

  // Offline Deleted Entities Queue Table for syncing deletions when online
  static const String createTableDeletedEntitiesQueue = '''
    CREATE TABLE IF NOT EXISTS $tableDeletedEntitiesQueue (
      id TEXT PRIMARY KEY,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      deleted_at TEXT NOT NULL
    );
  ''';

  // Indexes for high performance and duplicate detection
  static const List<String> createIndexes = [
    'CREATE INDEX IF NOT EXISTS idx_patients_mobile ON $tablePatients (mobile);',
    'CREATE INDEX IF NOT EXISTS idx_patients_name_ward ON $tablePatients (first_name, surname, ward);',
    'CREATE INDEX IF NOT EXISTS idx_patients_camp_id ON $tablePatients (camp_id);',
    'CREATE INDEX IF NOT EXISTS idx_clinical_visits_patient_id ON $tableClinicalVisits (patient_id);',
    'CREATE INDEX IF NOT EXISTS idx_audit_logs_user_id ON $tableAuditLogs (user_id);',
    'CREATE INDEX IF NOT EXISTS idx_audit_logs_action ON $tableAuditLogs (action);',
    'CREATE INDEX IF NOT EXISTS idx_lookup_category ON $tableLookupItems (category);',
    'CREATE INDEX IF NOT EXISTS idx_lookup_tenant ON $tableLookupItems (tenant_id, category);',
  ];
}
