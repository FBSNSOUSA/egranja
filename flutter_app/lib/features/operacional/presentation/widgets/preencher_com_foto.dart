/// "Preencher com foto" (D144): nos formulários de pesagem, mortalidade e
/// recebimento de ração, a foto da anotação em papel vai à IA (a mesma rota
/// da foto de anotação, D101, com o tipo do formulário) e a leitura preenche
/// os campos. Nada é salvo: o produtor confere e toca em Salvar como sempre.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

import '../../domain/foto_anotacao.dart';
import '../providers/operacional_providers.dart';
import '../screens/foto_anotacao_screen.dart';

/// Chave do destaque de um campo preenchido pela foto: `foto_lido_<campo>`
/// ou, com dúvida da IA, `foto_confira_<campo>`.
Key chaveDestaqueFoto(String campo, {required bool confira}) =>
    Key(confira ? 'foto_confira_$campo' : 'foto_lido_$campo');

/// Nome do tipo no texto das mensagens.
String _nomeTipo(String tipo) => switch (tipo) {
  TipoDocumento.pesagem => 'pesagem',
  TipoDocumento.mortalidade => 'mortalidade',
  _ => 'nota de ração',
};

/// Escolhe o dia a preencher entre os [dias] lidos (AAAA-MM-DD): o da data
/// do formulário, se a foto tem; senão, o mais recente. Null sem dias.
String? escolherDiaDaFoto(Iterable<String> dias, String diaFormulario) {
  final validos = [
    for (final d in dias)
      if (d.length >= 10) d.substring(0, 10),
  ];
  if (validos.isEmpty) return null;
  if (validos.contains(diaFormulario)) return diaFormulario;
  validos.sort();
  return validos.last;
}

/// Data AAAA-MM-DD lida, se válida e não futura.
DateTime? dataDaFoto(String iso) {
  final d = DateTime.tryParse(iso.length >= 10 ? iso.substring(0, 10) : iso);
  if (d == null) return null;
  final hoje = DateTime.now();
  if (d.isAfter(DateTime(hoje.year, hoje.month, hoje.day))) return null;
  return d;
}

/// Leitura pronta para o formulário (legível e do tipo certo), com a foto
/// para abrir a tela completa da foto de anotação.
class LeituraDoFormulario {
  const LeituraDoFormulario({required this.foto, required this.leitura});

  final FotoEscolhida foto;
  final LeituraFoto leitura;
}

/// Botão discreto no topo do formulário: não disputa com o campo principal.
class BotaoPreencherComFoto extends StatelessWidget {
  const BotaoPreencherComFoto({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const Key('preencher_foto'),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.sm),
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.photo_camera_outlined),
        label: const Text('Preencher com foto'),
      ),
    );
  }
}

/// Fluxo completo: Câmera ou Galeria, consentimento, leitura ("Lendo a
/// anotação…") e as mensagens de erro. Devolve null (e o formulário fica
/// como está) se o usuário desistiu ou a leitura não serve.
Future<LeituraDoFormulario?> lerFotoParaFormulario(
  BuildContext context,
  WidgetRef ref, {
  required String loteId,
  required String tipo,
  required String dataIso,
}) async {
  final camera = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    // Fonte grande: a folha cresce e rola em vez de cortar os botões.
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, 0, GranjexEspaco.lg, GranjexEspaco.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Foto da anotação de ${_nomeTipo(tipo)}', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: GranjexEspaco.xs),
              Text(
                'A IA lê o papel e preenche os campos. Você confere antes de salvar.',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: GranjexEspaco.md),
              FilledButton.icon(
                key: const Key('preencher_foto_camera'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.photo_camera),
                label: const Text('Tirar foto'),
              ),
              const SizedBox(height: GranjexEspaco.sm),
              OutlinedButton.icon(
                key: const Key('preencher_foto_galeria'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
                onPressed: () => Navigator.pop(ctx, false),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Escolher da galeria'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (camera == null || !context.mounted) return null;

  // Sem internet a IA não lê: avisa antes de pedir autorização ou a foto.
  try {
    await ref.read(privacidadeApiProvider).fetchStatus();
  } on NetworkException {
    if (context.mounted) await _avisar(context, _semInternet);
    return null;
  } catch (_) {
    // Outro erro: o consentimento pergunta de novo, como na foto de anotação.
  }
  if (!context.mounted) return null;
  if (!await garantirConsentimentosFoto(context, ref)) return null;

  final FotoEscolhida? foto;
  try {
    foto = await ref.read(seletorFotoProvider).escolher(camera: camera);
  } catch (_) {
    if (context.mounted) {
      await _avisar(
        context,
        camera ? 'Não consegui abrir a câmera. Tente escolher a foto da galeria.' : 'Não consegui abrir a foto.',
      );
    }
    return null;
  }
  if (foto == null || !context.mounted) return null;
  if (foto.bytes.length > kMaxFotoAnotacaoBytes) {
    await _avisar(context, 'A foto ficou grande demais (máximo de 5 MB). Tire outra um pouco mais de longe.');
    return null;
  }

  final navegador = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => const PopScope(canPop: false, child: _Lendo()),
  );
  String? erro;
  LeituraFoto? leitura;
  try {
    final r = await ref
        .read(operacionalApiProvider)
        .lerFotoAnotacao(
          loteId,
          bytes: foto.bytes,
          contentType: foto.mime,
          nome: foto.nome,
          data: dataIso,
          tipoEsperado: tipo,
        );
    leitura = LeituraFoto.fromJson(r);
  } on NetworkException {
    erro = _semInternet;
  } on ServerException catch (e) {
    if (e.code == 'CONSENTIMENTO_NECESSARIO') ref.invalidate(privacidadeStatusProvider);
    erro = e.code == 'IA_INDISPONIVEL'
        ? 'A leitura de foto não está disponível agora. Digite os valores no formulário.'
        : e.message;
  } catch (_) {
    erro = 'Não foi possível ler a foto agora. Tente de novo ou digite os valores.';
  }
  if (navegador.mounted) navegador.pop();
  if (!context.mounted) return null;

  if (erro == null && leitura != null) {
    if (leitura.tipoDiferente) {
      erro = 'Esta foto não parece ser de ${_nomeTipo(tipo)}. Confira se é o papel certo ou digite os valores.';
    } else if (!leitura.legivel) {
      erro = 'Não consegui ler a foto. Tente outra foto, com boa luz e o papel inteiro, ou digite os valores.';
    }
  }
  if (erro != null || leitura == null) {
    await _avisar(context, erro ?? 'Não foi possível ler a foto agora.');
    return null;
  }
  return LeituraDoFormulario(foto: foto, leitura: leitura);
}

const _semInternet =
    'Sem internet. A leitura da foto precisa de internet. '
    'O formulário continua funcionando: digite os valores normalmente.';

Future<void> _avisar(BuildContext context, String texto) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    key: const Key('preencher_foto_erro'),
    icon: const Icon(Icons.photo_camera_outlined),
    title: const Text('Foto não usada'),
    content: Text(texto),
    actions: [
      FilledButton(
        key: const Key('preencher_foto_erro_ok'),
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Entendi'),
      ),
    ],
  ),
);

class _Lendo extends StatelessWidget {
  const _Lendo();

  @override
  Widget build(BuildContext context) {
    return const AlertDialog(
      key: Key('preencher_foto_lendo'),
      content: Row(
        children: [
          SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          SizedBox(width: GranjexEspaco.lg),
          Expanded(child: Text('Lendo a anotação…')),
        ],
      ),
    );
  }
}

/// Aviso no topo do formulário depois de preencher: quanto foi lido, que é
/// preciso conferir e, se a foto tem mais registros, como ver todos.
class AvisoFotoPreenchida extends StatelessWidget {
  const AvisoFotoPreenchida({
    super.key,
    required this.lido,
    this.duvidas = 0,
    this.outros,
    this.onVerTodos,
    this.onFechar,
  });

  /// O que entrou no formulário, ex.: "12 pesagens lidas".
  final String lido;

  /// Quantos valores a IA leu com dúvida (marcados em laranja).
  final int duvidas;

  /// O que ficou de fora, ex.: "A foto tem mais 2 dias de mortalidade."
  final String? outros;
  final VoidCallback? onVerTodos;
  final VoidCallback? onFechar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('aviso_foto'),
      padding: const EdgeInsets.fromLTRB(GranjexEspaco.md, GranjexEspaco.sm, GranjexEspaco.xs, GranjexEspaco.sm),
      decoration: BoxDecoration(
        color: GranjexCores.verdeBroto,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        border: Border.all(color: GranjexCores.verdeCampo.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.photo_camera, color: GranjexCores.verdeCampo, size: 20),
              ),
              const SizedBox(width: GranjexEspaco.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lido, key: const Key('aviso_foto_lido'), style: theme.textTheme.titleSmall),
                    Text('Confira os números antes de salvar.', style: theme.textTheme.bodyMedium),
                    if (duvidas > 0)
                      Text(
                        duvidas == 1
                            ? '1 valor em laranja: a IA teve dúvida.'
                            : '$duvidas valores em laranja: a IA teve dúvida.',
                        key: const Key('aviso_foto_duvidas'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: GranjexCores.ambarQueimado,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (outros != null)
                      Text(outros!, key: const Key('aviso_foto_outros'), style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              if (onFechar != null)
                IconButton(
                  key: const Key('aviso_foto_fechar'),
                  tooltip: 'Fechar aviso',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: onFechar,
                  icon: const Icon(Icons.close, size: 20),
                ),
            ],
          ),
          if (outros != null && onVerTodos != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('aviso_foto_ver_todos'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onVerTodos,
                child: const Text('Ver tudo da foto'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Troca o formulário pela tela completa da foto de anotação, já com a
/// leitura (nada é lido de novo nem salvo em dobro).
void abrirFotoCompleta(BuildContext context, String loteId, LeituraDoFormulario l) {
  context.pushReplacementNamed(
    RouteNames.fotoAnotacao,
    pathParameters: {'loteId': loteId},
    extra: LeituraInicialFoto(foto: l.foto, leitura: l.leitura),
  );
}

/// Destaque de um campo preenchido pela foto: faixa verde ("Lido da foto")
/// ou laranja, mais forte, quando a IA teve dúvida ("Confira").
class DestaqueFoto extends StatelessWidget {
  const DestaqueFoto({
    super.key,
    required this.campo,
    required this.ativo,
    this.confira = false,
    this.compacto = false,
    this.rotuloLido = true,
    required this.child,
  });

  final String campo;
  final bool ativo;
  final bool confira;

  /// Só a moldura, sem o rótulo (itens pequenos, como o peso de uma ave).
  final bool compacto;

  /// Sem dúvida, só a faixa verde, sem "Lido da foto" (listas longas, em
  /// que o aviso do topo já diz quantos itens vieram da foto).
  final bool rotuloLido;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!ativo) return child;
    final cor = confira ? GranjexCores.ambarQueimado : GranjexCores.verdeCampo;
    if (compacto) {
      return Semantics(
        label: 'Confira: a IA teve dúvida neste valor.',
        child: Container(
          key: chaveDestaqueFoto(campo, confira: confira),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno + 3)),
          child: child,
        ),
      );
    }
    return Container(
      key: chaveDestaqueFoto(campo, confira: confira),
      padding: const EdgeInsets.fromLTRB(GranjexEspaco.sm, GranjexEspaco.xs, 0, 0),
      decoration: BoxDecoration(
        color: confira ? GranjexCores.ambarClaro : null,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
        border: Border(
          left: BorderSide(color: cor, width: confira ? 5 : 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (confira || rotuloLido)
            Padding(
              padding: const EdgeInsets.only(bottom: GranjexEspaco.xs),
              child: Row(
                children: [
                  Icon(confira ? Icons.visibility_outlined : Icons.photo_camera_outlined, size: 16, color: cor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      confira ? 'Confira: a IA teve dúvida' : 'Lido da foto',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cor, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}
