import 'package:serverpod/serverpod.dart';
import 'package:sinalacs_server/src/application/onboarding/consent_signature.dart';
import 'package:sinalacs_server/src/application/onboarding/onboarding_service.dart';
import 'package:sinalacs_server/src/generated/protocol.dart';
import 'package:sinalacs_server/src/infrastructure/database/removed_account.dart';
import 'package:sinalacs_server/src/infrastructure/database/signed_consent_log.dart';
import 'package:sinalacs_server/src/infrastructure/database/subject_lock.dart';

/// Implementação de [OnboardingStore] sobre o ORM do Serverpod.
///
/// Segue o mesmo arranjo de `OrmAlertStore`/`OrmVisitStore`: a sessão é
/// obtida por chamada, e uma [Transaction] opcional permite que o consumo do
/// convite e a gravação dos 3 `consent_logs` participem de uma única
/// transação aberta pelo endpoint — mesmo padrão de `AlertsEndpoint.createRedAlert`.
///
/// Desde a C-12 (#133), [replacePendingToken] e [consumeIfValid] tomam o
/// advisory lock por titular ([lockNamespaceEnrollment]) quando há
/// transação: a reemissão e a conclusão do onboarding do mesmo paciente se
/// serializam, e dois convites pendentes nunca coexistem.
///
/// [chainSecret] é o mesmo `AUDIT_CHAIN_SECRET` que assina `audit_logs`
/// (`OrmAuditTrail`) — reaproveitado aqui para assinar `consent_logs` via
/// [ConsentSignature], sem introduzir um segredo novo.
class OrmOnboardingStore implements OnboardingStore {
  OrmOnboardingStore({
    required Session Function() session,
    required String chainSecret,
    Transaction? transaction,
  })  : _session = session,
        _signature = ConsentSignature(secret: chainSecret),
        _transaction = transaction;

  final Session Function() _session;
  final ConsentSignature _signature;
  final Transaction? _transaction;

  @override
  Future<void> replacePendingToken(StoredEnrollmentToken token) async {
    final session = _session();
    final transaction = _transaction;
    // UUID canônico, não a string crua do chamador: a chave do advisory lock
    // é `hashtext(patientId)`, então variantes de formatação do mesmo UUID
    // tomariam locks diferentes e furariam a serialização da reemissão.
    final patientId = UuidValue.fromString(token.patientId).uuid;
    if (transaction != null) {
      await lockPerSubject(
        session,
        transaction,
        namespace: lockNamespaceEnrollment,
        key: patientId,
      );
    }
    // O convite pendente anterior morre aqui: sem isso, um QR antigo ainda
    // válido consumido depois da reemissão recriaria a credencial que a
    // revogação (em `OrmDeviceCredentialStore.revokeAllForPatient`, na mesma
    // transação) acabou de encerrar. Mesmo tratamento da exclusão atendida
    // (#42), que também apaga os pendentes do titular.
    await session.db.unsafeExecute(
      '''
      DELETE FROM enrollment_tokens
      WHERE "patientId" = @patientId::uuid AND "consumedAt" IS NULL
      ''',
      parameters: QueryParameters.named({'patientId': patientId}),
      transaction: transaction,
    );
    await EnrollmentToken.db.insertRow(
      session,
      EnrollmentToken(
        tokenHash: token.tokenHash,
        patientId: UuidValue.fromString(patientId),
        microAreaId: UuidValue.fromString(token.microAreaId),
        createdByAcsId: UuidValue.fromString(token.createdByAcsId),
        createdAt: DateTime.now().toUtc(),
        expiresAt: token.expiresAt,
      ),
      transaction: transaction,
    );
  }

  @override
  Future<StoredEnrollmentToken?> consumeIfValid(String tokenHash, DateTime now) async {
    final session = _session();
    final transaction = _transaction;
    if (transaction != null) {
      // Resolve o titular do token para tomar o MESMO advisory lock da
      // reemissão (`replacePendingToken`): uma conclusão em voo e uma
      // reemissão do mesmo paciente se serializam, então ou a conclusão
      // termina e a revogação da reemissão pega a credencial nova, ou a
      // reemissão termina primeiro e o convite deixa de existir. Sem a
      // transação (chamada direta da store em teste), o lock é pulado — o
      // endpoint de produção sempre passa uma.
      final dono = await session.db.unsafeQuery(
        '''
        SELECT "patientId" FROM enrollment_tokens
        WHERE "tokenHash" = @tokenHash
        LIMIT 1
        ''',
        parameters: QueryParameters.named({'tokenHash': tokenHash}),
        transaction: transaction,
      );
      if (dono.isEmpty) return null;
      await lockPerSubject(
        session,
        transaction,
        namespace: lockNamespaceEnrollment,
        key: dono.single[0].toString(),
      );
    }

    // UPDATE condicional em vez de "ler depois escrever": o ORM não expõe um
    // `WHERE` em `updateRow`, e duas leituras/escritas separadas (como esta
    // store fazia antes do fix round 1) deixam uma janela onde duas chamadas
    // concorrentes a `completeEnrollment` com o mesmo token passam as duas
    // pela validação antes de qualquer uma consumir. Uma única instrução
    // condicional resolve isso no próprio Postgres: a segunda UPDATE
    // concorrente ou espera a primeira committar (lock de linha) e então
    // reavalia o `WHERE` sob o estado já consumido — 0 linhas afetadas — ou,
    // sob READ COMMITTED, simplesmente não encontra a linha elegível. Mesmo
    // mecanismo de `OrmAlertOutbox.claimDue` (lá com `FOR UPDATE SKIP
    // LOCKED`; aqui basta o `WHERE` condicional porque só uma linha está em
    // disputa, não um lote).
    final rows = await session.db.unsafeQuery(
      '''
      UPDATE enrollment_tokens
         SET "consumedAt" = @now
       WHERE "tokenHash" = @tokenHash
         AND "consumedAt" IS NULL
         AND "expiresAt" > @now
   RETURNING "patientId", "microAreaId", "createdByAcsId", "expiresAt";
      ''',
      parameters: QueryParameters.named({'tokenHash': tokenHash, 'now': now}),
      transaction: transaction,
    );
    if (rows.isEmpty) return null;

    final row = rows.single;
    return StoredEnrollmentToken(
      tokenHash: tokenHash,
      patientId: row[0].toString(),
      microAreaId: row[1].toString(),
      createdByAcsId: row[2].toString(),
      expiresAt: row[3] as DateTime,
      consumedAt: now,
    );
  }

  @override
  Future<String?> microAreaOfPatient(String patientId) async {
    final user = await User.db.findFirstRow(
      _session(),
      where: (t) => t.id.equals(UuidValue.fromString(patientId)) & t.role.equals(UserRole.patient),
      transaction: _transaction,
    );
    return user?.microAreaId?.uuid;
  }

  @override
  Future<bool> isRemovedPatient(String patientId) async =>
      isRemovedAccount(
        _session(),
        UuidValue.fromString(patientId),
        transaction: _transaction,
      );

  @override
  Future<void> recordConsent(ConsentLogEntry entry) async {
    await ConsentLog.db.insertRow(
      _session(),
      signedConsentLog(entry, signature: _signature, origin: 'onboarding'),
      transaction: _transaction,
    );
  }
}
