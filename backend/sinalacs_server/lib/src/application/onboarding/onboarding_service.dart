import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sinalacs_server/src/application/auth/authorization.dart';
import 'package:sinalacs_server/src/application/auth/development_auth_service.dart'
    show AuthenticatedUser;
import 'package:sinalacs_server/src/application/auth/device_credential_service.dart';
import 'package:sinalacs_server/src/generated/protocol.dart';

/// Um convite de onboarding, do jeito que a store enxerga.
class StoredEnrollmentToken {
  const StoredEnrollmentToken({
    required this.tokenHash,
    required this.patientId,
    required this.microAreaId,
    required this.createdByAcsId,
    required this.expiresAt,
    this.consumedAt,
  });

  final String tokenHash;
  final String patientId;
  final String microAreaId;
  final String createdByAcsId;
  final DateTime expiresAt;
  final DateTime? consumedAt;

  StoredEnrollmentToken copyWith({DateTime? consumedAt}) => StoredEnrollmentToken(
        tokenHash: tokenHash,
        patientId: patientId,
        microAreaId: microAreaId,
        createdByAcsId: createdByAcsId,
        expiresAt: expiresAt,
        consumedAt: consumedAt ?? this.consumedAt,
      );
}

/// Uma linha de consentimento pronta para gravação — a store traduz para
/// `ConsentLog`, sem `application/` conhecer o ORM.
class ConsentLogEntry {
  const ConsentLogEntry({
    required this.userId,
    required this.purpose,
    required this.action,
    required this.version,
    required this.timestamp,
  });

  final String userId;
  final ConsentPurpose purpose;

  /// `'granted'` ou `'denied'` — ambos são gravados, nunca só o aceite.
  final String action;
  final String version;
  final DateTime timestamp;
}

/// Persistência do onboarding. Interface aqui, implementação ORM em
/// `infrastructure/`, mesmo padrão de `AlertStore`/`VisitStore`.
abstract interface class OnboardingStore {
  /// Substitui o convite pendente do paciente pelo novo (C-12): apaga os
  /// `enrollment_tokens` ainda não consumidos do MESMO titular e grava o novo.
  /// A reemissão é uma tomada de controle — o ORM toma o advisory lock por
  /// paciente ([lockNamespaceEnrollment]), o mesmo de [consumeIfValid], para
  /// uma conclusão em voo não escapar da revogação nem dois convites
  /// pendentes coexistirem.
  Future<void> replacePendingToken(StoredEnrollmentToken token);

  /// Consome o convite atomicamente: uma única operação que só têm efeito se
  /// o token ainda não tiver sido consumido e não estiver expirado — duas
  /// chamadas concorrentes com o mesmo token nunca podem ambas "vencer"
  /// (fix round 1: `findValidToken`+`consumeToken` como dois passos
  /// separados abria essa janela de corrida).
  ///
  /// `null` se o token não existir, já expirou ou já foi consumido — o
  /// serviço não distingue os três casos na mensagem ao cliente, para não
  /// ajudar a enumerar convites válidos por tentativa e erro.
  Future<StoredEnrollmentToken?> consumeIfValid(String tokenHash, DateTime now);

  Future<String?> microAreaOfPatient(String patientId);

  /// `true` se o titular foi anonimizado por uma exclusão atendida (#42).
  /// Um convite novo para essa conta ressuscitaria o acesso que a exclusão
  /// cortou — a reemissão (C-12) recusa antes de gravar qualquer coisa.
  Future<bool> isRemovedPatient(String patientId);

  Future<void> recordConsent(ConsentLogEntry entry);
}

/// Versão do texto de política vigente. Mesmo padrão que
/// `spec/lgpd_design.md` define para a política de privacidade — trocar
/// exige nova versão publicada, não incrementar este literal sem mudança de
/// texto real. É também a versão do Termo de Uso e da Política de Privacidade
/// que o app paciente exibe (`legalDocumentsVersion` em
/// `apps/patient/lib/core/legal/legal_documents.dart`); o teste
/// `apps/patient/test/legal_documents_test.dart` falha se as duas divergirem.
const String consentPolicyVersion = '2026.1';

const _tokenLifetime = Duration(minutes: 15);
final _tokenRandom = Random.secure();

class OnboardingService {
  OnboardingService({
    required OnboardingStore store,
    required DeviceCredentialStore deviceCredentials,
    DateTime Function()? clock,
  })  : _store = store,
        _deviceCredentials = deviceCredentials,
        _clock = clock ?? DateTime.now;

  final OnboardingStore _store;
  final DeviceCredentialStore _deviceCredentials;
  final DateTime Function() _clock;

  /// Gera um convite de uso único para um paciente já cadastrado na
  /// microárea do ACS. Não cria paciente novo — RF01/RF07 (identidade
  /// institucional) seguem como decisão separada.
  ///
  /// Reemissão = recuperação de acesso (C-12, RF24): o convite novo fica
  /// vinculado ao MESMO identificador pseudônimo, e a reemissão invalida no
  /// servidor o acesso anterior — revoga as credenciais de dispositivo vivas
  /// do titular e apaga os convites pendentes dele, na mesma transação do
  /// novo token (aberta pelo endpoint). O JWT já emitido não é revogado:
  /// morre sozinho em até 1 h (`patientSessionLifetime`), como o escopo da
  /// C-12 permite.
  Future<EnrollmentTokenResult> generateToken(
    AuthenticatedUser acs, {
    required String patientId,
  }) async {
    Authorization.require(
      acs,
      roles: {UserRole.acs},
      onDenied: () =>
          StateError('Somente ACS territorializados podem gerar convites.'),
    );

    final patientArea = await _store.microAreaOfPatient(patientId);
    if (patientArea == null || patientArea != acs.microAreaId) {
      // Território é invariante (INV-01): mesma barreira de
      // `PatientDirectoryService.listForAcs`.
      throw StateError('Paciente fora da microárea do ACS.');
    }

    // A exclusão atendida (#42) revoga as credenciais e apaga os convites do
    // titular justamente para ele não voltar a entrar: a reemissão não pode
    // desfazer essa decisão. Checado DEPOIS do território, para não vazar
    // estado do cadastro a um ACS de fora da área.
    if (await _store.isRemovedPatient(patientId)) {
      throw StateError('Paciente removido não pode receber convite.');
    }

    final token = _newToken();
    final now = _clock();
    final expiresAt = now.add(_tokenLifetime);

    // `replacePendingToken` primeiro: é o ponto que toma o advisory lock por
    // titular (`lockNamespaceEnrollment`) — a revogação logo abaixo precisa
    // acontecer sob o MESMO lock, para uma conclusão de onboarding em voo
    // não criar uma credencial viva depois da revogação passar.
    await _store.replacePendingToken(StoredEnrollmentToken(
      tokenHash: _hash(token),
      patientId: patientId,
      microAreaId: acs.microAreaId!,
      createdByAcsId: acs.id,
      expiresAt: expiresAt,
    ));
    await _deviceCredentials.revokeAllForPatient(patientId, now);

    return EnrollmentTokenResult(token: token, expiresAt: expiresAt);
  }

  /// Consome o convite, exige o consentimento obrigatório, grava as 4
  /// finalidades em `consent_logs` (aceite ou recusa), cria a credencial de
  /// dispositivo do participante (C-05, RF24) e devolve o usuário para o
  /// endpoint emitir a sessão. Tudo ou nada: se o consentimento obrigatório
  /// for recusado, o token permanece válido (a pessoa pode tentar de novo
  /// lendo o mesmo QR) e nenhuma linha é gravada.
  ///
  /// [deviceId]/[deviceSecret] são a credencial de longa duração que o app
  /// acabou de sortear e proteger com o PIN local: o servidor grava só o
  /// hash do segredo, e o `deviceId` vira o `device_id` do JWT. O PIN nunca
  /// chega aqui.
  Future<AuthenticatedUser> completeEnrollment({
    required String token,
    required Map<ConsentPurpose, bool> consents,
    required String deviceId,
    required String deviceSecret,
  }) async {
    final mandatory = consents[ConsentPurpose.healthDataProcessing];
    if (mandatory != true) {
      throw EnrollmentException(
        message: 'O consentimento para processamento de dados de saúde é obrigatório.',
      );
    }
    // O aceite do Termo de Uso e da Política de Privacidade é a outra
    // condição de uso (LGPD-RF18: "aceite explícito no cadastro"). Checado
    // antes de consumir o convite, pelo mesmo motivo do consentimento de
    // saúde: a recusa não pode queimar o QR.
    if (consents[ConsentPurpose.termsOfUse] != true) {
      throw EnrollmentException(
        message: 'É preciso aceitar o Termo de Uso e a Política de Privacidade.',
      );
    }

    final now = _clock();
    final tokenHash = _hash(token);
    // Consumo atômico: `consumeIfValid` é uma única operação que só afeta o
    // token se ele ainda estiver válido, então duas chamadas concorrentes
    // com o mesmo token nunca conseguem as duas passar daqui — a store
    // (implementação ORM) garante isso com um UPDATE condicional, não o
    // serviço com duas chamadas separadas.
    final stored = await _store.consumeIfValid(tokenHash, now);
    if (stored == null) {
      throw EnrollmentException(message: 'Convite inválido, expirado ou já utilizado.');
    }

    for (final purpose in ConsentPurpose.values) {
      final granted = consents[purpose] ?? false;
      await _store.recordConsent(ConsentLogEntry(
        userId: stored.patientId,
        purpose: purpose,
        action: granted ? 'granted' : 'denied',
        version: consentPolicyVersion,
        timestamp: now,
      ));
    }

    // A credencial nasce na MESMA transação do consumo do convite (o endpoint
    // abre uma e passa às duas stores): não existe instante observável com
    // convite consumido e sem credencial. `deviceId` em formato inválido é
    // recusado antes, pelo endpoint.
    await _deviceCredentials.create(StoredPatientDeviceCredential(
      id: '',
      patientId: stored.patientId,
      deviceId: deviceId,
      credentialHash: DeviceCredentialService.hashSecret(deviceSecret),
      createdAt: now,
      microAreaId: stored.microAreaId,
    ));

    return AuthenticatedUser(
      id: stored.patientId,
      role: UserRole.patient,
      microAreaId: stored.microAreaId,
      deviceId: deviceId,
    );
  }

  String _newToken() {
    final bytes = List<int>.generate(32, (_) => _tokenRandom.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _hash(String token) => sha256.convert(utf8.encode(token)).toString();
}
