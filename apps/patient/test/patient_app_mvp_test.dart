
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart' show Clipboard, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:sinalacs_client/sinalacs_client.dart'
    show
        AlertStatus,
        AlertStatusResult,
        ConsentPurpose,
        DataSubjectRequestStatus,
        DataSubjectRequestType,
        PatientConsentRecord,
        PatientDataOverview,
        PatientDataSubjectRequestRecord,
        PatientRiskEvent,
        RiskLevel;
import 'package:sinalacs_patient/app/app.dart';
import 'package:sinalacs_patient/app/legal_screens.dart';
import 'package:sinalacs_patient/app/local_protection_notice.dart';
import 'package:sinalacs_patient/app/reminder_consent_card.dart';
import 'package:sinalacs_patient/core/consent/consent_preferences.dart';
import 'package:sinalacs_patient/core/network/backend_client.dart';
import 'package:sinalacs_patient/core/push/push_token_source.dart';
import 'package:sinalacs_patient/core/network/backend_scope.dart';
import 'package:sinalacs_patient/core/privacy/location_hash.dart';
import 'package:sinalacs_patient/core/services/theme_controller.dart';
import 'package:sinalacs_patient/core/reminders/reminder.dart';
import 'package:sinalacs_patient/core/reminders/reminder_scheduler.dart';
import 'package:sinalacs_patient/core/reminders/reminder_store.dart';
import 'package:sinalacs_patient/core/storage/local_data_control.dart';
import 'package:sinalacs_patient/core/storage/local_database_key.dart';

import 'support/fake_patient_backend.dart';
import 'support/fake_device_credential_store.dart';
import 'support/semantics_scan.dart';

/// Duplo de [ReminderStore] em memória — evita SQLite real no teste de
/// widget, mesmo padrão de `_FixedLocationReader`/`FakePatientBackend`.
class _FixedPushSource implements PushTokenSource {
  const _FixedPushSource(this.device);

  final PushDevice device;

  @override
  Future<PushDevice?> currentDevice() async => device;
}

class _InMemoryReminderStore implements ReminderStore {
  final _items = <int, Reminder>{};
  int _nextId = 1;

  @override
  Future<List<Reminder>> list() async => _items.values.toList()
    ..sort((a, b) => a.hour != b.hour ? a.hour - b.hour : a.minute - b.minute);

  @override
  Future<Reminder> save(Reminder reminder) async {
    if (reminder.id == 0) {
      final created = Reminder(
        id: _nextId++,
        label: reminder.label,
        hour: reminder.hour,
        minute: reminder.minute,
        active: reminder.active,
      );
      _items[created.id] = created;
      return created;
    }
    _items[reminder.id] = reminder;
    return reminder;
  }

  @override
  Future<void> delete(int id) async {
    _items.remove(id);
  }
}

/// Duplo de [ReminderScheduler] que só registra as chamadas recebidas —
/// nunca fala com `flutter_local_notifications`/canal de plataforma.
class _RecordingReminderScheduler implements ReminderScheduler {
  final scheduled = <int>[];
  final cancelled = <int>[];

  @override
  Future<void> schedule(Reminder reminder) async {
    scheduled.add(reminder.id);
  }

  @override
  Future<void> cancel(int reminderId) async {
    cancelled.add(reminderId);
  }

  var cancelAllCalls = 0;

  @override
  Future<void> cancelAll() async => cancelAllCalls++;

  @override
  Future<void> rescheduleAll(List<Reminder> active) async {
    await cancelAll();
    for (final r in active) {
      await schedule(r);
    }
  }

  var permissionRequests = 0;

  @override
  Future<void> requestPermission() async => permissionRequests++;
}

/// Duplo de [ReminderScheduler] que sempre lança — simula uma falha real do
/// plugin de notificações (`flutter_local_notifications` fala com código
/// nativo; pode falhar em dispositivo por motivos fora do controle da tela),
/// para provar que `RemindersScreen` trata o erro em vez de deixá-lo subir.
class _ThrowingReminderScheduler implements ReminderScheduler {
  @override
  Future<void> schedule(Reminder reminder) => throw StateError('falha simulada do agendador');

  @override
  Future<void> cancel(int reminderId) => throw StateError('falha simulada do agendador');

  @override
  Future<void> cancelAll() => throw StateError('falha simulada do agendador');

  @override
  Future<void> rescheduleAll(List<Reminder> active) => throw StateError('falha simulada do agendador');

  // Nunca lança, como o real: a falha simulada é a do agendamento.
  @override
  Future<void> requestPermission() async {}
}

/// Duplo de [ReminderStore] que lê normalmente (delega a um
/// [_InMemoryReminderStore] real) mas lança em toda escrita — simula, por
/// exemplo, o disco cheio ou uma falha do SQLite em dispositivo real.
class _ThrowingReminderStore implements ReminderStore {
  _ThrowingReminderStore(this._delegate);

  final ReminderStore _delegate;

  @override
  Future<List<Reminder>> list() => _delegate.list();

  @override
  Future<Reminder> save(Reminder reminder) => throw StateError('falha simulada do store');

  @override
  Future<void> delete(int id) => throw StateError('falha simulada do store');
}

/// Duplo de [ConsentPreferences] com resposta fixa — por padrão simula
/// consentimento concedido, o cenário que os testes existentes de
/// `RemindersScreen` (criados antes deste consentimento existir) já
/// assumem implicitamente.
class _FixedConsentPreferences implements ConsentPreferences {
  _FixedConsentPreferences({this.granted = true});

  bool? granted;

  @override
  Future<bool?> localRemindersGranted() async => granted;

  @override
  Future<void> saveLocalRemindersConsent(bool value) async => granted = value;
}

/// [_FixedConsentPreferences] cuja gravação demora um pouco e conta as chamadas:
/// deixa um segundo toque chegar enquanto a primeira decisão ainda está em curso.
class _CountingSlowConsentPreferences extends _FixedConsentPreferences {
  _CountingSlowConsentPreferences({super.granted});

  int saveCalls = 0;

  @override
  Future<void> saveLocalRemindersConsent(bool value) async {
    saveCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    granted = value;
  }
}

/// Duplo de [LocalDataControl] (R12): a tela de lembretes depende só desta
/// interface, nunca do `PatientLocalDatabase` concreto.
class _FakeLocalDataControl implements LocalDataControl {
  _FakeLocalDataControl({this.recovered = false});

  bool recovered;
  bool _noticePending = true;
  int retryCalls = 0;
  int deleteCalls = 0;

  /// O que acontece no próximo `retryOpen`/`deleteEverything`.
  void Function()? onRetry;
  void Function()? onDelete;

  @override
  bool get recoveredFromLostKey => recovered;

  @override
  bool consumeRecoveryNotice() {
    if (!recovered || !_noticePending) return false;
    _noticePending = false;
    return true;
  }

  @override
  Future<void> retryOpen() async {
    retryCalls++;
    onRetry?.call();
  }

  @override
  Future<void> deleteEverything() async {
    deleteCalls++;
    onDelete?.call();
  }
}

/// Banco local que não abre enquanto [unavailable] for `true`: as duas lojas
/// lançam [LocalDatabaseUnavailableException], como as reais.
class _SwitchableLocalData {
  bool unavailable = true;
  final reminders = _InMemoryReminderStore();
  final consent = _FixedConsentPreferences(granted: true);

  ReminderStore get store => _GuardedReminderStore(this);
  ConsentPreferences get preferences => _GuardedConsentPreferences(this);

  void check() {
    if (unavailable) throw const LocalDatabaseUnavailableException();
  }
}

class _GuardedReminderStore implements ReminderStore {
  _GuardedReminderStore(this._data);

  final _SwitchableLocalData _data;

  @override
  Future<List<Reminder>> list() async {
    _data.check();
    return _data.reminders.list();
  }

  @override
  Future<Reminder> save(Reminder reminder) async {
    _data.check();
    return _data.reminders.save(reminder);
  }

  @override
  Future<void> delete(int id) async {
    _data.check();
    return _data.reminders.delete(id);
  }
}

class _GuardedConsentPreferences implements ConsentPreferences {
  _GuardedConsentPreferences(this._data);

  final _SwitchableLocalData _data;

  @override
  Future<bool?> localRemindersGranted() async {
    _data.check();
    return _data.consent.localRemindersGranted();
  }

  @override
  Future<void> saveLocalRemindersConsent(bool granted) async {
    _data.check();
    return _data.consent.saveLocalRemindersConsent(granted);
  }
}

/// Duplo de [LocationReader] com leitura fixa, para testar como a tela reage
/// a cada estado sem depender de canal de plataforma (GPS real).
class _FixedLocationReader implements LocationReader {
  _FixedLocationReader(this.reading);

  final LocationReading reading;
  int calls = 0;

  @override
  Future<LocationReading> read({Duration timeout = const Duration(seconds: 8)}) async {
    calls++;
    return reading;
  }
}

/// Responde "não" a todos os sintomas menos [yesTo], e conclui a triagem.
Future<void> answerTriage(
  WidgetTester tester, {
  Set<TriageSymptom> yesTo = const <TriageSymptom>{},
}) async {
  for (final symptom in TriageSymptom.values) {
    final key = yesTo.contains(symptom) ? symptom.key : '${symptom.key}_no';
    await tester.tap(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('submit_triage')));
    await tester.pumpAndSettle();
  }
}

/// Percorre o acesso do participante (RF24): o PIN libera a credencial de
/// dispositivo guardada pelo duplo de teste e `auth.loginDevice` abre a
/// sessão. É o mesmo ponto de entrada que os testes usavam quando a tela era
/// o login passwordless (RF01).
const _pinDeTeste = '284637';

FakeDeviceCredentialStore _storeComCredencial() => FakeDeviceCredentialStore()
  ..enrollForTest(
    deviceId: '00000000-0000-4000-8000-0000000000e1',
    secret: 'segredo-sintetico-mvp',
    pin: _pinDeTeste,
  );

Future<void> login(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('pin_field')), _pinDeTeste);
  await tester.tap(find.byKey(const Key('pin_unlock_button')));
  await tester.pumpAndSettle();
}

/// Abre "Perfil clínico" pelo menu "Mais" — a tela não tem aba própria na
/// navegação principal.
Future<void> openClinicalProfile(WidgetTester tester) async {
  await tester.tap(find.text('Mais'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Perfil clínico'));
  await tester.pumpAndSettle();
}

/// Abre "Meus dados" pelo menu "Mais".
///
/// A tela é um `ListView` preguiçoso e, com os interruptores de consentimento,
/// passou da altura da superfície padrão de teste (800x600): o histórico e o
/// segundo interruptor ficavam fora da área construída, e nenhum `find` os via.
/// Uma superfície alta mantém a tela inteira construída.
Future<void> openMyData(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.tap(find.text('Mais'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Meus dados'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('deve autenticar no backend antes de abrir a triagem', (tester) async {
    final backend = FakePatientBackend();
    await tester.pumpWidget(SinalAcsApp(
      backend: backend,
      deviceCredentials: _storeComCredencial(),
      locationReader: _FixedLocationReader(
        const LocationUnavailable(LocationUnavailableReason.unknown),
      ),
    ));

    expect(find.text('SinalACS'), findsOneWidget);
    expect(find.text('Acesso do participante'), findsOneWidget);

    await login(tester);

    expect(backend.deviceLogins, hasLength(1));
    expect(find.text('Triagem rápida'), findsOneWidget);
  });

  testWidgets('não deve avançar quando a autenticação falha', (tester) async {
    final handle = tester.ensureSemantics();
    final backend = FakePatientBackend(
      loginDeviceFailure: const BackendFailure('Sem conexão com o servidor.'),
    );
    await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));

    await login(tester);

    // A tela antiga navegava incondicionalmente; a regressão que este teste
    // protege é justamente entrar no app sem ter falado com o servidor.
    expect(find.text('Triagem rápida'), findsNothing);
    expect(find.byKey(const Key('login_error')), findsOneWidget);
    expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
    // SC 4.1.3: o erro aparece sem mover o foco — sem `liveRegion` um leitor
    // de tela nunca saberia que o login falhou.
    final semantics = tester.getSemantics(find.byKey(const Key('login_error')));
    expect(semantics.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });

  testWidgets('deve enviar os sintomas ao servidor e exibir o risco recebido', (tester) async {
    // Amarelo, e não vermelho: desde a C-04 o vermelho vira a orientação
    // "Ligar 192" (provada em `call_192_test.dart`), sem cartão de risco.
    final backend = FakePatientBackend(risk: RiskLevel.yellow);
    await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));

    await login(tester);
    await answerTriage(tester, yesTo: {TriageSymptom.chestPain});

    expect(backend.triageCalls, hasLength(1));
    expect(backend.triageCalls.single, {
      'chestPain': true,
      'difficultyBreathing': false,
      'fever': false,
      'persistentVomiting': false,
      'bleeding': false,
      'severeWeakness': false,
    });
    expect(find.text('Procurar atendimento'), findsOneWidget);
  });

  testWidgets('deve exibir o risco do servidor mesmo quando contraria o sintoma informado', (tester) async {
    // O app não tem regra de risco própria: exibe o que o motor determinístico
    // do servidor devolveu. Se a tela recalculasse localmente, este teste
    // mostraria "Vermelho" e falharia.
    final backend = FakePatientBackend(risk: RiskLevel.green);
    await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));

    await login(tester);
    await answerTriage(tester, yesTo: {TriageSymptom.chestPain});

    expect(find.text('Cuidar-se em casa'), findsOneWidget);
    expect(find.text('Risco: Vermelho'), findsNothing);
  });

  testWidgets('deve reusar a chave de idempotência quando o envio do alerta falha', (tester) async {
    final backend = FakePatientBackend(
      alertFailure: const BackendFailure('Sem conexão com o servidor.'),
    );
    await tester.pumpWidget(SinalAcsApp(
      backend: backend,
      deviceCredentials: _storeComCredencial(),
      locationReader: _FixedLocationReader(
        const LocationUnavailable(LocationUnavailableReason.unknown),
      ),
    ));

    await login(tester);

    // Vai para a aba de urgência.
    await tester.tap(find.text('Contato'));
    await tester.pumpAndSettle();

    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.tap(find.byKey(const Key('panic_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar pedido'));
      await tester.pumpAndSettle();
    }

    expect(backend.idempotencyKeys, hasLength(2));
    // Duas tentativas da MESMA emergência precisam levar a mesma chave, senão o
    // retry cria um segundo alerta vermelho no servidor.
    expect(backend.idempotencyKeys.first, backend.idempotencyKeys.last);
  });

  testWidgets('deve anexar o hash e a célula de localização quando a permissão é concedida', (tester) async {
    final backend = FakePatientBackend();
    final locationReader =
        _FixedLocationReader(const LocationAvailable('abc123456789', '-2356:-4664'));
    await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial(), locationReader: locationReader));

    await login(tester);
    await tester.tap(find.text('Contato'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panic_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar pedido'));
    await tester.pumpAndSettle();

    expect(locationReader.calls, 1);
    expect(backend.locationHashes.single, 'abc123456789');
    expect(backend.locationCells.single, '-2356:-4664');
    expect(find.text('Localização anexada ao pedido.'), findsOneWidget);
  });

  for (final reason in LocationUnavailableReason.values) {
    testWidgets(
      'deve enviar o alerta com hash desconhecido e avisar a pessoa quando a localização está indisponível '
      '(${reason.name})',
      (tester) async {
        final backend = FakePatientBackend();
        final locationReader = _FixedLocationReader(LocationUnavailable(reason));
        await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial(), locationReader: locationReader));

        await login(tester);
        await tester.tap(find.text('Contato'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('panic_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enviar pedido'));
        await tester.pumpAndSettle();

        // Alerta vermelho nunca pode ser perdido em silêncio por falta de
        // GPS: precisa ter sido enviado mesmo assim.
        expect(backend.locationHashes.single, unknownLocationHash);
        // Sem leitura de GPS não há célula para desenhar no mapa do ACS.
        expect(backend.locationCells.single, isNull);
        expect(find.text('Pedido enviado ao agente. Acompanhe a resposta na aba Status.'), findsOneWidget);
        // A UI precisa dizer isso explicitamente — nunca mascarar como se
        // uma coordenada válida tivesse sido usada.
        expect(
          find.text('Localização indisponível — o pedido será enviado mesmo assim.'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('o estado do alerta de emergência é anunciado ao leitor de tela', (tester) async {
    // É a confirmação de que o alerta chegou à equipe — o ponto mais crítico
    // do app para um leitor de tela anunciar sem depender de a pessoa
    // varrer a tela de novo.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(SinalAcsApp(
      backend: FakePatientBackend(),
      deviceCredentials: _storeComCredencial(),
      locationReader: _FixedLocationReader(
        const LocationUnavailable(LocationUnavailableReason.unknown),
      ),
    ));

    await login(tester);
    await tester.tap(find.text('Contato'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panic_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar pedido'));
    await tester.pumpAndSettle();

    final semantics = tester.getSemantics(find.text('Pedido enviado ao agente. Acompanhe a resposta na aba Status.'));
    expect(semantics.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });

  testWidgets('o botão do pedido de contato é UM nó, com o texto visível e a ação de toque', (tester) async {
    // WCAG 2.5.3 + 4.1.2. Um `Semantics` em volta de um botão de verdade não
    // funde com ele: cria um nó próprio, com papel de botão e sem ação,
    // anunciado ANTES do botão real. Desde a C-04 o botão não tem `Semantics`
    // em volta: o nome acessível é o texto visível.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(SinalAcsApp(
      backend: FakePatientBackend(),
      deviceCredentials: _storeComCredencial(),
      locationReader: _FixedLocationReader(
        const LocationUnavailable(LocationUnavailableReason.unknown),
      ),
    ));

    await login(tester);
    await tester.tap(find.text('Contato'));
    await tester.pumpAndSettle();

    // A varredura vem primeiro: é ela que acusa um nó inerte na árvore inteira.
    expectNenhumBotaoInerte(tester);

    final no = tester.getSemantics(find.byKey(const Key('panic_button')));
    final dados = no.getSemanticsData();
    expect(dados.label, contains('Pedir contato ao agente'));
    // Nenhum rótulo de urgência no nome acessível (P-09).
    expect(dados.label.toLowerCase(), isNot(contains('emergência')));
    expect(dados.label.toLowerCase(), isNot(contains('alerta')));
    expect(dados.hasAction(SemanticsAction.tap), isTrue);
    expect(no.rect.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('deve expor rótulo semântico e alvo de toque acessível no fluxo do paciente', (tester) async {
    // `getSemantics` abaixo só acha nó com a árvore semântica ligada.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(SinalAcsApp(backend: FakePatientBackend(), deviceCredentials: _storeComCredencial()));
    await tester.pumpAndSettle();

    final unlockButton = tester.widget<FilledButton>(find.byKey(const Key('pin_unlock_button')));
    final minimumSize = unlockButton.style?.minimumSize?.resolve({}) ?? const Size(0, 0);

    // WCAG 2.5.3 (Label in Name, nível A): o nome acessível é o texto visível do
    // botão, exposto pelo próprio botão — o `Semantics` que existia aqui com o
    // rótulo "Entrar na triagem do paciente" não fundia com ele, e sim criava um
    // segundo nó, sem ação de toque, anunciado ANTES do botão real (WCAG 4.1.2).
    //
    // Com `String`, `bySemanticsLabel` casa por **igualdade exata**
    // (`finders.dart`: `pattern == propertyValue`), não por *contains*: igualdade
    // é mais forte do que contenção, então a asserção vale — mas quem
    // acrescentar algo ao texto visível ("Entrar agora") vê esta linha falhar
    // mesmo com o rótulo contendo o texto. Com `RegExp` o finder casa por
    // `hasMatch`.
    expect(find.bySemanticsLabel('Entrar'), findsOneWidget);
    expect(find.bySemanticsLabel('Entrar na triagem do paciente'), findsNothing);
    // A varredura substitui a asserção de `tap` que ficava aqui. Aquela era
    // verde também com o defeito — nela, o nó que carrega o nome é justamente o
    // inerte, e o que responde ao toque é o filho — e prendia um invariante
    // ("o nó que carrega o nome do botão tem de ser o que responde ao toque")
    // que ela não testava. A varredura prende a classe, na árvore inteira.
    expectNenhumBotaoInerte(tester);

    expect(minimumSize.height, greaterThanOrEqualTo(48));
    expect(minimumSize.width, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('a tela de login atende às diretrizes de contraste e alvo de toque do Flutter', (tester) async {
    // Substitui a auditoria manual no WebAIM/TalkBack do relatório anterior
    // por uma verificação determinística que o CI roda sozinho.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(SinalAcsApp(backend: FakePatientBackend(), deviceCredentials: _storeComCredencial()));

    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('a varredura de nós inertes detecta o que promete detectar', () {
    // Sem isto, a varredura poderia estar olhando uma árvore que não montou e
    // passando para todo mundo — o mesmo modo de falha silenciosa que ela
    // existe para pegar. O app admin guarda o detector de overflow dele do
    // mesmo jeito (`layout_harness_sanity_test.dart`).
    testWidgets('acusa o "botão" sem ação de toque', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Semantics(
            label: 'Rótulo de botão',
            button: true,
            child: SizedBox(
              width: 200,
              height: 60,
              child: FilledButton(onPressed: () {}, child: const Text('Visível')),
            ),
          ),
        ),
      ));

      final achados = botoesInertes(tester);
      expect(achados, hasLength(1));
      expect(achados.single, contains('Rótulo de botão'));
      handle.dispose();
    });

    testWidgets('não acusa controle legitimamente desabilitado', (tester) async {
      // `onPressed: null` também é `isButton` sem ação de toque, mas declara
      // `isEnabled: false` e o leitor de tela anuncia "desativado". Uma
      // varredura que acusasse isto apontaria defeito em toda tela com um botão
      // desabilitado — e seria apagada.
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: FilledButton(onPressed: null, child: Text('Indisponível agora'))),
      ));

      expect(botoesInertes(tester), isEmpty);
      handle.dispose();
    });

    testWidgets('não passa em silêncio quando não há o que medir', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));

      expect(() => botoesInertes(tester), throwsA(isA<TestFailure>()));
      handle.dispose();
    });
  });

  group('Lembretes locais (RF06)', () {
    Widget buildRemindersScreen(
      ReminderStore store,
      ReminderScheduler scheduler, {
      ConsentPreferences? consentPreferences,
      LocalDataControl? localData,
      PatientBackend? backend,
    }) {
      final shell = RemindersScope(
        store: store,
        scheduler: scheduler,
        consentPreferences: consentPreferences ?? _FixedConsentPreferences(),
        localData: localData,
        child: PatientHomeShell(
          themeController: ThemeController(),
          initialDestination: PatientDestination.reminders,
        ),
      );
      return MaterialApp(
        home: backend == null ? shell : BackendScope(backend: backend, child: shell),
      );
    }

    testWidgets('abre vazia quando não há lembretes cadastrados (sem lista fixa de exemplo)', (tester) async {
      await tester.pumpWidget(buildRemindersScreen(_InMemoryReminderStore(), _RecordingReminderScheduler()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reminders_empty_state')), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
    });

    testWidgets('criar um lembrete grava no store e agenda a notificação', (tester) async {
      final store = _InMemoryReminderStore();
      final scheduler = _RecordingReminderScheduler();
      await tester.pumpWidget(buildRemindersScreen(store, scheduler));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('reminders_add_button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reminder_label_field')), 'Losartana 50 mg');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reminder_save_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reminders_empty_state')), findsNothing);
      expect(find.textContaining('Losartana 50 mg'), findsOneWidget);

      final saved = await store.list();
      expect(saved, hasLength(1));
      expect(scheduler.scheduled, [saved.single.id]);
      // #153: a permissão de notificações é pedida aqui, no ato de criar um
      // lembrete, e não na partida do app.
      expect(scheduler.permissionRequests, 1);
    });

    testWidgets('lista vazia, formulário e lista com lembrete passam nas diretrizes (RNF05, #137)', (tester) async {
      // Mesmas verificações do call_192_test.dart, mais a varredura de nós
      // "botão" sem ação de toque. Limite: buildRemindersScreen usa o tema
      // padrão do MaterialApp, então o contraste aqui não mede as cores do app.
      Future<void> verificarDiretrizes() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expectNenhumBotaoInerte(tester);
      }

      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildRemindersScreen(_InMemoryReminderStore(), _RecordingReminderScheduler()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reminders_empty_state')), findsOneWidget);
      await verificarDiretrizes();

      await tester.tap(find.byKey(const Key('reminders_add_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reminder_label_field')), findsOneWidget);
      await verificarDiretrizes();

      await tester.enterText(find.byKey(const Key('reminder_label_field')), 'Losartana 50 mg');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reminder_save_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Losartana 50 mg'), findsOneWidget);
      await verificarDiretrizes();

      handle.dispose();
    });

    testWidgets('alternar o switch active grava a mudança e agenda/cancela de acordo', (tester) async {
      final store = _InMemoryReminderStore();
      final seeded = await store.save(
        const Reminder(id: 0, label: 'Metformina 850 mg', hour: 7, minute: 0, active: true),
      );
      final scheduler = _RecordingReminderScheduler();
      await tester.pumpWidget(buildRemindersScreen(store, scheduler));
      await tester.pumpAndSettle();

      final switchKey = Key('reminder_switch_${seeded.id}');
      expect(find.text('Ativo'), findsOneWidget);

      await tester.tap(find.byKey(switchKey));
      await tester.pumpAndSettle();

      expect(find.text('Pausado'), findsOneWidget);
      expect(scheduler.cancelled, [seeded.id]);
      // Abrir a tela e pausar não pedem a permissão (#153).
      expect(scheduler.permissionRequests, 0);
      final afterToggleOff = await store.list();
      expect(afterToggleOff.single.active, isFalse);

      await tester.tap(find.byKey(switchKey));
      await tester.pumpAndSettle();

      expect(find.text('Ativo'), findsOneWidget);
      expect(scheduler.scheduled, [seeded.id]);
      expect(scheduler.permissionRequests, 1);
      final afterToggleOn = await store.list();
      expect(afterToggleOn.single.active, isTrue);
    });

    testWidgets('excluir um lembrete remove do store e cancela a notificação', (tester) async {
      final store = _InMemoryReminderStore();
      final seeded = await store.save(
        const Reminder(id: 0, label: 'Pesagem de rotina', hour: 9, minute: 0, active: true),
      );
      final scheduler = _RecordingReminderScheduler();
      await tester.pumpWidget(buildRemindersScreen(store, scheduler));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('reminder_delete_${seeded.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reminders_empty_state')), findsOneWidget);
      expect(await store.list(), isEmpty);
      expect(scheduler.cancelled, [seeded.id]);
      expect(scheduler.permissionRequests, 0);
    });

    group('tratamento de erro nas escritas', () {
      testWidgets('falha do store ao salvar (toggle) mostra erro inline e não corrompe a lista', (tester) async {
        final inner = _InMemoryReminderStore();
        final seeded = await inner.save(
          const Reminder(id: 0, label: 'Metformina 850 mg', hour: 7, minute: 0, active: false),
        );
        final store = _ThrowingReminderStore(inner);
        await tester.pumpWidget(buildRemindersScreen(store, _RecordingReminderScheduler()));
        await tester.pumpAndSettle();

        // O aviso de proteção local empurra a lista para baixo, para fora da
        // superfície padrão de 800x600: uma superfície mais alta a mantém visível.
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('reminder_switch_${seeded.id}')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reminders_error')), findsOneWidget);
        // A escrita falhou antes de qualquer `setState`: a tela continua
        // mostrando o estado anterior (persistido), não uma mudança fantasma.
        expect(find.text('Pausado'), findsOneWidget);
        expect(find.text('Ativo'), findsNothing);
      });

      testWidgets('falha do agendador ao agendar (criar) mostra erro inline e não insere na lista', (tester) async {
        final store = _InMemoryReminderStore();
        await tester.pumpWidget(buildRemindersScreen(store, _ThrowingReminderScheduler()));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('reminders_add_button')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('reminder_label_field')), 'Losartana 50 mg');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reminder_save_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reminders_error')), findsOneWidget);
        // O store já gravou (a exceção veio do agendador, chamado depois),
        // mas a tela não atualizou a lista local — sem exceção não tratada,
        // sem lista incoerente exibida.
        expect(find.textContaining('Losartana 50 mg'), findsNothing);
        expect(find.byKey(const Key('reminders_empty_state')), findsOneWidget);
      });

      testWidgets('falha do agendador ao cancelar (excluir) mostra erro inline e mantém o lembrete visível', (tester) async {
        final store = _InMemoryReminderStore();
        final seeded = await store.save(
          const Reminder(id: 0, label: 'Pesagem de rotina', hour: 9, minute: 0, active: true),
        );
        await tester.pumpWidget(buildRemindersScreen(store, _ThrowingReminderScheduler()));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('reminder_delete_${seeded.id}')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reminders_error')), findsOneWidget);
        // O cancelamento no agendador falhou depois de o store já ter
        // apagado o registro; a tela não removeu o item da lista exibida
        // (evita a pessoa achar que o lembrete sumiu quando a notificação
        // agendada pode continuar ativa no aparelho).
        expect(find.byKey(Key('reminder_tile_${seeded.id}')), findsOneWidget);
      });
    });

    group('consentimento recusado (LGPD)', () {
      testWidgets('recusa registrada bloqueia a criação e nunca chama o agendador', (tester) async {
        final store = _InMemoryReminderStore();
        final scheduler = _RecordingReminderScheduler();
        await tester.pumpWidget(buildRemindersScreen(
          store,
          scheduler,
          consentPreferences: _FixedConsentPreferences(granted: false),
        ));
        await tester.pumpAndSettle();

        final addButton = tester.widget<IconButton>(find.byKey(const Key('reminders_add_button')));
        expect(addButton.onPressed, isNull);

        expect(find.byKey(const Key('reminders_consent_denied_banner')), findsOneWidget);
        expect(scheduler.scheduled, isEmpty);
        expect(await store.list(), isEmpty);
      });

      testWidgets('recusa registrada bloqueia reativar um lembrete existente', (tester) async {
        final store = _InMemoryReminderStore();
        final seeded = await store.save(
          const Reminder(id: 0, label: 'Metformina 850 mg', hour: 7, minute: 0, active: false),
        );
        final scheduler = _RecordingReminderScheduler();
        await tester.pumpWidget(buildRemindersScreen(
          store,
          scheduler,
          consentPreferences: _FixedConsentPreferences(granted: false),
        ));
        await tester.pumpAndSettle();

        // O aviso de proteção local empurra a lista para baixo, para fora da
        // superfície padrão de 800x600: uma superfície mais alta a mantém visível.
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('reminder_switch_${seeded.id}')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reminders_error')), findsOneWidget);
        expect(scheduler.scheduled, isEmpty);
        final after = await store.list();
        expect(after.single.active, isFalse);
      });

      testWidgets('consentimento concedido continua permitindo criar e agendar normalmente', (tester) async {
        final store = _InMemoryReminderStore();
        final scheduler = _RecordingReminderScheduler();
        await tester.pumpWidget(buildRemindersScreen(
          store,
          scheduler,
          consentPreferences: _FixedConsentPreferences(granted: true),
        ));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reminders_consent_denied_banner')), findsNothing);

        await tester.tap(find.byKey(const Key('reminders_add_button')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('reminder_label_field')), 'Losartana 50 mg');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reminder_save_button')));
        await tester.pumpAndSettle();

        final saved = await store.list();
        expect(saved, hasLength(1));
        expect(scheduler.scheduled, [saved.single.id]);
      });

      testWidgets('consentimento ausente mostra o cartão; Autorizo grava true e some', (tester) async {
        final store = _InMemoryReminderStore();
        final scheduler = _RecordingReminderScheduler();
        final prefs = _FixedConsentPreferences(granted: null);
        await tester.pumpWidget(buildRemindersScreen(store, scheduler, consentPreferences: prefs));
        await tester.pumpAndSettle();

        expect(find.byType(ReminderConsentCard), findsOneWidget);
        expect(find.text('Autorizar lembretes neste aparelho?'), findsOneWidget);
        expect(tester.widget<IconButton>(find.byKey(const Key('reminders_add_button'))).onPressed, isNull);
        // Alvos de toque ≥ 48 dp (WCAG 2.5.5).
        for (final key in ['reminder_consent_grant', 'reminder_consent_deny']) {
          final size = tester.getSize(find.byKey(Key(key)));
          expect(size.height, greaterThanOrEqualTo(48));
          expect(size.width, greaterThanOrEqualTo(48));
        }

        await tester.tap(find.byKey(const Key('reminder_consent_grant')));
        await tester.pumpAndSettle();

        expect(prefs.granted, isTrue);
        expect(find.byType(ReminderConsentCard), findsNothing);
        expect(tester.widget<IconButton>(find.byKey(const Key('reminders_add_button'))).onPressed, isNotNull);
        expect(scheduler.scheduled, isEmpty);
      });

      testWidgets('dois toques rápidos em "Autorizar lembretes" gravam uma vez e chamam updateConsent uma vez',
          (tester) async {
        final backend = FakePatientBackend();
        await backend.seedSession();
        final prefs = _CountingSlowConsentPreferences(granted: false);
        await tester.pumpWidget(buildRemindersScreen(
          _InMemoryReminderStore(),
          _RecordingReminderScheduler(),
          consentPreferences: prefs,
          backend: backend,
        ));
        await tester.pumpAndSettle();

        final authorize = find.byKey(const Key('reminders_authorize'));
        await tester.tap(authorize);
        await tester.tap(authorize, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(prefs.saveCalls, 1);
        expect(prefs.granted, isTrue);
        expect(backend.updateConsentCalls, [(purpose: ConsentPurpose.localReminders, granted: true)]);
      });

      testWidgets('Não autorizo grava false e nenhum lembrete é agendado', (tester) async {
        final store = _InMemoryReminderStore();
        await store.save(const Reminder(id: 0, label: 'Metformina 850 mg', hour: 7, minute: 0, active: false));
        final scheduler = _RecordingReminderScheduler();
        final prefs = _FixedConsentPreferences(granted: null);
        await tester.pumpWidget(buildRemindersScreen(store, scheduler, consentPreferences: prefs));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('reminder_consent_deny')));
        await tester.pumpAndSettle();

        expect(prefs.granted, isFalse);
        expect(find.byType(ReminderConsentCard), findsNothing);
        expect(find.byKey(const Key('reminders_authorize')), findsOneWidget);
        expect(scheduler.scheduled, isEmpty);
        expect(tester.widget<IconButton>(find.byKey(const Key('reminders_add_button'))).onPressed, isNull);
      });

      testWidgets('com recusa gravada, o cartão não aparece e "Autorizar lembretes" grava true', (tester) async {
        final store = _InMemoryReminderStore();
        final scheduler = _RecordingReminderScheduler();
        final prefs = _FixedConsentPreferences(granted: false);
        await tester.pumpWidget(buildRemindersScreen(store, scheduler, consentPreferences: prefs));
        await tester.pumpAndSettle();

        expect(find.byType(ReminderConsentCard), findsNothing);
        expect(find.text('Autorizar lembretes'), findsOneWidget);
        expect(tester.getSize(find.byKey(const Key('reminders_authorize'))).height, greaterThanOrEqualTo(48));

        await tester.tap(find.byKey(const Key('reminders_authorize')));
        await tester.pumpAndSettle();

        expect(prefs.granted, isTrue);
        expect(find.byKey(const Key('reminders_authorize')), findsNothing);
        expect(find.byKey(const Key('reminders_consent_denied_banner')), findsNothing);
        expect(tester.widget<IconButton>(find.byKey(const Key('reminders_add_button'))).onPressed, isNotNull);
      });

      testWidgets('sem sessão, a decisão do cartão fica só no aparelho', (tester) async {
        final backend = FakePatientBackend();
        final prefs = _FixedConsentPreferences(granted: null);
        await tester.pumpWidget(buildRemindersScreen(
          _InMemoryReminderStore(),
          _RecordingReminderScheduler(),
          consentPreferences: prefs,
          backend: backend,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('reminder_consent_grant')));
        await tester.pumpAndSettle();

        expect(prefs.granted, isTrue);
        expect(backend.updateConsentCalls, isEmpty);
      });

      testWidgets('com sessão, a decisão do cartão chama updateConsent(localReminders)', (tester) async {
        final backend = FakePatientBackend();
        await backend.seedSession();
        final prefs = _FixedConsentPreferences(granted: null);
        await tester.pumpWidget(buildRemindersScreen(
          _InMemoryReminderStore(),
          _RecordingReminderScheduler(),
          consentPreferences: prefs,
          backend: backend,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('reminder_consent_deny')));
        await tester.pumpAndSettle();
        expect(backend.updateConsentCalls, [(purpose: ConsentPurpose.localReminders, granted: false)]);

        await tester.tap(find.byKey(const Key('reminders_authorize')));
        await tester.pumpAndSettle();
        expect(backend.updateConsentCalls.last, (purpose: ConsentPurpose.localReminders, granted: true));
        expect(prefs.granted, isTrue);
      });

      testWidgets('com sessão, falha no servidor não desfaz a decisão local', (tester) async {
        final backend = FakePatientBackend()
          ..updateConsentFailure = const BackendFailure('fora do ar', isRecoverable: true);
        await backend.seedSession();
        final prefs = _FixedConsentPreferences(granted: null);
        await tester.pumpWidget(buildRemindersScreen(
          _InMemoryReminderStore(),
          _RecordingReminderScheduler(),
          consentPreferences: prefs,
          backend: backend,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('reminder_consent_grant')));
        await tester.pumpAndSettle();

        expect(backend.updateConsentCalls, hasLength(1));
        expect(prefs.granted, isTrue);
        expect(find.byType(ReminderConsentCard), findsNothing);
        expect(find.byKey(const Key('reminders_error')), findsNothing);
      });

      testWidgets('recuperação mostra a SnackBar que cita lembretes e autorização', (tester) async {
        final control = _FakeLocalDataControl(recovered: true);
        await tester.pumpWidget(buildRemindersScreen(
          _InMemoryReminderStore(),
          _RecordingReminderScheduler(),
          consentPreferences: _FixedConsentPreferences(granted: null),
          localData: control,
        ));
        await tester.pumpAndSettle();

        const aviso = 'Os lembretes e a autorização de lembretes salvos neste aparelho não puderam ser '
            'recuperados e foram apagados. Autorize de novo e cadastre seus lembretes.';
        expect(find.widgetWithText(SnackBar, aviso), findsOneWidget);
        // Uma vez só: a próxima consulta não mostra de novo.
        expect(control.consumeRecoveryNotice(), isFalse);
      });

      testWidgets('banco indisponível: mensagem, Tentar de novo reabre; Apagar e recomeçar exige confirmação e chama deleteEverything', (tester) async {
        final data = _SwitchableLocalData();
        final scheduler = _RecordingReminderScheduler();
        final control = _FakeLocalDataControl();
        await tester.pumpWidget(buildRemindersScreen(
          data.store,
          scheduler,
          consentPreferences: data.preferences,
          localData: control,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Não foi possível abrir os dados deste aparelho agora. Tente de novo.'), findsOneWidget);
        expect(find.text('Tentar de novo'), findsOneWidget);
        expect(find.text('Apagar e recomeçar'), findsOneWidget);
        expect(find.byKey(const Key('reminders_error')), findsNothing);
        for (final key in ['local_db_retry', 'local_db_reset']) {
          expect(tester.getSize(find.byKey(Key(key))).height, greaterThanOrEqualTo(48));
        }

        // Tentar de novo, ainda indisponível: continua na mesma mensagem.
        await tester.tap(find.byKey(const Key('local_db_retry')));
        await tester.pumpAndSettle();
        expect(control.retryCalls, 1);
        expect(find.byKey(const Key('local_db_unavailable')), findsOneWidget);

        // Apagar e recomeçar pede confirmação antes de apagar.
        control.onDelete = () {
          data.unavailable = false;
          data.consent.granted = null;
        };
        await tester.tap(find.byKey(const Key('local_db_reset')));
        await tester.pumpAndSettle();
        expect(
          find.text('Isso apaga os lembretes e a autorização salvos neste aparelho. Não dá para desfazer.'),
          findsOneWidget,
        );
        expect(control.deleteCalls, 0);
        await tester.tap(find.byKey(const Key('local_db_reset_confirm')));
        await tester.pumpAndSettle();

        expect(control.deleteCalls, 1);
        expect(scheduler.cancelAllCalls, 1);
        expect(find.byKey(const Key('local_db_unavailable')), findsNothing);
        expect(find.byType(ReminderConsentCard), findsOneWidget);
      });

      testWidgets('Tentar de novo com o banco de volta mostra a lista', (tester) async {
        final data = _SwitchableLocalData();
        await data.reminders.save(const Reminder(id: 0, label: 'Pesagem', hour: 9, minute: 0, active: false));
        final control = _FakeLocalDataControl()..onRetry = () => data.unavailable = false;
        await tester.pumpWidget(buildRemindersScreen(
          data.store,
          _RecordingReminderScheduler(),
          consentPreferences: data.preferences,
          localData: control,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('local_db_retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('local_db_unavailable')), findsNothing);
        expect(find.textContaining('Pesagem'), findsOneWidget);
      });

      testWidgets('M1: deleteEverything falha: cancelAll roda mesmo assim', (tester) async {
        final data = _SwitchableLocalData();
        final scheduler = _RecordingReminderScheduler();
        final control = _FakeLocalDataControl()
          ..onDelete = () => throw const LocalDatabaseUnavailableException();
        await tester.pumpWidget(buildRemindersScreen(
          data.store,
          scheduler,
          consentPreferences: data.preferences,
          localData: control,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('local_db_reset')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('local_db_reset_confirm')));
        await tester.pumpAndSettle();

        expect(control.deleteCalls, 1);
        expect(scheduler.cancelAllCalls, 1);
        expect(find.byKey(const Key('local_db_unavailable')), findsOneWidget);
      });

      testWidgets('cancelar a confirmação não apaga nada', (tester) async {
        final data = _SwitchableLocalData();
        final scheduler = _RecordingReminderScheduler();
        final control = _FakeLocalDataControl();
        await tester.pumpWidget(buildRemindersScreen(
          data.store,
          scheduler,
          consentPreferences: data.preferences,
          localData: control,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('local_db_reset')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('local_db_reset_cancel')));
        await tester.pumpAndSettle();

        expect(control.deleteCalls, 0);
        expect(scheduler.cancelAllCalls, 0);
        expect(find.byKey(const Key('local_db_unavailable')), findsOneWidget);
      });

      testWidgets('carregar a tela sem consentimento cancela lembretes já ativos (revogação efetiva)', (tester) async {
        final store = _InMemoryReminderStore();
        final seeded = await store.save(
          const Reminder(id: 0, label: 'Metformina 850 mg', hour: 7, minute: 0, active: true),
        );
        final scheduler = _RecordingReminderScheduler();
        await tester.pumpWidget(buildRemindersScreen(
          store,
          scheduler,
          consentPreferences: _FixedConsentPreferences(granted: false),
        ));
        await tester.pumpAndSettle();

        expect(scheduler.cancelled, [seeded.id]);
        final after = await store.list();
        expect(after.single.active, isFalse);
        expect(find.text('Pausado'), findsOneWidget);
      });
    });
  });

  group('Perfil clínico', () {
    testWidgets('carrega o estado salvo do servidor — marca só o que já está na lista', (tester) async {
      final backend = FakePatientBackend()..chronicConditions = ['hipertensão'];
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openClinicalProfile(tester);

      expect(backend.myChronicConditionsCallCount, 1);
      final hipertensao = tester.widget<CheckboxListTile>(
        find.byKey(const Key('chronic_condition_hipertensão')),
      );
      final diabetes = tester.widget<CheckboxListTile>(
        find.byKey(const Key('chronic_condition_diabetes')),
      );
      expect(hipertensao.value, isTrue);
      expect(diabetes.value, isFalse);
    });

    testWidgets('marcar uma condição e salvar envia só as marcadas, substituindo a lista', (tester) async {
      final backend = FakePatientBackend()..chronicConditions = ['hipertensão'];
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openClinicalProfile(tester);

      // Desmarca a que veio do servidor e marca outra — a chamada de salvar
      // precisa refletir exatamente o estado final da tela, não uma união.
      await tester.tap(find.byKey(const Key('chronic_condition_hipertensão')));
      await tester.tap(find.byKey(const Key('chronic_condition_diabetes')));
      await tester.tap(find.byKey(const Key('save_clinical_profile_button')));
      await tester.pumpAndSettle();

      expect(backend.updateChronicConditionsCalls, [
        ['diabetes'],
      ]);
      expect(find.byKey(const Key('clinical_profile_confirmation')), findsOneWidget);
      final confirmacao = tester.getSemantics(find.byKey(const Key('clinical_profile_confirmation')));
      expect(confirmacao.flagsCollection.isLiveRegion, isTrue);
    });

    testWidgets('falha ao carregar mostra erro inline, sem lista de condições', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakePatientBackend()
        ..myChronicConditionsFailure = const BackendFailure('Sem conexão com o servidor.');
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openClinicalProfile(tester);

      expect(find.byKey(const Key('clinical_profile_error')), findsOneWidget);
      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
      expect(find.byKey(const Key('save_clinical_profile_button')), findsNothing);
      final semantics = tester.getSemantics(find.byKey(const Key('clinical_profile_error')));
      expect(semantics.flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });

    testWidgets('falha ao salvar mostra erro inline e mantém a seleção na tela', (tester) async {
      final backend = FakePatientBackend()
        ..updateChronicConditionsFailure = const BackendFailure('Sem conexão com o servidor.');
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openClinicalProfile(tester);

      await tester.tap(find.byKey(const Key('chronic_condition_diabetes')));
      await tester.tap(find.byKey(const Key('save_clinical_profile_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('clinical_profile_error')), findsOneWidget);
      final diabetes = tester.widget<CheckboxListTile>(find.byKey(const Key('chronic_condition_diabetes')));
      expect(diabetes.value, isTrue);
    });
  });

  group('Meus dados (LGPD)', () {
    PatientDataOverview overview({
      List<PatientConsentRecord> consents = const [],
      List<PatientRiskEvent> riskHistory = const [],
      List<PatientDataSubjectRequestRecord> requests = const [],
    }) =>
        PatientDataOverview(
          name: 'Fulano de Tal',
          birthDate: DateTime.utc(1975, 3, 10),
          emergencyContact: 'Ciclana, (11) 90000-0000',
          isChronic: true,
          chronicConditions: const ['hipertensão'],
          consents: consents,
          riskHistory: riskHistory,
          requests: requests,
        );

    PatientConsentRecord consent(ConsentPurpose purpose, String action, DateTime at) =>
        PatientConsentRecord(purpose: purpose.name, action: action, version: '2026.1', timestamp: at);

    List<PatientConsentRecord> onboardingConsents() {
      final at = DateTime.utc(2026, 1, 1);
      return [
        consent(ConsentPurpose.healthDataProcessing, 'granted', at),
        consent(ConsentPurpose.localReminders, 'granted', at),
        consent(ConsentPurpose.segmentedPush, 'denied', at),
      ];
    }

    /// "Meus dados" com os duplos de lembretes: a tela agora lê e alinha o
    /// espelho local, e sem eles o `SinalAcsApp` montaria o SQLite real.
    Future<void> pumpMyData(
      WidgetTester tester,
      FakePatientBackend backend, {
      ReminderStore? store,
      ReminderScheduler? scheduler,
      ConsentPreferences? consentPreferences,
    }) async {
      await tester.pumpWidget(SinalAcsApp(
        backend: backend,
        deviceCredentials: _storeComCredencial(),
        reminderStore: store ?? _InMemoryReminderStore(),
        reminderScheduler: scheduler ?? _RecordingReminderScheduler(),
        consentPreferences: consentPreferences ?? _FixedConsentPreferences(),
      ));
      await login(tester);
      await openMyData(tester);
    }

    Future<void> tapSwitch(WidgetTester tester, ConsentPurpose purpose) async {
      final finder = find.byKey(Key('consent_switch_${purpose.name}'));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    bool switchValue(WidgetTester tester, ConsentPurpose purpose) =>
        tester.widget<SwitchListTile>(find.byKey(Key('consent_switch_${purpose.name}'))).value;

    testWidgets('MyDataScreen mostra o aviso de proteção local', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend);

      expect(find.byType(LocalProtectionNotice), findsOneWidget);
      expect(find.text('Proteção dos dados neste aparelho.'), findsOneWidget);
    });

    testWidgets('os interruptores mostram a decisão mais recente de cada finalidade', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(consents: [
          ...onboardingConsents(),
          consent(ConsentPurpose.localReminders, 'denied', DateTime.utc(2026, 2, 1)),
        ]);
      await pumpMyData(tester, backend, consentPreferences: _FixedConsentPreferences(granted: false));

      expect(switchValue(tester, ConsentPurpose.localReminders), isFalse);
      expect(switchValue(tester, ConsentPurpose.segmentedPush), isFalse);
      expect(find.byKey(const Key('consent_switch_healthDataProcessing')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('consent_health_data_notice'))).data,
        contains('solicite a exclusão'),
      );
    });

    testWidgets('revogar pede confirmação; cancelar não chama o servidor', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend);

      await tapSwitch(tester, ConsentPurpose.localReminders);
      expect(find.text('Revogar consentimento?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('consent_revoke_cancel')));
      await tester.pumpAndSettle();

      expect(backend.updateConsentCalls, isEmpty);
      expect(switchValue(tester, ConsentPurpose.localReminders), isTrue);
    });

    testWidgets(
        'confirmar a revogação de lembretes registra no servidor, atualiza o espelho e '
        'cancela na hora o lembrete já agendado', (tester) async {
      final store = _InMemoryReminderStore();
      final seeded = await store.save(
        const Reminder(id: 0, label: 'Losartana 50 mg', hour: 8, minute: 0, active: true),
      );
      final scheduler = _RecordingReminderScheduler();
      final prefs = _FixedConsentPreferences(granted: true);
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend, store: store, scheduler: scheduler, consentPreferences: prefs);

      await tapSwitch(tester, ConsentPurpose.localReminders);
      await tester.tap(find.byKey(const Key('consent_revoke_confirm')));
      await tester.pumpAndSettle();

      expect(backend.updateConsentCalls.single, (purpose: ConsentPurpose.localReminders, granted: false));
      expect(prefs.granted, isFalse);
      expect(scheduler.cancelled, [seeded.id]);
      expect((await store.list()).single.active, isFalse);
      expect(switchValue(tester, ConsentPurpose.localReminders), isFalse);
      expect(
        tester.widget<Text>(find.byKey(const Key('my_data_confirmation'))).data,
        contains('revogado'),
      );
    });

    testWidgets(
        'revogação confirmada pelo servidor cancela os lembretes mesmo se o '
        'recarregamento de "Meus dados" falhar', (tester) async {
      final store = _InMemoryReminderStore();
      final seeded = await store.save(
        const Reminder(id: 0, label: 'Losartana 50 mg', hour: 8, minute: 0, active: true),
      );
      final scheduler = _RecordingReminderScheduler();
      final prefs = _FixedConsentPreferences(granted: true);
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend, store: store, scheduler: scheduler, consentPreferences: prefs);

      // A carga inicial já passou; só o recarregamento depois da revogação falha.
      backend.myDataFailure = const BackendFailure('Sem conexão com o servidor.');
      await tapSwitch(tester, ConsentPurpose.localReminders);
      await tester.tap(find.byKey(const Key('consent_revoke_confirm')));
      await tester.pumpAndSettle();

      expect(backend.updateConsentCalls.single, (purpose: ConsentPurpose.localReminders, granted: false));
      expect(prefs.granted, isFalse);
      expect(scheduler.cancelled, [seeded.id]);
      expect((await store.list()).single.active, isFalse);
    });

    testWidgets('conceder não pede confirmação e não mexe nos lembretes', (tester) async {
      final scheduler = _RecordingReminderScheduler();
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend, scheduler: scheduler);

      await tapSwitch(tester, ConsentPurpose.segmentedPush);

      expect(find.text('Revogar consentimento?'), findsNothing);
      expect(backend.updateConsentCalls.single, (purpose: ConsentPurpose.segmentedPush, granted: true));
      expect(scheduler.cancelled, isEmpty);
      expect(switchValue(tester, ConsentPurpose.segmentedPush), isTrue);
    });

    testWidgets('falha do servidor mostra o erro e o interruptor fica como estava', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakePatientBackend()
        ..myDataResult = overview(consents: onboardingConsents())
        ..updateConsentFailure = const BackendFailure('Sem conexão com o servidor.');
      await pumpMyData(tester, backend);

      await tapSwitch(tester, ConsentPurpose.segmentedPush);

      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
      expect(tester.getSemantics(find.byKey(const Key('my_data_error'))).flagsCollection.isLiveRegion, isTrue);
      expect(switchValue(tester, ConsentPurpose.segmentedPush), isFalse);
      handle.dispose();
    });

    testWidgets('aparelho sem espelho local (entrada sem onboarding) recebe a concessão do servidor ao abrir', (tester) async {
      final prefs = _FixedConsentPreferences(granted: null);
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend, consentPreferences: prefs);

      expect(prefs.granted, isTrue);
    });

    testWidgets('recusa vinda do servidor cancela lembretes ativos de um aparelho sem espelho', (tester) async {
      final store = _InMemoryReminderStore();
      final seeded = await store.save(
        const Reminder(id: 0, label: 'Metformina 850 mg', hour: 7, minute: 0, active: true),
      );
      final scheduler = _RecordingReminderScheduler();
      final prefs = _FixedConsentPreferences(granted: null);
      final backend = FakePatientBackend()
        ..myDataResult = overview(consents: [
          ...onboardingConsents(),
          consent(ConsentPurpose.localReminders, 'denied', DateTime.utc(2026, 2, 1)),
        ]);
      await pumpMyData(tester, backend, store: store, scheduler: scheduler, consentPreferences: prefs);

      expect(prefs.granted, isFalse);
      expect(scheduler.cancelled, [seeded.id]);
    });

    testWidgets('conceder "Avisos da equipe" registra o token; revogar não registra', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await tester.pumpWidget(SinalAcsApp(
        backend: backend,
        deviceCredentials: _storeComCredencial(),
        reminderStore: _InMemoryReminderStore(),
        reminderScheduler: _RecordingReminderScheduler(),
        consentPreferences: _FixedConsentPreferences(),
        pushTokens: const _FixedPushSource(PushDevice(token: 'tok-9', platform: 'ios')),
      ));
      await login(tester);
      await openMyData(tester);
      backend.pushRegistrations.clear(); // o login também registra
      final consultasAntes = backend.hasGrantedConsentCalls;

      await tapSwitch(tester, ConsentPurpose.segmentedPush);
      expect(backend.updateConsentCalls.last.granted, isTrue);
      expect(backend.pushRegistrations, [('tok-9', 'ios')]);
      expect(backend.hasGrantedConsentCalls, consultasAntes,
          reason: 'quem acabou de gravar a concessão não precisa perguntar de novo');

      await tapSwitch(tester, ConsentPurpose.segmentedPush);
      await tester.tap(find.byKey(const Key('consent_revoke_confirm')));
      await tester.pumpAndSettle();
      expect(backend.updateConsentCalls.last.granted, isFalse);
      expect(backend.pushRegistrations, hasLength(1));
    });

    testWidgets('os interruptores não criam nó de botão inerte', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakePatientBackend()..myDataResult = overview(consents: onboardingConsents());
      await pumpMyData(tester, backend);
      await tester.ensureVisible(find.byKey(const Key('consent_switch_segmentedPush')));
      await tester.pumpAndSettle();

      expectNenhumBotaoInerte(tester);
      handle.dispose();
    });

    Future<void> tapByKey(WidgetTester tester, String key) async {
      final finder = find.byKey(Key(key));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    OutlinedButton outlined(WidgetTester tester, String key) =>
        tester.widget<OutlinedButton>(find.byKey(Key(key)));

    PatientDataSubjectRequestRecord openRequest(DataSubjectRequestType type, {String? details}) =>
        PatientDataSubjectRequestRecord(
          type: type,
          status: DataSubjectRequestStatus.open,
          details: details,
          // Meio-dia UTC: `toLocal()` mantém o dia em qualquer fuso entre
          // UTC-11 e UTC+11 — meia-noite viraria 15/09 no Brasil.
          createdAt: DateTime.utc(2026, 9, 1, 12),
          dueAt: DateTime.utc(2026, 9, 16, 12),
        );

    testWidgets('sem pedidos, mostra o estado vazio e os dois botões habilitados', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);

      expect(find.text('Nenhum pedido feito.'), findsOneWidget);
      expect(outlined(tester, 'request_deletion_button').onPressed, isNotNull);
      expect(outlined(tester, 'request_correction_button').onPressed, isNotNull);
    });

    testWidgets('pedir exclusão explica prazo e retenção, registra e mostra o pedido em análise', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_deletion_button');
      // Escopado ao diálogo: o cartão de cadastro atrás dele também diz
      // "Contato de emergência".
      Finder inDialog(String text) =>
          find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(text));
      expect(inDialog('15 dias'), findsOneWidget);
      expect(inDialog('emergência'), findsOneWidget);
      // C-06: quem analisa é a coordenação do piloto; "UBS" não aparece.
      expect(inDialog('A coordenação do piloto analisa o pedido'), findsOneWidget);
      expect(find.textContaining('UBS'), findsNothing);
      await tester.tap(find.byKey(const Key('deletion_request_confirm')));
      await tester.pumpAndSettle();

      expect(backend.requestDataDeletionCount, 1);
      expect(find.textContaining('Exclusão dos dados · Em análise'), findsOneWidget);
      expect(outlined(tester, 'request_deletion_button').onPressed, isNull);
      expect(find.text('Exclusão já solicitada — em análise'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('my_data_confirmation'))).data,
        startsWith('Pedido de exclusão registrado'),
      );
    });

    testWidgets('cancelar o diálogo de exclusão não chama o servidor', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_deletion_button');
      await tester.tap(find.byKey(const Key('deletion_request_cancel')));
      await tester.pumpAndSettle();

      expect(backend.requestDataDeletionCount, 0);
    });

    testWidgets('com o pedido em voo os botões ficam desabilitados — um pedido só', (tester) async {
      final gate = Completer<void>();
      final backend = FakePatientBackend()
        ..myDataResult = overview()
        ..dataRequestGate = gate;
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_deletion_button');
      await tester.tap(find.byKey(const Key('deletion_request_confirm')));
      await tester.pumpAndSettle();

      expect(outlined(tester, 'request_deletion_button').onPressed, isNull);
      expect(outlined(tester, 'request_correction_button').onPressed, isNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(backend.requestDataDeletionCount, 1);
    });

    testWidgets('pedido aberto vindo do servidor já desabilita o botão de exclusão', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(requests: [openRequest(DataSubjectRequestType.deletion)]);
      await pumpMyData(tester, backend);

      expect(outlined(tester, 'request_deletion_button').onPressed, isNull);
      expect(find.textContaining('resposta até 16/09/2026'), findsOneWidget);
    });

    PatientDataSubjectRequestRecord decided(
      DataSubjectRequestType type,
      DataSubjectRequestStatus status, {
      String? resolution,
    }) =>
        PatientDataSubjectRequestRecord(
          type: type,
          status: status,
          createdAt: DateTime.utc(2026, 9, 1, 12),
          dueAt: DateTime.utc(2026, 9, 16, 12),
          resolution: resolution,
        );

    testWidgets('titular: pedido em análise mostra "Em análise" e não duplica a exclusão', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(
          requests: [decided(DataSubjectRequestType.deletion, DataSubjectRequestStatus.inReview)],
        );
      await pumpMyData(tester, backend);

      expect(find.textContaining('Exclusão dos dados · Em análise'), findsOneWidget);
      expect(outlined(tester, 'request_deletion_button').onPressed, isNull);
      expect(find.text('Exclusão já solicitada — em análise'), findsOneWidget);
    });

    testWidgets('titular: pedido atendido mostra a nota da resposta', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(
          requests: [
            decided(
              DataSubjectRequestType.correction,
              DataSubjectRequestStatus.completed,
              resolution: 'Telefone corrigido conforme solicitado.',
            ),
          ],
        );
      await pumpMyData(tester, backend);

      expect(find.textContaining('Correção de dados · Atendido'), findsOneWidget);
      expect(find.textContaining('Telefone corrigido conforme solicitado.'), findsOneWidget);
    });

    testWidgets('titular: pedido recusado mostra o motivo', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(
          requests: [
            decided(
              DataSubjectRequestType.correction,
              DataSubjectRequestStatus.rejected,
              resolution: 'Dado já está correto no cadastro.',
            ),
          ],
        );
      await pumpMyData(tester, backend);

      expect(find.textContaining('Correção de dados · Recusado'), findsOneWidget);
      expect(find.textContaining('Dado já está correto no cadastro.'), findsOneWidget);
    });

    testWidgets('titular: exclusão já atendida libera novo pedido e sem nota não mostra linha de resposta', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(
          requests: [decided(DataSubjectRequestType.deletion, DataSubjectRequestStatus.rejected)],
        );
      await pumpMyData(tester, backend);

      expect(outlined(tester, 'request_deletion_button').onPressed, isNotNull);
      expect(find.textContaining('Resposta:'), findsNothing);
    });

    testWidgets('correção: só envia com texto de verdade, e sem os espaços das pontas', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_correction_button');
      FilledButton submit() =>
          tester.widget<FilledButton>(find.byKey(const Key('correction_request_submit')));
      expect(submit().onPressed, isNull);

      await tester.enterText(find.byKey(const Key('correction_details_field')), '   ');
      await tester.pump();
      expect(submit().onPressed, isNull);

      await tester.enterText(find.byKey(const Key('correction_details_field')), '  Meu contato mudou.  ');
      await tester.pump();
      await tester.tap(find.byKey(const Key('correction_request_submit')));
      await tester.pumpAndSettle();

      expect(backend.correctionRequests, ['Meu contato mudou.']);
      expect(find.textContaining('Correção de dados · Em análise'), findsOneWidget);
      expect(find.textContaining('"Meu contato mudou."'), findsOneWidget);
    });

    testWidgets('com uma correção aberta, pedir outra continua possível', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(
          requests: [openRequest(DataSubjectRequestType.correction, details: 'Contato errado.')],
        );
      await pumpMyData(tester, backend);

      expect(outlined(tester, 'request_correction_button').onPressed, isNotNull);
    });

    testWidgets('falha ao pedir exclusão mostra o erro e reabilita o botão', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview()
        ..dataRequestFailure = const BackendFailure('Sem conexão com o servidor.');
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_deletion_button');
      await tester.tap(find.byKey(const Key('deletion_request_confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
      expect(outlined(tester, 'request_deletion_button').onPressed, isNotNull);
    });

    testWidgets('correção que falhou volta com o texto ao reabrir; sai do rascunho depois de enviada', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview()
        ..dataRequestFailure = const BackendFailure('Sem conexão com o servidor.');
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_correction_button');
      await tester.enterText(find.byKey(const Key('correction_details_field')), 'Meu contato mudou.');
      await tester.pump();
      await tester.tap(find.byKey(const Key('correction_request_submit')));
      await tester.pumpAndSettle();
      // O aviso fica no topo da lista, que a rolagem até o botão deixou para trás.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);

      backend.dataRequestFailure = null;
      await tapByKey(tester, 'request_correction_button');
      expect(
        tester.widget<TextField>(find.byKey(const Key('correction_details_field'))).controller!.text,
        'Meu contato mudou.',
      );
      await tester.tap(find.byKey(const Key('correction_request_submit')));
      await tester.pumpAndSettle();
      // A tentativa que falhou também chegou ao fake, com o mesmo texto.
      expect(backend.correctionRequests, ['Meu contato mudou.', 'Meu contato mudou.']);

      await tapByKey(tester, 'request_correction_button');
      expect(
        tester.widget<TextField>(find.byKey(const Key('correction_details_field'))).controller!.text,
        isEmpty,
      );
    });

    testWidgets('tocar fora do diálogo de correção não descarta o rascunho', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_correction_button');
      await tester.enterText(find.byKey(const Key('correction_details_field')), 'Meu contato mudou.');
      await tester.pump();

      await tester.tapAt(const Offset(4, 4)); // fora do diálogo
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('correction_details_field')), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(const Key('correction_details_field'))).controller!.text,
        'Meu contato mudou.',
      );
    });

    testWidgets('Cancelar descarta o rascunho: reabrir vem vazio', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);

      await tapByKey(tester, 'request_correction_button');
      await tester.enterText(find.byKey(const Key('correction_details_field')), 'Meu contato mudou.');
      await tester.pump();
      await tester.tap(find.byKey(const Key('correction_request_cancel')));
      await tester.pumpAndSettle();

      await tapByKey(tester, 'request_correction_button');
      expect(
        tester.widget<TextField>(find.byKey(const Key('correction_details_field'))).controller!.text,
        isEmpty,
      );
    });

    testWidgets('os botões de pedido não criam nó de botão inerte', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakePatientBackend()..myDataResult = overview();
      await pumpMyData(tester, backend);
      await tester.ensureVisible(find.byKey(const Key('request_correction_button')));
      await tester.pumpAndSettle();

      expectNenhumBotaoInerte(tester);
      handle.dispose();
    });

    testWidgets('mostra o cadastro e as condições crônicas devolvidas pelo servidor', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openMyData(tester);

      expect(backend.myDataCallCount, 1);
      expect(find.text('Fulano de Tal'), findsOneWidget);
      expect(find.textContaining('10/03/1975'), findsOneWidget);
      expect(find.textContaining('Ciclana, (11) 90000-0000'), findsOneWidget);
      expect(find.textContaining('Hipertensão'), findsOneWidget);
    });

    testWidgets('mostra os consentimentos e o histórico de risco devolvidos pelo servidor', (tester) async {
      final backend = FakePatientBackend()
        ..myDataResult = overview(
          consents: [
            PatientConsentRecord(
              purpose: 'healthDataProcessing',
              action: 'granted',
              version: '2026.1',
              timestamp: DateTime.utc(2026, 1, 1),
            ),
          ],
          riskHistory: [
            PatientRiskEvent(
              source: 'alert',
              riskLevel: RiskLevel.red,
              recordedAt: DateTime.utc(2026, 3, 1),
            ),
          ],
        );
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openMyData(tester);

      expect(find.text('Tratamento de dados de saúde'), findsOneWidget);
      expect(find.textContaining('Concedido'), findsOneWidget);
      expect(find.textContaining('Pedido de contato'), findsOneWidget);
      expect(find.textContaining('· Ligar 192'), findsOneWidget);
    });

    testWidgets('sem consentimentos nem histórico, mostra os estados vazios (não listas fixas)', (tester) async {
      final backend = FakePatientBackend()..myDataResult = overview();
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openMyData(tester);

      expect(find.text('Nenhum consentimento registrado.'), findsOneWidget);
      expect(find.text('Nenhum evento registrado.'), findsOneWidget);
    });

    testWidgets('"Copiar meus dados" grava um JSON válido na área de transferência e avisa', (tester) async {
      // `flutter_test` não mocka o canal de clipboard por padrão: sem este
      // handler, `Clipboard.getData` fica esperando uma resposta que nunca
      // chega (a suíte real já mediu isso — 10 minutos até o timeout).
      String? clipboardText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText = (call.arguments as Map)['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return {'text': clipboardText};
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final backend = FakePatientBackend()
        ..myDataResult = overview(
          consents: [
            PatientConsentRecord(
              purpose: 'healthDataProcessing',
              action: 'granted',
              version: '2026.1',
              timestamp: DateTime.utc(2026, 1, 1),
            ),
          ],
          requests: [openRequest(DataSubjectRequestType.deletion)],
        );
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openMyData(tester);

      // O botão fica abaixo da primeira dobra do viewport padrão de teste,
      // atrás dos cartões de consentimento/histórico — mesma armadilha que
      // `test/onboarding_flow_test.dart` já documenta para "Concluir cadastro".
      final exportButton = find.byKey(const Key('export_my_data_button'));
      await tester.ensureVisible(exportButton);
      await tester.pumpAndSettle();
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      final clipboard = await Clipboard.getData('text/plain');
      final decoded = jsonDecode(clipboard!.text!) as Map<String, dynamic>;
      expect(decoded['nome'], 'Fulano de Tal');
      expect(decoded['condicoesCronicas'], ['hipertensão']);
      expect((decoded['consentimentos'] as List).single, {
        'finalidade': 'healthDataProcessing',
        'decisao': 'granted',
        'versao': '2026.1',
        'data': DateTime.utc(2026, 1, 1).toIso8601String(),
      });
      expect((decoded['pedidos'] as List).single, {
        'tipo': 'deletion',
        'situacao': 'open',
        'data': DateTime.utc(2026, 9, 1, 12).toIso8601String(),
        'prazo': DateTime.utc(2026, 9, 16, 12).toIso8601String(),
      });

      expect(find.byKey(const Key('my_data_confirmation')), findsOneWidget);
      final semantics = tester.getSemantics(find.byKey(const Key('my_data_confirmation')));
      expect(semantics.flagsCollection.isLiveRegion, isTrue);
    });

    testWidgets('falha ao carregar mostra erro inline, sem o cartão de cadastro', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakePatientBackend()
        ..myDataFailure = const BackendFailure('Sem conexão com o servidor.');
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openMyData(tester);

      expect(find.byKey(const Key('my_data_error')), findsOneWidget);
      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
      expect(find.byKey(const Key('export_my_data_button')), findsNothing);
      final semantics = tester.getSemantics(find.byKey(const Key('my_data_error')));
      expect(semantics.flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });

    testWidgets('o botão "Copiar meus dados" não é um nó de botão inerte', (tester) async {
      final handle = tester.ensureSemantics();
      final backend = FakePatientBackend()..myDataResult = overview();
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await openMyData(tester);
      await tester.ensureVisible(find.byKey(const Key('export_my_data_button')));
      await tester.pumpAndSettle();

      expectNenhumBotaoInerte(tester);
      handle.dispose();
    });
  });

  group('Status da solicitação (RF05)', () {
    testWidgets('sem alerta disparado, mostra que não há solicitação — não mais o ticket falso', (tester) async {
      final backend = FakePatientBackend();
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);

      await tester.tap(find.text('Status'));
      await tester.pumpAndSettle();

      expect(backend.statusForCallCount, 1);
      expect(find.byKey(const Key('status_empty')), findsOneWidget);
      expect(find.text('Nenhum pedido de contato registrado ainda.'), findsOneWidget);
      expect(find.textContaining('Solicitação de visita #4082'), findsNothing);
    });

    testWidgets('mostra o status real devolvido pelo servidor', (tester) async {
      final backend = FakePatientBackend()
        ..statusResult = AlertStatusResult(
          found: true,
          alertId: 'alerta-1',
          riskLevel: RiskLevel.red,
          status: AlertStatus.acknowledged,
          triggeredAt: DateTime.utc(2026, 9, 18, 9),
          acknowledgedAt: DateTime.utc(2026, 9, 18, 9, 5),
        );
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);

      await tester.tap(find.text('Status'));
      await tester.pumpAndSettle();

      expect(find.text('Pedido de contato'), findsWidgets);
      expect(find.text('Visto pelo agente participante'), findsOneWidget);
      // Sem rótulo de risco ou de urgência no pedido (C-04).
      expect(find.textContaining('Risco'), findsNothing);
      expect(find.textContaining('Vermelho'), findsNothing);
    });

    testWidgets('pedido concluído pelo agente aparece como "Encerrado", nunca "Atendido" (#76, C-04)', (tester) async {
      final backend = FakePatientBackend()
        ..statusResult = AlertStatusResult(
          found: true,
          alertId: 'alerta-1',
          riskLevel: RiskLevel.red,
          status: AlertStatus.resolved,
          triggeredAt: DateTime.utc(2026, 9, 18, 9),
          acknowledgedAt: DateTime.utc(2026, 9, 18, 9, 5),
          resolvedAt: DateTime.utc(2026, 9, 18, 10, 40),
        );
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);

      await tester.tap(find.text('Status'));
      await tester.pumpAndSettle();

      expect(find.text('Encerrado pelo agente participante'), findsOneWidget);
      expect(find.byKey(const Key('status_resolved_at')), findsOneWidget);
      expect(find.textContaining('Encerrado às'), findsOneWidget);
      // "Atendido" seria promessa de atendimento (C-04, RF05 no piloto).
      expect(find.textContaining('Atendid'), findsNothing);
      expect(find.textContaining('Atendimento'), findsNothing);
      // A confirmação continua visível: é a etapa "Visualizado" do PRD §6.1.
      expect(find.textContaining('Confirmado pelo agente às'), findsOneWidget);
    });

    testWidgets('uma falha ao consultar mostra o aviso, sem travar o botão de tentar de novo', (tester) async {
      final backend = FakePatientBackend()
        ..statusFailure = const BackendFailure('Sem conexão com o servidor.');
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);

      await tester.tap(find.text('Status'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('status_error')), findsOneWidget);
      expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('refresh_status'))).onPressed,
        isNotNull,
      );
    });

    testWidgets('"Verificar status agora" repete a consulta manualmente', (tester) async {
      final backend = FakePatientBackend();
      await tester.pumpWidget(SinalAcsApp(backend: backend, deviceCredentials: _storeComCredencial()));
      await login(tester);
      await tester.tap(find.text('Status'));
      await tester.pumpAndSettle();
      expect(backend.statusForCallCount, 1);

      await tester.tap(find.byKey(const Key('refresh_status')));
      await tester.pumpAndSettle();
      expect(backend.statusForCallCount, 2);
    });
  });

  group('sincronização periódica em segundo plano (RF05)', () {
    Widget buildStatusScreen(FakePatientBackend backend, {required Duration syncInterval}) {
      return MaterialApp(
        home: BackendScope(
          backend: backend,
          child: StatusScreen(syncInterval: syncInterval),
        ),
      );
    }

    testWidgets('repete a consulta de status em intervalos, sem toque manual', (tester) async {
      final backend = FakePatientBackend();
      await tester.pumpWidget(buildStatusScreen(backend, syncInterval: const Duration(seconds: 10)));
      await tester.pumpAndSettle();

      expect(backend.statusForCallCount, 1);

      await tester.pump(const Duration(seconds: 10));
      expect(backend.statusForCallCount, 2);

      await tester.pump(const Duration(seconds: 10));
      expect(backend.statusForCallCount, 3);
    });

    testWidgets('sair do primeiro plano cancela o ciclo; voltar consulta na hora e recomeça', (tester) async {
      final backend = FakePatientBackend();
      await tester.pumpWidget(buildStatusScreen(backend, syncInterval: const Duration(seconds: 10)));
      await tester.pumpAndSettle();
      expect(backend.statusForCallCount, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 30));
      expect(backend.statusForCallCount, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(backend.statusForCallCount, 2);

      await tester.pump(const Duration(seconds: 10));
      expect(backend.statusForCallCount, 3);
    });
  });

  testWidgets('menu Mais abre Privacidade e termos', (tester) async {
    await tester.pumpWidget(SinalAcsApp(backend: FakePatientBackend(), deviceCredentials: _storeComCredencial()));
    await login(tester);
    await tester.tap(find.text('Mais'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('more_legal')));
    await tester.pumpAndSettle();
    expect(find.byType(LegalDocumentsScreen), findsOneWidget);
  });
}
