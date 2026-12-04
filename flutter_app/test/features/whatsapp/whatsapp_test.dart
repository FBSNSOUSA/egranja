import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/features/ia/presentation/providers/ia_status_provider.dart';
import 'package:egranja_flutter/features/whatsapp/data/whatsapp_repository.dart';
import 'package:egranja_flutter/features/whatsapp/domain/whatsapp_entities.dart';
import 'package:egranja_flutter/features/whatsapp/presentation/providers/whatsapp_providers.dart';
import 'package:egranja_flutter/features/whatsapp/presentation/screens/whatsapp_screen.dart';
import 'package:egranja_flutter/features/whatsapp/presentation/widgets/whatsapp_envio_panel.dart';

class MockRepo extends Mock implements WhatsappRepository {}

const _dest = DestinatarioWA(
  id: 'r1',
  numero: '5549999000101',
  numeroExibicao: '+55 (49) 99900-0101',
  nome: 'Integradora Alfa',
  situacao: 'aguardando_consentimento',
);

const _previa = MensagemWA(
  tipoEnvio: 'pesagem',
  template: 'egranja_pesagem_semanal',
  texto: '*Pesagem semanal*\nPeso médio: 1.234 g',
  refId: 'pes-1',
);

void main() {
  setUpAll(() async => initializeDateFormatting('pt_BR'));

  test('entidades: deep link codifica o texto e situacoes em pt-BR', () {
    final uri = _dest.deepLink('Peso médio: 1.234 g\nok');
    expect(uri.host, 'wa.me');
    expect(uri.path, '/5549999000101');
    expect(uri.queryParameters['text'], 'Peso médio: 1.234 g\nok');
    expect(_dest.podeReceberCloud, isFalse);
    expect(DestinatarioWA.fromJson({'id': 'x', 'numero': '55', 'situacao': 'opt_out'}).situacaoRotulo,
        'Pediu para não receber');
    final h = HistoricoWA.fromJson({
      'id': 'h1', 'canal': 'cloud_api', 'tipo_envio': 'mortalidade', 'status': 'delivered',
      'created_at': '2026-12-03T10:00:00Z',
    });
    expect(h.statusRotulo, 'Entregue');
    expect(rotuloTipoEnvio('resumo_diario'), 'Resumo do dia');
  });

  test('status da IA: aviso LGPD so com provedor externo', () {
    final s = IAStatus.fromJson({
      'disponivel': true, 'provedores_externos': ['Gemini'], 'limite_diario': 100, 'usadas_hoje': 3,
    });
    expect(s.avisoLGPD, contains('Gemini'));
    expect(s.cota, 'Consultas hoje: 3 de 100');
    expect(IAStatus.fromJson({'disponivel': true}).avisoLGPD, isEmpty);
  });

  group('envio', () {
    late MockRepo repo;
    late List<Uri> abertos;

    setUp(() {
      repo = MockRepo();
      abertos = [];
    });

    Widget app(Widget child, {bool cloud = false, bool abre = true}) => ProviderScope(
          overrides: [
            currentUserIdProvider.overrideWithValue('u1'),
            whatsappRepositoryProvider.overrideWithValue(repo),
            whatsappCloudProvider.overrideWith((ref) async => cloud),
            abrirLinkProvider.overrideWithValue((uri) async {
              abertos.add(uri);
              return abre;
            }),
          ],
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
        );

    testWidgets('abre o WhatsApp com a previa e so entao registra o compartilhamento', (tester) async {
      when(() => repo.previa('l1', 'pesagem', refId: 'pes-1', data: null)).thenAnswer((_) async => _previa);
      when(() => repo.destinatarios('l1')).thenAnswer((_) async => [_dest]);
      when(() => repo.registrarCompartilhamento('l1',
              recipientId: 'r1', tipo: 'pesagem', mensagem: any(named: 'mensagem'), refId: 'pes-1'))
          .thenAnswer((_) async {});
      when(() => repo.historico('l1')).thenAnswer((_) async => const []);

      await tester.pumpWidget(app(const WhatsappEnvioPanel(loteId: 'l1', tipo: 'pesagem', refId: 'pes-1')));
      await tester.pumpAndSettle();

      expect(find.text(_previa.texto), findsOneWidget);
      expect(find.byKey(const Key('btn_enviar_cloud')), findsNothing, reason: 'Cloud API desligada por padrao');

      await tester.tap(find.byKey(const Key('btn_abrir_whatsapp')));
      await tester.pumpAndSettle();

      expect(abertos.single.toString(), startsWith('https://wa.me/5549999000101?text='));
      verify(() => repo.registrarCompartilhamento('l1',
          recipientId: 'r1', tipo: 'pesagem', mensagem: _previa.texto, refId: 'pes-1')).called(1);
    });

    testWidgets('se o WhatsApp nao abrir, nada e registrado (WA-001)', (tester) async {
      when(() => repo.previa('l1', 'pesagem', refId: null, data: null)).thenAnswer((_) async => _previa);
      when(() => repo.destinatarios('l1')).thenAnswer((_) async => [_dest]);

      await tester.pumpWidget(app(const WhatsappEnvioPanel(loteId: 'l1', tipo: 'pesagem'), abre: false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_abrir_whatsapp')));
      await tester.pumpAndSettle();

      expect(find.text('Não foi possível abrir o WhatsApp neste aparelho.'), findsOneWidget);
      verifyNever(() => repo.registrarCompartilhamento(any(),
          recipientId: any(named: 'recipientId'), tipo: any(named: 'tipo'), mensagem: any(named: 'mensagem'), refId: any(named: 'refId')));
    });

    testWidgets('com a Cloud API ligada, so envia a quem aceitou', (tester) async {
      when(() => repo.previa('l1', 'mortalidade', refId: null, data: null))
          .thenAnswer((_) async => const MensagemWA(tipoEnvio: 'mortalidade', template: 't', texto: 'Mortos hoje: 3'));
      when(() => repo.destinatarios('l1')).thenAnswer((_) async => [_dest]);

      await tester.pumpWidget(app(const WhatsappEnvioPanel(loteId: 'l1', tipo: 'mortalidade'), cloud: true));
      await tester.pumpAndSettle();

      final btn = tester.widget<ButtonStyleButton>(find.byKey(const Key('btn_enviar_cloud')));
      expect(btn.onPressed, isNull);
      expect(find.textContaining('aguardando aceite'), findsOneWidget);
    });

    testWidgets('tela: destinatarios e historico', (tester) async {
      when(() => repo.previa('l1', 'resumo_diario', refId: null, data: any(named: 'data')))
          .thenAnswer((_) async => const MensagemWA(tipoEnvio: 'resumo_diario', template: 't', texto: 'Resumo do dia'));
      when(() => repo.destinatarios('l1')).thenAnswer((_) async => [_dest]);
      when(() => repo.historico('l1')).thenAnswer((_) async => [
            HistoricoWA(id: 'h', canal: 'deep_link', destinatario: 'Integradora Alfa', tipoEnvio: 'pesagem',
                status: 'compartilhado', createdAt: DateTime.utc(2026, 12, 3, 10)),
          ]);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWithValue('u1'),
          whatsappRepositoryProvider.overrideWithValue(repo),
          whatsappCloudProvider.overrideWith((ref) async => false),
        ],
        child: const MaterialApp(home: WhatsappScreen(loteId: 'l1')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Resumo do dia'), findsWidgets);

      await tester.tap(find.byKey(const Key('tab_wa_destinatarios')));
      await tester.pumpAndSettle();
      expect(find.text('Integradora Alfa'), findsOneWidget);
      expect(find.text('+55 (49) 99900-0101'), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab_wa_historico')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aberto no WhatsApp'), findsOneWidget);
    });
  });
}
