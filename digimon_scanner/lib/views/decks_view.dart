import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../controllers/app_controller.dart';
import '../widgets/card_widgets.dart';
import 'recetas_view.dart';
import 'transferencias_view.dart';

class DecksView extends StatelessWidget {
  final AppController ctrl;

  const DecksView({super.key, required this.ctrl});

  void _abrirDetalleDeck(BuildContext context, String nombre) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DeckDetailSheet(ctrl: ctrl, nombre: nombre),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nombres = ctrl.decks.keys.toList()..sort();

    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (tabContext) => Scaffold(
          appBar: AppBar(
            title: const Text('Decks y Recetas'),
            actions: [
              IconButton(
                tooltip: 'Importar desde código',
                icon: const Icon(Icons.paste),
                onPressed: () async {
                  final tabIndex = DefaultTabController.of(tabContext).index;
                  final esDeck = tabIndex == 0;
                  final res = await mostrarDialogoImportarCodigo(
                    tabContext,
                    titulo: esDeck ? 'Importar Deck' : 'Importar Receta',
                  );
                  if (res == null) return;
                  if (esDeck) {
                    ctrl.guardarDeck(res.nombre, res.cartas);
                  } else {
                    ctrl.guardarReceta(res.nombre, res.cartas);
                  }
                  if (tabContext.mounted) {
                    ScaffoldMessenger.of(tabContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          '${esDeck ? 'Deck' : 'Receta'} "${res.nombre}" importado',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
            bottom: TabBar(
              tabs: [
                Tab(text: 'Mis Decks (${nombres.length})'),
                Tab(text: 'Recetas (${ctrl.recetas.length})'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              nombres.isEmpty
                  ? const Center(
                      child: Text('Todavía no has guardado ningún deck.'))
                  : ListView.builder(
                      itemCount: nombres.length,
                      itemBuilder: (context, index) {
                        final nombre = nombres[index];
                        final cartas = ctrl.decks[nombre]!;
                        final total = cartas.values.fold(0, (a, b) => a + b);
                        final st = ctrl.deckStats[nombre] ?? {'w': 0, 'l': 0};
                        final w = st['w'] ?? 0;
                        final l = st['l'] ?? 0;
                        final partidas = w + l;
                        final wr = partidas == 0
                            ? 0
                            : ((w / partidas) * 100).round();

                        return ListTile(
                          leading: const Icon(Icons.style),
                          title: Text(nombre,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle:
                              Text('$total cartas • ${w}V - ${l}D ($wr% WR)'),
                          onTap: () => _abrirDetalleDeck(context, nombre),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Builder(
                                builder: (ctx) {
                                  final estado = ctrl.evaluarDeck(cartas);
                                  if (!estado.tieneAvisos) {
                                    return const SizedBox.shrink();
                                  }

                                  final colorAviso = estado.esIlegal
                                      ? Colors.redAccent
                                      : Colors.amber.shade700;

                                  return IconButton(
                                    tooltip: estado.esIlegal
                                        ? 'Aviso de banlist / reglas'
                                        : 'Faltan cartas en inventario',
                                    icon: Icon(
                                      Icons.priority_high_rounded,
                                      color: colorAviso,
                                    ),
                                    onPressed: () {
                                      showDialog(
                                        context: ctx,
                                        builder: (dCtx) => AlertDialog(
                                          title: Row(
                                            children: [
                                              Icon(
                                                Icons.priority_high_rounded,
                                                color: colorAviso,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  estado.esIlegal
                                                      ? 'Aviso de banlist / legalidad'
                                                      : 'Faltan cartas en almacén',
                                                ),
                                              ),
                                            ],
                                          ),
                                          content: SingleChildScrollView(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (estado.motivosIlegales
                                                    .isNotEmpty) ...[
                                                  const Text(
                                                    'Reglas y banlist:',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Colors.redAccent,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  ...estado.motivosIlegales.map(
                                                    (m) => Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                              bottom: 4),
                                                      child: Text('• $m'),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                ],
                                                if (estado.motivosFaltantes
                                                    .isNotEmpty) ...[
                                                  Text(
                                                    'Inventario insuficiente:',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color:
                                                          Colors.amber.shade800,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  ...estado.motivosFaltantes
                                                      .map(
                                                    (m) => Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                              bottom: 4),
                                                      child: Text('• $m'),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(dCtx),
                                              child: const Text('Entendido'),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => ctrl.eliminarDeck(nombre),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
              RecetasTab(
                  recetas: ctrl.recetas,
                  inventarioPrincipal: ctrl.inventario,
                  otrosInventarios: ctrl.otrosInventarios,
                  catalogo: ctrl.catalogo,
                  formatearCarta: ctrl.formatearCarta,
                  miniaturaCarta: (c) => CardThumbnail(ctrl: ctrl, codigo: c),
                  onVerCarta: (c) => mostrarBurbujaCarta(context, ctrl, c),
                  onEliminarReceta: ctrl.eliminarReceta,
                  onConvertirADeck: ctrl.convertirRecetaADeck,
                  onRegistrarFaltantes: ctrl.registrarFaltantesDeReceta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeckDetailSheet extends StatefulWidget {
  final AppController ctrl;
  final String nombre;

  const DeckDetailSheet({
    super.key,
    required this.ctrl,
    required this.nombre,
  });

  @override
  State<DeckDetailSheet> createState() => _DeckDetailSheetState();
}

class _DeckDetailSheetState extends State<DeckDetailSheet> {
  late Map<String, int> _cartas;
  late int _wins;
  late int _losses;

  bool _vistaCuadricula = false;
  bool _modoEdicion = false;
  final GlobalKey _mosaicoKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _cartas = Map<String, int>.from(widget.ctrl.decks[widget.nombre] ?? {});
    final stats = widget.ctrl.deckStats[widget.nombre] ?? {'w': 0, 'l': 0};
    _wins = stats['w'] ?? 0;
    _losses = stats['l'] ?? 0;
  }

  Future<void> _compartirComoCodigo() async {
    final codigos = _cartas.keys.toList()..sort();
    final digiEggs = codigos.where(widget.ctrl.esDigiEgg).toList();
    final mainDeck = codigos.where((c) => !widget.ctrl.esDigiEgg(c)).toList();

    final buffer = StringBuffer();
    buffer.writeln('// Digimon Deck: ${widget.nombre}');
    if (digiEggs.isNotEmpty) {
      buffer.writeln('# Digi-Egg');
      for (final c in digiEggs) {
        buffer.writeln('${_cartas[c]} $c');
      }
    }
    if (mainDeck.isNotEmpty) {
      buffer.writeln('# Main Deck');
      for (final c in mainDeck) {
        buffer.writeln('${_cartas[c]} $c');
      }
    }

    await Share.share(
      buffer.toString().trim(),
      subject: 'Deck Digimon: ${widget.nombre}',
    );
  }

  Future<void> _compartirComoMosaico() async {
    if (!_vistaCuadricula || _modoEdicion) {
      setState(() {
        _modoEdicion = false;
        _vistaCuadricula = true;
      });
      await Future.delayed(const Duration(milliseconds: 350));
    }

    try {
      final boundary = _mosaicoKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final ui.Image image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final nombreLimpio =
          widget.nombre.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final file = File('${dir.path}/deck_$nombreLimpio.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Deck Digimon: ${widget.nombre}',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al generar la imagen: $e')),
        );
      }
    }
  }

  void _mostrarOpcionesCompartir() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.code),
              title: const Text('Compartir como código'),
              subtitle: const Text('Texto listo para importar en la app'),
              onTap: () {
                Navigator.pop(ctx);
                _compartirComoCodigo();
              },
            ),
            ListTile(
              leading: const Icon(Icons.grid_view),
              title: const Text('Compartir como mosaico (imagen)'),
              subtitle: const Text('PNG visual con Digi-Egg y Main Deck'),
              onTap: () {
                Navigator.pop(ctx);
                _compartirComoMosaico();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmarAnadirAlInventario() async {
    final total = _cartas.values.fold(0, (a, b) => a + b);
    if (total == 0) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Añadir deck al inventario'),
        content: Text(
          '¿Sumar las $total cartas de "${widget.nombre}" a tu inventario principal?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Añadir'),
          ),
        ],
      ),
    );

    if (confirmar == true) {
      widget.ctrl.sumarAlInventario(_cartas);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Se añadieron $total cartas al inventario principal'),
          ),
        );
      }
    }
  }

  Future<void> _confirmarResultado(bool esVictoria) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(esVictoria ? 'Registrar Victoria' : 'Registrar Derrota'),
        content: Text(
          esVictoria
              ? '¿Añadir +1 victoria al deck "${widget.nombre}"?'
              : '¿Añadir +1 derrota al deck "${widget.nombre}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmado == true) {
      setState(() {
        if (esVictoria) {
          _wins++;
        } else {
          _losses++;
        }
      });
      widget.ctrl.actualizarStatsDeck(widget.nombre, _wins, _losses);
    }
  }

  void _ajustarCarta(String codigo, int delta) {
    setState(() {
      final actual = _cartas[codigo] ?? 0;
      final limite = widget.ctrl.maxCopiasCarta(codigo);
      final nuevo = (actual + delta).clamp(0, limite);
      if (nuevo <= 0) {
        _cartas.remove(codigo);
      } else {
        _cartas[codigo] = nuevo;
      }
    });
    widget.ctrl.guardarDeck(widget.nombre, _cartas);
  }

  Future<void> _dialogoAnadirCartaManual() async {
    final ctrlText = TextEditingController();
    final codigo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Añadir carta por código'),
        content: TextField(
          controller: ctrlText,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'Ej: BT2-053'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, ctrlText.text.trim().toUpperCase()),
            child: const Text('Añadir'),
          ),
        ],
      ),
    );

    if (codigo != null && codigo.isNotEmpty) {
      final max = widget.ctrl.maxCopiasCarta(codigo);
      if (max == 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$codigo está prohibida en torneo')),
          );
        }
        return;
      }
      _ajustarCarta(codigo, 1);
    }
  }

  Widget _panelWinRate() {
    final partidas = _wins + _losses;
    final wr = partidas == 0 ? 0 : ((_wins / partidas) * 100).round();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: _modoEdicion
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Row(
                  children: [
                    const Text('V: ',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      onPressed: _wins > 0
                          ? () {
                              setState(() => _wins--);
                              widget.ctrl.actualizarStatsDeck(
                                  widget.nombre, _wins, _losses);
                            }
                          : null,
                    ),
                    Text('$_wins',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      onPressed: () {
                        setState(() => _wins++);
                        widget.ctrl
                            .actualizarStatsDeck(widget.nombre, _wins, _losses);
                      },
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text('D: ',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      onPressed: _losses > 0
                          ? () {
                              setState(() => _losses--);
                              widget.ctrl.actualizarStatsDeck(
                                  widget.nombre, _wins, _losses);
                            }
                          : null,
                    ),
                    Text('$_losses',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      onPressed: () {
                        setState(() => _losses++);
                        widget.ctrl
                            .actualizarStatsDeck(widget.nombre, _wins, _losses);
                      },
                    ),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    '${_wins}V - ${_losses}D  ($wr% WR)',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => _confirmarResultado(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.withAlpha(45),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('+ Victoria'),
                ),
                const SizedBox(width: 6),
                FilledButton.tonal(
                  onPressed: () => _confirmarResultado(false),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.red.withAlpha(45),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('+ Derrota'),
                ),
              ],
            ),
    );
  }

  Widget _construirSeccionLista(String titulo, List<String> codigos) {
    final total = codigos.fold(0, (sum, c) => sum + (_cartas[c] ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            '$titulo ($total)',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        ...codigos.map((codigo) {
          final cantidad = _cartas[codigo]!;
          final max = widget.ctrl.maxCopiasCarta(codigo);
          final regla = widget.ctrl.infoReglaCarta(codigo);
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CardThumbnail(ctrl: widget.ctrl, codigo: codigo),
            title: Text(widget.ctrl.formatearCarta(codigo)),
            subtitle: regla != null
                ? Text(
                    regla.texto,
                    style: TextStyle(color: regla.color, fontSize: 12),
                  )
                : null,
            trailing: _modoEdicion
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => _ajustarCarta(codigo, -1),
                      ),
                      Text('x$cantidad',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: cantidad >= max
                            ? null
                            : () => _ajustarCarta(codigo, 1),
                      ),
                    ],
                  )
                : Text('x$cantidad',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
          );
        }),
      ],
    );
  }

  Widget _construirSeccionCuadricula(String titulo, List<String> codigos) {
    final total = codigos.fold(0, (sum, c) => sum + (_cartas[c] ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            '$titulo ($total)',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        GridView.builder(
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
            final cantidad = _cartas[codigo]!;
            final url = widget.ctrl.imagenCarta(codigo);

            return GestureDetector(
              onTap: () => mostrarBurbujaCarta(context, widget.ctrl, codigo),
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
                              child: Text(codigo,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 10)),
                            ),
                          )
                        : Container(
                            color: Colors.grey.shade800,
                            alignment: Alignment.center,
                            child: Text(codigo,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 10)),
                          ),
                  ),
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
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final codigos = _cartas.keys.toList()..sort();
    final digiEggs = codigos.where(widget.ctrl.esDigiEgg).toList();
    final mainDeck = codigos.where((c) => !widget.ctrl.esDigiEgg(c)).toList();
    final avisos = widget.ctrl.validarCombinacionesDeck(_cartas);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, scrollController) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.nombre,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: _modoEdicion ? 'Terminar edición' : 'Modificar deck',
                  icon: Icon(_modoEdicion ? Icons.check : Icons.edit),
                  onPressed: () => setState(() {
                    _modoEdicion = !_modoEdicion;
                    if (_modoEdicion) _vistaCuadricula = false;
                  }),
                ),
                if (!_modoEdicion)
                  IconButton(
                    tooltip: _vistaCuadricula ? 'Ver lista' : 'Ver cuadrícula',
                    icon: Icon(_vistaCuadricula ? Icons.list : Icons.grid_view),
                    onPressed: () =>
                        setState(() => _vistaCuadricula = !_vistaCuadricula),
                  ),
                IconButton(
                  tooltip: 'Compartir deck',
                  icon: const Icon(Icons.share),
                  onPressed: _mostrarOpcionesCompartir,
                ),
                IconButton(
                  tooltip: 'Quitar estas cartas de otro deck',
                  icon: const Icon(Icons.swap_horiz),
                  onPressed: () => mostrarDialogoQuitarDeOtroDeck(
                    context,
                    deckActualNombre: widget.nombre,
                    cartasDeckActual: _cartas,
                    todosLosDecks: widget.ctrl.decks,
                    onConfirmarResta: widget.ctrl.restarCartasDeDeck,
                  ),
                ),
                IconButton(
                  tooltip: 'Añadir cartas al inventario',
                  icon: const Icon(Icons.inventory_2_outlined),
                  onPressed: _confirmarAnadirAlInventario,
                ),
              ],
            ),
            const SizedBox(height: 6),
            _panelWinRate(),
            if (avisos.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withAlpha(25),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.redAccent),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: avisos
                      .map(
                        (msg) => Text(
                          '⚠️ $msg',
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            if (_modoEdicion) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _dialogoAnadirCartaManual,
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir carta por código'),
                ),
              ),
            ],
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                child: _vistaCuadricula
                    ? RepaintBoundary(
                        key: _mosaicoKey,
                        child: Container(
                          color: Theme.of(context).scaffoldBackgroundColor,
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.nombre,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (digiEggs.isNotEmpty)
                                _construirSeccionCuadricula(
                                    'Digi-Egg', digiEggs),
                              if (mainDeck.isNotEmpty)
                                _construirSeccionCuadricula(
                                    'Main Deck', mainDeck),
                            ],
                          ),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (digiEggs.isNotEmpty)
                            _construirSeccionLista('Digi-Egg', digiEggs),
                          if (mainDeck.isNotEmpty)
                            _construirSeccionLista('Main Deck', mainDeck),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}