import 'audit_log_model.dart';
import 'camp_model.dart';
import 'clinical_visit_model.dart';
import 'lookup_item_model.dart';
import 'patient_model.dart';
import 'user_model.dart';

bool _hasExplicitTimezoneOffset(Object? raw) {
  if (raw == null) return false;
  final s = raw.toString().trim();
  if (s.isEmpty) return false;
  return RegExp(r'(?:Z|[+-]\d{2}:?\d{2})$').hasMatch(s);
}

class SyncPushPayload {
  final String deviceId;
  final DateTime generatedAt;
  final String tenantId;
  final List<CampModel> camps;
  final List<PatientModel> patients;
  final List<ClinicalVisitModel> clinicalVisits;
  final List<AuditLogModel> auditLogs;
  final List<LookupItemModel> lookupItems;
  final List<String> deletedPatientIds;
  final List<String> deletedVisitIds;

  const SyncPushPayload({
    required this.deviceId,
    required this.generatedAt,
    this.tenantId = 'tenant_default',
    this.camps = const [],
    this.patients = const [],
    this.clinicalVisits = const [],
    this.auditLogs = const [],
    this.lookupItems = const [],
    this.deletedPatientIds = const [],
    this.deletedVisitIds = const [],
  });

  bool get isEmpty =>
      camps.isEmpty &&
      patients.isEmpty &&
      clinicalVisits.isEmpty &&
      auditLogs.isEmpty &&
      lookupItems.isEmpty &&
      deletedPatientIds.isEmpty &&
      deletedVisitIds.isEmpty;
  int get totalRecords =>
      camps.length +
      patients.length +
      clinicalVisits.length +
      auditLogs.length +
      lookupItems.length +
      deletedPatientIds.length +
      deletedVisitIds.length;

  Map<String, dynamic> toMap() {
    return {
      'device_id': deviceId,
      'generated_at': generatedAt.toUtc().toIso8601String(),
      'tenant_id': tenantId,
      'camps': camps.map((c) => c.toMap()).toList(),
      'patients': patients.map((p) => p.toMap()).toList(),
      'clinical_visits': clinicalVisits.map((v) => v.toMap()).toList(),
      'audit_logs': auditLogs.map((a) => a.toMap()).toList(),
      'lookup_items': lookupItems.map((l) => l.toMap()).toList(),
      'deleted_patient_ids': deletedPatientIds,
      'deleted_visit_ids': deletedVisitIds,
    };
  }

  factory SyncPushPayload.fromMap(Map<String, dynamic> map) {
    return SyncPushPayload(
      deviceId: map['device_id'] as String? ?? '',
      generatedAt: DateTime.tryParse(map['generated_at'] as String? ?? '') ?? DateTime.now(),
      tenantId: map['tenant_id'] as String? ?? 'tenant_default',
      camps: (map['camps'] as List<dynamic>?)
              ?.map((c) => CampModel.fromMap(c as Map<String, dynamic>))
              .toList() ??
          [],
      patients: (map['patients'] as List<dynamic>?)
              ?.map((p) => PatientModel.fromMap(p as Map<String, dynamic>))
              .toList() ??
          [],
      clinicalVisits: (map['clinical_visits'] as List<dynamic>?)
              ?.map((v) => ClinicalVisitModel.fromMap(v as Map<String, dynamic>))
              .toList() ??
          [],
      auditLogs: (map['audit_logs'] as List<dynamic>?)
              ?.map((a) => AuditLogModel.fromMap(a as Map<String, dynamic>))
              .toList() ??
          [],
      lookupItems: (map['lookup_items'] as List<dynamic>?)
              ?.map((l) => LookupItemModel.fromMap(l as Map<String, dynamic>))
              .toList() ??
          [],
      deletedPatientIds: (map['deleted_patient_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      deletedVisitIds: (map['deleted_visit_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }
}

class SyncPushResponse {
  final bool success;
  final DateTime serverTimestamp;
  final bool hasAuthoritativeServerTimestamp;
  final List<String> syncedPatientIds;
  final List<String> syncedVisitIds;
  final List<String> syncedAuditLogIds;
  final List<String> syncedLookupIds;
  final List<String> conflictEntityIds;
  final Map<String, String> reassignedPatientIds;
  final List<String>? deletedPatientIds;
  final List<String>? deletedVisitIds;
  final String? message;

  const SyncPushResponse({
    required this.success,
    required this.serverTimestamp,
    this.hasAuthoritativeServerTimestamp = false,
    this.syncedPatientIds = const [],
    this.syncedVisitIds = const [],
    this.syncedAuditLogIds = const [],
    this.syncedLookupIds = const [],
    this.conflictEntityIds = const [],
    this.reassignedPatientIds = const {},
    this.deletedPatientIds,
    this.deletedVisitIds,
    this.message,
  });

  Map<String, dynamic> toMap() {
    return {
      'success': success,
      'server_timestamp': serverTimestamp.toUtc().toIso8601String(),
      'synced_patient_ids': syncedPatientIds,
      'synced_visit_ids': syncedVisitIds,
      'synced_audit_log_ids': syncedAuditLogIds,
      'synced_lookup_ids': syncedLookupIds,
      'conflict_entity_ids': conflictEntityIds,
      if (reassignedPatientIds.isNotEmpty) 'reassigned_patient_ids': reassignedPatientIds,
      if (deletedPatientIds != null) 'deleted_patient_ids': deletedPatientIds,
      if (deletedVisitIds != null) 'deleted_visit_ids': deletedVisitIds,
      'message': message,
    };
  }

  factory SyncPushResponse.fromMap(Map<String, dynamic> map) {
    final rawReassigned = map['reassigned_patient_ids'];
    final parsedReassigned = <String, String>{};
    if (rawReassigned is Map) {
      rawReassigned.forEach((k, v) {
        if (k != null && v != null) {
          parsedReassigned[k.toString()] = v.toString();
        }
      });
    }
    final rawServerTs = map['server_timestamp'] as String?;
    return SyncPushResponse(
      success: map['success'] as bool? ?? false,
      serverTimestamp: DateTime.tryParse(rawServerTs ?? '') ?? DateTime.now().toUtc(),
      hasAuthoritativeServerTimestamp: _hasExplicitTimezoneOffset(rawServerTs),
      syncedPatientIds: List<String>.from(map['synced_patient_ids'] as List? ?? []),
      syncedVisitIds: List<String>.from(map['synced_visit_ids'] as List? ?? []),
      syncedAuditLogIds: List<String>.from(map['synced_audit_log_ids'] as List? ?? []),
      syncedLookupIds: List<String>.from(map['synced_lookup_ids'] as List? ?? []),
      conflictEntityIds: List<String>.from(map['conflict_entity_ids'] as List? ?? []),
      reassignedPatientIds: parsedReassigned,
      deletedPatientIds: map['deleted_patient_ids'] != null
          ? List<String>.from(map['deleted_patient_ids'] as List)
          : null,
      deletedVisitIds: map['deleted_visit_ids'] != null
          ? List<String>.from(map['deleted_visit_ids'] as List)
          : null,
      message: map['message'] as String?,
    );
  }
}

class SyncPullResponse {
  final bool success;
  final DateTime serverTimestamp;
  final bool hasAuthoritativeServerTimestamp;
  final List<CampModel> camps;
  final List<LookupItemModel> lookupItems;
  final List<UserModel> users;
  final List<PatientModel> patients;
  final List<ClinicalVisitModel> clinicalVisits;
  final List<String> deletedCampIds;
  final List<String> deletedLookupIds;
  final List<String> deletedUserIds;
  final List<String> deletedPatientIds;
  final List<String> deletedVisitIds;
  final String? message;

  const SyncPullResponse({
    required this.success,
    required this.serverTimestamp,
    this.hasAuthoritativeServerTimestamp = false,
    this.camps = const [],
    this.lookupItems = const [],
    this.users = const [],
    this.patients = const [],
    this.clinicalVisits = const [],
    this.deletedCampIds = const [],
    this.deletedLookupIds = const [],
    this.deletedUserIds = const [],
    this.deletedPatientIds = const [],
    this.deletedVisitIds = const [],
    this.message,
  });

  bool get hasDataUpdates =>
      camps.isNotEmpty ||
      lookupItems.isNotEmpty ||
      users.isNotEmpty ||
      patients.isNotEmpty ||
      clinicalVisits.isNotEmpty ||
      deletedCampIds.isNotEmpty ||
      deletedLookupIds.isNotEmpty ||
      deletedUserIds.isNotEmpty ||
      deletedPatientIds.isNotEmpty ||
      deletedVisitIds.isNotEmpty;

  Map<String, dynamic> toMap() {
    return {
      'success': success,
      'server_timestamp': serverTimestamp.toUtc().toIso8601String(),
      'camps': camps.map((c) => c.toMap()).toList(),
      'lookup_items': lookupItems.map((l) => l.toMap()).toList(),
      'users': users.map((u) => u.toMap()).toList(),
      'patients': patients.map((p) => p.toMap()).toList(),
      'clinical_visits': clinicalVisits.map((v) => v.toMap()).toList(),
      'deleted_camp_ids': deletedCampIds,
      'deleted_lookup_ids': deletedLookupIds,
      'deleted_user_ids': deletedUserIds,
      'deleted_patient_ids': deletedPatientIds,
      'deleted_visit_ids': deletedVisitIds,
      'message': message,
    };
  }

  factory SyncPullResponse.fromMap(Map<String, dynamic> map) {
    final rawServerTs = map['server_timestamp'] as String?;
    return SyncPullResponse(
      success: map['success'] as bool? ?? false,
      serverTimestamp: DateTime.tryParse(rawServerTs ?? '') ?? DateTime.now().toUtc(),
      hasAuthoritativeServerTimestamp: _hasExplicitTimezoneOffset(rawServerTs),
      camps: (map['camps'] as List<dynamic>?)
              ?.map((c) => CampModel.fromMap(c as Map<String, dynamic>))
              .toList() ??
          [],
      lookupItems: (map['lookup_items'] as List<dynamic>?)
              ?.map((l) => LookupItemModel.fromMap(l as Map<String, dynamic>))
              .toList() ??
          [],
      users: (map['users'] as List<dynamic>?)
              ?.map((u) => UserModel.fromMap(u as Map<String, dynamic>))
              .toList() ??
          [],
      patients: (map['patients'] as List<dynamic>?)
              ?.map((p) => PatientModel.fromMap(p as Map<String, dynamic>))
              .toList() ??
          [],
      clinicalVisits: (map['clinical_visits'] as List<dynamic>?)
              ?.map((v) => ClinicalVisitModel.fromMap(v as Map<String, dynamic>))
              .toList() ??
          [],
      deletedCampIds: (map['deleted_camp_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      deletedLookupIds: (map['deleted_lookup_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      deletedUserIds: (map['deleted_user_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      deletedPatientIds: (map['deleted_patient_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      deletedVisitIds: (map['deleted_visit_ids'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      message: map['message'] as String?,
    );
  }
}

class SyncHistoryItem {
  final String id;
  final DateTime timestamp;
  final int patientsPushed;
  final int visitsPushed;
  final int auditLogsPushed;
  final int campsPulled;
  final int patientsPulled;
  final int visitsPulled;
  final bool hasDataChanges;
  final bool isSuccess;
  final String? errorMessage;

  const SyncHistoryItem({
    required this.id,
    required this.timestamp,
    this.patientsPushed = 0,
    this.visitsPushed = 0,
    this.auditLogsPushed = 0,
    this.campsPulled = 0,
    this.patientsPulled = 0,
    this.visitsPulled = 0,
    this.hasDataChanges = false,
    required this.isSuccess,
    this.errorMessage,
  });

  int get totalPushed => patientsPushed + visitsPushed + auditLogsPushed;
  bool get hadAnyChanges =>
      hasDataChanges ||
      totalPushed > 0 ||
      campsPulled > 0 ||
      patientsPulled > 0 ||
      visitsPulled > 0;
}
