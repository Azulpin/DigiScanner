import 'package:flutter/material.dart';

const String kClavePrincipal = '__PRINCIPAL__';

/// 1. DIÁLOGO PARA COMBINAR INVENTARIOS (ej: comprar la colección de un amigo)
Future<void> mostrarDialogoCombinarInventarios(
  BuildContext context, {
  required List<String> otrosPerfiles,
  required void Function(String? origen, String? destino, bool borrarOrigen)
      onCombinar,
}) async {
  final opciones = [kClavePrincipal, ...otrosPerfiles];
  String origen = otrosPerfiles.isNotEmpty ? otrosPerfiles.first : kClavePrincipal;
  String destino = kClavePrincipal;
  bool borrarOrigen = true;

  String etiqueta(String k) => k == kClavePrincipal ? 'Principal' : k;

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final mismo = origen == destino;
        return AlertDialog(
          title: const Text('Combinar inventarios'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: origen,
                decoration: const InputDecoration(
                  labelText: 'Inventario a sumar (Origen)',
                ),
                items: opciones
                    .map((k) => DropdownMenuItem(value: k, child: Text(etiqueta(k))))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => origen = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: destino,
                decoration: const InputDecoration(
                  labelText: 'Inventario destino',
                ),
                items: opciones
                    .map((k) => DropdownMenuItem(value: k, child: Text(etiqueta(k))))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => destino = v);
                },
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: borrarOrigen,
                onChanged: (v) => setState(() => borrarOrigen = v ?? false),
                title: Text(
                  origen == kClavePrincipal
                      ? 'Vaciar Principal tras mover'
                      : 'Eliminar perfil "${etiqueta(origen)}" tras combinar',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              if (mismo)
                const Text(
                  'El origen y el destino deben ser distintos.',
                  style: TextStyle(color: Colors.red, fontSize: 12),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: mismo
                  ? null
                  : () {
                      onCombinar(
                        origen == kClavePrincipal ? null : origen,
                        destino == kClavePrincipal ? null : destino,
                        borrarOrigen,
                      );
                      Navigator.pop(ctx);
                    },
              child: const Text('Combinar'),
            ),
          ],
        );
      },
    ),
  );
}

/// 2. SHEET PARA CREAR UN NUEVO INVENTARIO TRANSFIRIENDO CARTAS DE OTRO
Future<void> mostrarSheetTransferirNuevoInventario(
  BuildContext context, {
  required Map<String, int> inventarioPrincipal,
  required Map<String, Map<String, int>> otrosInventarios,
  required Map<String, dynamic> catalogo,
  required String Function(String) formatearCarta,
  required Widget Function(String) miniaturaCarta,
  required void Function(
    String? origen,
    String nombreNuevo,
    Map<String, int> cartasAMover,
    bool restarDeOrigen,
  ) onConfirmar,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => _TransferirInventarioSheet(
      inventarioPrincipal: inventarioPrincipal,
      otrosInventarios: otrosInventarios,
      catalogo: catalogo,
      formatearCarta: formatearCarta,
      miniaturaCarta: miniaturaCarta,
      onConfirmar: onConfirmar,
    ),
  );
}

class _TransferirInventarioSheet extends StatefulWidget {
  final Map<String, int> inventarioPrincipal;
  final Map<String, Map<String, int>> otrosInventarios;
  final Map<String, dynamic> catalogo;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(
    String? origen,
    String nombreNuevo,
    Map<String, int> cartasAMover,
    bool restarDeOrigen,
  ) onConfirmar;

  const _TransferirInventarioSheet({
    required this.inventarioPrincipal,
    required this.otrosInventarios,
    required this.catalogo,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.onConfirmar,
  });

  @override
  State<_TransferirInventarioSheet> createState() =>
      _TransferirInventarioSheetState();
}

class _TransferirInventarioSheetState
    extends State<_TransferirInventarioSheet> {
  final _nombreCtrl = TextEditingController();
  final _busquedaCtrl = TextEditingController();
  String _origenKey = kClavePrincipal;
  String _busqueda = '';
  bool _restarDeOrigen = true;
  final Map<String, int> _seleccionadas = {};

  Map<String, int> get _invOrigen => _origenKey == kClavePrincipal
      ? widget.inventarioPrincipal
      : (widget.otrosInventarios[_origenKey] ?? {});

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _busquedaCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perfiles = [kClavePrincipal, ...widget.otrosInventarios.keys.toList()..sort()];
    final query = _busqueda.trim().toLowerCase();

    final codigos = _invOrigen.keys.where((c) {
      if (query.isEmpty) return true;
      final nombre =
          (widget.catalogo[c]?['nombre'] as String? ?? '').toLowerCase();
      return c.toLowerCase().contains(query) || nombre.contains(query);
    }).toList()
      ..sort();

    final totalMover = _seleccionadas.values.fold(0, (a, b) => a + b);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Transferir a nuevo inventario',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                FilledButton(
                  onPressed: totalMover == 0
                      ? null
                      : () {
                          final nombre = _nombreCtrl.text.trim();
                          if (nombre.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Escribe un nombre para el nuevo inventario'),
                              ),
                            );
                            return;
                          }
                          widget.onConfirmar(
                            _origenKey == kClavePrincipal ? null : _origenKey,
                            nombre,
                            _seleccionadas,
                            _restarDeOrigen,
                          );
                          Navigator.pop(context);
                        },
                  child: Text('Crear ($totalMover)'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nombreCtrl,
              decoration: const InputDecoration(
                labelText: 'Nombre del nuevo inventario (ej: Para Carlos)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _origenKey,
                    decoration: const InputDecoration(
                      labelText: 'Sacar cartas de',
                      isDense: true,
                    ),
                    items: perfiles
                        .map((k) => DropdownMenuItem(
                              value: k,
                              child: Text(k == kClavePrincipal ? 'Principal' : k),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _origenKey = v;
                          _seleccionadas.clear();
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Quitar de origen'),
                  selected: _restarDeOrigen,
                  onSelected: (v) => setState(() => _restarDeOrigen = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _busquedaCtrl,
              decoration: InputDecoration(
                hintText: 'Filtrar cartas...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onChanged: (v) => setState(() => _busqueda = v),
            ),
            const Divider(),
            Expanded(
              child: codigos.isEmpty
                  ? const Center(child: Text('No hay cartas disponibles.'))
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: codigos.length,
                      itemBuilder: (_, index) {
                        final cod = codigos[index];
                        final maxDisp = _invOrigen[cod] ?? 0;
                        final sel = _seleccionadas[cod] ?? 0;

                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: widget.miniaturaCarta(cod),
                          title: Text(widget.formatearCarta(cod)),
                          subtitle: Text('Disponibles: $maxDisp'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: sel <= 0
                                    ? null
                                    : () => setState(() {
                                          if (sel - 1 <= 0) {
                                            _seleccionadas.remove(cod);
                                          } else {
                                            _seleccionadas[cod] = sel - 1;
                                          }
                                        }),
                              ),
                              Text(
                                '$sel/$maxDisp',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: sel > 0 ? Colors.indigo : null,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: sel >= maxDisp
                                    ? null
                                    : () => setState(() {
                                          _seleccionadas[cod] = sel + 1;
                                        }),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3. DIÁLOGO PARA QUITAR LAS CARTAS DE ESTE DECK DE OTRO DECK (TRANSFERENCIA)
Future<void> mostrarDialogoQuitarDeOtroDeck(
  BuildContext context, {
  required String deckActualNombre,
  required Map<String, int> cartasDeckActual,
  required Map<String, Map<String, int>> todosLosDecks,
  required void Function(String deckObjetivo, Map<String, int> cartasAQuitar)
      onConfirmarResta,
}) async {
  final otrosDecks = todosLosDecks.keys
      .where((n) => n != deckActualNombre)
      .toList()
    ..sort();

  if (otrosDecks.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No tienes otros decks para comparar.')),
    );
    return;
  }

  String seleccionado = otrosDecks.first;

  int calcularCoincidencias(String objetivo) {
    final cartasObj = todosLosDecks[objetivo] ?? {};
    int total = 0;
    cartasDeckActual.forEach((cod, cant) {
      final enObj = cartasObj[cod] ?? 0;
      if (enObj > 0) total += enObj < cant ? enObj : cant;
    });
    return total;
  }

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final coincidencias = calcularCoincidencias(seleccionado);
        return AlertDialog(
          title: const Text('Quitar cartas de otro deck'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Si estás usando las cartas de "$deckActualNombre", elige de qué otro deck quieres restarlas:',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: seleccionado,
                decoration: const InputDecoration(labelText: 'Deck del que quitar'),
                items: otrosDecks
                    .map((n) => DropdownMenuItem(value: n, child: Text(n)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => seleccionado = v);
                },
              ),
              const SizedBox(height: 12),
              Text(
                coincidencias > 0
                    ? 'Se quitarán $coincidencias cartas coincidentes de "$seleccionado".'
                    : 'No hay cartas en común con "$seleccionado".',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: coincidencias > 0 ? Colors.orange : Colors.grey,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: coincidencias == 0
                  ? null
                  : () {
                      onConfirmarResta(seleccionado, cartasDeckActual);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Se quitaron $coincidencias cartas de "$seleccionado"',
                          ),
                        ),
                      );
                    },
              child: const Text('Quitar cartas'),
            ),
          ],
        );
      },
    ),
  );
}