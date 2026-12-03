# Auditoria de Dados e Conformidade LGPD - SinalACS

> **Escopo do piloto (2026-11-01):** a classificação abaixo continua válida. No piloto educativo ([`escopo_projeto.md`](escopo_projeto.md)), os campos ligados a `ubs` e à coordenação representam **grupos do piloto e preceptores**, não unidades de saúde; `users.cpfHash` não é preenchido no piloto (decisão aprovada P-10) — a coluna é **anulável desde a mudança C-05** (issue #128), e continua existindo só para o caminho legado do RF01 (Futuro).

## 1. Inventário de Dados e Classificação de Sensibilidade

A tabela abaixo consolida o mapeamento exaustivo de dados persistidos pelo backend do SinalACS, contemplando as tabelas de domínio do sistema, os modelos de transporte/persistência intermediária e as tabelas operacionais geradas pelo framework Serverpod. A classificação adota os parâmetros da LGPD (Lei nº 13.709/2018, Art. 5º, I e II), confrontando-os com as invariantes de negócio (INV-01 a INV-05) e os requisitos funcionais de privacidade (LGPD-RF01 a RF21).

| Tabela / Entidade | Coluna / Atributo | Tipo de Dado | Classificação LGPD | Tratamento Atual | Risco / Avaliação de Conformidade |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **users** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador técnico interno; sem vazamento direto isoladamente. |
| | `cpfHash` | `text` | Identificável / Pseudonimizado | Hash SHA-256 em texto plano | **Crítico:** O CPF possui espaço de busca restrito ($10^9$ combinações válidas); vulnerável a ataques de força bruta e rainbow tables se não utilizar salt/pepper secreto no backend. |
| | `name` | `text` | Identificável (PII Direto) | Texto claro | Necessário para identificação presencial pelo ACS no território; requer controle rigoroso de acesso e segregação estrita por microárea (INV-01). |
| | `birthDate` | `timestamp without time zone` | Identificável (PII Direto) | Timestamp exato | Permite reidentificação por cruzamento com bases cadastrais externas; avaliar truncamento para apenas data (`date`) ou idade calculada. |
| | `role` | `text` | Metadado Técnico | String (`PATIENT`, `ACS`, `ADMIN`) | Controle de perfil e permissões de acesso da aplicação (RBAC). |
| | `microAreaId` | `uuid` | Pseudonimizado / Territorial | Chave estrangeira (`micro_areas.id`) | Essencial para a aplicação da invariante de privacidade INV-01 (delimitação estrita de acesso por microárea). |
| | `createdAt` | `timestamp without time zone` | Metadado Técnico | Timestamp de criação | Registro temporal técnico de auditoria. |
| | `updatedAt` | `timestamp without time zone` | Metadado Técnico | Timestamp de modificação | Rastreabilidade do ciclo de vida cadastral. |
| **user_credentials** | `id` | `uuid` | Pseudonimizado | UUID da linha | — |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`), única | Uma credencial por usuário. |
| | `passwordHash` | `text` | **Crítico** — credencial | Argon2id, base64, 32 bytes | Nunca a senha. Verificado por `Argon2PasswordHasher`; o parâmetro `salt` viaja ao lado. |
| | `passwordSalt` | `text` | Crítico — credencial | Salt por credencial, base64, 16 bytes | Impede pré-computação entre credenciais. |
| | `memoryKb` / `iterations` / `parallelism` | `bigint` | Metadado Técnico | Parâmetros do Argon2id vigentes na gravação | Gravados junto do hash para que subir o custo não invalide credencial antiga. |
| | `failedAttempts` | `bigint` | Metadado de Segurança | Tentativas falhas desde o último sucesso | Base do bloqueio (achado F6). |
| | `lockedUntil` | `timestamp without time zone` | Metadado de Segurança | Fim do bloqueio; `NULL` = não bloqueado | — |
| | `lockStreak` | `bigint` | Metadado de Segurança | Rodadas de bloqueio seguidas, sem login válido no meio; zera no login válido | Base do bloqueio progressivo (15 min × 2^rodada, teto 24 h). |
| | `totpSecretEncrypted` | `text` | **Crítico** — segredo de autenticação | AES-256-GCM (`HealthCipherTotpVault`, mesma chave `HEALTH_DATA_ENCRYPTION_KEY` dos dados clínicos); `NULL` = sem MFA | Segredo TOTP da MFA do ACS (RF07). Nunca em claro: volta ao ACS uma única vez, na resposta de `auth.beginTotpEnrollment`. Perder a chave invalida também as MFAs (redefinição manual). |
| | `totpKeyVersion` | `bigint` | Metadado de Segurança | Versão da chave que cifrou o segredo | — |
| | `totpEnabledAt` | `timestamp without time zone` | Metadado de Segurança | Confirmação da ativação; `NULL` = ativação pendente (MFA ainda não vale) | — |
| | `totpLastStep` | `bigint` | Metadado de Segurança | Último passo de 30 s aceito | Barra o replay de um código já usado dentro da janela. |
| | `createdAt` / `updatedAt` | `timestamp without time zone` | Metadado Técnico | Timestamps | — |
| **otp_challenges** | `id` | `uuid` | Pseudonimizado | UUID da linha | — |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | — |
| | `codeHash` | `text` | Crítico — credencial | HMAC-SHA-256 do código, campo de domínio próprio | O código em claro nunca é persistido; existe só entre a geração e o envio. Usa o mesmo `CPF_HASH_PEPPER` de `users.cpfHash`, com separação de domínio (`sinalacs:otp:v1:`) — o parecer do §2.1 sobre SHA-256 sem salt **não** se aplica a este campo, pelo mesmo motivo que não se aplica ao CPF migrado: há segredo de servidor na chave. |
| | `attempts` | `bigint` | Metadado de Segurança | Verificações gastas neste desafio | Teto de 5: 6 dígitos são 10^6 combinações. |
| | `createdAt` / `expiresAt` / `consumedAt` | `timestamp without time zone` | Metadado Técnico | Janela de validade e consumo | TTL de 5 minutos; `consumedAt` marca uso único. |
| **enrollment_tokens** | `id` | `uuid` | Pseudonimizado | UUID da linha | — |
| | `tokenHash` | `text` | Crítico — credencial | SHA-256 do token, **sem pepper e sem domínio** (`OnboardingService._hash`) | O token em claro existe só entre a geração (devolvido ao ACS para virar QR Code) e a leitura pelo paciente, e nunca é persistido. A disciplina de persistência é a mesma de `users.cpfHash` — só o hash vai ao banco —, mas o **mecanismo não é**: ali é HMAC com `CPF_HASH_PEPPER` e domínio, aqui é SHA-256 nu. O parecer do §2.1 **não** se aplica, por um motivo diferente do `codeHash`: o token são 32 bytes de `Random.secure()`, então não há espaço de busca a enumerar (o CPF tem $10^9$). Registrado em 2026-09-19 para o inventário ficar exaustivo de fato — era a única tabela de domínio fora dele. |
| | `patientId` | `uuid` | Pseudonimizado | Chave estrangeira (`patients.id`) | Liga o convite ao paciente que ele ativa; o onboarding não cria identidade nova. |
| | `microAreaId` | `uuid` | Pseudonimizado / Territorial | Microárea do ACS que gerou o convite | É o território que a sessão emitida por `completeEnrollment` carrega — INV-01. |
| | `createdByAcsId` | `uuid` | Pseudonimizado | Chave estrangeira (`acs.id`) | Quem gerou o convite. O fluxo de onboarding **não** escreve em `audit_logs` (não chama `AuditTrail`): nem a emissão nem a conclusão do convite entram na cadeia — o que ele grava é `consent_logs`, assinado com o mesmo `AUDIT_CHAIN_SECRET` (`ConsentSignature`). |
| | `createdAt` / `expiresAt` / `consumedAt` | `timestamp without time zone` | Metadado Técnico / de Segurança | Janela de validade (15 min) e consumo atômico | `consumedAt` marca o uso único; o consumo é um `UPDATE` condicional no Postgres, não uma leitura seguida de escrita. Na **exclusão atendida (#42)**, os convites pendentes do titular são apagados na mesma transação da decisão — um convite vivo recriaria a credencial recém-revogada. A **reemissão (C-12, #133)** faz o mesmo: apaga os pendentes do titular na transação do convite novo, sob um advisory lock por titular que a serializa com a conclusão do onboarding. |
| **patient_device_credentials** | `id` | `uuid` | Pseudonimizado | UUID da linha | Identificador técnico da credencial; sem dado de pessoa. |
| | `patientId` | `uuid` | Pseudonimizado | Chave estrangeira (`patients.id`) | Liga a credencial ao **identificador pseudônimo** do participante (C-05, RF24) — o login do piloto não coleta CPF, telefone nem e-mail. |
| | `deviceId` | `text` | Pseudonimizado (identificador de aparelho) | UUID v4 minúsculo **de instalação**, sorteado pelo app na conclusão do convite; índice único | Identificador de instalação efêmero, nunca um identificador de hardware — a mesma recomendação de §2.4. Vai no `device_id` do JWT. |
| | `credentialHash` | `text` | Crítico — credencial | SHA-256 com domínio (`sinalacs-pdc-v1:`) do segredo de 32 bytes `Random.secure()` | O segredo em claro só existe no aparelho, **cifrado pelo envelope do PIN** (Argon2id + AES-GCM no Keystore; o PIN nunca chega ao servidor). Hash rápido de propósito: 256 bits de entropia não deixam espaço de busca a enumerar — mesmo parecer do `tokenHash` de `enrollment_tokens`. |
| | `createdAt` / `lastUsedAt` / `revokedAt` | `timestamp without time zone` | Metadado Técnico / de Segurança | `lastUsedAt` a cada `auth.loginDevice`; `revokedAt` = invalidação da credencial, gravada pela **exclusão atendida (#42)** e pela **reemissão de convite (C-12, #133)**, cada uma na mesma transação da decisão | `revokedAt = null` = credencial viva. A exclusão e a reemissão revogam as credenciais vivas do titular e apagam os convites pendentes (`enrollment_tokens`); `touchLastUsed` não ressuscita credencial revogada. O login de uma credencial revogada recebe a MESMA recusa das demais causas (indistinguível para quem sonda); o app do paciente descarta a cópia local nessa recusa. O JWT emitido antes da revogação continua valendo até expirar (máx. 1 h) — revogar o JWT é opcional no escopo da C-12. |
| **patients** | `id` | `uuid` | Pseudonimizado | UUID (vínculo 1:1 com `users.id`) | Identificador do paciente no domínio clínico; sem risco direto de identificação sem junção com a tabela `users`. Na **exclusão atendida (#42)**, a linha é anonimizada junto do `users` correspondente e as credenciais de dispositivo vivas do titular (`patient_device_credentials`) são revogadas, com os convites pendentes apagados, na mesma transação. |
| | `emergencyContact` | `text` (ciphertext) + `emergencyContactKeyVersion` (`bigint`) | Identificável (PII de Terceiro) | **Cifrado em repouso (AES-256-GCM, aplicação)** — ver §2.3 | **Atualizado (2026-10-07):** cifrado na borda do repositório ORM com o MESMO padrão de `chronicConditions` (par `emergencyContactEncrypted`/`emergencyContactKeyVersion`, migração `20261007153048060`); decifrado em memória apenas na leitura do painel "Meus Dados". A ausência de gestão documentada de consentimento do terceiro titular segue pendente. |
| | `isChronic` | `boolean` | Sensível (Saúde - Art. 5º, II) | Flag booleana | Sinaliza formalmente a existência de condição médica crônica. |
| | `chronicConditions` | `text` (ciphertext) + `chronicConditionsKeyVersion` (`bigint`) | Sensível (Saúde - Art. 5º, II) | **Cifrado em repouso (AES-256-GCM, aplicação)** — ver §2.3 | Lista de comorbidades (ex: diabetes, hipertensão) cifrada na borda do repositório ORM antes do INSERT (`HealthDataCipher`); atende INV-04/LGPD-RF09. Decifrado apenas em memória do processo do servidor ao ler. |
| | `lastLocationHash` | `text` | Pseudonimizado | Geohash (ex: 7 caracteres base32) | Não é irreversível: codifica latitude e longitude com resolução de ~150m; pode revelar o endereço residencial exato do paciente. |
| | `lastTriageAt` | `timestamp without time zone` | Sensível (Metadado Clínico) | Timestamp | Indica data/hora de eventos de triagem clínica recente. |
| **triage_sessions** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador sintético da sessão de triagem. |
| | `patientId` | `uuid` | Pseudonimizado | Chave estrangeira (`patients.id`) | Liga o histórico clínico diretamente ao perfil do paciente no território. |
| | `answers` | `text` (ciphertext) + `answersKeyVersion` (`bigint`) | Sensível (Saúde - Art. 5º, II) | **Cifrado em repouso (AES-256-GCM, aplicação)** — ver §2.3 | Contém sintomas declarados e relatos de dor, cifrados na borda do repositório ORM antes do INSERT; atende INV-04. |
| | `resultRiskEncrypted` + `resultRiskKeyVersion` | `text` (ciphertext) + `bigint` | Sensível (Saúde - Art. 5º, II) | **Cifrado em repouso (AES-256-GCM, aplicação)** — ver §2.3 | **Atualizado (2026-10-16, #75):** nome do `RiskLevel` com largura fixa (o tamanho do ciphertext não revela a classe), cifrado em `OrmTriageSessionStore` e decifrado só no histórico do "Meus Dados". `resultDisplay` deixou de existir: era o rótulo derivado do risco (minimização). |
| | `createdAt` | `timestamp without time zone` | Metadado Técnico | Timestamp | Marco temporal para aplicação da política de retenção legal de 5 anos (LGPD-RF07). |
| | `deviceId` | `text` | Identificador de Dispositivo | String de identificador de hardware | Se atrelado a identificadores fixos do sistema (IMEI, MAC, Android ID), caracteriza dado pessoal rastreável; requer pseudonimização com salt efêmero. |
| **triage_answer** *(DTO)* | `questionId`, `value`, `details` | `String` / Estrutura serializada | Sensível (Saúde - Art. 5º, II) | Payload unitário de resposta | Estrutura unitária persistida dentro do campo `triage_sessions.answers`. |
| **visits** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do registro de visita domiciliar. |
| | `patientId` | `uuid` | Pseudonimizado | Chave estrangeira (`patients.id`) | Identifica o titular do atendimento de saúde. |
| | `acsId` | `uuid` (anulável) | Pseudonimizado | Chave estrangeira (`acs.id`) | Identifica o profissional responsável pelo atendimento presencial. **Nulo só quando `authorship = legacyUnclaimed`** (visita legada de autoria desconhecida, `visits.syncLegacy`): nunca é preenchido com o ACS que apenas transportou a visita. |
| | `authorship` | `text` | Metadado Operacional | Enum textual (`acs`, `legacyUnclaimed`), default `acs` | Diz se a autoria da visita é conhecida. `legacyUnclaimed` marca visita gravada no aparelho antes de existir dono por visita (migração v7 do banco local do app). Não é dado do titular. |
| | `originDeviceId` | `text` (anulável) | Identificador de Dispositivo | Identificador da instalação do app (UUID aleatório gerado no aparelho, não IMEI/MAC/Android ID) | Preenchido só nas visitas legadas, para restringir o reenvio ao aparelho de origem. Identifica a instalação, não o titular; quem transportou o lote fica em `audit_logs` (`visit_legacy_sync`), sem conteúdo clínico. |
| | `scheduledAt` | `timestamp without time zone` | Metadado Operacional | Timestamp agendado | Data e horário previstos para o atendimento. |
| | `startedAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de início | Registro do início da intervenção no domicílio. |
| | `completedAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de conclusão | Registro da finalização da visita pelo ACS. |
| | `status` | `text` | Metadado Operacional | Enum textual (`SCHEDULED`, `IN_PROGRESS`, etc.) | Estado operacional do ciclo de vida da visita. |
| | `riskLevelBeforeEncrypted`/`riskLevelAfterEncrypted` + `*KeyVersion` | `text` (ciphertext) + `bigint` | Sensível (Saúde - Art. 5º, II) | **Cifrado em repouso (AES-256-GCM, aplicação)** — ver §2.3 | **Atualizado (2026-10-16, #75):** mesmo codec de largura fixa; o "depois" ausente também é cifrado, com o mesmo tamanho. Linha sem risco cifrado fica fora do `pull` e o reenvio dela recebe `rejected` — nunca um risco inventado. |
| | `notes` | `text` (ciphertext) + `notesKeyVersion` (`bigint`) | Sensível (Saúde - Art. 5º, II) | **Cifrado em repouso (AES-256-GCM, aplicação)** — ver §2.3 | Campo de anotações não estruturadas do ACS, cifrado na borda do repositório ORM antes do INSERT; risco de conter diagnósticos/relatos sobre terceiros permanece (é conteúdo livre), mas não mais como texto claro em repouso. |
| | `syncStatus` | `text` | Metadado Técnico | Enum textual (`PENDING`, `SYNCED`, `CONFLICT`) | Controle da máquina de estados (FSM) de sincronização offline-first. |
| | `localId` | `uuid` | Pseudonimizado | UUID gerado no SQLite do cliente | Chave de controle de concorrência e idempotência offline. |
| | `syncAt` | `timestamp without time zone` | Metadado Técnico | Timestamp de sincronização | Momento da persistência no banco central. |
| | `version` | `bigint` | Metadado Técnico | Inteiro incremental | Controle de concorrência otimista (OCC) para resolução de conflitos. |
| **alerts** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do alerta de emergência disparado. |
| | `patientId` | `uuid` | Pseudonimizado | Chave estrangeira (`patients.id`) | Identifica o paciente em risco clínico. |
| | `acsId` | `uuid` | Pseudonimizado | Chave estrangeira (`acs.id`) | Agente que confirmou ou assumiu o atendimento (nulo até o ACK). |
| | `microAreaId` | `uuid` | Pseudonimizado / Territorial | Chave estrangeira (`micro_areas.id`) | Delimita o escopo geográfico da rota de notificação MQTT. |
| | `triggeredAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de acionamento | Base para medição da métrica TMRAV (< 90 segundos). |
| | `receivedAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de entrega | Telemetria de entrega no dispositivo do agente comunitário. |
| | `respondedAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de ação | Telemetria de início de resposta do ACS. |
| | `acknowledgedAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de confirmação | Registro formal de visualização do alerta vermelho (garantia da INV-03). |
| | `resolvedAt` | `timestamp without time zone` | Metadado Operacional | Timestamp de conclusão | Conclusão do atendimento pelo ACS (#76); é o que o paciente vê como "Atendido" (RF05). Sem dado pessoal. |
| | `escalatedAt` | `timestamp without time zone` (anulável) | Metadado Operacional | Timestamp do escalonamento (relógio do servidor) | Quando a coordenação escalonou o vermelho vencido pelo backoffice (issue #44); nulo enquanto não escalonado. Escalonar não muda o `status` (o alerta segue `pending`). |
| | `escalatedBy` | `uuid` (anulável) | Pseudonimizado (dado pessoal do profissional) | Chave para `users.id` do staff (coordenador/administrador) que escalonou | Identifica o **profissional**, não o titular, como `decidedBy` de `data_subject_requests`; nunca vai para o payload MQTT do reforço nem para a resposta do RPC. Nulo enquanto não escalonado. |
| | `escalationReason` | `text` (anulável) | Metadado Operacional | Enum fechado `EscalationReason` (`noAckTimeout`, `acsUnreachable`, `patientRecontact`) | Motivo escolhido numa lista fechada, **sem texto livre**: não há campo em que o operador possa digitar dado do paciente. Nulo enquanto não escalonado. |
| | `riskLevel` | `text` | Sensível (Saúde - Art. 5º, II) | Enum textual (`VERMELHO`, `AMARELO`) | Grau de urgência do acionamento. **Decisão (2026-10-16, #75): permanece em texto plano** — só `red` é gravado (teste `INV-04 (#75)` em `test/unit/red_alert_discard_paths_test.dart`), e a coluna é usada nos predicados SQL de escalonamento, guarda do expurgo e indicadores (INV-03). Se alerta não vermelho passar a existir, cifrar. |
| | `locationHash` | `text` | Pseudonimizado | Geohash (ex: `'6gyf4bf'`) | Delimitação territorial codificada; requer validação de precisão para não fixar o endereço domiciliar exato. |
| | `status` | `text` | Metadado Operacional | Enum textual (`PENDING`, `ACKNOWLEDGED`, etc.) | Estado da máquina de alerta de urgência. |
| | `mqttTopic` | `text` | Metadado Técnico / Territorial | String (`/alerts/{micro_area_id}`) | Canal de mensageria; não deve conter identificadores diretos do paciente no caminho do tópico. |
| | `deviceId` | `text` | Identificador de Dispositivo | String de identificador do hardware | Rastreamento técnico da origem do botão de pânico. |
| | `retryCount` | `bigint` | Metadado Técnico | Inteiro incremental | Controle de resiliência e retentativas na entrega da mensagem. |
| | `version` | `bigint` | Metadado Técnico | Inteiro incremental | Controle de concorrência e idempotência. |
| **alert_deliveries** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador de entrega. |
| | `alertId` | `uuid` | Pseudonimizado | Chave estrangeira (`alerts.id`) | Referência ao alerta entregue. |
| | `acsId` | `uuid` | Pseudonimizado | Chave estrangeira (`acs.id`) | Agente que confirmou a leitura do alerta. |
| | `acknowledgedAt` | `timestamp without time zone` | Metadado Técnico / Legal | Timestamp de confirmação | Prova técnica de recebimento em cumprimento à invariante INV-03. |
| **alert_delivery_record** *(DTO)* | Payload de entrega | `class` Dart | Metadado Operacional / Trânsito | Estrutura de dados em memória | Objeto serializado para publicação MQTT; não deve ser despejado em logs de infraestrutura. |
| **alert_outbox_entry** *(Model/DB)* | `alertId`, `payload`, `status` | Vários | Sensível / Metadado Técnico | Registro transacional da outbox | Garante atomicidade transacional com o broker; o payload retém dados clínicos e geográficos do alerta até o despacho. |
| **alert_idempotency_keys** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do registro de controle de duplicação. |
| | `key` | `text` | Metadado Técnico | String única de idempotência | Previne múltiplos envios de alertas em rede instável; não deve concatenar PII. |
| | `alertId` | `uuid` | Pseudonimizado | Chave estrangeira (`alerts.id`) | Referência ao alerta vinculado. |
| | `locationHash` | `text` | Pseudonimizado | Geohash | Geohash associado à tentativa original. |
| | `createdAt` | `timestamp without time zone` | Metadado Técnico | Timestamp de expiração | Controle temporal da janela de deduplicação. |
| **consent_logs** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do log de consentimento (LGPD-RF04). |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | Identifica o titular do consentimento. |
| | `purpose` | `text` | Metadado Legal | String declarativa de finalidade | Registro da finalidade específica outorgada (LGPD-RF02). |
| | `action` | `text` | Metadado Legal | Enum textual (`GRANT`, `REVOKE`, etc.) | Ação exercida sobre o consentimento pelo titular. |
| | `version` | `text` | Metadado Legal | String de versão semântica | Versão dos termos aceita no momento da ação (LGPD-RT04). |
| | `timestamp` | `timestamp without time zone` | Metadado Legal | Timestamp de registro | Comprovação temporal imutável da manifestação de vontade. |
| | `ipHash` | `text` | Pseudonimizado | Marcador explícito de ausência (`nao-aplicavel-onboarding` / `nao-aplicavel-painel-titular`) | **Atualizado (2026-10-07):** `consent_logs` **nunca hasheou IP** — as linhas carregam marcadores de ausência via `signedConsentLog()`; a fragilidade do §2.1 não se aplica a esta tabela. |
| | `userAgent` | `text` | Metadado Técnico / Fingerprint | String de cabeçalho User-Agent | Auxilia na caracterização do dispositivo utilizado. |
| | `signature` | `text` | Metadado Legal / Prova Criptográfica | Assinatura digital/hash | Garantia de não repúdio e integridade do consentimento (LGPD-RT05). |
| **data_subject_requests** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do pedido do titular (LGPD-RF08). |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | Titular que fez o pedido — sempre o do token, nunca parâmetro (INV-05). |
| | `requestType` | `text` | Metadado de Conformidade | `deletion` \| `correction` | — |
| | `detailsEncrypted` / `detailsKeyVersion` | `text` / `bigint` | Potencialmente Sensível (texto livre do titular) | AES-256-GCM na aplicação, mesma `HEALTH_DATA_ENCRYPTION_KEY` do §2.3 | O pedido de correção é texto livre e pode citar condição de saúde; cifrado pelo mesmo motivo de `visits.notes`. Num pedido de exclusão guarda o JSON `null` cifrado. Nunca copiado para `audit_logs`. |
| | `status` | `text` | Metadado de Conformidade | `open` \| `inReview` \| `completed` \| `rejected` | `open` é escrito pelo titular; os demais pelo backoffice (coordenador da UBS ou admin, #42). `completed` e `rejected` são finais. |
| | `decidedAt` / `decidedBy` | `timestamp without time zone` / `uuid` | Metadado de Conformidade / Pseudonimizado | Instante da decisão e `users.id` do staff | Quem atendeu e quando; nulos enquanto o pedido está aberto. |
| | `resolutionEncrypted` / `resolutionKeyVersion` | `text` / `bigint` | Potencialmente Sensível (texto livre do analista) | AES-256-GCM na aplicação, mesma chave de `detailsEncrypted` | Nota de resposta ou motivo da recusa; o titular a vê em "Meus dados". Nunca vai para log nem para o payload de push. |
| | `createdAt` / `dueAt` | `timestamp without time zone` | Metadado de Conformidade | `dueAt` = `createdAt` + 15 dias | Prazo de resposta do Art. 18 (spec/lgpd_design.md, linhas 596-597). |
| **push_tokens** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador da linha do token de push (RF14). |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | Liga o aparelho ao titular; apagado quando o consentimento `segmentedPush` é revogado. |
| | `microAreaId` | `uuid` | Pseudonimizado | Copiado do token de acesso | Segmentação dos avisos por microárea. |
| | `token` | `text` | Identificador de aparelho | Emitido pelo FCM/APNs | Identifica um aparelho, não uma pessoa; junto de `userId` liga os dois. Índice único: o mesmo token nunca tem dois donos. No máximo 10 linhas por titular (`maxPushTokensPerUser`). |
| | `platform` | `text` | Metadado Técnico | `android` \| `ios` | Escolhe o provedor do envio. |
| | `createdAt` / `updatedAt` | `timestamp without time zone` | Metadado Técnico | Relógio do servidor | Primeiro registro e última confirmação do token. |
| | (`audit_logs`) | — | Metadado Técnico | `resourceType = push_token` | Só a troca de dono de um token de push: uma linha com o `userId` do novo dono (`result = granted`) e outra com o do dono anterior (`result = lost`), para quem perdeu o vínculo sem agir também ter rastro. **Atenção à leitura:** na linha `lost`, `userId` é o titular **afetado**, não o autor da ação (quem agiu foi o novo dono); um relatório "o que o titular X fez" precisa excluir `result = lost`. As duas linhas gravadas no mesmo instante ligam os dois titulares como donos do mesmo aparelho. Sem consentimento, o registro recusado também apaga o vínculo do dono anterior e **não** grava rastro (lacuna conhecida). O token nunca é gravado na trilha. |
| | (`audit_logs`) | — | Metadado Técnico | `resourceType = community_notice` | Uma linha por aviso comunitário: `userId` pode ser ACS, coordenador ou admin; `resourceId` = a microárea (envio imediato do ACS) **ou** o id do aviso agendado (#46). `result` = `granted` (algum aparelho aceitou), `not_delivered` (nenhum aceitou), `unknown` (o relé não respondeu a tempo) ou `no_recipients`, além de `scheduled` e `cancelled` (agendar/cancelar), `failed` (o disparo agendado falhou), `unknown_after_restart` (aviso preso em `sending` que a varredura de partida levou a `unknown`; `userId` = quem agendou) e as negações `denied_role` / `denied_territory`. O texto do aviso nunca é gravado. |
| **scheduled_notices** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do aviso agendado (#46); é o `resourceId` das linhas `community_notice` do aviso agendado. |
| | `createdBy` | `uuid` | Pseudonimizado | `users.id` do staff (coordenador ou admin) que agendou | Identificador do staff, não de paciente. O backoffice o traduz em matrícula. |
| | `microAreaId` | `uuid` | Pseudonimizado / Territorial | Chave estrangeira (`micro_areas.id`) | Destino do aviso; o coordenador só agenda para microárea da própria UBS. |
| | `audience` | `text` | Metadado Técnico | `everyone` \| `chronic` (público do envio) | Escolhe o filtro de destinatários; não identifica ninguém. |
| | `title` / `message` | `text` | Identificável (Funcional) — texto livre do staff | Texto digitado pelo staff, **sem dado de paciente** por desenho | Fica em claro no banco até o disparo e depois dele, sem prazo de retenção definido (aberto com o encarregado, `PROGRESS.md` #46). O histórico do backoffice devolve só o título, nunca `message`; a trilha `audit_logs` nunca recebe nenhum dos dois. Risco: o staff pode digitar dado pessoal no texto livre. |
| | `scheduledFor` | `timestamp without time zone` | Metadado Técnico | UTC | Horário do disparo (mínimo 1 minuto à frente na criação). |
| | `status` | `text` | Metadado Técnico | `pending` \| `sending` \| `sent` \| `failed` \| `unknown` \| `cancelled` | Ciclo do disparo; `sending` -> `unknown` na varredura de partida, nunca de volta a `pending`. |
| | `recipients` / `accepted` | `bigint` (anuláveis) | Metadado Técnico | Contagens | Quantos aparelhos eram alvo e quantos o provedor aceitou; sem identificar titular. |
| | `failureReason` | `text` (anulável) | Metadado Técnico | Motivo fixo ou mensagem tipada da falha de entrega | Nunca contém o texto do aviso nem token de aparelho. |
| | `createdAt` / `sentAt` | `timestamp without time zone` | Metadado Técnico | UTC | Criação e fim do envio. |
| **terms_versions** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador da versão dos termos (#46); é o `resourceId` das linhas `terms_version` de `audit_logs`. |
| | `version` / `summary` | `text` | Público | Número da versão e resumo da mudança (até 280 caracteres) | Informação pública: é o que o app do paciente mostra no aviso de mudança. O **texto jurídico** completo não fica no banco (vive no app). |
| | `effectiveFrom` | `timestamp without time zone` | Público | UTC; publicação exige pelo menos 15 dias de antecedência | Data de vigência anunciada. A publicação só anuncia: a troca de `consentPolicyVersion` e `legalDocumentsVersion` é manual. |
| | `createdBy` / `createdAt` | `uuid` / `timestamp without time zone` | Pseudonimizado / Metadado Técnico | `users.id` do admin que rascunhou; UTC | Identificador de staff. |
| | `legallyReviewedAt` / `legallyReviewedBy` | `timestamp without time zone` / `uuid` | Metadado de Conformidade / Pseudonimizado | Instante e `users.id` do admin que registrou a revisão jurídica | Nunca sobrescritos; sem revisão a publicação é recusada. |
| | `publishedAt` / `publishedBy` | `timestamp without time zone` / `uuid` | Metadado de Conformidade / Pseudonimizado | Instante e `users.id` do admin que publicou | A publicada de maior `publishedAt` com vigência futura é a agenda ativa. |
| | (`audit_logs`) | — | Metadado Técnico | `resourceType = terms_version` | `drafted`, `reviewed`, `published`, leitura da listagem (`granted`) e as negações `denied_role`, `denied_not_reviewed` e `denied_notice_period`; `userId` = o admin. O resumo nunca é gravado na trilha. |
| **audit_logs** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do registro de auditoria (LGPD-RF11). |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | Identifica o operador que executou a ação auditada. |
| | `actionType` | `text` | Metadado Técnico | Enum textual (`READ`, `WRITE`, `DELETE`, etc.) | Operação registrada. |
| | `resourceType` | `text` | Metadado Técnico | String de recurso | Entidade ou endpoint manipulado. |
| | `resourceId` | `uuid` | Pseudonimizado | Identificador do recurso | ID do registro visualizado ou modificado. |
| | `timestamp` | `timestamp without time zone` | Metadado Legal / Técnico | Timestamp do evento | Linha temporal imutável de acesso. |
| | `ipHash` | `text` | Pseudonimizado | **HMAC-SHA-256 com chave rotativa diária** (`RotatingIpHasher`) | **Atualizado (2026-10-07):** o SHA-256 puro foi substituído — sem o segredo não há pré-computação; ver §2.1/§2.6. |
| | `result` | `text` | Metadado Técnico | Enum textual (`SUCCESS`, `FAILURE`, `DENIED`) | Desfecho da tentativa de acesso. |
| **audit_exports** | `id` | `uuid` | Pseudonimizado | UUID v4; é o `resourceId` do evento `export` em `audit_logs` (dentro do HMAC) | Único elo entre a cadeia e o detalhe da exportação. |
| | `requestedBy` | `uuid` | Pseudonimizado | `users.id` do admin que exportou | Identifica o operador; o detalhe da exportação fica fora da cadeia. |
| | `requestedAt` | `timestamp without time zone` | Metadado Legal / Técnico | UTC | Índice `audit_exports_requested_at_idx`, sem medição de uso. |
| | `filtersJson` | `text` | Identificável (Funcional) — possível | JSON só com as chaves do filtro (D1), nunca linhas | `search`/`actorEnrollmentId` digitados pelo admin podem ser uma matrícula (dado pessoal funcional do staff/ACS); não ecoar em log. |
| | `format` | `text` | Metadado Técnico | `csv` | — |
| | `rowCount` | `bigint` | Metadado Técnico | Contagem | Volume exportado. |
| | `firstSequence` / `lastSequence` | `bigint` (anuláveis) | Metadado Técnico | Intervalo de `sequence` | Nulos em exportação vazia. |
| | `contentSha256` | `text` | Metadado Técnico | SHA-256 do CSV entregue | Permite provar o conteúdo sem guardá-lo; não reverte ao CSV. |
| | `chainState` | `text` | Metadado Técnico | Estado da cadeia na verificação fresca da exportação (`verified`/`broken`/`unavailable`/`inconclusive`) | Atesta a cadeia no instante da verificação, não do commit. Tabela **fora** da cadeia: edição direta não é detectada. Retenção sem política definida (aberta com o encarregado). |
| **audit_chain_checkpoints** | `id` | `uuid` | Metadado Técnico | UUID v4 | — |
| | `sequence` | `bigint` | Metadado Técnico | Índice único; cauda da cadeia no momento da verificação `verified` | Âncora contra truncamento de cauda (D4). |
| | `entryHash` | `text` | Metadado Técnico | `entryHash` da linha da cauda | Não é PII; só serve a quem tem o segredo. Nunca vai ao cliente. |
| | `signature` | `text` | Metadado Técnico | HMAC-SHA-256 (`AUDIT_CHAIN_SECRET`, domínio `checkpoint`) | Assinatura inválida ⇒ `inconclusive`. Sem poda: ~1 linha/min/processo; só os 100 mais recentes são conferidos. |
| | `createdAt` | `timestamp without time zone` | Metadado Técnico | UTC | — |
| **acs** | `id` | `uuid` | Pseudonimizado | UUID (vínculo com `users.id`) | Identificador de cadastro funcional do agente de saúde. |
| | `enrollmentId` | `text` | Identificável (Funcional) | Matrícula funcional em texto claro | Identificador de agente público; passível de correlação direta com portais municipais de transparência. |
| | `ubsId` | `uuid` | Pseudonimizado / Organizacional | Chave estrangeira (`ubs.id`) | Lotação institucional do profissional de saúde. |
| | `active` | `boolean` | Metadado Operacional | Booleano | Status funcional de permissão de acesso ao sistema. |
| | `lastSyncAt` | `timestamp without time zone` | Metadado Técnico | Timestamp | Última sincronização do app do ACS com o backend. |
| **staff_accounts** | `id` | `uuid` | Pseudonimizado | UUID (vínculo com `users.id`) | Identificador de cadastro da conta de staff do backoffice (coordenador ou administrador); o papel mora em `users.role`, a credencial em `user_credentials`. |
| | `enrollmentId` | `text` | Identificável (Funcional) — baixa sensibilidade | Matrícula funcional em texto claro, índice único | Identificador funcional do staff, usado no login do backoffice; mesma ressalva de correlação de `acs.enrollmentId`. |
| | `active` | `boolean` | Metadado Operacional | Booleano | Status funcional de permissão de acesso ao backoffice. |
| | `ubsId` | `uuid` | Pseudonimizado / Organizacional | UUID, nulo para administrador | UBS do coordenador (issue #40): delimita o que ele lê no backoffice. Coordenador sem UBS é recusado. |
| | `activationCodeHash` | `text` | Segredo Derivado (Alta sensibilidade) | SHA-256 do código de ativação (130 bits), nunca o código | Ativação da MFA do staff (issue #48). Apagado quando a MFA é ativada; o código em claro só existe na saída da CLI do operador. |
| | `activationCodeExpiresAt` | `timestamp` | Metadado Operacional | UTC, 24 h por padrão | Validade do código de ativação; apagado junto com o hash. |
| | `activationCodeIssuedBy` | `text` | Identificável (Funcional) — baixa sensibilidade | Texto livre informado ao emitir (`--issued-by`) | Quem emitiu o último código; fica depois do consumo, como registro de emissão (não está em `audit_logs`). |
| | `activationCodeIssuedAt` | `timestamp` | Metadado Operacional | UTC | Quando o último código foi emitido; fica depois do consumo. |
| **micro_areas** | `id` | `uuid` | Pseudonimizado / Territorial | UUID v4 (`gen_random_uuid()`) | Identificador do território sanitário de cobertura. |
| | `name` | `text` | Dado Institucional / Organizacional | String | Nome ou código descritivo da microárea na UBS. |
| | `ubsId` | `uuid` | Pseudonimizado / Organizacional | Chave estrangeira (`ubs.id`) | Vinculação com a Unidade Básica de Saúde gestora. |
| | `geoJsonBoundary` | `text` | Dado Territorial / Cartográfico | String GeoJSON | Delimitação dos polígonos geográficos da microárea sanitária. |
| **ubs** | `id` | `uuid` | Pseudonimizado / Organizacional | UUID v4 (`gen_random_uuid()`) | Identificador da unidade de saúde. |
| | `name` | `text` | Dado Institucional Público | String | Razão social ou denominação do posto de atendimento. |
| | `address` | `text` | Dado Institucional Público | String de endereço | Endereço físico do equipamento de saúde pública. |
| | `city` | `text` | Dado Territorial Público | String de município | Município de lotação da UBS. |
| | `state` | `text` | Dado Territorial Público | String UF | Estado da federação de lotação da UBS. |
| | `contactPhone` | `text` (nullable) | Dado da unidade (não pessoal) | Telefone para escalonamento (RF13) | Nullable: sem telefone, o app avisa e não liga. Entregue ao ACS por `ubs.myContact`. |
| **acs_refresh_tokens** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador da linha do refresh token do ACS (LGPD-RT06). |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | Identificador pessoal do ACS, pseudonimizado por UUID; liga o token ao agente. |
| | `familyId` | `uuid` | Metadado Técnico | UUID de todos os tokens nascidos do mesmo login por senha+TOTP | Permite revogar a família inteira na reutilização. |
| | `tokenHash` | `text` | **Crítico** — credencial | SHA-256 em hex do token; o token em claro nunca é persistido | Hash não reversível. O token são 256 bits aleatórios, então não há espaço de busca a enumerar (o parecer do §2.1 não se aplica). Índice único. |
| | `deviceId` | `text` | Identificador de aparelho | Texto informado pelo app | Mesma classificação do §2.4; token apresentado por outro aparelho revoga a família. |
| | `issuedAt` / `idleExpiresAt` / `absoluteExpiresAt` | `timestamp without time zone` | Metadado Técnico | Datas de emissão e de expiração (ociosa e teto do turno) | Sem dado de saúde. |
| | `rotatedAt` / `revokedAt` | `timestamp without time zone` | Metadado Técnico | `null` até a rotação ou a revogação | Rastreabilidade do ciclo de vida; sem dado de saúde. |
| **acs_upload_tokens** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador da linha do token de envio diferido do ACS (D7 do plano 2026-10-03). |
| | `userId` | `uuid` | Pseudonimizado | Chave estrangeira (`users.id`) | Identificador pessoal do ACS, pseudonimizado por UUID; é o **autor** gravado nas visitas enviadas por `visits.syncDeferred`. |
| | `tokenHash` | `text` | **Crítico** — credencial | SHA-256 em hex do token; o token em claro nunca é persistido nem auditado | Mesma classificação de `acs_refresh_tokens.tokenHash`: 256 bits aleatórios, sem espaço de busca a enumerar. Índice único. Escopo único (só o envio de visitas e a própria revogação; não lê dado algum). |
| | `deviceId` | `text` | Identificador de aparelho | Texto informado pelo app | Mesma classificação do §2.4; token apresentado por outro aparelho é recusado e revogado. Um vigente por (`userId`, `deviceId`): novo login no mesmo aparelho revoga o anterior. |
| | `issuedAt` / `expiresAt` | `timestamp without time zone` | Metadado Técnico | Emissão e teto fixo de 7 dias | Sem dado de saúde. O login poda os vencidos do próprio usuário; não há limpeza periódica da tabela. |
| | `revokedAt` | `timestamp without time zone` | Metadado Técnico | `null` até a revogação | Preenchido pelo app (`visits.revokeUploadToken`, quando a fila do dono zera), por novo login no mesmo aparelho, por aparelho divergente ou por conta inativa/sem microárea. Sem dado de saúde. |
| **device_wipe_orders** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Identificador do pedido de limpeza remota do aparelho (#81). |
| | `deviceId` | `text` | Identificador de aparelho | Id da instalação do app (UUID aleatório), **pseudonimizado**, não atestação de hardware | Mesma classificação do §2.4. Índice único: um pedido por id, e o app troca o id ao limpar, então o antigo nunca volta. Retido como evidência de auditoria do pedido; não há expurgo. |
| | `targetUserId` / `requestedBy` | `uuid` | Pseudonimizado | UUID do ACS alvo e do operador do backoffice que pediu | Sem dado de saúde; liga o pedido às contas. |
| | `reason` | `text` | Metadado Técnico | Enum `DeviceWipeReason`: `lost`, `stolen`, `replaced` | Conjunto fechado; sem texto livre. |
| | `requestedAt` / `deliveredAt` / `confirmedAt` | `timestamp without time zone` | Metadado Técnico | Pedido, 1ª entrega ao aparelho e confirmação do aparelho | `deliveredAt`/`confirmedAt` são afirmações do aparelho (`devices.pendingWipe`/`confirmWipe` são públicos), não prova de que apagou. |
| **device_certificates** | `id` | `uuid` | Pseudonimizado | UUID v4 (`gen_random_uuid()`) | Linha do certificado de cliente MQTT de um aparelho do ACS (#94). Só identificadores técnicos; o certificado em si não é guardado. |
| | `userId` | `uuid` | Dado de profissional (Pseudonimizado) | UUID do ACS da sessão que pediu a emissão (FK `users`) | É o profissional, nunca um titular. Mesma classificação de `audit_logs.userId`. |
| | `deviceId` | `text` | Identificador de aparelho | `deviceId` do token (UUID aleatório da instalação), nunca parâmetro | Mesma classificação do §2.4. |
| | `microAreaId` | `uuid` | Metadado Técnico | Microárea do token na emissão; é o CN da folha | Território, não pessoa. |
| | `serial` / `fingerprintSha256` | `text` | Metadado Técnico | Serial de 128 bits com os bits de versão/variante de UUID v4 fixos (122 aleatórios), hex minúsculo, índice único e SHA-256 do DER da folha | Sem dado pessoal; a serial vai para a CRL e para `audit_logs.resourceId` (`device_cert_*`). |
| | `notBefore` / `notAfter` / `issuedAt` / `revokedAt` | `timestamp without time zone` | Metadado Técnico | Validade (`DEVICE_CERT_DAYS`), emissão e revogação | **Retenção: até `notAfter` + 30 dias** (a CRL só lista as não vencidas). O expurgo não existe ainda (`PROGRESS.md`, #94). |
| | `revocationReason` | `text` | Metadado Técnico | Enum `DeviceCertRevocationReason`: `wipe`, `deactivated`, `microAreaChanged`, `renewed` | Conjunto fechado; sem texto livre. |
| **device_crl_counters** | `id` / `lastNumber` | `bigint` | Metadado Técnico | Uma linha (`id = 1`); último `CRL Number` publicado, começando em 1000 | Sem dado pessoal (#94). |
| **telemetry_events** | `id` | `bigint` | Metadado Técnico | Sequência do Serverpod | Ordem de inserção; o relatório de métricas (#83) ordena por ela. Tabela só de anexo, sem `relation` para `alerts` nem `users`. |
| | `eventId` | `uuid` | Metadado Técnico | UUID do evento, índice único | Idempotência do reenvio. Eventos do backend usam UUID v5 determinístico; não identifica pessoa. |
| | `eventName` / `schemaVersion` / `source` | `text` / `integer` / `text` | Metadado Técnico | Nome (domínio fechado), versão do esquema e `backend`/`acsApp` | Sem dado pessoal. |
| | `occurredAt` / `receivedAt` / `clockSkewMs` | `timestamp` / `timestamp` / `bigint` | Metadado Técnico | UTC; `receivedAt` do servidor; desvio de relógio só em evento do app | `receivedAt` é a base da retenção (365 dias, `RETENTION_TELEMETRY_DAYS`). O desvio (`receivedAt − sentAt` do lote) é medido e usado para corrigir o `occurredAt` na mediana alerta→visita (H1). |
| | `actorId` | `uuid` | Dado de profissional (Pseudonimizado) | UUID cru do ACS, vindo do token e nunca do cliente | Mesma classificação de `audit_logs.userId`; permite "visitas por ACS/dia". Só de ACS, nunca de paciente. |
| | `devicePseudonym` | `text` | Pseudonimizado | HMAC-SHA-256 (`TELEMETRY_PSEUDONYM_KEY`, domínio `device`) do id da instalação, calculado no servidor | O id cru não é gravado. Rotacionar a chave exige `DELETE FROM telemetry_events` (ou esperar os 365 dias com a chave antiga): a exclusão do titular apaga pelo pseudônimo da chave vigente, então eventos antigos do paciente sobrevivem à rotação. |
| | `patientPseudonym` | `text` | Dado Pessoal Pseudonimizado | HMAC-SHA-256 (`TELEMETRY_PSEUDONYM_KEY`, domínio `patient`) do UUID do paciente, no servidor | Reidentificável por quem tem a chave e a base de pacientes; por isso é dado pessoal (LGPD Art. 12, §2º) e sai junto no atendimento de pedido do titular. Nunca o UUID cru. |
| | `alertId` | `uuid` | Pseudonimizado | UUID do alerta, sem FK | Junção com `alerts` para latência; sobrevive ao expurgo do alerta como identificador órfão. |
| | `appVersion` | `text` | Metadado Técnico | Versão do app ou do servidor | — |
| | `payload` | `text` | Metadado Técnico (sem PII por esquema fechado) | JSON validado por evento; chave desconhecida, tipo errado ou valor fora do domínio recusa o evento; `patient_id` cru é removido antes de gravar | Sem nome, CPF, contato, nota, risco clínico de visita nem UUID de paciente. `risk_level` só no `alert_triggered`, igual a `alerts.riskLevel` (exceção do PRD). |
| **micro_area_cache** (local, aparelho do ACS, sob SQLCipher) | `patient_id` | `text` | Pseudonimizado | UUID do paciente | Chave da linha. Cache RF08 (`spec/lgpd_design.md` §5.11); só no aparelho, nunca enviado. |
| | `name` | `text` | Identificável Pessoal | Nome do paciente em texto claro **dentro** da base SQLCipher | Mesma classificação de `patients.name`; no aparelho, sob SQLCipher (INV-04). Validade de 72 h, por dono. |
| | `is_chronic` | `integer` | Dado Sensível de Saúde (derivado) | 0/1 | Mesma classificação de `patients.isChronic`. |
| | `chronic_conditions` | `text` | **Dado Sensível de Saúde** | Lista JSON de condições crônicas | Mesma classificação de `patients.chronicConditions`; no aparelho, sob SQLCipher. |
| **micro_area_cache_meta** (local, aparelho do ACS, sob SQLCipher) | `owner` / `fetched_at` | `text` | Metadado Técnico | Linhas `key`/`value`: dono (`userId\|microAreaId`) e data do download | Decide a quem o cache serve e quando vence. Não identifica titular. |
| **serverpod_query_log** | `query` | `text` | **Risco Crítico de Fuga Indireta** | Texto SQL completo de queries lentas/falhas | **Atualizado (2026-10-07):** crítico hoje só para `users.name` (texto claro). `emergencyContact` juntou-se aos campos cifrados (§2.3, migração `20261007153048060`); `chronicConditions`/`answers`/`notes`/`emergencyContact` são cifrados na aplicação **antes** de a query ser montada, então o valor que chegaria a esta tabela — se o log for reativado — já é ciphertext (ver §3.2.2). |
| | Demais colunas | Vários | Metadados de Sistema | Timestamps, durações e IDs numéricos | Métricas de telemetria e depuração de queries do banco de dados. |
| **serverpod_message_log** | `error` / `stackTrace` | `text` | Risco Moderado de Vazamento | Dump de exceções não tratadas | Risco de exposição de payloads RPC contendo dados clínicos sensíveis ou identificadores em stacktraces não sanitizados. |
| | Demais colunas | Vários | Metadados Operacionais | Nomes de métodos RPC, durações e flags | Rastreabilidade de chamadas da API interna. |
| **serverpod_session_log** | `authenticatedUserId` / `userId` | `bigint` / `text` | Pseudonimizado / Técnico | Identificadores de sessão Serverpod | Rastreamento técnico da sessão HTTP/RPC. |
| | Demais colunas | Vários | Metadados de Diagnóstico | Timestamps, contadores de queries e status de erro | Métricas técnicas de desempenho do servidor. |
| **serverpod_cloud_storage*** | Todas as colunas | `bytea`, `text`, etc. | Infraestrutura Interna | Tabelas de blobs e uploads do Serverpod | Devem ser mantidas com permissões estritas para evitar persistência indevida de dados não estruturados de pacientes. |
| **serverpod_health_*** / **future_call** / **migrations** | Todas as colunas | Vários | Metadados de Infraestrutura | Métricas de CPU/memória, controle de jobs e migrações | Neutro sob a ótica de privacidade de titulares de dados pessoais. |

## 2. Avaliação de Mecanismos Criptográficos e Pseudonimização

A análise técnica do schema e da base de código do backend (`backend/sinalacs_server`) aponta discrepâncias críticas entre os requisitos de segurança formalizados na especificação do sistema (`spec/PRD_system.md` e `spec/lgpd_design.md`) e a implementação concreta persistida nas migrações do PostgreSQL. Em diversos pontos, mecanismos de mascaramento tratam dados identificáveis e de saúde sob pseudonimização frágil ou texto claro.

---

### 2.1. Análise de Entropia e Fragilidades de Hashing

A inspeção estática demonstrou que o backend não calcula hashes criptográficos; ele se limita a persistir strings pré-calculadas fornecidas pelos clientes via RPC ou scripts de seed. Isso transfere o risco para os nós de borda e expõe campos críticos a ataques de força bruta e tabelas de busca pré-computadas (*rainbow tables*).

#### Fragilidade Estrutural em `users.cpfHash`
* **Mapeamento:** Coluna `cpfHash text NOT NULL` indexada via B-tree na tabela `users`.
* **Implementação de Referência:** O helper de seed no PRD documenta o uso de `sha256('123.456.789-00')`.
* **Vulnerabilidade de Entropia:** O CPF é composto por 11 dígitos decimais, dos quais os 2 últimos são dígitos verificadores calculados diretamente sobre os 9 primeiros. Consequentemente, existem apenas $10^9$ combinações possíveis no espaço amostral do documento.
* **Risco de Segurança:** Uma GPU moderna executa bilhões de operações SHA-256 por segundo. Sem a utilização de *salt* individual ou chave secreta global (*pepper*), todo o espaço de CPFs pode ser pré-computado em *rainbow tables* em questão de segundos, anulando o efeito da pseudonimização e convertendo o hash em dado nominal reversível.

#### Fragilidade em `consent_logs.ipHash` e `audit_logs.ipHash`
* **Mapeamento:** Colunas `ipHash text NOT NULL` registradas para atendimento aos requisitos LGPD-RF04 e LGPD-RF11.
* **Vulnerabilidade de Entropia:** O espaço de endereçamento público do IPv4 é limitado a $2^{32} \approx 4,29 \times 10^9$ combinações possíveis.
* **Risco de Segurança:** A ausência de segredo computacional torna a reversão de IPs por força bruta quase instantânea, expondo o histórico de navegação e a localização geográfica de rede do titular.

> **Atualizado (2026-10-07):** `audit_logs.ipHash` passou a **HMAC-SHA-256 com chave rotativa diária** (`RotatingIpHasher` — chave do dia derivada de `AUDIT_CHAIN_SECRET` com domínio `sinalacs:ip:v1:<YYYY-MM-DD>`): sem o segredo não há pré-computação possível, e a correlação de incidentes fica restrita ao dia UTC. `consent_logs.ipHash` **nunca hasheou IP** — as linhas gravam marcadores explícitos de ausência (`nao-aplicavel-*`), então a fragilidade nunca existiu de fato para a tabela de consentimento. Ver `spec/lgpd_data_audit_action.md` §2.

---

### 2.2. Risco de Reidentificação Espacial via `locationHash`

Os campos `patients.lastLocationHash`, `alerts.locationHash` e `alert_idempotency_keys.locationHash` são descritos formalmente como "hash de localização". O app do paciente atualmente calcula um digest SHA-256 sobre latitude/longitude normalizadas em seis casas e armazena apenas os primeiros 12 caracteres; outros fluxos históricos/testes ainda usam valores no formato de geohash. Em ambos os casos, o valor deve ser tratado como pseudonimização, não anonimização.

* **Natureza Algorítmica:** Geohash não é uma função criptográfica unidirecional; o digest SHA-256 também não torna o local anônimo quando o domínio de busca é limitado e o atacante conhece a microárea ou dispõe de pontos candidatos.
* **Resolução Geométrica:** A implementação do paciente usa seis casas decimais antes do digest, aproximadamente na ordem de centímetros; o digest truncado não revela a coordenada por decodificação direta, mas mantém risco de correlação/força bruta. Em áreas rurais, poucos pontos candidatos podem tornar o risco especialmente relevante.
* **Consequência LGPD:** A precisão atual de 7 caracteres permite identificar indiretamente a residência do titular quando combinada com a delimitação de microárea sanitária (`microAreaId`), contrariando a premissa de desidentificação do dado em repouso.

---

### 2.3. Criptografia em Repouso de Dados Sensíveis de Saúde (INV-04) — Atualizado

**Estado atual (implementado):** os três campos abaixo são cifrados em
repouso com **AES-256-GCM na camada de aplicação** (Dart, na borda do
repositório ORM — `orm_patient_directory_store.dart`,
`orm_triage_session_store.dart`, `orm_visit_store.dart`), não via `pgcrypto`
em SQL. A decisão e seus motivos (evitar que o texto claro passe pelo
`serverpod_query_log` antes de virar ciphertext — ver §3.2.2 — e reaproveitar
o mesmo padrão de segredo por variável de ambiente já usado para
`JWT_SECRET`/`AUDIT_CHAIN_SECRET`) estão registrados em
`docs/superpowers/specs/2026-09-16-decisoes-produto-pos-validacao.md` §6. A
implementação é `backend/sinalacs_server/lib/src/infrastructure/crypto/health_data_cipher.dart`
(`HealthDataCipher`, `EncryptedValue`) e `encrypted_json.dart`; a chave vem de
`HEALTH_DATA_ENCRYPTION_KEY` (hex de 64 caracteres, gerada por
`scripts/dev/bootstrap_env.sh`, mesmo mecanismo das demais). A migração
`20260917191250458` substituiu as três colunas originais por um par
`*Encrypted` (ciphertext) + `*KeyVersion` (marcador para rotação futura,
ainda não implementada — `HealthDataCipher.decrypt` sempre usa a única chave
com que o processo foi configurado).

A invariante de negócio **INV-04** estabelece categoricamente: *"Dados de saúde sensíveis nunca podem ser persistidos em texto plano. Criptografia AES-256 em sqflite e PostgreSQL"*. Os requisitos **LGPD-RF09** e **LGPD-RT02** determinam o uso de criptografia em repouso para mitigar o risco de vazamento em caso de comprometimento do banco. As três colunas abaixo atendiam a essas exigências:

1. **`patients.chronicConditions` → `chronicConditionsEncrypted` (`text`, ciphertext) + `chronicConditionsKeyVersion`:** diagnósticos clínicos estruturados (ex: `['diabetes', 'hipertensao']`), agora cifrados.
2. **`triage_sessions.answers` → `answersEncrypted` (`text`, ciphertext) + `answersKeyVersion`:** listagem de respostas de triagem com descrição de sintomas, localização corporal e intensidade de dores, agora cifrada.
3. **`visits.notes` → `notesEncrypted` (`text`, ciphertext) + `notesKeyVersion`:** anotações livres do ACS durante o atendimento domiciliar, com risco de conter relatos sobre terceiros (conteúdo livre, não estruturado) — o texto em si continua sensível, mas agora cifrado em repouso.

Uma leitura indevida decorrente de dump de banco ou backup comprometido já não expõe texto claro diretamente: exige também a chave `HEALTH_DATA_ENCRYPTION_KEY`, que fica fora do Postgres. Isso reduz, mas não elimina, o risco — a chave é um segredo único por ambiente (sem KMS/HSM/rotação automática nesta fase, ver `backend/CLAUDE.md`), e comprometer o processo do servidor (não só o banco) ainda expõe o texto claro em memória durante o uso normal.

**Classificações de risco (2026-10-16, issue #75).** `triage_sessions.resultRisk` e `visits.riskLevelBefore`/`riskLevelAfter` passaram ao mesmo padrão (`*Encrypted`/`*KeyVersion`, codec `encrypted_risk_level.dart`). Como o AES-GCM preserva o tamanho do texto claro, o nome do nível é preenchido até a largura do maior nome (a ausência também), e o teste `test/unit/encrypted_risk_level_test.dart` prova que os quatro casos dão ciphertexts do mesmo comprimento. `triage_sessions.resultDisplay` foi removida. `alerts.riskLevel` fica legível por decisão registrada no PRD (INV-04): é constante (`red`) e é chave dos filtros SQL que impedem o descarte de alerta vermelho. O `payload` de `alert_outbox` carrega o mesmo `risk_level` constante; o risco dele é o `locationHash`, tratado em §2.2. Migrações sem backfill (`20261016135918697` e `20261016140159775`): um `pg_data/` anterior perde o risco das triagens (somem do histórico do "Meus Dados") e das visitas (a visita antiga fica fora do `pull` do ACS e o reenvio dela recebe `rejected`, sem derrubar o resto do lote, até recriar o volume).

---

### 2.4. Identificadores de Dispositivo (`deviceId`)

As tabelas `alerts` e `triage_sessions` retêm a coluna `deviceId text NOT NULL`.
* Caso os aplicativos enviem identificadores imutáveis do sistema operacional (como `android_id`, IMEI ou endereço MAC), esse valor atua como PII indireto perene, permitindo correlacionar o histórico de atendimentos a um aparelho físico mesmo após a troca de usuário.
* Para conformidade com os princípios da necessidade e minimização (Art. 6º, I e III da LGPD), o identificador de dispositivo deve ser restrito a uma chave de instalação pseudoaleatória gerada localmente no app móvel ou mascarada antes da persistência.

---

### 2.5. Dados Cadastrais e Credenciais de Autenticação (`users`, `patients` e `user_credentials`)

* **`users.name`:** Mantido em texto claro no banco por necessidade estrita da operação assistencial domiciliar do ACS (Art. 6º, I e Art. 7º, V da LGPD). Requer controle de acesso rígido por microárea (INV-01) para que outros agentes não visualizem a listagem nominal.
* **`users.birthDate` como Fator de Autenticação (RF01):** Conforme definido no requisito RF01 do PRD, a data de nascimento atua conjuntamente com o CPF como credencial no fluxo de *Login Passwordless*.
  * **Minimização de Tipo:** Como a autenticação exige a data exata, o truncamento para ano/idade é inviável sem quebrar o login. No entanto, o tipo de dado atual no PostgreSQL (`timestamp without time zone`) deve ser alterado para o tipo `date`, descartando horas, minutos e segundos desnecessários. **Não atendido** (2026-09-18): o Serverpod não expõe tipo de coluna `date` — no `.spy.yaml`, `type=` é o tipo *Dart* do campo, e `DateTime` mapeia fixo para `timestamp without time zone` (`ColumnType` não tem a variante, e o gerador recusa o modelo). As alternativas foram pesadas e rejeitadas: um `ALTER ... USING "birthDate"::date` escrito à mão deixaria o schema-de-registro mentindo (e um `create-repair-migration` reverteria a coluna), e guardar a data como `String` perderia a tipagem em toda a cadeia. Consequência prática: a coluna carrega hora — sempre meia-noite UTC, que é o que o app envia — e o serviço compara por dia (ano/mês/dia em UTC), então o login funciona e a recomendação **segue em aberto**.
  * **Risco de Correlação:** Armazenar a data de nascimento em texto claro ao lado de um `cpfHash` frágil amplia exponencialmente o risco de reidentificação por cruzamento com bases públicas vazadas. A proteção de `users.cpfHash` via HMAC-SHA-256 com segredo (*pepper*) do backend torna-se mandatória para impedir que a credencial de login do paciente seja quebrada em caso de vazamento do banco. **Atendido** (2026-09-18, `docs/superpowers/plans/2026-09-18-rf01-login-passwordless-otp.md`): `users.cpfHash` passou a ser HMAC-SHA-256 com `CPF_HASH_PEPPER` (`HmacCpfHasher`), calculado no servidor — o seed de desenvolvimento grava o HMAC de CPFs sintéticos e o login compara HMAC —, e o índice da coluna virou único. O pepper é tratado como os demais segredos: fallback público só em `development`, boot recusado fora dele. A recomendação correspondente, no §2.6, está marcada como atendida. **Nota de seed (2026-09-19):** a conferência de que as linhas de `users` guardam 64 caracteres hexadecimais vale para as linhas dos **pacientes**; a do ACS fica com um literal (`development-acs`), e isso é deliberado — `bin/seed_cpf_hashes.dart` a exclui porque `verifyOtp` sempre emite `role: UserRole.patient`, e um CPF naquela linha faria o login passwordless emitir um token *de paciente* com o id e a microárea do ACS. O literal não é credencial: `findByCpfHash` procura o HMAC de um CPF, e nenhum HMAC é aquela string — é resíduo de dado sintético de desenvolvimento, não um caminho de escrita do produto.
* **`patients.emergencyContact`:** Armazena dados de contato de terceiros (telefone/nome) em texto claro sem termo de consentimento específico. Deve permanecer sob acesso restrito (RBAC), sendo descriptografado ou revelado ao ACS exclusivamente durante o tratamento de alertas de emergência confirmados (alerta vermelho).
* **`user_credentials` (RF07):** É onde vive a credencial institucional do ACS — matrícula (`acs.enrollmentId`) + senha. A senha **nunca** é armazenada, em nenhuma forma: a linha guarda o Argon2id (base64, 32 bytes) com o salt por credencial (16 bytes) e os parâmetros de custo vigentes na gravação (`memoryKb`, `iterations`, `parallelism`), gravados junto do hash para que subir o custo não invalide credencial antiga. O parecer de entropia do §2.1 **não** se aplica a este campo: Argon2id é função de derivação lenta e com custo de memória — hoje 19 MiB × 2 iterações × 1 via, o piso recomendado pela OWASP —, deliberadamente caro por tentativa, o oposto do SHA-256 sem salt e de execução instantânea que o §2.1 critica em `users.cpfHash`. O que a linha retém além do hash é estado de bloqueio por tentativas (`failedAttempts`, `lockedUntil`), metadado de segurança e não credencial — ver o achado F6 de `spec/security_assessment.md`.

---

### 2.6. Recomendações Técnicas de Remediação Criptográfica

| Campo Auditado | Vulnerabilidade Identificada | Remediação Técnica Recomendada |
| :--- | :--- | :--- |
| `users.cpfHash` | ~~Espaço amostral $10^9$; reversível por força bruta em segundos.~~ **Atendido** desde o RF01. | ~~Migrar para **HMAC-SHA-256** utilizando segredo corporativo (*pepper*) injetado via variável de ambiente restrita ao backend (`CPF_HASH_PEPPER`). O cálculo deve ser feito exclusivamente pelo servidor.~~ Feito: `HmacCpfHasher` calcula o HMAC no servidor com `CPF_HASH_PEPPER`, o índice da coluna virou único e nenhum caminho de escrita grava SHA-256 nu. Ver §2.5. |
| `users.birthDate` | Tipo com precisão excessiva de horário (`timestamp`) em credencial sensível. | Alterar a coluna para o tipo SQL `date`, preservando o valor exato para o login passwordless (RF01) e eliminando horas/minutos/segundos. **Não atendido** (2026-09-18): o Serverpod não expõe tipo de coluna `date` — `DateTime` mapeia fixo para `timestamp without time zone` e o gerador recusa `type=date`. A coluna carrega meia-noite UTC e o serviço compara por dia; a recomendação segue em aberto (ver §2.5). |
| `patients.emergencyContact` | ~~PII de terceiro exposto em texto claro sem consentimento formal direto.~~ **Atendido (2026-10-07).** | ~~Criptografar a coluna com chave simétrica da aplicação ou proteger o acesso via endpoint dedicado.~~ Feito: par `emergencyContactEncrypted`/`emergencyContactKeyVersion` (AES-256-GCM, mesmo padrão de `chronicConditions`), migração `20261007153048060`; decifrado só na leitura do painel "Meus Dados". O consentimento do terceiro titular segue pendente. |
| `consent_logs.ipHash` e `audit_logs.ipHash` | ~~Espaço amostral de IPv4 ($2^{32}$) facilmente mapeável via rainbow table.~~ **Atendido (2026-10-07).** | ~~Utilizar HMAC-SHA-256 com rotação periódica de salt.~~ Feito: `RotatingIpHasher` (HMAC-SHA-256, chave rotativa **diária** derivada de `AUDIT_CHAIN_SECRET`, domínio `sinalacs:ip:v1:`). `consent_logs.ipHash` já usava marcadores (`nao-aplicavel-*`), nunca hash de IP. |
| `patients.chronicConditions` | ~~Comorbidades e diagnósticos de saúde persistidos em texto plano (violação INV-04).~~ **Remediado:** cifrado em repouso (AES-256-GCM, aplicação) desde a migração `20260917191250458` — ver §2.3. | ~~Criptografia em repouso no nível de aplicação (AES-256-GCM) antes do insert, ou adoção da extensão `pgcrypto` (`pgp_sym_encrypt`) no PostgreSQL, conforme previsto em LGPD-RT02.~~ Feito: criptografia de aplicação, não `pgcrypto` (ver §2.3 para o porquê). Pendente: rotina de rotação de chave (`keyVersion` gravado, mas não lido de volta). |
| `triage_sessions.answers` | ~~Respostas clínicas e relatos de sintomas persistidos em JSON aberto.~~ **Remediado:** cifrado em repouso — ver §2.3. | ~~Serializar e cifrar o payload de respostas com chave simétrica derivada ou chave mestra mantida fora do banco de dados (Envelope Encryption).~~ Feito, sem envelope encryption: chave única de processo (`HEALTH_DATA_ENCRYPTION_KEY`), fora do banco. |
| `visits.notes` | ~~Texto livre do ACS sem higienização, contendo dados clínicos sensíveis.~~ **Remediado (cifra):** cifrado em repouso — ver §2.3. A ausência de máscara/sanitização de conteúdo livre permanece. | ~~Criptografia simétrica compulsória em repouso e implementação de máscara ou sanitização preventiva na sincronização.~~ Cifra feita. Máscara/sanitização de conteúdo livre segue pendente (fora do escopo desta remediação). |
| `alerts.locationHash` | Digest truncado de localização precisa, correlacionável por força bruta em um domínio espacial pequeno; formatos geohash históricos têm risco adicional de decodificação direta. | Aprovar uma resolução espacial deliberadamente reduzida ou uma célula espacial não reversível para roteamento, limitar retenção e impedir que a coordenada crua saia do dispositivo. Validar a escolha com ameaça de reidentificação antes de produção. |
| `alerts.deviceId` e `triage_sessions.deviceId` | Rastreamento persistente de hardware do titular. | Substituir por identificador de instalação efêmero (UUID gerado no onboarding do app e descartado na limpeza de dados). |

## 3. Matriz de Pontos de Vazamento e Riscos Identificados

A auditoria estática do fluxo de dados, pontos de entrada RPC, rotinas em segundo plano e infraestrutura de deploy do `sinalacs_server` mapeou os vetores de exposição involuntária de dados pessoais, registros clínicos e credenciais.

---

### 3.1. Matriz de Riscos de Vazamento

| ID | Componente / Arquivo | Severidade | Descrição do Risco | Mitigação Recomendada |
| :--- | :--- | :--- | :--- | :--- |
| **VAZ-01** | `lib/src/infrastructure/mqtt/mqtt_alert_dispatcher.dart` (linhas 122, 249, 272, 305, 312, 321, 364, 366 e 421, todas via `_log`, cujo destino padrão é o `stderr.writeln` da linha 45), `lib/src/application/alerts/alert_outbox_dispatcher.dart` (linha 71), `lib/server.dart` (linha 111) e `bin/main.dart` (linha 18, prefixo `[processo]`, só tipo e `errno`) | **Média** | Despejo de exceções brutas via `stderr.writeln` em falhas de mensageria MQTT e varredura de outbox. Caso o `$error` interceptado contenha instâncias serializadas de `AlertOutboxEntry` ou `AlertDeliveryRecord`, dados sensíveis como `locationHash` e identificadores clínicos são despejados nos logs do console da hospedagem. | ~~Sanitizar a mensagem antes de gravar em `stderr`.~~ **Feito (2026-10-07):** os 5 pontos de `stderr.writeln` com `$error`/`$stackTrace` (incluindo `triage_session_service.dart` e `audit_trail.dart`, que a lista original não citava) registram apenas `error.runtimeType` + identificadores sintéticos. **Reforçado (2026-10-12, #56):** os pontos novos do dispatcher (erro assíncrono do socket tratado na zona por cliente, erro tardio após `close()`, erro fatal, reconexão) registram só o tipo e, num `SocketException`, o `errno` — nunca mensagem, pilha, endereço, porta, `clientId` ou payload. Provado por `test/integration/mqtt_alert_dispatcher_resilience_test.dart` (grupo "VAZ-01": queda, falha de reconexão, conexão inicial, erro fatal, erro tardio, erro de teardown e o `stderr` real da sonda de processo) e, para o outbox, por `test/unit/alert_outbox_dispatcher_test.dart` ("VAZ-01: o log da entrega adiada…"). |
| **VAZ-02** | `serverpod_query_log` (Tabela interna do Serverpod) | **Média** (rebaixado de Alta para os 4 campos clínicos cifrados; permanece Alta para `users.name`, ainda em texto claro) | Persistência indireta de PII e dados sensíveis de saúde em texto claro. Caso transações com o ORM (como em `AlertsEndpoint.createRedAlert` ou sincronização de visitas) falhem ou sofram lentidão, o framework grava a instrução SQL completa na coluna `query`. **Atualizado:** `patients.chronicConditions`, `patients.emergencyContact`, `triage_sessions.answers` e `visits.notes` agora são cifrados (AES-256-GCM) na camada de repositório antes de a query ser montada (§2.3, decisão registrada em `docs/superpowers/specs/2026-09-16-decisoes-produto-pos-validacao.md` §6) — o valor que chegaria a este log para esses quatro campos já seria ciphertext. `users.name` continua em texto claro e continua exposto por este vetor. | Configurar `logSettings` em `serverpod_runtime_settings` para desativar o registro textual de queries SQL completas em ambientes com dados reais, assegurando o uso exclusivo de prepared statements parametrizados — ainda recomendado para os campos que seguem em texto claro. |
| **VAZ-03** | `serverpod_message_log` e `serverpod_log` | **Média** | Vazamento de argumentos RPC e sessões em stacktraces. Exceções não tratadas durante chamadas de endpoint podem despejar argumentos serializados de requisições nas colunas `error` e `stackTrace` das tabelas de telemetria do Serverpod. | Implementar filtro global de exceções para expurgar cargas úteis e PII antes da gravação de stacktraces no banco de dados. Esse filtro (ou qualquer log futuro de argumentos de RPC) **tem de expurgar** `uploadToken` (`visits.syncDeferred`, `visits.revokeUploadToken`) e `refreshToken` (`auth.refreshSession`, `auth.logout`): são credenciais opacas em claro nos argumentos, das quais o banco guarda só o SHA-256. |
| **VAZ-04** | Broker MQTT Gerenciado (HiveMQ Cloud / Piloto Free-Tier) | **Alta** | Ausência de ACLs dinâmicas por microárea e chaveamento compartilhado (`backend/DEPLOY.md`). O piloto adota credenciais globais estáticas (`MQTT_USERNAME`/`MQTT_PASSWORD`) sem segregação estrita por tópico, permitindo que qualquer nó autenticado assine `/alerts/#` e intercepte alertas de terceiros. | O ambiente free-tier deve permanecer restrito a dados sintéticos. Para produção, adotar broker corporativo (ex.: Mosquitto/EMQX) com autenticação mTLS e arquivos de ACL dinâmicos vinculados à microárea (garantia da INV-01). |
| **VAZ-05** | Topologia Neon / Render (Armazenamento e Computação em Nuvem Pública) | **Média** | Custódia e processamento de dados por operadores terceirizados sem salvaguardas contratuais formais (DPA - *Data Processing Agreement*). Viola o princípio da responsabilização e LGPD-RF17 caso dados reais trafeguem antes da celebração dos instrumentos legais. | Manter a infraestrutura gratuita estritamente restrita a seeds e testes sintéticos. Em ambiente assistencial, formalizar instâncias isoladas (VPC/on-premise institucional) ou contratos corporativos com DPA ativo. |
| **VAZ-06** | `config/passwords.yaml` (Higiene de Repositório) | **Baixa** | Risco de vazamento de segredos mestres do banco de dados em repositórios remotos. A checagem via `git check-ignore` confirmou que o arquivo está devidamente ignorado (.gitignore:15), mas exige monitoramento contínuo contra desvios de branch. | Manter bloqueio no pipeline de CI com ferramentas de *Secret Scanning* (ex: Gitleaks/TruffleHog) para impedir commits acidentais de senhas locais. |

---

### 3.2. Detalhamento dos Vetores de Vazamento

#### 3.2.1. Auditoria de Boot e Emissões em Console
A varredura estática por `print(` confirmou que o projeto não possui chamadas residuais de depuração direta em stdout. O vazamento originalmente citado na issue (`print('Database URL: ${config.databaseUrl}')`) pertencia à implementação legada `dart:io` e já foi sanado na migração para Serverpod. 

Contudo, a inspeção de fluxos de erro revelou 5 ocorrências de `stderr.writeln` associadas à resiliência do MQTT e ao outbox (`mqtt_alert_dispatcher.dart`, `alert_outbox_dispatcher.dart` e `server.dart`). Em plataformas como Render ou containers Docker, mensagens descarregadas em `stderr` são arquivadas sem tratamento em aggregators de log, criando o risco de expor atributos internos de alertas durante falhas transitórias de conexão. **Atualizado (2026-10-07):** as ocorrências foram sanitizadas (VAZ-01, "Feito" na §3.1). **Atualizado (2026-10-12, #56):** os pontos de log do dispatcher MQTT passaram por um único destino injetável (`_log`, linha 45) e hoje são 9 chamadas (linhas 122, 249, 272, 305, 312, 321, 364, 366, 421), mais `alert_outbox_dispatcher.dart:71`, `server.dart:111` e o handler global de `bin/main.dart:18`; todos registram só o tipo (e o `errno`), conferido por testes com sentinelas.

#### 3.2.2. Efeito Colateral do Logging Técnico do Serverpod
O Serverpod gera nativamente tabelas de diagnóstico operacional (`serverpod_query_log`, `serverpod_session_log`, `serverpod_message_log`, `serverpod_log`). 
* Embora métodos como `AlertsEndpoint.createRedAlert` realizem validações seguras e encapsulem transações via `session.db.transaction`, uma falha de banco aciona a persistência do comando SQL textual em `serverpod_query_log.query`.
* **Atualizado:** `chronicConditions`, `emergencyContact`, `answers` e `notes` são cifrados (AES-256-GCM) na camada de repositório ORM **antes** de a query ser montada — este foi justamente um dos motivos para a decisão de cifrar em Dart em vez de via `pgcrypto`/SQL (`docs/superpowers/specs/2026-09-16-decisoes-produto-pos-validacao.md` §6, motivo 1): se a cifragem fosse feita por função SQL, o texto claro passaria por esta camada de log antes de virar ciphertext. Com a cifragem na aplicação, o valor que chegaria a `serverpod_query_log.query` para esses quatro campos — se o log for reativado ou mal configurado — já é ciphertext, não texto claro. O vetor segue válido para o campo que continua em texto claro (`users.name`).

#### 3.2.3. Superfície de Mensageria no Piloto Gratuito (HiveMQ Cloud)
Conforme detalhado no documento `backend/DEPLOY.md`, o piloto gratuito utiliza o HiveMQ Cloud em plano compartilhado, onde não há segregação de permissões de leitura por tópico baseada em território sanitário. Clientes que utilizarem as credenciais do piloto podem monitorar livremente as publicações da raiz `/alerts/*`, permitindo que um agente escute alertas emitidos em microáreas para as quais não possui atribuição assistencial, quebrando a garantia da invariante INV-01.

## 4. Retenção, Ciclo de Vida e Ambientes Não Produtivos (LGPD-RF07)

A gestão do ciclo de vida dos dados é um pilar da LGPD (Art. 15 e 16). O sistema precisa garantir que os dados pessoais não sejam mantidos indefinidamente sem justificativa e que ambientes de engenharia não sejam contaminados com dados reais de titulares.

### 4.1. Avaliação de Retenção e Exclusão (Rotina de Expurgo)
* **Requisito Legal:** O requisito **LGPD-RF07** estabelece que dados de saúde sejam retidos por prazos baseados na finalidade e, vencido o prazo, **anonimizados ou eliminados** de forma segura por um mecanismo automático de expurgo[cite: 4].
* **Política aplicada:** a tabela de retenção por categoria de `spec/lgpd_design.md` §5.6 — **alertas 2 anos, visitas 5 anos, triagens 5 anos**; consentimento indeterminado; logs de acesso 1 ano. *(Pendência de reconciliação — o texto de `spec/lgpd_design.md` §143 cita "5 anos" para alertas; este relatório aplica a tabela do §5.6, que é a mais específica. A harmonização do texto do design é de product/compliance e não foi editada aqui.)*
* **Cenário Atual (2026-10-07):** rotina implementada — `ExpurgeService` + `OrmRetentionStore` + `FutureCall` `retentionExpurge` (diário, 03:00 UTC, agendamento idempotente). **DELETE físico** (decisão B1: "eliminados de forma segura", lgpd_design §143/RT09), dependentes de `alerts` removidos na mesma transação sob `pg_advisory_xact_lock`, corte de `visits` por `COALESCE("completedAt","scheduledAt")`, e **contagens apuradas antes do delete** (decisão B3) registradas no log operacional (decisão C1). Ver `spec/lgpd_data_audit_action.md` §4.
* **Avaliação:** **Conforme** (mecanismo). Ressalva documentada: o registro do expurgo vive no log operacional (`serverpod_log`), fora da cadeia `audit_logs` — evolução planejada em §4.4.

### 4.2. Dados em Ambientes Não Produtivos e CI/CD
* **Diretriz:** A invariante de segurança do projeto proíbe estritamente o uso de dados reais de pacientes em testes, logs, capturas de tela ou configurações de desenvolvimento[cite: 5].
* **Cenário Atual:** A análise do seed em `backend/sinalacs_server/lib/src/infrastructure/database/seeds/development.sql` confirmou a aderência total à regra. Os dados são 100% fictícios:
  * Identificadores nominais declarativos (`'Paciente de desenvolvimento'`).
  * Hashes sintéticos (`'development-patient'`, `'development-acs'`) no lugar de CPFs formatados.
  * O `auth.developmentLogin` utiliza chaves e UUIDs fixos que não correspondem a nenhuma base real, impedindo colisão com titulares[cite: 5].
* **Avaliação:** **Conforme**. A higiene de dados sintéticos mitiga o risco de exposição de PII em ambientes de Integração Contínua (CI) e testes locais.

### 4.3. Restrições do Piloto Free-Tier
* **Cenário Atual:** O documento de deploy descreve a hospedagem do protótipo em serviços gratuitos gerenciados por terceiros (Render, Neon, HiveMQ Cloud)[cite: 1].
* **Avaliação:** Embora arquiteturalmente válido para validação (devido ao suporte a contêineres e hibernação transparente), **é inaceitável o uso de dados reais neste ambiente**[cite: 1]. A falta de Data Processing Agreements (DPAs) firmados com esses fornecedores e a ausência de controles rígidos de retenção tornam o piloto free-tier uma zona de alto risco regulatório se exposta à operação assistencial verdadeira.

### 4.4. Evolução Planejada do Mecanismo de Expurgo
* **Registro na cadeia de auditoria (C2/C3):** hoje o resultado vai para stdout + `serverpod_log` (decisão C1). A evolução é gravar o expurgo em `audit_logs` (tamper-evident) — via usuário-sentinela de sistema (C2) ou tornando `audit_logs.userId` um ator de sistema no schema (C3). Aguarda decisão de produto.
* **Anonimização in-place (B2):** manteria linhas desidentificadas para séries longas. Exige migração (`patientId` nullable nas 3 tabelas) e carrega o risco de **anonimização parcial** — uma linha "anonimizada" que ainda guarde `microAreaId` + tempo + `locationHash` é pseudonimizada, não anônima (§2.2), e cria falsa conformidade. Por isso o DELETE físico (B1) foi o escolhido.
* **Tabela de agregados durável:** as contagens B3 hoje são apenas logadas; uma tabela de contadores (por microárea/risco/mês) permitiria séries epidemiológicas consultáveis.

---

## 5. Plano de Ação Recomendado

Com base nas vulnerabilidades e desvios de conformidade mapeados neste relatório, recomenda-se a seguinte ordem de priorização para adequação à LGPD e às invariantes do SinalACS:

### Prioridade Alta (Curto Prazo - Prevenção de Vazamento Imediato)
1. **Sanitizar Logs de Exceção:** Ajustar os blocos `try/catch` da varredura de outbox e do dispatcher MQTT no backend para não imprimir as entidades de domínio brutas no `stderr`.
2. **Fortalecer Hashes Autenticadores:** Migrar a geração de `users.cpfHash` (usado no login) para **HMAC-SHA-256** utilizando um segredo de servidor (*pepper*). O cálculo deve ocorrer exclusivamente no backend.
3. **Ajustar Tipagem da Data de Nascimento:** Converter a coluna `users.birthDate` para `date` no schema, eliminando a precisão desnecessária de horas/minutos exigida pelo `timestamp` atual.
4. **Isolar o Ambiente Free-Tier:** Reforçar bloqueios ou avisos na UI do piloto garantindo que ele seja alimentado estritamente pelo seed sintético de desenvolvimento.

### Prioridade Média (Médio Prazo - Criptografia em Repouso e Telemetria)
5. ~~**Criptografar Campos de Saúde (Violação INV-04):** Implementar criptografia de coluna (via `pgcrypto` ou criptografia simétrica na aplicação) para proteger `patients.chronicConditions`, `triage_sessions.answers` e `visits.notes` contra leituras indevidas no banco.~~ **Feito:** criptografia de aplicação (AES-256-GCM, Dart, camada de repositório ORM), migração `20260917191250458` — ver §2.3. Pendente como melhoria futura, não bloqueante para o estágio atual: rotina de rotação de `HEALTH_DATA_ENCRYPTION_KEY`/`keyVersion` e um KMS gerenciado para produção real.
6. **Mascarar Logs do Serverpod:** Desativar ou configurar máscaras para o `serverpod_query_log` em produção, impedindo que transações SQL lentas deixem rastros em texto claro de diagnósticos ou dados de anamnese.
7. ~~**Anonimizar Origens de Rede:** Implementar salt rotativo no cálculo de `ipHash` para os registros de `consent_logs` e `audit_logs`.~~ **Feito (2026-10-07):** `RotatingIpHasher` — HMAC-SHA-256 com chave rotativa diária em `audit_logs`; `consent_logs.ipHash` sempre foi marcador (`nao-aplicavel-*`), não hash de IP. Ver §2.1/§2.6.

### Prioridade Baixa (Longo Prazo - Ciclo de Vida e Infraestrutura)
8. ~~**Rotina de Expurgo (LGPD-RF07):** Desenvolver um Serverpod *FutureCall* ou rotina periódica no banco para efetuar o *soft-delete* com anonimização de registros de visitas e alertas com mais de 5 anos[cite: 4].~~ **Feito (2026-10-07):** `FutureCall` diário `retentionExpurge` com **DELETE físico** (B1) e contagens pré-delete (B3); alertas com mais de **2 anos**, visitas e triagens com mais de **5 anos**. Registro operacional (C1); evolução para a cadeia de auditoria em §4.4.
9. **Reduzir Precisão do Geohash:** Avaliar com a área de produto o truncamento de `locationHash` de 7 para 5 ou 6 caracteres em áreas rurais, impedindo a reidentificação determinística do domicílio do paciente na base de dados.