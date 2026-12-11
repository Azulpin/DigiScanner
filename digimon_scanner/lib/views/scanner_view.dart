import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../controllers/app_controller.dart';
import '../widgets/card_widgets.dart';

class ScannerView extends StatefulWidget {
  final AppController ctrl;
  final List<CameraDescription> cameras;
  final bool esModoInventario;

  const ScannerView({
    super.key,
    required this.ctrl,
    required this.cameras,
    required this.esModoInventario,
  });

  @override
  State<ScannerView> createState() => _ScannerViewState();
}

class _ScannerViewState extends State<ScannerView> with WidgetsBindingObserver {
  CameraController? _controller;
  TextRecognizer? _textRecognizer;

  Offset? _puntoEnfoque;
  Timer? _enfoqueTimer;

  bool _isProcessing = false;
  bool _isScanning = true;

  bool _recienDetectado = false;
  String? _ultimoResumen;
  Timer? _feedbackTimer;

  int _framesSinCodigoExacto = 0;
  bool _mostrarAvisoEnfoque = false;
  List<String> _sugerenciasOCR = [];

  final Map<String, int> _conteoFrameAnterior = {};
  final Map<String, int> _framesEstables = {};
  final Map<String, DateTime> _ultimoEscaneo = {};

  final RegExp _regexCandidato = RegExp(
    r'(?<![A-Z0-9])([A-Z0-9]{1,5})\s*[-–—]\s*([0-9OIlB]{2,3})(?![A-Z0-9])',
    caseSensitive: false,
  );

  final RegExp _regexValido = RegExp(
    r'^(?:(?:BT|EX|RB|LM|AD|BD|SD)\d{1,2}-\d{3}|ST\d{1,2}-\d{2}|(?:P|LM)-\d{3})$',
  );

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
      WidgetsBinding.instance.addObserver(this);
      _iniciarCamara();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kIsWeb) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _controller?.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      _iniciarCamara();
    }
  }

  Future<void> _iniciarCamara() async {
    if (kIsWeb || widget.cameras.isEmpty) return;

    final cam = CameraController(
      widget.cameras.first,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );

    _controller = cam;
    await cam.initialize();
    await cam.setFocusMode(FocusMode.auto);
    if (!mounted) return;

    cam.startImageStream(_procesarFotograma);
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
    final String derBase = match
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

    final candidatosDer = <String>[
      derBase,
      derBase.replaceAll('B', '8'),
    ];

    for (final der in candidatosDer) {
      final codigo = '$izq-$der';
      if (_regexValido.hasMatch(codigo)) {
        return codigo;
      }
    }

    return null;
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

  void _agregarCartaDesdeSugerencia(String codigo) {
    final escaneadas = widget.ctrl.obtenerEscaneadas(widget.esModoInventario);
    final actual = escaneadas[codigo] ?? 0;
    final limite =
        widget.esModoInventario ? 9999 : widget.ctrl.maxCopiasCarta(codigo);

    if (limite == 0) {
      _dispararFeedback('⛔ PROHIBIDA: $codigo');
      return;
    }

    if (actual >= limite) return;

    widget.ctrl.modificarCantidadEscaneada(
      esModoInventario: widget.esModoInventario,
      codigo: codigo,
      delta: 1,
    );

    setState(() {
      _framesSinCodigoExacto = 0;
      _mostrarAvisoEnfoque = false;
      _sugerenciasOCR = [];
    });
    _dispararFeedback('+1 ${widget.ctrl.formatearCarta(codigo)}');
  }

  Future<void> _procesarFotograma(CameraImage image) async {
    final recognizer = _textRecognizer;
    if (!_isScanning || _isProcessing || recognizer == null) return;
    _isProcessing = true;

    try {
      final inputImage = _convertirCameraImage(image);
      if (inputImage == null) return;

      final recognizedText = await recognizer.processImage(inputImage);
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

        final textoVisible = recognizedText.text.trim();
        if (textoVisible.length >= 4) {
          _framesSinCodigoExacto++;
          if (_framesSinCodigoExacto >= 8 && mounted) {
            final similares =
                widget.ctrl.buscarCartasSimilaresOCR(textoVisible);
            setState(() {
              _mostrarAvisoEnfoque = true;
              _sugerenciasOCR = similares;
            });
          }
        } else if (_mostrarAvisoEnfoque || _sugerenciasOCR.isNotEmpty) {
          _framesSinCodigoExacto = 0;
          if (mounted) {
            setState(() {
              _mostrarAvisoEnfoque = false;
              _sugerenciasOCR = [];
            });
          }
        }
        return;
      }

      _framesSinCodigoExacto = 0;
      if ((_mostrarAvisoEnfoque || _sugerenciasOCR.isNotEmpty) && mounted) {
        setState(() {
          _mostrarAvisoEnfoque = false;
          _sugerenciasOCR = [];
        });
      }

      _conteoFrameAnterior.removeWhere((k, _) => !conteoActual.containsKey(k));
      _framesEstables.removeWhere((k, _) => !conteoActual.containsKey(k));

      final List<String> detectadasAhora = [];
      final escaneadas = widget.ctrl.obtenerEscaneadas(widget.esModoInventario);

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

            final actual = escaneadas[codigo] ?? 0;
            final limite = widget.esModoInventario
                ? 9999
                : widget.ctrl.maxCopiasCarta(codigo);

            if (limite == 0) {
              detectadasAhora.add('⛔ PROHIBIDA: $codigo');
              return;
            }

            final nuevoTotal = (actual + cantidad).clamp(0, limite);
            final sumadas = nuevoTotal - actual;
            if (sumadas > 0) {
              widget.ctrl.modificarCantidadEscaneada(
                esModoInventario: widget.esModoInventario,
                codigo: codigo,
                delta: sumadas,
              );
              detectadasAhora
                  .add('+$sumadas ${widget.ctrl.formatearCarta(codigo)}');
            }
          }
        }
      });

      if (detectadasAhora.isNotEmpty) {
        _dispararFeedback(detectadasAhora.join(' | '));
      }
    } catch (_) {
    } finally {
      _isProcessing = false;
    }
  }

  void _ajustarCantidadManual(String codigo, int delta) {
    widget.ctrl.modificarCantidadEscaneada(
      esModoInventario: widget.esModoInventario,
      codigo: codigo,
      delta: delta,
    );
  }

  Future<void> _accionGuardar() async {
    final escaneadas = widget.ctrl.obtenerEscaneadas(widget.esModoInventario);
    if (escaneadas.isEmpty) return;

    if (widget.esModoInventario) {
      final total = escaneadas.values.fold(0, (a, b) => a + b);
      widget.ctrl.sumarAlInventario(Map<String, int>.from(escaneadas));
      widget.ctrl.limpiarEscaneadas(true);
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
      widget.ctrl.guardarDeck(nombre, Map<String, int>.from(escaneadas));
      widget.ctrl.limpiarEscaneadas(false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deck "$nombre" guardado')),
        );
      }
    }
  }

  InputImage? _convertirCameraImage(CameraImage image) {
    final camera = widget.cameras.first;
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
    if (!kIsWeb) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _enfoqueTimer?.cancel();
    _feedbackTimer?.cancel();
    _controller?.dispose();
    _textRecognizer?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || widget.cameras.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title:
              Text(widget.esModoInventario ? 'Reg. Inventario' : 'Reg. Deck'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.no_photography_outlined,
                    size: 56, color: Colors.grey),
                SizedBox(height: 12),
                Text(
                  'Escáner de cámara disponible solo en móvil',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8),
                Text(
                  'En la versión Web puedes añadir cartas desde Inventario → Por código o crear recetas desde Base de datos.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_controller == null || !_controller!.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListenableBuilder(
      listenable: widget.ctrl,
      builder: (context, _) {
        final escaneadas =
            widget.ctrl.obtenerEscaneadas(widget.esModoInventario);
        final totalCartas = escaneadas.values.fold(0, (a, b) => a + b);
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
                onPressed: escaneadas.isEmpty ? null : _accionGuardar,
                icon: const Icon(Icons.save),
                label: Text(widget.esModoInventario ? 'Añadir' : 'Guardar'),
              ),
              IconButton(
                tooltip: 'Vaciar lista escaneada',
                icon: const Icon(Icons.delete_outline),
                onPressed: escaneadas.isEmpty
                    ? null
                    : () =>
                        widget.ctrl.limpiarEscaneadas(widget.esModoInventario),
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
                      onTapDown: (details) =>
                          _enfocarEnPunto(details, constraints),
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
                          Positioned(
                            top: 12,
                            left: 12,
                            child: Material(
                              color: _isScanning
                                  ? Colors.red.shade700
                                  : Colors.green.shade700,
                              borderRadius: BorderRadius.circular(22),
                              elevation: 4,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(22),
                                onTap: () =>
                                    setState(() => _isScanning = !_isScanning),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _isScanning
                                            ? Icons.stop
                                            : Icons.play_arrow,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _isScanning ? 'Parar' : 'Reanudar',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (_isScanning &&
                              (_mostrarAvisoEnfoque ||
                                  _sugerenciasOCR.isNotEmpty))
                            Positioned(
                              left: 10,
                              right: 10,
                              bottom: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withAlpha(200),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: Colors.amberAccent.withAlpha(160)),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.center_focus_weak,
                                            color: Colors.amberAccent,
                                            size: 16),
                                        SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            'Enfoque el nombre y el código de la carta por favor',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_sugerenciasOCR.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        alignment: WrapAlignment.center,
                                        children: _sugerenciasOCR.map((cod) {
                                          return ActionChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            avatar: const Icon(
                                                Icons.add_circle,
                                                size: 16),
                                            label: Text(
                                              widget.ctrl.formatearCarta(cod),
                                              style:
                                                  const TextStyle(fontSize: 11),
                                            ),
                                            onPressed: () =>
                                                _agregarCartaDesdeSugerencia(
                                                    cod),
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ],
                                ),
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
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: escaneadas.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final e = escaneadas.entries.elementAt(index);
                    final maxCopias = widget.ctrl.maxCopiasCarta(e.key);
                    final alLimite =
                        !widget.esModoInventario && e.value >= maxCopias;

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CardThumbnail(ctrl: widget.ctrl, codigo: e.key),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  widget.ctrl.formatearCarta(e.key),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'x${e.value}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              BotonCantidadHold(
                                etiqueta: '-10',
                                onPaso: () =>
                                    _ajustarCantidadManual(e.key, -10),
                              ),
                              const SizedBox(width: 4),
                              BotonCantidadHold(
                                etiqueta: '-5',
                                onPaso: () => _ajustarCantidadManual(e.key, -5),
                              ),
                              const SizedBox(width: 4),
                              BotonCantidadHold(
                                etiqueta: '-1',
                                onPaso: () => _ajustarCantidadManual(e.key, -1),
                              ),
                              const SizedBox(width: 10),
                              BotonCantidadHold(
                                etiqueta: '+1',
                                onPaso: alLimite
                                    ? null
                                    : () => _ajustarCantidadManual(e.key, 1),
                              ),
                              const SizedBox(width: 4),
                              BotonCantidadHold(
                                etiqueta: '+5',
                                onPaso: alLimite
                                    ? null
                                    : () => _ajustarCantidadManual(e.key, 5),
                              ),
                              const SizedBox(width: 4),
                              BotonCantidadHold(
                                etiqueta: '+10',
                                onPaso: alLimite
                                    ? null
                                    : () => _ajustarCantidadManual(e.key, 10),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}