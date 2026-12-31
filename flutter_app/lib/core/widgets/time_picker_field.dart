import 'package:flutter/material.dart';

/// Campo de formulário para escolher um horário, com a mesma aparência do
/// [DatePickerField] (rótulo flutuante, borda do tema e ícone à direita):
/// data e hora lado a lado ficam iguais. Abre o `showTimePicker` ao tocar.
class TimePickerField extends StatelessWidget {
  const TimePickerField({
    super.key,
    required this.label,
    required this.value,
    this.onChange,
    this.helperText,
    this.helpText,
    this.disabled = false,
  });

  /// Rótulo do campo.
  final String label;

  /// Horário escolhido.
  final TimeOfDay value;

  /// Chamado quando o usuário escolhe um horário.
  final ValueChanged<TimeOfDay>? onChange;

  /// Texto auxiliar abaixo do campo.
  final String? helperText;

  /// Título do seletor de horário (padrão: o rótulo).
  final String? helpText;

  /// Se `true`, desabilita a interação.
  final bool disabled;

  String _formatar(TimeOfDay h) => '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';

  Future<void> _abrir(BuildContext context) async {
    if (disabled) return;
    final h = await showTimePicker(
      context: context,
      initialTime: value,
      helpText: helpText ?? label,
      cancelText: 'Cancelar',
      confirmText: 'Confirmar',
    );
    if (h != null) onChange?.call(h);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label, campo de horário, ${_formatar(value)}',
      button: true,
      excludeSemantics: true,
      child: InkWell(
        onTap: disabled ? null : () => _abrir(context),
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            helperText: helperText,
            suffixIcon: Icon(
              Icons.schedule,
              color: disabled ? theme.disabledColor : theme.colorScheme.onSurfaceVariant,
            ),
            enabled: !disabled,
          ),
          child: Text(_formatar(value), style: theme.textTheme.bodyMedium),
        ),
      ),
    );
  }
}
