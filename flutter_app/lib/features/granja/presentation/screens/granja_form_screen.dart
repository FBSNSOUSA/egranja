import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/features/granja/domain/entities/granja_form.dart';
import 'package:egranja_flutter/features/granja/presentation/providers/granja_provider.dart';

/// Tela de criacao/edicao de granja.
///
/// Campos: nome, endereco, cidade, estado, latitude, longitude.
/// Suporta captura de foto via image_picker e upload via /upload.
class GranjaFormScreen extends ConsumerStatefulWidget {
  const GranjaFormScreen({super.key, this.granjaId});

  /// Se nulo, cria nova granja. Se preenchido, edita granja existente.
  final String? granjaId;

  @override
  ConsumerState<GranjaFormScreen> createState() => _GranjaFormScreenState();
}

class _GranjaFormScreenState extends ConsumerState<GranjaFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nomeController = TextEditingController();
  final _enderecoController = TextEditingController();
  final _cidadeController = TextEditingController();
  final _estadoController = TextEditingController(text: 'MG');
  final _latitudeController = TextEditingController();
  final _longitudeController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _integradoraController = TextEditingController();
  final _codigoParceiroController = TextEditingController();
  final _codigoOesaController = TextEditingController();

  bool _isSubmitting = false;
  String? _fotoPath;

  bool get _isEditing => widget.granjaId != null;

  @override
  void initState() {
    super.initState();
    if (_isEditing) {
      _loadGranjaData();
    }
  }

  Future<void> _loadGranjaData() async {
    try {
      final repository = ref.read(granjaRepositoryProvider);
      final granja = await repository.fetchGranjaById(widget.granjaId!);
      if (!mounted) return;
      setState(() {
        _nomeController.text = granja.nome;
        _enderecoController.text = granja.endereco ?? '';
        _cidadeController.text = granja.cidade ?? '';
        _estadoController.text = granja.estado ?? 'MG';
        _telefoneController.text = granja.telefone ?? '';
        _integradoraController.text = granja.integradoraNome ?? '';
        _codigoParceiroController.text = granja.codigoParceiro ?? '';
        _codigoOesaController.text = granja.codigoEstabelecimentoOesa ?? '';
        if (granja.latitude != null) {
          _latitudeController.text =
              NumberUtils.formatInput(granja.latitude, maxDecimals: 6);
        }
        if (granja.longitude != null) {
          _longitudeController.text =
              NumberUtils.formatInput(granja.longitude, maxDecimals: 6);
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao carregar dados: ${mensagemDoErro(e)}'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _enderecoController.dispose();
    _cidadeController.dispose();
    _estadoController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    _telefoneController.dispose();
    _integradoraController.dispose();
    _codigoParceiroController.dispose();
    _codigoOesaController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 85,
    );
    if (image != null && mounted) {
      setState(() {
        _fotoPath = image.path;
      });
    }
  }

  Future<void> _takePhoto() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 85,
    );
    if (image != null && mounted) {
      setState(() {
        _fotoPath = image.path;
      });
    }
  }

  Future<String?> _uploadFoto() async {
    if (_fotoPath == null) return null;
    try {
      final apiClient = ref.read(apiClientProvider);
      final response = await apiClient.apiUpload(
        _fotoPath!,
        'image/jpeg',
        'granja_foto.jpg',
      );
      return response.data['url'] as String?;
    } catch (e) {
      debugPrint('[GranjaForm] Erro ao fazer upload: $e');
      return null;
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isSubmitting) return;

    setState(() => _isSubmitting = true);

    try {
      // Upload foto se selecionada
      if (_fotoPath != null) {
        await _uploadFoto();
      }

      final payload = GranjaFormPayload(
        nome: _nomeController.text.trim(),
        endereco: _enderecoController.text.trim().isEmpty
            ? null
            : _enderecoController.text.trim(),
        cidade: _cidadeController.text.trim().isEmpty
            ? null
            : _cidadeController.text.trim(),
        estado: _estadoController.text.trim().isEmpty
            ? null
            : _estadoController.text.trim().toUpperCase(),
        latitude: _latitudeController.text.trim().isNotEmpty
            ? NumberUtils.parseDecimal(_latitudeController.text)
            : null,
        longitude: _longitudeController.text.trim().isNotEmpty
            ? NumberUtils.parseDecimal(_longitudeController.text)
            : null,
        telefone: _telefoneController.text,
        integradoraNome: _integradoraController.text,
        codigoParceiro: _codigoParceiroController.text,
        codigoEstabelecimentoOesa: _codigoOesaController.text,
      );

      if (_isEditing) {
        final repository = ref.read(granjaRepositoryProvider);
        await repository.atualizarGranja(widget.granjaId!, payload);
      } else {
        await ref.read(granjaListProvider.notifier).criarGranja(payload);
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEditing
                ? 'Granja atualizada com sucesso!'
                : 'Granja criada com sucesso!',
          ),
          backgroundColor: AppColors.success,
        ),
      );

      context.pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro: ${mensagemDoErro(e)}'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
              // ── Foto da granja ─────────────────────────────────────
              Card(
                elevation: 1,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Foto da granja',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pickImage,
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Galeria'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _takePhoto,
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('Câmera'),
                            ),
                          ),
                        ],
                      ),
                      if (_fotoPath != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Foto selecionada',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.success,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ── Dados basicos ──────────────────────────────────────
              Card(
                elevation: 1,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Dados da granja',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Nome
                      TextFormField(
                        controller: _nomeController,
                        decoration: const InputDecoration(
                          labelText: 'Nome da granja *',
                          hintText: 'Ex: Granja São José',
                          prefixIcon: Icon(Icons.agriculture_outlined),
                        ),
                        textCapitalization: TextCapitalization.words,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Nome obrigatório';
                          }
                          if (v.trim().length > 200) {
                            return 'Máximo 200 caracteres';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),

                      // Endereco
                      TextFormField(
                        controller: _enderecoController,
                        decoration: const InputDecoration(
                          labelText: 'Endereço',
                          hintText: 'Ex: Rod. MG-050, Km 12',
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                        textCapitalization: TextCapitalization.sentences,
                      ),
                      const SizedBox(height: 16),

                      // Cidade + Estado
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: _cidadeController,
                              decoration: const InputDecoration(
                                labelText: 'Cidade',
                                hintText: 'Divinopolis',
                              ),
                              textCapitalization: TextCapitalization.words,
                              validator: (v) {
                                if (v != null && v.length > 100) {
                                  return 'Máximo 100 caracteres';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: TextFormField(
                              controller: _estadoController,
                              decoration: const InputDecoration(
                                labelText: 'UF',
                                hintText: 'MG',
                              ),
                              textCapitalization: TextCapitalization.characters,
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(2),
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[a-zA-Z]')),
                              ],
                              validator: (v) {
                                if (v != null &&
                                    v.isNotEmpty &&
                                    v.length != 2) {
                                  return 'UF 2 letras';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Telefone/Contato (D102: agora é salvo)
                      TextFormField(
                        key: const Key('granja_telefone'),
                        controller: _telefoneController,
                        decoration: const InputDecoration(
                          labelText: 'Telefone/Contato',
                          hintText: '(37) 99999-1234',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                        keyboardType: TextInputType.phone,
                        inputFormatters: [LengthLimitingTextInputFormatter(30)],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ── Integração (D102) ─────────────────────────────────
              Card(
                elevation: 1,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Integração',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Dados que aparecem na ficha do lote da integradora. '
                        'Deixe em branco se a granja for independente.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('granja_integradora'),
                        controller: _integradoraController,
                        decoration: const InputDecoration(
                          labelText: 'Integradora',
                          hintText: 'Ex: Seara, BRF, cooperativa',
                          prefixIcon: Icon(Icons.business_outlined),
                        ),
                        textCapitalization: TextCapitalization.words,
                        inputFormatters: [LengthLimitingTextInputFormatter(120)],
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('granja_codigo_parceiro'),
                        controller: _codigoParceiroController,
                        decoration: const InputDecoration(
                          labelText: 'Código do parceiro',
                          hintText: 'Código do produtor na integradora',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        inputFormatters: [LengthLimitingTextInputFormatter(40)],
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('granja_codigo_oesa'),
                        controller: _codigoOesaController,
                        decoration: const InputDecoration(
                          labelText: 'Código do estabelecimento no órgão estadual',
                          hintText: 'Código do cadastro na defesa agropecuária',
                          prefixIcon: Icon(Icons.verified_outlined),
                        ),
                        inputFormatters: [LengthLimitingTextInputFormatter(40)],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ── Localizacao ────────────────────────────────────────
              Card(
                elevation: 1,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Localização',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Latitude + Longitude
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _latitudeController,
                              decoration: const InputDecoration(
                                labelText: 'Latitude',
                                hintText: '-20,1389',
                              ),
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                                signed: true,
                              ),
                              inputFormatters: NumericInput.decimal(
                                decimalDigits: 6,
                                allowNegative: true,
                              ),
                              validator: Validators.decimal(
                                required: false,
                                allowZero: true,
                                allowNegative: true,
                                min: -90,
                                max: 90,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _longitudeController,
                              decoration: const InputDecoration(
                                labelText: 'Longitude',
                                hintText: '-44,8841',
                              ),
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                                signed: true,
                              ),
                              inputFormatters: NumericInput.decimal(
                                decimalDigits: 6,
                                allowNegative: true,
                              ),
                              validator: Validators.decimal(
                                required: false,
                                allowZero: true,
                                allowNegative: true,
                                min: -180,
                                max: 180,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // Dica de localizacao
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.infoLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline,
                              size: 16,
                              color: AppColors.info,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Informe as coordenadas para exibir a granja '
                                'no mapa. Você pode obter pelo GPS do celular.',
                                style:
                                    Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: AppColors.info,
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

              const SizedBox(height: 24),

              // ── Botao Salvar ───────────────────────────────────────
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.white,
                          ),
                        )
                      : Text(
                          _isEditing ? 'Salvar alterações' : 'Criar granja',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),

              const SizedBox(height: 32),
            ],
          ),
        ),
    );
  }
}

