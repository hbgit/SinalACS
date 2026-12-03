/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */
/*   To generate run: "serverpod generate"    */

// ignore_for_file: implementation_imports
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: non_constant_identifier_names
// ignore_for_file: public_member_api_docs
// ignore_for_file: type_literal_in_constant_pattern
// ignore_for_file: use_super_parameters
// ignore_for_file: invalid_use_of_internal_member

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'package:serverpod_client/serverpod_client.dart' as _i1;
import 'dart:async' as _i2;
import 'package:sinalacs_client/src/protocol/api/admin_indicators.dart' as _i3;
import 'package:sinalacs_client/src/protocol/api/admin_micro_area.dart' as _i4;
import 'package:sinalacs_client/src/protocol/api/admin_alert_page.dart' as _i5;
import 'package:sinalacs_client/src/protocol/enums/alert_status.dart' as _i6;
import 'package:sinalacs_client/src/protocol/api/admin_alerts_pulse.dart'
    as _i7;
import 'package:sinalacs_client/src/protocol/api/admin_audit_page.dart' as _i8;
import 'package:sinalacs_client/src/protocol/api/admin_audit_filter.dart'
    as _i9;
import 'package:sinalacs_client/src/protocol/api/admin_audit_chain_status.dart'
    as _i10;
import 'package:sinalacs_client/src/protocol/api/admin_audit_export.dart'
    as _i11;
import 'package:sinalacs_client/src/protocol/api/admin_data_subject_request_page.dart'
    as _i12;
import 'package:sinalacs_client/src/protocol/enums/data_subject_request_status.dart'
    as _i13;
import 'package:sinalacs_client/src/protocol/api/admin_data_subject_request_detail.dart'
    as _i14;
import 'package:sinalacs_client/src/protocol/api/admin_acs.dart' as _i15;
import 'package:sinalacs_client/src/protocol/api/admin_staff.dart' as _i16;
import 'package:sinalacs_client/src/protocol/api/admin_acs_creation_result.dart'
    as _i17;
import 'package:sinalacs_client/src/protocol/api/admin_password_reset_result.dart'
    as _i18;
import 'package:sinalacs_client/src/protocol/api/admin_staff_mfa_reset_result.dart'
    as _i19;
import 'package:sinalacs_client/src/protocol/api/admin_acs_device.dart' as _i20;
import 'package:sinalacs_client/src/protocol/api/admin_device_wipe_result.dart'
    as _i21;
import 'package:sinalacs_client/src/protocol/enums/device_wipe_reason.dart'
    as _i22;
import 'package:sinalacs_client/src/protocol/api/admin_escalation_result.dart'
    as _i23;
import 'package:sinalacs_client/src/protocol/enums/escalation_reason.dart'
    as _i24;
import 'package:sinalacs_client/src/protocol/api/notice_history_page.dart'
    as _i25;
import 'package:sinalacs_client/src/protocol/api/terms_version_entry.dart'
    as _i26;
import 'package:sinalacs_client/src/protocol/api/red_alert_result.dart' as _i27;
import 'package:sinalacs_client/src/protocol/api/alert_ack_result.dart' as _i28;
import 'package:sinalacs_client/src/protocol/api/alert_resolve_result.dart'
    as _i29;
import 'package:sinalacs_client/src/protocol/api/acs_open_alert.dart' as _i30;
import 'package:sinalacs_client/src/protocol/api/alert_status_result.dart'
    as _i31;
import 'package:sinalacs_client/src/protocol/api/development_login_result.dart'
    as _i32;
import 'package:sinalacs_client/src/protocol/api/totp_enrollment_start.dart'
    as _i33;
import 'package:sinalacs_client/src/protocol/api/device_certificate_issue_result.dart'
    as _i34;
import 'package:sinalacs_client/src/protocol/api/service_health.dart' as _i35;
import 'package:sinalacs_client/src/protocol/api/notice_send_result.dart'
    as _i36;
import 'package:sinalacs_client/src/protocol/api/enrollment_token_result.dart'
    as _i37;
import 'package:sinalacs_client/src/protocol/api/enrollment_result.dart'
    as _i38;
import 'package:sinalacs_client/src/protocol/api/micro_area_patient.dart'
    as _i39;
import 'package:sinalacs_client/src/protocol/api/patient_data_overview.dart'
    as _i40;
import 'package:sinalacs_client/src/protocol/api/patient_consent_record.dart'
    as _i41;
import 'package:sinalacs_client/src/protocol/enums/consent_purpose.dart'
    as _i42;
import 'package:sinalacs_client/src/protocol/api/terms_change_notice.dart'
    as _i43;
import 'package:sinalacs_client/src/protocol/api/patient_data_subject_request_record.dart'
    as _i44;
import 'package:sinalacs_client/src/protocol/api/telemetry_ingest_result.dart'
    as _i45;
import 'package:sinalacs_client/src/protocol/api/telemetry_event_input.dart'
    as _i46;
import 'package:sinalacs_client/src/protocol/api/triage_result.dart' as _i47;
import 'package:sinalacs_client/src/protocol/api/ubs_contact.dart' as _i48;
import 'package:sinalacs_client/src/protocol/api/visit_sync_result.dart'
    as _i49;
import 'package:sinalacs_client/src/protocol/api/visit_sync_entry.dart' as _i50;
import 'protocol.dart' as _i51;

/// Backoffice, só para `coordinator` e `admin`: leitura (issue #40), gestão de
/// contas (issue #43), atendimento de pedidos do titular (issue #42) e
/// escalonamento de alerta vermelho (issue #44, `AlertEscalationService`).
///
/// A leitura — indicadores, microáreas, alertas e auditoria — é do
/// `AdminReadService`; a listagem de ACS e de equipe, o cadastro, o vínculo de
/// microárea, a (des)ativação, as redefinições de senha/MFA do ACS e a
/// redefinição da MFA do staff (com a emissão do código de ativação pela tela,
/// o deferimento da #48) são do `AdminAccountService`; os pedidos do titular
/// são do `DataSubjectCaseService` — sempre na mesma dupla serviço/store.
///
/// O papel, o escopo (sistema para o administrador, UBS para o coordenador), a
/// paginação e a auditoria de cada operação são dos serviços; o endpoint só
/// verifica o token e delega. Nenhum método devolve nome, CPF ou contato de
/// paciente: o paciente é um rótulo (`#A18F`), e o que sai dos cadastros é a
/// identificação **profissional** (nome, matrícula, UBS, microárea).
/// {@category Endpoint}
class EndpointAdmin extends EndpointAuthenticated {
  EndpointAdmin(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'admin';

  _i2.Future<_i3.AdminIndicators> indicators({required String accessToken}) =>
      caller.callServerEndpoint<_i3.AdminIndicators>(
        'admin',
        'indicators',
        {'accessToken': accessToken},
      );

  _i2.Future<List<_i4.AdminMicroArea>> microAreas({
    required String accessToken,
  }) => caller.callServerEndpoint<List<_i4.AdminMicroArea>>(
    'admin',
    'microAreas',
    {'accessToken': accessToken},
  );

  _i2.Future<_i5.AdminAlertPage> alerts({
    required String accessToken,
    String? microAreaId,
    _i6.AlertStatus? status,
    required int limit,
    required int offset,
  }) => caller.callServerEndpoint<_i5.AdminAlertPage>(
    'admin',
    'alerts',
    {
      'accessToken': accessToken,
      'microAreaId': microAreaId,
      'status': status,
      'limit': limit,
      'offset': offset,
    },
  );

  /// Pulso da monitoração (#44, D5): indicadores, `overdueRed`, `maxChangedAt`
  /// e o relógio do servidor, sem identidade. Não grava linha `read` por
  /// chamada: a leitura contínua é uma sessão (`monitoring_session_start`
  /// fail-closed quando não há pulso nos 90 s anteriores). Ver
  /// `AdminMonitoringService`.
  _i2.Future<_i7.AdminAlertsPulse> alertsPulse({required String accessToken}) =>
      caller.callServerEndpoint<_i7.AdminAlertsPulse>(
        'admin',
        'alertsPulse',
        {'accessToken': accessToken},
      );

  /// Fecha a sessão de monitoramento do chamador (`monitoring_session_end`,
  /// best-effort). Idempotente: sem sessão aberta, não grava nada.
  _i2.Future<void> endMonitoringSession({required String accessToken}) =>
      caller.callServerEndpoint<void>(
        'admin',
        'endMonitoringSession',
        {'accessToken': accessToken},
      );

  /// Trilha de auditoria no escopo de quem chama, por keyset. [filter] (#45)
  /// é opcional e só restringe; inválido vira [AdminInvalidRequestException].
  _i2.Future<_i8.AdminAuditPage> auditLogs({
    required String accessToken,
    _i9.AdminAuditFilter? filter,
    required int limit,
    int? beforeSequence,
  }) => caller.callServerEndpoint<_i8.AdminAuditPage>(
    'admin',
    'auditLogs',
    {
      'accessToken': accessToken,
      'filter': filter,
      'limit': limit,
      'beforeSequence': beforeSequence,
    },
  );

  /// Verificação global da cadeia de `audit_logs` (#45, D3/D9). Só `verified`
  /// é íntegra; o coordenador não recebe `sequence` nem motivo de quebra fora
  /// da UBS dele. Auditada antes de verificar; single-flight e cache de 60 s
  /// por processo. Ver `AuditChainStatusService`.
  _i2.Future<_i10.AdminAuditChainStatus> verifyAuditChain({
    required String accessToken,
  }) => caller.callServerEndpoint<_i10.AdminAuditChainStatus>(
    'admin',
    'verifyAuditChain',
    {'accessToken': accessToken},
  );

  /// Exportação da trilha de auditoria em CSV (#45, D5–D8). **Só o
  /// administrador**; o filtro exige `from` e `to` (janela ≤ 366 dias); teto
  /// de `AuditExportService.maxRows` linhas (acima: `refused_limit` e
  /// `AdminInvalidRequestException`). O recorte é fixado antes do evento
  /// `export`, que entra na mesma transação do registro em `audit_exports` —
  /// o arquivo nunca contém a própria exportação. Ver `AuditExportService`.
  _i2.Future<_i11.AdminAuditExport> exportAuditLogs({
    required String accessToken,
    required _i9.AdminAuditFilter filter,
  }) => caller.callServerEndpoint<_i11.AdminAuditExport>(
    'admin',
    'exportAuditLogs',
    {
      'accessToken': accessToken,
      'filter': filter,
    },
  );

  /// Pedidos do titular no escopo de quem chama, prazo mais próximo primeiro.
  /// Nunca traz o texto do pedido nem a nota.
  _i2.Future<_i12.AdminDataSubjectRequestPage> dataSubjectRequests({
    required String accessToken,
    _i13.DataSubjectRequestStatus? status,
    required int limit,
    required int offset,
  }) => caller.callServerEndpoint<_i12.AdminDataSubjectRequestPage>(
    'admin',
    'dataSubjectRequests',
    {
      'accessToken': accessToken,
      'status': status,
      'limit': limit,
      'offset': offset,
    },
  );

  /// Detalhe de um pedido, com o texto decifrado. A leitura é auditada antes.
  /// Inexistente e fora do escopo dão a mesma recusa.
  _i2.Future<_i14.AdminDataSubjectRequestDetail> dataSubjectRequest({
    required String accessToken,
    required String id,
  }) => caller.callServerEndpoint<_i14.AdminDataSubjectRequestDetail>(
    'admin',
    'dataSubjectRequest',
    {
      'accessToken': accessToken,
      'id': id,
    },
  );

  /// `open → inReview`.
  _i2.Future<void> startDataSubjectReview({
    required String accessToken,
    required String id,
  }) => caller.callServerEndpoint<void>(
    'admin',
    'startDataSubjectReview',
    {
      'accessToken': accessToken,
      'id': id,
    },
  );

  /// Atende o pedido. Correção exige [note]; exclusão anonimiza o titular na
  /// mesma transação da mudança de status e da auditoria.
  _i2.Future<void> completeDataSubjectRequest({
    required String accessToken,
    required String id,
    String? note,
  }) => caller.callServerEndpoint<void>(
    'admin',
    'completeDataSubjectRequest',
    {
      'accessToken': accessToken,
      'id': id,
      'note': note,
    },
  );

  /// Recusa o pedido com um motivo de 3 a 500 caracteres, que o titular vê.
  _i2.Future<void> rejectDataSubjectRequest({
    required String accessToken,
    required String id,
    required String reason,
  }) => caller.callServerEndpoint<void>(
    'admin',
    'rejectDataSubjectRequest',
    {
      'accessToken': accessToken,
      'id': id,
      'reason': reason,
    },
  );

  /// ACS visíveis para o chamador: o administrador vê o sistema, o coordenador
  /// só os da própria UBS.
  _i2.Future<List<_i15.AdminAcs>> acs({required String accessToken}) =>
      caller.callServerEndpoint<List<_i15.AdminAcs>>(
        'admin',
        'acs',
        {'accessToken': accessToken},
      );

  /// Contas de equipe do backoffice — só o administrador.
  _i2.Future<List<_i16.AdminStaff>> staff({required String accessToken}) =>
      caller.callServerEndpoint<List<_i16.AdminStaff>>(
        'admin',
        'staff',
        {'accessToken': accessToken},
      );

  /// Cadastra um ACS e devolve a senha inicial gerada, que **só** existe nesta
  /// resposta: o servidor guarda apenas o hash (ver `AcsInitialPassword`).
  /// A UBS vem da microárea, nunca do pedido.
  _i2.Future<_i17.AdminAcsCreationResult> createAcs({
    required String accessToken,
    required String name,
    required String enrollmentId,
    required String microAreaId,
  }) => caller.callServerEndpoint<_i17.AdminAcsCreationResult>(
    'admin',
    'createAcs',
    {
      'accessToken': accessToken,
      'name': name,
      'enrollmentId': enrollmentId,
      'microAreaId': microAreaId,
    },
  );

  /// Move um ACS existente para outra microárea — da própria UBS, para o
  /// coordenador; de qualquer UBS, para o administrador. A UBS do vínculo sai
  /// da microárea-alvo, nunca do pedido, e devolve a linha já no território
  /// novo. O ACS renovará a sessão (refresh token) já no território novo; o JWT
  /// em curso continua com o antigo até o refresh.
  _i2.Future<_i15.AdminAcs> setAcsMicroArea({
    required String accessToken,
    required String acsId,
    required String microAreaId,
  }) => caller.callServerEndpoint<_i15.AdminAcs>(
    'admin',
    'setAcsMicroArea',
    {
      'accessToken': accessToken,
      'acsId': acsId,
      'microAreaId': microAreaId,
    },
  );

  /// Liga/desliga o acesso de um ACS — da própria UBS, para o coordenador; de
  /// qualquer UBS, para o administrador.
  ///
  /// Desativar revoga, na mesma transação da flag, todas as sessões (refresh
  /// token) e todos os tokens de envio diferido da conta: o aparelho perde o
  /// acesso na hora, inclusive o envio offline das visitas pendentes, e o login
  /// por senha passa a recusar com `'Este acesso está inativo.'`. Reativar
  /// devolve o acesso pelo login — os tokens revogados não voltam.
  _i2.Future<_i15.AdminAcs> setAcsActive({
    required String accessToken,
    required String acsId,
    required bool active,
  }) => caller.callServerEndpoint<_i15.AdminAcs>(
    'admin',
    'setAcsActive',
    {
      'accessToken': accessToken,
      'acsId': acsId,
      'active': active,
    },
  );

  /// Redefine a senha do ACS — da própria UBS, para o coordenador; de qualquer
  /// UBS, para o administrador — e devolve a nova, que **só** existe nesta
  /// resposta.
  ///
  /// A senha é sorteada pelo servidor (nunca escolhida pelo operador) e o
  /// bloqueio da conta é zerado: a credencial nova não herda as tentativas da
  /// antiga. As sessões em curso **não** são revogadas; cortá-las na hora é a
  /// desativação.
  _i2.Future<_i18.AdminPasswordResetResult> resetAcsPassword({
    required String accessToken,
    required String acsId,
  }) => caller.callServerEndpoint<_i18.AdminPasswordResetResult>(
    'admin',
    'resetAcsPassword',
    {
      'accessToken': accessToken,
      'acsId': acsId,
    },
  );

  /// Redefine a MFA do ACS: apaga o segredo TOTP gravado, para ele ativar de
  /// novo na próxima entrada (é o caminho que a recusa "Peça a redefinição à
  /// coordenação" não tinha). A senha e o bloqueio não são tocados.
  _i2.Future<void> resetAcsMfa({
    required String accessToken,
    required String acsId,
  }) => caller.callServerEndpoint<void>(
    'admin',
    'resetAcsMfa',
    {
      'accessToken': accessToken,
      'acsId': acsId,
    },
  );

  /// Redefine a MFA de uma conta de equipe — só o administrador, nunca a
  /// própria conta — e devolve o código de ativação novo, que **só** existe
  /// nesta resposta (é o deferimento da #48: a CLI de operador era o único
  /// emissor, e a emissão não entrava na trilha).
  ///
  /// As duas escritas — as quatro colunas `totp*` zeradas e o
  /// `activationCodeHash`/validade/emissor gravados — são uma transação só, e a
  /// linha `admin_staff`/`mfa_reset` entra em `audit_logs` com o id do alvo.
  /// Quem redefine mostra o código uma vez; perdido de novo, o caminho é
  /// redefinir outra vez, nunca recuperar.
  _i2.Future<_i19.AdminStaffMfaResetResult> resetStaffMfa({
    required String accessToken,
    required String staffId,
  }) => caller.callServerEndpoint<_i19.AdminStaffMfaResetResult>(
    'admin',
    'resetStaffMfa',
    {
      'accessToken': accessToken,
      'staffId': staffId,
    },
  );

  /// Aparelhos do ACS [acsId] (#81): rótulo, último uso e estado do pedido de
  /// limpeza. Só `coordinator`/`admin`; o coordenador só na própria UBS. ACS
  /// fora do escopo e inexistente recebem a mesma recusa; a leitura é auditada.
  _i2.Future<List<_i20.AdminAcsDevice>> acsDevices({
    required String accessToken,
    required String acsId,
  }) => caller.callServerEndpoint<List<_i20.AdminAcsDevice>>(
    'admin',
    'acsDevices',
    {
      'accessToken': accessToken,
      'acsId': acsId,
    },
  );

  /// Pede a limpeza remota do aparelho [deviceId] do ACS [acsId] (#81) e revoga
  /// na hora os tokens dele, numa transação só. O aparelho precisa ser do ACS e
  /// do escopo de quem pede; qualquer outro caso recebe a mesma recusa. Repetir
  /// é idempotente (`alreadyOrdered`, carimbo original). Audita
  /// `admin_device`/`wipe_ordered` com o id do pedido.
  _i2.Future<_i21.AdminDeviceWipeResult> orderDeviceWipe({
    required String accessToken,
    required String acsId,
    required String deviceId,
    required _i22.DeviceWipeReason reason,
  }) => caller.callServerEndpoint<_i21.AdminDeviceWipeResult>(
    'admin',
    'orderDeviceWipe',
    {
      'accessToken': accessToken,
      'acsId': acsId,
      'deviceId': deviceId,
      'reason': reason,
    },
  );

  /// Escalona um alerta vermelho pendente cujo prazo sem confirmação venceu
  /// (#44). Grava data, autor e motivo fechado, reenfileira **uma** entrega de
  /// reforço para o tópico da microárea e audita — numa transação só; o alerta
  /// segue pendente. Repetir é idempotente (`alreadyEscalated`, carimbo
  /// original). A resposta não traz identidade: só id, carimbo e o indicador.
  _i2.Future<_i23.AdminEscalationResult> escalateAlert({
    required String accessToken,
    required String alertId,
    required _i24.EscalationReason reason,
  }) => caller.callServerEndpoint<_i23.AdminEscalationResult>(
    'admin',
    'escalateAlert',
    {
      'accessToken': accessToken,
      'alertId': alertId,
      'reason': reason,
    },
  );

  /// Agenda um aviso comunitário a uma microárea (#46) e devolve o id. Só
  /// `coordinator`/`admin`; o coordenador só na própria UBS. A negação já vem
  /// auditada do serviço; o texto nunca entra na trilha.
  _i2.Future<String> scheduleNotice({
    required String accessToken,
    required String microAreaId,
    required String audience,
    required String title,
    required String message,
    required DateTime scheduledFor,
  }) => caller.callServerEndpoint<String>(
    'admin',
    'scheduleNotice',
    {
      'accessToken': accessToken,
      'microAreaId': microAreaId,
      'audience': audience,
      'title': title,
      'message': message,
      'scheduledFor': scheduledFor,
    },
  );

  /// Cancela um aviso ainda `pending` (#46). Aviso já reservado/enviado:
  /// [AdminInvalidRequestException].
  _i2.Future<void> cancelScheduledNotice({
    required String accessToken,
    required String id,
  }) => caller.callServerEndpoint<void>(
    'admin',
    'cancelScheduledNotice',
    {
      'accessToken': accessToken,
      'id': id,
    },
  );

  /// Histórico de avisos, mais recentes primeiro, **sem o texto** (#46).
  /// Coordenador: só a própria UBS.
  _i2.Future<_i25.NoticeHistoryPage> noticeHistory({
    required String accessToken,
    String? microAreaId,
    required int limit,
    required int offset,
  }) => caller.callServerEndpoint<_i25.NoticeHistoryPage>(
    'admin',
    'noticeHistory',
    {
      'accessToken': accessToken,
      'microAreaId': microAreaId,
      'limit': limit,
      'offset': offset,
    },
  );

  /// Versões dos termos, mais recentes primeiro.
  _i2.Future<List<_i26.TermsVersionEntry>> termsVersions({
    required String accessToken,
  }) => caller.callServerEndpoint<List<_i26.TermsVersionEntry>>(
    'admin',
    'termsVersions',
    {'accessToken': accessToken},
  );

  /// Rascunha uma versão dos termos.
  _i2.Future<_i26.TermsVersionEntry> draftTermsVersion({
    required String accessToken,
    required String version,
    required String summary,
    required DateTime effectiveFrom,
  }) => caller.callServerEndpoint<_i26.TermsVersionEntry>(
    'admin',
    'draftTermsVersion',
    {
      'accessToken': accessToken,
      'version': version,
      'summary': summary,
      'effectiveFrom': effectiveFrom,
    },
  );

  /// Registra a revisão jurídica de uma versão.
  _i2.Future<_i26.TermsVersionEntry> markTermsReviewed({
    required String accessToken,
    required String id,
  }) => caller.callServerEndpoint<_i26.TermsVersionEntry>(
    'admin',
    'markTermsReviewed',
    {
      'accessToken': accessToken,
      'id': id,
    },
  );

  /// Publica uma versão revisada, com vigência a pelo menos 15 dias.
  _i2.Future<_i26.TermsVersionEntry> publishTermsVersion({
    required String accessToken,
    required String id,
  }) => caller.callServerEndpoint<_i26.TermsVersionEntry>(
    'admin',
    'publishTermsVersion',
    {
      'accessToken': accessToken,
      'id': id,
    },
  );
}

/// Ciclo do alerta vermelho.
///
/// Substitui `POST /v1/alerts/red` e `POST /v1/alerts/{id}/ack`. Como o
/// Serverpod é RPC e não REST, três coisas que antes viajavam no HTTP mudaram
/// de lugar:
///
///  * a chave de idempotência era o header `Idempotency-Key` e agora é um
///    parâmetro do método;
///  * o mapeamento de exceção para status (400/403/503) virou exceção tipada,
///    serializada até o cliente;
///  * o 404 do ACK sem correspondência virou o campo `acknowledged: false`.
///
/// A autenticação continua sendo o token HMAC de desenvolvimento, verificado
/// aqui em vez de no laço de requisições do servidor `dart:io`.
/// {@category Endpoint}
class EndpointAlerts extends EndpointAuthenticated {
  EndpointAlerts(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'alerts';

  _i2.Future<_i27.RedAlertResult> createRedAlert({
    required String accessToken,
    required String idempotencyKey,
    required String locationHash,
    String? locationCell,
  }) => caller.callServerEndpoint<_i27.RedAlertResult>(
    'alerts',
    'createRedAlert',
    {
      'accessToken': accessToken,
      'idempotencyKey': idempotencyKey,
      'locationHash': locationHash,
      'locationCell': locationCell,
    },
  );

  /// Confirma o recebimento. `status` é o da linha travada: um alerta já
  /// concluído (outro aparelho, reentrega do MQTT) volta `resolved`, não
  /// `acknowledged` (#86). Alerta inexistente ou de outra microárea devolve
  /// `acknowledged: false` e `status` nulo.
  _i2.Future<_i28.AlertAckResult> acknowledge({
    required String accessToken,
    required String alertId,
  }) => caller.callServerEndpoint<_i28.AlertAckResult>(
    'alerts',
    'acknowledge',
    {
      'accessToken': accessToken,
      'alertId': alertId,
    },
  );

  /// Conclui o atendimento de um alerta já confirmado (#76, RF05): é o que
  /// faz o paciente ver "Atendido". Alerta inexistente ou de outra microárea
  /// devolve `resolved: false`, como o ACK; alerta ainda não confirmado é
  /// [AlertValidationException] com o texto de
  /// `RedAlertService.notAcknowledgedMessage`.
  _i2.Future<_i29.AlertResolveResult> resolve({
    required String accessToken,
    required String alertId,
  }) => caller.callServerEndpoint<_i29.AlertResolveResult>(
    'alerts',
    'resolve',
    {
      'accessToken': accessToken,
      'alertId': alertId,
    },
  );

  /// Alertas não concluídos da microárea do ACS (#80, R2): a reserva por HTTP
  /// para quando o MQTT do aparelho não está conectado. A microárea vem do
  /// token (INV-01). Não grava linha de auditoria de leitura: o app repete a
  /// consulta a cada 30 s com o broker fora, e o mesmo conteúdo chega pelo
  /// MQTT sem auditoria; ACK e conclusão seguem auditados.
  _i2.Future<List<_i30.AcsOpenAlert>> openForMicroArea({
    required String accessToken,
  }) => caller.callServerEndpoint<List<_i30.AcsOpenAlert>>(
    'alerts',
    'openForMicroArea',
    {'accessToken': accessToken},
  );

  /// Status do alerta mais recente do PRÓPRIO paciente (RF05, decisão §5).
  /// `patientId` nunca é parâmetro — vem do token (INV-05).
  _i2.Future<_i31.AlertStatusResult> statusFor({required String accessToken}) =>
      caller.callServerEndpoint<_i31.AlertStatusResult>(
        'alerts',
        'statusFor',
        {'accessToken': accessToken},
      );
}

/// Autenticação. `developmentLogin` é acesso de desenvolvimento e **não** é
/// autenticação institucional; `loginInstitutional` é o caminho real do ACS
/// (RF07); `loginDevice` é o login do participante por credencial de
/// dispositivo (RF24, C-05); `requestOtp`/`verifyOtp` são o login passwordless
/// legado (RF01, Futuro — sem `SMS_GATEWAY` o pedido é recusado).
///
/// `developmentLogin` substitui `POST /v1/auth/development/login`, preservando
/// o gate do `ENABLE_DEV_LOGIN`: quando desligado, a chamada falha como se o
/// endpoint não existisse, e não como "proibido" — o servidor `dart:io`
/// respondia 404 e não 403, para não revelar a existência da rota.
/// {@category Endpoint}
class EndpointAuth extends _i1.EndpointRef {
  EndpointAuth(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'auth';

  _i2.Future<_i32.DevelopmentLoginResult> developmentLogin({
    required String role,
  }) => caller.callServerEndpoint<_i32.DevelopmentLoginResult>(
    'auth',
    'developmentLogin',
    {'role': role},
  );

  /// Login institucional do ACS (RF07): matrícula + senha.
  ///
  /// Não é gated por `ENABLE_DEV_LOGIN` — é o caminho real, e o gate existe
  /// para o *outro* método. As recusas chegam ao app como
  /// `AuthenticationFailedException`, com a mensagem que o serviço escolheu:
  /// mensagem idêntica para matrícula inexistente e senha errada (ver
  /// `InstitutionalAuthService`).
  ///
  /// MFA: com a verificação em duas etapas ativa, a senha certa sem
  /// [totpCode] recebe `MfaRequiredException` (o app pede o código e repete a
  /// chamada); com `REQUIRE_ACS_MFA` ligado e a MFA não ativada, recebe
  /// `MfaEnrollmentRequiredException` (o app chama `beginTotpEnrollment`).
  ///
  /// [deviceId] ausente, em branco ou o sentinela público é "sem aparelho";
  /// qualquer outro valor precisa ser um UUID minúsculo (o app gera um) ou a
  /// chamada é recusada com `AlertValidationException` antes de qualquer I/O
  /// (#94, C1): ele vai ao JWT e de lá ao SAN do certificado do aparelho.
  _i2.Future<_i32.DevelopmentLoginResult> loginInstitutional({
    required String matricula,
    required String password,
    String? deviceId,
    String? totpCode,
  }) => caller.callServerEndpoint<_i32.DevelopmentLoginResult>(
    'auth',
    'loginInstitutional',
    {
      'matricula': matricula,
      'password': password,
      'deviceId': deviceId,
      'totpCode': totpCode,
    },
  );

  /// Login do backoffice (coordenador/administrador): matrícula + senha + TOTP.
  ///
  /// A MFA é obrigatória em todo ambiente (não há `REQUIRE_*_MFA` para o
  /// staff). Sem refresh token e sem token de envio diferido: a sessão dura os
  /// 15 minutos do JWT, e o `deviceId` do token é o sentinela de "sem
  /// aparelho". O token sai com o papel gravado em `users` e **sem** microárea:
  /// staff não é territorializado, e os caminhos do ACS o recusam por papel.
  /// As recusas são as de [loginInstitutional]: mensagem única para matrícula
  /// inexistente e senha errada, `MfaRequiredException` sem o código, e o mesmo
  /// bloqueio por tentativas.
  _i2.Future<_i32.DevelopmentLoginResult> loginStaff({
    required String matricula,
    required String password,
    String? totpCode,
  }) => caller.callServerEndpoint<_i32.DevelopmentLoginResult>(
    'auth',
    'loginStaff',
    {
      'matricula': matricula,
      'password': password,
      'totpCode': totpCode,
    },
  );

  /// Começa a ativação da MFA do staff. Sem token: o staff prova matrícula,
  /// senha **e o código de ativação de uso único** (#48), emitido fora de banda
  /// por `bin/issue_staff_activation_code.dart`; a MFA é obrigatória, então não
  /// há login possível antes dela. Código errado, expirado ou já usado recebe a
  /// mesma recusa e conta como tentativa falha da conta.
  _i2.Future<_i33.TotpEnrollmentStart> beginStaffTotpEnrollment({
    required String matricula,
    required String password,
    required String activationCode,
  }) => caller.callServerEndpoint<_i33.TotpEnrollmentStart>(
    'auth',
    'beginStaffTotpEnrollment',
    {
      'matricula': matricula,
      'password': password,
      'activationCode': activationCode,
    },
  );

  /// Confirma a ativação da MFA do staff com o primeiro código do autenticador.
  _i2.Future<void> confirmStaffTotpEnrollment({
    required String matricula,
    required String password,
    required String activationCode,
    required String code,
  }) => caller.callServerEndpoint<void>(
    'auth',
    'confirmStaffTotpEnrollment',
    {
      'matricula': matricula,
      'password': password,
      'activationCode': activationCode,
      'code': code,
    },
  );

  /// Renova a sessão do ACS sem pedir senha nem TOTP (LGPD-RT06). Público por
  /// desenho: quem chama já perdeu o JWT de 15 min — o refresh token, opaco e de
  /// uso único, é a credencial. Toda recusa é a mesma `SessionExpiredException`.
  _i2.Future<_i32.DevelopmentLoginResult> refreshSession({
    required String refreshToken,
    required String deviceId,
  }) => caller.callServerEndpoint<_i32.DevelopmentLoginResult>(
    'auth',
    'refreshSession',
    {
      'refreshToken': refreshToken,
      'deviceId': deviceId,
    },
  );

  /// Encerra o turno: revoga a família inteira. Idempotente.
  _i2.Future<void> logout({required String refreshToken}) =>
      caller.callServerEndpoint<void>(
        'auth',
        'logout',
        {'refreshToken': refreshToken},
      );

  /// Começa a ativação da MFA do ACS (RF07). Sem token: o ACS prova matrícula e senha.
  _i2.Future<_i33.TotpEnrollmentStart> beginTotpEnrollment({
    required String matricula,
    required String password,
  }) => caller.callServerEndpoint<_i33.TotpEnrollmentStart>(
    'auth',
    'beginTotpEnrollment',
    {
      'matricula': matricula,
      'password': password,
    },
  );

  /// Confirma a ativação com o primeiro código do autenticador.
  _i2.Future<void> confirmTotpEnrollment({
    required String matricula,
    required String password,
    required String code,
  }) => caller.callServerEndpoint<void>(
    'auth',
    'confirmTotpEnrollment',
    {
      'matricula': matricula,
      'password': password,
      'code': code,
    },
  );

  /// Login do participante por credencial de dispositivo (RF24, C-05).
  ///
  /// Público por definição: quem chama ainda não tem sessão, e a credencial
  /// (deviceId + segredo liberado pelo PIN local) É a prova. O PIN nunca
  /// chega ao servidor. Emite o JWT de 1 h (`patientSessionLifetime`), como os
  /// outros caminhos do paciente, com o `device_id` da credencial.
  ///
  /// Toda recusa de credencial chega ao app como `DeviceCredentialException`,
  /// com a mensagem única do serviço: segredo errado, aparelho desconhecido,
  /// credencial revogada (C-12) e formato inválido são indistinguíveis para
  /// quem sonda. A exceção é única **de formato** também: um
  /// `deviceId`/`deviceSecret` fora do formato esperado recebe a mesma
  /// mensagem, antes de qualquer consulta. Falta de microárea é a exceção
  /// separada (`DeviceCredentialTerritoryException`), que não invalida a
  /// credencial.
  _i2.Future<_i32.DevelopmentLoginResult> loginDevice({
    required String deviceId,
    required String deviceSecret,
  }) => caller.callServerEndpoint<_i32.DevelopmentLoginResult>(
    'auth',
    'loginDevice',
    {
      'deviceId': deviceId,
      'deviceSecret': deviceSecret,
    },
  );

  /// Pedido do código de acesso (RF01, Futuro). Público por definição: quem
  /// chama ainda não tem sessão. A resposta é sempre a mesma — não revela se
  /// o CPF está cadastrado (ver `PasswordlessAuthService.requestOtp`).
  ///
  /// "Sempre a mesma" inclui a **segunda** chamada dentro do intervalo mínimo
  /// de 60 s: ela também é um 200 sem corpo, e **não** uma recusa. Um "aguarde
  /// um minuto" aqui seria alcançável só por quem já acertou CPF e nascimento,
  /// e o status da resposta passaria a ser o verificador do par — foi o
  /// defeito medido em 2026-09-19 (200, 400, 400 para o par cadastrado contra
  /// 200, 200, 200 para o não cadastrado), corrigido no serviço. O aviso de
  /// espera é do app, que é quem sabe quando pediu por último.
  ///
  /// O CPF é validado aqui, **antes** de virar hash: um número com dígito
  /// verificador errado é erro de digitação, e tratá-lo como "não encontrado"
  /// mandaria o paciente para a tela do código com um CPF que nunca vai casar.
  /// A recusa não distingue esse caso de nenhum outro para quem sonda, porque
  /// `Cpf.tryParse` devolve `null` sem dizer o motivo.
  ///
  /// Data de nascimento no futuro não é validada aqui de propósito: quem decide
  /// se a data confere com o cadastro é o serviço, e uma checagem de faixa
  /// étaria no endpoint seria mais um sinal distinguível.
  _i2.Future<void> requestOtp({
    required String cpf,
    required DateTime birthDate,
  }) => caller.callServerEndpoint<void>(
    'auth',
    'requestOtp',
    {
      'cpf': cpf,
      'birthDate': birthDate,
    },
  );

  /// Verificação do código, que emite a sessão do paciente (RF01).
  ///
  /// Público pelo mesmo motivo de [requestOtp] — é esta chamada que **emite** a
  /// sessão —, e o token sai com o papel `patient` e a microárea lida do
  /// cadastro pelo serviço, nunca de parâmetro.
  ///
  /// Toda recusa chega ao app como `OtpRequestException`, com a mensagem que o
  /// serviço escolheu: uma só, para não dizer se aquele CPF existe.
  ///
  /// Sem `SMS_GATEWAY` a chamada é recusada explicitamente, como [requestOtp]:
  /// o RF01 é Futuro, e construir o serviço sem gateway derrubava a requisição
  /// num `StateError` (500) — a sonda da revisão da C-05 viu esse defeito.
  _i2.Future<_i32.DevelopmentLoginResult> verifyOtp({
    required String cpf,
    required String code,
    String? deviceId,
  }) => caller.callServerEndpoint<_i32.DevelopmentLoginResult>(
    'auth',
    'verifyOtp',
    {
      'cpf': cpf,
      'code': code,
      'deviceId': deviceId,
    },
  );
}

/// Endpoint cujos métodos exigem credencial.
///
/// A existência desta classe é o que permite ao teste de postura
/// (`test/unit/endpoint_auth_posture_test.dart`) distinguir, no texto-fonte,
/// um endpoint autenticado de um público. `requireLogin` continua `false`: o
/// stack de autenticação do próprio Serverpod (`AuthenticationHandler`) não
/// está conectado neste projeto — a autenticação é feita à mão, com
/// `verifyToken`, e ligar a flag sem conectar o handler rejeitaria *todas* as
/// chamadas. O que muda aqui é a postura ficar declarada e verificável, que é
/// o que o achado F4 de spec/security_assessment.md pede.
/// {@category Endpoint}
abstract class EndpointAuthenticated extends _i1.EndpointRef {
  EndpointAuthenticated(_i1.EndpointCaller caller) : super(caller);
}

/// Aparelhos: do paciente para avisos segmentados (RF14, decisão §3.2), a
/// limpeza remota (#81) e o certificado de cliente MQTT do aparelho do ACS
/// (#94).
/// {@category Endpoint}
class EndpointDevices extends EndpointAuthenticated {
  EndpointDevices(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'devices';

  /// Assina o CSR do aparelho do ACS autenticado e devolve a folha de cliente
  /// MQTT (#94). O aparelho é o `deviceId` do token, nunca um parâmetro; o CN
  /// é a microárea da conta relida do banco. Regras de recusa em
  /// `DeviceCertificateService.issue`: papel/território/aparelho/CA ausente ou
  /// conta inativa → [AlertPermissionException]; aparelho com pedido de
  /// limpeza → [DeviceWipeRequiredException] (tipada, como no login); excesso
  /// de emissões ou microárea do token atrás da conta →
  /// [DeviceCertificateRetryLaterException] (transitória no app); CSR
  /// inválido, chave fora de EC P-256, CN divergente ou identificador fora do
  /// formato → [AlertValidationException].
  _i2.Future<_i34.DeviceCertificateIssueResult> issueCertificate({
    required String accessToken,
    required String csrPem,
  }) => caller.callServerEndpoint<_i34.DeviceCertificateIssueResult>(
    'devices',
    'issueCertificate',
    {
      'accessToken': accessToken,
      'csrPem': csrPem,
    },
  );

  /// Registra o token de push do aparelho do paciente autenticado. Só grava com
  /// o consentimento `segmentedPush` vigente; sem ele, [DataRightsException].
  _i2.Future<void> registerPushToken({
    required String accessToken,
    required String token,
    required String platform,
  }) => caller.callServerEndpoint<void>(
    'devices',
    'registerPushToken',
    {
      'accessToken': accessToken,
      'token': token,
      'platform': platform,
    },
  );

  /// O `orderId` do pedido de limpeza remota do aparelho, ou `null` (#81).
  /// Público: o aparelho cujo token foi revogado precisa perguntar. Não devolve
  /// identidade; só o id do pedido, que é um UUID aleatório.
  _i2.Future<String?> pendingWipe(String deviceId) =>
      caller.callServerEndpoint<String?>(
        'devices',
        'pendingWipe',
        {'deviceId': deviceId},
      );

  /// O aparelho confirma que apagou tudo (#81). Sem token e sem retorno: um par
  /// errado ou repetido se comporta igual (no-op), então não vira oráculo.
  _i2.Future<void> confirmWipe(
    String deviceId,
    String orderId,
  ) => caller.callServerEndpoint<void>(
    'devices',
    'confirmWipe',
    {
      'deviceId': deviceId,
      'orderId': orderId,
    },
  );
}

/// Sonda de saúde.
///
/// Preserva a forma do antigo `GET /health` — `{status, mqtt_connected,
/// db_connected}` — porque o `HEALTHCHECK` do Dockerfile e o runbook de
/// free-tier dependem dela.
///
/// Responde `ok` assim que o servidor está de pé, independentemente do estado
/// do broker e do banco: hosts free-tier hibernam, e um healthcheck que falha
/// junto com a dependência impede o host de acordar.
/// {@category Endpoint}
class EndpointHealth extends _i1.EndpointRef {
  EndpointHealth(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'health';

  _i2.Future<_i35.ServiceHealth> check() =>
      caller.callServerEndpoint<_i35.ServiceHealth>(
        'health',
        'check',
        {},
      );
}

/// Avisos comunitários do ACS (RF14, decisão §3.2).
/// {@category Endpoint}
class EndpointNotices extends EndpointAuthenticated {
  EndpointNotices(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'notices';

  /// Envia um aviso segmentado aos pacientes da microárea do ACS que
  /// consentiram com `segmentedPush`. A microárea vem do token, nunca de
  /// parâmetro. Auditoria: uma linha `community_notice` com quem enviou e a
  /// microárea; o texto do aviso nunca entra na trilha.
  _i2.Future<_i36.NoticeSendResult> sendSegmented({
    required String accessToken,
    required String title,
    required String message,
    required String audience,
  }) => caller.callServerEndpoint<_i36.NoticeSendResult>(
    'notices',
    'sendSegmented',
    {
      'accessToken': accessToken,
      'title': title,
      'message': message,
      'audience': audience,
    },
  );
}

/// Onboarding do paciente por convite do ACS (RF02) e captura de
/// consentimento por finalidade (LGPD-RF02). Ver decisão §2 de
/// docs/superpowers/specs/2026-09-16-decisoes-produto-pos-validacao.md.
///
/// Postura de autenticação **mista**, e é por isso que este endpoint não
/// estende `AuthenticatedEndpoint`: `generateEnrollmentToken` exige token de
/// ACS, mas `completeEnrollment` é público por desenho — quem o chama ainda
/// não tem sessão, e o convite de uso único é a credencial. Ver a allowlist
/// em `test/unit/endpoint_auth_posture_test.dart`.
/// {@category Endpoint}
class EndpointOnboarding extends _i1.EndpointRef {
  EndpointOnboarding(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'onboarding';

  /// Chamado pelo app do ACS. Exige sessão de ACS.
  ///
  /// Reemissão = recuperação de acesso (C-12, RF24): a geração abre a MESMA
  /// transação que revoga as credenciais de dispositivo vivas do titular e
  /// apaga os convites pendentes dele — mesmo arranjo de `completeEnrollment`.
  /// Nada disso acontece se o convite novo não for gravado.
  _i2.Future<_i37.EnrollmentTokenResult> generateEnrollmentToken({
    required String accessToken,
    required String patientId,
  }) => caller.callServerEndpoint<_i37.EnrollmentTokenResult>(
    'onboarding',
    'generateEnrollmentToken',
    {
      'accessToken': accessToken,
      'patientId': patientId,
    },
  );

  /// Chamado pelo app do paciente. Não exige sessão prévia — é a própria
  /// conclusão do onboarding que emite a primeira sessão.
  ///
  /// [deviceId]/[deviceSecret] são a credencial de dispositivo (C-05, RF24):
  /// o app sorteia os dois, protege o segredo com o PIN local e reapresenta
  /// o par em `auth.loginDevice` nos acessos seguintes. O `deviceId` precisa
  /// ser um UUID minúsculo de instalação (mesma regra do ACS, #94 C1) e o
  /// `deviceSecret` precisa ser base64url sem padding de 43 caracteres (32
  /// bytes) — é a entropia que sustenta o hash rápido do servidor. Fora dos
  /// formatos, a chamada é recusada antes de consumir o convite.
  _i2.Future<_i38.EnrollmentResult> completeEnrollment({
    required String token,
    required bool healthDataConsent,
    required bool remindersConsent,
    required bool pushConsent,
    required bool termsAccepted,
    required String deviceId,
    required String deviceSecret,
  }) => caller.callServerEndpoint<_i38.EnrollmentResult>(
    'onboarding',
    'completeEnrollment',
    {
      'token': token,
      'healthDataConsent': healthDataConsent,
      'remindersConsent': remindersConsent,
      'pushConsent': pushConsent,
      'termsAccepted': termsAccepted,
      'deviceId': deviceId,
      'deviceSecret': deviceSecret,
    },
  );
}

/// Diretório de pacientes da microárea do ACS.
///
/// Existe para a visita de rotina: o único produtor de alertas
/// (`alerts.createRedAlert`) publica só `riskLevel: 'red'` — emergência com
/// SAMU —, e sem esta lista não havia como o ACS escolher um paciente para
/// visitar fora do caminho reativo.
///
/// Serve também o próprio paciente: "Perfil clínico", "Meus Dados" e os
/// direitos do titular (LGPD-RF05/RF08) — sempre escopados pelo id do token.
/// {@category Endpoint}
class EndpointPatients extends EndpointAuthenticated {
  EndpointPatients(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'patients';

  _i2.Future<List<_i39.MicroAreaPatient>> listMicroArea({
    required String accessToken,
  }) => caller.callServerEndpoint<List<_i39.MicroAreaPatient>>(
    'patients',
    'listMicroArea',
    {'accessToken': accessToken},
  );

  /// Condições crônicas do próprio paciente autenticado — tela "Perfil
  /// clínico" do app. Chamado pelo app do paciente, nunca pelo do ACS (esse
  /// usa [listMicroArea]).
  _i2.Future<List<String>> myChronicConditions({required String accessToken}) =>
      caller.callServerEndpoint<List<String>>(
        'patients',
        'myChronicConditions',
        {'accessToken': accessToken},
      );

  /// Grava a lista de condições crônicas do próprio paciente autenticado,
  /// substituindo a anterior por inteiro (não é um merge).
  _i2.Future<void> updateChronicConditions({
    required String accessToken,
    required List<String> conditions,
  }) => caller.callServerEndpoint<void>(
    'patients',
    'updateChronicConditions',
    {
      'accessToken': accessToken,
      'conditions': conditions,
    },
  );

  /// Painel "Meus Dados" do próprio paciente autenticado (LGPD,
  /// spec/lgpd_design.md linhas 417/581-595): confirmação de existência de
  /// tratamento e acesso aos dados pessoais.
  _i2.Future<_i40.PatientDataOverview> myData({required String accessToken}) =>
      caller.callServerEndpoint<_i40.PatientDataOverview>(
        'patients',
        'myData',
        {'accessToken': accessToken},
      );

  /// Concede ou revoga, pelo próprio titular, uma finalidade opcional de
  /// consentimento (LGPD-RF05): uma linha nova em `consent_logs`, nunca a
  /// edição da anterior. `healthDataProcessing` volta como
  /// [DataRightsException] — retirá-lo passa pelo pedido de exclusão.
  _i2.Future<_i41.PatientConsentRecord> updateConsent({
    required String accessToken,
    required _i42.ConsentPurpose purpose,
    required bool granted,
  }) => caller.callServerEndpoint<_i41.PatientConsentRecord>(
    'patients',
    'updateConsent',
    {
      'accessToken': accessToken,
      'purpose': purpose,
      'granted': granted,
    },
  );

  /// Aceite do Termo de Uso e da Política de Privacidade vigentes (LGPD-RF18)
  /// por quem entrou por OTP sem passar pelo onboarding, ou aceitou uma versão
  /// anterior. Só paciente; grava uma linha assinada em `consent_logs` só se a
  /// versão vigente ainda não foi aceita — repetir devolve a existente.
  _i2.Future<_i41.PatientConsentRecord> acceptTermsOfUse({
    required String accessToken,
  }) => caller.callServerEndpoint<_i41.PatientConsentRecord>(
    'patients',
    'acceptTermsOfUse',
    {'accessToken': accessToken},
  );

  /// Se o paciente já aceitou o Termo de Uso e a Política de Privacidade da
  /// versão vigente (LGPD-RF18). O app consulta depois do login por OTP para
  /// decidir se mostra o convite ao aceite — um `bool`, sem ler o painel
  /// "Meus Dados". Não grava auditoria: devolve ao próprio titular um fato
  /// sobre o consentimento dele.
  _i2.Future<bool> hasAcceptedCurrentTerms({required String accessToken}) =>
      caller.callServerEndpoint<bool>(
        'patients',
        'hasAcceptedCurrentTerms',
        {'accessToken': accessToken},
      );

  /// Se a decisão mais recente do titular para [purpose] é `granted` — um
  /// `bool`, sem ler o painel "Meus Dados" e sem linha de auditoria de leitura.
  /// O app pergunta isto a cada login antes de pedir o token ao provedor de
  /// push (RF14).
  _i2.Future<bool> hasGrantedConsent({
    required String accessToken,
    required _i42.ConsentPurpose purpose,
  }) => caller.callServerEndpoint<bool>(
    'patients',
    'hasGrantedConsent',
    {
      'accessToken': accessToken,
      'purpose': purpose,
    },
  );

  /// Aviso de mudança dos termos ativo agora (LGPD-RF18, 15 dias de antecedência),
  /// ou `null`. Só paciente. Lê a agenda publicada em `terms_versions` e não grava
  /// linha de auditoria: nada do titular é lido nem gravado.
  _i2.Future<_i43.TermsChangeNotice?> termsChangeNotice({
    required String accessToken,
  }) => caller.callServerEndpoint<_i43.TermsChangeNotice?>(
    'patients',
    'termsChangeNotice',
    {'accessToken': accessToken},
  );

  /// Pedido de exclusão/anonimização dos próprios dados (LGPD-RF08).
  /// Idempotente enquanto houver um pedido de exclusão em aberto.
  _i2.Future<_i44.PatientDataSubjectRequestRecord> requestDataDeletion({
    required String accessToken,
  }) => caller.callServerEndpoint<_i44.PatientDataSubjectRequestRecord>(
    'patients',
    'requestDataDeletion',
    {'accessToken': accessToken},
  );

  /// Pedido de correção de um dado (LGPD-RF08). [details] é texto livre do
  /// titular, gravado cifrado; vazio ou acima de 500 caracteres volta como
  /// [DataRightsException].
  _i2.Future<_i44.PatientDataSubjectRequestRecord> requestDataCorrection({
    required String accessToken,
    required String details,
  }) => caller.callServerEndpoint<_i44.PatientDataSubjectRequestRecord>(
    'patients',
    'requestDataCorrection',
    {
      'accessToken': accessToken,
      'details': details,
    },
  );
}

/// Porta de entrada da telemetria que o app do ACS gerou offline (#83, PRD
/// §1.3).
/// {@category Endpoint}
class EndpointTelemetry extends EndpointAuthenticated {
  EndpointTelemetry(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'telemetry';

  /// Grava um lote de eventos do aparelho. Idempotente por `eventId`: o reenvio
  /// do mesmo lote (resposta perdida) devolve os mesmos aceitos sem duplicar
  /// linha. Só o ACS; o autor vem do token. Regras de recusa em
  /// `TelemetryService.ingestFromDevice`.
  ///
  /// Não grava linha de auditoria: é métrica operacional, não acesso a dado de
  /// titular, e o app chama a cada sincronização — o mesmo critério de
  /// `alerts.openForMicroArea`. O paciente só chega à tabela pseudonimizado.
  _i2.Future<_i45.TelemetryIngestResult> ingest({
    required String accessToken,
    required String deviceId,
    required DateTime sentAt,
    required List<_i46.TelemetryEventInput> events,
  }) => caller.callServerEndpoint<_i45.TelemetryIngestResult>(
    'telemetry',
    'ingest',
    {
      'accessToken': accessToken,
      'deviceId': deviceId,
      'sentAt': sentAt,
      'events': events,
    },
  );
}

/// Motor de triagem determinístico, inspirado no Protocolo de Manchester.
///
/// A mesma entrada produz sempre a mesma saída, sem modelo probabilístico e sem
/// campo editável: a classificação de risco não é alterável por intervenção
/// manual no fluxo de triagem (INV-02).
///
/// Passou a exigir `accessToken` e a gravar em `triage_sessions`: antes disso o
/// endpoint era uma função pura, respondia sem autenticação alguma, e o
/// resultado clínico era descartado — não havia prontuário, nem vínculo com o
/// paciente, nem auditoria da triagem (RF17).
/// {@category Endpoint}
class EndpointTriage extends EndpointAuthenticated {
  EndpointTriage(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'triage';

  _i2.Future<_i47.TriageResult> evaluate({
    required String accessToken,
    required bool chestPain,
    required bool difficultyBreathing,
    required bool fever,
    required bool persistentVomiting,
    required bool bleeding,
    required bool severeWeakness,
  }) => caller.callServerEndpoint<_i47.TriageResult>(
    'triage',
    'evaluate',
    {
      'accessToken': accessToken,
      'chestPain': chestPain,
      'difficultyBreathing': difficultyBreathing,
      'fever': fever,
      'persistentVomiting': persistentVomiting,
      'bleeding': bleeding,
      'severeWeakness': severeWeakness,
    },
  );
}

/// Contato da UBS do ACS (RF13).
/// {@category Endpoint}
class EndpointUbs extends EndpointAuthenticated {
  EndpointUbs(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'ubs';

  _i2.Future<_i48.UbsContact> myContact({required String accessToken}) =>
      caller.callServerEndpoint<_i48.UbsContact>(
        'ubs',
        'myContact',
        {'accessToken': accessToken},
      );
}

/// Sincronização das visitas domiciliares registradas offline.
///
/// É a contraparte da fila offline do app do ACS: o dispositivo grava a visita
/// localmente durante a visita (onde normalmente não há rede) e envia o lote
/// quando a conexão volta.
///
/// O lote inteiro roda em uma transação: ou todas as visitas são aplicadas, ou
/// nenhuma. Um resultado parcial deixaria o dispositivo sem saber o que
/// reenviar.
/// {@category Endpoint}
class EndpointVisits extends EndpointAuthenticated {
  EndpointVisits(_i1.EndpointCaller caller) : super(caller);

  @override
  String get name => 'visits';

  _i2.Future<List<_i49.VisitSyncResult>> sync({
    required String accessToken,
    required List<_i50.VisitSyncEntry> visits,
  }) => caller.callServerEndpoint<List<_i49.VisitSyncResult>>(
    'visits',
    'sync',
    {
      'accessToken': accessToken,
      'visits': visits,
    },
  );

  /// Resolução explícita de um conflito pelo autor (#79): compare-and-set
  /// sobre [expectedServerVersion], a versão do servidor que o aparelho viu no
  /// conflito. `visit.version` é ignorado. Ver
  /// `VisitSyncService.resolveConflict`. Mesma transação e mesma tradução de
  /// erros de [sync].
  _i2.Future<_i49.VisitSyncResult> resolveConflict({
    required String accessToken,
    required _i50.VisitSyncEntry visit,
    required int expectedServerVersion,
  }) => caller.callServerEndpoint<_i49.VisitSyncResult>(
    'visits',
    'resolveConflict',
    {
      'accessToken': accessToken,
      'visit': visit,
      'expectedServerVersion': expectedServerVersion,
    },
  );

  /// Envio das visitas LEGADAS do aparelho (autoria desconhecida, D4 do plano
  /// 2026-10-03): gravadas antes de existir dono por visita no banco local.
  ///
  /// A sessão do ACS é só o transporte — ver `VisitSyncService.syncLegacy`.
  /// Mesma transação por lote e mesma tradução de erros de [sync].
  _i2.Future<List<_i49.VisitSyncResult>> syncLegacy({
    required String accessToken,
    required String deviceId,
    required List<_i50.VisitSyncEntry> visits,
  }) => caller.callServerEndpoint<List<_i49.VisitSyncResult>>(
    'visits',
    'syncLegacy',
    {
      'accessToken': accessToken,
      'deviceId': deviceId,
      'visits': visits,
    },
  );

  /// Envio DIFERIDO (D7 do plano 2026-10-03): sobe as visitas pendentes de um
  /// ACS que pode já ter saído, autenticado pelo token de envio que o
  /// `auth.loginInstitutional` emitiu para ele neste aparelho — não pelo JWT.
  ///
  /// Público por desenho para o `authenticate(...)`: o token opaco É a
  /// credencial, e o único poder dele é este envio. O usuário resolvido é o
  /// DONO do token, com a microárea relida do banco agora, e o lote passa
  /// pelo MESMO `VisitSyncService.sync` do envio comum: autoria do dono,
  /// território atual do dono, `localId` de outro agente recusado. Toda recusa
  /// do token é a mesma `SessionExpiredException`, sem motivo e sem o token.
  ///
  /// No máximo `VisitSyncService.maxLegacyBatch` visitas por chamada, checado
  /// antes de qualquer acesso ao banco. Um evento `visit_deferred_sync` por
  /// lote gravado vai para `audit_logs`, com o dono e nada clínico.
  _i2.Future<List<_i49.VisitSyncResult>> syncDeferred({
    required String uploadToken,
    required String deviceId,
    required List<_i50.VisitSyncEntry> visits,
  }) => caller.callServerEndpoint<List<_i49.VisitSyncResult>>(
    'visits',
    'syncDeferred',
    {
      'uploadToken': uploadToken,
      'deviceId': deviceId,
      'visits': visits,
    },
  );

  /// Revoga o token de envio diferido (o app chama quando a fila do dono
  /// zera). Público pelo mesmo motivo de [syncDeferred]; idempotente, e um
  /// token desconhecido é ignorado em silêncio.
  _i2.Future<void> revokeUploadToken({required String uploadToken}) =>
      caller.callServerEndpoint<void>(
        'visits',
        'revokeUploadToken',
        {'uploadToken': uploadToken},
      );

  /// Sincronização central→dispositivo: visitas da microárea do ACS
  /// autenticado alteradas após `since`, para reconciliar um device que
  /// ficou offline ou foi reinstalado.
  _i2.Future<List<_i50.VisitSyncEntry>> pull({
    required String accessToken,
    required DateTime since,
  }) => caller.callServerEndpoint<List<_i50.VisitSyncEntry>>(
    'visits',
    'pull',
    {
      'accessToken': accessToken,
      'since': since,
    },
  );
}

class Client extends _i1.ServerpodClientShared {
  Client(
    String host, {
    dynamic securityContext,
    @Deprecated(
      'Use authKeyProvider instead. This will be removed in future releases.',
    )
    super.authenticationKeyManager,
    Duration? streamingConnectionTimeout,
    Duration? connectionTimeout,
    Function(
      _i1.MethodCallContext,
      Object,
      StackTrace,
    )?
    onFailedCall,
    Function(_i1.MethodCallContext)? onSucceededCall,
    bool? disconnectStreamsOnLostInternetConnection,
  }) : super(
         host,
         _i51.Protocol(),
         securityContext: securityContext,
         streamingConnectionTimeout: streamingConnectionTimeout,
         connectionTimeout: connectionTimeout,
         onFailedCall: onFailedCall,
         onSucceededCall: onSucceededCall,
         disconnectStreamsOnLostInternetConnection:
             disconnectStreamsOnLostInternetConnection,
       ) {
    admin = EndpointAdmin(this);
    alerts = EndpointAlerts(this);
    auth = EndpointAuth(this);
    devices = EndpointDevices(this);
    health = EndpointHealth(this);
    notices = EndpointNotices(this);
    onboarding = EndpointOnboarding(this);
    patients = EndpointPatients(this);
    telemetry = EndpointTelemetry(this);
    triage = EndpointTriage(this);
    ubs = EndpointUbs(this);
    visits = EndpointVisits(this);
  }

  late final EndpointAdmin admin;

  late final EndpointAlerts alerts;

  late final EndpointAuth auth;

  late final EndpointDevices devices;

  late final EndpointHealth health;

  late final EndpointNotices notices;

  late final EndpointOnboarding onboarding;

  late final EndpointPatients patients;

  late final EndpointTelemetry telemetry;

  late final EndpointTriage triage;

  late final EndpointUbs ubs;

  late final EndpointVisits visits;

  @override
  Map<String, _i1.EndpointRef> get endpointRefLookup => {
    'admin': admin,
    'alerts': alerts,
    'auth': auth,
    'devices': devices,
    'health': health,
    'notices': notices,
    'onboarding': onboarding,
    'patients': patients,
    'telemetry': telemetry,
    'triage': triage,
    'ubs': ubs,
    'visits': visits,
  };

  @override
  Map<String, _i1.ModuleEndpointCaller> get moduleLookup => {};
}
