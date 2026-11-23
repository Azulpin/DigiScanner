import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../controllers/app_controller.dart';
import '../widgets/card_widgets.dart';
import 'ajustes_view.dart';
import 'transferencias_view.dart';
import 'ajustes_view.dart';

class InventoryView extends StatefulWidget {
  final AppController ctrl;
  final Map<String, int>? inventarioExterno;
  final bool soloLectura;
  final String? tituloExterno;

  const InventoryView({
    super.key,
    required this.ctrl,
    this.inventarioExterno,
    this.soloLectura = false,
    this.tituloExterno,
  });

  @override
  State<InventoryView> createState() => _InventoryViewState();
}

class _InventoryViewState extends State<InventoryView> {
  static const String _claveBD = '__BASE_DE_DATOS__';

  final TextEditingController _searchCtrl = TextEditingController();
  String _busqueda = '';
  bool _vistaCuadricula = false;
  bool _soloCopiaUnica = false;
  String? _perfilActivo;

  bool get _esBaseDeDatos => _perfilActivo == _claveBD;

  Map<String, int> get _invActual {
    if (widget.inventarioExterno != null) return widget.inventarioExterno!;
    if (_perfilActivo == null || _esBaseDeDatos) return widget.ctrl.inventario;
    return widget.ctrl.otrosInventarios[_perfilActivo] ?? {};
  }

  bool get _esSoloLectura => widget.soloLectura || _perfilActivo != null;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _extraerExpansion(String codigo) {
    final idx = codigo.indexOf('-');
    return idx == -1 ? 'OTROS' : codigo.substring(0, idx).toUpperCase();
  }

  int _compararExpansiones(String a, String b) {
    final reg = RegExp(r'^([A-Z]+)(\d*)$');
    final mA = reg.firstMatch(a);
    final mB = reg.firstMatch(b);
    if (mA == null || mB == null) return a.compareTo(b);

    final prefCmp = mA.group(1)!.compareTo(mB.group(1)!);
    if (prefCmp != 0) return prefCmp;

    final numA = int.tryParse(mA.group(2) ?? '') ?? 0;
    final numB = int.tryParse(mB.group(2) ?? '') ?? 0;
    return numA.compareTo(numB);
  }

  int _totalCartasEnCatalogo(String expansion) {
    int count = 0;
    for (final codigo in widget.ctrl.catalogo.keys) {
      if (_extraerExpansion(codigo) == expansion) count++;
    }
    return count;
  }

  Future<void> _compartirInventario() async {
    if (_esBaseDeDatos) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Cambia a Principal u otro perfil para compartir un inventario.'),
        ),
      );
      return;
    }
    try {
      final payload = {
        'version': 1,
        'tipo': 'inventario',
        'fecha': DateTime.now().toIso8601String(),
        'inventario': _invActual,
      };

      final dir = await getTemporaryDirectory();
      final fecha = DateTime.now().toIso8601String().substring(0, 10);
      final nombre = _perfilActivo ?? 'inventario';
      final file = File('${dir.path}/digimon_${nombre}_$fecha.json');
      await file.writeAsString(jsonEncode(payload));

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Inventario Digimon TCG ($nombre - $fecha)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al compartir inventario: $e')),
        );
      }
    }
  }

  Future<void> _abrirInventarioExterno() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null) return;

      final contenido = utf8.decode(await picked.readAsBytes());
      final data = jsonDecode(contenido) as Map<String, dynamic>;

      if (data['tipo'] != 'inventario') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Este archivo no es un inventario compartido.'),
            ),
          );
        }
        return;
      }

      final invExterno =
          Map<String, int>.from(data['inventario'] as Map? ?? {});
      if (!mounted) return;

      final ctrlText = TextEditingController();
      final nombrePerfil = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Inventario externo'),
          content: TextField(
            controller: ctrlText,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Guardar como perfil (ej: Carlos)',
              hintText: 'Déjalo vacío para solo ver',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Solo ver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrlText.text.trim()),
              child: const Text('Guardar perfil'),
            ),
          ],
        ),
      );

      if (nombrePerfil != null && nombrePerfil.isNotEmpty) {
        widget.ctrl.guardarOtroInventario(nombrePerfil, invExterno);
        setState(() => _perfilActivo = nombrePerfil);
        return;
      }

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => InventoryView(
            ctrl: widget.ctrl,
            inventarioExterno: invExterno,
            soloLectura: true,
            tituloExterno: 'Inventario externo',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al abrir inventario: $e')),
        );
      }
    }
  }

  Future<void> _importarRespaldo() async {
    try {
      final data = await widget.ctrl.seleccionarArchivoBackup();
      if (data == null) return;

      if (data['tipo'] != 'backup') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Este archivo no es un respaldo completo.')),
          );
        }
        return;
      }

      if (!mounted) return;
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restaurar respaldo'),
          content: const Text(
            'Esto reemplazará tus decks, estadísticas e inventario actuales por los del archivo. ¿Continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restaurar'),
            ),
          ],
        ),
      );

      if (confirmar != true) return;
      await widget.ctrl.restaurarDatosBackup(data);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Respaldo restaurado correctamente')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al leer el respaldo: $e')),
        );
      }
    }
  }

  Widget _construirListaExpansion(List<String> codigos) {
    final esInventarioPrincipal =
        widget.inventarioExterno == null && _perfilActivo == null;

    return Column(
      children: codigos.map((codigo) {
        final cantidad = _invActual[codigo] ?? 0;
        final maxCopias = widget.ctrl.maxCopiasCarta(codigo);
        final faltaEnBD = _esBaseDeDatos && cantidad == 0;
        final regla = widget.ctrl.infoReglaCarta(codigo);

        final enUso = esInventarioPrincipal ? widget.ctrl.copiasEnDecks(codigo) : 0;
        final disponibles = esInventarioPrincipal
            ? widget.ctrl.copiasDisponibles(codigo)
            : cantidad;

        return Opacity(
          opacity: faltaEnBD ? 0.45 : 1.0,
          child: ListTile(
            dense: true,
            leading: CardThumbnail(ctrl: widget.ctrl, codigo: codigo),
            title: Text(
              widget.ctrl.formatearCarta(codigo),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: (regla != null || enUso > 0)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (regla != null)
                        Text(
                          regla.texto,
                          style: TextStyle(
                            color: regla.color,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      if (enUso > 0)
                        Text(
                          widget.ctrl.descontarCartasEnDecks
                              ? '$enUso copias en uso ($disponibles libres)'
                              : '$enUso copias en uso',
                          style: TextStyle(
                            color: Colors.amber.shade700,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  )
                : null,
            trailing: _soloCopiaUnica
                ? Icon(
                    cantidad > 0
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: cantidad > 0 ? Colors.green : Colors.grey,
                    size: 22,
                  )
                : _esSoloLectura
                    ? Text(
                        '$cantidad/$maxCopias',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: faltaEnBD ? Colors.grey : null,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () =>
                                widget.ctrl.ajustarStockInventario(codigo, -1),
                          ),
                          Text(
                            '$cantidad/$maxCopias',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () =>
                                widget.ctrl.ajustarStockInventario(codigo, 1),
                          ),
                        ],
                      ),
          ),
        );
      }).toList(),
    );
  }

  Widget _construirCuadriculaExpansion(List<String> codigos) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          childAspectRatio: 0.71,
        ),
        itemCount: codigos.length,
        itemBuilder: (_, index) {
          final codigo = codigos[index];
          final cantidad = _invActual[codigo] ?? 0;
          final faltaEnBD = _esBaseDeDatos && cantidad == 0;
          final url = widget.ctrl.imagenCarta(codigo);
          final regla = widget.ctrl.infoReglaCarta(codigo);

          return GestureDetector(
            onTap: () => mostrarBurbujaCarta(context, widget.ctrl, codigo),
            child: Opacity(
              opacity: faltaEnBD ? 0.35 : 1.0,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: url != null && url.isNotEmpty
                        ? Image.network(
                            url,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: Colors.grey.shade800,
                              alignment: Alignment.center,
                              child: Text(
                                codigo,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 10),
                              ),
                            ),
                          )
                        : Container(
                            color: Colors.grey.shade800,
                            alignment: Alignment.center,
                            child: Text(
                              codigo,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 10),
                            ),
                          ),
                  ),
                  if (regla != null)
                    Positioned(
                      left: 4,
                      top: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: regla.color.withAlpha(220),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          regla.corto,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 9,
                          ),
                        ),
                      ),
                    ),
                  if (!_soloCopiaUnica && cantidad > 0)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.white70, width: 1),
                        ),
                        child: Text(
                          'x$cantidad',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_perfilActivo != null &&
        !_esBaseDeDatos &&
        !widget.ctrl.otrosInventarios.containsKey(_perfilActivo)) {
      _perfilActivo = null;
    }

    final query = _busqueda.trim().toLowerCase();
    final Iterable<String> fuenteCodigos =
        _esBaseDeDatos ? widget.ctrl.catalogo.keys : _invActual.keys;

    final codigosFiltrados = fuenteCodigos.where((codigo) {
      if (query.isEmpty) return true;
      final nombre = (widget.ctrl.catalogo[codigo]?['nombre'] as String? ?? '')
          .toLowerCase();
      return codigo.toLowerCase().contains(query) || nombre.contains(query);
    }).toList()
      ..sort();

    final Map<String, List<String>> porExpansion = {};
    for (final codigo in codigosFiltrados) {
      final exp = _extraerExpansion(codigo);
      porExpansion.putIfAbsent(exp, () => []).add(codigo);
    }

    final expansionesOrdenadas = porExpansion.keys.toList()
      ..sort(_compararExpansiones);

    final totalCopias = _invActual.values.fold(0, (a, b) => a + b);
    final totalUnicas = _invActual.length;
    final otrosNombres = widget.ctrl.otrosInventarios.keys.toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.tituloExterno != null
              ? '${widget.tituloExterno} ($totalCopias)'
              : _esBaseDeDatos
                  ? 'Base de datos (${widget.ctrl.catalogo.length})'
                  : _perfilActivo != null
                      ? '$_perfilActivo ($totalCopias)'
                      : _soloCopiaUnica
                          ? 'Colección ($totalUnicas únicas)'
                          : 'Inventario ($totalCopias)',
        ),
        actions: [
          IconButton(
            tooltip: _soloCopiaUnica
                ? 'Cambiar a total de copias'
                : 'Mostrar copia única (colección)',
            icon: Icon(
              _soloCopiaUnica ? Icons.filter_1 : Icons.layers_outlined,
              color: _soloCopiaUnica
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            onPressed: () =>
                setState(() => _soloCopiaUnica = !_soloCopiaUnica),
          ),
          IconButton(
            tooltip: _vistaCuadricula ? 'Ver lista' : 'Ver cuadrícula',
            icon: Icon(_vistaCuadricula ? Icons.list : Icons.grid_view),
            onPressed: () =>
                setState(() => _vistaCuadricula = !_vistaCuadricula),
          ),
          if (!widget.soloLectura)
            PopupMenuButton<String>(
              tooltip: 'Opciones de inventario y respaldo',
              icon: const Icon(Icons.more_vert),
              onSelected: (opcion) {
                if (opcion == 'share_inv') _compartirInventario();
                if (opcion == 'open_inv') _abrirInventarioExterno();
                if (opcion == 'backup_out') {
                  widget.ctrl.exportarRespaldoCompleto();
                }
                if (opcion == 'ajustes') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AjustesView(ctrl: widget.ctrl),
                    ),
                  );
                }
                if (opcion == 'backup_in') _importarRespaldo();
                if (opcion == 'merge_inv') {
                  mostrarDialogoCombinarInventarios(
                    context,
                    otrosPerfiles:
                        widget.ctrl.otrosInventarios.keys.toList()..sort(),
                    onCombinar: widget.ctrl.combinarInventarios,
                  );
                }
                if (opcion == 'transfer_inv') {
                  mostrarSheetTransferirNuevoInventario(
                    context,
                    inventarioPrincipal: widget.ctrl.inventario,
                    otrosInventarios: widget.ctrl.otrosInventarios,
                    catalogo: widget.ctrl.catalogo,
                    formatearCarta: widget.ctrl.formatearCarta,
                    miniaturaCarta: (c) =>
                        CardThumbnail(ctrl: widget.ctrl, codigo: c),
                    onConfirmar: widget.ctrl.transferirACrearInventario,
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'share_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.share),
                    title: Text('Compartir inventario actual'),
                  ),
                ),
                PopupMenuItem(
                  value: 'open_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.folder_shared),
                    title: Text('Abrir / guardar otro inventario'),
                  ),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'merge_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.merge_type),
                    title: Text('Combinar inventarios'),
                  ),
                ),
                PopupMenuItem(
                  value: 'transfer_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.drive_file_move_outline),
                    title: Text('Crear inventario transfiriendo'),
                  ),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'backup_out',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.cloud_download_outlined),
                    title: Text('Exportar respaldo completo'),
                  ),
                ),
                PopupMenuItem(
                  value: 'backup_in',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.restore),
                    title: Text('Restaurar respaldo'),
                  ),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'ajustes',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.settings),
                    title: Text('Ajustes'),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          if (!widget.soloLectura)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  ChoiceChip(
                    label: const Text('Principal'),
                    selected: _perfilActivo == null,
                    onSelected: (_) => setState(() => _perfilActivo = null),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      avatar: const Icon(Icons.menu_book, size: 16),
                      label: const Text('Base de datos'),
                      selected: _esBaseDeDatos,
                      onSelected: (_) =>
                          setState(() => _perfilActivo = _claveBD),
                    ),
                  ),
                  ...otrosNombres.map((nombre) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: InputChip(
                          label: Text(nombre),
                          selected: _perfilActivo == nombre,
                          onSelected: (_) =>
                              setState(() => _perfilActivo = nombre),
                          onDeleted: () {
                            widget.ctrl.eliminarOtroInventario(nombre);
                            if (_perfilActivo == nombre) {
                              setState(() => _perfilActivo = null);
                            }
                          },
                        ),
                      )),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar por nombre o código (ej: Keramon, BT2)...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _busqueda.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _busqueda = '');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
              onChanged: (val) => setState(() => _busqueda = val),
            ),
          ),
          Expanded(
            child: (!_esBaseDeDatos && _invActual.isEmpty)
                ? const Center(child: Text('Este inventario está vacío.'))
                : expansionesOrdenadas.isEmpty
                    ? const Center(
                        child: Text(
                            'No hay cartas que coincidan con la búsqueda.'),
                      )
                    : ListView.builder(
                        itemCount: expansionesOrdenadas.length,
                        itemBuilder: (_, index) {
                          final exp = expansionesOrdenadas[index];
                          final codigos = porExpansion[exp]!;
                          final copiasEnExp = codigos.fold(
                              0, (sum, c) => sum + (_invActual[c] ?? 0));
                          final tengoUnicasEnExp = codigos
                              .where((c) => (_invActual[c] ?? 0) > 0)
                              .length;
                          final totalCatalogoExp = _totalCartasEnCatalogo(exp);

                          final subtitulo = _esBaseDeDatos
                              ? 'Tienes $tengoUnicasEnExp / ${codigos.length} cartas'
                              : _soloCopiaUnica
                                  ? '${codigos.length}${totalCatalogoExp > 0 ? ' / $totalCatalogoExp' : ''} únicas'
                                  : '$copiasEnExp cartas (${codigos.length} únicas)';

                          final expandirAuto = query.isNotEmpty &&
                              (!_esBaseDeDatos ||
                                  codigosFiltrados.length <= 60);

                          return ExpansionTile(
                            key: ValueKey(
                                'exp_${_perfilActivo}_${exp}_$expandirAuto'),
                            initiallyExpanded: expandirAuto,
                            title: Text(
                              exp,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            subtitle: Text(subtitulo),
                            children: [
                              _vistaCuadricula
                                  ? _construirCuadriculaExpansion(codigos)
                                  : _construirListaExpansion(codigos),
                            ],
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}