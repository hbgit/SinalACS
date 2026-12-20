# AGENTS.md

## Visão geral do projeto

**Natureza do projeto.** Conteúdo educativo. Não substitui atendimento profissional. Emergência: ligue 192. O SinalACS é um projeto aberto de educação social em saúde (Grupo de Pesquisa PRISM/UFRR, em cooperação com o PET-Saúde: Inovação e Saúde Digital), sem vínculo com unidades de saúde. Leia primeiro [spec/escopo_projeto.md](spec/escopo_projeto.md) e [spec/requisitos_piloto.md](spec/requisitos_piloto.md). Regra: nenhuma contribuição pode tornar um requisito Essencial dependente de unidade de saúde, sistema oficial ou serviço pago sem alternativa gratuita (RNF07/RNF08). Não usar nome de protocolo clínico registrado como marca em texto de produto (M-05 em docs/escopo/decisoes-2026-11-01.md). Só dados sintéticos. O texto abaixo descreve o protótipo, concebido para a Atenção Primária.

O SinalACS é uma plataforma para priorização de atendimentos na Atenção Primária à Saúde, transformando sinais clínicos estruturados em uma fila de trabalho para o ACS (Agente Comunitário de Saúde), ordenada por risco e preparada para operar em conectividade instável.

O repositório já contém um protótipo funcional com:
- backend em Dart/Serverpod;
- apps Flutter para paciente e ACS;
- PostgreSQL como persistência central;
- broker MQTT para entrega de alertas em tempo real;
- fluxo de sincronização offline para visitas do ACS;
- app administrativo (`apps/admin`) somente leitura, ainda sobre dados mock.

Já entregue: login institucional do ACS (RF07, matrícula + senha com Argon2id), login do participante por convite QR + PIN local com credencial de dispositivo (RF24, C-05 — o passwordless por CPF + OTP, RF01, virou Futuro), "Apagar meus dados" sem cadastro e retenção local de 30 dias da trilha de eventos (C-10), RBAC por microárea (RNF06), TLS no RPC via Traefik (RNF04) e TLS no broker MQTT com senha e ACL, colunas clínicas cifradas (RNF03), painel "Meus Dados" (LGPD) no app do paciente.

Os dois fluxos centrais continuam sendo:
- paciente: acesso por convite QR + PIN local, alerta de urgência, triagem estruturada acompanhamento de status e "Meus Dados";
- ACS: priorização dinâmica, territorialização por microárea, registro offline e acompanhamento do território.

## Leitura obrigatória antes de implementar

Antes de mexer em produto, arquitetura ou comportamento, consulte primeiro:
- [README.md](README.md) — visão geral do produto e estado atual;
- [spec/PRD_system.md](spec/PRD_system.md) — requisitos, JTBD, invariantes e métricas;
- [spec/stack.md](spec/stack.md) — decisões de stack e infraestrutura;
- [spec/ui_design.md](spec/ui_design.md) — linguagem visual e UX;
- [spec/lgpd_design.md](spec/lgpd_design.md) — privacidade e LGPD;
- [spec/lgpd_data_audit.md](spec/lgpd_data_audit.md) — classificação de sensibilidade LGPD, campo a campo, de todas as tabelas persistidas;
- [spec/ux_accessibility_assessment.md](spec/ux_accessibility_assessment.md) — auditoria WCAG 2.2 AA (contraste, alvo de toque, semântica) dos apps ACS, paciente e admin;
- [spec/ux_ui_test_plan.md](spec/ux_ui_test_plan.md) — plano de testes de UX/UI derivado de `spec/ui_design.md`;
- [CLAUDE.md](CLAUDE.md) — guia técnico e comandos para IA; é a referência mais atualizada do repositório;
- [PROGRESS.md](PROGRESS.md) — status dos milestones, histórico de migração e itens em aberto com dono;
- [spec/security_assessment.md](spec/security_assessment.md) — avaliação de segurança;
- [spec/validation_report.md](spec/validation_report.md) — relatório de validação; **está desatualizado nos dois sentidos** (lista como abertos itens já fechados e traz contagens de teste muito abaixo das reais) — confira no código antes de confiar;
- [backend/CLAUDE.md](backend/CLAUDE.md) e [apps/CLAUDE.md](apps/CLAUDE.md) — detalhes técnicos de backend e apps;
- [backend/](backend) — workspace Dart com `sinalacs_server` e `sinalacs_client`;
- [apps/acs](apps/acs), [apps/patient](apps/patient) e [apps/admin](apps/admin) — aplicativos Flutter reais;
- [spec/ui_acs](spec/ui_acs) e [spec/ui_paciente](spec/ui_paciente) — protótipos visuais e fluxos do produto.

Quando houver conflito entre convenções gerais e documentação do projeto, a documentação do projeto vence.

## Invariantes de negócio e segurança

Não violar estes pontos sob qualquer hipótese:
- a microárea do ACS restringe o acesso apenas ao território correspondente;
- a classificação de risco é determinística e não pode ser alterada por intervenção manual no fluxo de triagem;
- alertas vermelhos nunca podem ser descartados silenciosamente;
- dados de saúde devem seguir os padrões de privacidade e LGPD;
- o cliente ACS deve operar mesmo com rede instável;
- a sincronização local/central é uma área crítica de risco arquitetural.

## Arquitetura atual do repositório

### Backend
- O backend está em um workspace Dart em [backend/](backend), com os pacotes `sinalacs_server` e `sinalacs_client`.
- A stack atual é Serverpod, não um servidor hand-rolled em `dart:io`.
- O servidor usa PostgreSQL e MQTT. A autenticação real é `auth.loginInstitutional` (ACS) e `onboarding.completeEnrollment` + `auth.loginDevice` (paciente, convite QR + PIN local); `auth.developmentLogin` só existe com `ENABLE_DEV_LOGIN` e não deve ser usado como caminho de produção.
- Colunas clínicas sensíveis (`patients.chronicConditions`, `triage_sessions.answers`, `visits.notes`) são cifradas com AES-256-GCM (pares `*Encrypted`/`*KeyVersion`, chave em `HEALTH_DATA_ENCRYPTION_KEY`).
- A camada de domínio fica em `backend/sinalacs_server/lib/src/application/` e a infraestrutura em `.../infrastructure/`.
- Os modelos e endpoints são definidos com Serverpod; não se deve editar manualmente arquivos gerados em `lib/src/generated/` ou migrações sem regenerar via `serverpod generate` e `serverpod create-migration`.
- Endpoints principais: `auth` (`loginInstitutional`, `loginDevice`, `requestOtp`, `verifyOtp`, `developmentLogin`), `onboarding` (`generateEnrollmentToken`, `completeEnrollment`), `triage.evaluate`, `alerts` (`createRedAlert`, `acknowledge`, `statusFor`), `patients` (`listMicroArea`, `myData`, `myChronicConditions`, `updateChronicConditions`), `visits` (`sync`, `pull`) e `health.check`. Desde a C-05 (#128) o acesso do participante é por convite QR + PIN local (RF24): `completeEnrollment` cria a credencial de dispositivo (`patient_device_credentials`) e `auth.loginDevice` emite a sessão — o login passwordless (RF01) virou Futuro e, sem `SMS_GATEWAY`, `requestOtp` recusa explicitamente.
- MQTT conecta em background após boot, com reconexão exponencial e sem bloquear a API.

### Apps Flutter
- A app do paciente e a app do ACS vivem em [apps/patient](apps/patient) e [apps/acs](apps/acs).
- Ambos usam o cliente gerado `sinalacs_client` por dependência local e não devem depender diretamente de detalhes de implementação do servidor em widgets.
- O app ACS é o mais crítico em termos de offline-first e sincronização: guarda visitas locais, tenta sincronizar em fila e trata conflitos sem perder registros.
- O tema visual é dark mode, com foco em legibilidade e uso de cor restrito a sinal clínico (vermelho, amarelo, verde).
- O app do paciente não deve reintroduzir regras de risco no cliente, com **uma** exceção (C-11, #132): no pilar A, sem login, a autoavaliação roda no aparelho por `SelfAssessmentEngine` (`apps/patient/lib/core/triage/self_assessment.dart`), cópia da árvore do `TriageEngine`. A INV-02 passa a depender das duas serem iguais, e `backend/sinalacs_server/test/unit/self_assessment_parity_test.dart` as compara nas 64 combinações em todo PR (job `serverpod-backend`). Mudou um motor, mude o outro no mesmo PR e suba `selfAssessmentEngineVersion`. Com sessão (pilar B), a classificação continua vindo do backend via `triage.evaluate`.
- Desde a C-10 (#131), o app do paciente tem a ação "Apagar meus dados" (em "Sobre", disponível sem cadastro; `EraseMyDataSection` em `apps/patient/lib/app/app.dart`): apaga o banco local via `PatientLocalDatabase.deleteEverything()` (destruindo a chave do Keystore), cancela as notificações e, com sessão do pilar B, envia `requestDataDeletion` e encerra a sessão antes de voltar ao login. A trilha local de eventos expira em 30 dias na abertura do app (`localEventRetention`, purgada no aquecimento pós-primeiro-quadro); o prazo é **proposto** e depende do TCLE (P-04).
- [apps/admin](apps/admin) (`sinalacs_admin`) é o backoffice administrativo — deixou de ser um esqueleto de pubspec e hoje é um app navegável real, com 4 telas somente leitura (Indicadores, Microáreas, Alertas, Auditoria) atrás de `AdminHomeShell`. Ainda não consome `sinalacs_client`: usa a interface `AdminDataSource`, hoje implementada só por `MockAdminDataSource`, seguindo o mesmo padrão de DI de `PatientBackend`/`AcsBackend`. O login é local e não chama `auth.developmentLogin` (o backend só aceita `role: 'patient'`/`role: 'acs'` hoje). Toda tela que exibe dado sensível registra o próprio acesso via `recordAccess()` antes de renderizar, por exigência de auditoria do PRD §4.2.2. É o único dos três apps com suporte a Flutter Web, e desde a adição da plataforma Android também roda em celular e tablet (`flutter run -d emulator-5554`). O layout segue desktop-first: os pontos de quebra ficam em `lib/app/admin_layout.dart` e o layout compacto é complemento, nunca substituição — os dez testes de widget originais continuam passando sem edição, o que é o que prova isso.

### Infraestrutura local
- O ambiente de desenvolvimento usa Docker Compose com PostgreSQL, Mosquitto, backend e Traefik. O backend é exposto só em HTTPS (`https://localhost/`, TLS terminado no Traefik) e o broker só em MQTT sobre TLS (`localhost:8883`).
- O seed de desenvolvimento roda em quatro etapas (`database-seed`, `health-data-seed`, `acs-credential-seed`, `cpf-hash-seed`); as três últimas existem porque SQL puro não produz valores cifrados, hashes Argon2id nem o HMAC do CPF.
- Há geração local de segredos via [scripts/dev/bootstrap_env.sh](scripts/dev/bootstrap_env.sh); o projeto não possui `.env` versionado.
- O servidor e o broker exigem valores configurados por ambiente; não reaproveitar credenciais do ambiente local em produção.

## Regras de desenvolvimento

### 1) Preserve o contexto do produto
- A solução é orientada por risco clínico e não por roteiros geográficos fixos.
- O foco do MVP é priorização e resposta rápida a urgências.
- O idioma principal da documentação, comentários e textos de UI é o português.

### 2) Respeite a arquitetura escolhida
- Prefira soluções simples e previsíveis alinhadas ao stack já decidido: Flutter + Dart + PostgreSQL + MQTT.
- Não introduzir frameworks ou serviços novos sem justificativa no PRD, stack ou arquitetura do projeto.
- Ao alterar sincronização ou fila offline, preservar retry, deduplicação, conflito e persistência local.

### 3) Preserve invariantes de negócio e segurança
- Microárea deve restringir dados ao território do ACS.
- Red alert não pode ser perdido em silêncio.
- Triagem precisa ser determinística, por árvore de decisão fechada, nunca alterável manualmente.
- Nenhum dado sensível de paciente deve entrar em logs, screenshots, testes, seeds ou configurações compartilhadas.

### 4) Ao criar ou alterar código
- Manter a lógica de domínio separada da infraestrutura.
- Preferir interfaces e casos de uso testáveis, como no padrão de `application/` + `infrastructure/`.
- Evitar acoplamento de widgets e UI com o cliente gerado do backend.
- Quando houver mudança em modelos ou endpoints, gerar a migração correspondente em vez de editar arquivos gerados manualmente.

### 5) Quando o trabalho for de UI
- Manter dark mode, alta legibilidade e baixo ruído visual.
- Usar cores apenas para sinal clínico; não decorar interfaces com vermelho/amarelo/verde sem relação com risco.
- Manter foco em mobile-first e acessibilidade.
- Ao reaproveitar uma cor clínica de preenchimento (`red`/`accent`/`danger`/`yellow`/`green`) como cor de texto/ícone, usar a variante `*OnSurface` (`acs_theme.dart`/`patient_theme.dart`/`admin_theme.dart`) e medir contraste contra a superfície real (`Card`/`surfaceRaised`), não contra o fundo do Scaffold — ver `spec/ux_accessibility_assessment.md` e os testes em `test/contrast_tokens_test.dart` de cada app.

### 6) Quando o trabalho for de backend ou dados
- A operação offline do ACS usa SQLite/SQLCipher e fila local (`offline_visit_queue.dart`); no backend, a sincronização passa pela `SyncFsm`.
- Planejar retry, reconciliação de conflitos e rastreabilidade de eventos.
- Manter a lógica de sincronização e persistência consistentes com o fluxo de visitas do ACS.

## Comandos e validações importantes

Antes do primeiro ambiente local:
```bash
./scripts/dev/bootstrap_env.sh
```

Subir a stack local:
```bash
docker compose up --build
```

Rodar testes do backend:
```bash
cd backend
dart pub get
cd sinalacs_server
dart test
```

Rodar análise do Flutter nos apps:
```bash
cd apps/patient && flutter pub get && flutter analyze && flutter test
cd apps/acs && flutter pub get && flutter analyze && flutter test
cd apps/admin && flutter pub get && flutter analyze && flutter test
cd apps/admin && flutter run -d emulator-5554          # no emulador Android
cd apps/admin && flutter test integration_test -d emulator-5554   # hermético: não precisa da stack
```

Importante:
- `flutter test` é hermético e não substitui validações com stack local real;
- os testes de integração e validação de conexão vivem fora do `flutter test` e utilizam a stack Docker/VM;
- a validação contra a stack real está na skill `validacao-e2e` (`scripts/qa/e2e.sh`, `tool/live_check.dart`, `integration_test` no emulador);
- o CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) roda em toda PR, em push para `main`/`develop` e à mão (`gh workflow run CI --ref <branch>`), e tem nove jobs: `workflow-lint`, `serverpod-backend`, `backend-docker-build`, `patient-app`, `acs-app`, `admin-app`, `coverage-report`, `android-e2e` (único que sobe emulador Android contra a stack) e `admin-android-build` (compila o APK do admin);
- o `workflow-lint` roda actionlint e `scripts/qa/ci_invariants.sh`, que falha se a lista de jobs divergir de `JOBS_DOCUMENTADOS`, se um job sair do runner fixado (`ubuntu-24.04`, nunca `ubuntu-latest`), se uma ação cair abaixo da major em node24 (`checkout@v7`, `setup-java@v6`, `cache@v6`, `upload-artifact@v7`), se o workflow ganhar filtro de `paths` ou perder o grupo de `concurrency` por PR/ref+SHA, se o `pull_request` ganhar qualquer filtro (`branches`, `branches-ignore`, `types` — issue #19), se o `android-e2e` perder a limpeza de `pg_data/`, se a chave do cache de AVD não terminar em `-<RUNNER>`, ou se um check obrigatório tiver `if:`, `continue-on-error: true`, `strategy.matrix` ou `needs:` apontando para fora do conjunto obrigatório (issue #20 — qualquer um desses faz o job reportar `skipped`/verde sem ter rodado, e a proteção de branch conta isso como aprovado). Logo depois roda `scripts/qa/ci_invariants_test.sh`, com fixture positiva e negativa para cada checagem nova, pra essas checagens não ficarem sem teste nenhum;
- `main` e `develop` são protegidas: os 8 checks de `./scripts/qa/ci_invariants.sh --checks-obrigatorios` (todo job exceto `android-e2e`) precisam passar para mesclar, e `main` exige PR; admins ainda podem dar push direto. O `android-e2e` está verde desde as correções de 2026-09-28, mas segue informativo até acumular histórico;
- o script não lê a proteção configurada no GitHub: ao renomear ou criar um job, reaplique-a (ver `CONTRIBUTING.md` › CI e merge), senão as PRs ficam esperando um check que não existe mais;
- migrar para o Ubuntu 26.04 (`ubuntu-latest` migra em 2026-10-19; um ensaio passou 9/9) é uma PR que troca juntos `runs-on`, `RUNNER` e o sufixo da chave do AVD, e precisa de um actionlint que conheça o rótulo `ubuntu-26.04`. Histórico em [docs/ci-audit/2026-09-28-avaliacao-ci-develop.md](docs/ci-audit/2026-09-28-avaliacao-ci-develop.md); lacuna conhecida da guarda na issue #21 (#19 corrigida — o `check_gatilhos` exige `pull_request` sem filtro nenhum, para uma PR contra branch protegida nunca ficar esperando checks que não rodam; #23 corrigida — o grupo de concorrência de push/dispatch leva `github.ref` e o SHA; #24 corrigida — o `check_concorrencia` compara o grupo por igualdade exata com `GRUPO_CONCORRENCIA` em vez de buscar substrings, então mudar o grupo é mudar no mesmo commit o `ci.yml`, essa constante e o `GRUPO_NOVO` de `scripts/qa/ci_invariants_test.sh`; o `scripts/qa/ci_concurrency_act.sh` prova com o `act` o que esse texto avalia, e o `scripts/qa/ci_concurrency_act_test.sh` cobre a sonda (#63); #20 corrigida — ver `check_checks_obrigatorios` e `scripts/qa/ci_invariants_test.sh`; #22 corrigida — `on:` como string/lista é normalizado em vez de quebrar, e uma flag não reconhecida sai com 2 e mensagem de uso em vez de sair calada com 0; #68 corrigida — `push`/`pull_request` que não é dict nem nulo gera uma só mensagem "tem tipo inesperado" em vez de traceback ou de `paths` acusado à toa).

## Observações finais

Este repositório já não é apenas um conjunto de especificações. Ele contém um protótipo funcional validado localmente em stack Docker, com backend, apps reais e infraestrutura mínima operável para desenvolvimento.

O estado atual não é produção: o login institucional guarda credenciais localmente (sem integração com provedor de identidade real), MFA e refresh token foram adiados por decisão registrada em `PROGRESS.md`, não há mTLS no broker (sem certificado de cliente), o backoffice admin não tem backend, e não existe deploy de produção concluído (`backend/DEPLOY.md` é só um caminho de demo free-tier). Mesmo assim, qualquer mudança deve preservar a direção arquitetural do projeto e os invariantes de negócio definidos no PRD.

A documentação do produto, a arquitetura e os comandos de execução já estão no repositório; a implementação deve seguir o que está ali registrado e não inventar novos padrões sem alinhamento técnico e funcional.

## Graphify

Este projeto possui um grafo de conhecimento em [graphify-out](graphify-out), com nós e relações entre arquivos e conceitos.

Quando estiver explorando o código e precisar entender ligações entre módulos, prefira:
- `graphify query "<pergunta>"` quando o grafo existir;
- `graphify path "<A>" "<B>"` para traçar relações;
- `graphify explain "<conceito>"` para foco em um tema específico;
- `graphify update .` após alterações de código para manter o grafo atualizado.

Se o diretório [graphify-out/wiki](graphify-out/wiki) existir, use-o para navegação ampla antes de navegar por arquivos isolados.
