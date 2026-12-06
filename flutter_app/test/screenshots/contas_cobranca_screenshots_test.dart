/// Gera os screenshots das telas de conta e cobrança (390 px e 1280 px).
///
/// Não roda na suíte normal. Para gerar/atualizar os PNGs em
/// `docs/refatoracao/screenshots/contas-cobranca/`:
///
/// ```
/// cd flutter_app
/// flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/contas_cobranca_screenshots_test.dart
/// ```
///
/// Usa a fonte Roboto e os ícones Material que vêm com o SDK do Flutter
/// (`bin/cache/artifacts/material_fonts`), em vez da fonte de teste (Ahem),
/// para o texto aparecer de verdade. Dados fictícios de
/// `test/features/conta/conta_fixtures.dart`.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_assinaturas_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_organizacoes_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_parametros_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_planos_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/screens/aceitar_convite_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/screens/register_screen.dart';
import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/screens/fatura_detalhe_screen.dart';
import 'package:egranja_flutter/features/conta/presentation/screens/meu_plano_screen.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_shell.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/patrocinios_view.dart';
import 'package:egranja_flutter/features/cooperados/presentation/screens/cooperados_screen.dart';
import 'package:egranja_flutter/features/cooperados/presentation/screens/novo_cooperado_screen.dart';
import 'package:egranja_flutter/features/organizacao/presentation/screens/organizacao_screen.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';

import '../features/conta/conta_fixtures.dart';

const _gerar = bool.fromEnvironment('SCREENSHOTS');
const _destino = '../../../docs/refatoracao/screenshots/contas-cobranca';

class _MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

Future<void> _carregarFontes() async {
  // flutter_tester fica em <sdk>/bin/cache/artifacts/engine/<plataforma>/.
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final dir = '${artifacts.path}/material_fonts';
  Future<ByteData> ler(String f) async => ByteData.sublistView(Uint8List.fromList(File('$dir/$f').readAsBytesSync()));
  final roboto = FontLoader('Roboto');
  for (final f in ['roboto-light.ttf', 'roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']) {
    roboto.addFont(ler(f));
  }
  await roboto.load();
  // O SDK não traz fonte monoespaçada; o código PIX usa 'monospace'
  // (fonte do sistema no aparelho). Aqui ela vira Roboto Condensed.
  await (FontLoader('monospace')..addFont(ler('robotocondensed-regular.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(ler('materialicons-regular.otf'))).load();
}

/// No `flutter test` um TextStyle sem `fontFamily` cai na fonte de teste
/// (blocos); no aparelho cai na fonte do sistema (Roboto no Android). Os
/// estilos de componente do tema do app não definem família, então aqui
/// eles recebem 'Roboto' explicitamente — só para o screenshot.
ThemeData _temaComRoboto(ThemeData t) {
  TextStyle? r(TextStyle? s) => s?.copyWith(fontFamily: 'Roboto');
  WidgetStateProperty<TextStyle?>? rp(WidgetStateProperty<TextStyle?>? p) =>
      p == null ? null : WidgetStateProperty.resolveWith((s) => r(p.resolve(s)));
  ButtonStyle? b(ButtonStyle? s) => s?.copyWith(textStyle: rp(s.textStyle));
  final i = t.inputDecorationTheme;
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: 'Roboto'),
    appBarTheme: t.appBarTheme.copyWith(titleTextStyle: r(t.appBarTheme.titleTextStyle)),
    filledButtonTheme: FilledButtonThemeData(style: b(t.filledButtonTheme.style)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: b(t.elevatedButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: b(t.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: b(t.textButtonTheme.style)),
    inputDecorationTheme: i.copyWith(
      labelStyle: r(i.labelStyle ?? const TextStyle()),
      hintStyle: r(i.hintStyle ?? const TextStyle()),
      errorStyle: r(i.errorStyle ?? const TextStyle()),
      floatingLabelStyle: r(i.floatingLabelStyle ?? const TextStyle()),
      helperStyle: r(i.helperStyle ?? const TextStyle()),
    ),
    snackBarTheme: t.snackBarTheme.copyWith(contentTextStyle: r(t.snackBarTheme.contentTextStyle)),
    chipTheme: t.chipTheme.copyWith(labelStyle: r(t.chipTheme.labelStyle)),
    dialogTheme: t.dialogTheme.copyWith(
      titleTextStyle: r(t.dialogTheme.titleTextStyle),
      contentTextStyle: r(t.dialogTheme.contentTextStyle),
    ),
    listTileTheme: t.listTileTheme.copyWith(
      titleTextStyle: r(t.listTileTheme.titleTextStyle),
      subtitleTextStyle: r(t.listTileTheme.subtitleTextStyle),
    ),
    tabBarTheme: t.tabBarTheme.copyWith(
      labelStyle: r(t.tabBarTheme.labelStyle),
      unselectedLabelStyle: r(t.tabBarTheme.unselectedLabelStyle),
    ),
  );
}

/// Moldura parecida com o AppShell (AppBar + banner do plano).
Widget Function(Widget) _shell(String titulo, {bool banner = true}) => (tela) => Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        leading: const Icon(Icons.menu),
        actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.notifications_outlined))],
      ),
      body: Column(children: [PlanoBanner(esconder: !banner), Expanded(child: tela)]),
    );

void main() {
  late MockContaApi api;
  late _MockPrivacidadeApi priv;
  const chave = Key('screenshot_root');

  setUpAll(() async {
    if (_gerar) await _carregarFontes();
    registerFallbackValue(planos.first);
  });

  setUp(() {
    api = MockContaApi();
    priv = _MockPrivacidadeApi();
    stubLeituras(api);
    when(() => api.termoUso()).thenAnswer((_) async => const TermoUso(versao: '2026-12-05', titulo: 'Termo de Uso'));
    when(() => api.convite(any())).thenAnswer((_) async => ConviteInfo.fromJson({
          'produtor_nome': 'Rosa Lima',
          'email': 'rosa@x.com',
          'tecnico_nome': 'João Técnico',
          'expira_em': '2026-12-13',
          'granjas': [
            {'id': 'g2', 'nome': 'Granja Lima', 'cidade': 'Seara', 'estado': 'SC', 'galpoes': 2},
          ],
        }));
    when(() => priv.fetchAviso()).thenAnswer((_) async => const AvisoPrivacidade(
          versao: '2026-12-03',
          titulo: 'Aviso de Privacidade',
          secoes: [SecaoAviso(titulo: 'Quem somos', texto: 'Texto.')],
          encarregadoEmail: 'dpo@granjex.com.br',
        ));
  });

  Future<void> foto(
    WidgetTester tester,
    String nome, {
    required Widget tela,
    User? user = produtorUser,
    Widget Function(Widget)? moldura,
    Map<int, double> alturas = const {390: 1500, 1280: 1000},
    Future<void> Function(WidgetTester t)? acao,
    bool comScaffold = true,
  }) async {
    for (final largura in [390, 1280]) {
      final dpr = largura == 390 ? 2.0 : 1.0;
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(largura * dpr, alturas[largura]! * dpr);
      await tester.pumpWidget(RepaintBoundary(
        key: chave,
        child: appDeTeste(
          tela: tela,
          api: api,
          user: user,
          moldura: moldura,
          comScaffold: comScaffold,
          tema: _temaComRoboto(AppTheme.lightTheme),
          overrides: [privacidadeApiProvider.overrideWithValue(priv)],
        ),
      ));
      await tester.pumpAndSettle();
      if (acao != null) {
        await acao(tester);
        await tester.pumpAndSettle();
      }
      await expectLater(find.byKey(chave), matchesGoldenFile('$_destino/$nome-$largura.png'));
      // Desmonta entre larguras (estado limpo).
      await tester.pumpWidget(const SizedBox());
    }
    tester.view.reset();
  }

  group('screenshots contas e cobrança', skip: !_gerar, () {
    testWidgets('cadastro', (t) async {
      await foto(t, 'cadastro', tela: const RegisterScreen(), user: null, comScaffold: false,
          alturas: const {390: 1450, 1280: 1120});
    });

    testWidgets('convite', (t) async {
      await foto(t, 'convite', tela: const AceitarConviteScreen(token: 'abc123'), user: null, comScaffold: false,
          alturas: const {390: 1250, 1280: 1000});
    });

    testWidgets('meu plano (ativo)', (t) async {
      await foto(t, 'meu-plano', tela: const MeuPlanoScreen(), moldura: _shell('Meu plano e faturas', banner: false),
          alturas: const {390: 2150, 1280: 1360});
    });

    testWidgets('meu plano (trial acabando, banner)', (t) async {
      stubLeituras(api, estadoConta: estado(situacao: 'trial', comPlano: false, trialAte: _diasAFrente(2)));
      await foto(t, 'meu-plano-trial', tela: const CooperadosScreenStub(), moldura: _shell('Início'),
          alturas: const {390: 700, 1280: 500});
    });

    testWidgets('bloqueio de escrita (banner vermelho + situação)', (t) async {
      stubLeituras(api,
          estadoConta: estado(situacao: 'bloqueada', escrita: false, comFatura: true));
      await foto(t, 'meu-plano-bloqueado', tela: const MeuPlanoScreen(), moldura: _shell('Meu plano e faturas', banner: false),
          alturas: const {390: 1400, 1280: 1000});
    });

    testWidgets('banner de bloqueio em outra tela', (t) async {
      stubLeituras(api, estadoConta: estado(situacao: 'bloqueada', escrita: false, comFatura: true));
      await foto(t, 'banner-bloqueio', tela: const CooperadosScreenStub(), moldura: _shell('Início'),
          alturas: const {390: 700, 1280: 500});
    });

    testWidgets('assinar (diálogo)', (t) async {
      stubLeituras(api, estadoConta: estado(situacao: 'trial', comPlano: false));
      await foto(
        t,
        'assinar',
        tela: const MeuPlanoScreen(),
        moldura: _shell('Meu plano e faturas', banner: false),
        alturas: const {390: 900, 1280: 900},
        acao: (t) async {
          final botao = find.descendant(of: find.byKey(const Key('plano_familiar')), matching: find.text('Assinar'));
          await t.ensureVisible(botao);
          await t.pumpAndSettle();
          await t.tap(botao);
          await t.pumpAndSettle();
          await t.enterText(find.byKey(const Key('assinar_documento')), '52998224725');
        },
      );
    });

    testWidgets('limite de galpões (diálogo)', (t) async {
      await foto(
        t,
        'limite-galpoes',
        tela: const _LimiteStub(),
        moldura: _shell('Novo galpão', banner: false),
        alturas: const {390: 800, 1280: 700},
        acao: (t) async {
          await t.tap(find.text('abrir'));
        },
      );
    });

    testWidgets('fatura PIX', (t) async {
      await foto(t, 'fatura', tela: const FaturaDetalheScreen(faturaId: 'fat-1'), moldura: _shell('Fatura', banner: false),
          alturas: const {390: 1200, 1280: 1000});
    });

    testWidgets('fatura boleto', (t) async {
      when(() => api.fatura(any())).thenAnswer((_) async => Fatura.fromJson(faturaJson(forma: 'boleto', vencida: true)));
      await foto(t, 'fatura-boleto', tela: const FaturaDetalheScreen(faturaId: 'fat-2'),
          moldura: _shell('Fatura', banner: false), alturas: const {390: 1200, 1280: 1000});
    });

    testWidgets('técnico: faturas', (t) async {
      await foto(t, 'faturas-tecnico', tela: const MeuPlanoScreen(), user: tecnicoUser, moldura: _shell('Faturas'),
          alturas: const {390: 1100, 1280: 800});
    });

    testWidgets('cooperados', (t) async {
      await foto(t, 'cooperados', tela: const CooperadosScreen(), user: tecnicoUser, moldura: _shell('Cooperados'),
          alturas: const {390: 1700, 1280: 1100});
    });

    testWidgets('novo cooperado', (t) async {
      await foto(t, 'novo-cooperado', tela: const NovoCooperadoScreen(), user: tecnicoUser,
          moldura: _shell('Novo cooperado'), alturas: const {390: 1850, 1280: 1250});
    });

    testWidgets('convite enviado (diálogo)', (t) async {
      when(() => api.reenviarConvite(any())).thenAnswer((_) async => ConviteLink.fromJson(conviteLinkJson));
      await foto(
        t,
        'convite-dialogo',
        tela: const CooperadosScreen(),
        user: tecnicoUser,
        moldura: _shell('Cooperados'),
        alturas: const {390: 1000, 1280: 900},
        acao: (t) async {
          await t.tap(find.byKey(const Key('cooperado_reenviar_c2')));
        },
      );
    });

    testWidgets('patrocínios', (t) async {
      await foto(
        t,
        'patrocinios',
        tela: const ColoredBox(color: GxCores.papel, child: PatrociniosView(base: '/tecnico/patrocinios')),
        user: tecnicoUser,
        moldura: _shell('Patrocínios'),
        alturas: const {390: 1600, 1280: 1100},
      );
    });

    testWidgets('organização', (t) async {
      await foto(t, 'organizacao', tela: const OrganizacaoScreen(organizacaoId: 'org-1'), moldura: _shell('Organização'),
          alturas: const {390: 1050, 1280: 900});
    });

    testWidgets('admin planos', (t) async {
      await foto(t, 'admin-planos', tela: const AdminPlanosScreen(), user: adminUser, moldura: _shell('Planos'),
          alturas: const {390: 1050, 1280: 700});
    });

    testWidgets('admin assinaturas', (t) async {
      await foto(t, 'admin-assinaturas', tela: const AdminAssinaturasScreen(), user: adminUser,
          moldura: _shell('Assinaturas'), alturas: const {390: 1400, 1280: 900});
    });

    testWidgets('admin organizações', (t) async {
      await foto(t, 'admin-organizacoes', tela: const AdminOrganizacoesScreen(), user: adminUser,
          moldura: _shell('Organizações'), alturas: const {390: 1100, 1280: 800});
    });

    testWidgets('admin parâmetros', (t) async {
      await foto(t, 'admin-parametros', tela: const AdminParametrosScreen(), user: adminUser,
          moldura: _shell('Parâmetros de cobrança'), alturas: const {390: 1050, 1280: 800});
    });
  });
}

String _diasAFrente(int d) {
  final x = DateTime.now().add(Duration(days: d));
  return '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
}

/// Conteúdo neutro de uma tela qualquer, para mostrar o banner global.
class CooperadosScreenStub extends StatelessWidget {
  const CooperadosScreenStub({super.key});

  @override
  Widget build(BuildContext context) => const GxPagina(children: [
        GxCabecalho(titulo: 'Bom dia, Maria', descricao: 'Resumo da granja hoje.'),
        GxVazio(icone: Icons.home_work_outlined, titulo: 'Conteúdo da tela', texto: 'O banner fica no topo de todas as telas.'),
      ]);
}

class _LimiteStub extends StatelessWidget {
  const _LimiteStub();

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => mostrarLimiteGalpoes(
            context,
            ServerException(
              code: 'LIMITE_GALPOES',
              message: 'Limite de galpões do plano atingido.',
              statusCode: 402,
              details: {'limite': 2, 'em_uso': 2, 'plano_atual': 'Inicial', 'plano_sugerido': planosJson[1]},
            ),
          ),
          child: const Text('abrir'),
        ),
      );
}
