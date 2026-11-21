import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';

late List<CameraDescription> _cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _cameras = await availableCameras();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
    home: const DigimonHomeShell(),
  ));
}

class DigimonHomeShell extends StatefulWidget {
  const DigimonHomeShell({super.key});

  @override
  State<DigimonHomeShell> createState() => _DigimonHomeShellState();
}

class _DigimonHomeShellState extends State<DigimonHomeShell> {
  int _tabActual = 0;

  Map<String, dynamic> _catalogo = {};
  Map<String, Map<String, int>> _decks = {}; // { "Mi Mazo": { "BT2-053": 4 } }
  Map<String, int> _inventario = {}; // { "BT2-053": 12 }

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    final jsonString = await rootBundle.loadString('assets/cards.json');
    final prefs = await SharedPreferences.getInstance();

    final decksRaw = prefs.getString('decks_guardados');
    final invRaw = prefs.getString('inventario_guardado');

    final Map<String, Map<String, int>> decksCargados = {};
    if (decksRaw != null) {
      final decoded = jsonDecode(decksRaw) as Map<String, dynamic>;
      decoded.forEach((nombre, cartas) {
        decksCargados[nombre] = Map<String, int>.from(cartas as Map);
      });
    }

    final Map<String, int> invCargado =
        invRaw != null ? Map<String, int>.from(jsonDecode(invRaw) as Map) : {};

    if (mounted) {
      setState(() {
        _catalogo = jsonDecode(jsonString) as Map<String, dynamic>;
        _decks = decksCargados;
        _inventario = invCargado;
      });
    }
  }

  Future<void> _guardarDecksEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('decks_guardados', jsonEncode(_decks));
  }

  Future<void> _guardarInventarioEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('inventario_guardado', jsonEncode(_inventario));
  }

  void _guardarNuevoDeck(String nombre, Map<String, int> cartas) {
    setState(() => _decks[nombre] = Map<String, int>.from(cartas));
    _guardarDecksEnDisco();
  }

  void _eliminarDeck(String nombre) {
    setState(() => _decks.remove(nombre));
    _guardarDecksEnDisco();
  }

  void _sumarAlInventario(Map<String, int> cartasEscaneadas) {
    setState(() {
      cartasEscaneadas.forEach((codigo, cantidad) {
        _inventario[codigo] = (_inventario[codigo] ?? 0) + cantidad;
      });
    });
    _guardarInventarioEnDisco();
  }

  void _ajustarStockInventario(String codigo, int delta) {
    setState(() {
      final nuevo = (_inventario[codigo] ?? 0) + delta;
      if (nuevo <= 0) {
        _inventario.remove(codigo);
      } else {
        _inventario[codigo] = nuevo;
      }
    });
    _guardarInventarioEnDisco();
  }

  String _formatearCarta(String codigo) {
    final info = _catalogo[codigo];
    if (info == null) return codigo;
    return '${info['nombre']} $codigo ${info['rareza']}';
  }

  Widget _miniaturaCarta(String codigo) {
    final url = _catalogo[codigo]?['imagen'] as String?;
    if (url == null || url.isEmpty) {
      return const Icon(Icons.style, size: 32);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.network(
        url,
        width: 36,
        height: 50,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(Icons.style, size: 32),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    late Widget vistaActual;

    switch (_tabActual) {
      case 0:
        vistaActual = ScannerView(
          key: const ValueKey('scanner_deck'),
          esModoInventario: false,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          onGuardarDeck: _guardarNuevoDeck,
        );
        break;
      case 1:
        vistaActual = DecksView(
          decks: _decks,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          onEliminarDeck: _eliminarDeck,
        );
        break;
      case 2:
        vistaActual = ScannerView(
          key: const ValueKey('scanner_inventario'),
          esModoInventario: true,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          onSumarInventario: _sumarAlInventario,
        );
        break;
      default:
        vistaActual = InventoryView(
          inventario: _inventario,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          onAjustarStock: _ajustarStockInventario,
        );
    }

    return Scaffold(
      body: vistaActual,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabActual,
        onDestinationSelected: (index) => setState(() => _tabActual = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner),
            label: 'Reg. Deck',
          ),
          NavigationDestination(
            icon: Icon(Icons.style),
            label: 'Ver Decks',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_box_outlined),
            label: 'Reg. Inv.',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Inventario',
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// MODOS 1 y 3: ESCÁNER (DECK CON LÍMITE 4 / INVENTARIO SIN LÍMITE)
// ============================================================================
class ScannerView extends StatefulWidget {
  final bool esModoInventario;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(String nombre, Map<String, int> cartas)? onGuardarDeck;
  final void Function(Map<String, int> cartas)? onSumarInventario;

  const ScannerView({
    super.key,
    required this.esModoInventario,
    required this.formatearCarta,
    required this.miniaturaCarta,
    this.onGuardarDeck,
    this.onSumarInventario,
  });

  @override
  State<ScannerView> createState() => _ScannerViewState();
}

class _ScannerViewState extends State<ScannerView> {
  CameraController? _controller;
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);

  Offset? _puntoEnfoque;
  Timer? _enfoqueTimer;

  bool _isProcessing = false;
  bool _isScanning = true;

  bool _recienDetectado = false;
  String? _ultimoResumen;
  Timer? _feedbackTimer;

  final Map<String, int> _conteoFrameAnterior = {};
  final Map<String, int> _framesEstables = {};
  final Map<String, DateTime> _ultimoEscaneo = {};
  final Map<String, int> _escaneadas = {};

  final RegExp _regexCandidato =
      RegExp(r'\b([A-Z0-9]{1,4})-([0-9OIl]{2,3})\b', caseSensitive: false);

  final RegExp _regexValido = RegExp(
    r'^(?:(?:BT|EX|RB)\d{1,2}-\d{3}|ST\d{1,2}-\d{2}|(?:P|LM)-\d{3})$',
  );

  @override
  void initState() {
    super.initState();
    _iniciarCamara();
  }

  Future<void> _iniciarCamara() async {
    if (_cameras.isEmpty) return;

    _controller = CameraController(
      _cameras.first,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );

    await _controller!.initialize();
    await _controller!.setFocusMode(FocusMode.auto);
    if (!mounted) return;

    _controller!.startImageStream(_procesarFotograma);
    setState(() {});
  }

  Future<void> _enfocarEnPunto(
      TapDownDetails details, BoxConstraints constraints) async {
    if (_controller == null || !_controller!.value.isInitialized) return;

    final offset = Offset(
      (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0),
      (details.localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0),
    );

    try {
      await _controller!.setFocusPoint(offset);
      await _controller!.setExposurePoint(offset);
      await _controller!.setFocusMode(FocusMode.auto);
    } catch (_) {}

    _enfoqueTimer?.cancel();
    setState(() => _puntoEnfoque = details.localPosition);
    _enfoqueTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _puntoEnfoque = null);
    });
  }

  String? _normalizarYValidar(RegExpMatch match) {
    String izq = match.group(1)!.toUpperCase();
    final String der = match
        .group(2)!
        .toUpperCase()
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');

    if (izq.startsWith('8T')) izq = 'BT${izq.substring(2)}';
    if (izq.startsWith('5T')) izq = 'ST${izq.substring(2)}';

    if (izq.length > 2 &&
        const ['BT', 'EX', 'ST', 'RB'].contains(izq.substring(0, 2))) {
      izq = izq.substring(0, 2) +
          izq
              .substring(2)
              .replaceAll('O', '0')
              .replaceAll('I', '1')
              .replaceAll('L', '1');
    }

    final codigo = '$izq-$der';
    return _regexValido.hasMatch(codigo) ? codigo : null;
  }

  void _dispararFeedback(String textoResumen) {
    HapticFeedback.heavyImpact();
    _feedbackTimer?.cancel();
    setState(() {
      _recienDetectado = true;
      _ultimoResumen = textoResumen;
    });
    _feedbackTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _recienDetectado = false);
    });
  }

  Future<void> _procesarFotograma(CameraImage image) async {
    if (!_isScanning || _isProcessing) return;
    _isProcessing = true;

    try {
      final inputImage = _convertirCameraImage(image);
      if (inputImage == null) return;

      final recognizedText = await _textRecognizer.processImage(inputImage);
      final ahora = DateTime.now();

      final Map<String, int> conteoActual = {};
      for (final block in recognizedText.blocks) {
        for (final line in block.lines) {
          for (final match in _regexCandidato.allMatches(line.text)) {
            final codigo = _normalizarYValidar(match);
            if (codigo != null) {
              conteoActual[codigo] = (conteoActual[codigo] ?? 0) + 1;
            }
          }
        }
      }

      if (conteoActual.isEmpty) {
        _conteoFrameAnterior.clear();
        _framesEstables.clear();
        return;
      }

      _conteoFrameAnterior.removeWhere((k, _) => !conteoActual.containsKey(k));
      _framesEstables.removeWhere((k, _) => !conteoActual.containsKey(k));

      final List<String> detectadasAhora = [];

      conteoActual.forEach((codigo, cantidad) {
        if (_conteoFrameAnterior[codigo] == cantidad) {
          _framesEstables[codigo] = (_framesEstables[codigo] ?? 0) + 1;
        } else {
          _conteoFrameAnterior[codigo] = cantidad;
          _framesEstables[codigo] = 1;
        }

        if ((_framesEstables[codigo] ?? 0) >= 3) {
          final ultimaVez = _ultimoEscaneo[codigo];
          if (ultimaVez == null ||
              ahora.difference(ultimaVez).inMilliseconds >= 2500) {
            _ultimoEscaneo[codigo] = ahora;
            _framesEstables[codigo] = 0;

            final actual = _escaneadas[codigo] ?? 0;
            // En modo Deck aplicamos límite de 4; en Inventario sin límite
            final nuevoTotal = widget.esModoInventario
                ? actual + cantidad
                : (actual + cantidad).clamp(0, 4);

            final sumadas = nuevoTotal - actual;
            if (sumadas > 0) {
              _escaneadas[codigo] = nuevoTotal;
              detectadasAhora.add('+$sumadas ${widget.formatearCarta(codigo)}');
            }
          }
        }
      });

      if (detectadasAhora.isNotEmpty) {
        setState(() {});
        _dispararFeedback(detectadasAhora.join(' | '));
      }
    } catch (_) {
    } finally {
      _isProcessing = false;
    }
  }

  void _ajustarCantidadManual(String codigo, int delta) {
    setState(() {
      final actual = _escaneadas[codigo] ?? 0;
      final nuevo = widget.esModoInventario
          ? actual + delta
          : (actual + delta).clamp(0, 4);
      if (nuevo <= 0) {
        _escaneadas.remove(codigo);
      } else {
        _escaneadas[codigo] = nuevo;
      }
    });
  }

  Future<void> _accionGuardar() async {
    if (_escaneadas.isEmpty) return;

    if (widget.esModoInventario) {
      widget.onSumarInventario?.call(_escaneadas);
      final total = _escaneadas.values.fold(0, (a, b) => a + b);
      setState(() => _escaneadas.clear());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Se añadieron $total cartas al inventario')),
        );
      }
      return;
    }

    // Modo Deck: pedimos nombre del mazo
    setState(() => _isScanning = false);
    final controladorNombre = TextEditingController();
    final nombre = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Guardar Deck'),
        content: TextField(
          controller: controladorNombre,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ej: Diaboromon BT2'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, controladorNombre.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (nombre != null && nombre.isNotEmpty) {
      widget.onGuardarDeck?.call(nombre, _escaneadas);
      setState(() => _escaneadas.clear());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deck "$nombre" guardado')),
        );
      }
    }
  }

  InputImage? _convertirCameraImage(CameraImage image) {
    final camera = _cameras.first;
    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  @override
  void dispose() {
    _enfoqueTimer?.cancel();
    _feedbackTimer?.cancel();
    _controller?.dispose();
    _textRecognizer.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final totalCartas = _escaneadas.values.fold(0, (a, b) => a + b);
    final Color colorMarco = !_isScanning
        ? Colors.redAccent
        : _recienDetectado
            ? Colors.greenAccent
            : Colors.white70;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.esModoInventario
              ? 'Reg. Inventario ($totalCartas)'
              : 'Reg. Deck ($totalCartas)',
        ),
        actions: [
          TextButton.icon(
            onPressed: _escaneadas.isEmpty ? null : _accionGuardar,
            icon: const Icon(Icons.save),
            label: Text(widget.esModoInventario ? 'Añadir' : 'Guardar'),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => setState(() => _escaneadas.clear()),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) => _enfocarEnPunto(details, constraints),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CameraPreview(_controller!),
                      Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 260,
                          height: 160,
                          decoration: BoxDecoration(
                            color: _recienDetectado
                                ? Colors.greenAccent.withAlpha(60)
                                : Colors.transparent,
                            border: Border.all(
                              color: colorMarco,
                              width: _recienDetectado ? 4 : 2.5,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.bottomCenter,
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _recienDetectado && _ultimoResumen != null
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black87,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '✓ $_ultimoResumen',
                                    style: const TextStyle(
                                      color: Colors.greenAccent,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                      if (_puntoEnfoque != null)
                        Positioned(
                          left: _puntoEnfoque!.dx - 24,
                          top: _puntoEnfoque!.dy - 24,
                          child: IgnorePointer(
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: Colors.amberAccent, width: 2),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: ListView(
              children: _escaneadas.entries.map((e) {
                final alLimite = !widget.esModoInventario && e.value >= 4;
                return ListTile(
                  leading: widget.miniaturaCarta(e.key),
                  title: Text(
                    widget.formatearCarta(e.key),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => _ajustarCantidadManual(e.key, -1),
                      ),
                      Text('x${e.value}',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: alLimite
                            ? null
                            : () => _ajustarCantidadManual(e.key, 1),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => setState(() => _isScanning = !_isScanning),
        backgroundColor: _isScanning ? Colors.red : Colors.green,
        icon: Icon(_isScanning ? Icons.stop : Icons.play_arrow),
        label: Text(_isScanning ? 'Parar' : 'Reanudar'),
      ),
    );
  }
}

// ============================================================================
// MODO 2: VER DECKS
// ============================================================================
class DecksView extends StatelessWidget {
  final Map<String, Map<String, int>> decks;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(String nombre) onEliminarDeck;

  const DecksView({
    super.key,
    required this.decks,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.onEliminarDeck,
  });

  void _abrirDetalleDeck(
      BuildContext context, String nombre, Map<String, int> cartas) {
    final codigosOrdenados = cartas.keys.toList()..sort();
    final total = cartas.values.fold(0, (a, b) => a + b);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (_, scrollController) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '$nombre ($total cartas)',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Compartir (próximamente)',
                    icon: const Icon(Icons.share),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text('Función de compartir próximamente')),
                      );
                    },
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: codigosOrdenados.length,
                  itemBuilder: (_, i) {
                    final codigo = codigosOrdenados[i];
                    return ListTile(
                      dense: true,
                      leading: miniaturaCarta(codigo),
                      title: Text(formatearCarta(codigo)),
                      trailing: Text('x${cartas[codigo]}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nombres = decks.keys.toList()..sort();

    return Scaffold(
      appBar: AppBar(title: Text('Mis Decks (${nombres.length})')),
      body: nombres.isEmpty
          ? const Center(child: Text('Todavía no has guardado ningún deck.'))
          : ListView.builder(
              itemCount: nombres.length,
              itemBuilder: (context, index) {
                final nombre = nombres[index];
                final cartas = decks[nombre]!;
                final total = cartas.values.fold(0, (a, b) => a + b);

                return ListTile(
                  leading: const Icon(Icons.style),
                  title: Text(nombre,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('$total cartas'),
                  onTap: () => _abrirDetalleDeck(context, nombre, cartas),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => onEliminarDeck(nombre),
                  ),
                );
              },
            ),
    );
  }
}

// ============================================================================
// MODO 4: VER INVENTARIO (CLASIFICADO POR CÓDIGO)
// ============================================================================
class InventoryView extends StatelessWidget {
  final Map<String, int> inventario;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(String codigo, int delta) onAjustarStock;

  const InventoryView({
    super.key,
    required this.inventario,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.onAjustarStock,
  });

  @override
  Widget build(BuildContext context) {
    final codigosOrdenados = inventario.keys.toList()..sort();
    final total = inventario.values.fold(0, (a, b) => a + b);

    return Scaffold(
      appBar: AppBar(
        title: Text('Inventario ($total cartas)'),
        actions: [
          IconButton(
            tooltip: 'Compartir inventario (próximamente)',
            icon: const Icon(Icons.share),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Función de compartir próximamente')),
              );
            },
          ),
        ],
      ),
      body: codigosOrdenados.isEmpty
          ? const Center(child: Text('Tu inventario está vacío.'))
          : ListView.builder(
              itemCount: codigosOrdenados.length,
              itemBuilder: (_, index) {
                final codigo = codigosOrdenados[index];
                final cantidad = inventario[codigo]!;
                return ListTile(
                  leading: miniaturaCarta(codigo),
                  title: Text(
                    formatearCarta(codigo),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => onAjustarStock(codigo, -1),
                      ),
                      Text('x$cantidad',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () => onAjustarStock(codigo, 1),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}