
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/chat/presentation/utils/temp_audio.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Áudio gravado.
class AudioGravado {
  final Uint8List bytes;
  final String mime;
  final String nome;

  const AudioGravado({required this.bytes, required this.mime, required this.nome});
}

/// Gravador de voz (substituível nos testes).
abstract class GravadorVoz {
  Future<bool> temPermissao();
  Future<void> iniciar();
  Future<AudioGravado?> parar();
  Future<void> liberar();
}

/// Gravador real, sobre o pacote `record` (BSD-3). Na web grava em Opus
/// (webm); no Android e no iOS, em AAC (m4a).
class GravadorVozReal implements GravadorVoz {
  final AudioRecorder _rec = AudioRecorder();

  @override
  Future<bool> temPermissao() => _rec.hasPermission();

  @override
  Future<void> iniciar() async {
    final cfg = RecordConfig(encoder: kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc, numChannels: 1);
    final path = kIsWeb ? '' : await caminhoAudioTemporario();
    await _rec.start(cfg, path: path);
  }

  @override
  Future<AudioGravado?> parar() async {
    final p = await _rec.stop();
    if (p == null || p.isEmpty) return null;
    final bytes = await XFile(p).readAsBytes();
    if (!kIsWeb) apagarAudioTemporario(p);
    return AudioGravado(
      bytes: bytes,
      mime: kIsWeb ? 'audio/webm' : 'audio/mp4',
      nome: kIsWeb ? 'voz.webm' : 'voz.m4a',
    );
  }

  @override
  Future<void> liberar() => _rec.dispose();
}

final gravadorVozProvider = Provider.autoDispose<GravadorVoz>((ref) {
  final g = GravadorVozReal();
  ref.onDispose(g.liberar);
  return g;
});

/// Tipos de consentimento que o registro por voz exige (D60).
const List<String> kConsentimentosVoz = [TipoConsentimento.audioImagem, TipoConsentimento.iaExterna];

/// Garante os consentimentos de áudio e de IA externa. `true` se já havia ou
/// se o usuário aceitou agora.
Future<bool> garantirConsentimentosVoz(BuildContext context, WidgetRef ref) => garantirConsentimentosIA(
      context,
      ref,
      chave: 'voz',
      titulo: 'Registro por voz',
      texto: 'Para transformar sua fala em registros, o Granjex grava o áudio e o envia a um provedor de IA, '
          'que pode ficar fora do Brasil. Nada é salvo sem a sua confirmação. '
          'Você pode revogar quando quiser em Privacidade.',
    );

/// Garante os consentimentos de áudio/imagem e de IA externa (D60) com um
/// diálogo próprio de cada recurso ([chave] compõe as chaves dos widgets).
Future<bool> garantirConsentimentosIA(
  BuildContext context,
  WidgetRef ref, {
  required String chave,
  required String titulo,
  required String texto,
}) async {
  final api = ref.read(privacidadeApiProvider);
  try {
    final st = await api.fetchStatus();
    final faltam = kConsentimentosVoz.where((t) => !st.consentimentos.any((c) => c.tipo == t && c.concedido)).toList();
    if (faltam.isEmpty) return true;
  } catch (_) {
    // sem status: pergunta mesmo assim
  }
  if (!context.mounted) return false;
  final aceito = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: Key('dialog_consentimento_$chave'),
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(key: Key('btn_${chave}_recusar'), onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Agora não')),
        FilledButton(key: Key('btn_${chave}_aceitar'), onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Aceito')),
      ],
    ),
  );
  if (aceito != true) return false;
  try {
    for (final t in kConsentimentosVoz) {
      await api.definirConsentimento(t, true);
    }
    ref.invalidate(privacidadeStatusProvider);
    return true;
  } catch (_) {
    if (context.mounted) {
      mostrarSnack(context, 'Não foi possível registrar sua autorização agora. Confira a internet e tente de novo.', erro: true);
    }
    return false;
  }
}

/// Rótulo pt-BR e unidade de cada proposta.
(String, String, String) descreverProposta(Map<String, dynamic> p) => switch ('${p['tipo']}') {
      'mortalidade' => ('Mortalidade', 'quantidade', 'aves'),
      'consumo_racao' => ('Ração consumida', 'quantidade_kg', 'kg'),
      'consumo_agua' => ('Água consumida', 'quantidade_litros', 'litros'),
      _ => ('${p['tipo']}', 'valor', ''),
    };

/// Registro por voz (I3): grave ou digite a fala, confira o que a IA
/// entendeu e só então salve. Nada é gravado sem a confirmação.
class VozScreen extends StatelessWidget {
  const VozScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      icone: Icons.mic_none,
      builder: (context, id) => VozConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

class VozConteudo extends ConsumerStatefulWidget {
  const VozConteudo({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<VozConteudo> createState() => _VozState();
}

class _VozState extends ConsumerState<VozConteudo> {
  final _texto = TextEditingController();
  bool _gravando = false;
  bool _processando = false;
  String? _erro;
  Map<String, dynamic>? _resposta;
  final Map<int, TextEditingController> _valores = {};
  final Set<int> _marcadas = {};

  @override
  void dispose() {
    _texto.dispose();
    for (final c in _valores.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _alternarGravacao() async {
    final g = ref.read(gravadorVozProvider);
    if (_gravando) {
      setState(() => _gravando = false);
      final audio = await g.parar();
      if (audio == null) {
        if (mounted) setState(() => _erro = 'Não consegui gravar o áudio. Tente de novo ou digite a fala.');
        return;
      }
      await _enviar(audio: audio);
      return;
    }
    if (!await garantirConsentimentosVoz(context, ref)) return;
    if (!await g.temPermissao()) {
      if (mounted) setState(() => _erro = 'Permita o uso do microfone para gravar.');
      return;
    }
    await g.iniciar();
    if (mounted) {
      setState(() {
        _gravando = true;
        _erro = null;
      });
    }
  }

  Future<void> _enviarTexto() async {
    if (_texto.text.trim().isEmpty) {
      setState(() => _erro = 'Digite o que aconteceu hoje no galpão.');
      return;
    }
    if (!await garantirConsentimentosVoz(context, ref)) return;
    await _enviar(texto: _texto.text.trim());
  }

  Future<void> _enviar({AudioGravado? audio, String? texto}) async {
    setState(() {
      _processando = true;
      _erro = null;
      _resposta = null;
    });
    try {
      final r = await ref.read(operacionalApiProvider).propostaPorVoz(
            widget.loteId,
            bytes: audio?.bytes,
            contentType: audio?.mime ?? 'audio/mp4',
            nome: audio?.nome ?? 'voz.m4a',
            texto: texto,
          );
      final propostas = ((r['propostas'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
      for (final c in _valores.values) {
        c.dispose();
      }
      _valores.clear();
      _marcadas.clear();
      for (var i = 0; i < propostas.length; i++) {
        final (_, campo, _) = descreverProposta(propostas[i]);
        final v = (propostas[i]['payload'] as Map)[campo];
        _valores[i] = TextEditingController(text: v is num ? NumberUtils.formatInput(v, maxDecimals: 2) : '');
        _marcadas.add(i);
      }
      if (mounted) setState(() => _resposta = r);
    } on ServerException catch (e) {
      if (mounted) setState(() => _erro = e.message);
    } on NetworkException catch (e) {
      if (mounted) setState(() => _erro = 'Sem conexão: ${e.message} O registro por voz precisa de internet; digite os valores nos formulários do lote.');
    } finally {
      if (mounted) setState(() => _processando = false);
    }
  }

  List<Map<String, dynamic>> get _propostas =>
      ((_resposta?['propostas'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<void> _confirmar() async {
    final repo = ref.read(syncedRecordsProvider);
    final data = '${_resposta?['data'] ?? hojeIso()}';
    var salvas = 0;
    final propostas = _propostas;
    for (final i in _marcadas) {
      final p = propostas[i];
      final (_, campo, _) = descreverProposta(p);
      final valor = NumberUtils.parseDecimal(_valores[i]!.text);
      if (valor == null || valor <= 0) {
        if (!mounted) return;
        mostrarSnack(context,'Confira o valor de "${descreverProposta(p).$1}".', erro: true);
        return;
      }
      final payload = <String, dynamic>{
        ...(p['payload'] as Map).cast<String, dynamic>(),
        'lote_id': widget.loteId,
        'data': data,
        campo: p['tipo'] == 'mortalidade' ? valor.round() : valor,
      };
      await repo.save(
        entity: '${p['entidade']}',
        id: repo.newId(),
        record: {...payload, 'created_at': nowIsoUtc()},
        payload: payload,
      );
      salvas++;
    }
    if (!mounted) return;
    setState(() {
      _resposta = null;
      _texto.clear();
      _marcadas.clear();
    });
    mostrarSnack(context, msgSalvoNoAparelho('$salvas ${salvas == 1 ? 'registro salvo' : 'registros salvos'}'));
  }

  @override
  Widget build(BuildContext context) {
    final propostas = _propostas;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const AvisoVeterinario(
        texto: 'Fale algo como: "Hoje morreram doze aves, consumiram 340 quilos de ração e 1.500 litros de água". '
            'A IA só sugere; nada é salvo sem a sua confirmação.',
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('voz_ir_foto'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => context.pushNamed(RouteNames.fotoAnotacao, pathParameters: {'loteId': widget.loteId}),
          icon: const Icon(Icons.document_scanner_outlined),
          label: const Text('Está no papel? Use a foto de anotação'),
        ),
      ),
      const SizedBox(height: 4),
      SecaoCard(
        titulo: 'Gravar',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          OpBotao(
            key: const Key('voz_gravar'),
            rotulo: _gravando ? 'Parar e enviar' : 'Gravar fala',
            icone: _gravando ? Icons.stop_circle_outlined : Icons.mic,
            altura: 64,
            carregando: _processando,
            onPressed: _alternarGravacao,
          ),
          if (_gravando) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Gravando... fale perto do aparelho.', key: Key('voz_gravando'))),
          const SizedBox(height: 16),
          FormFieldWidget(key: const Key('voz_texto'), label: 'Ou digite a fala', controller: _texto, multiline: true, numberOfLines: 3),
          const SizedBox(height: 8),
          OpBotao(key: const Key('voz_enviar_texto'), rotulo: 'Interpretar texto', icone: Icons.auto_awesome, secundario: true, onPressed: _processando ? null : _enviarTexto),
        ]),
      ),
      if (_erro != null)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_erro!, key: const Key('voz_erro'), style: const TextStyle(color: AppColors.danger))),
      if (_resposta != null)
        SecaoCard(
          titulo: 'O que eu entendi',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('"${_resposta!['transcricao']}"', key: const Key('voz_transcricao'), style: const TextStyle(fontStyle: FontStyle.italic)),
            const SizedBox(height: 12),
            if (propostas.isEmpty) const Text('Não encontrei mortalidade, ração ou água na fala. Tente de novo ou use os formulários do lote.'),
            for (var i = 0; i < propostas.length; i++) _linhaProposta(i, propostas[i]),
            if (propostas.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Data: ${fmtData(_resposta!['data'])}. Nada foi gravado ainda.'),
              const SizedBox(height: 8),
              OpBotao(
                key: const Key('voz_confirmar'),
                rotulo: 'Confirmar e salvar',
                icone: Icons.check,
                altura: 56,
                onPressed: _marcadas.isEmpty ? null : _confirmar,
              ),
            ],
          ]),
        ),
    ]);
  }

  Widget _linhaProposta(int i, Map<String, dynamic> p) {
    final (rotulo, campo, unidade) = descreverProposta(p);
    final casas = p['tipo'] == 'mortalidade' ? 0 : 2;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Checkbox(
          key: Key('voz_marcar_$i'),
          value: _marcadas.contains(i),
          onChanged: (v) => setState(() => v == true ? _marcadas.add(i) : _marcadas.remove(i)),
        ),
        Expanded(
          child: FormFieldWidget(
            key: Key('voz_valor_$i'),
            label: '$rotulo${p['tipo'] == 'mortalidade' && (p['payload'] as Map)['causa'] != null ? ' (${(p['payload'] as Map)['causa']})' : ''}',
            suffix: unidade,
            controller: _valores[i],
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.decimal(decimalDigits: casas),
            helperText: p['confianca'] == 'ia' ? 'Entendido pela IA' : 'Entendido por regras',
          ),
        ),
      ]),
    );
  }
}
