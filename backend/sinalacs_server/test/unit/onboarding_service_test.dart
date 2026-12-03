import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sinalacs_server/src/application/auth/development_auth_service.dart';
import 'package:sinalacs_server/src/application/auth/device_credential_service.dart';
import 'package:sinalacs_server/src/application/onboarding/onboarding_service.dart';
import 'package:sinalacs_server/src/generated/protocol.dart';
import 'package:test/test.dart';

// `AuthenticatedUser`/`UserRole` vêm de `development_auth_service.dart` e
// `generated/protocol.dart` — o import acima de `development_auth_service`
// segue necessário só por `AuthenticatedUser`, não por `DevelopmentAuthService`
// (removido de `OnboardingService` no fix round 1: era uma dependência morta,
// nunca lida dentro da classe).

/// O hash que o serviço grava para um token em claro — o MESMO cálculo de
/// `OnboardingService._hash` (SHA-256 em hex, sem domínio nem pepper).
String _hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

class FakeOnboardingStore implements OnboardingStore {
  FakeOnboardingStore();

  final Map<String, StoredEnrollmentToken> tokens = {};
  final List<ConsentLogEntry> consentLogs = [];
  final Set<String> removedPatients = {};
  String? patientMicroAreaOf(String patientId) => _patientAreas[patientId];
  final Map<String, String> _patientAreas = {};

  void seedPatient(String patientId, String microAreaId) => _patientAreas[patientId] = microAreaId;

  @override
  Future<void> replacePendingToken(StoredEnrollmentToken token) async {
    tokens.removeWhere(
        (_, t) => t.patientId == token.patientId && t.consumedAt == null);
    tokens[token.tokenHash] = token;
  }

  @override
  Future<StoredEnrollmentToken?> consumeIfValid(String tokenHash, DateTime now) async {
    final stored = tokens[tokenHash];
    if (stored == null) return null;
    if (stored.consumedAt != null) return null;
    if (!stored.expiresAt.isAfter(now)) return null;
    final consumed = stored.copyWith(consumedAt: now);
    tokens[tokenHash] = consumed;
    return consumed;
  }

  @override
  Future<String?> microAreaOfPatient(String patientId) async => _patientAreas[patientId];

  @override
  Future<bool> isRemovedPatient(String patientId) async =>
      removedPatients.contains(patientId);

  @override
  Future<void> recordConsent(ConsentLogEntry entry) async => consentLogs.add(entry);
}

class FakeDeviceCredentialStore implements DeviceCredentialStore {
  final Map<String, StoredPatientDeviceCredential> byDeviceId = {};
  final List<StoredPatientDeviceCredential> created = [];

  @override
  Future<StoredPatientDeviceCredential?> findByDeviceId(String deviceId) async =>
      byDeviceId[deviceId];

  @override
  Future<void> create(StoredPatientDeviceCredential credential) async {
    created.add(credential);
    byDeviceId[credential.deviceId] = credential;
  }

  @override
  Future<void> touchLastUsed(String deviceId, DateTime at) async {
    final existing = byDeviceId[deviceId];
    if (existing != null) {
      byDeviceId[deviceId] = existing.copyWith(lastUsedAt: at);
    }
  }

  @override
  Future<void> revokeAllForPatient(String patientId, DateTime at) async {
    for (final entry in byDeviceId.entries.toList()) {
      final credential = entry.value;
      if (credential.patientId == patientId && credential.revokedAt == null) {
        byDeviceId[entry.key] = credential.copyWith(revokedAt: at);
      }
    }
  }
}

void main() {
  const acs = AuthenticatedUser(
    id: 'acs-1',
    role: UserRole.acs,
    microAreaId: 'area-1',
    deviceId: 'acs-device',
  );
  const acsOutraArea = AuthenticatedUser(
    id: 'acs-2',
    role: UserRole.acs,
    microAreaId: 'area-2',
    deviceId: 'acs-device-2',
  );
  const deviceId = '00000000-0000-4000-8000-000000000123';
  const deviceSecret = 'segredo-do-aparelho-sintetico';

  late FakeOnboardingStore store;
  late FakeDeviceCredentialStore credentials;
  late OnboardingService service;

  setUp(() {
    store = FakeOnboardingStore()..seedPatient('patient-1', 'area-1');
    credentials = FakeDeviceCredentialStore();
    service = OnboardingService(
      store: store,
      deviceCredentials: credentials,
      clock: () => DateTime.utc(2026, 9, 17, 10),
    );
  });

  Future<AuthenticatedUser> complete(
    OnboardingService target,
    String token, {
    Map<ConsentPurpose, bool>? consents,
    String deviceId = deviceId,
    String deviceSecret = deviceSecret,
  }) =>
      target.completeEnrollment(
        token: token,
        consents: consents ??
            const {
              ConsentPurpose.healthDataProcessing: true,
              ConsentPurpose.termsOfUse: true,
            },
        deviceId: deviceId,
        deviceSecret: deviceSecret,
      );

  group('generateToken', () {
    test('ACS gera convite para paciente da própria microárea', () async {
      final result = await service.generateToken(acs, patientId: 'patient-1');
      expect(result.token, isNotEmpty);
      expect(result.expiresAt, DateTime.utc(2026, 9, 17, 10, 15));
    });

    test('recusa gerar convite para paciente de outra microárea', () async {
      expect(
        () => service.generateToken(acsOutraArea, patientId: 'patient-1'),
        throwsA(isA<StateError>()),
      );
    });

    test('recusa quando quem chama não é ACS', () async {
      const paciente = AuthenticatedUser(
        id: 'patient-x', role: UserRole.patient, microAreaId: 'area-1', deviceId: 'd',
      );
      expect(
        () => service.generateToken(paciente, patientId: 'patient-1'),
        throwsA(isA<StateError>()),
      );
    });

    test('reemissão revoga as credenciais vivas do paciente e preserva as de outro', () async {
      store.seedPatient('patient-2', 'area-1');
      credentials.byDeviceId['device-a'] = StoredPatientDeviceCredential(
        id: 'cred-a',
        patientId: 'patient-1',
        deviceId: 'device-a',
        credentialHash: 'hash-a',
        createdAt: DateTime.utc(2026, 9, 10),
        microAreaId: 'area-1',
      );
      credentials.byDeviceId['device-b'] = StoredPatientDeviceCredential(
        id: 'cred-b',
        patientId: 'patient-1',
        deviceId: 'device-b',
        credentialHash: 'hash-b',
        createdAt: DateTime.utc(2026, 9, 11),
        microAreaId: 'area-1',
      );
      credentials.byDeviceId['device-c'] = StoredPatientDeviceCredential(
        id: 'cred-c',
        patientId: 'patient-2',
        deviceId: 'device-c',
        credentialHash: 'hash-c',
        createdAt: DateTime.utc(2026, 9, 11),
        microAreaId: 'area-1',
      );

      await service.generateToken(acs, patientId: 'patient-1');

      // As duas do titular ficam revogadas com o instante do relógio injetado
      // (C-12: a reemissão invalida o aparelho anterior no servidor); a de
      // outro paciente não é tocada.
      final at = DateTime.utc(2026, 9, 17, 10);
      expect(credentials.byDeviceId['device-a']!.revokedAt, at);
      expect(credentials.byDeviceId['device-b']!.revokedAt, at);
      expect(credentials.byDeviceId['device-c']!.revokedAt, isNull);
    });

    test('reemissão apaga o convite pendente anterior do mesmo paciente', () async {
      final primeiro = await service.generateToken(acs, patientId: 'patient-1');
      await service.generateToken(acs, patientId: 'patient-1');

      // Só o convite novo segue pendente: o antigo morreu na reemissão, para
      // um QR velho não recriar o acesso recém-encerrado.
      final pendentes = store.tokens.values
          .where((t) => t.patientId == 'patient-1' && t.consumedAt == null)
          .toList();
      expect(pendentes, hasLength(1));

      await expectLater(
        () => complete(service, primeiro.token),
        throwsA(isA<EnrollmentException>()),
      );
      expect(credentials.created, isEmpty);
    });

    test('convite pendente de outro paciente sobrevive à reemissão', () async {
      store.seedPatient('patient-2', 'area-1');
      final doOutro = await service.generateToken(acs, patientId: 'patient-2');
      await service.generateToken(acs, patientId: 'patient-1');

      expect(store.tokens.containsKey(_hashToken(doOutro.token)), isTrue);
      expect(store.tokens[_hashToken(doOutro.token)]!.consumedAt, isNull);
    });

    test('recusa convite para conta anonimizada sem gravar token nem revogar', () async {
      store.seedPatient('patient-1', 'area-1');
      store.removedPatients.add('patient-1');
      credentials.byDeviceId['device-a'] = StoredPatientDeviceCredential(
        id: 'cred-a',
        patientId: 'patient-1',
        deviceId: 'device-a',
        credentialHash: 'hash-a',
        createdAt: DateTime.utc(2026, 9, 10),
        microAreaId: 'area-1',
      );

      await expectLater(
        () => service.generateToken(acs, patientId: 'patient-1'),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          'Paciente removido não pode receber convite.',
        )),
      );

      expect(
        store.tokens.values.where((t) => t.patientId == 'patient-1'),
        isEmpty,
      );
      expect(credentials.byDeviceId['device-a']!.revokedAt, isNull);
    });
  });

  group('completeEnrollment', () {
    test('consome o token, grava 4 consent_logs, cria a credencial e devolve o usuário', () async {
      final generated = await service.generateToken(acs, patientId: 'patient-1');

      final user = await complete(service, generated.token, consents: const {
        ConsentPurpose.healthDataProcessing: true,
        ConsentPurpose.localReminders: false,
        ConsentPurpose.segmentedPush: true,
        ConsentPurpose.termsOfUse: true,
      });

      expect(user.id, 'patient-1');
      expect(user.role, UserRole.patient);
      expect(user.microAreaId, 'area-1');
      expect(user.deviceId, deviceId);
      expect(store.consentLogs, hasLength(4));
      // Asserção por finalidade, não por Set: um Set de 4 ações colapsa
      // 'granted'/'granted'/'denied' em {'granted', 'denied'} e não prova
      // qual finalidade recebeu qual ação — checar por chave é o que de fato
      // verifica que cada consentimento foi gravado com a ação correta.
      final byPurpose = {for (final e in store.consentLogs) e.purpose: e.action};
      expect(byPurpose[ConsentPurpose.healthDataProcessing], 'granted');
      expect(byPurpose[ConsentPurpose.localReminders], 'denied');
      expect(byPurpose[ConsentPurpose.segmentedPush], 'granted');
      expect(byPurpose[ConsentPurpose.termsOfUse], 'granted');

      // A credencial nasce com o dono, o deviceId e o HASH do segredo — nunca
      // o segredo em claro (C-05).
      final credential = credentials.created.single;
      expect(credential.patientId, 'patient-1');
      expect(credential.deviceId, deviceId);
      expect(credential.credentialHash,
          DeviceCredentialService.hashSecret(deviceSecret));
      expect(credential.credentialHash, isNot(contains(deviceSecret)));
      expect(credential.revokedAt, isNull);
    });

    test('um segundo uso do mesmo token falha, não reconsome em silêncio', () async {
      final generated = await service.generateToken(acs, patientId: 'patient-1');
      await complete(service, generated.token);

      expect(
        () => complete(service, generated.token),
        throwsA(isA<EnrollmentException>()),
      );
      // Só a primeira conclusão cria credencial: o segundo uso morreu antes.
      expect(credentials.created, hasLength(1));
    });

    test('recusa concluir sem consentimento obrigatório de processamento de saúde', () async {
      final generated = await service.generateToken(acs, patientId: 'patient-1');

      expect(
        () => complete(service, generated.token,
            consents: const {ConsentPurpose.healthDataProcessing: false}),
        throwsA(isA<EnrollmentException>()),
      );
      // Nenhum consent_log deve ter sido gravado para uma ativação recusada.
      expect(store.consentLogs, isEmpty);
      expect(credentials.created, isEmpty);
    });

    test('token expirado falha', () async {
      final expiredClockService = OnboardingService(
        store: store,
        deviceCredentials: credentials,
        clock: () => DateTime.utc(2026, 9, 17, 10),
      );
      final generated = await expiredClockService.generateToken(acs, patientId: 'patient-1');

      final laterService = OnboardingService(
        store: store,
        deviceCredentials: credentials,
        clock: () => DateTime.utc(2026, 9, 17, 10, 20), // 20 min depois, expira em 15
      );

      expect(
        () => complete(laterService, generated.token),
        throwsA(isA<EnrollmentException>()),
      );
    });

    test('recusa concluir sem aceitar o Termo de Uso, e o convite continua válido', () async {
      final generated = await service.generateToken(acs, patientId: 'patient-1');

      await expectLater(
        () => complete(service, generated.token, consents: const {
          ConsentPurpose.healthDataProcessing: true,
          ConsentPurpose.termsOfUse: false,
        }),
        throwsA(isA<EnrollmentException>().having(
          (e) => e.message,
          'message',
          'É preciso aceitar o Termo de Uso e a Política de Privacidade.',
        )),
      );
      expect(store.consentLogs, isEmpty);
      expect(credentials.created, isEmpty);

      // Mesma regra do consentimento obrigatório de saúde: a recusa não
      // consome o convite, a pessoa pode aceitar e tentar de novo.
      final user = await complete(service, generated.token);
      expect(user.id, 'patient-1');
    });

    test('o aceite do termo leva a versão vigente dos documentos', () async {
      final generated = await service.generateToken(acs, patientId: 'patient-1');
      await complete(service, generated.token);
      final terms = store.consentLogs.singleWhere((e) => e.purpose == ConsentPurpose.termsOfUse);
      expect(terms.action, 'granted');
      expect(terms.version, consentPolicyVersion);
    });

    test('recuperação: novo convite reusa o identificador e cria credencial nova', () async {
      // Primeiro aparelho conclui um convite.
      final primeiro = await service.generateToken(acs, patientId: 'patient-1');
      final userA = await complete(service, primeiro.token);
      expect(userA.id, 'patient-1');
      expect(credentials.created, hasLength(1));
      final antes = credentials.byDeviceId[deviceId]!;
      expect(antes.revokedAt, isNull);

      // Reemissão (aparelho perdido): a credencial anterior é revogada.
      final segundo = await service.generateToken(acs, patientId: 'patient-1');
      expect(credentials.byDeviceId[deviceId]!.revokedAt,
          DateTime.utc(2026, 9, 17, 10));

      // O novo convite conclui no MESMO identificador, com uma credencial
      // nova; a antiga continua revogada (C-12).
      const deviceIdB = '00000000-0000-4000-8000-000000000456';
      final userB = await complete(
        service,
        segundo.token,
        deviceId: deviceIdB,
      );
      expect(userB.id, 'patient-1');
      expect(userB.deviceId, deviceIdB);
      expect(credentials.created, hasLength(2));
      expect(credentials.byDeviceId[deviceId]!.revokedAt, isNotNull);
      expect(credentials.byDeviceId[deviceIdB]!.revokedAt, isNull);
      expect(credentials.byDeviceId[deviceIdB]!.patientId, 'patient-1');
      // O histórico de consentimentos segue do mesmo titular, append-only.
      expect(store.consentLogs, hasLength(8));
      expect(store.consentLogs.every((e) => e.userId == 'patient-1'), isTrue);
    });
  });
}
