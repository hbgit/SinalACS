import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sinalacs_acs/app/app.dart';
import 'package:sinalacs_acs/core/network/backend_client.dart';
import 'package:sinalacs_client/sinalacs_client.dart' show MicroAreaPatient;

import 'support/fakes.dart';
import 'support/semantics_scan.dart';

/// Mesmo caminho de `entrar` em `login_flow_test.dart` (não importável entre
/// arquivos de teste). Credenciais sintéticas.
Future<void> entrar(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('matricula_field')), 'ACS-001');
  await tester.enterText(
    find.byKey(const Key('senha_field')),
    'senha-sintetica',
  );
  await tester.tap(find.byKey(const Key('login_button')));
  await tester.pumpAndSettle();
}

Future<void> abrirConvite(WidgetTester tester) async {
  await tester.tap(find.text('Mais'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Convidar paciente'));
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Gera o convite passando pela confirmação presencial (C-12): toca em
/// "Gerar convite" e confirma o diálogo que avisa sobre o acesso do aparelho
/// anterior.
Future<void> gerarConvite(WidgetTester tester) async {
  await tapKey(tester, 'generate_invite_button');
  await tapKey(tester, 'invite_confirm_button');
}

FakeAcsBackend backendComPacientes() => FakeAcsBackend()
  ..patients = [
    MicroAreaPatient(
      patientId: syntheticPatientId(5),
      name: 'Fulano de Tal',
      isChronic: false,
      chronicConditions: const [],
    ),
    MicroAreaPatient(
      patientId: syntheticPatientId(6),
      name: 'Ciclana da Silva',
      isChronic: true,
      chronicConditions: const ['diabetes'],
    ),
  ];

void main() {
  testWidgets('escolher o paciente e gerar mostra o QR com validade', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes();
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    final gerar = tester.widget<FilledButton>(
      find.byKey(const Key('generate_invite_button')),
    );
    expect(
      gerar.onPressed,
      isNull,
      reason: 'sem paciente escolhido não há convite',
    );

    await tapKey(tester, 'invite_patient_${syntheticPatientId(6)}');
    await gerarConvite(tester);

    expect(backend.inviteCalls, [syntheticPatientId(6)]);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byKey(const Key('invite_expires_at')), findsOneWidget);
    expect(find.textContaining('Válido até'), findsOneWidget);
    expect(find.text('convite-sintetico-1'), findsOneWidget);
  });

  testWidgets('cancelar a confirmação não chama o servidor nem mostra QR', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes();
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await tapKey(tester, 'generate_invite_button');

    // O diálogo da confirmação presencial avisa sobre o aparelho anterior.
    expect(
      find.text('Gerar convite para Fulano de Tal?'),
      findsOneWidget,
    );
    expect(find.textContaining('o acesso daquele aparelho será encerrado'),
        findsOneWidget);

    await tapKey(tester, 'invite_confirm_cancel');

    expect(backend.inviteCalls, isEmpty);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byKey(const Key('invite_error')), findsNothing);
  });

  testWidgets('gerar de novo substitui o convite exibido', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes();
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);
    await gerarConvite(tester);

    expect(backend.inviteCalls, hasLength(2));
    expect(find.text('convite-sintetico-2'), findsOneWidget);
    expect(find.text('convite-sintetico-1'), findsNothing);
  });

  testWidgets('trocar de paciente esconde o convite anterior', (tester) async {
    // Um QR na tela atribuído ao nome errado ativaria o cadastro de outra
    // pessoa no aparelho de quem ler.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes();
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);
    expect(find.byType(QrImageView), findsOneWidget);

    await tapKey(tester, 'invite_patient_${syntheticPatientId(6)}');
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('convite-sintetico-1'), findsNothing);
  });

  testWidgets('convite que chega depois da troca de paciente é descartado', (
    tester,
  ) async {
    // Rede lenta: o ACS pede o convite de um paciente e troca de paciente
    // antes da resposta. O token que chega é do primeiro — mostrá-lo sob o
    // nome do segundo ativaria a sessão da pessoa errada.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gate = Completer<void>();
    final backend = backendComPacientes()..inviteGate = gate;
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await tester.tap(find.byKey(const Key('generate_invite_button')));
    await tester.pump();
    // Confirmação presencial sem pumpAndSettle: o pedido vai ficar preso no
    // gate, e a troca de paciente precisa acontecer com ele em voo.
    await tester.tap(find.byKey(const Key('invite_confirm_button')));
    await tester.pump();
    await tapKey(tester, 'invite_patient_${syntheticPatientId(6)}');

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('convite-sintetico-1'), findsNothing);
    expect(find.textContaining('Convite de Ciclana'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('generate_invite_button')))
          .onPressed,
      isNotNull,
      reason: 'a geração abandonada não pode deixar o botão travado',
    );
  });

  testWidgets('recusa do servidor mostra o motivo e nenhum QR', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes()
      ..inviteFailure = const BackendFailure(
        'Este paciente não pertence à sua microárea.',
        isRecoverable: false,
      );
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);

    expect(find.byKey(const Key('invite_error')), findsOneWidget);
    expect(
      find.text('Este paciente não pertence à sua microárea.'),
      findsOneWidget,
    );
    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('falha ao carregar pacientes permite tentar de novo', (
    tester,
  ) async {
    final backend = backendComPacientes()
      ..listPatientsFailure = const BackendFailure(
        'Sem conexão com o servidor.',
      );
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backend,
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
    backend.listPatientsFailure = null;
    await tapKey(tester, 'invite_retry');
    expect(find.text('Fulano de Tal'), findsOneWidget);
  });

  testWidgets('microárea sem paciente explica e não oferece geração', (
    tester,
  ) async {
    await tester.pumpWidget(
      SinalAcsApp(
        backend: FakeAcsBackend(),
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);

    expect(find.byKey(const Key('invite_no_patients')), findsOneWidget);
    expect(find.byKey(const Key('generate_invite_button')), findsNothing);
  });

  testWidgets('tela de convite não tem botão inerte para leitor de tela', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      SinalAcsApp(
        backend: backendComPacientes(),
        feedBuilder: (queue) => FakeAlertFeed(queue),
      ),
    );
    await entrar(tester);
    await abrirConvite(tester);
    expectNenhumBotaoInerte(tester);
    handle.dispose();
  });

  testWidgets('convite que expira com a tela aberta some e pede um novo', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes();
    await tester.pumpWidget(
      SinalAcsApp(backend: backend, feedBuilder: (queue) => FakeAlertFeed(queue)),
    );
    await entrar(tester);
    await abrirConvite(tester);
    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);
    expect(find.byType(QrImageView), findsOneWidget);

    await tester.pump(const Duration(minutes: 15, seconds: 1));

    expect(find.byType(QrImageView), findsNothing);
    expect(find.byKey(const Key('invite_token_text')), findsNothing);
    expect(find.byKey(const Key('invite_expired')), findsOneWidget);

    await gerarConvite(tester);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byKey(const Key('invite_expired')), findsNothing);
  });

  testWidgets('trocar de paciente cancela o aviso de expiração do convite anterior', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes();
    await tester.pumpWidget(
      SinalAcsApp(backend: backend, feedBuilder: (queue) => FakeAlertFeed(queue)),
    );
    await entrar(tester);
    await abrirConvite(tester);
    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);
    await tapKey(tester, 'invite_patient_${syntheticPatientId(6)}');

    await tester.pump(const Duration(minutes: 16));

    expect(find.byKey(const Key('invite_expired')), findsNothing,
        reason: 'o convite já tinha saído da tela; nada a avisar');
  });

  testWidgets('relógio do aparelho adiantado não esconde um convite válido', (tester) async {
    // O servidor carimba `expiresAt` com o relógio dele. Com o do aparelho 30
    // minutos à frente, o convite chega "já vencido" para o aparelho — e o
    // servidor ainda o aceitaria. A tela mede a validade a partir do recebimento.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes()..inviteLifetime = const Duration(minutes: -30);
    await tester.pumpWidget(
      SinalAcsApp(backend: backend, feedBuilder: (queue) => FakeAlertFeed(queue)),
    );
    await entrar(tester);
    await abrirConvite(tester);
    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byKey(const Key('invite_expired')), findsNothing);

    await tester.pump(const Duration(minutes: 15, seconds: 1));
    expect(find.byKey(const Key('invite_expired')), findsOneWidget);
  });

  testWidgets('relógio do aparelho atrasado não deixa o QR na tela além dos 15 minutos', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = backendComPacientes()..inviteLifetime = const Duration(minutes: 45);
    await tester.pumpWidget(
      SinalAcsApp(backend: backend, feedBuilder: (queue) => FakeAlertFeed(queue)),
    );
    await entrar(tester);
    await abrirConvite(tester);
    await tapKey(tester, 'invite_patient_${syntheticPatientId(5)}');
    await gerarConvite(tester);
    expect(find.byType(QrImageView), findsOneWidget);

    await tester.pump(const Duration(minutes: 15, seconds: 1));

    expect(find.byKey(const Key('invite_expired')), findsOneWidget);
  });
}
