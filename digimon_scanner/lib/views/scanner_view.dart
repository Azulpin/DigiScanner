import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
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

  final RegExp _regexCandidato = RegExp(
      r'(?<![A-Z0-9])([A-Z0-9]{1,5})\s*[-–—]\s*([0-9OIlB]{2,3})(?![A-Z0-9])',
      caseSensitive: false,
    );

  final RegExp _regexValido = RegExp(
    r'^(?:(?:BT|EX|RB)\d{1,2}-\d{3}|ST\d{1,2}-\d{2}|(?:P|LM)-\d{3})$',
  );

  @override
  void initState() {
    super.initState();
    _iniciarCamara();
  }

  Future<void> _iniciarCamara() async {
    if (widget.cameras.isEmpty) return;

    _controller = CameraController(
      widget.cameras.first,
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
                : widget.ctrl.maxCopiasCarta(codigo);

            if (limite == 0) {
              detectadasAhora.add('⛔ PROHIBIDA: $codigo');
              return;
            }

            final nuevoTotal = (actual + cantidad).clamp(0, limite);
            final sumadas = nuevoTotal - actual;
            if (sumadas > 0) {
              _escaneadas[codigo] = nuevoTotal;
              detectadasAhora
                  .add('+$sumadas${widget.ctrl.formatearCarta(codigo)}');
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
          widget.esModoInventario ? 9999 : widget.ctrl.maxCopiasCarta(codigo);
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
      widget.ctrl.sumarAlInventario(_escaneadas);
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
      widget.ctrl.guardarDeck(nombre, _escaneadas);
      setState(() => _escaneadas.clear());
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
                final maxCopias = widget.ctrl.maxCopiasCarta(e.key);
                final alLimite =
                    !widget.esModoInventario && e.value >= maxCopias;
                return ListTile(
                  leading: CardThumbnail(ctrl: widget.ctrl, codigo: e.key),
                  title: Text(
                    widget.ctrl.formatearCarta(e.key),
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