import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, FilteringTextInputFormatter;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:sinalacs_client/sinalacs_client.dart'
    show
        AlertStatus,
        AlertStatusResult,
        ConsentPurpose,
        DataSubjectRequestStatus,
        DataSubjectRequestType,
        PatientDataOverview,
        PatientDataSubjectRequestRecord,
        TermsChangeNotice,
        RiskLevel;
import 'package:sinalacs_patient/app/call_192.dart';
import 'package:sinalacs_patient/app/educational_library_screens.dart';
import 'package:sinalacs_patient/app/educational_notice_screens.dart';
import 'package:sinalacs_patient/app/legal_screens.dart';
import 'package:sinalacs_patient/app/local_protection_notice.dart';
import 'package:sinalacs_patient/app/patient_theme.dart';
import 'package:sinalacs_patient/app/patient_local_stores.dart';
import 'package:sinalacs_patient/app/qr_scanner.dart';
import 'package:sinalacs_patient/app/reminder_consent_card.dart';
import 'package:sinalacs_patient/core/consent/consent_decisions.dart';
import 'package:sinalacs_patient/core/legal/legal_documents.dart';
import 'package:sinalacs_patient/core/legal/terms_change_notice_card.dart';
import 'package:sinalacs_patient/core/consent/consent_preferences.dart';
import 'package:sinalacs_patient/core/events/local_event_log.dart';
import 'package:sinalacs_patient/core/legal/educational_notice.dart';
import 'package:sinalacs_patient/core/network/backend_client.dart';
import 'package:sinalacs_patient/core/push/push_token_provider.dart';
import 'package:sinalacs_patient/core/push/push_token_source.dart';
import 'package:sinalacs_patient/core/network/backend_scope.dart';
import 'package:sinalacs_patient/core/network/idempotency.dart';
import 'package:sinalacs_patient/core/onboarding/enrollment_qr.dart';
import 'package:sinalacs_patient/core/privacy/location_hash.dart';
import 'package:sinalacs_patient/core/reminders/reminder.dart';
import 'package:sinalacs_patient/core/reminders/reminder_scheduler.dart';
import 'package:sinalacs_patient/core/reminders/reminder_store.dart';
import 'package:sinalacs_patient/core/storage/keystore_key_provider.dart';
import 'package:sinalacs_patient/core/storage/local_data_control.dart';
import 'package:sinalacs_patient/core/storage/local_database_key.dart'
    show LocalDatabaseUnavailableException;
import 'package:sinalacs_patient/core/services/emergency_dialer.dart';
import 'package:sinalacs_patient/core/triage/self_assessment.dart';
import 'package:sinalacs_patient/core/security/device_credential_store.dart';
import 'package:sinalacs_patient/core/security/device_identity.dart';
import 'package:sinalacs_patient/core/security/pin_envelope.dart';
import 'package:sinalacs_patient/core/security/pin_policy.dart';
import 'package:sinalacs_patient/core/services/theme_controller.dart';

class SinalAcsApp extends StatefulWidget {
  const SinalAcsApp({
    super.key,
    required this.backend,
    this.locationReader,
    this.reminderStore,
    @visibleForTesting this.localStores,
    this.reminderScheduler,
    this.consentPreferences,
    this.localDataControl,
    this.qrScanner,
    this.pushTokens,
    this.upcomingDocuments,
    this.themeController,
    this.emergencyDialer,
    this.localEvents,
    this.educationalNotice,
    this.deviceCredentials,
  });

  /// Backend do app. **Obrigatório, e construído em `main.dart`.**
  ///
  /// Havia aqui um `widget.backend ?? BackendClient()`: um cliente **sem a CA do
  /// RPC** (RNF04/L-08) falando com o `https` padrão. Em produção o `main` sempre
  /// injetou, então ele nunca mordeu — mas era o caminho que um teste ou uma
  /// tela nova pegava sem perceber, e que falharia no handshake com a cara de
  /// "problema de servidor". Só o `main` pode construir este cliente: é o único
  /// lugar onde a CA já foi lida do bundle. Injetável para teste, onde o duplo
  /// entra no lugar do real. Os demais parâmetros continuam opcionais: os
  /// fallbacks deles não carregam CA nem apontam para a rede.
  final PatientBackend backend;

  /// Injetável para teste. Em execução normal é o [GeolocatorLocationReader]
  /// real, que fala com o GPS do aparelho.
  final LocationReader? locationReader;

  /// Injetável para teste. Em execução normal é o `SqfliteReminderStore`
  /// sobre o banco cifrado único (`PatientLocalStores`, #136).
  final ReminderStore? reminderStore;

  /// Só para teste: lojas de produção (banco cifrado) já montadas, por exemplo
  /// sobre um diretório temporário da VM. Quando vêm, valem no lugar das
  /// construídas pelo app, e o aquecimento da partida roda sobre elas.
  final PatientLocalStores? localStores;

  /// Injetável para teste. Em execução normal é o
  /// [LocalNotificationsReminderScheduler] real — o plugin precisa já ter
  /// sido inicializado em `main.dart` antes de `runApp`.
  final ReminderScheduler? reminderScheduler;

  /// Injetável para teste. Em execução normal é o
  /// `SqfliteConsentPreferences` sobre o mesmo banco cifrado dos lembretes.
  final ConsentPreferences? consentPreferences;

  /// Injetável para teste. Em execução normal é o próprio banco cifrado
  /// (`PatientLocalDatabase`), quando o app o constrói; com as duas lojas
  /// injetadas e sem este parâmetro, a tela de lembretes fica sem as ações de
  /// banco ("Apagar e recomeçar").
  final LocalDataControl? localDataControl;

  /// Injetável para teste. Em execução normal é [scanQrWithCamera], que abre
  /// a câmera do aparelho.
  final QrScanner? qrScanner;

  /// Injetável para teste. Em execução normal é [NoPushTokenSource]: sem
  /// projeto Firebase (RF14, decisão §3.2) o aparelho não tem token, e o
  /// registro fica inerte até a implementação do FCM entrar aqui.
  final PushTokenSource? pushTokens;

  /// Injetável para teste. Em execução normal é [upcomingLegalDocuments]: o texto
  /// da versão dos termos já anunciada (aviso de 15 dias) e ainda não vigente.
  final UpcomingLegalDocuments? upcomingDocuments;
  final ThemeController? themeController;

  /// Injetável para teste. Em execução normal é [UrlLauncherEmergencyDialer],
  /// que abre o discador com `tel:192` (C-04).
  final EmergencyDialer? emergencyDialer;

  /// Injetável para teste. Em execução normal é a trilha local de eventos no
  /// banco cifrado (`PatientLocalStores.events`, C-04); sem banco construído
  /// pelo app e sem este parâmetro, a orientação "Ligar 192" não grava.
  final LocalEventLog? localEvents;
  /// Confirmação do aviso educativo da primeira abertura (RF21, C-02).
  /// Injetável para teste; sem ela vale [educationalNoticeStoreFactory], que em
  /// produção é `shared_preferences`.
  final EducationalNoticeStore? educationalNotice;
  /// Injetável para teste. Em execução normal é o
  /// [SecureStorageDeviceCredentialStore] real, sobre o Keystore/Keychain do
  /// aparelho (C-05).
  final DeviceCredentialStore? deviceCredentials;

  @override
  State<SinalAcsApp> createState() => _SinalAcsAppState();
}

class _SinalAcsAppState extends State<SinalAcsApp> {
  late final LocationReader _locationReader =
      widget.locationReader ?? const GeolocatorLocationReader();
  late final ReminderScheduler _reminderScheduler =
      widget.reminderScheduler ?? LocalNotificationsReminderScheduler(FlutterLocalNotificationsPlugin());
  // Banco cifrado único (#136), só quando alguma loja não veio injetada.
  // Construir não abre nada: o banco abre no aquecimento pós-primeiro-quadro
  // (initState) ou quando uma tela lê as lojas; o alerta de urgência nunca
  // espera por ele.
  late final PatientLocalStores? _localStores = widget.localStores ??
      ((widget.reminderStore == null || widget.consentPreferences == null)
          ? PatientLocalStores(keys: KeystoreDatabaseKeyProvider(), scheduler: _reminderScheduler)
          : null);
  late final ReminderStore _reminderStore = widget.reminderStore ?? _localStores!.reminders;
  late final ConsentPreferences _consentPreferences =
      widget.consentPreferences ?? _localStores!.consent;
  late final LocalDataControl? _localDataControl = widget.localDataControl ?? _localStores?.database;
  late final QrScanner _qrScanner = widget.qrScanner ?? scanQrWithCamera;
  late final EmergencyDialer _emergencyDialer =
      widget.emergencyDialer ?? const UrlLauncherEmergencyDialer();
  late final LocalEventLog? _localEvents = widget.localEvents ?? _localStores?.events;
  late final DeviceCredentialStore _deviceCredentials =
      widget.deviceCredentials ?? SecureStorageDeviceCredentialStore();
  // O parâmetro (teste) tem precedência; senão, o provider Riverpod, se houver um
  // `ProviderScope` acima; senão, sem push. Lido em `didChangeDependencies`.
  PushTokenSource _pushTokens = const NoPushTokenSource();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pushTokens = widget.pushTokens ?? _providerSource();
  }

  PushTokenSource _providerSource() {
    try {
      return ProviderScope.containerOf(context, listen: false).read(pushTokenSourceProvider);
    } catch (_) {
      return const NoPushTokenSource();
    }
  }
  late final ThemeController _themeController = widget.themeController ?? ThemeController();
  late final EducationalNoticeStore _educationalNotice =
      widget.educationalNotice ?? educationalNoticeStoreFactory();

  @override
  void initState() {
    super.initState();
    _themeController.restore();
    // R14: aquece o banco cifrado depois do primeiro quadro, para que quem
    // atualizou o app e nunca abre Lembretes tenha o arquivo antigo em claro
    // migrado/apagado e as notificações reagendadas. Nada espera por isto: nem
    // a home, nem o alerta de urgência; a falha é engolida e o aviso de
    // recuperação continua guardado para a tela de Lembretes.
    //
    // C-10 (#131): a mesma abertura expurga os eventos locais com mais de
    // `localEventRetention` — "evento com mais de 30 dias some na próxima
    // abertura". Um expurgo que falha não impede abrir: a próxima abertura
    // tenta de novo.
    final stores = _localStores;
    if (stores != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(stores.database.open().then((_) {
          return _purgeExpiredLocalEvents(stores.events);
        }, onError: (_) {}));
      });
    } else if (_localEvents != null) {
      // `late final` promove: dentro do ramo, `_localEvents` é não nulo.
      final events = _localEvents;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_purgeExpiredLocalEvents(events));
      });
    }
  }

  /// Expurgo da retenção local, melhor esforço: falha de leitura ou de escrita
  /// é engolida (o banco continua funcionando, e a próxima abertura tenta).
  Future<void> _purgeExpiredLocalEvents(LocalEventLog events) async {
    try {
      await events.purgeOlderThan(
        DateTime.now().toUtc().subtract(localEventRetention),
      );
    } catch (_) {
      // Sem log de propósito: a causa pode carregar material da custódia.
    }
  }

  @override
  void dispose() {
    if (widget.themeController == null) _themeController.dispose();
    final stores = _localStores;
    if (stores != null) unawaited(stores.database.close().catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BackendScope(
      backend: widget.backend,
      child: LocationScope(
        reader: _locationReader,
        child: RemindersScope(
          store: _reminderStore,
          scheduler: _reminderScheduler,
          consentPreferences: _consentPreferences,
          localData: _localDataControl,
          child: PushTokenScope(
            source: _pushTokens,
            child: UpcomingDocumentsScope(
              documents: widget.upcomingDocuments ?? upcomingLegalDocuments,
              child: QrScannerScope(
                scanner: _qrScanner,
                child: DeviceCredentialScope(
                  store: _deviceCredentials,
                  child: Call192Scope(
                  dialer: _emergencyDialer,
                  events: _localEvents,
                  child: ValueListenableBuilder<ThemeMode>(
                    valueListenable: _themeController,
                    builder: (context, mode, _) => MaterialApp(
                      title: 'SinalACS Paciente',
                      debugShowCheckedModeBanner: false,
                      theme: buildPatientLightTheme(),
                      darkTheme: buildPatientDarkTheme(),
                      themeMode: mode,
                      // Aviso educativo da primeira abertura (RF21) antes de
                      // qualquer outra tela.
                      home: EducationalNoticeGate(
                        store: _educationalNotice,
                        aboutDataActions: [
                          EraseMyDataSection(
                            localData: _localDataControl,
                            scheduler: _reminderScheduler,
                            backend: widget.backend,
                          ),
                        ],
                        child: PatientLoginScreen(themeController: _themeController),
                      ),
                    ),
                  ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Disponibiliza o texto dos termos já anunciados (aviso de 15 dias), ou `null`.
/// Mesmo padrão de `QrScannerScope`; sem escopo, `maybeOf` devolve `null` e o
/// cartão oferece só o texto vigente.
class UpcomingDocumentsScope extends InheritedWidget {
  const UpcomingDocumentsScope({required this.documents, required super.child, super.key});

  final UpcomingLegalDocuments? documents;

  static UpcomingLegalDocuments? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UpcomingDocumentsScope>()?.documents;

  @override
  bool updateShouldNotify(UpcomingDocumentsScope oldWidget) => documents != oldWidget.documents;
}

/// Disponibiliza a custódia da credencial de dispositivo (C-05) para a árvore
/// de widgets. Mesmo padrão de `QrScannerScope`/`BackendScope`: a tela não
/// constrói o próprio store, o que permite injetar um duplo em teste hermético
/// sem tocar no Keystore.
class DeviceCredentialScope extends InheritedWidget {
  const DeviceCredentialScope({required this.store, required super.child, super.key});

  final DeviceCredentialStore store;

  static DeviceCredentialStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<DeviceCredentialScope>();
    assert(scope != null, 'Nenhum DeviceCredentialScope acima deste widget.');
    return scope!.store;
  }

  @override
  bool updateShouldNotify(DeviceCredentialScope oldWidget) => store != oldWidget.store;
}

/// Disponibiliza o [LocationReader] para a árvore de widgets.
///
/// Mesmo padrão de `BackendScope`: a tela não constrói o próprio leitor de
/// GPS, o que permite injetar um duplo em teste hermético sem tocar canal de
/// plataforma.
class LocationScope extends InheritedWidget {
  const LocationScope({
    required this.reader,
    required super.child,
    super.key,
  });

  final LocationReader reader;

  static LocationReader of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LocationScope>();
    assert(scope != null, 'Nenhum LocationScope acima deste widget.');
    return scope!.reader;
  }

  @override
  bool updateShouldNotify(LocationScope oldWidget) => reader != oldWidget.reader;
}

/// Disponibiliza [ReminderStore] e [ReminderScheduler] para a árvore de
/// widgets.
///
/// Mesmo padrão de `BackendScope`/`LocationScope`: a tela não constrói o
/// próprio armazenamento nem o próprio agendador, o que permite injetar
/// duplos em teste hermético sem tocar SQLite real nem canal de plataforma.
class RemindersScope extends InheritedWidget {
  const RemindersScope({
    required this.store,
    required this.scheduler,
    required this.consentPreferences,
    this.localData,
    required super.child,
    super.key,
  });

  final ReminderStore store;
  final ReminderScheduler scheduler;
  final ConsentPreferences consentPreferences;

  /// Saúde do banco local (R12). `null` quando as lojas vieram prontas de
  /// fora (teste): a tela então não oferece "Apagar e recomeçar".
  final LocalDataControl? localData;

  static RemindersScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<RemindersScope>();
    assert(scope != null, 'Nenhum RemindersScope acima deste widget.');
    return scope!;
  }

  @override
  bool updateShouldNotify(RemindersScope oldWidget) =>
      store != oldWidget.store ||
      scheduler != oldWidget.scheduler ||
      consentPreferences != oldWidget.consentPreferences ||
      localData != oldWidget.localData;
}

class PatientLoginScreen extends StatefulWidget {
  const PatientLoginScreen({required this.themeController, super.key});

  final ThemeController themeController;

  @override
  State<PatientLoginScreen> createState() => _PatientLoginScreenState();
}

/// Quanto o login espera pela checagem do aceite do termo antes de entrar sem ela.
const _termsCheckTimeout = Duration(seconds: 3);

/// Acesso do participante (RF24, C-05).
///
/// Dois caminhos, decididos pela presença de uma credencial de dispositivo
/// guardada neste aparelho (protegida pelo PIN local, nunca lida sem ele):
///
/// - **sem credencial:** a pessoa lê o convite QR do agente (a tela de
///   onboarding, com consentimentos, termo e a criação do PIN);
/// - **com credencial:** a pessoa digita o PIN, o segredo é liberado do
///   envelope e `auth.loginDevice` emite a sessão de 1 hora.
///
/// O fluxo não tem campo de CPF, telefone nem e-mail — o login do piloto não
/// coleta nenhum dos três (P-10, RNF09). Esqueceu o PIN: descarte a cópia
/// local e peça um convite novo (a recuperação formal é a C-12).
class _PatientLoginScreenState extends State<PatientLoginScreen> {
  final _pin = TextEditingController();

  /// `false` enquanto a leitura da credencial guardada não terminou: a tela
  /// mostra progresso, para nunca piscar o formulário de PIN para quem não o
  /// tem (e vice-versa).
  bool _loaded = false;
  bool _busy = false;
  bool _storeChecked = false;
  String? _error;
  String? _deviceId;

  /// Bloqueio por tentativas de PIN: `null` = liberado.
  Duration? _lockRemaining;
  Timer? _lockTicker;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_storeChecked) return;
    _storeChecked = true;
    unawaited(_carregarCredencial());
  }

  @override
  void dispose() {
    _pin.dispose();
    _lockTicker?.cancel();
    super.dispose();
  }

  Future<void> _carregarCredencial() async {
    final String? id;
    try {
      // Teto: um Keystore travado não pode deixar a tela presa no progresso
      // para sempre. Estourou, falha fechado — sem credencial legível, a
      // tela oferece o convite (entrar com um convite novo continua sendo
      // possível; reabrir o acesso existente, não — melhor que travar o app).
      id = await DeviceCredentialScope.of(context)
          .deviceId()
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _deviceId = null;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _deviceId = id;
    });
  }

  /// Reconstrói a tela a cada segundo enquanto o bloqueio por tentativas
  /// estiver ativo, só para a contagem regressiva do aviso.
  Future<void> _refreshLockout() async {
    final remaining = await DeviceCredentialScope.of(context).remainingLockout();
    if (!mounted) return;
    setState(() => _lockRemaining = remaining);
    _lockTicker?.cancel();
    if (remaining != null) {
      _lockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        unawaited(_refreshLockout());
      });
    }
  }

  /// Libera o segredo com o PIN e entra por `auth.loginDevice` (RF24).
  Future<void> _entrarComPin() async {
    final store = DeviceCredentialScope.of(context);
    final backend = BackendScope.of(context);
    if (await store.remainingLockout() != null) {
      await _refreshLockout();
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final credential = await store.unlock(_pin.text);
      await backend.loginDevice(
        deviceId: credential.deviceId,
        deviceSecret: credential.secret,
      );
      if (!mounted) return;
      unawaited(registerPushDevice(backend, PushTokenScope.maybeOf(context)));
      final needsTerms = await _needsTerms();
      if (!mounted) return;
      _pin.clear();
      MaterialPageRoute<void> home() => MaterialPageRoute<void>(
            builder: (_) => PatientHomeShell(
              initialDestination: PatientDestination.triage,
              themeController: widget.themeController,
            ),
          );
      Navigator.of(context).pushReplacement(
        needsTerms
            ? MaterialPageRoute<void>(
                builder: (routeContext) => TermsAcceptanceScreen(
                  onContinue: () => Navigator.of(routeContext).pushReplacement(home()),
                ),
              )
            : home(),
      );
    } on WrongPinException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'PIN incorreto. Tente de novo.';
      });
      await _refreshLockout();
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      if (failure.credentialRefused) {
        // Segredo errado, aparelho desconhecido ou credencial revogada: a
        // cópia local nunca mais vai entrar. Descarta e volta ao convite.
        await store.destroy();
        if (!mounted) return;
        setState(() {
          _busy = false;
          _deviceId = null;
          _error = failure.message;
        });
      } else {
        setState(() {
          _busy = false;
          _error = failure.message;
        });
      }
    } catch (_) {
      // Falha local inesperada — Keystore/armazenamento, ou a própria gravação
      // do contador de tentativas. Destrava a tela com mensagem neutra, sem
      // interpolar a exceção (ela iria para o logcat).
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Não foi possível entrar agora. Tente de novo.';
      });
    }
  }

  /// Esqueceu o PIN: apaga a credencial local e devolve a tela ao convite.
  /// O acesso do servidor continua valendo até a C-12 revogá-lo com um
  /// convite novo — aqui só o aparelho deixa de conseguir entrar.
  Future<void> _esqueciOPin() async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Esqueceu o PIN?'),
        content: const Text(
          'O acesso deste aparelho será removido. Para entrar de novo, peça '
          'um novo convite ao agente de saúde.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('forgot_pin_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remover acesso'),
          ),
        ],
      ),
    );
    if (confirmou != true || !mounted) return;
    await DeviceCredentialScope.of(context).destroy();
    if (!mounted) return;
    setState(() {
      _deviceId = null;
      _error = 'Acesso removido deste aparelho. Peça um novo convite ao agente.';
      _pin.clear();
    });
    await _refreshLockout();
  }

  /// Quem entrou sem onboarding, ou com aceite de versão anterior, recebe o
  /// convite ao aceite (LGPD-RF18). Falhou a leitura → entra direto: o alerta
  /// de emergência não espera por um aceite.
  Future<bool> _needsTerms() async {
    try {
      // Teto curto: a espera padrão do cliente é de 20 s, e esta checagem não
      // pode ficar entre um login já verificado e o alerta de urgência.
      final accepted =
          await BackendScope.of(context).hasAcceptedCurrentTerms().timeout(_termsCheckTimeout);
      return !accepted;
    } on BackendFailure {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const _PatientHeader(
        eyebrow: 'Módulo de acesso',
        title: 'Autenticação inclusiva',
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const CircleAvatar(
                          radius: 32,
                          backgroundColor: Color(0x332CCDC0),
                          child: Icon(Icons.key_rounded, size: 32),
                        ),
                        const SizedBox(height: 16),
                        const Text('SinalACS', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        const Text(
                          'Acesso do participante',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _deviceId == null
                              ? 'Leia o convite QR mostrado pelo agente de saúde para '
                                  'criar o acesso deste aparelho.'
                              : 'Digite o PIN deste aparelho para entrar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 24),
                        if (!_loaded)
                          // Estático de propósito: um indicador animado aqui
                          // segura o `pumpAndSettle` dos testes e não agrega
                          // nada — a leitura da credencial leva milissegundos.
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: SizedBox(
                              height: 48,
                              width: 48,
                              child: Icon(Icons.key_rounded, size: 32),
                            ),
                          )
                        else if (_deviceId == null)
                          ..._camposDoConvite()
                        else
                          ..._camposDoPin(),
                        if (_loaded) ..._linksDaTelaInicial(),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            // SC 4.1.3: o erro aparece sem mover o foco — sem
                            // `liveRegion` o leitor de tela nunca saberia que
                            // o login falhou.
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                key: const Key('login_error'),
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.patientRisk.dangerOnSurface,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _camposDoConvite() => [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('start_onboarding_button'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => OnboardingScreen(themeController: widget.themeController),
              ),
            ),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
            icon: const Icon(Icons.qr_code_scanner_outlined),
            label: const Text('Ler convite QR Code do agente'),
          ),
        ),
      ];

  /// Links visíveis **com ou sem credencial**: quem esqueceu o PIN ainda pode
  /// ler o aviso legal, a biblioteca e a autoavaliação — o pilar A não
  /// depende de conta nem de lembrar o PIN (RNF07/RNF09). É também o ponto
  /// único onde as PRs #155, #156 e #161 ancoram os links delas.
  List<Widget> _linksDaTelaInicial() => [
        const SizedBox(height: 12),
        // RF20/RF22 (C-03): a biblioteca abre sem conta.
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('login_library_button'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const EducationalLibraryScreen()),
            ),
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Biblioteca de saúde (sem cadastro)'),
          ),
        ),
        const SizedBox(height: 12),
        // Pilar A (C-11, RF22): a autoavaliação roda no aparelho, sem conta e
        // sem rede.
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('login_self_assessment_button'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LocalSelfAssessmentScreen()),
            ),
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('Autoavaliação (sem cadastro)'),
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          key: const Key('login_legal_link'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const LegalDocumentsScreen()),
          ),
          child: const Text('Política de Privacidade e Termo de Uso'),
        ),
        TextButton(
          key: const Key('login_about_link'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AboutScreen(dataActions: [
                EraseMyDataSection(
                  localData: RemindersScope.of(context).localData,
                  scheduler: RemindersScope.of(context).scheduler,
                  backend: BackendScope.of(context),
                ),
              ]),
            ),
          ),
          child: const Text('Sobre o SinalACS'),
        ),
      ];

  List<Widget> _camposDoPin() {
    final bloqueado = _lockRemaining != null;
    return [
      TextField(
        key: const Key('pin_field'),
        controller: _pin,
        keyboardType: TextInputType.number,
        obscureText: true,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'PIN de acesso',
          hintText: '6 números ou mais',
        ),
      ),
      const SizedBox(height: 20),
      // Sem `Semantics` em volta: o `Text` do botão já é o nome acessível, o
      // `FilledButton` já expõe papel e ação de toque (mesma correção WCAG
      // 2.5.3/4.1.2 do botão de EMERGÊNCIA).
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('pin_unlock_button'),
          onPressed: (_busy || bloqueado) ? null : _entrarComPin,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          child: _busy
              ? const SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Entrar'),
        ),
      ),
      if (bloqueado) ...[
        const SizedBox(height: 8),
        // SC 4.1.3: sem `liveRegion` quem usa leitor de tela não saberia por
        // que o botão que acabou de usar ficou desativado.
        Semantics(
          liveRegion: true,
          child: Text(
            key: const Key('pin_lockout_message'),
            'Muitas tentativas. Tente de novo em ${_lockRemaining!.inSeconds}s.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ],
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: TextButton(
          key: const Key('forgot_pin_button'),
          onPressed: _busy ? null : _esqueciOPin,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: const Text('Esqueceu o PIN? Peça um novo convite'),
        ),
      ),
    ];
  }
}

/// Tela de onboarding: consome o convite de uso único gerado pelo ACS e
/// grava os 3 consentimentos por finalidade (LGPD-RF02) antes de ativar a
/// sessão do paciente (RF02).
///
/// O campo de texto recebe o token do convite. A leitura do QR Code pela
/// câmera ("Ler QR Code com a câmera") preenche o mesmo campo — digitar
/// continua possível para quem não tem câmera ou negou a permissão.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({required this.themeController, super.key});

  final ThemeController themeController;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _tokenController = TextEditingController();

  // Nenhum consentimento vem pré-marcado: a decisão de produto (§2.2) exige
  // aceite ou recusa explícitos para cada finalidade, inclusive a obrigatória.
  bool _healthDataConsent = false;
  bool _remindersConsent = false;
  bool _pushConsent = false;
  // Aceite do Termo de Uso e da Política de Privacidade (LGPD-RF18): também
  // desmarcado por padrão e obrigatório, gravado pelo servidor com a versão
  // vigente dos documentos.
  bool _termsAccepted = false;

  bool _busy = false;
  bool _scanning = false;
  String? _error;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      await _readQr();
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _readQr() async {
    final scanner = QrScannerScope.of(context);
    final String? raw;
    try {
      raw = await scanner(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível usar a câmera. Digite o código do convite.');
      return;
    }
    if (!mounted || raw == null) return;
    final token = parseEnrollmentQr(raw);
    setState(() {
      if (token == null) {
        _error = 'Este QR Code não é um convite do SinalACS. Peça ao agente de '
            'saúde para mostrar o convite de novo.';
      } else {
        _tokenController.text = token;
        _error = null;
      }
    });
  }

  Future<void> _complete() async {
    final token = _tokenController.text.trim();
    if (token.isEmpty) return;

    // Verificação client-side do consentimento obrigatório: evita uma
    // chamada de rede que o backend rejeitaria de qualquer forma, com a
    // mesma mensagem que `OnboardingService.completeEnrollment` usa.
    if (!_healthDataConsent) {
      setState(() {
        _error = 'O consentimento para processamento de dados de saúde é obrigatório.';
      });
      return;
    }
    if (!_termsAccepted) {
      setState(() {
        _error = 'É preciso aceitar o Termo de Uso e a Política de Privacidade.';
      });
      return;
    }

    // O próximo passo cria o PIN local e a credencial de dispositivo (C-05):
    // a conclusão no servidor (`completeEnrollment`) acontece LÁ, junto com a
    // gravação do envelope do PIN — o token e as decisões de consentimento
    // seguem com a tela.
    setState(() {
      _busy = false;
      _error = null;
    });
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PinSetupScreen(
          themeController: widget.themeController,
          token: token,
          healthDataConsent: _healthDataConsent,
          remindersConsent: _remindersConsent,
          pushConsent: _pushConsent,
          termsAccepted: _termsAccepted,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokenEmpty = _tokenController.text.trim().isEmpty;
    return Scaffold(
      appBar: const _PatientHeader(
        eyebrow: 'Convite do ACS',
        title: 'Concluir cadastro',
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Leia o QR Code do convite mostrado pelo agente '
                          'comunitário de saúde, ou digite o código.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            key: const Key('scan_qr_button'),
                            onPressed: _busy || _scanning ? null : _scan,
                            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
                            icon: const Icon(Icons.qr_code_scanner_outlined),
                            label: const Text('Ler QR Code com a câmera'),
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          key: const Key('onboarding_token_field'),
                          controller: _tokenController,
                          onChanged: (_) => setState(() => _error = null),
                          decoration: const InputDecoration(labelText: 'Código do convite'),
                        ),
                        const SizedBox(height: 20),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Consentimentos', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        CheckboxListTile(
                          key: const Key('onboarding_consent_health'),
                          value: _healthDataConsent,
                          onChanged: (value) => setState(() => _healthDataConsent = value ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text(
                            'Processamento de dados de saúde para triagem/alerta (obrigatório)',
                          ),
                        ),
                        CheckboxListTile(
                          key: const Key('onboarding_consent_reminders'),
                          value: _remindersConsent,
                          onChanged: (value) => setState(() => _remindersConsent = value ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('Envio de lembretes locais'),
                        ),
                        CheckboxListTile(
                          key: const Key('onboarding_consent_push'),
                          value: _pushConsent,
                          onChanged: (value) => setState(() => _pushConsent = value ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('Recebimento de avisos segmentados por push'),
                        ),
                        const SizedBox(height: 12),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Termo de Uso e Privacidade', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              key: const Key('onboarding_open_terms'),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => const LegalDocumentScreen(document: termsOfUse)),
                              ),
                              child: const Text('Ler o Termo de Uso'),
                            ),
                            TextButton(
                              key: const Key('onboarding_open_privacy'),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => const LegalDocumentScreen(document: privacyPolicy)),
                              ),
                              child: const Text('Ler a Política de Privacidade'),
                            ),
                          ],
                        ),
                        CheckboxListTile(
                          key: const Key('onboarding_terms_accept'),
                          value: _termsAccepted,
                          onChanged: (value) => setState(() => _termsAccepted = value ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text(
                            'Li e aceito o Termo de Uso e a Política de Privacidade '
                            '(versão $legalDocumentsVersion) (obrigatório)',
                          ),
                        ),
                        const SizedBox(height: 20),
                        // `MergeSemantics`, mesma correção do botão de EMERGÊNCIA e dos
                        // logins do paciente/ACS: um `Semantics(button: true)` em volta de
                        // um botão de verdade não funde com ele, cria um segundo nó, sem
                        // ação de toque, anunciado antes do controle real (WCAG 4.1.2) —
                        // medido em `test/onboarding_flow_test.dart`.
                        MergeSemantics(
                          child: Semantics(
                            label: 'Concluir cadastro',
                            button: true,
                            container: true,
                            child: SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                key: const Key('complete_enrollment_button'),
                                onPressed: (_busy || tokenEmpty) ? null : _complete,
                                style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
                                child: _busy
                                    ? const SizedBox(
                                        height: 22,
                                        width: 22,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Text('Concluir cadastro'),
                              ),
                            ),
                          ),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            // SC 4.1.3: mesmo padrão do erro de login — sem
                            // `liveRegion` um leitor de tela não saberia que o
                            // onboarding falhou.
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                key: const Key('onboarding_error'),
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.patientRisk.dangerOnSurface,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Criação do PIN local e da credencial de dispositivo (C-05, RF24): o passo
/// final do onboarding, aberto pela tela de convite depois dos consentimentos
/// e do termo.
///
/// Ordem deliberada, falha-segura:
/// 1. sorteia `deviceId` (UUID de instalação) + segredo e **grava o envelope
///    do PIN** no Keystore (`DeviceCredentialStore.enroll`);
/// 2. só então chama `completeEnrollment` no servidor — que consome o convite
///    e cria a credencial na MESMA transação dos consentimentos;
/// 3. se o servidor **recusar** (convite inválido, consumido, consentimento),
///    o envelope local é destruído: não fica credencial órfã para um convite
///    que ainda não foi consumido (a pessoa lê o mesmo QR de novo);
/// 4. se o resultado for **desconhecido** (rede, timeout, 5xx), o servidor
///    pode ter feito o commit e a resposta se perdido: destruir apagaria o
///    único segredo de uma credencial já gravada, com o convite já gasto. O
///    app tenta `loginDevice` com o mesmo par; não entrando, guarda o par e o
///    envelope, e a próxima tentativa reapresenta o MESMO par (primeiro pelo
///    login, depois pelo convite).
///
/// Se o app morrer entre 1 e 2, a credencial local existe sem par no
/// servidor; a próxima abertura recusa no login e oferece o convite de novo
/// — desfecho documentado, sem perda de dados (tudo no servidor fica com o
/// identificador pseudônimo).
class PinSetupScreen extends StatefulWidget {
  const PinSetupScreen({
    required this.themeController,
    required this.token,
    required this.healthDataConsent,
    required this.remindersConsent,
    required this.pushConsent,
    required this.termsAccepted,
    super.key,
  });

  final ThemeController themeController;
  final String token;
  final bool healthDataConsent;
  final bool remindersConsent;
  final bool pushConsent;
  final bool termsAccepted;

  @override
  State<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends State<PinSetupScreen> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Par cujo `completeEnrollment` teve resultado desconhecido (item 4 da doc
  /// da classe): reapresentado na próxima tentativa, nunca sorteado de novo.
  ({String deviceId, String secret})? _pendente;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// `true` se o servidor já tem a credencial do par (a sessão fica aberta).
  Future<bool> _jaCadastrado(PatientBackend backend, String deviceId, String secret) async {
    try {
      await backend.loginDevice(deviceId: deviceId, deviceSecret: secret);
      return true;
    } on BackendFailure {
      return false;
    }
  }

  Future<void> _concluir() async {
    final pin = _pin.text;
    if (pin != _confirm.text) {
      setState(() => _error = 'Os PINs digitados não são iguais.');
      return;
    }
    final weakness = pinWeakness(pin);
    if (weakness != null) {
      setState(() => _error = weakness);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final store = DeviceCredentialScope.of(context);
    final backend = BackendScope.of(context);
    final deviceId = _pendente?.deviceId ?? generateUuidV4();
    final deviceSecret = _pendente?.secret ?? generateDeviceSecret();
    try {
      // 1. Envelope local primeiro (ver doc da classe para o porquê).
      await store.enroll(pin: pin, deviceId: deviceId, secret: deviceSecret);
      try {
        // 2. Servidor: convite + consentimentos + credencial numa transação.
        //    Com um par pendente, primeiro confere se o commit já aconteceu.
        if (_pendente == null || !await _jaCadastrado(backend, deviceId, deviceSecret)) {
          await backend.completeEnrollment(
            token: widget.token,
            healthDataConsent: widget.healthDataConsent,
            remindersConsent: widget.remindersConsent,
            pushConsent: widget.pushConsent,
            termsAccepted: widget.termsAccepted,
            deviceId: deviceId,
            deviceSecret: deviceSecret,
          );
        }
        _pendente = null;
      } on BackendFailure catch (failure) {
        if (failure.isRecoverable) {
          // 4. Resultado desconhecido: o servidor pode ter gravado.
          if (await _jaCadastrado(backend, deviceId, deviceSecret)) {
            _pendente = null;
          } else {
            _pendente = (deviceId: deviceId, secret: deviceSecret);
            rethrow;
          }
        } else {
          // 3. Recusa: desfaz o envelope para o convite não consumido poder
          //    ser lido de novo do mesmo QR.
          _pendente = null;
          await store.destroy();
          rethrow;
        }
      } catch (_) {
        _pendente = null;
        await store.destroy();
        rethrow;
      }
      if (!mounted) return;

      // Espelha localmente a decisão de lembretes já gravada no servidor —
      // o mesmo código que a tela de onboarding fazia aqui (RF06 é local ao
      // aparelho, sem endpoint de consulta). Best-effort, fail closed.
      try {
        await RemindersScope.of(context)
            .consentPreferences
            .saveLocalRemindersConsent(widget.remindersConsent)
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        // Intencionalmente silencioso — ver comentário herdado do onboarding.
      }
      if (!mounted) return;
      if (widget.pushConsent) {
        unawaited(registerPushDevice(BackendScope.of(context), PushTokenScope.maybeOf(context),
            consentKnownGranted: true));
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PatientHomeShell(
            themeController: widget.themeController,
            initialDestination: PatientDestination.triage,
          ),
        ),
      );
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = failure.message;
      });
    } catch (_) {
      // Falha local (Keystore/EncryptedSharedPreferences — o caso transitório
      // da D2 da #136) ou do servidor que não é BackendFailure. Sem esta
      // cláusula `_busy` ficava true para sempre: botão desabilitado, sem
      // mensagem, e a exceção ia para o logcat.
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Não foi possível concluir o cadastro agora. Tente de novo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const _PatientHeader(
        eyebrow: 'Convite do ACS',
        title: 'Criar PIN de acesso',
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Crie um PIN para proteger o acesso deste aparelho. '
                          'Ele será pedido a cada vez que você entrar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Use 6 números ou mais. Evite números repetidos, '
                          'sequências como 123456 ou 987654 e alternâncias '
                          'como 121212.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          key: const Key('pin_setup_field'),
                          controller: _pin,
                          keyboardType: TextInputType.number,
                          obscureText: true,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(labelText: 'PIN de acesso'),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('pin_setup_confirm_field'),
                          controller: _confirm,
                          keyboardType: TextInputType.number,
                          obscureText: true,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(labelText: 'Repita o PIN'),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const Key('pin_setup_confirm_button'),
                            onPressed: _busy ? null : _concluir,
                            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
                            child: _busy
                                ? const SizedBox(
                                    height: 22,
                                    width: 22,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Text('Concluir cadastro'),
                          ),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                key: const Key('pin_setup_error'),
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.patientRisk.dangerOnSurface,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum PatientDestination { emergency, triage, profile, status, reminders, myData, settings }

class PatientHomeShell extends StatefulWidget {
  const PatientHomeShell({
    required this.themeController,
    super.key,
    this.initialDestination = PatientDestination.emergency,
  });

  final PatientDestination initialDestination;
  final ThemeController themeController;

  @override
  State<PatientHomeShell> createState() => _PatientHomeShellState();
}

class _PatientHomeShellState extends State<PatientHomeShell> {
  late PatientDestination _destination;

  /// Sessão do paciente expirou com o app aberto.
  ///
  /// O paciente não tem renovação silenciosa (ver `BackendClient._requireToken`:
  /// a credencial de dispositivo só reemite sessão com o PIN da pessoa), então
  /// a única saída é entrar de novo — e é o app que precisa oferecer a porta,
  /// no lugar onde a pessoa está, em vez de deixá-la presa numa tela que só
  /// devolve "sua sessão expirou".
  bool _sessionExpired = false;

  /// Aviso de mudança dos termos (LGPD-RF18), buscado uma vez ao abrir a home.
  /// Nunca bloqueia: falha, lentidão ou ausência de `BackendScope` = sem cartão.
  TermsChangeNotice? _notice;
  bool _noticeDismissed = false;

  @override
  void initState() {
    super.initState();
    _destination = widget.initialDestination;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_noticeRequested) {
      _noticeRequested = true;
      unawaited(_loadNotice());
    }
  }

  bool _noticeRequested = false;

  Future<void> _loadNotice() async {
    // `getInheritedWidgetOfExactType` e não `BackendScope.of`: um shell montado
    // sem `BackendScope` (o teste de Lembretes) não pode quebrar por causa de um
    // aviso acessório.
    final backend = context.getInheritedWidgetOfExactType<BackendScope>()?.backend;
    if (backend == null) return;
    try {
      final notice = await backend.termsChangeNotice().timeout(_termsCheckTimeout);
      if (mounted) setState(() => _notice = notice);
    } catch (_) {
      // Sem aviso: a home segue como estava.
    }
  }

  void _select(PatientDestination destination) => setState(() => _destination = destination);

  /// Reage a uma falha relatada por uma das telas do shell.
  ///
  /// Quem decide se a pessoa é mandada de volta ao login é o shell, e não a
  /// tela: a condição é a do plano — falha **não recuperável** *e* sessão já
  /// expirada. Uma falha não recuperável com a sessão válida (permissão
  /// negada, por exemplo) não tem nada a ver com sessão expirada, e oferecer
  /// "Entrar novamente" ali seria mandar a pessoa refazer o login à toa.
  void _reportFailure(BackendFailure failure) {
    if (failure.isRecoverable) return;
    final session = BackendScope.of(context).session;
    if (session == null || !session.isExpired()) return;
    if (!mounted || _sessionExpired) return;
    setState(() => _sessionExpired = true);
  }

  void _reenter() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => PatientLoginScreen(themeController: widget.themeController)),
    );
  }

  /// Fim de sessão pedido por "Apagar meus dados" (C-10, #131): a ação vive
  /// dentro da tela "Sobre", empilhada sobre o shell, então voltar ao login
  /// precisa remover a pilha inteira — o shell sem sessão não pode ficar
  /// alcançável com "voltar".
  void _voltarAoLogin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => PatientLoginScreen(themeController: widget.themeController)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = switch (_destination) {
      PatientDestination.emergency => EmergencyScreen(onFailure: _reportFailure),
      PatientDestination.triage => TriageScreen(
          onComplete: () => _select(PatientDestination.status),
          onFailure: _reportFailure,
        ),
      PatientDestination.profile => const ClinicalProfileScreen(),
      PatientDestination.myData => const MyDataScreen(),
      PatientDestination.status => StatusScreen(onFailure: _reportFailure),
      PatientDestination.reminders => const RemindersScreen(),
      PatientDestination.settings => ThemeSettingsScreen(controller: widget.themeController),
    };
    final title = switch (_destination) {
      PatientDestination.emergency => 'Pedido de contato',
      PatientDestination.triage => 'Triagem rápida',
      PatientDestination.profile => 'Perfil clínico',
      PatientDestination.myData => 'Meus dados',
      PatientDestination.status => 'Acompanhamento',
      PatientDestination.reminders => 'Lembretes',
      PatientDestination.settings => 'Preferências',
    };

    return Scaffold(
      appBar: _PatientHeader(eyebrow: 'SinalACS paciente', title: title),
      body: SafeArea(
        child: Column(
          children: [
            if (_sessionExpired) _SessionExpiredBanner(onReenter: _reenter),
            // Nunca na aba Contato: o cartão desce o "Ligar 192" e o pedido (e um aviso que
            // chega de forma assíncrona o moveria sob o dedo). Volta nas outras abas.
            if (_notice != null && !_noticeDismissed && _destination != PatientDestination.emergency)
              Builder(builder: (context) {
                final notice = _notice!;
                final docs = UpcomingDocumentsScope.maybeOf(context);
                // O texto novo só é oferecido se o app carrega EXATAMENTE a versão que
                // o servidor anunciou; senão, o cartão fica só com o texto vigente.
                final novo = docs != null && docs.version == notice.version ? docs : null;
                return TermsChangeNoticeCard(
                  notice: notice,
                  onDismiss: () => setState(() => _noticeDismissed = true),
                  onRead: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LegalDocumentsScreen()),
                  ),
                  onReadNew: novo == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => LegalDocumentsScreen(
                                upcoming: novo,
                                effectiveLabel: TermsChangeNoticeCard.formatDate(notice.effectiveFrom),
                              ),
                            ),
                          ),
                );
              }),
            Expanded(child: content),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navigationIndex(_destination),
        onDestinationSelected: (index) {
          if (index == 3) {
            _showMoreDestinations(context, _select, onSessionEnded: _voltarAoLogin);
            return;
          }
          _select([PatientDestination.emergency, PatientDestination.triage, PatientDestination.status][index]);
        },
        destinations: const [
          // "Contato", não "Urgência": o pedido vai ao agente participante e não
          // é serviço de emergência (P-09, C-04). A emergência é o "Ligar 192".
          NavigationDestination(icon: Icon(Icons.support_agent_outlined), selectedIcon: Icon(Icons.support_agent), label: 'Contato'),
          NavigationDestination(icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment), label: 'Triagem'),
          NavigationDestination(icon: Icon(Icons.timeline_outlined), selectedIcon: Icon(Icons.timeline), label: 'Status'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Mais'),
        ],
      ),
    );
  }

  int _navigationIndex(PatientDestination destination) => switch (destination) {
    PatientDestination.emergency => 0,
    PatientDestination.triage => 1,
    PatientDestination.status => 2,
    _ => 3,
  };
}

/// Aviso de sessão expirada, com a porta de volta para o login.
///
/// Fica no shell, acima do conteúdo, e não dentro da tela que falhou: a sessão
/// vale para o app inteiro, e a pessoa pode estar em qualquer aba quando ela
/// expira.
class _SessionExpiredBanner extends StatelessWidget {
  const _SessionExpiredBanner({required this.onReenter});

  final VoidCallback onReenter;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // SC 4.1.3: a sessão expirou sem que a pessoa tenha feito nada —
              // sem `liveRegion` um leitor de tela não saberia que o app parou
              // de responder ao servidor nem que existe um botão para voltar.
              Semantics(
                liveRegion: true,
                child: Text(
                  key: const Key('session_expired_notice'),
                  'Sua sessão expirou. Entre novamente com o PIN.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('reenter_button'),
                onPressed: onReenter,
                style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
                child: const Text('Entrar novamente'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({super.key, this.onFailure});

  /// Relata ao shell a falha capturada nesta tela. Ver
  /// `_PatientHomeShellState._reportFailure` para o que o shell decide com ela.
  final ValueChanged<BackendFailure>? onFailure;

  @override
  State<EmergencyScreen> createState() => _EmergencyScreenState();
}

/// Pedido de contato com o agente participante (RF03 no piloto, C-04, P-09).
///
/// Por dentro continua o mesmo envio de antes (`alerts.createRedAlert`, com
/// chave de idempotência e localização): é isso que mantém a INV-03 — o pedido
/// enviado nunca é descartado em silêncio (ACK, reserva HTTP, escalonamento).
/// O que muda é o que a pessoa vê: nenhum rótulo de urgência, nenhuma promessa
/// de socorro, e o "Ligar 192" **antes** do pedido, no topo da tela.
class _EmergencyScreenState extends State<EmergencyScreen> {
  String _state = 'Nenhum pedido enviado agora.';
  bool _busy = false;

  /// Texto exibido no cartão de localização.
  ///
  /// Precisa dizer explicitamente quando a localização não pôde ser lida —
  /// nunca mascarar isso silenciosamente atrás de um hash inventado (L-02).
  String _locationStatus = 'A localização aproximada disponível vai junto com o pedido.';

  /// Chave da tentativa corrente.
  ///
  /// Gerada uma única vez por confirmação e mantida enquanto o envio não
  /// conclui: se a pessoa tocar de novo depois de uma falha de rede, o servidor
  /// reconhece a mesma chave e devolve o mesmo alerta em vez de criar um
  /// segundo. Só é descartada quando o alerta é aceito.
  String? _attemptKey;

  Future<void> _sendAlert() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pedir contato ao agente?'),
        content: const Text(
          'O pedido vai ao agente participante que acompanha você, com a localização '
          'aproximada disponível neste aparelho. Não é atendimento de emergência: '
          'em risco de vida, ligue 192.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('confirm_contact_request'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enviar pedido'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final backend = BackendScope.of(context);
    final locationReader = LocationScope.of(context);
    final key = _attemptKey ??= newIdempotencyKey();

    setState(() {
      _busy = true;
      _state = 'Enviando pedido...';
    });

    // Lida com o GPS antes de falar com o servidor: se demorar, é o timeout
    // do próprio leitor que limita a espera, não o alerta inteiro.
    final reading = await locationReader.read();
    if (!mounted) return;

    final String locationHash;
    final String? locationCell;
    final String locationStatus;
    switch (reading) {
      case LocationAvailable(:final hash, :final cell):
        locationHash = hash;
        locationCell = cell;
        locationStatus = 'Localização anexada ao pedido.';
      case LocationUnavailable():
        // O pedido nunca pode ser perdido em silêncio por falta de GPS
        // (INV-03) — segue com o hash de fallback, mas avisa a pessoa disso.
        locationHash = unknownLocationHash;
        locationCell = null;
        locationStatus =
            'Localização indisponível — o pedido será enviado mesmo assim.';
    }
    setState(() => _locationStatus = locationStatus);

    try {
      final result = await backend.createRedAlert(
        idempotencyKey: key,
        locationHash: locationHash,
        locationCell: locationCell,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _attemptKey = null;
        // "Enviado", não "recebido": `published` diz que o servidor guardou e
        // repassou o pedido, não que o agente o viu. Quem diz isso é o Status
        // (ACK). Nenhuma promessa de atendimento (C-04).
        _state = result.published
            ? 'Pedido enviado ao agente. Acompanhe a resposta na aba Status.'
            : 'Pedido registrado. O aviso ao agente sai assim que a rede permitir.';
      });
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      widget.onFailure?.call(failure);
      // A chave NÃO é limpa aqui: o retry precisa reusar a mesma tentativa.
      setState(() {
        _busy = false;
        _state = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // "Ligar 192" vem ANTES de qualquer pedido de contato (C-04, M-01).
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  key: Key('call_192_notice'),
                  'Em risco de vida, ligue 192 (SAMU). O SinalACS não é um serviço de emergência.',
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 12),
                Call192Button(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Para falar com o agente participante que acompanha você, envie um pedido de contato.',
          textAlign: TextAlign.center,
          style: muted,
        ),
        const SizedBox(height: 12),
        // A chave `panic_button` fica por compatibilidade com os testes de
        // integração e scripts de e2e; o texto visível é o nome acessível
        // (WCAG 2.5.3) e não há `Semantics` em volta, que criaria um segundo nó
        // inerte (WCAG 4.1.2).
        FilledButton.icon(
          key: const Key('panic_button'),
          onPressed: _busy ? null : _sendAlert,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          icon: const Icon(Icons.support_agent),
          label: const Text('Pedir contato ao agente'),
        ),
        const SizedBox(height: 16),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
          const Icon(Icons.location_on_outlined),
          const SizedBox(height: 8),
          Text(_locationStatus, key: const Key('location_status'), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          // SC 4.1.3: é a confirmação de que o pedido saiu — um leitor de tela
          // precisa anunciá-la sem depender de a pessoa varrer a tela de novo.
          Semantics(
            liveRegion: true,
            child: Text(
              _state,
              key: const Key('contact_request_state'),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.patientRisk.accentOnSurface, fontWeight: FontWeight.bold),
            ),
          ),
        ]))),
      ],
    );
  }
}

class TriageScreen extends StatefulWidget {
  const TriageScreen({super.key, this.onComplete, this.onFailure, this.local = false});
  final VoidCallback? onComplete;

  /// Pilar A (C-11, #132): `true` roda a árvore no aparelho
  /// ([SelfAssessmentEngine]), sem `accessToken`, sem rede e sem gravar em
  /// `triage_sessions`. `false` (pilar B, com sessão) chama `triage.evaluate`.
  /// No modo local a tela nunca lê o `BackendScope`.
  final bool local;

  /// Relata ao shell a falha capturada nesta tela. Ver
  /// `_PatientHomeShellState._reportFailure`.
  final ValueChanged<BackendFailure>? onFailure;

  @override
  State<TriageScreen> createState() => _TriageScreenState();
}

/// Um sintoma do formulário, ligado ao parâmetro correspondente de
/// `triage.evaluate`.
///
/// As perguntas são exatamente as seis que o motor do servidor conhece. Antes
/// eram três perguntas de múltipla escolha que **não** mapeavam para o contrato,
/// e o risco era calculado no cliente por comparação de string — duas regras de
/// risco no mesmo produto, o que viola o determinismo exigido pelo PRD (INV-02).
enum TriageSymptom {
  chestPain('chest_pain', 'Você está com dor no peito?'),
  difficultyBreathing('difficulty_breathing', 'Você está com falta de ar?'),
  bleeding('bleeding', 'Você está com algum sangramento?'),
  severeWeakness('severe_weakness', 'Você está com fraqueza intensa ou desmaio?'),
  fever('fever', 'Você está com febre?'),
  persistentVomiting('persistent_vomiting', 'Você está com vômitos que não param?');

  const TriageSymptom(this.key, this.question);

  final String key;
  final String question;
}

class _TriageScreenState extends State<TriageScreen> {
  static const _symptoms = TriageSymptom.values;

  int _step = 0;
  final Map<TriageSymptom, bool> _answers = <TriageSymptom, bool>{};
  bool _busy = false;
  String? _error;

  /// Risco devolvido pelo servidor. `null` enquanto a triagem não foi concluída.
  ///
  /// Não existe cálculo de risco neste arquivo, e não deve passar a existir.
  RiskLevel? _risk;

  bool get _isLastStep => _step == _symptoms.length - 1;

  Future<void> _submit() async {
    final answer = _answers[_symptoms[_step]];
    if (answer == null) return;

    if (!_isLastStep) {
      setState(() => _step++);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final risk = widget.local ? _evaluateOnDevice() : await BackendScope.of(context).evaluateTriage(
        chestPain: _answers[TriageSymptom.chestPain] ?? false,
        difficultyBreathing: _answers[TriageSymptom.difficultyBreathing] ?? false,
        fever: _answers[TriageSymptom.fever] ?? false,
        persistentVomiting: _answers[TriageSymptom.persistentVomiting] ?? false,
        bleeding: _answers[TriageSymptom.bleeding] ?? false,
        severeWeakness: _answers[TriageSymptom.severeWeakness] ?? false,
      );
      if (!mounted) return;
      if (risk == RiskLevel.red) {
        await _showCall192();
        return;
      }
      setState(() {
        _busy = false;
        _risk = risk;
      });
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      widget.onFailure?.call(failure);
      setState(() {
        _busy = false;
        _error = failure.message;
      });
    }
  }

  /// Mesma árvore do `TriageEngine` do backend, no aparelho (C-11). A paridade
  /// nas 64 combinações é provada por
  /// `backend/sinalacs_server/test/unit/self_assessment_parity_test.dart`.
  /// A tradução para [RiskLevel] é por **nome**, nunca por índice.
  RiskLevel _evaluateOnDevice() {
    final level = const SelfAssessmentEngine().evaluate(
      chestPain: _answers[TriageSymptom.chestPain] ?? false,
      difficultyBreathing: _answers[TriageSymptom.difficultyBreathing] ?? false,
      fever: _answers[TriageSymptom.fever] ?? false,
      persistentVomiting: _answers[TriageSymptom.persistentVomiting] ?? false,
      bleeding: _answers[TriageSymptom.bleeding] ?? false,
      severeWeakness: _answers[TriageSymptom.severeWeakness] ?? false,
    );
    return RiskLevel.values.byName(level.name);
  }

  /// Saída de maior gravidade: só a orientação "Ligar 192" (P-09, C-04).
  ///
  /// **Nenhum pedido de contato sai daqui** — nada de `createRedAlert`; o
  /// pedido ao agente é um ato separado, na aba Contato (§INV-03 no piloto,
  /// item 3). A orientação cobre a tela inteira, grava o evento local e só
  /// fecha pela escolha explícita da pessoa; depois a autoavaliação recomeça
  /// do zero, sem guardar as respostas.
  Future<void> _showCall192() async {
    setState(() => _busy = false);
    await showCall192Orientation(context);
    if (!mounted) return;
    setState(() {
      _step = 0;
      _answers.clear();
      _risk = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final risk = _risk;
    if (risk != null) {
      return _TriageResult(risk: risk, onContinue: widget.onComplete, local: widget.local);
    }

    final symptom = _symptoms[_step];
    final answer = _answers[symptom];

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Passo ${_step + 1} de ${_symptoms.length}',
          style: TextStyle(color: context.patientRisk.accentOnSurface, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: (_step + 1) / _symptoms.length),
        const SizedBox(height: 24),
        Text(symptom.question, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        RadioGroup<bool>(
          groupValue: answer,
          onChanged: (value) => setState(() => _answers[symptom] = value ?? false),
          child: Column(
            children: [
              Card(
                child: RadioListTile<bool>(
                  key: Key(symptom.key),
                  value: true,
                  title: const Text('Sim'),
                ),
              ),
              Card(
                child: RadioListTile<bool>(
                  key: Key('${symptom.key}_no'),
                  value: false,
                  title: const Text('Não'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('submit_triage'),
          onPressed: answer == null || _busy ? null : _submit,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          child: _busy
              ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_isLastStep ? 'Concluir triagem' : 'Próxima pergunta'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                key: const Key('triage_error'),
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.patientRisk.dangerOnSurface, fontWeight: FontWeight.bold),
              ),
            ),
          ),
      ],
    );
  }
}

/// Exibe a classificação que veio do servidor.
///
/// A cor é sinal clínico, nunca decoração: vermelho/amarelo/verde mapeiam
/// estritamente o [RiskLevel].
/// Saída da autoavaliação exibida ao participante (C-08, #130). O nível vem do
/// motor e não muda (INV-02); aqui só se escolhe o texto, sem cor nem rótulo de
/// risco clínico.
String _outcomeLabel(RiskLevel risk) => switch (risk) {
      RiskLevel.red => 'Ligar 192',
      RiskLevel.yellow => 'Procurar atendimento',
      RiskLevel.green => 'Cuidar-se em casa',
    };

class _TriageResult extends StatelessWidget {
  const _TriageResult({required this.risk, this.onContinue, this.local = false});

  final RiskLevel risk;
  final VoidCallback? onContinue;

  /// Resultado da autoavaliação local (C-11): nada foi enviado ao agente nem ao
  /// servidor, e a tela diz isso.
  final bool local;

  @override
  Widget build(BuildContext context) {
    // C-08 (#130): uma de três saídas, sem cor clínica. Nenhuma das saídas
    // envia pedido, então nenhum texto promete contato do agente. O vermelho
    // não chega aqui (vira a orientação "Ligar 192" da C-04); o ramo fica para
    // o `switch` seguir exaustivo.
    final guidance = switch (risk) {
      RiskLevel.red => 'Em risco de vida, ligue 192 (SAMU).',
      RiskLevel.yellow => 'Procure uma unidade de saúde para ser avaliado.',
      RiskLevel.green =>
        'Cuide-se em casa e observe os sintomas. Se piorar, procure atendimento ou faça a autoavaliação de novo.',
    };
    final neutral = Theme.of(context).colorScheme.onSurface;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(Icons.assignment_turned_in_outlined, size: 44, color: neutral),
                const SizedBox(height: 16),
                Text(
                  key: const Key('triage_risk'),
                  _outcomeLabel(risk),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: neutral),
                ),
                const SizedBox(height: 12),
                Text(
                  guidance,
                  key: const Key('triage_guidance'),
                  textAlign: TextAlign.center,
                ),
                if (local) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Esta autoavaliação ficou só neste aparelho: nada foi enviado ao agente nem ao servidor.',
                    key: Key('triage_local_notice'),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Orientação gerada pelo protocolo da equipe de saúde.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('triage_continue'),
          onPressed: onContinue,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          child: const Text('Concluir'),
        ),
      ],
    );
  }
}

/// Autoavaliação do pilar A, aberta pela tela de entrada sem conta (C-11, #132;
/// RF04, RF22, RNF09): roda no aparelho, sem sessão, sem rede e sem registro no
/// servidor. A saída de maior gravidade é a orientação "Ligar 192" (C-04).
class LocalSelfAssessmentScreen extends StatelessWidget {
  const LocalSelfAssessmentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Autoavaliação')),
      body: SafeArea(
        child: TriageScreen(
          local: true,
          onComplete: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}

/// Catálogo de condições que a tela oferece para marcar/desmarcar — mesmo
/// conjunto que `spec/idea.md` documenta como a origem do produto ("Perfil
/// Clínico e Cadastro de Crônicos"): diabetes, hipertensão, uso contínuo de
/// insulina. O que vai para `patients.updateChronicConditions` é só o
/// subconjunto marcado deste catálogo — não é texto livre, e os valores
/// batem com o que o seed de desenvolvimento já grava
/// (`bin/seed_health_data.dart`).
const List<String> _chronicConditionCatalog = [
  'diabetes',
  'hipertensão',
  'uso contínuo de insulina',
];

String _conditionLabel(String condition) =>
    condition.isEmpty ? condition : condition[0].toUpperCase() + condition.substring(1);

class ClinicalProfileScreen extends StatefulWidget {
  const ClinicalProfileScreen({super.key});
  @override
  State<ClinicalProfileScreen> createState() => _ClinicalProfileScreenState();
}

class _ClinicalProfileScreenState extends State<ClinicalProfileScreen> {
  Map<String, bool>? _conditions;
  String? _error;
  String? _confirmation;
  bool _saving = false;
  bool _requestedLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Mesmo motivo de `_RemindersScreenState`: `BackendScope.of` depende do
    // `InheritedWidget` acima na árvore, que só está disponível a partir
    // daqui — não em `initState`.
    if (!_requestedLoad) {
      _requestedLoad = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final saved = await BackendScope.of(context).myChronicConditions();
      if (!mounted) return;
      setState(() {
        _conditions = {
          for (final condition in _chronicConditionCatalog) condition: saved.contains(condition),
        };
        _error = null;
      });
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    }
  }

  Future<void> _save() async {
    final conditions = _conditions;
    if (conditions == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _confirmation = null;
    });
    try {
      // Substitui a lista inteira — não é um merge com o que o servidor já
      // tinha, mesma semântica de `patients.updateChronicConditions`.
      final selected = [for (final entry in conditions.entries) if (entry.value) entry.key];
      await BackendScope.of(context).updateChronicConditions(selected);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _confirmation = 'Perfil clínico atualizado.';
      });
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final conditions = _conditions;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Condições de saúde e histórico', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Essas informações apoiam a priorização clínica.'),
        const SizedBox(height: 16),
        if (_error != null)
          // SC 4.1.3, mesmo padrão das outras telas: sem `liveRegion` um
          // leitor de tela não saberia que carregar ou salvar falhou.
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('clinical_profile_error'),
                style: TextStyle(color: context.patientRisk.dangerOnSurface, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        if (_confirmation != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(_confirmation!, key: const Key('clinical_profile_confirmation')),
            ),
          ),
        if (conditions == null && _error == null)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (conditions != null) ...[
          ...conditions.entries.map(
            (entry) => Card(
              child: CheckboxListTile(
                key: Key('chronic_condition_${entry.key}'),
                value: entry.value,
                onChanged: (value) => setState(() => conditions[entry.key] = value ?? false),
                title: Text(_conditionLabel(entry.key)),
                subtitle: Text(entry.value ? 'Ativo' : 'Inativo'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('save_clinical_profile_button'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Salvar alterações no perfil'),
          ),
        ],
      ],
    );
  }
}

/// Painel "Meus Dados" (LGPD, spec/lgpd_design.md linhas 417/581-595):
/// confirmação de que os dados do paciente estão sendo tratados, acesso ao
/// que está cadastrado e uma opção de exportação. Consome
/// `patients.myData`, escopado ao próprio paciente pelo token — nunca há
/// parâmetro de id.
class MyDataScreen extends StatefulWidget {
  const MyDataScreen({super.key});
  @override
  State<MyDataScreen> createState() => _MyDataScreenState();
}

class _MyDataScreenState extends State<MyDataScreen> {
  PatientDataOverview? _data;
  String? _error;
  String? _confirmation;

  /// Texto de uma correção ainda não aceita pelo servidor.
  String? _pendingCorrection;
  bool _requestedLoad = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Mesmo motivo de `_RemindersScreenState`/`_ClinicalProfileScreenState`:
    // `BackendScope.of` só está disponível a partir daqui, não em `initState`.
    if (!_requestedLoad) {
      _requestedLoad = true;
      _load();
    }
  }

  Future<void> _load() async {
    final backend = BackendScope.of(context);
    final reminders = RemindersScope.of(context);
    try {
      final data = await backend.myData();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
      await _alignLocalRemindersMirror(reminders, data);
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    }
  }

  /// O servidor é a fonte da decisão de lembretes (`consent_logs`); o store
  /// local é só o espelho que `RemindersScreen` consulta (ver
  /// `ConsentPreferences`). Alinhar aqui cobre a revogação feita nesta tela e
  /// também o aparelho que entrou por caminho que não passou pelo onboarding,
  /// que nunca teve espelho. Sem decisão de lembretes no servidor,
  /// não mexe em nada.
  Future<void> _alignLocalRemindersMirror(RemindersScope scope, PatientDataOverview data) async {
    final granted = currentConsentDecisions(data.consents)[ConsentPurpose.localReminders];
    if (granted == null) return;
    await _applyLocalRemindersDecision(scope, granted);
  }

  Future<void> _applyLocalRemindersDecision(RemindersScope scope, bool granted) async {
    try {
      if (await scope.consentPreferences.localRemindersGranted() != granted) {
        await scope.consentPreferences.saveLocalRemindersConsent(granted);
      }
      if (!granted) await deactivateAllReminders(scope);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error =
          'Sua escolha foi registrada, mas os lembretes deste aparelho não puderam ser atualizados.');
    }
  }

  Future<bool> _confirmRevocation(ConsentPurpose purpose) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Revogar consentimento?'),
        content: Text(
          '${consentPurposeLabel(purpose)}: seus dados deixam de ser usados para esta '
          'finalidade a partir de agora. Você pode conceder de novo quando quiser.'
          '${purpose == ConsentPurpose.localReminders ? ' Os lembretes agendados neste aparelho serão desativados.' : ''}',
        ),
        actions: [
          TextButton(
            key: const Key('consent_revoke_cancel'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('consent_revoke_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Revogar'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// LGPD-RF05: revogar pede confirmação explícita; conceder, não. O
  /// interruptor segue a decisão devolvida pelo servidor no recarregamento,
  /// então uma falha o deixa exatamente como estava.
  Future<void> _changeConsent(ConsentPurpose purpose, bool granted) async {
    if (_busy) return;
    if (!granted && !await _confirmRevocation(purpose)) return;
    if (!mounted) return;
    final backend = BackendScope.of(context);
    final reminders = RemindersScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _confirmation = null;
    });
    try {
      final record = await backend.updateConsent(purpose: purpose, granted: granted);
      if (purpose == ConsentPurpose.segmentedPush && granted && mounted) {
        unawaited(registerPushDevice(backend, PushTokenScope.maybeOf(context), consentKnownGranted: true));
      }
      // A decisão já está gravada no servidor: aplicar no aparelho aqui, sem
      // depender do recarregamento abaixo — se ele falhar, um lembrete
      // agendado continuaria disparando depois de uma revogação confirmada.
      if (purpose == ConsentPurpose.localReminders) {
        await _applyLocalRemindersDecision(reminders, granted);
      }
      if (!mounted) return;
      setState(() => _confirmation = '${consentPurposeLabel(purpose)}: consentimento '
          '${granted ? 'concedido' : 'revogado'} em ${_formatDate(record.timestamp.toLocal())}.');
      await _load();
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Envia um pedido e recarrega. Mesmo formato de [_changeConsent]: `_busy`
  /// desabilita os controles enquanto a chamada está em voo, e é isso que
  /// impede o segundo toque de virar segundo pedido.
  /// `true` quando o servidor aceitou o pedido.
  Future<bool> _submitRequest(
    Future<PatientDataSubjectRequestRecord> Function(PatientBackend backend) call,
    String done,
  ) async {
    final backend = BackendScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _confirmation = null;
    });
    try {
      final record = await call(backend);
      if (!mounted) return true;
      setState(() => _confirmation = '$done. Resposta até ${_formatDate(record.dueAt.toLocal())}.');
      await _load();
      return true;
    } on BackendFailure catch (failure) {
      if (!mounted) return false;
      setState(() => _error = failure.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestDeletion() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Solicitar exclusão dos seus dados?'),
        content: const Text(
          'A coordenação do piloto analisa o pedido em até 15 dias e a resposta aparece aqui. '
          'Registros de saúde (alertas, triagens e visitas) podem ser mantidos pelo prazo '
          'legal de 5 anos e anonimizados depois, em vez de apagados. Enquanto o pedido '
          'estiver em análise, o app continua funcionando — inclusive o botão de emergência.',
        ),
        actions: [
          TextButton(
            key: const Key('deletion_request_cancel'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('deletion_request_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Solicitar exclusão'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _submitRequest((backend) => backend.requestDataDeletion(), 'Pedido de exclusão registrado');
  }

  Future<void> _requestCorrection() async {
    if (_busy) return;
    // Sem `barrierDismissible`: tocar fora fecharia o diálogo com `null` e
    // apagaria o rascunho. Só "Cancelar" descarta de propósito.
    final details = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CorrectionRequestDialog(initialText: _pendingCorrection),
    );
    if (details == null || !mounted) {
      // Cancelou de propósito: o rascunho não fica para trás.
      _pendingCorrection = null;
      return;
    }
    // Guardado até o servidor aceitar: se o envio falhar, o texto volta quando
    // a pessoa reabrir o diálogo, em vez de ser digitado de novo.
    _pendingCorrection = details;
    final ok = await _submitRequest(
      (backend) => backend.requestDataCorrection(details),
      'Pedido de correção registrado',
    );
    if (ok) _pendingCorrection = null;
  }

  String _requestTypeLabel(DataSubjectRequestType type) => switch (type) {
        DataSubjectRequestType.deletion => 'Exclusão dos dados',
        DataSubjectRequestType.correction => 'Correção de dados',
      };

  String _requestStatusLabel(DataSubjectRequestStatus status) => switch (status) {
        DataSubjectRequestStatus.open => 'Em análise',
        DataSubjectRequestStatus.inReview => 'Em análise',
        DataSubjectRequestStatus.completed => 'Atendido',
        DataSubjectRequestStatus.rejected => 'Recusado',
      };

  /// dd/mm/aaaa. Não converte fuso: quem passa um instante (consentimento,
  /// pedido) chama `.toLocal()` antes; a data de nascimento é meia-noite UTC e
  /// passa como está, senão cairia no dia anterior no Brasil.
  String _formatDate(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _purposeDescription(ConsentPurpose purpose) => switch (purpose) {
        ConsentPurpose.localReminders =>
          'Notificações de remédios e cuidados que você agenda em "Lembretes".',
        ConsentPurpose.segmentedPush =>
          'Avisos da coordenação do piloto para a sua microárea. Ainda não são enviados nesta versão.',
        ConsentPurpose.healthDataProcessing => 'Obrigatório para usar o app.',
        ConsentPurpose.termsOfUse => 'Aceito no cadastro.',
      };

  /// JSON da "exportação" pedida por spec/lgpd_design.md — não há
  /// infraestrutura de e-mail/arquivo nesta etapa, então a saída é a área de
  /// transferência: a pessoa cola onde quiser salvar ou compartilhar.
  Map<String, Object?> _toJson(PatientDataOverview data) => {
        'nome': data.name,
        'dataNascimento': data.birthDate.toIso8601String(),
        'contatoEmergencia': data.emergencyContact,
        'pacienteCronico': data.isChronic,
        'condicoesCronicas': data.chronicConditions,
        'consentimentos': [
          for (final consent in data.consents)
            {
              'finalidade': consent.purpose,
              'decisao': consent.action,
              'versao': consent.version,
              'data': consent.timestamp.toIso8601String(),
            },
        ],
        'historicoDeClassificacaoDeRisco': [
          for (final event in data.riskHistory)
            {
              'origem': event.source,
              'risco': event.riskLevel.name,
              'data': event.recordedAt.toIso8601String(),
            },
        ],
        'pedidos': [
          for (final request in data.requests)
            {
              'tipo': request.type.name,
              'situacao': request.status.name,
              if (request.details != null) 'detalhes': request.details,
              'data': request.createdAt.toIso8601String(),
              'prazo': request.dueAt.toIso8601String(),
            },
        ],
      };

  Future<void> _export() async {
    final data = _data;
    if (data == null) return;
    final json = const JsonEncoder.withIndent('  ').convert(_toJson(data));
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() => _confirmation = 'Dados copiados. Cole onde quiser salvar ou compartilhar.');
  }

  String _sourceLabel(String source) => switch (source) {
        'alert' => 'Pedido de contato',
        'triage' => 'Triagem',
        _ => source,
      };

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final decisions = data == null
        ? const <ConsentPurpose, bool>{}
        : currentConsentDecisions(data.consents);
    final openDeletion = data?.requests.any((r) =>
            r.type == DataSubjectRequestType.deletion &&
            (r.status == DataSubjectRequestStatus.open ||
                r.status == DataSubjectRequestStatus.inReview)) ??
        false;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Meus dados', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text(
          'Confirmação de que seus dados pessoais estão sendo tratados pelo '
          'SinalACS, o que está cadastrado, suas escolhas de consentimento, '
          'pedidos de correção ou exclusão, e uma cópia para guardar.',
        ),
        const SizedBox(height: 16),
        const Padding(padding: EdgeInsets.only(bottom: 16), child: LocalProtectionNotice()),
        if (_error != null)
          // SC 4.1.3, mesmo padrão das outras telas: sem `liveRegion` um
          // leitor de tela não saberia que carregar falhou.
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('my_data_error'),
                style: TextStyle(color: context.patientRisk.dangerOnSurface, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        if (_confirmation != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(_confirmation!, key: const Key('my_data_confirmation')),
            ),
          ),
        if (data == null && _error == null)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (data != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(data.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Data de nascimento: ${_formatDate(data.birthDate)}'),
                  Text('Contato de emergência: ${data.emergencyContact}'),
                  Text('Condição crônica: ${data.isChronic ? 'Sim' : 'Não'}'),
                  if (data.chronicConditions.isNotEmpty)
                    Text('Condições: ${data.chronicConditions.map(_conditionLabel).join(', ')}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Suas escolhas de consentimento', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            decisions[ConsentPurpose.healthDataProcessing] == true
                ? '${consentPurposeLabel(ConsentPurpose.healthDataProcessing)}: concedido — '
                    'obrigatório para usar o app. Para retirá-lo, solicite a exclusão dos seus dados abaixo.'
                : '${consentPurposeLabel(ConsentPurpose.healthDataProcessing)}: sem registro de consentimento.',
            key: const Key('consent_health_data_notice'),
          ),
          for (final purpose in const [ConsentPurpose.localReminders, ConsentPurpose.segmentedPush])
            SwitchListTile(
              key: Key('consent_switch_${purpose.name}'),
              contentPadding: EdgeInsets.zero,
              title: Text(consentPurposeLabel(purpose)),
              subtitle: Text(_purposeDescription(purpose)),
              value: decisions[purpose] ?? false,
              onChanged: _busy ? null : (value) => _changeConsent(purpose, value),
            ),
          const SizedBox(height: 16),
          const Text('Histórico de consentimentos', style: TextStyle(fontWeight: FontWeight.bold)),
          if (data.consents.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Nenhum consentimento registrado.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            )
          else
            ...data.consents.map(
              (consent) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(consentRecordLabel(consent.purpose)),
                subtitle: Text('${consent.action == 'granted' ? 'Concedido' : 'Recusado'} · '
                    'v${consent.version} · ${_formatDate(consent.timestamp.toLocal())}'),
              ),
            ),
          const SizedBox(height: 16),
          const Text('Histórico de autoavaliações', style: TextStyle(fontWeight: FontWeight.bold)),
          if (data.riskHistory.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Nenhum evento registrado.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            )
          else
            ...data.riskHistory.map(
              (event) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${_sourceLabel(event.source)} · ${_outcomeLabel(event.riskLevel)}'),
                subtitle: Text(event.recordedAt.toIso8601String().split('T').first),
              ),
            ),
          const SizedBox(height: 16),
          const Text('Pedidos sobre seus dados', style: TextStyle(fontWeight: FontWeight.bold)),
          if (data.requests.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Nenhum pedido feito.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            )
          else
            ...data.requests.map(
              (request) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${_requestTypeLabel(request.type)} · ${_requestStatusLabel(request.status)}'),
                subtitle: Text([
                  'Pedido em ${_formatDate(request.createdAt.toLocal())} · '
                      'resposta até ${_formatDate(request.dueAt.toLocal())}',
                  if (request.details != null) '"${request.details}"',
                  if (request.resolution != null && request.resolution!.isNotEmpty)
                    'Resposta: ${request.resolution}',
                ].join('\n')),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('request_deletion_button'),
            onPressed: _busy || openDeletion ? null : _requestDeletion,
            icon: const Icon(Icons.delete_outline),
            label: Text(openDeletion ? 'Exclusão já solicitada — em análise' : 'Solicitar exclusão dos dados'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('request_correction_button'),
            onPressed: _busy ? null : _requestCorrection,
            icon: const Icon(Icons.edit_note_outlined),
            label: const Text('Solicitar correção'),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('export_my_data_button'),
            onPressed: _export,
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copiar meus dados (JSON)'),
          ),
        ],
      ],
    );
  }
}

/// Pede o texto de uma correção (LGPD-RF08). Devolve o texto já sem espaços
/// nas pontas, ou `null` se a pessoa cancelar. O limite de 500 é o mesmo que o
/// servidor impõe (`correctionDetailsMaxLength`); o servidor revalida, porque
/// o app não é a única origem possível da chamada.
class _CorrectionRequestDialog extends StatefulWidget {
  const _CorrectionRequestDialog({this.initialText});

  final String? initialText;

  @override
  State<_CorrectionRequestDialog> createState() => _CorrectionRequestDialogState();
}

class _CorrectionRequestDialogState extends State<_CorrectionRequestDialog> {
  late final _controller = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final details = _controller.text.trim();
    return AlertDialog(
      title: const Text('Solicitar correção'),
      content: TextField(
        key: const Key('correction_details_field'),
        controller: _controller,
        maxLength: 500,
        maxLines: 4,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'O que precisa ser corrigido?',
          helperText: 'Condições crônicas você mesmo atualiza em "Perfil clínico".',
          helperMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          key: const Key('correction_request_cancel'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('correction_request_submit'),
          onPressed: details.isEmpty ? null : () => Navigator.pop(context, details),
          child: const Text('Enviar pedido'),
        ),
      ],
    );
  }
}

/// Acompanhamento da solicitação do paciente (RF05, decisão §5) — consome
/// `alerts.statusFor`, escopado ao próprio paciente pelo token.
///
/// Antes mostrava sempre "Solicitação de visita #4082" com passos fixos,
/// inclusive para quem nunca disparou um alerta (L-03, "Tela de Status
/// mente para o paciente" em spec/validation_report.md). Estado próprio
/// (não no shell): um teste existente constrói `PatientHomeShell` só sob
/// `RemindersScope`, sem `BackendScope` — buscar o status no shell quebraria
/// esse teste mesmo quando a aba aberta é outra.
class StatusScreen extends StatelessWidget {
  const StatusScreen({super.key, this.syncInterval = const Duration(minutes: 5), this.onFailure});

  /// Intervalo da sincronização periódica em segundo plano, além da busca ao
  /// abrir a aba e do botão manual. Produção usa o default (5 minutos);
  /// testes passam um valor curto para não esperar tempo real.
  final Duration syncInterval;

  /// Relata ao shell a falha capturada nesta tela. Ver
  /// `_PatientHomeShellState._reportFailure`.
  final ValueChanged<BackendFailure>? onFailure;

  @override
  Widget build(BuildContext context) => _StatusScreenBody(
        syncInterval: syncInterval,
        onFailure: onFailure,
      );
}

class _StatusScreenBody extends StatefulWidget {
  const _StatusScreenBody({required this.syncInterval, this.onFailure});

  final Duration syncInterval;
  final ValueChanged<BackendFailure>? onFailure;

  @override
  State<_StatusScreenBody> createState() => _StatusScreenBodyState();
}

class _StatusScreenBodyState extends State<_StatusScreenBody> with WidgetsBindingObserver {
  bool _loading = false;
  AlertStatusResult? _status;
  String? _error;
  DateTime? _checkedAt;
  bool _requestedLoad = false;

  /// `null` quando nenhum ciclo periódico está agendado (app em segundo
  /// plano, ou ainda não iniciado).
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // BackendScope.of(context) só é seguro a partir daqui, não em
    // initState — mesmo padrão de RemindersScreen._requestedLoad.
    if (!_requestedLoad) {
      _requestedLoad = true;
      _load();
      _startPeriodicSync();
    }
  }

  /// Sincronização periódica em segundo plano: repete `_load()` a cada
  /// `widget.syncInterval` enquanto a aba Status está montada e o app em
  /// primeiro plano — sem isto, o paciente só via um status novo reabrindo
  /// a aba ou apertando "Verificar status agora".
  void _startPeriodicSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(widget.syncInterval, (_) => _load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Um Timer em segundo plano no Android não é confiável e só gastaria
      // bateria; a tentativa volta ao primeiro plano — mesmo padrão do ACS
      // (`_AcsHomeShellState._periodicSyncTimer`).
      _syncTimer?.cancel();
      _syncTimer = null;
    } else if (state == AppLifecycleState.resumed) {
      _load();
      _startPeriodicSync();
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final status = await BackendScope.of(context).statusFor();
      if (!mounted) return;
      setState(() {
        _status = status;
        _checkedAt = DateTime.now();
      });
    } on BackendFailure catch (failure) {
      if (!mounted) return;
      widget.onFailure?.call(failure);
      setState(() => _error = failure.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível verificar o status da solicitação.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = _status;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            // SC 4.1.3, mesmo padrão do erro de login/onboarding/lembretes.
            child: Semantics(
              liveRegion: true,
              child: Text(
                key: const Key('status_error'),
                _error!,
                style: TextStyle(color: context.patientRisk.dangerOnSurface, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        if (current == null || !current.found)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    key: const Key('status_empty'),
                    _loading ? 'Verificando...' : 'Nenhum pedido de contato registrado ainda.',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Um pedido de contato enviado ao agente aparece aqui, com a resposta dele.',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          )
        else
          _StatusCard(status: current),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('refresh_status'),
          onPressed: _loading ? null : _load,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
          child: _loading
              ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Verificar status agora'),
        ),
        if (_checkedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Verificado às ${_formatTime(_checkedAt!)}',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// Estado do último pedido de contato (RF05 no piloto, C-04).
///
/// Estados descritivos do que aconteceu com o pedido, nunca uma promessa:
/// sem rótulo de risco ou de urgência, e sem "Atendido". O servidor ainda
/// devolve `riskLevel`, que esta tela deixa de mostrar de propósito.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status});

  final AlertStatusResult status;

  @override
  Widget build(BuildContext context) {
    final statusLabel = switch (status.status) {
      AlertStatus.pending => 'Enviado — aguardando o agente confirmar',
      AlertStatus.acknowledged => 'Visto pelo agente participante',
      // "Encerrado", não "Atendido": o agente fechou o pedido; o app não sabe,
      // nem promete, que houve atendimento.
      AlertStatus.resolved => 'Encerrado pelo agente participante',
      // Sem escritor hoje (escalonar mantém `pending`, #44); o rótulo antigo
      // prometia o SAMU. O escalonamento do piloto é para a coordenação (RF19).
      AlertStatus.escalated => 'Repassado à coordenação do piloto',
      null => 'Sem status',
    };
    final triggeredAt = status.triggeredAt;
    final acknowledgedAt = status.acknowledgedAt;
    final resolvedAt = status.resolvedAt;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              key: Key('status_title'),
              'Pedido de contato',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            if (triggeredAt != null) ...[
              const SizedBox(height: 8),
              Text('Enviado às ${_formatTime(triggeredAt)}'),
            ],
            const SizedBox(height: 16),
            Text(
              key: const Key('status_label'),
              statusLabel,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (acknowledgedAt != null) ...[
              const SizedBox(height: 4),
              Text('Confirmado pelo agente às ${_formatTime(acknowledgedAt)}'),
            ],
            if (resolvedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                key: const Key('status_resolved_at'),
                'Encerrado às ${_formatTime(resolvedAt)}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatTime(DateTime value) {
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

/// Cancela no sistema operacional e desativa no store todo lembrete ativo.
///
/// É o que acontece quando o consentimento de lembretes não está (ou deixou de
/// estar) concedido: `RemindersScreen` chama ao abrir, e "Meus dados" chama ao
/// saber de uma revogação — sem isso, um lembrete agendado antes continuaria
/// disparando até a pessoa abrir "Lembretes" (LGPD-RF05). Devolve se algum
/// lembrete foi alterado.
Future<bool> deactivateAllReminders(RemindersScope scope) async {
  final stillActive = (await scope.store.list()).where((r) => r.active).toList();
  for (final r in stillActive) {
    await scope.scheduler.cancel(r.id);
    await scope.store.save(r.copyWith(active: false));
  }
  return stillActive.isNotEmpty;
}

/// Lembretes locais de saúde (medicamento, pesagem, etc.), RF06 §3.1.
///
/// Carrega do [ReminderStore] injetado via [RemindersScope]; abre vazia
/// quando não há nenhum lembrete cadastrado ainda (sem lista fixa de
/// exemplo). Criar/editar grava no store e agenda via [ReminderScheduler];
/// alternar o switch ou excluir grava a mudança e agenda/cancela a
/// notificação correspondente.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  List<Reminder>? _reminders;
  String? _error;
  bool _requestedLoad = false;
  // `null` até o primeiro carregamento terminar, e continua `null` se não
  // houver registro local de consentimento (aparelho que nunca passou pelo
  // onboarding) — distinto de `false` (recusa explícita), embora ambos
  // bloqueiem o agendamento do mesmo jeito (ver `ConsentPreferences`).
  bool? _remindersConsentGranted;

  /// O banco local não abriu (`LocalDatabaseUnavailableException`): a tela
  /// mostra só a mensagem com "Tentar de novo" e "Apagar e recomeçar".
  bool _localDataUnavailable = false;
  bool _localDataBusy = false;

  /// Uma decisão de consentimento em andamento: um segundo toque em
  /// "Autorizar lembretes" não grava nem chama o servidor de novo.
  bool _decidingConsent = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // `RemindersScope.of` depende do `InheritedWidget` acima na árvore, que
    // só está disponível a partir daqui (não em `initState`); a flag evita
    // recarregar a cada rebuild.
    if (!_requestedLoad) {
      _requestedLoad = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final scope = RemindersScope.of(context);
      var reminders = await scope.store.list();
      final consentGranted = await scope.consentPreferences.localRemindersGranted();
      if (consentGranted != true) {
        // Recusa (ou estado desconhecido, tratado como recusa por padrão de
        // segurança): nenhum lembrete pode continuar agendado no sistema
        // operacional depois disso — sem isso, um lembrete criado antes da
        // recusa continuaria disparando mesmo depois dela (LGPD-RF05).
        if (await deactivateAllReminders(scope)) {
          reminders = await scope.store.list();
        }
      }
      if (!mounted) return;
      setState(() {
        _reminders = reminders;
        _remindersConsentGranted = consentGranted;
        _error = null;
        _localDataUnavailable = false;
      });
      _showRecoveryNoticeOnce(scope);
    } on LocalDatabaseUnavailableException {
      _markLocalDataUnavailable();
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível carregar os lembretes.');
    }
  }

  /// O banco recomeçou porque a chave se perdeu: avisa uma vez por execução.
  /// Quem guarda o "uma vez" é o [LocalDataControl], não esta tela, para o
  /// aviso não voltar a cada vez que "Lembretes" é aberta.
  void _showRecoveryNoticeOnce(RemindersScope scope) {
    final control = scope.localData;
    if (control == null || !control.consumeRecoveryNotice()) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'Os lembretes e a autorização de lembretes salvos neste aparelho não puderam ser '
          'recuperados e foram apagados. Autorize de novo e cadastre seus lembretes.',
        ),
        duration: Duration(seconds: 10),
      ),
    );
  }

  void _markLocalDataUnavailable() {
    if (!mounted) return;
    setState(() {
      _localDataUnavailable = true;
      _error = null;
    });
  }

  Future<void> _retryLocalData() async {
    if (_localDataBusy) return;
    final control = RemindersScope.of(context).localData;
    setState(() => _localDataBusy = true);
    try {
      await control?.retryOpen();
    } catch (_) {
      // `_load` abaixo tenta de novo e decide o que mostrar.
    }
    await _load();
    if (mounted) setState(() => _localDataBusy = false);
  }

  Future<void> _resetLocalData() async {
    if (_localDataBusy) return;
    final scope = RemindersScope.of(context);
    final control = scope.localData;
    if (control == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apagar e recomeçar?'),
        content: const Text(
          'Isso apaga os lembretes e a autorização salvos neste aparelho. Não dá para desfazer.',
        ),
        actions: [
          TextButton(
            key: const Key('local_db_reset_cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('local_db_reset_confirm'),
            style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _localDataBusy = true);
    try {
      try {
        await control.deleteEverything();
      } finally {
        // M1: mesmo que apagar falhe depois de o arquivo ter ido, nenhuma
        // notificação dos lembretes pode continuar agendada.
        try {
          await scope.scheduler.cancelAll();
        } catch (_) {
          // O banco já foi apagado (ou a falha acima segue para a tela).
        }
      }
      await _load();
    } on LocalDatabaseUnavailableException {
      _markLocalDataUnavailable();
    } catch (_) {
      _markLocalDataUnavailable();
    } finally {
      if (mounted) setState(() => _localDataBusy = false);
    }
  }

  /// Decisão do [ReminderConsentCard] ou de "Autorizar lembretes".
  ///
  /// Grava no aparelho primeiro. Com sessão, informa o servidor pelo mesmo
  /// `updateConsent` de "Meus dados", sem esperar: uma falha lá não desfaz a
  /// decisão local nem trava a tela, e "Meus dados" alinha o espelho depois
  /// (`_alignLocalRemindersMirror`).
  Future<void> _decideRemindersConsent(bool granted) async {
    if (_decidingConsent) return;
    _decidingConsent = true;
    try {
      await _applyRemindersConsent(granted);
    } finally {
      _decidingConsent = false;
    }
  }

  Future<void> _applyRemindersConsent(bool granted) async {
    final scope = RemindersScope.of(context);
    // `getInheritedWidgetOfExactType`: a tela pode ser montada sem
    // `BackendScope` (teste de Lembretes), e então não há sessão.
    final backend = context.getInheritedWidgetOfExactType<BackendScope>()?.backend;
    try {
      await scope.consentPreferences.saveLocalRemindersConsent(granted);
    } on LocalDatabaseUnavailableException {
      _markLocalDataUnavailable();
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível salvar sua escolha neste aparelho.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _remindersConsentGranted = granted;
      _error = null;
    });
    final session = backend?.session;
    if (backend != null && session != null && !session.isExpired()) {
      unawaited(
        backend
            .updateConsent(purpose: ConsentPurpose.localReminders, granted: granted)
            .then<void>((_) {}, onError: (_) {}),
      );
    }
  }

  // As três escritas abaixo (`_toggleActive`/`_delete`/`_createOrEdit`)
  // seguem o mesmo formato de `_PatientLoginScreenState._enter()`/
  // `_EmergencyScreenState._sendAlert()`/`_OnboardingScreenState._complete()`:
  // `try`/`catch` ao redor da escrita, `setState` limpando o erro em caso de
  // sucesso ou gravando uma mensagem em português em caso de falha, sem
  // deixar a exceção subir sem tratamento — `scheduler.schedule`/`cancel`
  // fala com um plugin de plataforma real (`flutter_local_notifications`),
  // que pode falhar em dispositivo por motivos fora do controle da tela.

  String _consentDeniedMessage(bool? granted) {
    if (granted == false) {
      return 'Você recusou ou revogou o consentimento para lembretes locais — '
          'toque em "Autorizar lembretes" para agendar notificações.';
    }
    return 'Responda acima se autoriza lembretes neste aparelho para ativar notificações.';
  }

  Future<void> _toggleActive(Reminder reminder, bool active) async {
    if (active && _remindersConsentGranted != true) {
      setState(() => _error = _consentDeniedMessage(_remindersConsentGranted));
      return;
    }
    final scope = RemindersScope.of(context);
    final updated = reminder.copyWith(active: active);
    try {
      await scope.store.save(updated);
      if (active) {
        await scope.scheduler.schedule(updated);
      } else {
        await scope.scheduler.cancel(updated.id);
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        _reminders = [for (final r in _reminders ?? const <Reminder>[]) if (r.id == updated.id) updated else r];
      });
      if (active) unawaited(scope.scheduler.requestPermission());
    } on LocalDatabaseUnavailableException {
      _markLocalDataUnavailable();
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível atualizar o lembrete.');
    }
  }

  Future<void> _delete(Reminder reminder) async {
    final scope = RemindersScope.of(context);
    try {
      await scope.store.delete(reminder.id);
      await scope.scheduler.cancel(reminder.id);
      if (!mounted) return;
      setState(() {
        _error = null;
        _reminders = [for (final r in _reminders ?? const <Reminder>[]) if (r.id != reminder.id) r];
      });
    } on LocalDatabaseUnavailableException {
      _markLocalDataUnavailable();
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível excluir o lembrete.');
    }
  }

  Future<void> _createOrEdit({Reminder? existing}) async {
    if (_remindersConsentGranted != true) {
      setState(() => _error = _consentDeniedMessage(_remindersConsentGranted));
      return;
    }
    final result = await showDialog<(String, int, int)>(
      context: context,
      builder: (context) => _ReminderFormDialog(existing: existing),
    );
    if (result == null || !mounted) return;
    final (label, hour, minute) = result;

    final scope = RemindersScope.of(context);
    final base = existing ?? const Reminder(id: 0, label: '', hour: 0, minute: 0, active: true);
    try {
      final saved = await scope.store.save(base.copyWith(label: label, hour: hour, minute: minute));
      if (saved.active) {
        await scope.scheduler.schedule(saved);
      } else {
        await scope.scheduler.cancel(saved.id);
      }
      if (!mounted) return;
      setState(() {
        _error = null;
        final withoutSaved = [for (final r in _reminders ?? const <Reminder>[]) if (r.id != saved.id) r];
        _reminders = [...withoutSaved, saved]..sort(
            (a, b) => a.hour != b.hour ? a.hour - b.hour : a.minute - b.minute,
          );
      });
      // Depois de salvo e agendado, sem `await`: a lista não espera o diálogo
      // do sistema, e uma recusa não desfaz o lembrete (#153).
      if (saved.active) unawaited(scope.scheduler.requestPermission());
    } on LocalDatabaseUnavailableException {
      _markLocalDataUnavailable();
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Não foi possível salvar o lembrete.');
    }
  }

  Widget _buildLocalDataUnavailable(BuildContext context) {
    final canReset = RemindersScope.of(context).localData != null;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'Não foi possível abrir os dados deste aparelho agora. Tente de novo.',
            key: const Key('local_db_unavailable'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton(
              key: const Key('local_db_retry'),
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _localDataBusy ? null : _retryLocalData,
              child: const Text('Tentar de novo'),
            ),
            if (canReset)
              OutlinedButton(
                key: const Key('local_db_reset'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: _localDataBusy ? null : _resetLocalData,
                child: const Text('Apagar e recomeçar'),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_localDataUnavailable) return _buildLocalDataUnavailable(context);
    final reminders = _reminders;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text('Alarmes e medicamentos', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ),
            IconButton(
              key: const Key('reminders_add_button'),
              tooltip: 'Novo alarme',
              onPressed: _remindersConsentGranted == true ? () => _createOrEdit() : null,
              icon: const Icon(Icons.add_alarm_outlined),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Sem decisão local: pergunta aqui mesmo (#136), em vez de mandar a
        // pessoa refazer o cadastro.
        if (reminders != null && _remindersConsentGranted == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ReminderConsentCard(onDecision: _decideRemindersConsent),
          ),
        // Limite da cifra local (#136): visível onde o usuário do pilar A chega.
        const Padding(padding: EdgeInsets.only(bottom: 16), child: LocalProtectionNotice()),
        if (reminders != null && _remindersConsentGranted == false)
          // SC 4.1.3, mesmo padrão do banner de erro logo abaixo: quem usa
          // leitor de tela precisa saber por que o botão "+" está desabilitado.
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Container(
              key: const Key('reminders_consent_denied_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _consentDeniedMessage(_remindersConsentGranted),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // A recusa gravada se desfaz aqui, sem passar por "Meus
                  // dados"; o cartão não volta a insistir a cada abertura.
                  OutlinedButton(
                    key: const Key('reminders_authorize'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
                    onPressed: () => _decideRemindersConsent(true),
                    child: const Text('Autorizar lembretes'),
                  ),
                ],
              ),
            ),
          ),
        if (_error != null)
          // SC 4.1.3: mesmo padrão do erro de login/onboarding — sem
          // `liveRegion` um leitor de tela não saberia que a operação (carregar,
          // salvar, alternar ou excluir um lembrete) falhou.
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('reminders_error'),
                style: TextStyle(color: context.patientRisk.dangerOnSurface, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        // As três ramificações abaixo são mutuamente exclusivas e, juntas,
        // não cobrem "reminders == null && _error != null" (carregamento
        // falhou): nesse caso só o banner de erro acima aparece, sem spinner
        // por baixo. Uma falha ao salvar/alternar/excluir, ao contrário, faz
        // `_error` e `_reminders` (já carregado antes) conviverem — o banner
        // aparece por cima da lista existente, não no lugar dela.
        if (reminders == null && _error == null)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (reminders != null && reminders.isEmpty)
          Padding(
            key: const Key('reminders_empty_state'),
            padding: const EdgeInsets.only(top: 40),
            child: Center(
              child: Text(
                'Você ainda não tem lembretes. Toque em "+" para criar o primeiro.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else if (reminders != null)
          ...reminders.map(
            (reminder) => Card(
              child: Column(
                children: [
                  ListTile(
                    key: Key('reminder_tile_${reminder.id}'),
                    title: Text(_reminderLabel(reminder)),
                    subtitle: Text(reminder.active ? 'Ativo' : 'Pausado'),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          key: Key('reminder_edit_${reminder.id}'),
                          tooltip: 'Editar lembrete',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _createOrEdit(existing: reminder),
                        ),
                        IconButton(
                          key: Key('reminder_delete_${reminder.id}'),
                          tooltip: 'Excluir lembrete',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _delete(reminder),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    key: Key('reminder_switch_${reminder.id}'),
                    value: reminder.active,
                    onChanged: (value) => _toggleActive(reminder, value),
                    title: const Text('Notificação ativa'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String _reminderLabel(Reminder reminder) {
  final hour = reminder.hour.toString().padLeft(2, '0');
  final minute = reminder.minute.toString().padLeft(2, '0');
  return '$hour:$minute - ${reminder.label}';
}

/// Formulário de criação/edição de um [Reminder]: descrição livre + horário.
/// Devolve `(label, hour, minute)` ao confirmar, ou `null` se cancelado.
class _ReminderFormDialog extends StatefulWidget {
  const _ReminderFormDialog({this.existing});

  final Reminder? existing;

  @override
  State<_ReminderFormDialog> createState() => _ReminderFormDialogState();
}

class _ReminderFormDialogState extends State<_ReminderFormDialog> {
  late final _labelController = TextEditingController(text: widget.existing?.label ?? '');
  late TimeOfDay _time = widget.existing != null
      ? TimeOfDay(hour: widget.existing!.hour, minute: widget.existing!.minute)
      : TimeOfDay.now();

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  @override
  Widget build(BuildContext context) {
    final label = _labelController.text.trim();
    return AlertDialog(
      title: Text(widget.existing == null ? 'Novo lembrete' : 'Editar lembrete'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('reminder_label_field'),
            controller: _labelController,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Descrição (ex.: Losartana 50 mg)'),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const Key('reminder_time_button'),
            onPressed: _pickTime,
            icon: const Icon(Icons.access_time),
            label: Text(_time.format(context)),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('reminder_save_button'),
          onPressed: label.isEmpty ? null : () => Navigator.pop(context, (label, _time.hour, _time.minute)),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

class ThemeSettingsScreen extends StatelessWidget {
  const ThemeSettingsScreen({required this.controller, super.key});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: controller,
    builder: (context, mode, _) => ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Aparência', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Escolha como o app deve se apresentar neste aparelho.'),
        const SizedBox(height: 16),
        RadioGroup<ThemeMode>(
          groupValue: mode,
          onChanged: (value) { if (value != null) controller.setThemeMode(value); },
          child: const Column(children: [
            Card(child: RadioListTile<ThemeMode>(key: Key('theme_light'), value: ThemeMode.light, title: Text('Claro'))),
            Card(child: RadioListTile<ThemeMode>(key: Key('theme_dark'), value: ThemeMode.dark, title: Text('Escuro'))),
            Card(child: RadioListTile<ThemeMode>(key: Key('theme_system'), value: ThemeMode.system, title: Text('Automático (segue o sistema)'))),
          ]),
        ),
      ],
    ),
  );
}

class _PatientHeader extends StatelessWidget implements PreferredSizeWidget {
  const _PatientHeader({required this.eyebrow, required this.title}); final String eyebrow; final String title;
  @override Size get preferredSize => const Size.fromHeight(72);
  @override Widget build(BuildContext context) => AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(eyebrow.toUpperCase(), style: TextStyle(fontSize: 10, color: context.patientRisk.accentOnSurface, fontWeight: FontWeight.bold)), Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))]), actions: const [Padding(padding: EdgeInsets.only(right: 16), child: CircleAvatar(child: Icon(Icons.person_outline)))]) ;
}

/// Ação "Apagar meus dados" (C-10, #131), disponível sem cadastro (pilar A) e
/// com sessão (pilar B).
///
/// Apaga o banco local — lembretes, consentimento local e a trilha local de
/// eventos — pela chave do `LocalDataControl` (em produção, o
/// `PatientLocalDatabase.deleteEverything()`, que destrói também a chave do
/// Keystore) e cancela as notificações agendadas. Com sessão ativa, abre o
/// pedido de eliminação existente (`PatientBackend.requestDataDeletion`) e
/// encerra a sessão; sem sessão, só o aparelho.
///
/// Ordem do pilar B (tudo ou nada): o pedido vai ao servidor primeiro; se ele
/// falhar, nada local é apagado e a pessoa pode tentar de novo — apagar local
/// e depois descobrir que o pedido não saiu deixaria o pilar B sem caminho de
/// eliminação no servidor.
///
/// As dependências vêm prontas de quem monta a tela "Sobre" (a tela não
/// conhece os escopos do app). Sem [localData], a ação não é exibida — mesmo
/// recorte de "Apagar e recomeçar" da tela de lembretes (R12).
class EraseMyDataSection extends StatefulWidget {
  const EraseMyDataSection({
    super.key,
    this.localData,
    this.scheduler,
    this.backend,
    this.onSessionEnded,
  });

  final LocalDataControl? localData;
  final ReminderScheduler? scheduler;
  final PatientBackend? backend;

  /// Chamado depois de apagar, quando a sessão existia: quem abriu a tela
  /// decide como voltar ao login (o shell remove a pilha inteira).
  final VoidCallback? onSessionEnded;

  @override
  State<EraseMyDataSection> createState() => _EraseMyDataSectionState();
}

class _EraseMyDataSectionState extends State<EraseMyDataSection> {
  bool _busy = false;
  String? _error;

  Future<void> _erase() async {
    if (_busy) return;
    final localData = widget.localData;
    if (localData == null) return;
    final backend = widget.backend;
    final hasSession = backend != null && backend.isAuthenticated;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apagar meus dados deste aparelho?'),
        content: Text(
          'Tudo o que o SinalACS guarda neste aparelho será apagado agora — '
          'lembretes, a trilha local de eventos e a chave do banco cifrado — '
          'e não poderá ser recuperado. As notificações agendadas serão '
          'canceladas.${hasSession ? ' Seu acesso no app será encerrado e um pedido de eliminação dos dados será enviado à coordenação do piloto.' : ''}',
        ),
        actions: [
          TextButton(
            key: const Key('erase_my_data_cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('erase_my_data_confirm'),
            style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Apagar meus dados'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    // Pilar B: o pedido de eliminação existente sai primeiro; recusa do
    // servidor não apaga nada local (tudo ou nada, ver doc da classe).
    if (hasSession) {
      try {
        await backend.requestDataDeletion();
      } on BackendFailure catch (failure) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = failure.message;
        });
        return;
      }
    }

    // Apagar local + cancelar notificações (M1: o cancelamento roda mesmo se
    // apagar falhar, como em `_resetLocalData`).
    try {
      try {
        await localData.deleteEverything();
      } finally {
        try {
          await widget.scheduler?.cancelAll();
        } catch (_) {
          // Cancelar é melhor esforço: não muda o desfecho do apagar.
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Não foi possível apagar os dados deste aparelho. Tente de novo.';
      });
      return;
    }

    // Sessão encerrada (C-10): o JWT sai da memória; a credencial de
    // dispositivo continua no aparelho para entrar de novo com o PIN.
    backend?.clearSession();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          hasSession
              ? 'Dados deste aparelho apagados. O pedido de eliminação foi enviado.'
              : 'Dados deste aparelho apagados.',
        ),
      ),
    );
    widget.onSessionEnded?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.localData == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: const Key('erase_my_data_button'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
          onPressed: _busy ? null : _erase,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Apagar meus dados'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('erase_my_data_error'),
                style: TextStyle(
                  color: context.patientRisk.dangerOnSurface,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

void _showMoreDestinations(
  BuildContext context,
  ValueChanged<PatientDestination> select, {
  VoidCallback? onSessionEnded,
}) {
  showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Perfil clínico'),
              onTap: () {
                Navigator.pop(sheetContext);
                select(PatientDestination.profile);
              },
            ),
            ListTile(
              key: const Key('more_library'),
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('Biblioteca de saúde'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const EducationalLibraryScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.alarm_outlined),
              title: const Text('Lembretes'),
              onTap: () {
                Navigator.pop(sheetContext);
                select(PatientDestination.reminders);
              },
            ),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Meus dados'),
              onTap: () {
                Navigator.pop(sheetContext);
                select(PatientDestination.myData);
              },
            ),
            ListTile(
              key: const Key('more_legal'),
              leading: const Icon(Icons.gavel_outlined),
              title: const Text('Privacidade e termos'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const LegalDocumentsScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune_outlined),
              title: const Text('Preferências'),
              onTap: () {
                Navigator.pop(sheetContext);
                select(PatientDestination.settings);
              },
            ),
            ListTile(
              key: const Key('more_about'),
              leading: const Icon(Icons.info_outline),
              title: const Text('Sobre'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AboutScreen(dataActions: [
                      // C-10 (#131): com sessão do pilar B, "Apagar meus dados"
                      // também encerra a sessão e volta ao login.
                      EraseMyDataSection(
                        localData: RemindersScope.of(context).localData,
                        scheduler: RemindersScope.of(context).scheduler,
                        backend: BackendScope.of(context),
                        onSessionEnded: onSessionEnded,
                      ),
                    ]),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}
