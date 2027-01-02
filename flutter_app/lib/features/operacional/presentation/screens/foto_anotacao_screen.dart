import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/lote_detail/domain/assistencia_tecnica.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/racao.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/lote_detail_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/mortalidade_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagens_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/racao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/lote_contexto_header.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/pesagem_painel.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/registro_form_layout.dart' show dataIso;
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../domain/foto_anotacao.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';
import 'voz_screen.dart' show garantirConsentimentosIA;

/// Teto da foto enviada (o servidor confere de novo).
const int kMaxFotoAnotacaoBytes = 5 * 1024 * 1024;

/// Observação gravada na mortalidade que veio de uma foto.
const String kObservacaoFoto = 'Registrado por foto de anotação.';

/// Foto escolhida pelo usuário.
class FotoEscolhida {
  const FotoEscolhida({required this.bytes, required this.mime, required this.nome});

  final Uint8List bytes;
  final String mime;
  final String nome;
}

/// Câmera e galeria (substituível nos testes).
abstract class SeletorFoto {
  Future<FotoEscolhida?> escolher({required bool camera});
}

/// Seletor real (image_picker, Apache-2.0). Reduz a foto para até 2.000 px
/// e qualidade 85: o texto continua legível e a foto fica bem abaixo de 5 MB.
/// Na web, abre o seletor de arquivo.
class SeletorFotoReal implements SeletorFoto {
  final ImagePicker _picker = ImagePicker();

  @override
  Future<FotoEscolhida?> escolher({required bool camera}) async {
    final f = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    return FotoEscolhida(
      bytes: bytes,
      mime: f.mimeType ?? MediaUploadHelper.tipoPorNome(f.name),
      nome: f.name.isEmpty ? 'anotacao.jpg' : f.name,
    );
  }
}

final seletorFotoProvider = Provider.autoDispose<SeletorFoto>((ref) => SeletorFotoReal());

/// Garante os consentimentos de imagem e de IA externa (D60) para a foto.
Future<bool> garantirConsentimentosFoto(BuildContext context, WidgetRef ref) => garantirConsentimentosIA(
      context,
      ref,
      chave: 'foto',
      titulo: 'Foto de anotação',
      texto: 'Para ler a foto, o Granjex envia só a imagem a um provedor de IA, que pode ficar fora do Brasil. '
          'Nada é salvo sem a sua confirmação, e a foto fica guardada no lote como comprovante. '
          'Você pode revogar quando quiser em Privacidade.',
    );

/// Foto de anotação (D101): fotografe a folha de pesagem, a anotação de
/// mortalidade ou a nota de ração; a IA lê, você confere e só então salva.
/// Foto já lida num formulário (D144): a tela abre direto na conferência.
class LeituraInicialFoto {
  const LeituraInicialFoto({required this.foto, required this.leitura});

  final FotoEscolhida foto;
  final LeituraFoto leitura;
}

class FotoAnotacaoScreen extends StatelessWidget {
  const FotoAnotacaoScreen({super.key, required this.loteId, this.inicial});

  final String loteId;
  final LeituraInicialFoto? inicial;

  @override
  Widget build(BuildContext context) => FotoAnotacaoConteudo(loteId: loteId, inicial: inicial);
}

enum _Fase { escolher, lendo, conferir }

class _PesoEdit {
  _PesoEdit(double? g, {this.confira = false})
      : c = TextEditingController(text: g == null ? '' : NumberUtils.formatInput(g, maxDecimals: 0));
  final TextEditingController c;
  final bool confira;
}

class _GrupoEdit {
  _GrupoEdit({int? quantidade, double? medio, this.confira = false})
      : qtd = TextEditingController(text: quantidade == null ? '' : '$quantidade'),
        medio = TextEditingController(text: medio == null ? '' : NumberUtils.formatInput(medio, maxDecimals: 0));
  final TextEditingController qtd;
  final TextEditingController medio;
  final bool confira;
}

class _MortEdit {
  _MortEdit({
    required this.data,
    int? quantidade,
    this.causa = 'Indefinida',
    this.causaLida,
    String? tipoBaixa,
    this.confira = const {},
  })  : qtd = TextEditingController(text: quantidade == null ? '' : '$quantidade'),
        _tipoLido = tipoBaixa,
        _causaLida0 = causa;
  DateTime data;
  final TextEditingController qtd;
  String causa;
  final String? causaLida;
  final String? _tipoLido;
  final String _causaLida0;

  /// Tipo da baixa lido da grade da ficha (D110). Se o usuário trocar a
  /// causa, vale o tipo da causa escolhida (`null`).
  String? get tipoBaixa => causa == _causaLida0 ? _tipoLido : null;
  final Set<String> confira;
}

class _RecEdit {
  _RecEdit({
    required this.data,
    double? kg,
    String tipo = '',
    String fornecedor = '',
    String loteRacao = '',
    this.numeroNota = '',
    this.confira = const {},
  })  : kg = TextEditingController(text: NumberUtils.formatGroupedInput(kg)),
        tipo = tipo.isEmpty ? null : tipo,
        fornecedor = TextEditingController(text: fornecedor),
        loteRacao = TextEditingController(text: loteRacao);
  DateTime data;
  final TextEditingController kg;
  String? tipo;
  final TextEditingController fornecedor;
  final TextEditingController loteRacao;
  final String numeroNota;
  final Set<String> confira;
}

DateTime _dataDe(String iso, DateTime padrao) => DateTime.tryParse(iso) ?? padrao;

DateTime _dia(DateTime d) => DateTime(d.year, d.month, d.day);

String _fmtDia(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Rótulo do tipo no aviso "Ainda há ... lida na foto".
String _oQueResta(String tipo) => switch (tipo) {
      TipoDocumento.pesagem => 'pesagem',
      TipoDocumento.mortalidade => 'mortalidade',
      TipoDocumento.recebimento => 'nota de ração',
      _ => TipoDocumento.rotulo(tipo).toLowerCase(),
    };

/// Um registro da ficha em conferência (D137): um controlador por campo de
/// texto e a escolha dos campos de opção (sim/não, bom/regular/ruim).
class _FichaEdit {
  _FichaEdit(this.campos, [RegistroLido? lido])
      : lido = lido ?? const RegistroLido(valores: {}),
        c = {},
        sel = {} {
    for (final campo in campos) {
      final txt = textoDoCampo(campo, this.lido.valores[campo.chave]);
      if (campo.tipo == TipoCampoFicha.simNao || campo.tipo == TipoCampoFicha.opcoes) {
        sel[campo.chave] = txt.isEmpty || (campo.tipo == TipoCampoFicha.opcoes && !campo.opcoes.contains(txt)) ? null : txt;
      } else {
        c[campo.chave] = TextEditingController(text: txt);
      }
    }
  }

  final List<CampoFicha> campos;
  final RegistroLido lido;
  final Map<String, TextEditingController> c;
  final Map<String, String?> sel;

  bool get vazio => c.values.every((x) => x.text.trim().isEmpty) && sel.values.every((x) => x == null);

  /// Valores conferidos (lança [FormatException] com a mensagem do campo).
  Map<String, dynamic> valores() => {
        for (final campo in campos) campo.chave: valorDoCampo(campo, c[campo.chave]?.text ?? sel[campo.chave] ?? ''),
      };

  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
  }
}

/// Uma visita lida da matriz, com o resultado de cada item conferível.
class _VisitaEdit {
  _VisitaEdit(this.lida) : itens = [for (final a in lida.avaliacoes) Map.of(a)];
  final VisitaLida lida;
  final List<Map<String, dynamic>> itens;
}

class FotoAnotacaoConteudo extends ConsumerStatefulWidget {
  const FotoAnotacaoConteudo({super.key, required this.loteId, this.inicial});

  final String loteId;

  /// Leitura feita num formulário (D144): abre já na conferência.
  final LeituraInicialFoto? inicial;

  @override
  ConsumerState<FotoAnotacaoConteudo> createState() => _FotoAnotacaoState();
}

class _FotoAnotacaoState extends ConsumerState<FotoAnotacaoConteudo> {
  _Fase _fase = _Fase.escolher;
  FotoEscolhida? _foto;
  LeituraFoto? _leitura;
  String? _erro;
  String? _erroSalvar;
  bool _salvando = false;

  /// Aviso depois de salvar um tipo quando a foto ainda tem outro tipo lido.
  String? _aviso;

  /// A foto vira comprovante uma vez só, no primeiro salvamento.
  bool _midiaConfirmada = false;

  /// Tipo escolhido na conferência (null = ainda não identificado).
  String? _tipo;
  DateTime _dataPesagem = DateTime.now();
  final List<_PesoEdit> _pesos = [];
  final List<_GrupoEdit> _grupos = [];
  final List<_MortEdit> _mortes = [];
  final List<_RecEdit> _recs = [];

  /// Registros das páginas da ficha e da e-GTA, por tipo (D137).
  final Map<String, List<_FichaEdit>> _fichas = {};
  final List<_VisitaEdit> _visitas = [];
  final List<_FichaEdit> _orientacoes = [];

  List<_FichaEdit> _registros(String tipo) => _fichas.putIfAbsent(tipo, () => []);

  @override
  void initState() {
    super.initState();
    final inicial = widget.inicial;
    if (inicial != null) {
      _foto = inicial.foto;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _carregar(inicial.leitura);
      });
    }
  }

  @override
  void dispose() {
    _limparEdicao();
    super.dispose();
  }

  void _limparEdicao() {
    for (final p in _pesos) {
      p.c.dispose();
    }
    for (final g in _grupos) {
      g.qtd.dispose();
      g.medio.dispose();
    }
    for (final m in _mortes) {
      m.qtd.dispose();
    }
    for (final r in _recs) {
      r.kg.dispose();
      r.fornecedor.dispose();
      r.loteRacao.dispose();
    }
    _pesos.clear();
    _grupos.clear();
    _mortes.clear();
    _recs.clear();
    for (final l in _fichas.values) {
      for (final r in l) {
        r.dispose();
      }
    }
    for (final o in _orientacoes) {
      o.dispose();
    }
    _fichas.clear();
    _visitas.clear();
    _orientacoes.clear();
  }

  // ── Ler a foto ──────────────────────────────────────────────────────

  Future<void> _escolher({required bool camera}) async {
    if (!await garantirConsentimentosFoto(context, ref)) return;
    final FotoEscolhida? foto;
    try {
      foto = await ref.read(seletorFotoProvider).escolher(camera: camera);
    } catch (_) {
      if (mounted) setState(() => _erro = camera ? 'Não consegui abrir a câmera. Tente escolher a foto da galeria.' : 'Não consegui abrir a foto.');
      return;
    }
    if (foto == null || !mounted) return;
    if (foto.bytes.length > kMaxFotoAnotacaoBytes) {
      setState(() => _erro = 'A foto ficou grande demais (máximo de 5 MB). Tire outra um pouco mais de longe.');
      return;
    }
    setState(() => _foto = foto);
    await _ler();
  }

  Future<void> _ler({bool novaTentativa = true}) async {
    final foto = _foto;
    if (foto == null) return;
    setState(() {
      _fase = _Fase.lendo;
      _erro = null;
    });
    try {
      final r = await ref.read(operacionalApiProvider).lerFotoAnotacao(
            widget.loteId,
            bytes: foto.bytes,
            contentType: foto.mime,
            nome: foto.nome,
            data: hojeIso(),
          );
      if (!mounted) return;
      _carregar(LeituraFoto.fromJson(r));
    } on ServerException catch (e) {
      if (!mounted) return;
      if (e.code == 'CONSENTIMENTO_NECESSARIO' && novaTentativa) {
        ref.invalidate(privacidadeStatusProvider);
        if (await garantirConsentimentosFoto(context, ref)) {
          await _ler(novaTentativa: false);
          return;
        }
      }
      if (mounted) {
        setState(() {
          _fase = _Fase.escolher;
          _erro = e.message;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _fase = _Fase.escolher;
          _erro = 'Sem conexão. A leitura da foto precisa de internet. Digite os valores agora ou tente de novo depois.';
        });
      }
    } catch (_) {
      // Sessão expirada, resposta inesperada etc.: nunca fica preso em "lendo".
      if (mounted) {
        setState(() {
          _fase = _Fase.escolher;
          _erro = 'Não foi possível ler a foto agora. Tente de novo ou digite os valores.';
        });
      }
    }
  }

  /// Preenche os campos editáveis com o que a IA leu.
  void _carregar(LeituraFoto l) {
    _limparEdicao();
    final hoje = DateTime.now();
    final ref0 = _dataDe(l.data, hoje);
    _dataPesagem = _dataDe(l.pesagem.data, ref0);
    for (var i = 0; i < l.pesagem.pesosG.length; i++) {
      _pesos.add(_PesoEdit(l.pesagem.pesosG[i], confira: l.pesagem.pesosConfira.contains(i)));
    }
    for (final g in l.pesagem.grupos) {
      // Sem quantidade na folha (D144) não há média: fica para conferir.
      _grupos.add(_GrupoEdit(quantidade: g.quantidade, medio: g.pesoMedioG, confira: g.confira || g.quantidade == 0));
    }
    for (final m in l.mortalidades) {
      _mortes.add(_MortEdit(
          data: _dataDe(m.data, ref0),
          quantidade: m.quantidade,
          causa: m.causa,
          causaLida: m.causaLida,
          tipoBaixa: m.tipoBaixa,
          confira: m.confira));
    }
    for (final r in l.recebimentos) {
      _recs.add(_RecEdit(
        data: _dataDe(r.dataRecebimento, ref0),
        kg: r.quantidadeKg,
        tipo: r.tipoRacaoNome,
        fornecedor: r.fornecedor,
        loteRacao: r.loteRacao,
        numeroNota: r.numeroNota,
        confira: r.confira,
      ));
    }
    // Páginas da ficha e e-GTA (D137).
    if (l.gta != null) _registros(TipoDocumento.gta).add(_FichaEdit(camposFicha[TipoDocumento.gta]!, l.gta));
    if (l.recebimentoPintos != null) {
      _registros(TipoDocumento.recebimentoPintos)
          .add(_FichaEdit(camposFicha[TipoDocumento.recebimentoPintos]!, l.recebimentoPintos));
    }
    for (final (tipo, lista) in [
      (TipoDocumento.cloroPh, l.cloroPh),
      (TipoDocumento.hidrometro, l.hidrometro),
      (TipoDocumento.medicamento, l.medicamentos),
    ]) {
      for (final r in lista) {
        _registros(tipo).add(_FichaEdit(camposFicha[tipo]!, r));
      }
    }
    _visitas.addAll(l.visitas.map(_VisitaEdit.new));
    _orientacoes.addAll(l.orientacoes.map((o) => _FichaEdit(camposOrientacao, o)));
    setState(() {
      _leitura = l;
      _tipo = l.tipoConhecido ? l.tipo : null;
      _garantirLinha();
      _fase = _Fase.conferir;
      _erroSalvar = null;
      _aviso = null;
      _midiaConfirmada = false;
    });
  }

  /// Digitar sem leitura (sem internet ou leitura recusada): mesma tela, vazia.
  void _digitarManual() {
    _carregar(LeituraFoto(
      tipo: TipoDocumento.desconhecido,
      data: hojeIso(),
      pesagem: PesagemLida(data: hojeIso()),
    ));
  }

  /// Ao escolher um tipo sem nada lido, abre uma linha vazia para digitar.
  void _garantirLinha() {
    final hoje = DateTime.now();
    switch (_tipo) {
      case TipoDocumento.pesagem when _pesos.isEmpty && _grupos.isEmpty:
        _pesos.add(_PesoEdit(null));
      case TipoDocumento.mortalidade when _mortes.isEmpty:
        _mortes.add(_MortEdit(data: hoje));
      case TipoDocumento.recebimento when _recs.isEmpty:
        _recs.add(_RecEdit(data: hoje));
      case TipoDocumento.avaliacao when _visitas.isEmpty && _orientacoes.isEmpty:
        _orientacoes.add(_FichaEdit(camposOrientacao, RegistroLido(valores: {'data': hojeIso()})));
      case final String t when camposFicha.containsKey(t) && _registros(t).isEmpty:
        final padrao = switch (t) {
          TipoDocumento.cloroPh || TipoDocumento.hidrometro => {'data': hojeIso()},
          TipoDocumento.medicamento => {'data_inicio': hojeIso()},
          _ => <String, dynamic>{},
        };
        _registros(t).add(_FichaEdit(camposFicha[t]!, RegistroLido(valores: padrao)));
      default:
        break;
    }
  }

  void _recomecar() {
    _limparEdicao();
    setState(() {
      _fase = _Fase.escolher;
      _foto = null;
      _leitura = null;
      _tipo = null;
      _erro = null;
      _erroSalvar = null;
      _aviso = null;
      _midiaConfirmada = false;
    });
  }

  /// Data de alojamento do lote (nenhum registro pode ser anterior a ela).
  DateTime? _alojamento(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso);
    return d == null ? null : _dia(d);
  }

  DateTime? _alojamentoTela() => _alojamento(ref.watch(loteLocalProvider(widget.loteId)).valueOrNull?.dataAlojamento);

  /// Outro tipo que ainda tem valores lidos (ou digitados) para salvar.
  String? _tipoRestante() {
    if (_pesos.any((p) => p.c.text.trim().isNotEmpty) || _grupos.any((g) => g.qtd.text.trim().isNotEmpty)) {
      return TipoDocumento.pesagem;
    }
    if (_mortes.any((m) => m.qtd.text.trim().isNotEmpty)) return TipoDocumento.mortalidade;
    if (_recs.any((r) => r.kg.text.trim().isNotEmpty)) return TipoDocumento.recebimento;
    for (final t in TipoDocumento.ficha) {
      if (t == TipoDocumento.avaliacao) {
        if (_visitas.isNotEmpty || _orientacoes.any((o) => !o.vazio)) return t;
      } else if (_registros(t).any((r) => !r.vazio)) {
        return t;
      }
    }
    return null;
  }

  void _sair() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      _recomecar();
    }
  }

  // ── Salvar ──────────────────────────────────────────────────────────

  List<double> get _pesosAtuais => [for (final p in _pesos) NumberUtils.parseDecimal(p.c.text) ?? 0];

  List<(int, double)> get _gruposAtuais => [
        for (final g in _grupos) (NumberUtils.parseInt(g.qtd.text) ?? 0, NumberUtils.parseDecimal(g.medio.text) ?? 0),
      ];

  String? _validar() {
    final hoje = DateTime.now();
    bool futura(DateTime d) => DateTime(d.year, d.month, d.day).isAfter(DateTime(hoje.year, hoje.month, hoje.day));
    final alojamento = _alojamento(ref.read(loteLocalProvider(widget.loteId)).valueOrNull?.dataAlojamento);
    bool antes(DateTime d) => alojamento != null && _dia(d).isBefore(alojamento);
    final antesMsg = alojamento == null ? '' : 'A data não pode ser anterior ao alojamento do lote (${_fmtDia(alojamento)}).';
    switch (_tipo) {
      case TipoDocumento.pesagem:
        if (futura(_dataPesagem)) return 'A data da pesagem não pode ser no futuro.';
        if (antes(_dataPesagem)) return antesMsg;
        if (_pesos.any((p) => p.c.text.trim().isNotEmpty && (NumberUtils.parseDecimal(p.c.text) ?? 0) <= 0)) {
          return 'Confira os pesos: use só números, em gramas.';
        }
        if (amostrasDaPesagem(_pesosAtuais, _gruposAtuais).isEmpty) return 'Informe ao menos um peso.';
        return null;
      case TipoDocumento.mortalidade:
        if (_mortes.isEmpty) return 'Não há mortalidade para salvar.';
        for (final m in _mortes) {
          if ((NumberUtils.parseInt(m.qtd.text) ?? 0) <= 0) return 'Informe a quantidade de aves mortas em todas as linhas.';
          if (futura(m.data)) return 'A data da mortalidade não pode ser no futuro.';
          if (antes(m.data)) return antesMsg;
        }
        return null;
      case TipoDocumento.recebimento:
        if (_recs.isEmpty) return 'Não há recebimento para salvar.';
        for (final r in _recs) {
          if ((NumberUtils.parseGrouped(r.kg.text) ?? 0) <= 0) return 'Informe a quantidade de ração em kg.';
          if (r.tipo == null) return 'Selecione o tipo de ração.';
          if (futura(r.data)) return 'A data do recebimento não pode ser no futuro.';
          if (antes(r.data)) return antesMsg;
        }
        return null;
      case TipoDocumento.avaliacao:
        final orientacoes = _orientacoes.where((o) => !o.vazio).toList();
        if (_visitas.isEmpty && orientacoes.isEmpty) return 'Não há visita nem orientação para salvar.';
        try {
          for (final o in orientacoes) {
            o.valores();
          }
        } on FormatException catch (e) {
          return e.message;
        }
        return null;
      case final String t when camposFicha.containsKey(t):
        final regs = _registros(t).where((r) => !r.vazio).toList();
        if (regs.isEmpty) return 'Não há ${_oQueResta(t)} para salvar.';
        try {
          for (final r in regs) {
            final v = r.valores();
            if (t == TipoDocumento.hidrometro && v['leitura_hidrometro_m3'] == null && v['quantidade_litros'] == null) {
              return 'Informe a leitura do hidrômetro ou o consumo do dia.';
            }
            for (final campo in r.campos.where((c) => c.tipo == TipoCampoFicha.data)) {
              final d = DateTime.tryParse('${v[campo.chave] ?? ''}');
              if (d == null || campo.chave == 'validade') continue;
              if (futura(d)) return '"${campo.rotulo}" não pode ser no futuro.';
              if (t != TipoDocumento.gta && antes(d)) return antesMsg;
            }
          }
        } on FormatException catch (e) {
          return e.message;
        }
        return null;
    }
    return 'Escolha o tipo do registro.';
  }

  /// Grava os registros da ficha conferidos (D137) pela fila do sync, um a
  /// um, tirando da tela o que já foi gravado (nunca grava duas vezes).
  Future<(int, bool)> _salvarFicha(String tipo) async {
    final repo = ref.read(syncedRecordsProvider);
    final loteId = widget.loteId;
    var salvos = 0;
    Future<void> gravar(String entidade, Map<String, dynamic> payload, {String? id}) async {
      final rid = id ?? repo.newId();
      await repo.save(
          entity: entidade, id: rid, payload: payload, record: {...payload, 'id': rid, 'created_at': nowIsoUtc()});
      salvos++;
    }

    try {
      if (tipo == TipoDocumento.avaliacao) {
        String? visitaId;
        while (_visitas.isNotEmpty) {
          final v = _visitas.first;
          visitaId = repo.newId();
          await gravar(SyncEntity.visitaTecnica,
              payloadDaVisita(v.lida, v.itens, loteId: loteId, modelo: kModeloVisitaPadrao), id: visitaId);
          _visitas.removeAt(0);
        }
        while (_orientacoes.isNotEmpty) {
          final o = _orientacoes.first;
          if (!o.vazio) {
            final v = o.valores();
            await gravar(SyncEntity.orientacaoTecnica, {
              'lote_id': loteId,
              'visita_id': ?visitaId,
              'data': v['data'],
              'texto': v['texto'],
            });
          }
          _orientacoes.removeAt(0).dispose();
        }
        return (salvos, false);
      }
      final regs = _registros(tipo);
      String? galpao = ref.read(loteLocalProvider(loteId)).valueOrNull?.galpaoId;
      if (galpao == null && tipo == TipoDocumento.cloroPh) {
        // O cloro é do galpão do lote (lido do aparelho).
        final lotes = await repo.list(SyncEntity.lote);
        galpao = lotes.where((l) => l['id'] == loteId).map((l) => l['galpao_id'] as String?).firstOrNull;
        if (galpao == null) return (salvos, true);
      }
      while (regs.isNotEmpty) {
        final r = regs.first;
        if (!r.vazio) {
          String? id;
          if (tipo == TipoDocumento.recebimentoPintos) {
            // Um recebimento por lote: atualiza o que já existe no aparelho.
            final atuais = await repo.list(SyncEntity.loteRecebimento, parentId: loteId);
            id = atuais.isEmpty ? null : atuais.first['id'] as String?;
          }
          await gravar(
              entidadeDaFicha(tipo), payloadDaFicha(tipo, r.lido.valores, r.valores(), loteId: loteId, galpaoId: galpao),
              id: id);
        }
        regs.removeAt(0).dispose();
      }
      return (salvos, false);
    } catch (_) {
      return (salvos, true);
    }
  }

  Future<void> _confirmar() async {
    final erro = _validar();
    if (erro != null) {
      setState(() => _erroSalvar = erro);
      return;
    }
    setState(() {
      _salvando = true;
      _erroSalvar = null;
    });
    final id = widget.loteId;
    var salvos = 0;
    var falhou = false;
    switch (_tipo) {
      case final String t when TipoDocumento.ficha.contains(t):
        (salvos, falhou) = await _salvarFicha(t);
      case TipoDocumento.pesagem:
        falhou = !await ref.read(pesagensProvider(id).notifier).criar(
              data: dataIso(_dataPesagem),
              items: amostrasDaPesagem(_pesosAtuais, _gruposAtuais),
            );
        if (!falhou) {
          salvos = 1;
          for (final p in _pesos) {
            p.c.dispose();
          }
          for (final g in _grupos) {
            g.qtd.dispose();
            g.medio.dispose();
          }
          _pesos.clear();
          _grupos.clear();
        }
      case TipoDocumento.mortalidade:
        while (_mortes.isNotEmpty) {
          final m = _mortes.first;
          final ok = await ref.read(mortalidadeProvider(id).notifier).criar(
                data: dataIso(m.data),
                quantidade: NumberUtils.parseInt(m.qtd.text)!,
                causa: m.causa,
                tipoBaixa: m.tipoBaixa,
                observacao: kObservacaoFoto,
              );
          if (!ok) {
            falhou = true;
            break;
          }
          salvos++;
          _mortes.removeAt(0).qtd.dispose(); // nunca grava duas vezes ao tentar de novo
        }
      case TipoDocumento.recebimento:
        while (_recs.isNotEmpty) {
          final r = _recs.first;
          final ok = await ref.read(racaoProvider(id).notifier).criarRecebimento(
                dataRecebimento: dataIso(r.data),
                quantidadeKg: NumberUtils.parseGrouped(r.kg.text)!,
                tipoRacao: r.tipo!,
                fornecedor: r.fornecedor.text.trim(),
                loteRacao: r.loteRacao.text.trim(),
                movimento: MovimentoRacao.recebimentoFabrica,
              );
          if (!ok) {
            falhou = true;
            break;
          }
          salvos++;
          final feito = _recs.removeAt(0);
          feito.kg.dispose();
          feito.fornecedor.dispose();
          feito.loteRacao.dispose();
        }
    }
    if (!mounted) return;
    if (falhou) {
      setState(() {
        _salvando = false;
        _erroSalvar = salvos == 0
            ? 'Não foi possível salvar. Tente de novo.'
            : '$salvos ${NumberUtils.pluralizar(salvos, 'salvo', 'salvos')}. Não foi possível salvar o restante; tente de novo.';
      });
      return;
    }
    // A foto vira comprovante do lote (precisa de internet; sem ela, os
    // registros ficam salvos e a foto pendente sai sozinha depois).
    // Uma vez só, mesmo que a folha tenha mais de um tipo.
    final midia = _leitura?.midiaId;
    if (midia != null && !_midiaConfirmada) {
      try {
        await ref.read(operacionalApiProvider).confirmarMidia(midia);
        _midiaConfirmada = true;
      } catch (_) {}
    }
    ref.invalidate(loteDetailProvider(id));
    if (!mounted) return;
    mostrarSnack(context, msgSalvoNoAparelho(salvos == 1 ? '1 registro salvo' : '$salvos registros salvos'));
    // A mesma folha pode ter outro tipo (ex.: pesagem e mortalidade): fica na
    // tela e passa para ele, em vez de perder o que a IA leu.
    final resta = _tipoRestante();
    if (resta != null) {
      setState(() {
        _salvando = false;
        _tipo = resta;
        _aviso = 'Salvo. Ainda há ${_oQueResta(resta)} lida na foto: confira e salve, ou descarte.';
      });
      return;
    }
    setState(() => _salvando = false);
    _sair();
  }

  void _abrirFormulario() {
    final rota = switch (_tipo) {
      TipoDocumento.mortalidade => RouteNames.novaMortalidade,
      TipoDocumento.recebimento => RouteNames.novoRecebimento,
      TipoDocumento.pesagem => RouteNames.novaPesagem,
      _ => null,
    };
    if (rota == null) return;
    context.pushNamed(rota, pathParameters: {'loteId': widget.loteId});
  }

  // ── Tela ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return switch (_fase) {
      _Fase.escolher => _telaEscolher(),
      _Fase.lendo => _telaLendo(),
      _Fase.conferir => _telaConferir(),
    };
  }

  Widget _telaEscolher() {
    return ListView(padding: const EdgeInsets.all(GranjexEspaco.lg), children: [
      const AvisoVeterinario(
        texto: 'Fotografe a folha de pesagem, a anotação de mortalidade ou a nota de ração. '
            'A IA lê e mostra os valores; nada é salvo sem a sua confirmação.',
      ),
      const SizedBox(height: GranjexEspaco.md),
      SecaoCard(
        titulo: 'Foto da anotação',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!kIsWeb) ...[
            OpBotao(
              key: const Key('foto_tirar'),
              rotulo: 'Tirar foto',
              icone: Icons.photo_camera_outlined,
              altura: 64,
              onPressed: () => _escolher(camera: true),
            ),
            const SizedBox(height: GranjexEspaco.sm),
          ],
          OpBotao(
            key: const Key('foto_galeria'),
            rotulo: kIsWeb ? 'Escolher arquivo' : 'Escolher da galeria',
            icone: kIsWeb ? Icons.upload_file : Icons.photo_library_outlined,
            secundario: !kIsWeb,
            altura: kIsWeb ? 64 : 48,
            onPressed: () => _escolher(camera: false),
          ),
          const SizedBox(height: GranjexEspaco.md),
          const Text('Para a leitura dar certo:', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: GranjexEspaco.xs),
          const Text('• o papel inteiro na foto, de frente;\n• boa luz, sem sombra sobre os números;\n• uma folha por foto.'),
        ]),
      ),
      if (_erro != null) ...[
        Container(
          key: const Key('foto_erro'),
          padding: const EdgeInsets.all(GranjexEspaco.md),
          decoration: BoxDecoration(color: GranjexCores.erroFundo, borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.error_outline, color: GranjexCores.erro, size: 20),
            const SizedBox(width: GranjexEspaco.sm),
            Expanded(child: Text(_erro!, style: const TextStyle(color: GranjexCores.erro))),
          ]),
        ),
        const SizedBox(height: GranjexEspaco.sm),
        Wrap(spacing: GranjexEspaco.sm, runSpacing: GranjexEspaco.sm, children: [
          if (_foto != null)
            OpBotao(key: const Key('foto_tentar_de_novo'), rotulo: 'Tentar de novo', icone: Icons.refresh, secundario: true, onPressed: _ler),
          OpBotao(key: const Key('foto_digitar'), rotulo: 'Digitar os valores', icone: Icons.edit_note, secundario: true, onPressed: _digitarManual),
        ]),
      ],
    ]);
  }

  Widget _telaLendo() {
    return ListView(padding: const EdgeInsets.all(GranjexEspaco.lg), children: [
      if (_foto != null) _Miniatura(bytes: _foto!.bytes, altura: 220),
      const SizedBox(height: GranjexEspaco.lg),
      const Row(key: Key('foto_lendo'), mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
        SizedBox(width: GranjexEspaco.md),
        Flexible(child: Text('Lendo a foto... isso leva alguns segundos.')),
      ]),
    ]);
  }

  Widget _telaConferir() {
    final l = _leitura!;
    final campos = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!l.legivel || !l.tipoConhecido) _avisoNaoLeu(l),
      if (_aviso != null)
        Container(
          key: const Key('foto_aviso_restante'),
          margin: const EdgeInsets.only(bottom: GranjexEspaco.md),
          padding: const EdgeInsets.all(GranjexEspaco.md),
          decoration: BoxDecoration(
            color: GranjexCores.verdeBroto,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            const Icon(Icons.check_circle_outline, color: GranjexCores.verdeCampo),
            const SizedBox(width: GranjexEspaco.sm),
            Expanded(child: Text(_aviso!)),
          ]),
        ),
      SecaoCard(
        titulo: 'Tipo do registro',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(key: const Key('foto_tipo'), spacing: GranjexEspaco.sm, runSpacing: GranjexEspaco.sm, children: [
            for (final (tipo, icone) in const [
              (TipoDocumento.pesagem, Icons.monitor_weight_outlined),
              (TipoDocumento.mortalidade, Icons.heart_broken_outlined),
              (TipoDocumento.recebimento, Icons.grain),
              (TipoDocumento.gta, Icons.local_shipping_outlined),
              (TipoDocumento.recebimentoPintos, Icons.egg_outlined),
              (TipoDocumento.cloroPh, Icons.science_outlined),
              (TipoDocumento.hidrometro, Icons.water_drop_outlined),
              (TipoDocumento.medicamento, Icons.medication_outlined),
              (TipoDocumento.avaliacao, Icons.fact_check_outlined),
            ])
              ChoiceChip(
                key: Key('foto_tipo_$tipo'),
                avatar: Icon(icone, size: 18),
                label: Text(TipoDocumento.rotulo(tipo)),
                selected: _tipo == tipo,
                showCheckmark: false,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => setState(() {
                  _tipo = tipo;
                  _garantirLinha();
                  _erroSalvar = null;
                }),
              ),
          ]),
          if (l.tipoConfira && l.tipoConhecido) ...[
            const SizedBox(height: GranjexEspaco.sm),
            const SeloConfira(key: Key('foto_tipo_confira'), texto: 'Confira o tipo: a IA não teve certeza.'),
          ],
        ]),
      ),
      if (_tipo == TipoDocumento.pesagem) _editorPesagem(),
      if (_tipo == TipoDocumento.mortalidade) _editorMortalidade(),
      if (_tipo == TipoDocumento.recebimento) _editorRecebimento(),
      if (_tipo == TipoDocumento.avaliacao) _editorAvaliacao(),
      if (_tipo != null && camposFicha.containsKey(_tipo)) _editorFicha(_tipo!),
      if (_erroSalvar != null)
        Padding(
          padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
          child: Text(_erroSalvar!, key: const Key('foto_erro_salvar'), style: const TextStyle(color: GranjexCores.erro)),
        ),
      if (_tipo != null) ...[
        if (_aviso == null)
          const Text('Nada foi gravado ainda. Confira os valores com a foto antes de salvar.', key: Key('foto_nada_gravado')),
        const SizedBox(height: GranjexEspaco.sm),
        OpBotao(
          key: const Key('foto_confirmar'),
          rotulo: 'Confirmar e salvar',
          icone: Icons.check,
          altura: 56,
          carregando: _salvando,
          onPressed: _confirmar,
        ),
        const SizedBox(height: GranjexEspaco.sm),
      ],
      Wrap(spacing: GranjexEspaco.sm, runSpacing: GranjexEspaco.sm, children: [
        if (_aviso != null)
          OpBotao(key: const Key('foto_descartar'), rotulo: 'Descartar o restante', icone: Icons.close, secundario: true, onPressed: _sair),
        OpBotao(key: const Key('foto_outra'), rotulo: 'Outra foto', icone: Icons.photo_camera_back_outlined, secundario: true, onPressed: _recomecar),
        if (_tipo != null && !TipoDocumento.ficha.contains(_tipo))
          OpBotao(key: const Key('foto_formulario'), rotulo: 'Abrir o formulário completo', icone: Icons.open_in_new, secundario: true, onPressed: _abrirFormulario),
      ]),
    ]);

    final foto = _foto;
    return LayoutBuilder(builder: (context, c) {
      final largo = c.maxWidth >= 840;
      if (largo && foto != null) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(GranjexEspaco.lg),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: _Miniatura(bytes: foto.bytes, altura: 560)),
            const SizedBox(width: GranjexEspaco.lg),
            Expanded(flex: 3, child: campos),
          ]),
        );
      }
      return ListView(padding: const EdgeInsets.all(GranjexEspaco.lg), children: [
        if (foto != null) ...[_Miniatura(bytes: foto.bytes, altura: 240), const SizedBox(height: GranjexEspaco.md)],
        campos,
      ]);
    });
  }

  Widget _avisoNaoLeu(LeituraFoto l) {
    return Container(
      key: const Key('foto_nao_leu'),
      margin: const EdgeInsets.only(bottom: GranjexEspaco.md),
      padding: const EdgeInsets.all(GranjexEspaco.md),
      decoration: BoxDecoration(color: GranjexCores.ambarClaro, borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.info_outline, color: GranjexCores.ambarQueimado, size: 20),
        const SizedBox(width: GranjexEspaco.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              _foto == null
                  ? 'Escolha o tipo e digite os valores.'
                  : !l.legivel
                      ? 'Não consegui ler a foto. Escolha o tipo e digite os valores, ou tente outra foto com boa luz e o papel inteiro.'
                      : 'Não consegui identificar o tipo do documento. Escolha abaixo e confira os valores.',
              style: const TextStyle(color: GranjexCores.tinta),
            ),
            if (l.textoLido.trim().isNotEmpty) ...[
              const SizedBox(height: GranjexEspaco.xs),
              Text('O que deu para ler: "${l.textoLido.trim()}"',
                  key: const Key('foto_texto_lido'), style: const TextStyle(fontStyle: FontStyle.italic, color: GranjexCores.cinzaTexto)),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _botaoRemover(String chave, String rotulo, VoidCallback onPressed) => IconButton(
        key: Key(chave),
        tooltip: rotulo,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const Icon(Icons.delete_outline),
        onPressed: onPressed,
      );

  // ── Pesagem ──

  Widget _editorPesagem() {
    final lote = ref.watch(loteLocalProvider(widget.loteId)).valueOrNull;
    final ctx = ContextoPadrao.de(lote, _dataPesagem);
    final pesos = _pesosAtuais;
    final grupos = _gruposAtuais;
    final aveAAve = grupos.isEmpty;
    final resumo = aveAAve
        ? ResumoPesagem.aveAAve(pesos, padraoG: ctx.padraoG)
        : ResumoPesagem.grupos([for (final p in pesos) if (p > 0) (1, p), for (final g in grupos) (g.$1, g.$1 * g.$2)], padraoG: ctx.padraoG);
    final confData = _leitura?.pesagem.confira.contains('data') ?? false;

    return SecaoCard(
      titulo: 'Pesagem',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DatePickerField(
          key: const Key('foto_pesagem_data'),
          label: 'Data da pesagem',
          value: _dataPesagem,
          required: true,
          minimumDate: _alojamentoTela(),
          maximumDate: DateTime.now(),
          helperText: confData ? 'Confira a data: a IA não teve certeza.' : null,
          onChange: (d) => setState(() => _dataPesagem = d),
        ),
        const SizedBox(height: GranjexEspaco.md),
        Text('Peso de cada ave (g)', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: GranjexEspaco.xs),
        if (_pesos.any((p) => p.confira))
          const Padding(
            padding: EdgeInsets.only(bottom: GranjexEspaco.sm),
            child: SeloConfira(texto: 'Os pesos marcados foram lidos com dúvida.'),
          ),
        Wrap(spacing: GranjexEspaco.sm, runSpacing: GranjexEspaco.sm, children: [
          for (var i = 0; i < _pesos.length; i++) _campoPeso(i),
          OutlinedButton.icon(
            key: const Key('foto_peso_adicionar'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => setState(() => _pesos.add(_PesoEdit(null))),
            icon: const Icon(Icons.add),
            label: const Text('Peso'),
          ),
        ]),
        if (_grupos.isNotEmpty) ...[
          const SizedBox(height: GranjexEspaco.md),
          Text('Grupos de aves', style: Theme.of(context).textTheme.titleSmall),
          for (var i = 0; i < _grupos.length; i++) _linhaGrupo(i),
        ],
        const SizedBox(height: GranjexEspaco.md),
        PesagemPainel(
          key: const Key('foto_resumo_pesagem'),
          resumo: resumo,
          pesosAves: aveAAve ? [for (final p in pesos) if (p > 0) p] : const [],
          aveAAve: aveAAve,
          compacto: true,
          semCurva: lote != null && ctx.curva == null,
        ),
      ]),
    );
  }

  Widget _campoPeso(int i) {
    final p = _pesos[i];
    return SizedBox(
      width: 132,
      child: TextField(
        key: Key('foto_peso_$i'),
        controller: p.c,
        keyboardType: NumericInput.integerKeyboard,
        inputFormatters: NumericInput.integer(),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          isDense: true,
          labelText: 'Ave ${i + 1}',
          suffixText: 'g',
          filled: p.confira,
          fillColor: p.confira ? GranjexCores.ambarClaro : null,
          prefixIcon: p.confira
              ? Tooltip(
                  key: Key('foto_peso_confira_$i'),
                  message: 'Confira este peso',
                  child: const Icon(Icons.visibility_outlined, size: 18, color: GranjexCores.ambarQueimado),
                )
              : null,
          suffixIcon: IconButton(
            key: Key('foto_peso_remover_$i'),
            tooltip: 'Tirar o peso da ave ${i + 1}',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() => _pesos.removeAt(i).c.dispose()),
          ),
        ),
      ),
    );
  }

  Widget _linhaGrupo(int i) {
    final g = _grupos[i];
    return Padding(
      padding: const EdgeInsets.only(top: GranjexEspaco.sm),
      child: Row(children: [
        Expanded(
          child: FormFieldWidget(
            key: Key('foto_grupo_qtd_$i'),
            label: 'Aves',
            controller: g.qtd,
            keyboardType: NumericInput.integerKeyboard,
            inputFormatters: NumericInput.integer(),
            onChanged: (_) => setState(() {}),
            helperText: g.confira ? 'Confira' : null,
          ),
        ),
        const SizedBox(width: GranjexEspaco.sm),
        Expanded(
          child: FormFieldWidget(
            key: Key('foto_grupo_medio_$i'),
            label: 'Peso médio',
            suffix: 'g',
            controller: g.medio,
            keyboardType: NumericInput.integerKeyboard,
            inputFormatters: NumericInput.integer(),
            onChanged: (_) => setState(() {}),
            helperText: g.confira ? 'Confira' : null,
          ),
        ),
        _botaoRemover('foto_grupo_remover_$i', 'Tirar o grupo', () => setState(() {
              final x = _grupos.removeAt(i);
              x.qtd.dispose();
              x.medio.dispose();
            })),
      ]),
    );
  }

  // ── Mortalidade ──

  Widget _editorMortalidade() {
    final causas = ref.watch(causasMortalidadeProvider);
    return SecaoCard(
      titulo: 'Mortalidade',
      acao: TextButton.icon(
        key: const Key('foto_mort_adicionar'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => setState(() => _mortes.add(_MortEdit(data: DateTime.now()))),
        icon: const Icon(Icons.add),
        label: const Text('Linha'),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_mortes.isEmpty) const Text('Nenhuma linha. Toque em "Linha" para digitar.'),
        for (var i = 0; i < _mortes.length; i++) ...[
          if (i > 0) const Divider(height: GranjexEspaco.xl),
          _linhaMortalidade(i, causas.valueOrNull),
        ],
      ]),
    );
  }

  Widget _linhaMortalidade(int i, List<CausaMortalidade>? causas) {
    final m = _mortes[i];
    final opcoes = <DropdownOption>[
      for (final c in causas ?? const <CausaMortalidade>[])
        DropdownOption(value: c.codigo, label: c.eliminacao ? '${c.nome} (eliminação)' : c.nome),
    ];
    if (!opcoes.any((o) => o.value == m.causa)) opcoes.insert(0, DropdownOption(value: m.causa, label: m.causa));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Linha ${i + 1}', style: Theme.of(context).textTheme.titleSmall)),
        if (m.confira.isNotEmpty) SeloConfira(key: Key('foto_mort_confira_$i')),
        _botaoRemover('foto_mort_remover_$i', 'Tirar a linha ${i + 1}', () => setState(() => _mortes.removeAt(i).qtd.dispose())),
      ]),
      DatePickerField(
        key: Key('foto_mort_data_$i'),
        label: 'Data',
        value: m.data,
        required: true,
        minimumDate: _alojamentoTela(),
        maximumDate: DateTime.now(),
        helperText: m.confira.contains('data') ? 'Confira a data' : null,
        onChange: (d) => setState(() => m.data = d),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      FormFieldWidget(
        key: Key('foto_mort_qtd_$i'),
        label: 'Aves mortas',
        controller: m.qtd,
        required: true,
        keyboardType: NumericInput.integerKeyboard,
        inputFormatters: NumericInput.integer(),
        helperText: m.confira.contains('quantidade') ? 'Confira a quantidade' : null,
      ),
      const SizedBox(height: GranjexEspaco.sm),
      DropdownField(
        key: Key('foto_mort_causa_$i'),
        label: 'Causa',
        value: m.causa,
        options: opcoes,
        required: true,
        helperText: m.causaLida != null
            ? 'Na foto: "${m.causaLida}". Confira a causa.'
            : m.confira.contains('causa')
                ? 'Confira a causa'
                : null,
        onSelect: (o) => setState(() => m.causa = o.value),
      ),
    ]);
  }

  // ── Recebimento de ração ──

  Widget _editorRecebimento() {
    return SecaoCard(
      titulo: 'Recebimento de ração',
      acao: TextButton.icon(
        key: const Key('foto_rec_adicionar'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => setState(() => _recs.add(_RecEdit(data: DateTime.now()))),
        icon: const Icon(Icons.add),
        label: const Text('Entrega'),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_recs.isEmpty) const Text('Nenhuma entrega. Toque em "Entrega" para digitar.'),
        for (var i = 0; i < _recs.length; i++) ...[
          if (i > 0) const Divider(height: GranjexEspaco.xl),
          _linhaRecebimento(i),
        ],
      ]),
    );
  }

  Widget _linhaRecebimento(int i) {
    final r = _recs[i];
    String? conf(String campo, String texto) => r.confira.contains(campo) ? texto : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(r.numeroNota.isEmpty ? 'Entrega ${i + 1}' : 'Nota ${r.numeroNota}',
              style: Theme.of(context).textTheme.titleSmall),
        ),
        if (r.confira.isNotEmpty) SeloConfira(key: Key('foto_rec_confira_$i')),
        _botaoRemover('foto_rec_remover_$i', 'Tirar a entrega ${i + 1}', () => setState(() {
              final x = _recs.removeAt(i);
              x.kg.dispose();
              x.fornecedor.dispose();
              x.loteRacao.dispose();
            })),
      ]),
      DatePickerField(
        key: Key('foto_rec_data_$i'),
        label: 'Data do recebimento',
        value: r.data,
        required: true,
        minimumDate: _alojamentoTela(),
        maximumDate: DateTime.now(),
        helperText: conf('data_recebimento', 'Confira a data'),
        onChange: (d) => setState(() => r.data = d),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      FormFieldWidget(
        key: Key('foto_rec_kg_$i'),
        label: 'Quantidade',
        suffix: 'kg',
        controller: r.kg,
        required: true,
        keyboardType: NumericInput.decimalKeyboard,
        inputFormatters: NumericInput.grouped(),
        helperText: conf('quantidade_kg', 'Confira a quantidade'),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      DropdownField(
        key: Key('foto_rec_tipo_$i'),
        label: 'Tipo de ração',
        value: r.tipo,
        options: kTiposRacaoOpcoes,
        required: true,
        placeholder: 'Selecione o tipo',
        helperText: conf('tipo_racao_nome', 'Confira o tipo de ração'),
        onSelect: (o) => setState(() => r.tipo = o.value),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      FormFieldWidget(
        key: Key('foto_rec_fornecedor_$i'),
        label: 'Fornecedor (opcional)',
        controller: r.fornecedor,
        helperText: conf('fornecedor', 'Confira o fornecedor'),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      FormFieldWidget(
        key: Key('foto_rec_lote_$i'),
        label: 'Lote da ração (opcional)',
        controller: r.loteRacao,
        helperText: conf('lote_racao', 'Confira o lote da ração'),
      ),
    ]);
  }

  // ── Páginas da ficha e e-GTA (D137) ──

  /// Rótulo de uma opção (sim/não, bom/regular/ruim, unidade).
  static String _rotuloOpcao(String v) => switch (v) {
        'sim' => 'Sim',
        'nao' => 'Não',
        'bom' => 'Bom',
        'regular' => 'Regular',
        'ruim' => 'Ruim',
        _ => v,
      };

  Widget _campoFicha(String prefixo, _FichaEdit r, CampoFicha campo) {
    final duvida = r.lido.confira.contains(campo.chave);
    final chave = Key('${prefixo}_${campo.chave}');
    final rotulo = campo.obrigatorio ? campo.rotulo : '${campo.rotulo} (opcional)';
    if (campo.tipo == TipoCampoFicha.simNao || campo.tipo == TipoCampoFicha.opcoes) {
      final opcoes = campo.tipo == TipoCampoFicha.simNao ? const ['sim', 'nao'] : campo.opcoes;
      return Padding(
        padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: GranjexEspaco.xs),
          Wrap(key: chave, spacing: GranjexEspaco.sm, children: [
            for (final o in opcoes)
              ChoiceChip(
                key: Key('${prefixo}_${campo.chave}_$o'),
                label: Text(_rotuloOpcao(o)),
                selected: r.sel[campo.chave] == o,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (s) => setState(() => r.sel[campo.chave] = s ? o : null),
              ),
          ]),
          if (duvida) const SeloConfira(),
        ]),
      );
    }
    final dica = switch (campo.tipo) {
      TipoCampoFicha.data => 'DD/MM/AAAA',
      TipoCampoFicha.dataHora => 'DD/MM/AAAA HH:MM',
      _ => null,
    };
    final numerico = campo.tipo == TipoCampoFicha.inteiro || campo.tipo == TipoCampoFicha.decimal;
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: FormFieldWidget(
        key: chave,
        label: rotulo,
        placeholder: dica,
        controller: r.c[campo.chave],
        suffix: campo.sufixo,
        keyboardType: numerico
            ? (campo.tipo == TipoCampoFicha.inteiro ? NumericInput.integerKeyboard : NumericInput.decimalKeyboard)
            : (dica != null ? TextInputType.datetime : TextInputType.text),
        helperText: duvida ? 'Confira: a IA não teve certeza' : null,
      ),
    );
  }

  Widget _editorFicha(String tipo) {
    final regs = _registros(tipo);
    final unico = tipo == TipoDocumento.gta || tipo == TipoDocumento.recebimentoPintos;
    final l = _leitura;
    return SecaoCard(
      titulo: TipoDocumento.rotulo(tipo),
      acao: unico
          ? null
          : TextButton.icon(
              key: Key('foto_${tipo}_adicionar'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => regs.add(_FichaEdit(camposFicha[tipo]!))),
              icon: const Icon(Icons.add),
              label: const Text('Linha'),
            ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (l != null && l.paginaFicha > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
            child: Text('Lido da página ${l.paginaFicha}/4 da ficha do lote.',
                key: const Key('foto_pagina_ficha'), style: Theme.of(context).textTheme.bodySmall),
          ),
        if (tipo == TipoDocumento.gta)
          Padding(
            padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
            child: Text(
              'GTA de entrada dos pintos.'
              '${_vacinasDaGta(regs.isEmpty ? null : regs.first)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (regs.isEmpty) const Text('Nada lido. Toque em "Linha" para digitar.'),
        for (var i = 0; i < regs.length; i++) ...[
          if (i > 0) const Divider(height: GranjexEspaco.xl),
          if (!unico)
            Align(
              alignment: Alignment.centerRight,
              child: _botaoRemover('foto_${tipo}_remover_$i', 'Remover a linha',
                  () => setState(() => regs.removeAt(i).dispose())),
            ),
          for (final campo in regs[i].campos) _campoFicha('foto_${tipo}_$i', regs[i], campo),
        ],
      ]),
    );
  }

  String _vacinasDaGta(_FichaEdit? r) {
    final vac = (r?.lido.valores['vacinacoes'] as List?) ?? const [];
    if (vac.isEmpty) return '';
    return ' Vacinação no incubatório: ${[for (final v in vac) '${(v as Map)['vacina']}'].join(', ')}.';
  }

  Widget _editorAvaliacao() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var vi = 0; vi < _visitas.length; vi++)
        SecaoCard(
          key: Key('foto_visita_$vi'),
          titulo: 'Visita de ${textoDoCampo(const CampoFicha('d', 'd', TipoCampoFicha.dataHora), _visitas[vi].lida.realizadaEm)}',
          acao: _botaoRemover('foto_visita_remover_$vi', 'Descartar a visita', () => setState(() => _visitas.removeAt(vi))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_visitas[vi].lida.confira.isNotEmpty) const SeloConfira(texto: 'Confira a data e a hora da visita.'),
            for (var ii = 0; ii < _visitas[vi].itens.length; ii++) _linhaItemVisita(vi, ii),
            Text(
              _visitas[vi].lida.visto
                  ? 'Visto do técnico no papel. O visto digital é dado pelo técnico no aplicativo.'
                  : 'Sem visto. O visto digital é dado pelo técnico no aplicativo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ]),
        ),
      SecaoCard(
        titulo: 'Orientações',
        acao: TextButton.icon(
          key: const Key('foto_orientacao_adicionar'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => setState(() => _orientacoes.add(_FichaEdit(camposOrientacao, RegistroLido(valores: {'data': hojeIso()})))),
          icon: const Icon(Icons.add),
          label: const Text('Orientação'),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_orientacoes.isEmpty) const Text('Nenhuma orientação lida.'),
          for (var i = 0; i < _orientacoes.length; i++) ...[
            if (i > 0) const Divider(height: GranjexEspaco.lg),
            for (final campo in camposOrientacao) _campoFicha('foto_orientacao_$i', _orientacoes[i], campo),
          ],
        ]),
      ),
    ]);
  }

  Widget _linhaItemVisita(int vi, int ii) {
    final item = _visitas[vi].itens[ii];
    final codigo = '${item['item_codigo']}';
    final marca = '${item['marca'] ?? ''}';
    return Padding(
      key: Key('foto_item_$codigo'),
      padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: Row(children: [
        Expanded(
          child: Text(
            marca.isEmpty ? rotuloItem(codigo) : '${rotuloItem(codigo)} ("$marca")',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        DropdownButton<String>(
          key: Key('foto_item_${codigo}_resultado'),
          value: ResultadoAvaliacao.de('${item['resultado']}')?.valor,
          hint: const Text('—'),
          items: [
            for (final r in ResultadoAvaliacao.values) DropdownMenuItem(value: r.valor, child: Text(r.rotulo)),
          ],
          onChanged: (v) => setState(() => item['resultado'] = v),
        ),
      ]),
    );
  }
}

/// Selo "Confira": a IA não teve certeza do valor (ícone e texto, nunca só cor).
class SeloConfira extends StatelessWidget {
  const SeloConfira({super.key, this.texto = 'Confira'});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$texto A IA não teve certeza deste valor.',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: GranjexCores.ambarClaro, borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.visibility_outlined, size: 16, color: GranjexCores.ambarQueimado),
            const SizedBox(width: 6),
            Flexible(
              child: Text(texto, style: const TextStyle(color: GranjexCores.ambarQueimado, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Foto ao lado dos campos; toque para ampliar.
class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.bytes, required this.altura});

  final Uint8List bytes;
  final double altura;

  Widget _imagem(BoxFit fit) => Image.memory(
        bytes,
        fit: fit,
        errorBuilder: (_, _, _) => const Center(child: Icon(Icons.image_not_supported_outlined, size: 48, color: GranjexCores.cinzaTexto)),
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Foto da anotação. Toque para ampliar.',
      child: InkWell(
        key: const Key('foto_imagem'),
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        onTap: () => showDialog<void>(
          context: context,
          builder: (ctx) => Dialog.fullscreen(
            child: Stack(children: [
              Positioned.fill(child: InteractiveViewer(maxScale: 6, child: _imagem(BoxFit.contain))),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filled(
                  key: const Key('foto_fechar_ampliada'),
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ]),
          ),
        ),
        child: Container(
          height: altura,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: GranjexCores.papel,
            borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
            border: Border.all(color: GranjexCores.linha),
          ),
          child: Stack(children: [
            Positioned.fill(child: _imagem(BoxFit.contain)),
            const Positioned(
              right: 8,
              bottom: 8,
              child: Icon(Icons.zoom_in, color: GranjexCores.cinzaTexto),
            ),
          ]),
        ),
      ),
    );
  }
}
