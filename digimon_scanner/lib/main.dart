import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'recetas_view.dart';
import 'transferencias_view.dart';

late List<CameraDescription> _cameras;
const _fileChannel = MethodChannel('digimon_scanner/file_intent');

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
  Map<String, Map<String, int>> _decks = {};
  Map<String, Map<String, int>> _deckStats = {};
  Map<String, int> _inventario = {};
  Map<String, Map<String, int>> _otrosInventarios = {};
  Map<String, Map<String, int>> _recetas = {};

  @override
  void initState() {
    super.initState();
    _cargarTodo().then((_) => _configurarReceptorArchivos());
  }

  Future<void> _cargarTodo() async {
    final jsonString = await rootBundle.loadString('assets/cards.json');
    final prefs = await SharedPreferences.getInstance();

    final decksRaw = prefs.getString('decks_guardados');
    final statsRaw = prefs.getString('decks_stats');
    final invRaw = prefs.getString('inventario_guardado');
    final otrosRaw = prefs.getString('otros_inventarios');
    final recetasRaw = prefs.getString('recetas_guardadas');

    final Map<String, Map<String, int>> decksCargados = {};
    if (decksRaw != null) {
      final decoded = jsonDecode(decksRaw) as Map<String, dynamic>;
      decoded.forEach((nombre, cartas) {
        decksCargados[nombre] = Map<String, int>.from(cartas as Map);
      });
    }

    final Map<String, Map<String, int>> statsCargados = {};
    if (statsRaw != null) {
      final decoded = jsonDecode(statsRaw) as Map<String, dynamic>;
      decoded.forEach((nombre, st) {
        statsCargados[nombre] = Map<String, int>.from(st as Map);
      });
    }

    final Map<String, int> invCargado =
        invRaw != null ? Map<String, int>.from(jsonDecode(invRaw) as Map) : {};

    final Map<String, Map<String, int>> otrosCargados = {};
    if (otrosRaw != null) {
      final decoded = jsonDecode(otrosRaw) as Map<String, dynamic>;
      decoded.forEach((nombre, cartas) {
        otrosCargados[nombre] = Map<String, int>.from(cartas as Map);
      });
    }

    final Map<String, Map<String, int>> recetasCargadas = {};
    if (recetasRaw != null) {
      final decoded = jsonDecode(recetasRaw) as Map<String, dynamic>;
      decoded.forEach((nombre, cartas) {
        recetasCargadas[nombre] = Map<String, int>.from(cartas as Map);
      });
    }

    if (mounted) {
      setState(() {
        _catalogo = jsonDecode(jsonString) as Map<String, dynamic>;
        _decks = decksCargados;
        _deckStats = statsCargados;
        _inventario = invCargado;
        _otrosInventarios = otrosCargados;
        _recetas = recetasCargadas;
      });
    }
  }

  Future<void> _guardarDecksEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('decks_guardados', jsonEncode(_decks));
    await prefs.setString('decks_stats', jsonEncode(_deckStats));
  }

  Future<void> _guardarInventarioEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('inventario_guardado', jsonEncode(_inventario));
  }

  Future<void> _guardarOtrosInventariosEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('otros_inventarios', jsonEncode(_otrosInventarios));
  }

  Future<void> _guardarRecetasEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recetas_guardadas', jsonEncode(_recetas));
  }

  void _guardarOtroInventario(String nombre, Map<String, int> cartas) {
    setState(() => _otrosInventarios[nombre] = Map<String, int>.from(cartas));
    _guardarOtrosInventariosEnDisco();
  }

  void _eliminarOtroInventario(String nombre) {
    setState(() => _otrosInventarios.remove(nombre));
    _guardarOtrosInventariosEnDisco();
  }

  void _combinarInventarios(String? origen, String? destino, bool borrarOrigen) {
    final mapaOrigen = origen == null
        ? Map<String, int>.from(_inventario)
        : Map<String, int>.from(_otrosInventarios[origen] ?? {});

    setState(() {
      if (destino == null) {
        mapaOrigen.forEach((cod, cant) {
          _inventario[cod] = (_inventario[cod] ?? 0) + cant;
        });
      } else {
        final dest = Map<String, int>.from(_otrosInventarios[destino] ?? {});
        mapaOrigen.forEach((cod, cant) {
          dest[cod] = (dest[cod] ?? 0) + cant;
        });
        _otrosInventarios[destino] = dest;
      }

      if (borrarOrigen) {
        if (origen == null) {
          _inventario.clear();
        } else {
          _otrosInventarios.remove(origen);
        }
      }
    });

    _guardarInventarioEnDisco();
    _guardarOtrosInventariosEnDisco();
  }

  void _transferirACrearInventario(
    String? origen,
    String nombreNuevo,
    Map<String, int> cartasAMover,
    bool restarDeOrigen,
  ) {
    setState(() {
      final nuevo = Map<String, int>.from(_otrosInventarios[nombreNuevo] ?? {});
      cartasAMover.forEach((cod, cant) {
        nuevo[cod] = (nuevo[cod] ?? 0) + cant;
      });
      _otrosInventarios[nombreNuevo] = nuevo;

      if (restarDeOrigen) {
        final mapaOrigen =
            origen == null ? _inventario : _otrosInventarios[origen];
        if (mapaOrigen != null) {
          cartasAMover.forEach((cod, cant) {
            final restante = (mapaOrigen[cod] ?? 0) - cant;
            if (restante <= 0) {
              mapaOrigen.remove(cod);
            } else {
              mapaOrigen[cod] = restante;
            }
          });
        }
      }
    });

    _guardarInventarioEnDisco();
    _guardarOtrosInventariosEnDisco();
  }

  void _restarCartasDeDeck(String deckObjetivo, Map<String, int> cartasAQuitar) {
    final objetivo = _decks[deckObjetivo];
    if (objetivo == null) return;

    setState(() {
      cartasAQuitar.forEach((cod, cant) {
        if (objetivo.containsKey(cod)) {
          final restante = objetivo[cod]! - cant;
          if (restante <= 0) {
            objetivo.remove(cod);
          } else {
            objetivo[cod] = restante;
          }
        }
      });
    });
    _guardarDecksEnDisco();
  }

  void _guardarReceta(String nombre, Map<String, int> cartas) {
    setState(() => _recetas[nombre] = Map<String, int>.from(cartas));
    _guardarRecetasEnDisco();
  }

  void _eliminarReceta(String nombre) {
    setState(() => _recetas.remove(nombre));
    _guardarRecetasEnDisco();
  }

  void _configurarReceptorArchivos() {
    _fileChannel.setMethodCallHandler((call) async {
      if (call.method == 'onFileOpened' && call.arguments is String) {
        _procesarJsonExterno(call.arguments as String);
      }
    });

    _fileChannel.invokeMethod<String>('getInitialFile').then((contenido) {
      if (contenido != null && contenido.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _procesarJsonExterno(contenido);
        });
      }
    });
  }

  Future<void> _restaurarDatosBackup(Map<String, dynamic> data) async {
    final Map<String, Map<String, int>> nuevosDecks = {};
    (data['decks'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevosDecks[k] = Map<String, int>.from(v as Map);
    });

    final Map<String, Map<String, int>> nuevosStats = {};
    (data['deckStats'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevosStats[k] = Map<String, int>.from(v as Map);
    });

    final Map<String, int> nuevoInv =
        Map<String, int>.from(data['inventario'] as Map? ?? {});

    final Map<String, Map<String, int>> nuevosOtros = {};
    (data['otrosInventarios'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevosOtros[k] = Map<String, int>.from(v as Map);
    });

    final Map<String, Map<String, int>> nuevasRecetas = {};
    (data['recetas'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevasRecetas[k] = Map<String, int>.from(v as Map);
    });

    setState(() {
      _decks = nuevosDecks;
      _deckStats = nuevosStats;
      _inventario = nuevoInv;
      if (data.containsKey('otrosInventarios')) {
        _otrosInventarios = nuevosOtros;
      }
      if (data.containsKey('recetas')) {
        _recetas = nuevasRecetas;
      }
    });

    await _guardarDecksEnDisco();
    await _guardarInventarioEnDisco();
    await _guardarOtrosInventariosEnDisco();
    await _guardarRecetasEnDisco();
  }

  Future<void> _procesarJsonExterno(String contenido) async {
    try {
      final data = jsonDecode(contenido) as Map<String, dynamic>;
      final tipo = data['tipo'];

      if (tipo == 'inventario') {
        final invExterno =
            Map<String, int>.from(data['inventario'] as Map? ?? {});
        if (!mounted) return;

        final ctrl = TextEditingController();
        final nombrePerfil = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Inventario recibido'),
            content: TextField(
              controller: ctrl,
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
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('Guardar perfil'),
              ),
            ],
          ),
        );

        if (nombrePerfil != null && nombrePerfil.isNotEmpty) {
          _guardarOtroInventario(nombrePerfil, invExterno);
          setState(() => _tabActual = 3);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Perfil "$nombrePerfil" guardado')),
            );
          }
          return;
        }
        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => InventoryView(
              inventario: invExterno,
              catalogo: _catalogo,
              formatearCarta: _formatearCarta,
              miniaturaCarta: _miniaturaCarta,
              onVerCarta: _mostrarBurbujaCarta,
              onAjustarStock: (_, __) {},
              soloLectura: true,
              tituloExterno: 'Inventario compartido',
            ),
          ),
        );
      } else if (tipo == 'backup') {
        if (!mounted) return;
        final confirmar = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Restaurar respaldo'),
            content: const Text(
              'Se ha detectado un archivo de respaldo. ¿Quieres reemplazar tus decks, estadísticas e inventario actuales?',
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

        await _restaurarDatosBackup(data);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Respaldo restaurado correctamente')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('El archivo no es un JSON válido de Digimon Scanner.'),
          ),
        );
      }
    }
  }

  Future<void> _exportarRespaldoCompleto() async {
    try {
      final backup = {
        'version': 1,
        'tipo': 'backup',
        'fecha': DateTime.now().toIso8601String(),
        'decks': _decks,
        'deckStats': _deckStats,
        'inventario': _inventario,
        'otrosInventarios': _otrosInventarios,
        'recetas': _recetas,
      };

      final dir = await getTemporaryDirectory();
      final fecha = DateTime.now().toIso8601String().substring(0, 10);
      final file = File('${dir.path}/digimon_respaldo_$fecha.json');
      await file.writeAsString(jsonEncode(backup));

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Respaldo completo Digimon Scanner ($fecha)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al crear respaldo: $e')),
        );
      }
    }
  }

  Future<void> _importarRespaldoCompleto() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null) return;

      final contenido = utf8.decode(await picked.readAsBytes());
      final data = jsonDecode(contenido) as Map<String, dynamic>;

      if (data['tipo'] != 'backup') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Este archivo no es un respaldo completo.'),
            ),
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

      await _restaurarDatosBackup(data);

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

  void _guardarDeck(String nombre, Map<String, int> cartas) {
    setState(() {
      _decks[nombre] = Map<String, int>.from(cartas);
      _deckStats.putIfAbsent(nombre, () => {'w': 0, 'l': 0});
    });
    _guardarDecksEnDisco();
  }

  void _actualizarStatsDeck(String nombre, int wins, int losses) {
    setState(() {
      _deckStats[nombre] = {
        'w': wins.clamp(0, 9999),
        'l': losses.clamp(0, 9999),
      };
    });
    _guardarDecksEnDisco();
  }

  void _eliminarDeck(String nombre) {
    setState(() {
      _decks.remove(nombre);
      _deckStats.remove(nombre);
    });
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

  int _maxCopiasCarta(String codigo) {
    final max = _catalogo[codigo]?['max_copias'];
    return (max is int) ? max : 4;
  }

  void _mostrarBurbujaCarta(String codigo) {
    final url = _catalogo[codigo]?['imagen'] as String?;
    final titulo = _formatearCarta(codigo);

    showDialog(
      context: context,
      builder: (ctx) {
        final size = MediaQuery.sizeOf(ctx);
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  titulo,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: url != null && url.isNotEmpty
                        ? Image.network(
                            url,
                            width: size.width * 0.92,
                            height: size.height * 0.72,
                            fit: BoxFit.contain,
                            loadingBuilder: (_, child, progress) {
                              if (progress == null) return child;
                              return SizedBox(
                                width: size.width * 0.92,
                                height: size.height * 0.5,
                                child: const Center(
                                    child: CircularProgressIndicator()),
                              );
                            },
                            errorBuilder: (_, __, ___) => Container(
                              height: 360,
                              width: 260,
                              color: Colors.grey.shade900,
                              alignment: Alignment.center,
                              child: Text(
                                'Sin imagen\n$codigo',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          )
                        : Container(
                            height: 360,
                            width: 260,
                            color: Colors.grey.shade900,
                            alignment: Alignment.center,
                            child: Text(
                              codigo,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close),
                label: const Text('Cerrar'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _miniaturaCarta(String codigo) {
    final url = _catalogo[codigo]?['imagen'] as String?;
    return GestureDetector(
      onTap: () => _mostrarBurbujaCarta(codigo),
      child: url == null || url.isEmpty
          ? const Icon(Icons.style, size: 32)
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                url,
                width: 36,
                height: 50,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.style, size: 32),
              ),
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
          maxCopiasCarta: _maxCopiasCarta,
          onGuardarDeck: _guardarDeck,
        );
        break;
      case 1:
        vistaActual = DecksView(
          decks: _decks,
          deckStats: _deckStats,
          recetas: _recetas,
          inventarioPrincipal: _inventario,
          otrosInventarios: _otrosInventarios,
          catalogo: _catalogo,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          maxCopiasCarta: _maxCopiasCarta,
          onVerCarta: _mostrarBurbujaCarta,
          onActualizarDeck: _guardarDeck,
          onActualizarStats: _actualizarStatsDeck,
          onEliminarDeck: _eliminarDeck,
          onGuardarReceta: _guardarReceta,
          onEliminarReceta: _eliminarReceta,
          onSumarAlInventario: _sumarAlInventario,
          onRestarCartasDeDeck: _restarCartasDeDeck,
        );
        break;
      case 2:
        vistaActual = ScannerView(
          key: const ValueKey('scanner_inventario'),
          esModoInventario: true,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          maxCopiasCarta: _maxCopiasCarta,
          onSumarInventario: _sumarAlInventario,
        );
        break;
      default:
        vistaActual = InventoryView(
          inventario: _inventario,
          otrosInventarios: _otrosInventarios,
          catalogo: _catalogo,
          formatearCarta: _formatearCarta,
          miniaturaCarta: _miniaturaCarta,
          onVerCarta: _mostrarBurbujaCarta,
          onAjustarStock: _ajustarStockInventario,
          onGuardarOtroInventario: _guardarOtroInventario,
          onEliminarOtroInventario: _eliminarOtroInventario,
          onExportarRespaldo: _exportarRespaldoCompleto,
          onImportarRespaldo: _importarRespaldoCompleto,
          onCombinarInventarios: _combinarInventarios,
          onTransferirNuevoInventario: _transferirACrearInventario,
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
// MODOS 1 y 3: ESCÁNER (DECK CON LÍMITE DINÁMICO / INVENTARIO SIN LÍMITE)
// ============================================================================
class ScannerView extends StatefulWidget {
  final bool esModoInventario;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final int Function(String) maxCopiasCarta;
  final void Function(String nombre, Map<String, int> cartas)? onGuardarDeck;
  final void Function(Map<String, int> cartas)? onSumarInventario;

  const ScannerView({
    super.key,
    required this.esModoInventario,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.maxCopiasCarta,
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
            final limite = widget.esModoInventario
                ? 9999
                : widget.maxCopiasCarta(codigo);

            if (limite == 0) {
              detectadasAhora.add('⛔ PROHIBIDA: $codigo');
              return;
            }

            final nuevoTotal = (actual + cantidad).clamp(0, limite);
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
      final limite =
          widget.esModoInventario ? 9999 : widget.maxCopiasCarta(codigo);
      final nuevo = (actual + delta).clamp(0, limite);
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

    setState(() => _isScanning = false);
    final controladorNombre = TextEditingController();
    final nombre = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Guardar Deck'),
        content: TextField(
          controller: controladorNombre,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ej: Eater Specie'),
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
                final maxCopias = widget.maxCopiasCarta(e.key);
                final alLimite =
                    !widget.esModoInventario && e.value >= maxCopias;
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
// MODO 2: VER DECKS Y RECETAS
// ============================================================================
class DecksView extends StatelessWidget {
  final Map<String, Map<String, int>> decks;
  final Map<String, Map<String, int>> deckStats;
  final Map<String, Map<String, int>> recetas;
  final Map<String, int> inventarioPrincipal;
  final Map<String, Map<String, int>> otrosInventarios;
  final Map<String, dynamic> catalogo;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final int Function(String) maxCopiasCarta;
  final void Function(String codigo) onVerCarta;
  final void Function(String nombre, Map<String, int> cartas) onActualizarDeck;
  final void Function(String nombre, int wins, int losses) onActualizarStats;
  final void Function(String nombre) onEliminarDeck;
  final void Function(String nombre, Map<String, int> cartas) onGuardarReceta;
  final void Function(String nombre) onEliminarReceta;
  final void Function(Map<String, int> cartas) onSumarAlInventario;
  final void Function(String deckObjetivo, Map<String, int> cartasAQuitar)
      onRestarCartasDeDeck;

  const DecksView({
    super.key,
    required this.decks,
    required this.deckStats,
    required this.recetas,
    required this.inventarioPrincipal,
    required this.otrosInventarios,
    required this.catalogo,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.maxCopiasCarta,
    required this.onVerCarta,
    required this.onActualizarDeck,
    required this.onActualizarStats,
    required this.onEliminarDeck,
    required this.onGuardarReceta,
    required this.onEliminarReceta,
    required this.onSumarAlInventario,
    required this.onRestarCartasDeDeck,
  });

  void _abrirDetalleDeck(BuildContext context, String nombre) {
    final cartas = decks[nombre] ?? {};
    final stats = deckStats[nombre] ?? {'w': 0, 'l': 0};

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DeckDetailSheet(
        nombre: nombre,
        cartasIniciales: cartas,
        winsIniciales: stats['w'] ?? 0,
        lossesIniciales: stats['l'] ?? 0,
        catalogo: catalogo,
        formatearCarta: formatearCarta,
        miniaturaCarta: miniaturaCarta,
        maxCopiasCarta: maxCopiasCarta,
        onVerCarta: onVerCarta,
        onActualizarDeck: (nuevasCartas) =>
            onActualizarDeck(nombre, nuevasCartas),
        onActualizarStats: (w, l) => onActualizarStats(nombre, w, l),
        onSumarAlInventario: onSumarAlInventario,
        todosLosDecks: decks,
        onRestarCartasDeDeck: onRestarCartasDeDeck,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nombres = decks.keys.toList()..sort();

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
                    onActualizarDeck(res.nombre, res.cartas);
                  } else {
                    onGuardarReceta(res.nombre, res.cartas);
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
                Tab(text: 'Recetas (${recetas.length})'),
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
                        final cartas = decks[nombre]!;
                        final total = cartas.values.fold(0, (a, b) => a + b);
                        final st = deckStats[nombre] ?? {'w': 0, 'l': 0};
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
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => onEliminarDeck(nombre),
                          ),
                        );
                      },
                    ),
              RecetasTab(
                recetas: recetas,
                inventarioPrincipal: inventarioPrincipal,
                otrosInventarios: otrosInventarios,
                catalogo: catalogo,
                formatearCarta: formatearCarta,
                miniaturaCarta: miniaturaCarta,
                onVerCarta: onVerCarta,
                onEliminarReceta: onEliminarReceta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeckDetailSheet extends StatefulWidget {
  final String nombre;
  final Map<String, int> cartasIniciales;
  final int winsIniciales;
  final int lossesIniciales;
  final Map<String, dynamic> catalogo;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final int Function(String) maxCopiasCarta;
  final void Function(String codigo) onVerCarta;
  final void Function(Map<String, int> cartas) onActualizarDeck;
  final void Function(int wins, int losses) onActualizarStats;
  final void Function(Map<String, int> cartas) onSumarAlInventario;
  final Map<String, Map<String, int>> todosLosDecks;
  final void Function(String deckObjetivo, Map<String, int> cartasAQuitar)
      onRestarCartasDeDeck;

  const DeckDetailSheet({
    super.key,
    required this.nombre,
    required this.cartasIniciales,
    required this.winsIniciales,
    required this.lossesIniciales,
    required this.catalogo,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.maxCopiasCarta,
    required this.onVerCarta,
    required this.onActualizarDeck,
    required this.onActualizarStats,
    required this.onSumarAlInventario,
    required this.todosLosDecks,
    required this.onRestarCartasDeDeck,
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
    _cartas = Map<String, int>.from(widget.cartasIniciales);
    _wins = widget.winsIniciales;
    _losses = widget.lossesIniciales;
  }

  bool _esDigiEgg(String codigo) {
    final tipo =
        (widget.catalogo[codigo]?['tipo'] as String? ?? '').toLowerCase();
    return tipo == 'digi-egg';
  }

  Future<void> _compartirComoCodigo() async {
    final codigos = _cartas.keys.toList()..sort();
    final digiEggs = codigos.where(_esDigiEgg).toList();
    final mainDeck = codigos.where((c) => !_esDigiEgg(c)).toList();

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
      widget.onSumarAlInventario(_cartas);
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
      widget.onActualizarStats(_wins, _losses);
    }
  }

  void _ajustarCarta(String codigo, int delta) {
    setState(() {
      final actual = _cartas[codigo] ?? 0;
      final limite = widget.maxCopiasCarta(codigo);
      final nuevo = (actual + delta).clamp(0, limite);
      if (nuevo <= 0) {
        _cartas.remove(codigo);
      } else {
        _cartas[codigo] = nuevo;
      }
    });
    widget.onActualizarDeck(_cartas);
  }

  Future<void> _dialogoAnadirCartaManual() async {
    final ctrl = TextEditingController();
    final codigo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Añadir carta por código'),
        content: TextField(
          controller: ctrl,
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
                Navigator.pop(ctx, ctrl.text.trim().toUpperCase()),
            child: const Text('Añadir'),
          ),
        ],
      ),
    );

    if (codigo != null && codigo.isNotEmpty) {
      final max = widget.maxCopiasCarta(codigo);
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
                              widget.onActualizarStats(_wins, _losses);
                            }
                          : null,
                    ),
                    Text('$_wins',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      onPressed: () {
                        setState(() => _wins++);
                        widget.onActualizarStats(_wins, _losses);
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
                              widget.onActualizarStats(_wins, _losses);
                            }
                          : null,
                    ),
                    Text('$_losses',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      onPressed: () {
                        setState(() => _losses++);
                        widget.onActualizarStats(_wins, _losses);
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
          final max = widget.maxCopiasCarta(codigo);
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: widget.miniaturaCarta(codigo),
            title: Text(widget.formatearCarta(codigo)),
            subtitle: max == 1
                ? const Text('Limitada a 1',
                    style: TextStyle(color: Colors.orange, fontSize: 12))
                : max > 4
                    ? Text('Hasta $max copias',
                        style:
                            const TextStyle(color: Colors.blue, fontSize: 12))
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
            final url = widget.catalogo[codigo]?['imagen'] as String?;

            return GestureDetector(
              onTap: () => widget.onVerCarta(codigo),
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
    final digiEggs = codigos.where(_esDigiEgg).toList();
    final mainDeck = codigos.where((c) => !_esDigiEgg(c)).toList();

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
                    todosLosDecks: widget.todosLosDecks,
                    onConfirmarResta: widget.onRestarCartasDeDeck,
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

// ============================================================================
// MODO 4: VER INVENTARIO (PERFILES, EXPANSIONES, BUSCADOR, COLECCIÓN Y GRID)
// ============================================================================
class InventoryView extends StatefulWidget {
  final Map<String, int> inventario;
  final Map<String, Map<String, int>> otrosInventarios;
  final Map<String, dynamic> catalogo;
  final String Function(String) formatearCarta;
  final Widget Function(String) miniaturaCarta;
  final void Function(String codigo) onVerCarta;
  final void Function(String codigo, int delta) onAjustarStock;
  final void Function(String nombre, Map<String, int> cartas)?
      onGuardarOtroInventario;
  final void Function(String nombre)? onEliminarOtroInventario;
  final VoidCallback? onExportarRespaldo;
  final VoidCallback? onImportarRespaldo;
  final bool soloLectura;
  final String? tituloExterno;
  final void Function(String? origen, String? destino, bool borrarOrigen)?
      onCombinarInventarios;
  final void Function(
    String? origen,
    String nombreNuevo,
    Map<String, int> cartasAMover,
    bool restarDeOrigen,
  )? onTransferirNuevoInventario;

  const InventoryView({
    super.key,
    required this.inventario,
    this.otrosInventarios = const {},
    required this.catalogo,
    required this.formatearCarta,
    required this.miniaturaCarta,
    required this.onVerCarta,
    required this.onAjustarStock,
    this.onGuardarOtroInventario,
    this.onEliminarOtroInventario,
    this.onExportarRespaldo,
    this.onImportarRespaldo,
    this.soloLectura = false,
    this.tituloExterno,
    this.onCombinarInventarios,
    this.onTransferirNuevoInventario,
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
  String? _perfilActivo; // null = Principal, _claveBD = Base de datos, o nombre de amigo

  bool get _esBaseDeDatos => _perfilActivo == _claveBD;

  Map<String, int> get _invActual => _perfilActivo == null
      ? widget.inventario
      : _esBaseDeDatos
          ? widget.inventario
          : (widget.otrosInventarios[_perfilActivo] ?? {});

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
    for (final codigo in widget.catalogo.keys) {
      if (_extraerExpansion(codigo) == expansion) count++;
    }
    return count;
  }

  ({String texto, String corto, Color color})? _infoReglaCarta(String codigo) {
    final max = widget.catalogo[codigo]?['max_copias'];
    if (max is! int || max == 4) return null;
    if (max == 0) return (texto: 'Prohibida (0)', corto: 'BAN', color: Colors.red);
    if (max == 1) return (texto: 'Limitada a 1', corto: 'LIM 1', color: Colors.orange);
    return (texto: 'Hasta $max copias', corto: 'MAX $max', color: Colors.blue);
  }

  Future<void> _compartirInventario() async {
    if (_esBaseDeDatos) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cambia a Principal u otro perfil para compartir un inventario.'),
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

      final ctrl = TextEditingController();
      final nombrePerfil = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Inventario externo'),
          content: TextField(
            controller: ctrl,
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
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Guardar perfil'),
            ),
          ],
        ),
      );

      if (nombrePerfil != null && nombrePerfil.isNotEmpty) {
        widget.onGuardarOtroInventario?.call(nombrePerfil, invExterno);
        setState(() => _perfilActivo = nombrePerfil);
        return;
      }

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => InventoryView(
            inventario: invExterno,
            catalogo: widget.catalogo,
            formatearCarta: widget.formatearCarta,
            miniaturaCarta: widget.miniaturaCarta,
            onVerCarta: widget.onVerCarta,
            onAjustarStock: (_, __) {},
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

  Widget _construirListaExpansion(List<String> codigos) {
    return Column(
      children: codigos.map((codigo) {
        final cantidad = _invActual[codigo] ?? 0;
        final faltaEnBD = _esBaseDeDatos && cantidad == 0;
        final regla = _infoReglaCarta(codigo);

        return Opacity(
          opacity: faltaEnBD ? 0.45 : 1.0,
          child: ListTile(
            dense: true,
            leading: widget.miniaturaCarta(codigo),
            title: Text(
              widget.formatearCarta(codigo),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: regla != null
                ? Text(
                    regla.texto,
                    style: TextStyle(
                      color: regla.color,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : null,
            trailing: _soloCopiaUnica
                ? Icon(
                    cantidad > 0 ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: cantidad > 0 ? Colors.green : Colors.grey,
                    size: 22,
                  )
                : _esSoloLectura
                    ? Text(
                        'x$cantidad',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: faltaEnBD ? Colors.grey : null,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => widget.onAjustarStock(codigo, -1),
                          ),
                          Text(
                            'x$cantidad',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => widget.onAjustarStock(codigo, 1),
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
          final url = widget.catalogo[codigo]?['imagen'] as String?;

          return GestureDetector(
            onTap: () => widget.onVerCarta(codigo),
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
                  if (_infoReglaCarta(codigo) case final regla?)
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
        !widget.otrosInventarios.containsKey(_perfilActivo)) {
      _perfilActivo = null;
    }

    final query = _busqueda.trim().toLowerCase();
    final Iterable<String> fuenteCodigos =
        _esBaseDeDatos ? widget.catalogo.keys : _invActual.keys;

    final codigosFiltrados = fuenteCodigos.where((codigo) {
      if (query.isEmpty) return true;
      final nombre =
          (widget.catalogo[codigo]?['nombre'] as String? ?? '').toLowerCase();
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
    final otrosNombres = widget.otrosInventarios.keys.toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.tituloExterno != null
              ? '${widget.tituloExterno} ($totalCopias)'
              : _esBaseDeDatos
                  ? 'Base de datos (${widget.catalogo.length})'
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
                if (opcion == 'backup_out') widget.onExportarRespaldo?.call();
                if (opcion == 'backup_in') widget.onImportarRespaldo?.call();
                if (opcion == 'merge_inv' &&
                    widget.onCombinarInventarios != null) {
                  mostrarDialogoCombinarInventarios(
                    context,
                    otrosPerfiles: widget.otrosInventarios.keys.toList()..sort(),
                    onCombinar: widget.onCombinarInventarios!,
                  );
                }
                if (opcion == 'transfer_inv' &&
                    widget.onTransferirNuevoInventario != null) {
                  mostrarSheetTransferirNuevoInventario(
                    context,
                    inventarioPrincipal: widget.inventario,
                    otrosInventarios: widget.otrosInventarios,
                    catalogo: widget.catalogo,
                    formatearCarta: widget.formatearCarta,
                    miniaturaCarta: widget.miniaturaCarta,
                    onConfirmar: widget.onTransferirNuevoInventario!,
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
                            widget.onEliminarOtroInventario?.call(nombre);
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
                        child:
                            Text('No hay cartas que coincidan con la búsqueda.'),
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