import 'package:flutter/material.dart';

/// Parsea texto con formato "4 BT2-053", "x4 BT2-053", "BT2-053 x4", etc.
/// Devuelve el nombre detectado (si había comentario "// Digimon Deck: ...") y el mapa de cartas.
({String? nombreDetectado, Map<String, int> cartas}) parsearCodigoDeck(
    String texto) {
  String? nombreDetectado;
  final Map<String, int> cartas = {};

  final regCodigo = RegExp(
    r'\b((?:(?:BT|EX|RB)\d{1,2}-\d{3}|ST\d{1,2}-\d{2}|(?:P|LM)-\d{3}))\b',
    caseSensitive: false,
  );
  final regCantidadAntes = RegExp(r'^\s*x?(\d{1,2})\s*x?\s+');
  final regCantidadDespues = RegExp(r'\s+x?(\d{1,2})\s*$');

  for (final lineaRaw in texto.split('\n')) {
    final linea = lineaRaw.trim();
    if (linea.isEmpty) continue;

    if (linea.startsWith('//') && linea.toLowerCase().contains('deck:')) {
      final idx = linea.indexOf(':');
      final posibleNombre = linea.substring(idx + 1).trim();
      if (posibleNombre.isNotEmpty) nombreDetectado = posibleNombre;
      continue;
    }
    if (linea.startsWith('#') || linea.startsWith('//')) continue;

    final matchCod = regCodigo.firstMatch(linea);
    if (matchCod == null) continue;

    final codigo = matchCod.group(1)!.toUpperCase();
    int cantidad = 1;

    final mAntes = regCantidadAntes.firstMatch(linea);
    final mDespues = regCantidadDespues.firstMatch(linea);
    if (mAntes != null) {
      cantidad = int.tryParse(mAntes.group(1)!) ?? 1;
    } else if (mDespues != null) {
      cantidad = int.tryParse(mDespues.group(1)!) ?? 1;
    }

    cartas[codigo] = (cartas[codigo] ?? 0) + cantidad;
  }

  return (nombreDetectado: nombreDetectado, cartas: cartas);
}

/// Diálogo reutilizable para importar un Deck o una Receta pegando código
Future<({String nombre, Map<String, int> cartas})?> mostrarDialogoImportarCodigo(
  BuildContext context, {
  required String titulo,
}) async {
  final nombreCtrl = TextEditingController();
  final codigoCtrl = TextEditingController();

  return showDialog<({String nombre, Map<String, int> cartas})>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nombreCtrl,
              decoration: const InputDecoration(
                labelText: 'Nombre (opcional si viene en el código)',
                hintText: 'Ej: Beelzemon X',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: codigoCtrl,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Pega el código del deck',
                hintText: '4 BT2-053\n2 EX6-011\n...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final parsed = parsearCodigoDeck(codigoCtrl.text);
            if (parsed.cartas.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('No se detectaron códigos válidos de cartas.'),
                ),
              );
              return;
            }
            final nombreFinal = nombreCtrl.text.trim().isNotEmpty
                ? nombreCtrl.text.trim()
                : (parsed.nombreDetectado ?? 'Receta sin nombre');
            Navigator.pop(ctx, (nombre: nombreFinal, cartas: parsed.cartas));
          },
          child: const Text('Importar'),
        ),
      ],
    ),
  );
}

// ============================================================================
// PESTAÑA: VER RECETAS
// ============================================================================
class RecetasTab extends StatelessWidget {
  final Map<String, Map<String, int>> recetas;
  final Map<String, int> inventarioPrincipal;
  final Map<String, Map<String, int>> otrosInventarios;
  final Map<String, dynamic> catalogo;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(String codigo) onVerCarta;
  final void Function(String nombre) onEliminarReceta;

  const RecetasTab({
    super.key,
    required this.recetas,
    required this.inventarioPrincipal,
    required this.otrosInventarios,
    required this.catalogo,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.onVerCarta,
    required this.onEliminarReceta,
  });

  void _abrirDetalleReceta(BuildContext context, String nombre) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => RecetaDetailSheet(
        nombre: nombre,
        cartas: recetas[nombre] ?? {},
        inventarioPrincipal: inventarioPrincipal,
        otrosInventarios: otrosInventarios,
        catalogo: catalogo,
        formatearCarta: formatearCarta,
        miniaturaCarta: miniaturaCarta,
        onVerCarta: onVerCarta,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nombres = recetas.keys.toList()..sort();

    if (nombres.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No tienes recetas guardadas.\nPulsa el icono de pegar código arriba para añadir un deck que quieras armar.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: nombres.length,
      itemBuilder: (context, index) {
        final nombre = nombres[index];
        final cartas = recetas[nombre]!;
        int necesarias = 0;
        int tengoPrincipal = 0;

        cartas.forEach((cod, cant) {
          necesarias += cant;
          final enInv = inventarioPrincipal[cod] ?? 0;
          tengoPrincipal += enInv > cant ? cant : enInv;
        });

        final faltan = necesarias - tengoPrincipal;

        return ListTile(
          leading: Icon(
            faltan == 0 ? Icons.check_circle : Icons.receipt_long,
            color: faltan == 0 ? Colors.green : Colors.indigo,
          ),
          title: Text(nombre,
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
            'Principal: $tengoPrincipal / $necesarias cartas${faltan > 0 ? ' (faltan $faltan)' : ' ¡Completa!'}',
          ),
          onTap: () => _abrirDetalleReceta(context, nombre),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => onEliminarReceta(nombre),
          ),
        );
      },
    );
  }
}

// ============================================================================
// DETALLE DE RECETA CON COMPARADOR MULTI-INVENTARIO
// ============================================================================
class RecetaDetailSheet extends StatefulWidget {
  final String nombre;
  final Map<String, int> cartas;
  final Map<String, int> inventarioPrincipal;
  final Map<String, Map<String, int>> otrosInventarios;
  final Map<String, dynamic> catalogo;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(String codigo) onVerCarta;

  const RecetaDetailSheet({
    super.key,
    required this.nombre,
    required this.cartas,
    required this.inventarioPrincipal,
    required this.otrosInventarios,
    required this.catalogo,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.onVerCarta,
  });

  @override
  State<RecetaDetailSheet> createState() => _RecetaDetailSheetState();
}

class _RecetaDetailSheetState extends State<RecetaDetailSheet> {
  static const String _clavePrincipal = '__PRINCIPAL__';
  late Set<String> _seleccionados;
  bool _soloFaltantes = false;

  @override
  void initState() {
    super.initState();
    _seleccionados = {_clavePrincipal};
  }

  bool _esDigiEgg(String codigo) {
    final tipo =
        (widget.catalogo[codigo]?['tipo'] as String? ?? '').toLowerCase();
    return tipo == 'digi-egg';
  }

  int _cantidadEnSeleccionados(String codigo) {
    int total = 0;
    if (_seleccionados.contains(_clavePrincipal)) {
      total += widget.inventarioPrincipal[codigo] ?? 0;
    }
    for (final perfil in widget.otrosInventarios.keys) {
      if (_seleccionados.contains(perfil)) {
        total += widget.otrosInventarios[perfil]?[codigo] ?? 0;
      }
    }
    return total;
  }

  String? _desglosePorPerfil(String codigo) {
    if (_seleccionados.length <= 1) return null;
    final partes = <String>[];
    if (_seleccionados.contains(_clavePrincipal)) {
      final c = widget.inventarioPrincipal[codigo] ?? 0;
      if (c > 0) partes.add('Principal: $c');
    }
    for (final perfil in widget.otrosInventarios.keys) {
      if (_seleccionados.contains(perfil)) {
        final c = widget.otrosInventarios[perfil]?[codigo] ?? 0;
        if (c > 0) partes.add('$perfil: $c');
      }
    }
    return partes.isEmpty ? null : partes.join(' • ');
  }

  void _seleccionarTodos() {
    setState(() {
      _seleccionados = {_clavePrincipal, ...widget.otrosInventarios.keys};
    });
  }

  Widget _construirSeccion(String titulo, List<String> codigos) {
    final filtrados = _soloFaltantes
        ? codigos
            .where((c) => _cantidadEnSeleccionados(c) < (widget.cartas[c] ?? 0))
            .toList()
        : codigos;

    if (filtrados.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            titulo,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        ...filtrados.map((codigo) {
          final necesarias = widget.cartas[codigo]!;
          final tengo = _cantidadEnSeleccionados(codigo);
          final desglose = _desglosePorPerfil(codigo);

          final Color colorBadge = tengo >= necesarias
              ? Colors.green
              : tengo > 0
                  ? Colors.orange
                  : Colors.red;

          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: widget.miniaturaCarta(codigo),
            title: Text(widget.formatearCarta(codigo)),
            subtitle: desglose != null
                ? Text(desglose, style: const TextStyle(fontSize: 12))
                : null,
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colorBadge.withAlpha(35),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colorBadge),
              ),
              child: Text(
                '$tengo/$necesarias',
                style: TextStyle(
                  color: colorBadge,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final codigos = widget.cartas.keys.toList()..sort();
    final digiEggs = codigos.where(_esDigiEgg).toList();
    final mainDeck = codigos.where((c) => !_esDigiEgg(c)).toList();

    int totalNecesarias = 0;
    int totalCubiertas = 0;
    widget.cartas.forEach((cod, nec) {
      totalNecesarias += nec;
      final tengo = _cantidadEnSeleccionados(cod);
      totalCubiertas += tengo > nec ? nec : tengo;
    });
    final faltan = totalNecesarias - totalCubiertas;

    final otrosNombres = widget.otrosInventarios.keys.toList()..sort();
    final todosActivos =
        _seleccionados.length == (1 + otrosNombres.length);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, scrollController) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.nombre,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Tienes $totalCubiertas / $totalNecesarias${faltan > 0 ? ' • Faltan $faltan' : ' • ¡Completa!'}',
                        style: TextStyle(
                          color: faltan == 0 ? Colors.green : Colors.orange,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                FilterChip(
                  label: const Text('Solo faltantes'),
                  selected: _soloFaltantes,
                  onSelected: (v) => setState(() => _soloFaltantes = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Selector de inventarios a comparar
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (otrosNombres.isNotEmpty) ...[
                    ActionChip(
                      label: Text(todosActivos ? 'Solo Principal' : 'Todos'),
                      onPressed: () {
                        if (todosActivos) {
                          setState(() => _seleccionados = {_clavePrincipal});
                        } else {
                          _seleccionarTodos();
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                  FilterChip(
                    label: const Text('Principal'),
                    selected: _seleccionados.contains(_clavePrincipal),
                    onSelected: (sel) {
                      setState(() {
                        if (sel) {
                          _seleccionados.add(_clavePrincipal);
                        } else if (_seleccionados.length > 1) {
                          _seleccionados.remove(_clavePrincipal);
                        }
                      });
                    },
                  ),
                  ...otrosNombres.map((perfil) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FilterChip(
                          label: Text(perfil),
                          selected: _seleccionados.contains(perfil),
                          onSelected: (sel) {
                            setState(() {
                              if (sel) {
                                _seleccionados.add(perfil);
                              } else if (_seleccionados.length > 1) {
                                _seleccionados.remove(perfil);
                              }
                            });
                          },
                        ),
                      )),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: ListView(
                controller: scrollController,
                children: [
                  if (digiEggs.isNotEmpty)
                    _construirSeccion('Digi-Egg', digiEggs),
                  if (mainDeck.isNotEmpty)
                    _construirSeccion('Main Deck', mainDeck),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}