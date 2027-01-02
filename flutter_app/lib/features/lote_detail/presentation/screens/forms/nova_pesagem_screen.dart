import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/utils/whatsapp_utils.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/presentation/dica_primeira_vez.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/domain/plano_pesagem.dart';
import 'package:egranja_flutter/features/operacional/domain/foto_anotacao.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/preencher_com_foto.dart';
import '../../providers/balanca_provider.dart';
import '../../providers/lote_detail_provider.dart';
import '../../providers/pesagem_padrao_provider.dart';
import '../../providers/pesagens_provider.dart';
import '../../widgets/ave_rapida_tile.dart';
import '../../widgets/lote_contexto_header.dart';
import '../../widgets/pesagem_painel.dart';
import '../../widgets/registro_form_layout.dart' show SecaoRecolhivel, dataIso;

/// Como a pesagem é feita. Um modo por vez (DOM-018: pesos em gramas).
/// "Por lote" vem primeiro e é o padrão: é o jeito mais usado no galpão.
enum ModoPesagem {
  porLote('Por lote', Icons.groups_outlined,
      'Grupos de aves pesados juntos. Dá só o peso médio.'),
  aveAAve('Ave a ave', Icons.scale_outlined,
      'Uma ave por vez. Dá média, CV e uniformidade.'),
  balanca('Balança', Icons.sensors,
      'Leituras de hoje da balança automática do galpão.');

  const ModoPesagem(this.rotulo, this.icone, this.ajuda);
  final String rotulo;
  final IconData icone;
  final String ajuda;
}

/// Largura a partir da qual a tela usa duas colunas (entrada | painel).
const kLarguraDuasColunas = 1000.0;

/// Peso aceitável de uma ave (g): abaixo disso ou acima é quase sempre kg
/// digitado no lugar de g.
const _pesoMinimoG = 20.0;
const _pesoMaximoG = 8000.0;

/// Nova pesagem: ave a ave (padrão), por lote ou pela balança automática.
///
/// Cabeçalho com o lote, a idade e o peso esperado pela curva; painel ao vivo
/// com média, diferença para o padrão, uniformidade, CV e histograma.
/// Rascunho salvo no aparelho a cada mudança e retomado ao voltar; o envio
/// entra na fila de sync (funciona sem internet).
class NovaPesagemScreen extends ConsumerStatefulWidget {
  const NovaPesagemScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovaPesagemScreen> createState() => _NovaPesagemScreenState();
}

class _NovaPesagemScreenState extends ConsumerState<NovaPesagemScreen> {
  final _formKey = GlobalKey<FormState>();
  ModoPesagem _modo = ModoPesagem.porLote;

  /// Ave a ave: peso de cada ave em gramas.
  final List<double> _aves = [];

  /// Por lote: grupos (nº de aves + peso na balança).
  final List<_GrupoData> _grupos = [_GrupoData()];

  /// Por lote: tara e aves por pesagem, guardadas no aparelho para as
  /// próximas pesagens de qualquer lote.
  final _taraController = TextEditingController();
  final _avesPadraoController = TextEditingController();
  Timer? _padraoTimer;
  late final PesagemPadraoStore _padraoStore;

  /// Aves por pesagem antes da última mudança (para os grupos acompanharem).
  int _avesUltimo = 0;

  double get _taraG => NumberUtils.parseGrouped(_taraController.text) ?? 0;
  int get _avesPadrao => NumberUtils.parseInt(_avesPadraoController.text) ?? 0;

  _GrupoData _novoGrupo() {
    final g = _GrupoData();
    if (_avesPadrao > 0) g.quantidadeController.text = _avesPadrao.toString();
    return g;
  }

  final _aveController = TextEditingController();
  final _aveFocus = FocusNode();
  String? _aveErro;
  String? _erroSalvar;
  DateTime _data = DateTime.now();

  /// Celular: "Data, idade e tara" recolhido (o caso comum não rola).
  bool _opcoesAbertas = false;

  /// Rolagem da coluna única do celular.
  final _listaCelular = ScrollController();

  // Idade programada da ficha (D115): sugerida pela idade; o usuário troca ou limpa.
  int? _idadeProgramada;
  bool _idadeEditada = false;

  // ── Rascunho (auto-save local) ───────────────────────────────────────
  int? _draftLocalId;
  bool _isDraft = false;
  bool _isSaved = false;
  Timer? _saveTimer;

  /// Um grupo só conta quando tem peso: a quantidade vem preenchida do padrão.
  bool get _temGrupos => _grupos.any((g) => g.pesoG > 0);

  bool get _hasData =>
      _modo == ModoPesagem.porLote ? _temGrupos : _aves.isNotEmpty;

  /// O que falta para poder salvar (botão desativado, em cinza, até lá).
  String? get _dicaSemDados => switch (_modo) {
        ModoPesagem.balanca =>
          'Nada para salvar ainda: toque em "Usar estas leituras" quando a balança tiver leituras, ou pese ave a ave.',
        ModoPesagem.aveAAve when _aves.isEmpty => 'Pese pelo menos uma ave antes de salvar.',
        ModoPesagem.porLote when !_temGrupos => 'Informe pelo menos um grupo de aves.',
        _ => null,
      };

  List<(int, double)> get _gruposValores => [
        for (final g in _grupos)
          if (g.pesoG > 0) (g.quantidade, g.pesoLiquido(_taraG))
      ];

  /// Amostras no formato do provider: peso TOTAL da amostra em g, já sem a
  /// tara.
  List<({int quantidade, double pesoG})> get _amostras =>
      _modo == ModoPesagem.porLote
          ? [
              for (final g in _grupos)
                if (g.pesoG > 0)
                  (quantidade: g.quantidade, pesoG: g.pesoLiquido(_taraG))
            ]
          : [for (final p in _aves) (quantidade: 1, pesoG: p)];

  // ── Ciclo de vida ────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _padraoStore = ref.read(pesagemPadraoStoreProvider);
    _iniciar();
  }

  /// O padrão vem antes do rascunho: o rascunho guarda o peso sem a tara e a
  /// tela mostra o peso na balança (com a tara).
  Future<void> _iniciar() async {
    final padrao = await _padraoStore.ler();
    if (!mounted) return;
    setState(() {
      if (padrao.taraG > 0) {
        _taraController.text =
            NumberUtils.formatGroupedInput(padrao.taraG, maxDecimals: 1);
      }
      if (padrao.avesPorPesagem > 0) {
        _avesPadraoController.text = padrao.avesPorPesagem.toString();
        _avesUltimo = padrao.avesPorPesagem;
        for (final g in _grupos) {
          if (g.quantidadeController.text.isEmpty) {
            g.quantidadeController.text = padrao.avesPorPesagem.toString();
          }
        }
      }
    });
    await _loadDraft();
  }

  /// Tara ou aves por pesagem mudaram: vale para esta e para as próximas.
  void _padraoMudou({bool aves = false}) {
    final avesAgora = _avesPadrao;
    final avesAntes = _avesUltimo;
    _avesUltimo = avesAgora;
    setState(() {
      _erroSalvar = null;
      // Grupos ainda no padrão antigo (ou vazios) acompanham o novo.
      if (aves) {
        for (final g in _grupos) {
          final t = g.quantidadeController.text;
          if (t.isEmpty || NumberUtils.parseInt(t) == avesAntes) {
            g.quantidadeController.text = avesAgora > 0 ? avesAgora.toString() : '';
          }
        }
      }
    });
    _padraoTimer?.cancel();
    _padraoTimer = Timer(const Duration(milliseconds: 400), () {
      _padraoStore.salvar(
          PesagemPadrao(taraG: _taraG, avesPorPesagem: _avesPadrao));
    });
    _scheduleSave();
  }

  @override
  void dispose() {
    _listaCelular.dispose();
    _saveTimer?.cancel();
    if (_padraoTimer?.isActive ?? false) {
      _padraoTimer!.cancel();
      _padraoStore.salvar(
          PesagemPadrao(taraG: _taraG, avesPorPesagem: _avesPadrao));
    }
    _taraController.dispose();
    _avesPadraoController.dispose();
    _aveController.dispose();
    _aveFocus.dispose();
    for (final g in _grupos) {
      g.dispose();
    }
    super.dispose();
  }

  // ── Rascunho ─────────────────────────────────────────────────────────

  Future<void> _loadDraft() async {
    final dao = ref.read(pesagensDaoProvider);
    final draft = await dao.getDraft(widget.loteId, DateTime.now());
    if (draft == null || !mounted) return;
    final items = await dao.getItemsByPesagemId(draft.id.toString());
    if (!mounted) return;

    setState(() {
      _draftLocalId = draft.id;
      _isDraft = true;
      _data = draft.data;
      if (items.isEmpty) return;
      // Todas com 1 ave: era ave a ave; senão, por lote.
      if (items.every((i) => i.quantidade == 1)) {
        _modo = ModoPesagem.aveAAve;
        _aves
          ..clear()
          ..addAll([for (final i in items) if (i.peso > 0) i.peso]);
      } else {
        _modo = ModoPesagem.porLote;
        for (final g in _grupos) {
          g.dispose();
        }
        _grupos
          ..clear()
          ..addAll([
            for (final i in items)
              _GrupoData()
                ..quantidadeController.text =
                    i.quantidade > 0 ? i.quantidade.toString() : ''
                // O rascunho guarda o peso sem a tara; o campo é o da balança.
                ..pesoController.text = i.peso > 0
                    ? NumberUtils.formatGroupedInput(i.peso + _taraG, maxDecimals: 1)
                    : '',
          ]);
      }
    });
  }

  void _scheduleSave() {
    if (_isSaved) setState(() => _isSaved = false);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _saveToLocalDb);
  }

  Future<void> _saveToLocalDb() async {
    if (!mounted) return;
    final dao = ref.read(pesagensDaoProvider);

    // Sem dados: o rascunho antigo deixa de valer.
    if (!_hasData) {
      final id = _draftLocalId;
      if (id != null) {
        await dao.deleteDraftWithItems(id);
        _draftLocalId = null;
        if (mounted) setState(() => _isDraft = false);
      }
      return;
    }

    final now = DateTime.now();
    final dateOnly = DateTime(_data.year, _data.month, _data.day);
    final amostras = _amostras;
    final totalQtd = amostras.fold<int>(0, (s, a) => s + a.quantidade);
    final totalPeso = amostras.fold<double>(0, (s, a) => s + a.pesoG);
    final pesoMedio = totalQtd > 0 ? totalPeso / totalQtd : 0.0;

    if (_draftLocalId != null) {
      await dao.updateById(
        _draftLocalId!,
        PesagensCompanion(
          loteId: Value(widget.loteId),
          data: Value(dateOnly),
          quantidadeTotal: Value(totalQtd),
          pesoTotal: Value(totalPeso),
          pesoMedio: Value(pesoMedio),
          updatedAt: Value(now),
        ),
      );
      await dao.deleteItemsByPesagemId(_draftLocalId.toString());
    } else {
      _draftLocalId = await dao.insertRow(
        PesagensCompanion.insert(
          loteId: widget.loteId,
          data: dateOnly,
          quantidadeTotal: totalQtd,
          pesoTotal: totalPeso,
          pesoMedio: pesoMedio,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    for (final a in amostras) {
      await dao.insertItem(
        PesagemItemsCompanion.insert(
          pesagemId: _draftLocalId.toString(),
          quantidade: a.quantidade,
          peso: a.pesoG,
          pesoMedio: a.quantidade > 0 ? a.pesoG / a.quantidade : 0.0,
          createdAt: now,
        ),
      );
    }

    if (mounted) setState(() => _isSaved = true);
  }

  // ── Modo ─────────────────────────────────────────────────────────────

  String _descricaoDados() {
    if (_modo == ModoPesagem.porLote) {
      final n = _grupos.where((g) => g.pesoG > 0).length;
      return n == 1 ? 'O grupo informado será descartado.' : 'Os $n grupos informados serão descartados.';
    }
    final n = _aves.length;
    return n == 1
        ? 'A ave pesada será descartada.'
        : 'As ${NumberUtils.formatInt(n)} aves pesadas serão descartadas.';
  }

  Future<void> _trocarModo(ModoPesagem novo) async {
    if (novo == _modo) return;
    if (_hasData) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('pesagem_trocar_modo_dialogo'),
          title: Text('Trocar para "${novo.rotulo}"?'),
          content: Text(
              '${_descricaoDados()} A pesagem é feita em um modo por vez.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Continuar em "${_modo.rotulo}"'),
            ),
            FilledButton(
              key: const Key('pesagem_trocar_modo_confirmar'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Trocar e descartar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _aves.clear();
      for (final g in _grupos) {
        g.dispose();
      }
      _grupos
        ..clear()
        ..add(_novoGrupo());
      _aveController.clear();
      _aveErro = null;
      _erroSalvar = null;
      _modo = novo;
      _avesConfira = {};
      _leituraFoto = null;
      _padraoLidoFoto = false;
      _dataLidaFoto = false;
    });
    _scheduleSave();
    // Celular: o seletor fica abaixo da entrada; ao trocar, volta ao topo
    // para a entrada do novo modo aparecer (ave a ave já com o cursor).
    if (_listaCelular.hasClients) {
      _listaCelular.jumpTo(0);
    }
    if (novo == ModoPesagem.aveAAve) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aveFocus.requestFocus();
      });
    }
  }

  // ── Ave a ave ────────────────────────────────────────────────────────

  String? _validarPesoAve(double? peso) {
    if (peso == null || peso <= 0) {
      return 'Informe o peso da ave em gramas, ex.: 2350 ou 2350,5';
    }
    if (peso < _pesoMinimoG || peso > _pesoMaximoG) {
      return 'Peso fora do esperado. Digite em gramas (ex.: 2350), não em kg.';
    }
    return null;
  }

  /// Entrada rápida (D24): digita o peso em gramas e toca em "Adicionar"
  /// (ou Enter); o campo limpa e o foco volta para a próxima ave.
  void _addAveRapida() {
    final peso = NumberUtils.parseDecimal(_aveController.text);
    final erro = _validarPesoAve(peso);
    if (erro != null) {
      setState(() => _aveErro = erro);
      _manterFocoNaAve();
      return;
    }
    setState(() {
      _aveErro = null;
      _erroSalvar = null;
      _aves.add(peso!);
      _aveController.clear();
    });
    _manterFocoNaAve();
    _scheduleSave();
  }

  /// Devolve o foco ao campo de peso agora e de novo após o rebuild (a lista
  /// e o painel crescem e não podem roubar o foco).
  void _manterFocoNaAve() {
    _aveFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_aveFocus.hasFocus && _modo == ModoPesagem.aveAAve) {
        _aveFocus.requestFocus();
      }
    });
  }

  void _desfazerUltima() {
    if (_aves.isEmpty) return;
    setState(() {
      _aves.removeLast();
      _avesConfira = {for (final j in _avesConfira) if (j < _aves.length) j};
    });
    _scheduleSave();
  }

  void _removerAve(int index) {
    setState(() {
      _aves.removeAt(index);
      _avesConfira = {
        for (final j in _avesConfira)
          if (j < index) j else if (j > index) j - 1,
      };
    });
    _scheduleSave();
  }

  Future<void> _editarAve(int index) async {
    final novo = await showDialog<double>(
      context: context,
      builder: (_) => _EditarAveDialog(
        posicao: index + 1,
        pesoG: _aves[index],
        validar: _validarPesoAve,
      ),
    );
    if (novo == null || !mounted) return;
    setState(() {
      _aves[index] = novo;
      _avesConfira = {..._avesConfira}..remove(index);
    });
    _scheduleSave();
  }

  /// Balança: cada leitura vira uma ave e a pesagem segue como ave a ave.
  void _usarLeiturasBalanca(List<double> pesos) {
    final validos = [
      for (final p in pesos)
        if (p >= _pesoMinimoG && p <= _pesoMaximoG) p
    ];
    final descartadas = pesos.length - validos.length;
    setState(() {
      _modo = ModoPesagem.aveAAve;
      _aves
        ..clear()
        ..addAll(validos);
      _avesConfira = {};
      _erroSalvar = null;
    });
    _scheduleSave();
    final n = validos.length;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(
        '${NumberUtils.formatInt(n)} ${n == 1 ? 'leitura da balança entrou' : 'leituras da balança entraram'} como aves. '
        '${descartadas > 0 ? '${NumberUtils.formatInt(descartadas)} fora de 20 g a 8 kg ficaram de fora. ' : ''}'
        'Confira e salve.',
      ),
    ));
  }

  // ── Por lote ─────────────────────────────────────────────────────────

  void _addGrupo() {
    setState(() => _grupos.add(_novoGrupo()));
    _scheduleSave();
  }

  void _removerGrupo(int index) {
    setState(() {
      _grupos[index].dispose();
      _grupos.removeAt(index);
      if (_grupos.isEmpty) _grupos.add(_novoGrupo());
    });
    _scheduleSave();
  }

  // ── Preencher com foto (D144) ────────────────────────────────────────

  LeituraDoFormulario? _leituraFoto;

  /// Aves (ave a ave) que a IA leu com dúvida, pelo índice em [_aves].
  Set<int> _avesConfira = {};

  /// A tara ou as aves por pesagem vieram escritas na folha.
  bool _padraoLidoFoto = false;
  bool _dataLidaFoto = false;
  String _resumoFoto = '';
  String? _outrosFoto;

  /// Uma folha costuma ter muitas pesagens: todas entram na lista (cada
  /// caixa vira um grupo; cada ave avulsa, uma ave). A tara e as aves por
  /// pesagem atuais ficam, a não ser que a folha traga outras.
  Future<void> _preencherComFoto() async {
    final l = await lerFotoParaFormulario(context, ref,
        loteId: widget.loteId, tipo: TipoDocumento.pesagem, dataIso: dataIso(_data));
    if (l == null || !mounted) return;
    final p = l.leitura.pesagem;
    if (!p.temDados) return;
    if (_hasData) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('pesagem_foto_substituir'),
          title: const Text('Usar as pesagens da foto?'),
          content: Text('${_descricaoDados()} No lugar, entram as pesagens lidas da foto.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Manter o que digitei')),
            FilledButton(
              key: const Key('pesagem_foto_substituir_confirmar'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Usar a foto'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final data = dataDaFoto(p.data);
    final padraoLido = p.grupos.isNotEmpty && (p.taraG > 0 || p.avesPorGrupo > 0);
    setState(() {
      _leituraFoto = l;
      _erroSalvar = null;
      _dataLidaFoto = data != null;
      if (data != null) _data = data;
      for (final g in _grupos) {
        g.dispose();
      }
      _grupos.clear();
      _aves.clear();
      _avesConfira = {};
      _aveController.clear();
      _aveErro = null;
      _padraoLidoFoto = padraoLido;
      if (p.grupos.isNotEmpty) {
        _modo = ModoPesagem.porLote;
        if (p.taraG > 0) {
          _taraController.text = NumberUtils.formatGroupedInput(p.taraG, maxDecimals: 1);
        }
        if (p.avesPorGrupo > 0) {
          _avesPadraoController.text = '${p.avesPorGrupo}';
          _avesUltimo = p.avesPorGrupo;
        }
        for (final g in p.grupos) {
          final q = g.quantidade > 0 ? g.quantidade : _avesPadrao;
          // O campo é o peso na balança: o escrito na folha ou, se a folha
          // só traz a média, a média vezes as aves mais a tara.
          final peso = g.pesoTotalG > 0 ? g.pesoTotalG : (q > 0 ? g.pesoMedioG * q + _taraG : 0.0);
          _grupos.add(_GrupoData()
            ..quantidadeController.text = q > 0 ? '$q' : ''
            ..pesoController.text = peso > 0 ? NumberUtils.formatGroupedInput(peso, maxDecimals: 1) : ''
            ..lidoFoto = true
            ..confiraFoto = g.confira || q == 0 || peso <= 0);
        }
        final n = p.grupos.length;
        _resumoFoto = n == 1 ? '1 pesagem lida.' : '${NumberUtils.formatInt(n)} pesagens lidas.';
        final avulsas = p.pesosG.length;
        _outrosFoto = avulsas == 0
            ? null
            : 'A foto também tem ${NumberUtils.formatInt(avulsas)} '
                '${avulsas == 1 ? 'peso de ave avulsa' : 'pesos de aves avulsas'}.';
      } else {
        _modo = ModoPesagem.aveAAve;
        _grupos.add(_novoGrupo());
        _aves.addAll(p.pesosG);
        _avesConfira = {for (final i in p.pesosConfira) if (i >= 0 && i < p.pesosG.length) i};
        final n = p.pesosG.length;
        _resumoFoto = n == 1 ? '1 pesagem lida (ave a ave).' : '${NumberUtils.formatInt(n)} pesagens lidas (ave a ave).';
        _outrosFoto = null;
      }
    });
    if (padraoLido) {
      _padraoTimer?.cancel();
      _padraoStore.salvar(PesagemPadrao(taraG: _taraG, avesPorPesagem: _avesPadrao));
    }
    if (_listaCelular.hasClients) _listaCelular.jumpTo(0);
    _scheduleSave();
  }

  /// Quantos valores lidos pedem conferência.
  int get _duvidasFoto => _modo == ModoPesagem.porLote
      ? _grupos.where((g) => g.lidoFoto && g.confiraFoto).length
      : _avesConfira.length;

  List<Widget> _blocoFoto(bool somenteLeitura) => [
        if (!somenteLeitura) BotaoPreencherComFoto(onPressed: _preencherComFoto),
        if (_leituraFoto != null) ...[
          AvisoFotoPreenchida(
            lido: _resumoFoto,
            duvidas: _duvidasFoto,
            outros: _outrosFoto,
            onVerTodos: () => abrirFotoCompleta(context, widget.loteId, _leituraFoto!),
            onFechar: () => setState(() => _leituraFoto = null),
          ),
          const SizedBox(height: GranjexEspaco.md),
        ],
      ];

  // ── Salvar ───────────────────────────────────────────────────────────

  String _perfil(Lote? lote) => perfilPesagemDoLote(
        informado: lote?.perfilPesagem,
        dataAlojamento: lote?.dataAlojamento,
        dataPrevistaAbate: lote?.dataPrevistaAbate,
      );

  /// A escolhida pelo usuário ou a sugerida pela idade do lote na data,
  /// preferindo as idades ainda não pesadas (D115).
  int? _idadeProgramadaEfetiva(Lote? lote) {
    if (_idadeEditada) return _idadeProgramada;
    final idade = ContextoPadrao.de(lote, _data).idadeDias;
    final usadas = {
      for (final p in ref.read(pesagensProvider(widget.loteId)).pesagens)
        if (p.idadeProgramada != null) p.idadeProgramada!,
    };
    return sugerirIdadeProgramada(_perfil(lote), idade, usadas: usadas);
  }

  Future<void> _submit() async {
    if (_modo == ModoPesagem.balanca) {
      setState(() => _erroSalvar =
          'Nada para salvar ainda: toque em "Usar estas leituras" quando a balança tiver leituras, ou pese ave a ave.');
      return;
    }
    if (_modo == ModoPesagem.aveAAve && _aves.isEmpty) {
      setState(() => _erroSalvar = 'Pese pelo menos uma ave antes de salvar.');
      _aveFocus.requestFocus();
      return;
    }
    if (!(_formKey.currentState?.validate() ?? true)) return;
    if (_modo == ModoPesagem.porLote && !_temGrupos) {
      setState(() => _erroSalvar = 'Informe pelo menos um grupo de aves.');
      return;
    }
    setState(() => _erroSalvar = null);

    final dataFormatted =
        '${_data.year}-${_data.month.toString().padLeft(2, '0')}-${_data.day.toString().padLeft(2, '0')}';
    final amostras = _amostras;
    final items = [
      for (final a in amostras)
        {'quantidade': a.quantidade, 'peso_g': a.pesoG.round()}
    ];

    final success = await ref
        .read(pesagensProvider(widget.loteId).notifier)
        .criar(data: dataFormatted, items: items, idadeProgramada: _idadeProgramadaEfetiva(
            ref.read(loteDetailProvider(widget.loteId)).lote ?? ref.read(loteLocalProvider(widget.loteId)).valueOrNull));

    if (success && mounted) {
      if (_draftLocalId != null) {
        await ref.read(pesagensDaoProvider).deleteDraftWithItems(_draftLocalId!);
        _draftLocalId = null;
      }
      if (!mounted) return;
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();

      final message = ref.read(pesagensProvider(widget.loteId)).successMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: GranjexCores.branco, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(message ?? 'Pesagem registrada.')),
            ],
          ),
          backgroundColor: GranjexCores.verdeCampo,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );

      // Oferecer o resumo pelo WhatsApp (se configurado).
      final whatsappPhone = ref.read(whatsappConfigProvider).phone;
      if (whatsappPhone.isNotEmpty && mounted) {
        final lote = loteParaContexto(ref, widget.loteId);
        final galpaoNome = (lote?.galpaoNome ?? '').isEmpty ? 'Galpão' : lote!.galpaoNome!;
        final dataDisplay =
            '${_data.day.toString().padLeft(2, '0')}/${_data.month.toString().padLeft(2, '0')}/${_data.year}';
        final totalAves = amostras.fold<int>(0, (s, a) => s + a.quantidade);
        final totalPeso = amostras.fold<double>(0, (s, a) => s + a.pesoG);
        final pesoMedio = totalAves > 0 ? totalPeso / totalAves : 0.0;

        final shouldShare = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Enviar pelo WhatsApp?'),
            content: const Text('Quer mandar o resumo da pesagem para o integrador?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Agora não'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.chat, size: 18),
                label: const Text('Enviar'),
              ),
            ],
          ),
        );

        if (shouldShare == true && mounted) {
          final sent = await WhatsAppUtils.compartilhar(
            phone: whatsappPhone,
            message: WhatsAppUtils.formatarPesagem(
              galpaoNome: galpaoNome,
              data: dataDisplay,
              numAmostras: amostras.length,
              pesoMedio: pesoMedio,
              totalAves: totalAves,
            ),
          );
          if (!sent && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Não foi possível abrir o WhatsApp.'),
                backgroundColor: GranjexCores.ambarQueimado,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }

      if (mounted) context.pop();
    } else if (mounted) {
      final error = ref.read(pesagensProvider(widget.loteId)).errorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: GranjexCores.branco, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(error ?? 'Não foi possível salvar a pesagem.')),
            ],
          ),
          backgroundColor: GranjexCores.erro,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Tentar de novo',
            textColor: GranjexCores.branco,
            onPressed: _submit,
          ),
        ),
      );
    }
  }

  // ── Construção ───────────────────────────────────────────────────────

  static const _dica = DicaPrimeiraVez(
    marca: MarcaPrimeiroUso.dicaPesagem,
    texto: 'Pese um grupo de aves, digite o peso e quantas são. Depois, toque em Salvar pesagem.',
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pesagensProvider(widget.loteId));
    final somenteLeitura = ModoLeitura.of(context);
    final lote = loteParaContexto(ref, widget.loteId);
    final ctx = ContextoPadrao.de(lote, _data);
    final resumo = _modo == ModoPesagem.porLote
        ? ResumoPesagem.grupos(_gruposValores, padraoG: ctx.padraoG)
        : ResumoPesagem.aveAAve(_aves, padraoG: ctx.padraoG);
    final semCurva = lote != null && ctx.curva == null;

    Widget painel({required bool compacto}) => PesagemPainel(
          resumo: _modo == ModoPesagem.balanca ? ResumoPesagem.vazio : resumo,
          pesosAves: _modo == ModoPesagem.aveAAve ? _aves : const [],
          aveAAve: _modo != ModoPesagem.porLote,
          compacto: compacto,
          semCurva: semCurva,
        );

    final cabecalho = LoteContextoHeader(loteId: widget.loteId, data: _data);

    final campoData = DestaqueFoto(
      campo: 'pesagem_data',
      ativo: _dataLidaFoto,
      child: DatePickerField(
        key: const Key('pesagem_data'),
        label: 'Data da pesagem',
        value: _data,
        required: true,
        disabled: somenteLeitura,
        maximumDate: DateTime.now(),
        onChange: (date) {
          setState(() => _data = date);
          _scheduleSave();
        },
      ),
    );
    final idadeProgramada = _SeletorIdadeProgramada(
        perfil: _perfil(lote),
        selecionada: _idadeProgramadaEfetiva(lote),
        sugerida: !_idadeEditada,
        habilitado: !somenteLeitura,
        onChanged: (v) => setState(() {
          _idadeProgramada = v;
          _idadeEditada = true;
        }),
      );
    final seletorModo = _SeletorModo(
      modo: _modo,
      habilitado: !somenteLeitura,
      onChanged: _trocarModo,
    );

    final entrada = <Widget>[
      ..._blocoFoto(somenteLeitura),
      if (!somenteLeitura) _dica,
      if (somenteLeitura) ...[
        const _AvisoSomenteLeitura(),
        const SizedBox(height: GranjexEspaco.md),
      ],
      campoData,
      const SizedBox(height: GranjexEspaco.lg),
      idadeProgramada,
      const SizedBox(height: GranjexEspaco.lg),
      seletorModo,
    ];

    return LayoutBuilder(builder: (context, c) {
      final largo = c.maxWidth >= kLarguraDuasColunas;
      final conteudoModo = _conteudoModo(
        largo: largo,
        somenteLeitura: somenteLeitura,
        painelCompacto: painel(compacto: true),
        lote: lote,
        padraoG: ctx.padraoG,
        comPadrao: largo,
      );
      final rodape = _Rodape(
        salvando: state.isSaving,
        habilitado: !somenteLeitura,
        dica: somenteLeitura ? null : _dicaSemDados,
        rotulo: _rotuloSalvar(resumo),
        erro: _erroSalvar,
        rascunho: _isDraft,
        salvoNoAparelho: _isSaved,
        onSalvar: _submit,
      );

      if (!largo) {
        return Column(
          children: [
            Expanded(
              child: Form(
                key: _formKey,
                // Celular: o peso primeiro (focado), o modo logo abaixo e
                // data, idade da ficha e tara recolhidas. Zero rolagem no
                // caso comum (um grupo, por lote).
                child: ListView(
                  key: const Key('pesagem_lista'),
                  controller: _listaCelular,
                  padding: const EdgeInsets.fromLTRB(
                      GranjexEspaco.lg, GranjexEspaco.md, GranjexEspaco.lg, GranjexEspaco.xl),
                  children: [
                    LoteContextoHeader(loteId: widget.loteId, data: _data, compacto: true),
                    const SizedBox(height: GranjexEspaco.md),
                    ..._blocoFoto(somenteLeitura),
                    if (somenteLeitura) ...[
                      const _AvisoSomenteLeitura(),
                      const SizedBox(height: GranjexEspaco.md),
                    ],
                    ...conteudoModo,
                    // Dica abaixo do 1º grupo: o campo focado não sai do lugar.
                    if (!somenteLeitura) ...[const SizedBox(height: GranjexEspaco.md), _dica],
                    const SizedBox(height: GranjexEspaco.lg),
                    seletorModo,
                    const SizedBox(height: GranjexEspaco.lg),
                    SecaoRecolhivel(
                      chave: 'pesagem_opcoes',
                      titulo: _modo == ModoPesagem.porLote ? 'Data, tara e pesagem da ficha' : 'Data e pesagem da ficha',
                      resumo: _resumoOpcoes(lote),
                      aberta: _opcoesAbertas,
                      onAlternar: () => setState(() => _opcoesAbertas = !_opcoesAbertas),
                      filhos: [
                        campoData,
                        const SizedBox(height: GranjexEspaco.lg),
                        idadeProgramada,
                        if (_modo == ModoPesagem.porLote) ...[
                          const SizedBox(height: GranjexEspaco.lg),
                          _padraoPorLote(somenteLeitura),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            rodape,
          ],
        );
      }

      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(GranjexEspaco.xl, GranjexEspaco.xl,
                GranjexEspaco.xl, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cabecalho,
                const SizedBox(height: GranjexEspaco.sm),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Form(
                          key: _formKey,
                          child: ListView(
                            // topo com folga: o rótulo flutuante do 1º campo não fica cortado
                            padding: const EdgeInsets.only(top: GranjexEspaco.sm, bottom: GranjexEspaco.xl),
                            children: [...entrada, const SizedBox(height: GranjexEspaco.lg), ...conteudoModo],
                          ),
                        ),
                      ),
                      const SizedBox(width: GranjexEspaco.xl),
                      SizedBox(
                        width: 420,
                        child: Padding(
                          padding: const EdgeInsets.only(top: GranjexEspaco.sm),
                          child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Na balança não há o que resumir antes de usar as leituras
                            // (o cartão da balança, à esquerda, explica o caminho).
                            if (_modo != ModoPesagem.balanca) ...[
                              Flexible(
                                child: SingleChildScrollView(
                                  child: painel(compacto: false),
                                ),
                              ),
                              const SizedBox(height: GranjexEspaco.md),
                            ],
                            rodape,
                            const SizedBox(height: GranjexEspaco.xl),
                          ],
                        ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  /// O que vale em "Data, idade da ficha e tara", sem precisar abrir.
  String _resumoOpcoes(Lote? lote) {
    final hoje = DateTime.now();
    final ehHoje = _data.year == hoje.year && _data.month == hoje.month && _data.day == hoje.day;
    final idade = _idadeProgramadaEfetiva(lote);
    return [
      ehHoje ? 'Hoje' : '${_data.day.toString().padLeft(2, '0')}/${_data.month.toString().padLeft(2, '0')}',
      idade == null ? 'fora do plano da ficha' : 'conta como pesagem dos $idade dias',
      if (_modo == ModoPesagem.porLote) _taraG > 0 ? 'tara ${NumberUtils.formatInt(_taraG)} g' : 'sem tara',
      if (_modo == ModoPesagem.porLote && _avesPadrao > 0) '$_avesPadrao aves por grupo',
    ].join(' · ');
  }

  Widget _padraoPorLote(bool somenteLeitura) => DestaqueFoto(
        campo: 'pesagem_padrao',
        ativo: _padraoLidoFoto,
        child: _PadraoPorLote(
          taraController: _taraController,
          avesController: _avesPadraoController,
          habilitado: !somenteLeitura,
          onTaraChanged: () => _padraoMudou(),
          onAvesChanged: () => _padraoMudou(aves: true),
        ),
      );

  String _rotuloSalvar(ResumoPesagem r) {
    if (_modo == ModoPesagem.balanca || !r.temDados) return 'Salvar pesagem';
    final n = NumberUtils.formatInt(r.aves);
    return 'Salvar pesagem · $n ${r.aves == 1 ? 'ave' : 'aves'}';
  }

  List<Widget> _conteudoModo({
    required bool largo,
    required bool somenteLeitura,
    required Widget painelCompacto,
    required Lote? lote,
    double? padraoG,
    bool comPadrao = true,
  }) {
    switch (_modo) {
      case ModoPesagem.aveAAve:
        return [
          _entradaAveAAve(somenteLeitura, padraoG: padraoG),
          if (!largo) ...[
            const SizedBox(height: GranjexEspaco.md),
            painelCompacto,
          ],
          const SizedBox(height: GranjexEspaco.lg),
          _listaAves(somenteLeitura),
        ];
      case ModoPesagem.porLote:
        return [
          if (comPadrao) ...[
            _padraoPorLote(somenteLeitura),
            const SizedBox(height: GranjexEspaco.md),
          ],
          for (var i = 0; i < _grupos.length; i++)
            DestaqueFoto(
              key: ObjectKey(_grupos[i]),
              campo: 'pesagem_grupo_$i',
              ativo: _grupos[i].lidoFoto,
              confira: _grupos[i].confiraFoto,
              rotuloLido: false,
              child: _GrupoWidget(
              index: i,
              grupo: _grupos[i],
              taraG: _taraG,
              canRemove: _grupos.length > 1,
              habilitado: !somenteLeitura,
              // Abre pronto para digitar o peso do primeiro grupo.
              autofocusPeso: i == 0 && !somenteLeitura && _grupos.length == 1 && _grupos[0].pesoG == 0,
              onRemove: () => _removerGrupo(i),
              onChanged: () {
                setState(() => _erroSalvar = null);
                _scheduleSave();
              },
            )),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('pesagem_adicionar_grupo'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
              onPressed: somenteLeitura ? null : _addGrupo,
              icon: const Icon(Icons.add),
              label: const Text('Adicionar grupo'),
            ),
          ),
          // No celular o resumo vem depois dos grupos (o peso fica no topo) e
          // só quando há peso: vazio, o rodapé já diz o que falta.
          if (!largo && _temGrupos) ...[
            const SizedBox(height: GranjexEspaco.md),
            painelCompacto,
          ],
        ];
      case ModoPesagem.balanca:
        return [
          _SecaoBalanca(
            loteId: widget.loteId,
            galpaoId: lote?.galpaoId,
            dia: _data,
            habilitado: !somenteLeitura,
            onUsar: _usarLeiturasBalanca,
            onPesarAveAAve: () => _trocarModo(ModoPesagem.aveAAve),
          ),
        ];
    }
  }

  Widget _entradaAveAAve(bool somenteLeitura, {double? padraoG}) {
    final theme = Theme.of(context);
    final estiloPeso = theme.textTheme.displayMedium?.copyWith(
      fontSize: 44,
      color: theme.colorScheme.onSurface,
      height: 1.1,
    );
    return Container(
      key: const Key('pesagem_entrada_rapida'),
      padding: const EdgeInsets.all(GranjexEspaco.lg),
      decoration: BoxDecoration(
        color: GranjexCores.verdeBroto,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('pesagem_ave_peso'),
                  controller: _aveController,
                  focusNode: _aveFocus,
                  enabled: !somenteLeitura,
                  keyboardType: NumericInput.decimalKeyboard,
                  inputFormatters: NumericInput.decimal(decimalDigits: 1),
                  textInputAction: TextInputAction.done,
                  // Com onEditingComplete definido o Enter/"OK" não tira o
                  // foco do campo: a próxima ave é digitada na hora.
                  onEditingComplete: _addAveRapida,
                  style: estiloPeso,
                  decoration: InputDecoration(
                    labelText: 'Peso da ave (g)',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    // Exemplo perto do peso esperado para a idade, em letra
                    // menor: não pode parecer um valor já digitado.
                    hintText: padraoG != null
                        ? 'ex.: ${((padraoG / 10).round() * 10)}'
                        : 'ex.: 2350',
                    hintStyle: theme.textTheme.headlineSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7)),
                    suffixText: 'g',
                    suffixStyle: theme.textTheme.headlineSmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    filled: true,
                    fillColor: theme.colorScheme.surface,
                    contentPadding: const EdgeInsets.fromLTRB(16, 18, 12, 12),
                  ),
                ),
              ),
              const SizedBox(width: GranjexEspaco.sm),
              Semantics(
                button: true,
                label: 'Adicionar ave',
                excludeSemantics: true,
                child: SizedBox(
                  height: 80,
                  width: 112,
                  child: FilledButton(
                    key: const Key('pesagem_ave_adicionar'),
                    onPressed: somenteLeitura ? null : _addAveRapida,
                    // O tema dos botões tem largura infinita: dentro de um Row
                    // precisa de largura própria.
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(96, 64),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 28),
                        FittedBox(fit: BoxFit.scaleDown, child: Text('Adicionar')),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_aveErro != null) ...[
            const SizedBox(height: GranjexEspaco.sm),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(GranjexEstado.critico.icone, size: 20, color: GranjexCores.erro),
                  const SizedBox(width: GranjexEspaco.xs),
                  Expanded(
                    child: Text(
                      _aveErro!,
                      key: const Key('pesagem_ave_erro'),
                      style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.erro),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_aves.isNotEmpty) ...[
            // Retorno logo abaixo do campo: com o teclado aberto o painel
            // fica escondido; aqui a pessoa confere a ave que acabou de pesar.
            const SizedBox(height: GranjexEspaco.xs),
            Semantics(
              liveRegion: true,
              child: Text.rich(
                key: const Key('pesagem_ultima_ave'),
                TextSpan(children: [
                  TextSpan(text: 'Ave ${_aves.length}: '),
                  TextSpan(
                    text: '${NumberUtils.formatInt(_aves.last)} g',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: ' · média '
                        '${NumberUtils.formatInt(_aves.reduce((a, b) => a + b) / _aves.length)} g',
                  ),
                ]),
                style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.verdeMata),
              ),
            ),
          ] else ...[
            const SizedBox(height: GranjexEspaco.xs),
            Text('Peso em gramas. Toque em Adicionar ou use o Enter.',
                style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }

  Widget _listaAves(bool somenteLeitura) {
    final theme = Theme.of(context);
    final n = _aves.length;
    final media = n == 0 ? 0.0 : _aves.reduce((a, b) => a + b) / n;
    final resumo = n == 0
        ? 'Nenhuma ave pesada'
        : '${NumberUtils.formatInt(n)} ${n == 1 ? 'ave pesada' : 'aves pesadas'} · média ${NumberUtils.formatDecimal(media, 0)} g';
    FaixaAve faixa(double p) {
      if (n < 2) return FaixaAve.dentro;
      if (p < media * 0.9) return FaixaAve.abaixo;
      if (p > media * 1.1) return FaixaAve.acima;
      return FaixaAve.dentro;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(resumo,
                    key: const Key('pesagem_ave_resumo'),
                    style: theme.textTheme.titleMedium),
              ),
            ),
            if (n > 0)
              TextButton.icon(
                key: const Key('pesagem_ave_desfazer'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: somenteLeitura ? null : _desfazerUltima,
                icon: const Icon(Icons.undo),
                label: const Text('Desfazer última'),
              ),
          ],
        ),
        if (n > 0) ...[
          const SizedBox(height: GranjexEspaco.sm),
          Wrap(
            spacing: GranjexEspaco.sm,
            runSpacing: GranjexEspaco.sm,
            children: [
              // Mais recente primeiro: a ave que acabou de entrar fica à vista.
              for (var i = n - 1; i >= 0; i--)
                DestaqueFoto(
                  key: ValueKey('ave_$i'),
                  campo: 'pesagem_ave_$i',
                  ativo: _avesConfira.contains(i),
                  confira: true,
                  compacto: true,
                  child: AveRapidaTile(
                  posicao: i + 1,
                  pesoG: _aves[i],
                  faixa: faixa(_aves[i]),
                  habilitado: !somenteLeitura,
                  onEdit: () => _editarAve(i),
                  onRemove: () => _removerAve(i),
                )),
            ],
          ),
          if (n >= 2) ...[
            const SizedBox(height: GranjexEspaco.sm),
            Text('Setas: aves fora da faixa de uniformidade (±10% da média). Toque no peso para corrigir.',
                style: theme.textTheme.bodySmall),
          ],
        ],
      ],
    );
  }
}

// ── Correção de uma ave ─────────────────────────────────────────────────

class _EditarAveDialog extends StatefulWidget {
  const _EditarAveDialog({
    required this.posicao,
    required this.pesoG,
    required this.validar,
  });

  final int posicao;
  final double pesoG;
  final String? Function(double?) validar;

  @override
  State<_EditarAveDialog> createState() => _EditarAveDialogState();
}

class _EditarAveDialogState extends State<_EditarAveDialog> {
  late final _controller = TextEditingController(
      text: NumberUtils.formatInput(widget.pesoG, maxDecimals: 1));
  String? _erro;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirmar() {
    final p = NumberUtils.parseDecimal(_controller.text);
    final e = widget.validar(p);
    if (e != null) {
      setState(() => _erro = e);
      return;
    }
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Corrigir ave ${widget.posicao}'),
      content: TextField(
        key: const Key('pesagem_ave_editar_campo'),
        controller: _controller,
        autofocus: true,
        keyboardType: NumericInput.decimalKeyboard,
        inputFormatters: NumericInput.decimal(decimalDigits: 1),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _confirmar(),
        style: Theme.of(context).textTheme.headlineMedium,
        decoration: InputDecoration(
          labelText: 'Peso da ave (g)',
          suffixText: 'g',
          errorText: _erro,
          errorMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('pesagem_ave_editar_salvar'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _confirmar,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

// ── Seletor de modo ─────────────────────────────────────────────────────

/// Idade programada da ficha (D115): as idades do plano do perfil, com a
/// sugerida pela idade do lote já marcada; "Fora do plano" limpa.
class _SeletorIdadeProgramada extends StatelessWidget {
  const _SeletorIdadeProgramada({
    required this.perfil,
    required this.selecionada,
    required this.sugerida,
    required this.habilitado,
    required this.onChanged,
  });

  final String perfil;
  final int? selecionada;
  final bool sugerida;
  final bool habilitado;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plano = kPlanosPesagem[perfil] ?? kPlanosPesagem['pesado']!;
    return Column(
      key: const Key('pesagem_idade_programada'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Idade programada da ficha (perfil $perfil)', style: theme.textTheme.titleSmall),
        Text('A ficha da integradora pede pesagens em idades fixas. Esta pesagem conta como a de:',
            style: theme.textTheme.bodySmall?.copyWith(color: GranjexCores.cinzaTexto)),
        const SizedBox(height: GranjexEspaco.xs),
        Wrap(
          spacing: GranjexEspaco.sm,
          runSpacing: GranjexEspaco.sm,
          children: [
            for (final i in plano)
              ChoiceChip(
                key: Key('idade_programada_$i'),
                label: Text('$i dias'),
                selected: selecionada == i,
                onSelected: habilitado ? (_) => onChanged(i) : null,
              ),
            ChoiceChip(
              key: const Key('idade_programada_nenhuma'),
              label: const Text('Fora do plano'),
              selected: selecionada == null,
              onSelected: habilitado ? (_) => onChanged(null) : null,
            ),
          ],
        ),
        if (sugerida && selecionada != null)
          Padding(
            padding: const EdgeInsets.only(top: GranjexEspaco.xs),
            child: Text('Sugerida pela idade do lote. Toque para trocar.',
                key: const Key('idade_programada_sugerida'),
                style: theme.textTheme.bodySmall?.copyWith(color: GranjexCores.cinzaTexto)),
          ),
      ],
    );
  }
}

class _SeletorModo extends StatelessWidget {
  const _SeletorModo({
    required this.modo,
    required this.habilitado,
    required this.onChanged,
  });

  final ModoPesagem modo;
  final bool habilitado;
  final ValueChanged<ModoPesagem> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Como vai pesar?', style: theme.textTheme.titleMedium),
        const SizedBox(height: GranjexEspaco.sm),
        LayoutBuilder(builder: (context, c) {
          // Ícones só com folga; o rótulo nunca quebra (reduz se preciso).
          final comIcone = c.maxWidth >= 480;
          return SegmentedButton<ModoPesagem>(
            key: const Key('pesagem_modo'),
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              minimumSize: const Size(48, 56),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: theme.textTheme.labelLarge,
            ),
            segments: [
              for (final m in ModoPesagem.values)
                ButtonSegment(
                  value: m,
                  icon: comIcone ? Icon(m.icone, size: 20) : null,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      m.rotulo,
                      key: Key('pesagem_modo_${m.name}'),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                  tooltip: m == ModoPesagem.balanca ? 'Balança automática' : null,
                ),
            ],
            selected: {modo},
            onSelectionChanged:
                habilitado ? (s) => onChanged(s.first) : null,
          );
        }),
        const SizedBox(height: GranjexEspaco.xs),
        Text(modo.ajuda,
            key: const Key('pesagem_modo_ajuda'),
            style: theme.textTheme.bodySmall),
      ],
    );
  }
}

// ── Rodapé (salvar) ─────────────────────────────────────────────────────

class _Rodape extends StatelessWidget {
  const _Rodape({
    required this.salvando,
    required this.habilitado,
    required this.rotulo,
    required this.erro,
    required this.rascunho,
    required this.salvoNoAparelho,
    required this.onSalvar,
    this.dica,
  });

  final bool salvando;
  final bool habilitado;

  /// O que falta para salvar; com dica o botão fica desativado.
  final String? dica;
  final String rotulo;
  final String? erro;
  final bool rascunho;
  final bool salvoNoAparelho;
  final VoidCallback onSalvar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = salvoNoAparelho
        ? 'Rascunho salvo no aparelho'
        : (rascunho ? 'Pesagem de hoje retomada' : null);
    return Material(
      color: theme.colorScheme.surface,
      elevation: 3,
      shadowColor: GranjexCores.tinta.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.sm,
              GranjexEspaco.lg, GranjexEspaco.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (erro != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      children: [
                        Icon(GranjexEstado.atencao.icone,
                            size: 20, color: GranjexEstado.atencao.cor),
                        const SizedBox(width: GranjexEspaco.xs),
                        Expanded(
                          child: Text(erro!,
                              key: const Key('pesagem_salvar_erro'),
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(color: GranjexEstado.atencao.cor)),
                        ),
                      ],
                    ),
                  ),
                )
              else if (dica != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      children: [
                        Icon(Icons.info_outline,
                            size: 20, color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: GranjexEspaco.xs),
                        Expanded(
                          child: Text(dica!,
                              key: const Key('pesagem_salvar_dica'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                  color: GranjexCores.cinzaTexto)),
                        ),
                      ],
                    ),
                  ),
                )
              else if (status != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: GranjexEspaco.xs),
                  child: Row(
                    children: [
                      Icon(
                          salvoNoAparelho
                              ? Icons.save_outlined
                              : Icons.history,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: GranjexEspaco.xs),
                      Expanded(child: Text(status,
                          key: const Key('pesagem_rascunho_status'),
                          style: theme.textTheme.bodySmall)),
                    ],
                  ),
                ),
              // Altura mínima (não fixa): com fonte grande o rótulo quebra.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: FilledButton.icon(
                  key: const Key('pesagem_salvar'),
                  onPressed: (!habilitado || salvando || dica != null) ? null : onSalvar,
                  // Habilitado: verde com texto branco. Desativado: cinza com
                  // texto cinza-escuro (4,9:1), sem parecer clicável.
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 64),
                    backgroundColor: GranjexCores.verdeCampo,
                    foregroundColor: GranjexCores.branco,
                    iconColor: GranjexCores.branco,
                    disabledBackgroundColor: GranjexCores.linha,
                    disabledForegroundColor: GranjexCores.cinzaTexto,
                    disabledIconColor: GranjexCores.cinzaTexto,
                    textStyle: TextStyle(
                      fontSize: theme.textTheme.titleMedium?.fontSize,
                      fontFamily: theme.textTheme.titleMedium?.fontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: salvando
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: GranjexCores.branco),
                        )
                      : const Icon(Icons.check),
                  label: Text(
                    !habilitado
                        ? 'Somente leitura'
                        : (salvando ? 'Salvando…' : rotulo),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvisoSomenteLeitura extends StatelessWidget {
  const _AvisoSomenteLeitura();

  @override
  Widget build(BuildContext context) {
    const e = GranjexEstado.info;
    return Container(
      key: const Key('pesagem_somente_leitura'),
      padding: const EdgeInsets.all(GranjexEspaco.md),
      decoration: BoxDecoration(
        color: e.fundo,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline, color: GranjexCores.info),
          const SizedBox(width: GranjexEspaco.sm),
          Expanded(
            child: Text(
              'Somente leitura: seu acesso não permite registrar pesagens.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Por lote ────────────────────────────────────────────────────────────

class _GrupoData {
  final quantidadeController = TextEditingController();
  final pesoController = TextEditingController();

  /// Veio da foto (D144); [confiraFoto]: a IA teve dúvida ou faltou algo.
  bool lidoFoto = false;
  bool confiraFoto = false;

  int get quantidade => NumberUtils.parseInt(quantidadeController.text) ?? 0;
  /// Peso lido na balança (com a tara, se houver).
  double get pesoG => NumberUtils.parseGrouped(pesoController.text) ?? 0;

  /// Peso só das aves: o da balança menos a tara.
  double pesoLiquido(double taraG) => (pesoG - taraG).clamp(0, double.infinity);

  double mediaG(double taraG) => quantidade > 0 ? pesoLiquido(taraG) / quantidade : 0;

  void dispose() {
    quantidadeController.dispose();
    pesoController.dispose();
  }
}

/// Tara e aves por pesagem: informadas uma vez, valem para as próximas
/// pesagens de qualquer lote, até o produtor trocar.
class _PadraoPorLote extends StatelessWidget {
  const _PadraoPorLote({
    required this.taraController,
    required this.avesController,
    required this.habilitado,
    required this.onTaraChanged,
    required this.onAvesChanged,
  });

  final TextEditingController taraController;
  final TextEditingController avesController;
  final bool habilitado;
  final VoidCallback onTaraChanged;
  final VoidCallback onAvesChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tara = FormFieldWidget(
      key: const Key('pesagem_tara'),
      label: 'Tara (caixa ou gaiola)',
      placeholder: 'Ex.: 1.200',
      keyboardType: NumericInput.decimalKeyboard,
      inputFormatters: NumericInput.grouped(decimalDigits: 1),
      suffix: 'g',
      controller: taraController,
      disabled: !habilitado,
      onChanged: (_) => onTaraChanged(),
      validator: (v) => (v == null || v.trim().isEmpty)
          ? null
          : Validators.decimal(grouped: true, unit: 'g')(v),
    );
    final aves = FormFieldWidget(
      key: const Key('pesagem_aves_padrao'),
      label: 'Aves por pesagem',
      placeholder: 'Ex.: 10',
      keyboardType: NumericInput.integerKeyboard,
      inputFormatters: NumericInput.integer(),
      controller: avesController,
      disabled: !habilitado,
      onChanged: (_) => onAvesChanged(),
      validator: (v) => (v == null || v.trim().isEmpty)
          ? null
          : Validators.integer(max: 1000, unit: 'aves')(v),
    );
    return Container(
      key: const Key('pesagem_padrao'),
      padding: const EdgeInsets.fromLTRB(
          GranjexEspaco.lg, GranjexEspaco.md, GranjexEspaco.lg, GranjexEspaco.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Padrão da pesagem', style: theme.textTheme.titleMedium),
          const SizedBox(height: GranjexEspaco.xs),
          Text(
            'Fica guardado para as próximas pesagens, em qualquer lote. '
            'A tara é descontada do peso de cada grupo.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: GranjexEspaco.md),
          LayoutBuilder(builder: (context, c) {
            if (c.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [tara, const SizedBox(height: GranjexEspaco.md), aves],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tara),
                const SizedBox(width: GranjexEspaco.md),
                Expanded(child: aves),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _GrupoWidget extends StatelessWidget {
  const _GrupoWidget({
    required this.index,
    required this.grupo,
    required this.taraG,
    required this.canRemove,
    required this.habilitado,
    required this.onRemove,
    required this.onChanged,
    this.autofocusPeso = false,
  });

  final int index;
  final _GrupoData grupo;
  final bool autofocusPeso;

  /// Tara descontada do peso da balança (0 = sem tara).
  final double taraG;
  final bool canRemove;
  final bool habilitado;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = grupo.mediaG(taraG);
    return Container(
      margin: const EdgeInsets.only(bottom: GranjexEspaco.md),
      padding: const EdgeInsets.fromLTRB(
          GranjexEspaco.lg, GranjexEspaco.sm, GranjexEspaco.sm, GranjexEspaco.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Wrap: com fonte grande a média desce para a linha de baixo.
              Expanded(
                child: Wrap(
                  spacing: GranjexEspaco.md,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Grupo ${index + 1}', style: theme.textTheme.titleMedium),
                    if (media > 0)
                      Text('Média ${NumberUtils.formatInt(media)} g',
                          key: Key('pesagem_grupo_${index}_media'),
                          style: theme.textTheme.titleSmall
                              ?.copyWith(color: theme.colorScheme.primary)),
                  ],
                ),
              ),
              if (canRemove)
                IconButton(
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  tooltip: 'Remover grupo ${index + 1}',
                  onPressed: habilitado ? onRemove : null,
                  icon: const Icon(Icons.delete_outline),
                  color: GranjexCores.erro,
                )
              else
                const SizedBox(height: 48),
            ],
          ),
          const SizedBox(height: GranjexEspaco.xs),
          Padding(
            padding: const EdgeInsets.only(right: GranjexEspaco.sm),
            // No celular os dois campos ficam um embaixo do outro: lado a
            // lado, "Aves no grupo" e "Peso total do grupo" saíam cortados.
            child: LayoutBuilder(builder: (context, c) {
              final aves = FormFieldWidget(
                    key: Key('pesagem_grupo_${index}_quantidade'),
                    label: 'Aves no grupo',
                    placeholder: 'Ex.: 10',
                    keyboardType: NumericInput.integerKeyboard,
                    inputFormatters: NumericInput.integer(),
                    controller: grupo.quantidadeController,
                    disabled: !habilitado,
                    required: true,
                    onChanged: (_) => onChanged(),
                    validator: Validators.integer(max: 1000, unit: 'aves'),
                  );
              final peso = FormFieldWidget(
                    key: Key('pesagem_grupo_${index}_peso'),
                    label: taraG > 0 ? 'Peso na balança' : 'Peso total do grupo',
                    placeholder: 'Ex.: 23.500',
                    keyboardType: NumericInput.decimalKeyboard,
                    inputFormatters: NumericInput.grouped(decimalDigits: 1),
                    suffix: 'g',
                    helperText: taraG > 0 && grupo.pesoG > taraG
                        ? 'Só as aves: ${NumberUtils.formatInt(grupo.pesoLiquido(taraG))} g'
                        : null,
                    controller: grupo.pesoController,
                    disabled: !habilitado,
                    required: true,
                    autofocus: autofocusPeso,
                    style: theme.textTheme.headlineSmall,
                    onChanged: (_) => onChanged(),
                    validator: (v) {
                      final base = Validators.decimal(grouped: true, unit: 'g')(v);
                      if (base != null) return base;
                      if (taraG > 0 && grupo.pesoG <= taraG) {
                        return 'Menor que a tara (${NumberUtils.formatInt(taraG)} g): confira o peso ou a tara';
                      }
                      final m = grupo.mediaG(taraG);
                      if (grupo.quantidade > 0 && (m < _pesoMinimoG || m > _pesoMaximoG)) {
                        return 'Dá ${NumberUtils.formatInt(m)} g por ave: confira se o peso está em gramas';
                      }
                      return null;
                    },
                  );
              // Celular (ou fonte grande): o peso em cima, que é o que se
              // digita; as aves já vêm do padrão.
              if (c.maxWidth < 420 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [peso, const SizedBox(height: GranjexEspaco.md), aves],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: aves),
                  const SizedBox(width: GranjexEspaco.md),
                  Expanded(flex: 3, child: peso),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

// ── Balança automática ──────────────────────────────────────────────────

class _SecaoBalanca extends ConsumerWidget {
  const _SecaoBalanca({
    required this.loteId,
    required this.galpaoId,
    required this.dia,
    required this.habilitado,
    required this.onUsar,
    required this.onPesarAveAAve,
  });

  final String loteId;
  final String? galpaoId;
  final DateTime dia;
  final bool habilitado;
  final ValueChanged<List<double>> onUsar;
  final VoidCallback onPesarAveAAve;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final g = galpaoId;
    if (g == null || g.isEmpty) {
      return const _CaixaInfo(
        icone: Icons.hourglass_empty,
        titulo: 'Carregando o galpão do lote…',
      );
    }
    final p = (galpaoId: g, dia: DateTime(dia.year, dia.month, dia.day));
    final consulta = ref.watch(leiturasBalancaProvider(p));
    final dataTxt =
        '${dia.day.toString().padLeft(2, '0')}/${dia.month.toString().padLeft(2, '0')}';

    return consulta.when(
      loading: () => const _CaixaInfo(
        icone: Icons.sensors,
        titulo: 'Buscando leituras da balança…',
        carregando: true,
      ),
      error: (_, _) => _CaixaInfo(
        icone: Icons.error_outline,
        titulo: 'Não foi possível carregar as leituras da balança.',
        acao: _botaoTentar(ref, p),
      ),
      data: (r) => switch (r) {
        BalancaSemConexao() => _CaixaInfo(
            icone: Icons.cloud_off,
            titulo: 'Sem conexão',
            texto:
                'As leituras da balança chegam pelo servidor. Tente de novo quando houver sinal, ou pese ave a ave (funciona sem internet).',
            acao: _botaoTentar(ref, p),
          ),
        BalancaErro(:final mensagem) => _CaixaInfo(
            icone: Icons.error_outline,
            titulo: mensagem,
            acao: _botaoTentar(ref, p),
          ),
        BalancaOk(:final leituras) => !leituras.temBalanca
            ? _semBalanca(context, ref)
            : leituras.pesosG.isEmpty
                ? _CaixaInfo(
                    icone: Icons.scale_outlined,
                    titulo: 'A balança não enviou pesagens em $dataTxt',
                    texto: _textoStatus(leituras),
                    acao: _botaoTentar(ref, p),
                  )
                : _comLeituras(theme, leituras, dataTxt),
      },
    );
  }

  Widget _botaoTentar(WidgetRef ref, BalancaDia p) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => ref.invalidate(leiturasBalancaProvider(p)),
        icon: const Icon(Icons.refresh),
        label: const Text('Tentar de novo'),
      );

  String _textoStatus(LeiturasBalanca l) {
    final st = switch (l.status) {
      'online' => 'conectada',
      'offline' => 'sem comunicação',
      _ => 'com estado desconhecido',
    };
    final u = l.ultimaLeituraEm;
    final ult = u == null
        ? ''
        : ' Última leitura em ${u.day.toString().padLeft(2, '0')}/${u.month.toString().padLeft(2, '0')} às ${u.hour.toString().padLeft(2, '0')}:${u.minute.toString().padLeft(2, '0')}.';
    return 'Balança $st.$ult Confira se ela está ligada e com aves passando.';
  }

  Widget _semBalanca(BuildContext context, WidgetRef ref) {
    final papel = ref.watch(papelNoLoteProvider(loteId)).valueOrNull;
    final podeCadastrar = papel != null &&
        papel != kPapelSemAcesso &&
        papelPodeEscrever(papel, NivelEscrita.escrita);
    return _CaixaInfo(
      key: const Key('pesagem_balanca_vazio'),
      icone: Icons.scale_outlined,
      titulo: 'Nenhuma balança automática neste galpão',
      texto:
          'Para pesar sem digitar, ligue a balança de piso (sensor de peso) ao gateway da granja e cadastre-a em Sensores IoT. '
          'Cada ave que sobe na balança vira uma leitura. Enquanto isso, pese ave a ave.',
      acao: Wrap(
        spacing: GranjexEspaco.sm,
        runSpacing: GranjexEspaco.sm,
        children: [
          FilledButton.icon(
            key: const Key('pesagem_balanca_ave_a_ave'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: habilitado ? onPesarAveAAve : null,
            icon: const Icon(Icons.scale_outlined),
            label: const Text('Pesar ave a ave'),
          ),
          if (podeCadastrar)
            OutlinedButton.icon(
              key: const Key('pesagem_balanca_cadastrar'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
              onPressed: () => context.pushNamed(RouteNames.iotConfig),
              icon: const Icon(Icons.settings_input_antenna),
              label: const Text('Abrir Sensores IoT'),
            ),
        ],
      ),
    );
  }

  Widget _comLeituras(ThemeData theme, LeiturasBalanca l, String dataTxt) {
    String hora(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final n = l.pesosG.length;
    final resumo = ResumoPesagem.aveAAve(l.pesosG);
    return Container(
      key: const Key('pesagem_balanca_leituras'),
      padding: const EdgeInsets.all(GranjexEspaco.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${NumberUtils.formatInt(n)} ${n == 1 ? 'leitura' : 'leituras'} da balança em $dataTxt',
            style: theme.textTheme.titleLarge,
          ),
          if (l.horarios.isNotEmpty)
            Text('Das ${hora(l.horarios.first)} às ${hora(l.horarios.last)} · média ${gramas(resumo.mediaG)}',
                style: theme.textTheme.bodyMedium),
          if (l.truncado)
            Text('Mostrando só as primeiras leituras do dia.',
                style: theme.textTheme.bodySmall),
          const SizedBox(height: GranjexEspaco.md),
          if (n >= 2)
            PesagemHistograma(
              pesosG: l.pesosG,
              mediaG: resumo.mediaG,
              altura: 110,
            ),
          const SizedBox(height: GranjexEspaco.md),
          SizedBox(
            height: 64,
            child: FilledButton.icon(
              key: const Key('pesagem_balanca_usar'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 64)),
              onPressed: habilitado ? () => onUsar(l.pesosG) : null,
              icon: const Icon(Icons.playlist_add_check),
              label: const Text('Usar estas leituras'),
            ),
          ),
          const SizedBox(height: GranjexEspaco.xs),
          Text('Cada leitura entra como uma ave na pesagem ave a ave. Você confere antes de salvar.',
              style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _CaixaInfo extends StatelessWidget {
  const _CaixaInfo({
    super.key,
    required this.icone,
    required this.titulo,
    this.texto,
    this.acao,
    this.carregando = false,
  });

  final IconData icone;
  final String titulo;
  final String? texto;
  final Widget? acao;
  final bool carregando;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(GranjexEspaco.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icone, color: theme.colorScheme.primary, size: 28),
              const SizedBox(width: GranjexEspaco.md),
              Expanded(child: Text(titulo, style: theme.textTheme.titleMedium)),
            ],
          ),
          if (carregando) ...[
            const SizedBox(height: GranjexEspaco.md),
            const LinearProgressIndicator(),
          ],
          if (texto != null) ...[
            const SizedBox(height: GranjexEspaco.sm),
            Text(texto!, style: theme.textTheme.bodyMedium),
          ],
          if (acao != null) ...[
            const SizedBox(height: GranjexEspaco.md),
            acao!,
          ],
        ],
      ),
    );
  }
}
