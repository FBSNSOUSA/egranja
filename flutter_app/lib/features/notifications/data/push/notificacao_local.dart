// Notificacao do sistema: Notification API na web; no mobile, nada (a central
// in-app ja mostra; com o app fechado, o app ntfy entrega o push).
export 'notificacao_local_stub.dart' if (dart.library.js_interop) 'notificacao_local_web.dart';
