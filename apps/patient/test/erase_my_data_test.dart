import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sinalacs_patient/app/app.dart';
import 'package:sinalacs_patient/app/educational_notice_screens.dart';
import 'package:sinalacs_patient/core/consent/consent_preferences.dart';
import 'package:sinalacs_patient/core/events/local_event_log.dart';
import 'package:sinalacs_patient/core/legal/educational_notice.dart';
import 'package:sinalacs_patient/core/network/backend_client.dart';
import 'package:sinalacs_patient/core/reminders/reminder.dart';
import 'package:sinalacs_patient/core/reminders/reminder_scheduler.dart';
import 'package:sinalacs_patient/core/reminders/reminder_store.dart';
import 'package:sinalacs_patient/core/storage/local_data_control.dart';
import 'package:sinalacs_patient/core/storage/local_database_key.dart'
    show LocalDatabaseUnavailableException;

import 'support/fake_device_credential_store.dart';
import 'support/fake_patient_backend.dart';

/// C-10 (#131): "Apagar meus dados" e retenção local de 30 dias.
///
/// Camada de widget, hermética: a orquestração (ordem pedido→apagar→sessão,
/// navegação, cancelamento de notificações, erros) é provada com duplos — o
/// `PatientLocalDatabase` real não roda em `testWidgets` (o sqflite FFI
/// responde por isolate e os awaits não avançam na zona FakeAsync). Os fatos
/// de armazenamento são provados na camada `test()` real:
/// `test/events/sqflite_local_event_log_test.dart` (purga e a trilha some com
/// `deleteEverything`, chave destruída) e
/// `test/storage/patient_local_database_test.dart`.
class _RecordingScheduler implements ReminderScheduler {
  int cancelAllCalls = 0;

  @override
  Future<void> schedule(Reminder reminder) async {}

  @override
  Future<void> cancel(int reminderId) async {}

  @override
  Future<void> cancelAll() async => cancelAllCalls++;

  @override
  Future<void> rescheduleAll(List<Reminder> active) async {}

  @override
  Future<void> requestPermission() async {}
}

class _EmptyReminderStore implements ReminderStore {
  @override
  Future<List<Reminder>> list() async => const [];

  @override
  Future<Reminder> save(Reminder reminder) async => reminder;

  @override
  Future<void> delete(int id) async {}
}

class _GrantedConsent implements ConsentPreferences {
  @override
  Future<bool?> localRemindersGranted() async => true;

  @override
  Future<void> saveLocalRemindersConsent(bool value) async {}
}

/// Trilha em memória com contagem de purgas, para provar a fiação da retenção.
class _EventsLog implements LocalEventLog {
  final List<LocalEvent> events = [];
  int purgeCalls = 0;
  DateTime? lastCutoff;

  @override
  Future<void> record(LocalEvent event) async => events.add(event);

  @override
  Future<List<LocalEvent>> list() async => List.unmodifiable(events);

  @override
  Future<int> purgeOlderThan(DateTime cutoff) async {
    purgeCalls++;
    lastCutoff = cutoff;
    final antes = events.length;
    events.removeWhere((event) => event.occurredAt.isBefore(cutoff));
    return antes - events.length;
  }
}

/// Duplo de [LocalDataControl] (R12): registra o apagar e pode falhar.
class _FakeLocalDataControl implements LocalDataControl {
  int deleteCalls = 0;

  /// Roda dentro de [deleteEverything], como o apagar real levaria a trilha.
  void Function()? onDelete;

  /// Definido, faz [deleteEverything] lançar (apagar indisponível).
  Object? deleteFailure;

  @override
  bool get recoveredFromLostKey => false;

  @override
  bool consumeRecoveryNotice() => false;

  @override
  Future<void> retryOpen() async {}

  @override
  Future<void> deleteEverything() async {
    deleteCalls++;
    final failure = deleteFailure;
    if (failure != null) throw failure;
    onDelete?.call();
  }
}

LocalEvent _eventAt(DateTime occurredAt) => LocalEvent(
      kind: LocalEventKind.call192OrientationShown,
      occurredAt: occurredAt,
      engineVersion: 'arvore-v1',
    );

void main() {
  late _RecordingScheduler scheduler;
  late _EventsLog events;
  late _FakeLocalDataControl localData;

  setUp(() {
    scheduler = _RecordingScheduler();
    events = _EventsLog();
    localData = _FakeLocalDataControl();
  });

  Widget app({FakePatientBackend? backend}) => SinalAcsApp(
        backend: backend ?? FakePatientBackend(),
        reminderStore: _EmptyReminderStore(),
        consentPreferences: _GrantedConsent(),
        localDataControl: localData,
        reminderScheduler: scheduler,
        localEvents: events,
        deviceCredentials: FakeDeviceCredentialStore(),
        educationalNotice: MemoryEducationalNoticeStore(acknowledged: true),
      );

  Widget appComCredencial(FakePatientBackend backend) => SinalAcsApp(
        backend: backend,
        reminderStore: _EmptyReminderStore(),
        consentPreferences: _GrantedConsent(),
        localDataControl: localData,
        reminderScheduler: scheduler,
        localEvents: events,
        deviceCredentials: enrolledCredentialStore(),
        educationalNotice: MemoryEducationalNoticeStore(acknowledged: true),
      );

  Future<void> abrirSobrePeloLogin(WidgetTester tester) async {
    final link = find.byKey(const Key('login_about_link'));
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);
  }

  Future<void> abrirSobrePeloMenu(WidgetTester tester) async {
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text('Mais')),
    );
    await tester.pumpAndSettle();
    final sobre = find.byKey(const Key('more_about'));
    await tester.ensureVisible(sobre);
    await tester.pumpAndSettle();
    await tester.tap(sobre);
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);
  }

  Future<void> rolarAteApagar(WidgetTester tester) async {
    final scrollable = find
        .descendant(
          of: find.byType(AboutScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('erase_my_data_button')),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirmarApagar(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('erase_my_data_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('erase_my_data_confirm')));
    await tester.pumpAndSettle();
  }

  testWidgets('sem sessão: apaga banco e eventos, cancela notificações e não chama o backend',
      (tester) async {
    final backend = FakePatientBackend();
    localData.onDelete = () => events.events.clear();
    await events.record(_eventAt(DateTime.now().toUtc()));

    await tester.pumpWidget(app(backend: backend));
    await tester.pumpAndSettle();
    await abrirSobrePeloLogin(tester);
    await rolarAteApagar(tester);

    await tester.tap(find.byKey(const Key('erase_my_data_button')));
    await tester.pumpAndSettle();
    // Pilar A: o diálogo não fala de pedido de eliminação (sem sessão).
    expect(find.textContaining('pedido de eliminação'), findsNothing);
    await tester.tap(find.byKey(const Key('erase_my_data_confirm')));
    await tester.pumpAndSettle();

    // Aceite 1: depois de "Apagar meus dados" não resta nenhum evento local.
    expect(localData.deleteCalls, 1);
    expect(events.events, isEmpty);
    // Notificações canceladas, como em "Apagar e recomeçar".
    expect(scheduler.cancelAllCalls, 1);
    // Sem sessão, o backend não é chamado.
    expect(backend.requestDataDeletionCount, 0);
    expect(backend.session, isNull);
    expect(find.text('Dados deste aparelho apagados.'), findsOneWidget);
    expect(find.byType(AboutScreen), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('com sessão: encerra a sessão e abre o pedido de eliminação existente',
      (tester) async {
    final backend = FakePatientBackend();
    localData.onDelete = () => events.events.clear();
    await events.record(_eventAt(DateTime.now().toUtc()));

    await tester.pumpWidget(appComCredencial(backend));
    await loginWithPin(tester);

    // Menu "Mais" → Sobre (o caminho do pilar B).
    await abrirSobrePeloMenu(tester);
    await rolarAteApagar(tester);

    await tester.tap(find.byKey(const Key('erase_my_data_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('pedido de eliminação'), findsOneWidget);
    await tester.tap(find.byKey(const Key('erase_my_data_confirm')));
    await tester.pumpAndSettle();

    // Aceite 4: pedido de eliminação enviado e sessão encerrada.
    expect(backend.requestDataDeletionCount, 1);
    expect(backend.session, isNull);
    // Aceite 1: nada local sobrou.
    expect(localData.deleteCalls, 1);
    expect(events.events, isEmpty);
    expect(scheduler.cancelAllCalls, 1);
    // De volta ao login, com a credencial de dispositivo intacta (PIN).
    expect(find.byKey(const Key('pin_field')), findsOneWidget);
    expect(find.textContaining('O pedido de eliminação foi enviado'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('recusa do pedido de eliminação não apaga nada local e mantém a sessão',
      (tester) async {
    final backend = FakePatientBackend()
      ..dataRequestFailure = const BackendFailure('Sem conexão com o servidor.');
    await events.record(_eventAt(DateTime.now().toUtc()));

    await tester.pumpWidget(appComCredencial(backend));
    await loginWithPin(tester);

    await abrirSobrePeloMenu(tester);
    await rolarAteApagar(tester);
    await confirmarApagar(tester);

    // Tudo ou nada: o servidor recusou, então nada local foi apagado e a
    // sessão continua — a pessoa pode tentar de novo.
    expect(backend.requestDataDeletionCount, 1);
    expect(backend.session, isNotNull);
    expect(localData.deleteCalls, 0);
    expect(events.events, hasLength(1));
    expect(scheduler.cancelAllCalls, 0);
    expect(find.byKey(const Key('erase_my_data_error')), findsOneWidget);
    expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
    expect(find.byType(AboutScreen), findsOneWidget);
  });

  testWidgets('apagar local falhando: notificações canceladas, sessão mantida e erro na tela',
      (tester) async {
    final backend = FakePatientBackend();
    localData.deleteFailure = const LocalDatabaseUnavailableException();
    await events.record(_eventAt(DateTime.now().toUtc()));

    await tester.pumpWidget(appComCredencial(backend));
    await loginWithPin(tester);

    await abrirSobrePeloMenu(tester);
    await rolarAteApagar(tester);
    await confirmarApagar(tester);

    // O pedido saiu, mas o apagar local falhou: sessão e dados continuam, o
    // cancelamento de notificações rodou mesmo assim (M1) e a pessoa vê o erro.
    expect(backend.requestDataDeletionCount, 1);
    expect(backend.session, isNotNull);
    expect(localData.deleteCalls, 1);
    expect(scheduler.cancelAllCalls, 1);
    expect(find.byKey(const Key('erase_my_data_error')), findsOneWidget);
    expect(find.byType(AboutScreen), findsOneWidget);
  });

  testWidgets('na abertura, eventos com mais de 30 dias somem; o recente fica',
      (tester) async {
    final agora = DateTime.now().toUtc();
    await events.record(
      _eventAt(agora.subtract(localEventRetention + const Duration(days: 1))),
    );
    await events.record(_eventAt(agora.subtract(const Duration(days: 1))));

    // "Próxima abertura": o aquecimento pós-primeiro-quadro expurga com o
    // corte `now - localEventRetention` (ramo sem banco, com trilha injetada).
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(events.purgeCalls, 1);
    final corte = events.lastCutoff!;
    const esperado = localEventRetention;
    final usado = DateTime.now().toUtc().difference(corte);
    expect(
      (usado - esperado).abs() < const Duration(minutes: 1),
      isTrue,
      reason: 'corte deve ser agora - 30 dias: $corte',
    );
    expect(events.events, hasLength(1));
    expect(events.events.single.occurredAt, agora.subtract(const Duration(days: 1)));
  });
}
