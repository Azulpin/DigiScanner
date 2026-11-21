import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

late List<CameraDescription> _cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _cameras = await availableCameras();
  runApp(const MaterialApp(home: DigimonScannerPage()));
}

class DigimonScannerPage extends StatefulWidget {
  const DigimonScannerPage({super.key});

  @override
  State<DigimonScannerPage> createState() => _DigimonScannerPageState();
}

class _DigimonScannerPageState extends State<DigimonScannerPage> {
  CameraController? _controller;
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);

  // Enfoque manual (Tap-to-Focus)
  Offset? _puntoEnfoque;
  Timer? _enfoqueTimer;

  bool _isProcessing = false;
  bool _isScanning = true;

  // Feedback visual
  bool _recienDetectado = false;
  String? _ultimoCodigoDetectado;
  Timer? _feedbackTimer;

  // Estabilización: exige 2 lecturas seguidas del mismo código para evitar errores
  String? _candidatoActual;
  int _framesConfirmados = 0;

  // Decklist: { "BT2-053": 4 }
  final Map<String, int> _decklist = {};
  final Map<String, DateTime> _ultimoEscaneo = {};

  // Catálogo temporal de ejemplo (se reemplazará por cards.json)
  final Map<String, Map<String, String>> _catalogoLocal = {
    'BT2-053': {'nombre': 'Keramon', 'rareza': 'R'},
    'EX7-035': {'nombre': 'Shoemon', 'rareza': 'C'},
  };

  // 1. Captura candidatos tolerando errores de OCR
  final RegExp _regexCandidato =
      RegExp(r'\b([A-Z0-9]{1,4})-([0-9OIl]{2,3})\b', caseSensitive: false);

  // 2. Valida longitud exacta según expansión oficial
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
    } catch (_) {
      // Algunos sensores no soportan ajuste manual de exposición
    }

    _enfoqueTimer?.cancel();
    setState(() => _puntoEnfoque = details.localPosition);
    _enfoqueTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _puntoEnfoque = null);
    });
  }

  String _formatearCarta(String codigo) {
    final info = _catalogoLocal[codigo];
    if (info == null) return codigo;
    return '${info['nombre']} $codigo ${info['rareza']}';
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

  void _dispararFeedback(String codigo) {
    HapticFeedback.heavyImpact();

    _feedbackTimer?.cancel();
    setState(() {
      _recienDetectado = true;
      _ultimoCodigoDetectado = _formatearCarta(codigo);
    });

    _feedbackTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => _recienDetectado = false);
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

      String? codigoEnEsteFrame;

      for (final block in recognizedText.blocks) {
        for (final line in block.lines) {
          for (final match in _regexCandidato.allMatches(line.text)) {
            final codigo = _normalizarYValidar(match);
            if (codigo != null) {
              codigoEnEsteFrame = codigo;
              break;
            }
          }
          if (codigoEnEsteFrame != null) break;
        }
        if (codigoEnEsteFrame != null) break;
      }

      if (codigoEnEsteFrame == null) {
        _candidatoActual = null;
        _framesConfirmados = 0;
        return;
      }

      // Confirmación en 2 fotogramas consecutivos
      if (codigoEnEsteFrame == _candidatoActual) {
        _framesConfirmados++;
      } else {
        _candidatoActual = codigoEnEsteFrame;
        _framesConfirmados = 1;
      }

      if (_framesConfirmados >= 2) {
        final ultimaVez = _ultimoEscaneo[codigoEnEsteFrame];
        if (ultimaVez == null || ahora.difference(ultimaVez).inSeconds >= 2) {
          _ultimoEscaneo[codigoEnEsteFrame] = ahora;
          _framesConfirmados = 0;
          setState(() {
            _decklist[codigoEnEsteFrame!] =
                (_decklist[codigoEnEsteFrame] ?? 0) + 1;
          });
          _dispararFeedback(codigoEnEsteFrame);
        }
      }
    } catch (_) {
      // Ignoramos fotogramas corruptos puntuales
    } finally {
      _isProcessing = false;
    }
  }

  void _mostrarListaOrdenada() {
    setState(() => _isScanning = false);

    final codigosOrdenados = _decklist.keys.toList()..sort();
    final total = _decklist.values.fold(0, (a, b) => a + b);

    final textoExportar = codigosOrdenados
        .map((c) => '${_decklist[c]} ${_formatearCarta(c)}')
        .join('\n');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.9,
          builder: (_, scrollController) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Mazo ordenado ($total cartas)',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.copy),
                        label: const Text('Copiar'),
                        onPressed: codigosOrdenados.isEmpty
                            ? null
                            : () {
                                Clipboard.setData(
                                    ClipboardData(text: textoExportar));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text('Lista copiada al portapapeles')),
                                );
                              },
                      ),
                    ],
                  ),
                  const Divider(),
                  Expanded(
                    child: codigosOrdenados.isEmpty
                        ? const Center(
                            child:
                                Text('Todavía no has escaneado ninguna carta.'),
                          )
                        : ListView.builder(
                            controller: scrollController,
                            itemCount: codigosOrdenados.length,
                            itemBuilder: (_, index) {
                              final codigo = codigosOrdenados[index];
                              final cantidad = _decklist[codigo]!;
                              return ListTile(
                                dense: true,
                                title: Text(
                                  _formatearCarta(codigo),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                trailing: Text(
                                  'x$cantidad',
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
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
      },
    );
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final totalCartas = _decklist.values.fold(0, (a, b) => a + b);

    final Color colorMarco = !_isScanning
        ? Colors.redAccent
        : _recienDetectado
            ? Colors.greenAccent
            : Colors.white70;

    return Scaffold(
      appBar: AppBar(
        title: Text('Digimon Scanner ($totalCartas)'),
        actions: [
          TextButton.icon(
            onPressed: _mostrarListaOrdenada,
            icon: const Icon(Icons.format_list_numbered),
            label: const Text('Listar'),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => setState(() {
              _decklist.clear();
              _ultimoCodigoDetectado = null;
            }),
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
                          child: _recienDetectado &&
                                  _ultimoCodigoDetectado != null
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black87,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '✓ $_ultimoCodigoDetectado',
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
              children: _decklist.entries.map((e) {
                return ListTile(
                  title: Text(
                    _formatearCarta(e.key),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  trailing:
                      Text('x${e.value}', style: const TextStyle(fontSize: 18)),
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