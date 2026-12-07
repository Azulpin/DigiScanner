import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import '../controllers/app_controller.dart';

class BotonCantidadHold extends StatefulWidget {
  final String etiqueta;
  final VoidCallback? onPaso;
  final Duration intervalo;
  final Color? colorTexto;

  const BotonCantidadHold({
    super.key,
    required this.etiqueta,
    required this.onPaso,
    this.intervalo = const Duration(milliseconds: 750),
    this.colorTexto,
  });

  @override
  State<BotonCantidadHold> createState() => _BotonCantidadHoldState();
}

class _BotonCantidadHoldState extends State<BotonCantidadHold> {
  Timer? _timerInicial;
  Timer? _timerRepeticion;

  void _iniciarHold() {
    if (widget.onPaso == null) return;
    _detenerHold();
    _timerInicial = Timer(const Duration(milliseconds: 450), () {
      _timerRepeticion = Timer.periodic(widget.intervalo, (_) {
        if (widget.onPaso == null) {
          _detenerHold();
          return;
        }
        HapticFeedback.selectionClick();
        widget.onPaso!();
      });
    });
  }

  void _detenerHold() {
    _timerInicial?.cancel();
    _timerRepeticion?.cancel();
  }

  @override
  void dispose() {
    _detenerHold();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final habilitado = widget.onPaso != null;
    return GestureDetector(
      onTapDown: habilitado ? (_) => _iniciarHold() : null,
      onTapUp: (_) => _detenerHold(),
      onTapCancel: _detenerHold,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          minimumSize: const Size(42, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        onPressed: habilitado
            ? () {
                HapticFeedback.lightImpact();
                widget.onPaso!();
              }
            : null,
        child: Text(
          widget.etiqueta,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12,
            color: habilitado ? widget.colorTexto : null,
          ),
        ),
      ),
    );
  }
}

void mostrarBurbujaCarta(
  BuildContext context,
  AppController ctrl,
  String codigo,
) {
  final url = ctrl.imagenCarta(codigo);
  final titulo = ctrl.formatearCarta(codigo);

  showDialog(
    context: context,
    builder: (ctx) {
      final size = MediaQuery.sizeOf(ctx);
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                          errorBuilder: (_, __, ___) => _sinImagen(codigo),
                        )
                      : _sinImagen(codigo),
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

Widget _sinImagen(String codigo) => Container(
      height: 360,
      width: 260,
      color: Colors.grey.shade900,
      alignment: Alignment.center,
      child: Text(
        'Sin imagen\n$codigo',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white),
      ),
    );

class CardThumbnail extends StatelessWidget {
  final AppController ctrl;
  final String codigo;

  const CardThumbnail({super.key, required this.ctrl, required this.codigo});

  @override
  Widget build(BuildContext context) {
    final url = ctrl.imagenCarta(codigo);
    return GestureDetector(
      onTap: () => mostrarBurbujaCarta(context, ctrl, codigo),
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
}