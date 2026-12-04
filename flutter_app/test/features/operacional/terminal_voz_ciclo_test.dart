import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/operacional/data/operacional_api.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/ciclo_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/terminais_admin_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/voz_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/vazio_dialog.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/terminal/presentation/providers/terminal_provider.dart';
import 'package:egranja_flutter/features/terminal/presentation/screens/terminal_registro_screen.dart';
import 'package:egranja_flutter/features/terminal/presentation/widgets/teclado_numerico.dart';
import 'package:egranja_flutter/features/terminal/terminal_routes.dart';

import '../../helpers/offline_test_helpers.dart';

class FakeApi implements OperacionalApi {
  Map<String, dynamic> ciclo0 = {};
  Map<String, dynamic> voz = {};
  Object? vozErro;
  int vozChamadas = 0;
  String? textoEnviado;
  Uint8List? audioEnviado;

  @override
  Future<Map<String, dynamic>> ciclo(String galpaoId) async => ciclo0;

  @override
  Future<Map<String, dynamic>> propostaPorVoz(String loteId,
      {Uint8List? bytes, String contentType = 'audio/mp4', String nome = 'voz.m4a', String? texto}) async {
    vozChamadas++;
    textoEnviado = texto;
    audioEnviado = bytes;
    if (vozErro != null) throw vozErro!;
    return voz;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

class FakeGravador implements GravadorVoz {
  bool gravou = false;

  @override
  Future<bool> temPermissao() async => true;
  @override
  Future<void> iniciar() async => gravou = true;
  @override
  Future<AudioGravado?> parar() async => AudioGravado(bytes: Uint8List.fromList([1, 2, 3]), mime: 'audio/mp4', nome: 'voz.m4a');
  @override
  Future<void> liberar() async {}
}

PrivacidadeStatus _status({required bool consentido}) => PrivacidadeStatus(
      versaoAtual: '1',
      versaoAceita: '1',
      aceiteVigente: true,
      consentimentos: [
        for (final t in kConsentimentosVoz) Consentimento(tipo: t, descricao: '', concedido: consentido),
      ],
    );

void main() {
  late AppDatabase db;
  late LocalStore store;
  late FakeApi api;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    api = FakeApi();
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget tela, {List<Override> extra = const []}) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [...offlineOverrides(store), operacionalApiProvider.overrideWithValue(api), ...extra],
      child: MaterialApp(home: Scaffold(body: tela)),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  Future<List<Map<String, dynamic>>> payloads(WidgetTester tester, String entity) async {
    final ops = await tester.runAsync(() => store.outbox('u1'));
    return ops!.where((o) => o.entity == entity).map((o) => jsonDecode(o.payloadJson!) as Map<String, dynamic>).toList();
  }

  group('redirectTerminal', () {
    AuthState auth(AuthStatus s, {String tipo = 'produtor'}) => AuthState(status: s, user: User(id: 'u1', nome: 'X', tipo: tipo));

    test('sessao de terminal so enxerga /terminal/registro', () {
      final a = auth(AuthStatus.authenticated, tipo: kTipoSessaoTerminal);
      expect(redirectTerminal(auth: a, location: '/', destino: null), '/terminal/registro');
      expect(redirectTerminal(auth: a, location: '/financeiro', destino: null), '/terminal/registro');
      expect(redirectTerminal(auth: a, location: '/terminal', destino: '/'), '/terminal/registro');
      expect(redirectTerminal(auth: a, location: '/terminal/registro', destino: null), isNull);
    });

    test('usuario comum nao entra no registro do terminal', () {
      final a = auth(AuthStatus.authenticated);
      expect(redirectTerminal(auth: a, location: '/terminal/registro', destino: null), '/terminal');
      expect(redirectTerminal(auth: a, location: '/', destino: null), isNull);
    });

    test('sem sessao volta ao PIN e nao ao login; durante o boot segue o splash', () {
      final a = const AuthState(status: AuthStatus.unauthenticated);
      expect(redirectTerminal(auth: a, location: '/terminal/registro', destino: '/login?from=x'), '/terminal');
      expect(redirectTerminal(auth: const AuthState(status: AuthStatus.checking), location: '/terminal/registro', destino: '/splash?from=x'), '/splash?from=x');
      expect(redirectTerminal(auth: a, location: '/', destino: '/login'), '/login');
    });
  });

  group('teclado numerico', () {
    Future<void> montar(WidgetTester tester, ValueNotifier<String> v, {int casas = 0, bool mascarar = false}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: v,
            builder: (_, valor, _) => TecladoNumerico(valor: valor, casasDecimais: casas, mascarar: mascarar, onChanged: (t) => v.value = t),
          ),
        ),
      ));
    }

    testWidgets('digita, apaga e respeita as casas decimais', (tester) async {
      tester.view.physicalSize = const Size(600, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final v = ValueNotifier('');
      await montar(tester, v, casas: 1);
      for (final k in ['tecla_1', 'tecla_2', 'tecla_virgula', 'tecla_5', 'tecla_7']) {
        await tester.tap(find.byKey(Key(k)));
        await tester.pump();
      }
      expect(v.value, '12,5', reason: 'so uma casa decimal');
      expect(valorDoTeclado(v.value), 12.5);
      await tester.tap(find.byKey(const Key('tecla_apagar')));
      await tester.pump();
      expect(v.value, '12,');
      expect(valorDoTeclado(v.value), 12);
    });

    testWidgets('PIN fica mascarado e as teclas tem pelo menos 48 dp', (tester) async {
      tester.view.physicalSize = const Size(600, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final v = ValueNotifier('');
      await montar(tester, v, mascarar: true);
      await tester.tap(find.byKey(const Key('tecla_4')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tecla_2')));
      await tester.pump();
      expect(find.text('••'), findsOneWidget);
      expect(find.text('42'), findsNothing);
      final tamanho = tester.getSize(find.byKey(const Key('tecla_4')));
      expect(tamanho.width, greaterThanOrEqualTo(48));
      expect(tamanho.height, greaterThanOrEqualTo(48));
    });
  });

  group('terminal: registro diario offline', () {
    final contexto = {
      'galpao_id': 'GP1',
      'galpao_nome': 'Galpão 1',
      'granja_id': 'G1',
      'operador': {'id': 'u1', 'nome': 'Maria'},
      'lote_ativo': {'id': 'L1', 'quantidade': 20000, 'idade_dias': 21, 'data_alojamento': '2026-11-13'},
    };

    Future<void> digitar(WidgetTester tester, String teclas) async {
      for (final c in teclas.split('')) {
        await tester.tap(find.byKey(Key(c == ',' ? 'tecla_virgula' : 'tecla_$c')));
        await tester.pump();
      }
      await tester.pump();
    }

    testWidgets('mortalidade: botao grande, teclado, causa e fila do sync', (tester) async {
      await pump(tester, const TerminalRegistroScreen(), extra: [terminalContextoProvider.overrideWith((ref) async => contexto)]);

      expect(find.byKey(const Key('terminal_titulo')), findsOneWidget);
      expect(tester.getSize(find.byKey(const Key('terminal_mortalidade'))).height, greaterThanOrEqualTo(48));
      await tester.tap(find.byKey(const Key('terminal_mortalidade')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('opcao_Esmagamento')));
      await digitar(tester, '12');
      await tester.tap(find.byKey(const Key('entrada_salvar')));
      await settle(tester);

      final sent = await payloads(tester, SyncEntity.mortalidade);
      expect(sent.single['quantidade'], 12);
      expect(sent.single['causa'], 'Esmagamento');
      expect(sent.single['lote_id'], 'L1');
      await finish(tester);
    });

    testWidgets('racao 340,5 kg e agua 1500 litros', (tester) async {
      await pump(tester, const TerminalRegistroScreen(), extra: [terminalContextoProvider.overrideWith((ref) async => contexto)]);

      await tester.tap(find.byKey(const Key('terminal_racao')));
      await tester.pumpAndSettle();
      await digitar(tester, '340,5');
      await tester.tap(find.byKey(const Key('entrada_salvar')));
      await settle(tester);

      await tester.tap(find.byKey(const Key('terminal_agua')));
      await tester.pumpAndSettle();
      await digitar(tester, '1500');
      await tester.tap(find.byKey(const Key('entrada_salvar')));
      await settle(tester);

      expect((await payloads(tester, SyncEntity.consumoRacao)).single['quantidade_kg'], 340.5);
      expect((await payloads(tester, SyncEntity.consumoAgua)).single['quantidade_litros'], 1500);
      await finish(tester);
    });

    testWidgets('cloro mostra o semaforo e grava no galpao', (tester) async {
      await pump(tester, const TerminalRegistroScreen(), extra: [terminalContextoProvider.overrideWith((ref) async => contexto)]);
      await tester.tap(find.byKey(const Key('terminal_cloro')));
      await tester.pumpAndSettle();
      await digitar(tester, '0,2');
      expect(find.text('Fora da faixa'), findsOneWidget);
      await tester.tap(find.byKey(const Key('entrada_salvar')));
      await settle(tester);
      final sent = (await payloads(tester, SyncEntity.medicaoCloro)).single;
      expect(sent['ppm'], 0.2);
      expect(sent['galpao_id'], 'GP1');
      expect(sent['ponto'], 'caixa');
      await finish(tester);
    });

    testWidgets('sem lote ativo so o cloro fica liberado', (tester) async {
      await pump(tester, const TerminalRegistroScreen(), extra: [
        terminalContextoProvider.overrideWith((ref) async => {...contexto, 'lote_ativo': null}),
      ]);
      expect(tester.widget<FilledButton>(find.byKey(const Key('terminal_mortalidade'))).onPressed, isNull);
      expect(tester.widget<FilledButton>(find.byKey(const Key('terminal_cloro'))).onPressed, isNotNull);
      await finish(tester);
    });
  });

  group('ciclo do galpao', () {
    testWidgets('vazio em andamento mostra o estado, o aviso e o botao de etapa', (tester) async {
      api.ciclo0 = {
        'estado': 'vazio',
        'pode_alojar': false,
        'motivo': 'Vazio sanitario em andamento ate 2026-12-10.',
        'vazio_dias_minimos': 14,
        'dias_restantes': 6,
        'vazio_fim_previsto': '2026-12-10',
        'etapas': [
          {'etapa': 'limpeza', 'data': '2026-11-26'},
        ],
      };
      await pump(tester, const CicloConteudo(galpaoId: 'GP1', granjaId: 'G1'));
      expect(find.text('Ainda não pode alojar.'), findsOneWidget);
      expect(find.textContaining('Vazio mínimo configurado: 14 dias'), findsOneWidget);
      expect(find.textContaining('a validar pelo veterinário'), findsWidgets);
      expect(find.byKey(const Key('ciclo_registrar_limpeza')), findsOneWidget);
      expect(posicaoNoCiclo('vazio'), 3);
      await finish(tester);
    });

    testWidgets('pronto: pode alojar e nao pede etapa', (tester) async {
      api.ciclo0 = {'estado': 'pronto', 'pode_alojar': true, 'vazio_dias_minimos': 14};
      await pump(tester, const CicloConteudo(galpaoId: 'GP1', granjaId: 'G1'));
      expect(find.text('Pode alojar um novo lote.'), findsOneWidget);
      expect(find.byKey(const Key('ciclo_registrar_limpeza')), findsNothing);
      await finish(tester);
    });
  });

  group('aviso de vazio ao criar lote', () {
    Future<Object?> chamar(WidgetTester tester) async {
      Object? resultado = 'nao-chamou';
      await tester.pumpWidget(ProviderScope(
        overrides: [operacionalApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                key: const Key('go'),
                onPressed: () async => resultado = await pedirJustificativaDeVazio(context, ref, 'GP1'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
      return resultado;
    }

    testWidgets('pode alojar: segue sem perguntar', (tester) async {
      api.ciclo0 = {'pode_alojar': true};
      expect(await chamar(tester), isNull);
      expect(find.byKey(const Key('vazio_motivo')), findsNothing);
    });

    testWidgets('em vazio: exige justificativa de 10+ caracteres', (tester) async {
      api.ciclo0 = {'pode_alojar': false, 'motivo': 'Vazio em andamento.'};
      Object? res = 'pendente';
      await tester.pumpWidget(ProviderScope(
        overrides: [operacionalApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                key: const Key('go'),
                onPressed: () async => res = await pedirJustificativaDeVazio(context, ref, 'GP1'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vazio_motivo')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('vazio_justificativa')), 'curto');
      await tester.tap(find.byKey(const Key('vazio_alojar_mesmo_assim')));
      await tester.pumpAndSettle();
      expect(find.text('Escreva ao menos 10 caracteres'), findsOneWidget);
      expect(res, 'pendente');

      await tester.enterText(find.byKey(const Key('vazio_justificativa')), 'Galpao limpo e liberado pelo veterinario');
      await tester.tap(find.byKey(const Key('vazio_alojar_mesmo_assim')));
      await tester.pumpAndSettle();
      expect(res, 'Galpao limpo e liberado pelo veterinario');
    });

    testWidgets('desistir devolve false', (tester) async {
      api.ciclo0 = {'pode_alojar': false, 'motivo': 'x'};
      Object? res;
      await tester.pumpWidget(ProviderScope(
        overrides: [operacionalApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                key: const Key('go'),
                onPressed: () async => res = await pedirJustificativaDeVazio(context, ref, 'GP1'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vazio_cancelar')));
      await tester.pumpAndSettle();
      expect(res, false);
    });
  });

  group('registro por voz', () {
    late MockPrivacidadeApi priv;
    late FakeGravador gravador;

    setUp(() {
      priv = MockPrivacidadeApi();
      gravador = FakeGravador();
      api.voz = {
        'origem': 'audio',
        'transcricao': 'hoje morreram doze aves e consumiram trezentos e quarenta quilos de racao',
        'data': '2026-12-04',
        'propostas': [
          {
            'tipo': 'mortalidade',
            'entidade': 'mortalidade',
            'payload': {'data': '2026-12-04', 'quantidade': 12, 'causa': 'Indefinida'},
            'confianca': 'ia',
          },
          {
            'tipo': 'consumo_racao',
            'entidade': 'consumo_racao',
            'payload': {'data': '2026-12-04', 'quantidade_kg': 340},
            'confianca': 'media',
          },
        ],
      };
    });

    List<Override> over() => [
          privacidadeApiProvider.overrideWithValue(priv),
          gravadorVozProvider.overrideWithValue(gravador),
        ];

    testWidgets('com consentimentos: grava, mostra a proposta e NAO salva antes de confirmar', (tester) async {
      when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: true));

      await pump(tester, const VozConteudo(loteId: 'L1'), extra: over());
      await tester.tap(find.byKey(const Key('voz_gravar')));
      await settle(tester);
      expect(gravador.gravou, isTrue);
      expect(find.byKey(const Key('voz_gravando')), findsOneWidget);

      await tester.tap(find.byKey(const Key('voz_gravar')));
      await settle(tester);
      expect(api.vozChamadas, 1);
      expect(api.audioEnviado, isNotNull);
      expect(find.byKey(const Key('voz_transcricao')), findsOneWidget);
      expect(find.text('Nada foi gravado ainda.', findRichText: true), findsNothing);
      expect(find.textContaining('Nada foi gravado ainda'), findsOneWidget);
      // Nada na fila ainda.
      expect(await payloads(tester, SyncEntity.mortalidade), isEmpty);
      expect(await payloads(tester, SyncEntity.consumoRacao), isEmpty);
      await finish(tester);
    });

    testWidgets('o usuario corrige um valor e confirma: so entao vai para a fila', (tester) async {
      when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: true));
      await pump(tester, const VozConteudo(loteId: 'L1'), extra: over());

      await tester.enterText(find.byKey(const Key('voz_texto')).first, 'hoje morreram doze aves');
      await tester.tap(find.byKey(const Key('voz_enviar_texto')));
      await settle(tester);
      expect(api.textoEnviado, 'hoje morreram doze aves');

      // corrige a mortalidade de 12 para 14 e desmarca a racao
      await tester.enterText(find.byKey(const Key('voz_valor_0')).first, '14');
      await tester.tap(find.byKey(const Key('voz_marcar_1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('voz_confirmar')));
      await tester.tap(find.byKey(const Key('voz_confirmar')));
      await settle(tester);

      final mort = await payloads(tester, SyncEntity.mortalidade);
      expect(mort.single['quantidade'], 14);
      expect(mort.single['lote_id'], 'L1');
      expect(mort.single['data'], '2026-12-04');
      expect(mort.single['causa'], 'Indefinida');
      expect(await payloads(tester, SyncEntity.consumoRacao), isEmpty, reason: 'desmarcada');
      await finish(tester);
    });

    testWidgets('sem consentimento e recusado: nada e gravado nem enviado', (tester) async {
      when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: false));
      await pump(tester, const VozConteudo(loteId: 'L1'), extra: over());

      await tester.tap(find.byKey(const Key('voz_gravar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dialog_consentimento_voz')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_voz_recusar')));
      await tester.pumpAndSettle();
      expect(gravador.gravou, isFalse);
      expect(api.vozChamadas, 0);
      await finish(tester);
    });

    testWidgets('aceitar concede os dois consentimentos (audio e IA externa)', (tester) async {
      when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: false));
      when(() => priv.definirConsentimento(any(), any())).thenAnswer((_) async => <Consentimento>[]);
      await pump(tester, const VozConteudo(loteId: 'L1'), extra: over());

      await tester.tap(find.byKey(const Key('voz_gravar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_voz_aceitar')));
      await settle(tester);
      verify(() => priv.definirConsentimento(TipoConsentimento.audioImagem, true)).called(1);
      verify(() => priv.definirConsentimento(TipoConsentimento.iaExterna, true)).called(1);
      expect(gravador.gravou, isTrue);
      await finish(tester);
    });

    testWidgets('IA indisponivel mostra a mensagem do servidor e deixa digitar', (tester) async {
      when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: true));
      api.vozErro = const ServerException(code: 'IA_INDISPONIVEL', message: 'O registro por voz esta indisponivel no momento.');
      await pump(tester, const VozConteudo(loteId: 'L1'), extra: over());
      await tester.enterText(find.byKey(const Key('voz_texto')).first, 'morreram 3');
      await tester.tap(find.byKey(const Key('voz_enviar_texto')));
      await settle(tester);
      expect(find.byKey(const Key('voz_erro')), findsOneWidget);
      expect(find.textContaining('indisponivel'), findsOneWidget);
      await finish(tester);
    });
  });

  test('descreverProposta e pinValido', () {
    expect(descreverProposta({'tipo': 'consumo_agua'}), ('Água consumida', 'quantidade_litros', 'litros'));
    expect(pinValido('1234'), isTrue);
    expect(pinValido('123'), isFalse);
    expect(pinValido('123456789'), isFalse);
    expect(pinValido('12a4'), isFalse);
  });
}
