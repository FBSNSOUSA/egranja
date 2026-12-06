import 'dart:async';

import '../error/exceptions.dart';

/// Canal global dos bloqueios de cobrança vindos da API (HTTP 402):
/// `ESCRITA_BLOQUEADA` (inadimplência) e `LIMITE_GALPOES` (faixa do plano).
///
/// O [ApiClient] publica aqui; o shell mostra um aviso amigável com o botão
/// "Ver meu plano", qualquer que seja a tela que fez a chamada.
class CobrancaAvisos {
  CobrancaAvisos._();

  static final StreamController<ServerException> _controller = StreamController<ServerException>.broadcast();

  static Stream<ServerException> get stream => _controller.stream;

  static const codigos = {'ESCRITA_BLOQUEADA', 'LIMITE_GALPOES'};

  /// `true` se o erro é um bloqueio de cobrança.
  static bool ehBloqueio(Object e) => e is ServerException && (e.statusCode == 402 || codigos.contains(e.code));

  static void publicar(ServerException e) {
    if (!_controller.isClosed && ehBloqueio(e)) _controller.add(e);
  }
}
