import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/widgets/offline_indicator.dart';

/// Notifier com estado fixo (sem motor de sync).
class _FixedSync extends SyncNotifier {
  _FixedSync(SyncState s) : super(null) {
    state = s;
  }

  void definir(SyncState s) => state = s;
}

/// Banner de conectividade e fila: mostra a contagem real de pendências e
/// recusas e nunca promete "não salva" para o que fica no aparelho. [UX-002]
void main() {
  Future<void> pump(WidgetTester tester, {required bool online, SyncState sync = const SyncState()}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        connectivityProvider.overrideWith((ref) => Stream.value(online)),
        syncProvider.overrideWith((ref) => _FixedSync(sync.copyWith(isOnline: online))),
      ],
      child: const MaterialApp(home: Scaffold(body: OfflineIndicator())),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('offline: avisa e diz que os registros ficam no aparelho', (tester) async {
    await pump(tester, online: false);
    expect(find.text('Sem conexão com a internet'), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_outlined), findsOneWidget);
    expect(find.textContaining('ficam salvos no aparelho'), findsOneWidget);
    expect(find.textContaining('não serão salvos'), findsNothing);
  });

  testWidgets('offline com pendencias: mostra quantas estao no aparelho', (tester) async {
    await pump(tester, online: false, sync: const SyncState(pendingCount: 3));
    expect(find.textContaining('3 salvo(s) no aparelho'), findsOneWidget);
  });

  testWidgets('online sem pendencias: oculto', (tester) async {
    await pump(tester, online: true);
    expect(find.text('Sem conexão com a internet'), findsNothing);
    expect(find.textContaining('aguardando envio'), findsNothing);
    expect(find.byType(AnimatedContainer), findsOneWidget);
  });

  testWidgets('sincronizando', (tester) async {
    await pump(tester, online: true, sync: const SyncState(isSyncing: true, pendingCount: 1));
    expect(find.text('Sincronizando dados…'), findsOneWidget);
  });

  testWidgets('pendencias: contagem real da fila', (tester) async {
    await pump(tester, online: true, sync: const SyncState(pendingCount: 2));
    expect(find.text('2 registros aguardando envio'), findsOneWidget);
    expect(find.text('Toque para ver ou enviar agora'), findsOneWidget);
  });

  testWidgets('pendencia unica no singular e erro do ultimo ciclo como dica', (tester) async {
    await pump(tester, online: true, sync: const SyncState(pendingCount: 1, syncError: 'Sem conexão com o servidor.'));
    expect(find.text('1 registro aguardando envio'), findsOneWidget);
    expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
  });

  testWidgets('recusas aparecem em destaque', (tester) async {
    await pump(tester, online: true, sync: const SyncState(pendingCount: 1, rejectedCount: 2));
    expect(find.text('2 registros recusados pelo servidor'), findsOneWidget);
    expect(find.text('Toque para revisar'), findsOneWidget);
  });

  testWidgets('sincronizando com fila: progresso "x de y" e barra fina', (tester) async {
    final sync = _FixedSync(const SyncState(isSyncing: true, pendingCount: 8));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        syncProvider.overrideWith((ref) => sync),
      ],
      child: const MaterialApp(home: Scaffold(body: OfflineIndicator())),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Sincronizando dados… 1 de 8'), findsOneWidget);
    expect(find.byKey(const Key('sync_progresso')), findsOneWidget);

    // a fila esvazia enquanto envia: o total do ciclo fica
    sync.definir(const SyncState(isSyncing: true, pendingCount: 6));
    await tester.pump();
    expect(find.text('Sincronizando dados… 3 de 8'), findsOneWidget);

    // terminou sem pendência: a faixa some
    sync.definir(const SyncState());
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Sincronizando'), findsNothing);

    // novo ciclo recomeça a contagem
    sync.definir(const SyncState(isSyncing: true, pendingCount: 2));
    await tester.pump();
    expect(find.text('Sincronizando dados… 1 de 2'), findsOneWidget);
  });

  test('texto do progresso', () {
    expect(textoSincronizando(null), 'Sincronizando dados…');
    expect(textoSincronizando(const ProgressoSync(3, 8)), 'Sincronizando dados… 3 de 8');
  });
}
