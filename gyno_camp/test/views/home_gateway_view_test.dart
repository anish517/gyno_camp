import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gyno_camp/core/theme/app_theme.dart';
import 'package:gyno_camp/models/camp_model.dart';
import 'package:gyno_camp/models/user_model.dart';
import 'package:gyno_camp/repositories/camp_repository.dart';
import 'package:gyno_camp/repositories/auth_repository.dart';
import 'package:gyno_camp/viewmodels/auth_viewmodel.dart';
import 'package:gyno_camp/viewmodels/camp_viewmodel.dart';
import 'package:gyno_camp/viewmodels/device_security_viewmodel.dart';
import 'package:gyno_camp/viewmodels/sync_viewmodel.dart';
import 'package:gyno_camp/views/dashboard/home_gateway_view.dart';

class _FakeSyncViewModel extends StateNotifier<SyncState> implements SyncViewModel {
  _FakeSyncViewModel() : super(const SyncState(isOnline: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceSecurityViewModel extends StateNotifier<DeviceSecurityState> implements DeviceSecurityViewModel {
  _FakeDeviceSecurityViewModel() : super(const DeviceSecurityState(hardwareFingerprint: 'test-fp', isInitialized: true, isChecking: false, isAppLocked: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCampRepoForHome implements ICampRepository {
  List<CampModel> testCamps = [
    CampModel(
      id: 'camp-1',
      campCode: 'KTM01',
      name: 'Outreach Gyno Health Camp',
      district: 'Kathmandu',
      municipality: 'Budhanilkantha',
      ward: '03',
      venue: 'Primary Health Care Center',
      startDate: DateTime(2026, 9, 1),
      endDate: DateTime(2026, 9, 5),
      status: CampStatus.open,
      assignedStaffIds: const ['u1', 'u2'],
      createdAt: DateTime.now(),
      totalPatientsRegistered: 42,
    ),
    CampModel(
      id: 'camp-2',
      campCode: 'PKR02',
      name: 'Pokhara Women Care Camp',
      district: 'Kaski',
      municipality: 'Pokhara',
      ward: '08',
      venue: 'District Hospital',
      startDate: DateTime(2026, 9, 20),
      endDate: DateTime(2026, 9, 24),
      status: CampStatus.scheduled,
      assignedStaffIds: const ['u1'],
      createdAt: DateTime.now(),
      totalPatientsRegistered: 0,
    ),
  ];

  @override
  Future<List<CampModel>> getAllCamps({String? tenantId}) async => testCamps;

  @override
  Future<CampModel?> getActiveCamp() async =>
      testCamps.firstWhere((c) => c.status == CampStatus.open, orElse: () => testCamps.first);

  @override
  Future<CampModel?> getCampById(String id) async =>
      testCamps.firstWhere((c) => c.id == id, orElse: () => testCamps.first);

  @override
  Future<CampModel> createCamp(CampModel camp, {required String createdByUserId, required String deviceId}) async {
    testCamps.add(camp);
    return camp;
  }

  @override
  Future<CampModel> updateCamp(CampModel camp, {required String adminUserId, required String deviceId}) async {
    final idx = testCamps.indexWhere((c) => c.id == camp.id);
    if (idx != -1) {
      testCamps[idx] = camp;
    }
    return camp;
  }

  @override
  Future<bool> deleteCamp(String campId, {required String adminUserId, required String deviceId}) async {
    testCamps.removeWhere((c) => c.id == campId);
    return true;
  }

  @override
  Future<bool> archiveCamp(String campId, {required String adminUserId, required String deviceId}) async => true;

  @override
  Future<bool> assignStaff(String campId, List<String> staffIds, {required String adminUserId, required String deviceId}) async => true;

  @override
  Future<bool> openCamp(String campId, {required String adminUserId, required String deviceId}) async {
    for (int i = 0; i < testCamps.length; i++) {
      if (testCamps[i].id == campId) {
        testCamps[i] = testCamps[i].copyWith(status: CampStatus.open);
      } else if (testCamps[i].status == CampStatus.open) {
        testCamps[i] = testCamps[i].copyWith(status: CampStatus.closed);
      }
    }
    return true;
  }

  @override
  Future<bool> closeCamp(String campId, {required String adminUserId, required String deviceId}) async => true;
}

void main() {
  final testAdmin = UserModel(
    id: 'u-admin-1',
    name: 'Dr. Aarav Sharma',
    email: 'admin@gynocamp.org',
    phone: '9841000000',
    role: UserRole.superAdmin,
    tenantId: 'tenant_bir',
    tenantName: 'Kathmandu Outreach Center',
    isActive: true,
  );

  Widget createTestWidget() {
    final fakeRepo = FakeCampRepoForHome();
    return ProviderScope(
      overrides: [
        campRepositoryProvider.overrideWithValue(fakeRepo),
        syncStateProvider.overrideWith((ref) => _FakeSyncViewModel()),
        deviceSecurityProvider.overrideWith((ref) => _FakeDeviceSecurityViewModel()),
        authStateProvider.overrideWith((ref) {
          final vm = AuthViewModel(FakeAuthRepositorySimple(testAdmin));
          return vm;
        }),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const HomeGatewayView(),
      ),
    );
  }

  group('HomeGatewayView Super Admin Dashboard Widget Tests', () {
    testWidgets('renders Executive Command Header with user identity and live pulse', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('SECURE ROOT SESSION ACTIVE'), findsOneWidget);
      expect(find.text('Dr. Aarav Sharma'), findsWidgets);
      expect(find.text('Super Admin Command Console • Field Operations & Clinical Governance'), findsOneWidget);
      expect(find.text('New Camp'), findsOneWidget);
      expect(find.text('Switch Camp'), findsWidgets);
    });

    testWidgets('hides Live Node and Executive Command Console eyebrow strip on Super Admin header', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Operations & Health Camp Governance'), findsOneWidget);
      expect(find.text('New Camp'), findsOneWidget);
      expect(find.text('Switch Camp'), findsWidgets);
      expect(find.text('Blank Forms'), findsOneWidget);

      expect(find.text('Live Node'), findsNothing);
      expect(find.text('EXECUTIVE COMMAND CONSOLE'), findsNothing);
      expect(find.text('•  Field Operations & Clinical Governance'), findsNothing);
      expect(find.text('Hardware Whitelist Enforced'), findsNothing);
      expect(find.text('SHA-256 Verified'), findsNothing);
      expect(find.text('Cryptographic Ledger'), findsNothing);
    });

    testWidgets('renders 3 Telemetry Metric cards and Active Camp Spotlight', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Camp Operations'), findsOneWidget);
      expect(find.text('Hardware Security'), findsOneWidget);
      expect(find.text('Intake Throughput'), findsOneWidget);
      expect(find.text('Cryptographic Ledger'), findsNothing);
      expect(find.text('SHA-256 Verified'), findsNothing);

      // Active Camp Spotlight - Governance & Operations
      expect(find.text('KTM01'), findsWidgets);
      expect(find.text('LIVE OPERATIONAL STATION'), findsOneWidget);
      expect(find.text('Outreach Gyno Health Camp'), findsWidgets);
      expect(find.text('Camp Staff Assignments'), findsNothing);
      expect(find.text('Authorize Camp Hardware'), findsNothing);
      expect(find.text('Clinical Protocols & Master Data'), findsNothing);
      expect(find.text('Data Analyst Workstation'), findsOneWidget);
      expect(find.text('Clinical Override'), findsOneWidget);
    });

    testWidgets('renders 3 Administrative Module Cards and hides Audit Ledger by default', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('3 System Modules Active'), findsOneWidget);
      expect(find.text('Camp Lifecycle & Interactive Calendar'), findsNothing);
      expect(find.text('Field Hardware Whitelist & Terminal Security'), findsNothing);
      expect(find.text('Staff & Personnel Directory (RBAC)'), findsOneWidget);
      expect(find.text('Clinical Master Data & Formulary'), findsOneWidget);
      expect(find.text('Executive Reports & Cohort Analytics'), findsOneWidget);
      expect(find.text('Tamper-Evident System Audit Ledger'), findsNothing);
    });

    testWidgets('hides Disaster Recovery dock and opens Quick Camp Switcher modal', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Disaster Recovery & Data Export Operations'), findsNothing);
      expect(find.text('Export Audit Log'), findsNothing);
      expect(find.text('Database Backup'), findsNothing);

      // Tap Switch Camp button in header
      final switchBtn = find.widgetWithText(OutlinedButton, 'Switch Camp').first;
      await tester.tap(switchBtn);
      await tester.pumpAndSettle();

      expect(find.text('Switch Active Field Camp'), findsOneWidget);
      expect(find.text('PKR02'), findsOneWidget);
      expect(find.text('Set Active'), findsOneWidget);
    });

    testWidgets('shows Tenant and Console Root inside Sign Out / Account dialog instead of dashboard body', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Not shown on main dashboard body anymore
      expect(find.text('Tenant: '), findsNothing);
      expect(find.text('Console Root: '), findsNothing);

      // Tap Sign Out / user pill to open Confirm Sign Out dialog
      await tester.tap(find.text('Sign Out'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm Sign Out'), findsOneWidget);
      expect(find.text('Tenant: '), findsOneWidget);
      expect(find.text('Console Root: '), findsOneWidget);
    });
  });

  group('HomeGatewayView Data Analyst Dashboard Widget Tests', () {
    final testDataAnalyst = UserModel(
      id: 'u-analyst-1',
      name: 'Sita Thapa',
      email: 'analyst@gynocamp.org',
      phone: '9841111111',
      role: UserRole.dataAnalyst,
      tenantId: 'tenant_bir',
      tenantName: 'Kathmandu Outreach Center',
      isActive: true,
    );

    testWidgets('renders Clinical Data Analyst Workstation, KPI cards, and Dossier Export Hub', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeRepo = FakeCampRepoForHome();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campRepositoryProvider.overrideWithValue(fakeRepo),
            syncStateProvider.overrideWith((ref) => _FakeSyncViewModel()),
            deviceSecurityProvider.overrideWith((ref) => _FakeDeviceSecurityViewModel()),
            authStateProvider.overrideWith((ref) {
              return AuthViewModel(FakeAuthRepositorySimple(testDataAnalyst));
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HomeGatewayView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CLINICAL DATA ANALYST WORKSTATION'), findsOneWidget);
      expect(find.text('Sita Thapa'), findsWidgets);
      expect(find.textContaining('Multi-station Epidemiology'), findsOneWidget);
      expect(find.text('Registered Cohort'), findsOneWidget);
      expect(find.text('POP Grade II-IV'), findsOneWidget);
      expect(find.text('Surgical Candidates'), findsOneWidget);
      expect(find.text('Prescriptions'), findsOneWidget);
      expect(find.textContaining('Individual Patient Clinical Dossiers'), findsOneWidget);
      expect(find.text('Aggregate Camp Report (पिडिएफ)'), findsOneWidget);
    });
  });

  group('HomeGatewayView Data Taker Dashboard Widget Tests', () {
    final testDataTaker = UserModel(
      id: 'u-taker-1',
      name: 'Sita Sharma (Field Nurse)',
      email: 'sita@gynocamp.org',
      phone: '9841234567',
      role: UserRole.dataTaker,
      tenantId: 'tenant_bir',
      tenantName: 'Community Health Outreach',
      assignedCampIds: const ['camp-1'],
      isActive: true,
    );

    testWidgets('renders Data Taker clinical stations and isolates from administrative modules', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeRepo = FakeCampRepoForHome();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campRepositoryProvider.overrideWithValue(fakeRepo),
            syncStateProvider.overrideWith((ref) => _FakeSyncViewModel()),
            deviceSecurityProvider.overrideWith((ref) => _FakeDeviceSecurityViewModel()),
            authStateProvider.overrideWith((ref) {
              return AuthViewModel(FakeAuthRepositorySimple(testDataTaker));
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HomeGatewayView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clinical intake stations must be present
      expect(find.text('Sita Sharma (Field Nurse)'), findsWidgets);
      expect(find.text('Clinical Stations (Field Workstation Workflow)'), findsOneWidget);
      expect(find.text('Register Patient (दर्ता)'), findsOneWidget);
      expect(find.text('Scan Yellow Form (स्क्यान)'), findsOneWidget);
      expect(find.text('Patient Roll & Triage (सूची)'), findsOneWidget);

      // Super Admin governance modules must NOT be present
      expect(find.text('Field Hardware Whitelist & Terminal Security'), findsNothing);
      expect(find.text('Staff & Personnel Directory (RBAC)'), findsNothing);
      expect(find.text('Tamper-Evident System Audit Ledger'), findsNothing);
      expect(find.text('My Activity'), findsNothing);
      expect(find.text('Disaster Recovery & Data Export Operations'), findsNothing);
    });

    testWidgets('renders loading guard when auth state is loading, preventing role bleed', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeRepo = FakeCampRepoForHome();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campRepositoryProvider.overrideWithValue(fakeRepo),
            authStateProvider.overrideWith((ref) {
              final vm = AuthViewModel(FakeAuthRepositorySimple(null));
              vm.state = const AuthState(isLoading: true);
              return vm;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HomeGatewayView(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Verifying authorized role terminal...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // Ensure no premature dashboard renders
      expect(find.text('SECURE ROOT SESSION ACTIVE'), findsNothing);
      expect(find.text('Clinical Stations (Field Workstation Workflow)'), findsNothing);
    });

    testWidgets('wraps dashboard scroll view in RefreshIndicator with AlwaysScrollableScrollPhysics', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final dataTaker = const UserModel(
        id: 'u1',
        name: 'Anish Tiwari',
        email: 'anish@gynocamp.org',
        phone: '9841000001',
        role: UserRole.dataTaker,
        assignedCampIds: ['camp-1'],
        isActive: true,
      );
      final fakeRepo = FakeCampRepoForHome();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campRepositoryProvider.overrideWithValue(fakeRepo),
            syncStateProvider.overrideWith((ref) => _FakeSyncViewModel()),
            deviceSecurityProvider.overrideWith((ref) => _FakeDeviceSecurityViewModel()),
            authStateProvider.overrideWith((ref) => AuthViewModel(FakeAuthRepositorySimple(dataTaker))),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HomeGatewayView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(RefreshIndicator), findsOneWidget);
      final scrollViews = tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView));
      expect(
        scrollViews.any((s) => s.physics is AlwaysScrollableScrollPhysics),
        isTrue,
      );
    });

    testWidgets('Data Taker search bar does not auto-navigate mid-keystroke on mobile and searches only on submit/tap', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final dataTaker = const UserModel(
        id: 'u1',
        name: 'Anish Tiwari',
        email: 'anish@gynocamp.org',
        phone: '9841000001',
        role: UserRole.dataTaker,
        assignedCampIds: ['camp-1'],
        isActive: true,
      );
      final fakeRepo = FakeCampRepoForHome();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            campRepositoryProvider.overrideWithValue(fakeRepo),
            syncStateProvider.overrideWith((ref) => _FakeSyncViewModel()),
            deviceSecurityProvider.overrideWith((ref) => _FakeDeviceSecurityViewModel()),
            authStateProvider.overrideWith((ref) => AuthViewModel(FakeAuthRepositorySimple(dataTaker))),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const HomeGatewayView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final searchField = find.byKey(const ValueKey('dashboard_patient_search_field'));
      expect(searchField, findsOneWidget);

      // Typing 6 characters must NOT auto-push PatientListView mid-typing
      await tester.enterText(searchField, 'Kamala');
      await tester.pumpAndSettle();
      expect(find.text('Camp Patient Roll'), findsNothing);
      expect(find.text('Search'), findsOneWidget);
    });
  });
}

class FakeAuthRepositorySimple implements IAuthRepository {
  final UserModel? admin;
  FakeAuthRepositorySimple(this.admin);

  @override
  UserModel? get currentUser => admin;

  @override
  void setCurrentUser(UserModel? user) {}

  @override
  Future<UserModel?> login({required String email, String? password, required String deviceId}) async => admin;

  @override
  Future<UserModel?> loginAsRole({required UserRole role, required String deviceId}) async => admin;

  @override
  Future<void> logout({required String deviceId}) async {}

  @override
  Future<UserModel?> getUserByEmail(String email) async => admin;

  @override
  Future<UserModel?> getUserById(String id) async => admin;

  @override
  Future<List<UserModel>> getAllUsers({bool includeInactive = false}) async => admin != null ? [admin!] : [];

  @override
  Future<UserModel> createUser({
    required UserModel user,
    required String adminUserId,
    required String deviceId,
  }) async => user;

  @override
  Future<UserModel> updateUser({
    required UserModel user,
    required String adminUserId,
    required String deviceId,
  }) async => user;

  @override
  Future<void> deleteUser({
    required String userId,
    required String adminUserId,
    required String deviceId,
  }) async {}

  @override
  Future<List<String>> getValidCampsForUser(List<String> assignedCampIds) async => assignedCampIds;

  @override
  Future<Map<String, dynamic>> sendForgotPasswordOtp(String email) async => {'success': true};

  @override
  Future<Map<String, dynamic>> verifyResetCode(String email, String code) async => {'success': true};

  @override
  Future<Map<String, dynamic>> resetPasswordWithCode({
    required String email,
    required String code,
    required String newPassword,
    String? newPin,
    required String deviceId,
  }) async => {'success': true};
}
