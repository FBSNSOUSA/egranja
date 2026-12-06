import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_assinaturas_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_planos_screen.dart';
import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/screens/fatura_detalhe_screen.dart';
import 'package:egranja_flutter/features/conta/presentation/screens/meu_plano_screen.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/patrocinios_view.dart';
import 'package:egranja_flutter/features/cooperados/presentation/screens/cooperados_screen.dart';
import 'package:egranja_flutter/features/cooperados/presentation/screens/novo_cooperado_screen.dart';
import 'package:egranja_flutter/features/organizacao/presentation/screens/organizacao_screen.dart';

import 'conta_fixtures.dart';

void main() {
  late MockContaApi api;

  setUpAll(() {
    registerFallbackValue(planos.first);
    registerFallbackValue(const NovoCooperado(
      nome: '',
      email: '',
      telefone: '',
      granjaNome: '',
      cidade: '',
      estado: '',
      galpoes: [],
    ));
  });

  setUp(() {
    api = MockContaApi();
    stubLeituras(api);
  });

  group('Meu plano (produtor)', () {
    testWidgets('mostra situação, uso de galpões, planos, faturas e técnicos', (tester) async {
      await tamanhoTela(tester, 1280, altura: 3000);
      await tester.pumpWidget(appDeTeste(tela: const MeuPlanoScreen(), api: api));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('situacao_card')), findsOneWidget);
      expect(find.byKey(const Key('uso_galpoes')), findsOneWidget);
      expect(find.byKey(const Key('plano_inicial')), findsOneWidget);
      expect(find.byKey(const Key('plano_integracao')), findsOneWidget);
      expect(find.byKey(const Key('fatura_fat-1')), findsOneWidget);
      expect(find.byKey(const Key('tecnico_tec-1')), findsOneWidget);
      expect(find.byKey(const Key('plano_cancelar')), findsOneWidget);
    });

    testWidgets('trial: assinar abre o diálogo e envia forma e documento', (tester) async {
      stubLeituras(api, estadoConta: estado(situacao: 'trial', comPlano: false));
      when(() => api.assinar(
            planoId: any(named: 'planoId'),
            formaPagamento: any(named: 'formaPagamento'),
            cpfCnpj: any(named: 'cpfCnpj'),
          )).thenAnswer((_) async => estado());
      await tamanhoTela(tester, 1280, altura: 3000);
      await tester.pumpWidget(appDeTeste(tela: const MeuPlanoScreen(), api: api));
      await tester.pumpAndSettle();

      await tester.tap(find.descendant(of: find.byKey(const Key('plano_familiar')), matching: find.text('Assinar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Boleto'));
      await tester.enterText(find.byKey(const Key('assinar_documento')), '52998224725');
      await tester.tap(find.byKey(const Key('assinar_confirmar')));
      await tester.pumpAndSettle();

      verify(() => api.assinar(planoId: 'pl-familiar', formaPagamento: 'boleto', cpfCnpj: '52998224725')).called(1);
    });

    testWidgets('documento inválido não fecha o diálogo', (tester) async {
      stubLeituras(api, estadoConta: estado(situacao: 'trial', comPlano: false));
      await tamanhoTela(tester, 1280, altura: 3000);
      await tester.pumpWidget(appDeTeste(tela: const MeuPlanoScreen(), api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const Key('plano_familiar')), matching: find.text('Assinar')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('assinar_documento')), '11111111111');
      await tester.tap(find.byKey(const Key('assinar_confirmar')));
      await tester.pumpAndSettle();
      expect(find.text('CPF ou CNPJ inválido'), findsOneWidget);
    });

    testWidgets('troca recusada pelo servidor (PLANO_INSUFICIENTE) mostra mensagem amigável', (tester) async {
      // A tela já desabilita planos menores que o uso; o servidor confere de novo.
      stubLeituras(api, estadoConta: estado(emUso: 2));
      when(() => api.trocarPlano(any())).thenThrow(const ServerException(
        code: 'PLANO_INSUFICIENTE',
        message: 'x',
        statusCode: 422,
        details: {'galpoes_em_uso': 3, 'max_galpoes': 2},
      ));
      await tamanhoTela(tester, 1280, altura: 3000);
      await tester.pumpWidget(appDeTeste(tela: const MeuPlanoScreen(), api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const Key('plano_inicial')), matching: find.text('Trocar para este')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trocar plano'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Você tem 3 galpões'), findsOneWidget);
    });

    testWidgets('técnico vê as próprias faturas e o atalho de patrocínios', (tester) async {
      await tamanhoTela(tester, 390, altura: 2000);
      await tester.pumpWidget(appDeTeste(tela: const MeuPlanoScreen(), api: api, user: tecnicoUser));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fatura_fat-1')), findsOneWidget);
      expect(find.byKey(const Key('situacao_card')), findsNothing);
      expect(find.textContaining('atrocín'), findsWidgets);
    });
  });

  group('Fatura', () {
    testWidgets('PIX: copia o código e mostra o valor em reais', (tester) async {
      await tamanhoTela(tester, 390, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const FaturaDetalheScreen(faturaId: 'fat-1'), api: api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fatura_valor')), findsOneWidget);
      expect(find.textContaining('99,90'), findsWidgets);
      final copiado = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copiado.add(call.arguments);
        return null;
      });
      await tester.ensureVisible(find.byKey(const Key('fatura_copiar_pix')));
      await tester.tap(find.byKey(const Key('fatura_copiar_pix')));
      await tester.pumpAndSettle();
      expect(find.textContaining('copiado'), findsOneWidget);
      expect(copiado.single.toString(), contains('br.gov.bcb.pix'));
    });

    testWidgets('segunda via chama a API', (tester) async {
      when(() => api.segundaVia(any())).thenAnswer((_) async => faturas.first);
      await tamanhoTela(tester, 1280, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const FaturaDetalheScreen(faturaId: 'fat-1'), api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fatura_segunda_via')));
      await tester.pumpAndSettle();
      verify(() => api.segundaVia('fat-1')).called(1);
    });

    testWidgets('simular pagamento só aparece quando o servidor marca a fatura como simulável', (tester) async {
      await tamanhoTela(tester, 390, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const FaturaDetalheScreen(faturaId: 'fat-1'), api: api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fatura_simular_pagamento')), findsNothing);

      final simulavel = Fatura.fromJson({...faturaJson(), 'simulavel': true});
      when(() => api.fatura(any())).thenAnswer((_) async => simulavel);
      when(() => api.devPagarFatura(any())).thenAnswer((_) async {});
      await tester.pumpWidget(appDeTeste(tela: const FaturaDetalheScreen(faturaId: 'fat-2'), api: api));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('fatura_simular_pagamento')));
      await tester.tap(find.byKey(const Key('fatura_simular_pagamento')));
      await tester.pumpAndSettle();
      verify(() => api.devPagarFatura('fat-1')).called(1);
      expect(find.textContaining('Pagamento simulado'), findsOneWidget);
    });
  });

  group('Cooperados (técnico)', () {
    testWidgets('lista com status do convite e ações', (tester) async {
      await tamanhoTela(tester, 1280, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const CooperadosScreen(), api: api, user: tecnicoUser));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cooperado_c1')), findsOneWidget);
      expect(find.text('Convite pendente'), findsOneWidget);
      expect(find.text('Convite expirado'), findsOneWidget);
      expect(find.byKey(const Key('cooperado_reenviar_c2')), findsOneWidget);
      expect(find.byKey(const Key('cooperado_reenviar_c1')), findsNothing);
    });

    testWidgets('reenviar convite mostra o link para copiar e o WhatsApp', (tester) async {
      when(() => api.reenviarConvite(any())).thenAnswer((_) async => ConviteLink.fromJson(conviteLinkJson));
      await tamanhoTela(tester, 1280, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const CooperadosScreen(), api: api, user: tecnicoUser));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cooperado_reenviar_c3')));
      await tester.pumpAndSettle();
      verify(() => api.reenviarConvite('c3')).called(1);
      expect(find.byKey(const Key('convite_link')), findsOneWidget);
      expect(find.byKey(const Key('convite_whatsapp')), findsOneWidget);
    });

    testWidgets('novo cooperado exige a declaração de autorização', (tester) async {
      await tamanhoTela(tester, 1280, altura: 3000);
      await tester.pumpWidget(appDeTeste(tela: const NovoCooperadoScreen(), api: api, user: tecnicoUser));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('coop_nome')), 'Rosa Lima');
      await tester.enterText(find.byKey(const Key('coop_email')), 'rosa@x.com');
      await tester.enterText(find.byKey(const Key('coop_telefone')), '49998880002');
      await tester.enterText(find.byKey(const Key('coop_granja')), 'Granja Lima');
      await tester.enterText(find.byKey(const Key('coop_cidade')), 'Seara');
      await tester.tap(find.byKey(const Key('coop_uf')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SC').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('coop_salvar')));
      await tester.tap(find.byKey(const Key('coop_salvar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coop_erro_declaracao')), findsOneWidget);
      verifyNever(() => api.criarCooperado(any()));

      when(() => api.criarCooperado(any())).thenAnswer((_) async => (
            cooperado: Cooperado.fromJson(cooperadosJson[1]),
            convite: ConviteLink.fromJson(conviteLinkJson),
          ));
      await tester.ensureVisible(find.byKey(const Key('coop_declaracao')));
      await tester.tap(find.byKey(const Key('coop_declaracao')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('coop_salvar')));
      await tester.tap(find.byKey(const Key('coop_salvar')));
      await tester.pumpAndSettle();
      final novo = verify(() => api.criarCooperado(captureAny())).captured.single as NovoCooperado;
      expect(novo.estado, 'SC');
      expect(novo.galpoes.single.nome, 'Galpão 1');
      expect(novo.organizacaoId, isNull, reason: 'sem organização no perfil, nada é enviado');
      expect(find.byKey(const Key('convite_link')), findsOneWidget);
    });

    testWidgets('novo cooperado: técnico de organização escolhe a organização', (tester) async {
      when(() => api.perfil()).thenAnswer((_) async => const PerfilConta(organizacoes: [
            OrganizacaoResumo(id: 'org-1', nome: 'Cooperativa Vale Verde', tipo: 'cooperativa', papel: 'tecnico'),
            OrganizacaoResumo(id: 'org-2', nome: 'Só produtor aqui', tipo: 'cooperativa', papel: 'produtor'),
          ]));
      when(() => api.criarCooperado(any())).thenAnswer((_) async => (
            cooperado: Cooperado.fromJson(cooperadosJson[1]),
            convite: ConviteLink.fromJson(conviteLinkJson),
          ));
      await tamanhoTela(tester, 390, altura: 3600);
      await tester.pumpWidget(appDeTeste(tela: const NovoCooperadoScreen(), api: api, user: tecnicoUser));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('coop_nome')), 'Rosa Lima');
      await tester.enterText(find.byKey(const Key('coop_email')), 'rosa@x.com');
      await tester.enterText(find.byKey(const Key('coop_telefone')), '49998880002');
      await tester.enterText(find.byKey(const Key('coop_granja')), 'Granja Lima');
      await tester.enterText(find.byKey(const Key('coop_cidade')), 'Seara');
      await tester.tap(find.byKey(const Key('coop_uf')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SC').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('coop_organizacao')));
      await tester.tap(find.byKey(const Key('coop_organizacao')));
      await tester.pumpAndSettle();
      expect(find.text('Só produtor aqui'), findsNothing, reason: 'só organizações em que atua como técnico ou gestor');
      await tester.tap(find.text('Cooperativa Vale Verde').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('coop_declaracao')));
      await tester.tap(find.byKey(const Key('coop_declaracao')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('coop_salvar')));
      await tester.tap(find.byKey(const Key('coop_salvar')));
      await tester.pumpAndSettle();
      final novo = verify(() => api.criarCooperado(captureAny())).captured.single as NovoCooperado;
      expect(novo.organizacaoId, 'org-1');
    });
  });

  group('Patrocínios', () {
    testWidgets('mostra valor mensal, patrocinados e elegíveis', (tester) async {
      when(() => api.patrocinar(any(), any(), cpfCnpj: any(named: 'cpfCnpj')))
          .thenAnswer((_) async => ResumoPatrocinio.fromJson(resumoPatrocinioJson()));
      await tamanhoTela(tester, 1280, altura: 2400);
      await tester.pumpWidget(appDeTeste(
        tela: const PatrociniosView(base: '/tecnico/patrocinios'),
        api: api,
        user: tecnicoUser,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('patrocinio_valor')), findsOneWidget);
      expect(find.byKey(const Key('patrocinado_c1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('elegivel_c2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('patrocinar_selecionados')));
      await tester.pumpAndSettle();
      // Pode pedir confirmação antes de enviar.
      if (find.text('Patrocinar').evaluate().length > 1) {
        await tester.tap(find.text('Patrocinar').last);
        await tester.pumpAndSettle();
      }
      verify(() => api.patrocinar('/tecnico/patrocinios', ['c2'], cpfCnpj: any(named: 'cpfCnpj'))).called(1);
    });
  });

  group('Organização', () {
    testWidgets('gestor vê membros por papel e pode adicionar', (tester) async {
      await tamanhoTela(tester, 1280, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const OrganizacaoScreen(organizacaoId: 'org-1'), api: api));
      await tester.pumpAndSettle();
      expect(find.text('Cooperativa Vale Verde'), findsWidgets);
      expect(find.text('Clara Gestora'), findsOneWidget);
      expect(find.byKey(const Key('org_add_membro')), findsOneWidget);
      await tester.tap(find.text('Faturas'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fatura_fat-1')), findsOneWidget);
    });

    testWidgets('membro sem ser gestor não edita', (tester) async {
      when(() => api.organizacao(any()))
          .thenAnswer((_) async => OrganizacaoDetalhe.fromJson({...organizacaoJson, 'papel': 'produtor'}));
      await tamanhoTela(tester, 1280, altura: 2400);
      await tester.pumpWidget(appDeTeste(tela: const OrganizacaoScreen(organizacaoId: 'org-1'), api: api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('org_add_membro')), findsNothing);
    });
  });

  group('Admin', () {
    testWidgets('planos: novo plano envia preço em centavos', (tester) async {
      when(() => api.adminCriarPlano(any())).thenAnswer((i) async => i.positionalArguments.first as Plano);
      await tamanhoTela(tester, 1280, altura: 2000);
      await tester.pumpWidget(appDeTeste(tela: const AdminPlanosScreen(), api: api, user: adminUser));
      await tester.pumpAndSettle();
      expect(find.text('Integração'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin_novo_plano')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('plano_codigo')), 'mega');
      await tester.enterText(find.byKey(const Key('plano_nome')), 'Mega');
      await tester.enterText(find.byKey(const Key('plano_max')), '30');
      await tester.enterText(find.byKey(const Key('plano_preco')), '299,90');
      await tester.tap(find.byKey(const Key('plano_salvar')));
      await tester.pumpAndSettle();
      final p = verify(() => api.adminCriarPlano(captureAny())).captured.single as Plano;
      expect(p.precoCentavos, 29990);
      expect(p.maxGalpoes, 30);
    });

    testWidgets('assinaturas: lista e situação', (tester) async {
      await tamanhoTela(tester, 1280, altura: 2000);
      await tester.pumpWidget(appDeTeste(tela: const AdminAssinaturasScreen(), api: api, user: adminUser));
      await tester.pumpAndSettle();
      expect(find.text('Maria Produtora'), findsOneWidget);
      expect(find.text('João Técnico'), findsOneWidget);
    });
  });
}
