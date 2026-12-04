import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// A Notification API existe neste navegador?
bool get notificacaoLocalSuportada => globalContext.has('Notification');

/// Pede permissao ao navegador (precisa de gesto do usuario).
Future<bool> pedirPermissaoNotificacao() async {
  if (!notificacaoLocalSuportada) return false;
  final r = await web.Notification.requestPermission().toDart;
  return r.toDart == 'granted';
}

/// Mostra a notificacao do navegador so com a aba em segundo plano (com a
/// aba visivel, a central in-app ja mostra).
void mostrarNotificacaoLocal(String titulo, String corpo) {
  if (!notificacaoLocalSuportada) return;
  if (web.Notification.permission != 'granted') return;
  if (!web.document.hidden) return;
  web.Notification(titulo, web.NotificationOptions(body: corpo, tag: 'egranja'));
}
