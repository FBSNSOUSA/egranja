/// Dados e utilitários de teste das telas de conta e cobrança (usados também
/// pelo gerador de screenshots em `test/screenshots/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/conta/data/conta_api.dart';
import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';

class MockContaApi extends Mock implements ContaApi {}

class FakeAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  FakeAuthNotifier(User? user)
      : super(user == null
            ? const AuthState(status: AuthStatus.unauthenticated)
            : AuthState(status: AuthStatus.authenticated, user: user));

  User? entrou;

  @override
  void entrarComoTerminal(User user) {
    entrou = user;
    state = AuthState(status: AuthStatus.authenticated, user: user);
  }

  @override
  Future<void> login(String username, String password) async {}
  @override
  Future<String?> register({
    required String nome,
    required String email,
    required String telefone,
    required String senha,
    required String tipo,
    required String aceitePrivacidadeVersao,
  }) async =>
      null;
  @override
  Future<void> logout() async {}
  @override
  Future<String?> forgotPassword(String email) async => null;
  @override
  Future<void> checkAuth() async {}
  @override
  void forceLogout([String message = '']) {}
  @override
  void clearError() {}
}

const produtorUser = User(id: 'prod-1', login: 'maria@x.com', nome: 'Maria Produtora', tipo: 'produtor');
const tecnicoUser = User(id: 'tec-1', login: 'joao@coop.com', nome: 'João Técnico', tipo: 'tecnico');
const adminUser = User(id: 'adm-1', login: 'admin', nome: 'Admin', tipo: 'admin');

// ── Planos ──────────────────────────────────────────────────────────────

Map<String, dynamic> planoJson(String codigo, String nome, int? max, int preco, {int ordem = 0}) => {
      'id': 'pl-$codigo',
      'codigo': codigo,
      'nome': nome,
      'descricao': switch (codigo) {
        'inicial' => 'Para quem está começando a criação.',
        'familiar' => 'Para a granja familiar com alguns galpões.',
        'profissional' => 'Para produção em escala, com equipe.',
        _ => 'Para granjas grandes, cooperativas e integradoras.',
      },
      'max_galpoes': max,
      'preco_centavos': preco,
      'trial_dias': 30,
      'ativo': true,
      'ordem': ordem,
    };

final planosJson = [
  planoJson('inicial', 'Inicial', 2, 4990, ordem: 1),
  planoJson('familiar', 'Familiar', 5, 9990, ordem: 2),
  planoJson('profissional', 'Profissional', 15, 19990, ordem: 3),
  planoJson('integracao', 'Integração', null, 39990, ordem: 4),
];

List<Plano> get planos => planosJson.map(Plano.fromJson).toList();

// ── Faturas ─────────────────────────────────────────────────────────────

Map<String, dynamic> faturaJson({
  String id = 'fat-1',
  String status = 'pendente',
  bool vencida = false,
  String forma = 'pix',
  int valor = 9990,
  String vencimento = '2026-12-10',
  String competencia = '2026-12-01',
}) =>
    {
      'id': id,
      'competencia': competencia,
      'periodo_inicio': competencia,
      'periodo_fim': '2026-12-31',
      'valor_centavos': valor,
      'vencimento': vencimento,
      'status': status,
      'vencida': vencida,
      'forma_pagamento': forma,
      'descricao': 'Plano Familiar — dezembro/2026',
      'itens': [
        {'descricao': 'Plano Familiar (até 5 galpões)', 'valor_centavos': valor},
      ],
      'link_pagamento': 'https://pagamento.exemplo/fat-1',
      'boleto_url': forma == 'boleto' ? 'https://pagamento.exemplo/boleto.pdf' : null,
      'linha_digitavel': forma == 'boleto' ? '34191.79001 01043.510047 91020.150008 1 99990000009990' : null,
      'pix_copia_cola': forma == 'pix' ? '00020126580014br.gov.bcb.pix0136a1b2c3d4-e5f6-7890-abcd-ef1234567890520400005303986540599.905802BR' : null,
      'paga_em': status == 'paga' ? '${vencimento}T10:00:00' : null,
      'nfse_status': status == 'paga' ? 'emitida' : 'nao_emitida',
      'nfse_url': status == 'paga' ? 'https://nfse.exemplo/123' : null,
      'pagador_nome': 'Maria Produtora',
    };

final faturasJson = [
  faturaJson(),
  faturaJson(id: 'fat-0', status: 'paga', competencia: '2026-11-01', vencimento: '2026-11-10'),
  faturaJson(id: 'fat-00', status: 'paga', competencia: '2026-10-01', vencimento: '2026-10-10', forma: 'boleto'),
];

List<Fatura> get faturas => faturasJson.map(Fatura.fromJson).toList();

/// Fatura de novembro vencida há mais de 7 dias (conta em aviso/carência/bloqueada).
Map<String, dynamic> faturaVencidaJson() =>
    faturaJson(id: 'fat-v', vencida: true, competencia: '2026-11-01', vencimento: '2026-11-20');

/// Faturas coerentes com a situação: com pagamento atrasado, a de
/// novembro aparece vencida no topo.
List<Fatura> faturasPara(String situacao) => const {'aviso_pagamento', 'carencia', 'bloqueada'}.contains(situacao)
    ? [
        faturaVencidaJson(),
        faturaJson(id: 'fat-0', status: 'paga', competencia: '2026-10-01', vencimento: '2026-10-10'),
        faturaJson(id: 'fat-00', status: 'paga', competencia: '2026-09-01', vencimento: '2026-09-10', forma: 'boleto'),
      ].map(Fatura.fromJson).toList()
    : faturas;

// ── Estado da conta ─────────────────────────────────────────────────────

Map<String, dynamic> estadoJson({
  String situacao = 'ativa',
  bool escrita = true,
  int emUso = 3,
  int? limite = 5,
  String? aviso,
  bool comPlano = true,
  bool comFatura = false,
  String trialAte = '2026-12-20',
  Map<String, dynamic>? patrocinio,
}) =>
    {
      'situacao': situacao,
      'escrita_liberada': escrita,
      'aviso': aviso,
      'plano': comPlano ? planosJson[1] : null,
      'limite_galpoes': limite,
      'galpoes_em_uso': emUso,
      'assinatura': {
        'id': 'ass-1',
        'status': situacao == 'trial' ? 'trial' : 'ativa',
        'forma_pagamento': comPlano ? 'pix' : 'indefinida',
        'trial_ate': trialAte,
        'periodo_fim': '2026-12-31',
        'carencia_ate': situacao == 'carencia' ? '2026-12-12' : null,
      },
      'patrocinio': patrocinio,
      'fatura_em_aberto': comFatura ? (situacao == 'ativa' ? faturaJson() : faturaVencidaJson()) : null,
      'planos_disponiveis': planosJson,
    };

EstadoConta estado({
  String situacao = 'ativa',
  bool escrita = true,
  int emUso = 3,
  int? limite = 5,
  String? aviso,
  bool comPlano = true,
  bool comFatura = false,
  String trialAte = '2026-12-20',
  Map<String, dynamic>? patrocinio,
}) =>
    EstadoConta.fromJson(estadoJson(
      situacao: situacao,
      escrita: escrita,
      emUso: emUso,
      limite: limite,
      aviso: aviso,
      comPlano: comPlano,
      comFatura: comFatura,
      trialAte: trialAte,
      patrocinio: patrocinio,
    ));

final tecnicosJson = [
  {
    'tecnico_id': 'tec-1',
    'nome': 'João Técnico',
    'email': 'joao@coop.com',
    'telefone': '(49) 99999-1111',
    'acesso': 'gestao',
    'origem': 'cadastro_tecnico',
    'desde': '2026-10-02',
  },
  {
    'tecnico_id': 'tec-2',
    'nome': 'Ana Veterinária',
    'email': 'ana@vet.com',
    'telefone': '',
    'acesso': 'leitura',
    'origem': 'convite_produtor',
    'desde': '2026-11-15',
  },
];

List<TecnicoAcesso> get tecnicos => tecnicosJson.map(TecnicoAcesso.fromJson).toList();

// ── Cooperados ──────────────────────────────────────────────────────────

final cooperadosJson = [
  {
    'produtor_id': 'c1',
    'nome': 'Antônio Ferreira',
    'email': 'antonio@x.com',
    'telefone': '(49) 99888-0001',
    'situacao': 'ativo',
    'acesso': 'gestao',
    'origem': 'cadastro_tecnico',
    'granjas': [
      {'id': 'g1', 'nome': 'Sítio Boa Vista', 'cidade': 'Concórdia', 'estado': 'SC', 'galpoes': 3},
    ],
    'galpoes_total': 3,
    'patrocinio': {'patrocinador_tipo': 'tecnico', 'patrocinador_nome': 'João Técnico', 'desde': '2026-11-01', 'meu': true},
  },
  {
    'produtor_id': 'c2',
    'nome': 'Rosa Lima',
    'email': 'rosa@x.com',
    'telefone': '(49) 99888-0002',
    'situacao': 'convidado',
    'acesso': 'gestao',
    'origem': 'cadastro_tecnico',
    'granjas': [
      {'id': 'g2', 'nome': 'Granja Lima', 'cidade': 'Seara', 'estado': 'SC', 'galpoes': 2},
    ],
    'galpoes_total': 2,
    'convite': {'expira_em': '2026-12-13', 'enviado_em': '2026-12-06', 'expirado': false},
  },
  {
    'produtor_id': 'c3',
    'nome': 'Pedro Souza',
    'email': '',
    'telefone': '(49) 99888-0003',
    'situacao': 'convidado',
    'acesso': 'gestao',
    'origem': 'cadastro_tecnico',
    'granjas': [
      {'id': 'g3', 'nome': 'Recanto Souza', 'cidade': 'Xavantina', 'estado': 'SC', 'galpoes': 1},
    ],
    'galpoes_total': 1,
    'convite': {'expira_em': '2026-11-30', 'enviado_em': '2026-11-23', 'expirado': true},
  },
];

List<Cooperado> get cooperados => cooperadosJson.map(Cooperado.fromJson).toList();

final conviteLinkJson = {
  'link': 'https://app.granjex.com.br/convite/abc123',
  'whatsapp_url': 'https://wa.me/5549998880002?text=Convite',
  'mensagem': 'Olá Rosa! Cadastrei sua granja no Granjex.',
  'expira_em': '2026-12-13',
  'email_enviado': true,
};

// ── Patrocínios ─────────────────────────────────────────────────────────

Map<String, dynamic> resumoPatrocinioJson({bool vazio = false}) => {
      'assinatura': vazio ? null : {'id': 'ass-t', 'status': 'ativa', 'forma_pagamento': 'boleto'},
      'plano': vazio ? null : planosJson[1],
      'galpoes_patrocinados': vazio ? 0 : 3,
      'valor_mensal_centavos': vazio ? 0 : 9990,
      'patrocinados': vazio
          ? []
          : [
              {'produtor_id': 'c1', 'nome': 'Antônio Ferreira', 'galpoes': 3, 'desde': '2026-11-01'},
            ],
      'elegiveis': [
        {'produtor_id': 'c2', 'nome': 'Rosa Lima', 'galpoes': 2, 'patrocinado_por_outro': false},
        {'produtor_id': 'c4', 'nome': 'Carlos Dias', 'galpoes': 4, 'patrocinado_por_outro': true},
      ],
      'fatura_em_aberto': null,
    };

// ── Organização ─────────────────────────────────────────────────────────

final organizacaoJson = {
  'id': 'org-1',
  'nome': 'Cooperativa Vale Verde',
  'tipo': 'cooperativa',
  'cpf_cnpj': '12.345.678/0001-95',
  'email_cobranca': 'financeiro@valeverde.coop',
  'ativo': true,
  'papel': 'gestor',
  'membros_total': 4,
};

final membrosJson = [
  {'usuario_id': 'u1', 'nome': 'Clara Gestora', 'email': 'clara@valeverde.coop', 'tipo': 'produtor', 'papel': 'gestor', 'desde': '2026-09-01'},
  {'usuario_id': 'tec-1', 'nome': 'João Técnico', 'email': 'joao@coop.com', 'tipo': 'tecnico', 'papel': 'tecnico', 'desde': '2026-09-02'},
  {'usuario_id': 'c1', 'nome': 'Antônio Ferreira', 'email': 'antonio@x.com', 'tipo': 'produtor', 'papel': 'produtor', 'desde': '2026-10-10', 'galpoes': 3},
  {'usuario_id': 'c2', 'nome': 'Rosa Lima', 'email': 'rosa@x.com', 'tipo': 'produtor', 'papel': 'produtor', 'desde': '2026-11-20', 'galpoes': 2},
];

// ── Admin ───────────────────────────────────────────────────────────────

final assinaturasAdminJson = [
  {
    'id': 'a1',
    'pagador_tipo': 'produtor',
    'pagador_nome': 'Maria Produtora',
    'pagador_email': 'maria@x.com',
    'plano_nome': 'Familiar',
    'status': 'ativa',
    'situacao': 'ativa',
    'galpoes': 3,
    'valor_mensal_centavos': 9990,
    'periodo_fim': '2026-12-31',
  },
  {
    'id': 'a2',
    'pagador_tipo': 'tecnico',
    'pagador_nome': 'João Técnico',
    'pagador_email': 'joao@coop.com',
    'plano_nome': 'Familiar',
    'status': 'ativa',
    'situacao': 'aviso_pagamento',
    'galpoes': 3,
    'valor_mensal_centavos': 9990,
    'fatura_vencida_desde': '2026-12-01',
    'patrocinados': 1,
  },
  {
    'id': 'a3',
    'pagador_tipo': 'produtor',
    'pagador_nome': 'Sítio Novo',
    'pagador_email': 'novo@x.com',
    'plano_nome': 'Inicial',
    'status': 'trial',
    'situacao': 'trial',
    'galpoes': 1,
    'valor_mensal_centavos': 4990,
    'trial_ate': '2026-12-28',
  },
];

final organizacoesAdminJson = [
  {
    'id': 'org-1',
    'nome': 'Cooperativa Vale Verde',
    'tipo': 'cooperativa',
    'cpf_cnpj': '12.345.678/0001-95',
    'email_cobranca': 'financeiro@valeverde.coop',
    'ativo': true,
    'membros': 4,
    'gestores': ['Clara Gestora'],
  },
  {
    'id': 'org-2',
    'nome': 'Integradora Sul',
    'tipo': 'integradora',
    'cpf_cnpj': '',
    'email_cobranca': '',
    'ativo': false,
    'membros': 0,
    'gestores': [],
  },
];

final parametrosJson = {
  'carencia_inadimplencia_dias': 10,
  'carencia_patrocinio_dias': 15,
  'dias_vencimento': 5,
  'trial_plano_id': 'pl-familiar',
  'gateway': 'fake',
};

// ── Montagem ────────────────────────────────────────────────────────────

/// Configura o mock com respostas padrão para todas as leituras.
void stubLeituras(MockContaApi api, {EstadoConta? estadoConta}) {
  when(() => api.planosPublicos()).thenAnswer((_) async => planos);
  when(() => api.estadoConta()).thenAnswer((_) async => estadoConta ?? estado());
  when(() => api.perfil()).thenAnswer((_) async => const PerfilConta());
  final minhas = faturasPara(estadoConta?.situacao ?? 'ativa');
  when(() => api.minhasFaturas()).thenAnswer((_) async => minhas);
  when(() => api.fatura(any())).thenAnswer((i) async =>
      minhas.firstWhere((f) => f.id == i.positionalArguments.first, orElse: () => minhas.first));
  when(() => api.tecnicosComAcesso()).thenAnswer((_) async => tecnicos);
  when(() => api.cooperados()).thenAnswer((_) async => cooperados);
  when(() => api.patrocinios(any())).thenAnswer((_) async => ResumoPatrocinio.fromJson(resumoPatrocinioJson()));
  when(() => api.organizacao(any())).thenAnswer((_) async => OrganizacaoDetalhe.fromJson(organizacaoJson));
  when(() => api.membros(any())).thenAnswer((_) async => membrosJson.map(MembroOrganizacao.fromJson).toList());
  when(() => api.faturasOrganizacao(any())).thenAnswer((_) async => faturas);
  when(() => api.adminPlanos()).thenAnswer((_) async => planos);
  when(() => api.adminAssinaturas(q: any(named: 'q')))
      .thenAnswer((_) async => assinaturasAdminJson.map(AssinaturaAdmin.fromJson).toList());
  when(() => api.adminOrganizacoes())
      .thenAnswer((_) async => organizacoesAdminJson.map(OrganizacaoAdmin.fromJson).toList());
  when(() => api.adminParametros()).thenAnswer((_) async => ParametrosCobranca.fromJson(parametrosJson));
}

/// Monta [tela] num MaterialApp.router com o tema do app. Outras rotas
/// abrem uma tela "ROTA caminho" (para conferir navegação).
Widget appDeTeste({
  required Widget tela,
  required MockContaApi api,
  User? user = produtorUser,
  List<Override> overrides = const [],
  bool comScaffold = true,
  Widget Function(Widget tela)? moldura,
  ThemeData? tema,
}) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        // TemaCompacto: as rotas de conta (conta_routes.dart) envolvem a tela nele.
        builder: (_, _) => TemaCompacto(child: moldura != null ? moldura(tela) : (comScaffold ? Scaffold(body: tela) : tela)),
      ),
      GoRoute(
        path: '/:a',
        builder: (_, s) => Scaffold(body: Text('ROTA ${s.uri.path}')),
        routes: [
          GoRoute(
            path: ':b',
            builder: (_, s) => Scaffold(body: Text('ROTA ${s.uri.path}')),
            routes: [GoRoute(path: ':c', builder: (_, s) => Scaffold(body: Text('ROTA ${s.uri.path}')))],
          ),
        ],
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      contaApiProvider.overrideWithValue(api),
      authNotifierProvider.overrideWith((ref) => FakeAuthNotifier(user)),
      abrirLinkProvider.overrideWithValue((_) async => true),
      syncProvider.overrideWith((_) => SyncNotifier(null)),
      ...overrides,
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: tema ?? AppTheme.lightTheme,
      routerConfig: router,
    ),
  );
}

Future<void> tamanhoTela(WidgetTester tester, double largura, {double altura = 2000}) async {
  tester.view.physicalSize = Size(largura, altura);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
