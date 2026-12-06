import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Cores da marca Granjex (brand/tokens.json) usadas nas telas de conta,
/// cooperados e cobrança. O tema geral do app continua em `AppColors`; o
/// pacote de marca troca a paleta global em paralelo.
class GxCores {
  GxCores._();

  static const verdeCampo = Color(0xFF1B6E3A);
  static const verdeMata = Color(0xFF0E3B21);
  static const verdeBroto = Color(0xFFE3F1E6);
  static const ambar = Color(0xFFF2A51A);
  static const ambarQueimado = Color(0xFF8F4A00);
  static const ambarClaro = Color(0xFFFFF1D6);
  static const tinta = Color(0xFF17201B);
  static const cinzaTexto = Color(0xFF525D56);
  static const cinzaBorda = Color(0xFF7A847E);
  static const linha = Color(0xFFD3DAD5);
  static const papel = Color(0xFFF6F7F3);
  static const erro = Color(0xFFB42318);
  static const erroFundo = Color(0xFFFDECEA);
  static const info = Color(0xFF1D5FA6);
  static const infoFundo = Color(0xFFE7F0FA);
}

final _brl = NumberFormat.currency(locale: 'pt_BR', symbol: r'R$', decimalDigits: 2);
final _data = DateFormat('dd/MM/yyyy');
const _meses = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];

/// "R$ 1.234,56" a partir de centavos.
String formatarCentavos(int centavos) => _brl.format(centavos / 100);

/// dd/MM/aaaa (aceita null → "—").
String formatarData(DateTime? d) => d == null ? '—' : _data.format(d.toLocal());

/// "dezembro de 2026".
String formatarMesAno(DateTime? d) => d == null ? '—' : '${_meses[d.month - 1]} de ${d.year}';

/// Lê "AAAA-MM-DD" ou ISO 8601; datas sem hora ficam no dia civil local.
DateTime? lerData(Object? v) {
  if (v is! String || v.isEmpty) return null;
  final s = v.length == 10 ? '${v}T00:00:00' : v;
  return DateTime.tryParse(s);
}

/// Faixa do plano: "Até 5 galpões" / "Galpões ilimitados".
String faixaGalpoes(int? max) {
  if (max == null) return 'Galpões ilimitados';
  return max == 1 ? 'Até 1 galpão' : 'Até $max galpões';
}

String plural(int n, String um, String varios) => n == 1 ? '1 $um' : '$n $varios';

/// Somente dígitos.
String soDigitos(String s) => s.replaceAll(RegExp(r'\D'), '');

/// Valida CPF (11) ou CNPJ (14) pelos dígitos verificadores.
bool documentoValido(String raw) {
  final d = soDigitos(raw);
  if (d.length == 11) return _cpfValido(d);
  if (d.length == 14) return _cnpjValido(d);
  return false;
}

bool _cpfValido(String d) {
  if (RegExp(r'^(\d)\1{10}$').hasMatch(d)) return false;
  int dv(int len) {
    var soma = 0;
    for (var i = 0; i < len; i++) {
      soma += int.parse(d[i]) * (len + 1 - i);
    }
    final r = (soma * 10) % 11;
    return r == 10 ? 0 : r;
  }

  return dv(9) == int.parse(d[9]) && dv(10) == int.parse(d[10]);
}

bool _cnpjValido(String d) {
  if (RegExp(r'^(\d)\1{13}$').hasMatch(d)) return false;
  int dv(int len) {
    final pesos = len == 12
        ? [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]
        : [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    var soma = 0;
    for (var i = 0; i < len; i++) {
      soma += int.parse(d[i]) * pesos[i];
    }
    final r = soma % 11;
    return r < 2 ? 0 : 11 - r;
  }

  return dv(12) == int.parse(d[12]) && dv(13) == int.parse(d[13]);
}

/// Máscara de CPF (000.000.000-00) ou CNPJ (00.000.000/0000-00) conforme a
/// quantidade de dígitos.
class DocumentoInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var d = soDigitos(newValue.text);
    if (d.length > 14) d = d.substring(0, 14);
    final out = StringBuffer();
    final cpf = d.length <= 11;
    for (var i = 0; i < d.length; i++) {
      if (cpf) {
        if (i == 3 || i == 6) out.write('.');
        if (i == 9) out.write('-');
      } else {
        if (i == 2 || i == 5) out.write('.');
        if (i == 8) out.write('/');
        if (i == 12) out.write('-');
      }
      out.write(d[i]);
    }
    final t = out.toString();
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// Tom visual de um selo/faixa.
enum GxTom { sucesso, aviso, erro, info, neutro, destaque }

({Color fundo, Color texto, IconData icone}) estiloTom(GxTom tom) {
  switch (tom) {
    case GxTom.sucesso:
      return (fundo: GxCores.verdeBroto, texto: GxCores.verdeMata, icone: Icons.check_circle_outline);
    case GxTom.aviso:
      return (fundo: GxCores.ambarClaro, texto: GxCores.ambarQueimado, icone: Icons.warning_amber_rounded);
    case GxTom.erro:
      return (fundo: GxCores.erroFundo, texto: GxCores.erro, icone: Icons.block_outlined);
    case GxTom.info:
      return (fundo: GxCores.infoFundo, texto: GxCores.info, icone: Icons.info_outline);
    case GxTom.destaque:
      return (fundo: GxCores.ambar, texto: GxCores.tinta, icone: Icons.star_outline);
    case GxTom.neutro:
      return (fundo: const Color(0xFFEDEFEC), texto: GxCores.cinzaTexto, icone: Icons.circle_outlined);
  }
}

/// Selo compacto (chip de status) com ícone e texto, nunca só cor.
class GxSelo extends StatelessWidget {
  const GxSelo(this.texto, {super.key, this.tom = GxTom.neutro, this.icone});

  final String texto;
  final GxTom tom;
  final IconData? icone;

  @override
  Widget build(BuildContext context) {
    final e = estiloTom(tom);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: e.fundo, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone ?? e.icone, size: 14, color: e.texto),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              texto,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: e.texto, fontSize: 12, fontWeight: FontWeight.w600, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Faixa de aviso (sempre com ícone e texto).
class GxFaixa extends StatelessWidget {
  const GxFaixa({
    super.key,
    required this.tom,
    required this.titulo,
    this.texto,
    this.acao,
    this.onAcao,
    this.icone,
  });

  final GxTom tom;
  final String titulo;
  final String? texto;
  final String? acao;
  final VoidCallback? onAcao;
  final IconData? icone;

  @override
  Widget build(BuildContext context) {
    final e = estiloTom(tom);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: e.fundo,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: e.texto.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icone ?? e.icone, color: e.texto, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(color: e.texto, fontWeight: FontWeight.w700, fontSize: 15)),
                if (texto != null) ...[
                  const SizedBox(height: 2),
                  Text(texto!, style: TextStyle(color: e.texto, fontSize: 14, height: 1.35)),
                ],
              ],
            ),
          ),
          if (acao != null && onAcao != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAcao,
              style: TextButton.styleFrom(foregroundColor: e.texto, visualDensity: VisualDensity.compact),
              child: Text(acao!, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Cartão de seção com título, subtítulo opcional e ação à direita.
class GxSecao extends StatelessWidget {
  const GxSecao({
    super.key,
    required this.titulo,
    this.subtitulo,
    this.acao,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final String titulo;
  final String? subtitulo;
  final Widget? acao;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: GxCores.linha),
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo,
                          style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700, color: GxCores.tinta)),
                      if (subtitulo != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitulo!,
                            style: theme.textTheme.bodySmall?.copyWith(color: GxCores.cinzaTexto, fontSize: 13)),
                      ],
                    ],
                  ),
                ),
                ?acao,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Corpo de tela com largura máxima (fica bonito no desktop) e rolagem.
class GxPagina extends StatelessWidget {
  const GxPagina({super.key, required this.children, this.maxWidth = 980, this.onRefresh});

  final List<Widget> children;
  final double maxWidth;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final largura = MediaQuery.sizeOf(context).width;
    final h = largura < 600 ? 16.0 : 24.0;
    final lista = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: h, vertical: 20),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
    return ColoredBox(
      color: GxCores.papel,
      child: onRefresh == null ? lista : RefreshIndicator(onRefresh: onRefresh!, child: lista),
    );
  }
}

/// Tema das telas de conta e cobrança.
///
/// O tema global estica botões preenchidos/contornados na largura toda
/// (`minimumSize` infinito, pensado para formulários do campo). Aqui os
/// botões ficam do tamanho do conteúdo, para caber em linhas, cartões e
/// diálogos; quem quer largura total usa `SizedBox(width: double.infinity)`.
/// Diálogos abertos dentro desta árvore herdam o tema (showDialog captura).
class GxTema extends StatelessWidget {
  const GxTema({super.key, required this.child});

  final Widget child;

  static ButtonStyle? _compacto(ButtonStyle? s) =>
      (s ?? const ButtonStyle()).copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 12)),
        textStyle: WidgetStatePropertyAll(
            (s?.textStyle?.resolve(const <WidgetState>{}) ?? const TextStyle()).copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Theme(
      data: t.copyWith(
        filledButtonTheme: FilledButtonThemeData(style: _compacto(t.filledButtonTheme.style)),
        elevatedButtonTheme: ElevatedButtonThemeData(style: _compacto(t.elevatedButtonTheme.style)),
        outlinedButtonTheme: OutlinedButtonThemeData(style: _compacto(t.outlinedButtonTheme.style)),
      ),
      child: child,
    );
  }
}

/// Cabeçalho de página (título grande + descrição).
class GxCabecalho extends StatelessWidget {
  const GxCabecalho({super.key, required this.titulo, this.descricao, this.acao});

  final String titulo;
  final String? descricao;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo,
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: GxCores.verdeMata)),
        if (descricao != null) ...[
          const SizedBox(height: 4),
          Text(descricao!, style: theme.textTheme.bodyMedium?.copyWith(color: GxCores.cinzaTexto)),
        ],
      ],
    );
    if (acao == null) return textos;
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 560) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [textos, const SizedBox(height: 12), Align(alignment: Alignment.centerLeft, child: acao!)],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [Expanded(child: textos), const SizedBox(width: 16), acao!],
      );
    });
  }
}

/// Estado vazio compacto para dentro de cartões.
class GxVazio extends StatelessWidget {
  const GxVazio({super.key, required this.icone, required this.titulo, this.texto, this.acao});

  final IconData icone;
  final String titulo;
  final String? texto;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(color: GxCores.verdeBroto, shape: BoxShape.circle),
            child: Icon(icone, color: GxCores.verdeCampo, size: 30),
          ),
          const SizedBox(height: 12),
          Text(titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: GxCores.tinta)),
          if (texto != null) ...[
            const SizedBox(height: 4),
            Text(texto!, textAlign: TextAlign.center, style: const TextStyle(color: GxCores.cinzaTexto)),
          ],
          if (acao != null) ...[const SizedBox(height: 14), acao!],
        ],
      ),
    );
  }
}

/// Erro de carregamento com botão de tentar de novo.
class GxErro extends StatelessWidget {
  const GxErro({super.key, required this.mensagem, required this.onRetry});

  final String mensagem;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 48, color: GxCores.cinzaTexto),
              const SizedBox(height: 12),
              Text(mensagem, textAlign: TextAlign.center, style: const TextStyle(color: GxCores.tinta, fontSize: 15)),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar de novo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Snackbar padrão de sucesso/erro.
void mostrarMensagem(BuildContext context, String texto, {bool erro = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: erro ? GxCores.erro : GxCores.verdeMata,
      behavior: SnackBarBehavior.floating,
    ));
}

/// Diálogo de confirmação.
Future<bool> confirmar(
  BuildContext context, {
  required String titulo,
  required String texto,
  String confirmarLabel = 'Confirmar',
  bool destrutivo = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text(texto)),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Voltar')),
        FilledButton(
          style: destrutivo ? FilledButton.styleFrom(backgroundColor: GxCores.erro) : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmarLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}
