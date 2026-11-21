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
  final TextRecognizer _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

  bool _isProcessing = false;
  bool _isScanning = true;

  // Decklist temporal: { "EX7-035": 2 }
  final Map<String, int> _decklist = {};
  // Control de antirrebote (cooldown) para no sumar la misma carta 20 veces seguidas
  final Map<String, DateTime> _ultimoEscaneo = {};

  final RegExp _regexCodigo = RegExp(r'\b([A-Z0-9]{1,4})-([0-9OIl]{2,3})\b', caseSensitive: false);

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
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );

    await _controller!.initialize();
    if (!mounted) return;

    _controller!.startImageStream(_procesarFotograma);
    setState(() {});
  }

  String _normalizarCodigo(RegExpMatch match) {
    String izq = match.group(1)!.toUpperCase();
    String der = match.group(2)!.toUpperCase().replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1');
    if (izq.startsWith('8T')) izq = 'BT${izq.substring(2)}';
    if (izq.startsWith('5T')) izq = 'ST${izq.substring(2)}';
    return '$izq-$der';
  }

  Future<void> _procesarFotograma(CameraImage image) async {
    if (!_isScanning || _isProcessing) return;
    _isProcessing = true;

    try {
      final inputImage = _convertirCameraImage(image);
      if (inputImage == null) return;

      final recognizedText = await _textRecognizer.processImage(inputImage);
      final ahora = DateTime.now();

      for (final block in recognizedText.blocks) {
        for (final line in block.lines) {
          final matches = _regexCodigo.allMatches(line.text);
          for (final match in matches) {
            final codigo = _normalizarCodigo(match);
            final ultimaVez = _ultimoEscaneo[codigo];

            // Solo suma si han pasado al menos 2 segundos desde la última lectura de ese código
            if (ultimaVez == null || ahora.difference(ultimaVez).inSeconds >= 2) {
              _ultimoEscaneo[codigo] = ahora;
              HapticFeedback.mediumImpact(); // Vibración al detectar
              setState(() {
                _decklist[codigo] = (_decklist[codigo] ?? 0) + 1;
              });
            }
          }
        }
      }
    } catch (_) {
      // Ignoramos fotogramas corruptos puntuales
    } finally {
      _isProcessing = false;
    }
  }

  InputImage? _convertirCameraImage(CameraImage image) {
    final camera = _cameras.first;
    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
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

    return Scaffold(
      appBar: AppBar(
        title: Text('Digimon Scanner ($totalCartas cartas)'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => setState(() => _decklist.clear()),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CameraPreview(_controller!),
                // Marco guía central
                Center(
                  child: Container(
                    width: 260,
                    height: 160,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _isScanning ? Colors.greenAccent : Colors.redAccent,
                        width: 3,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: ListView(
              children: _decklist.entries.map((e) {
                return ListTile(
                  title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.bold)),
                  trailing: Text('x${e.value}', style: const TextStyle(fontSize: 18)),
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