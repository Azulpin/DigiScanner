import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OpcionColorJugador {
  final String nombre;
  final Color color;

  const _OpcionColorJugador(this.nombre, this.color);
}

class MemoryGaugeView extends StatefulWidget {
  const MemoryGaugeView({super.key});

  @override
  State<MemoryGaugeView> createState() => _MemoryGaugeViewState();
}

class _MemoryGaugeViewState extends State<MemoryGaugeView> {
  static const List<_OpcionColorJugador> _paleta = [
    _OpcionColorJugador('Azul', Color(0xFF1E88E5)),
    _OpcionColorJugador('Rojo', Color(0xFFE53935)),
    _OpcionColorJugador('Verde', Color(0xFF43A047)),
    _OpcionColorJugador('Rosa', Color(0xFFEC407A)),
    _OpcionColorJugador('Amarillo', Color(0xFFFDD835)),
    _OpcionColorJugador('Morado', Color(0xFF8E24AA)),
    _OpcionColorJugador('Negro', Color(0xFF37474F)),
    _OpcionColorJugador('Naranja', Color(0xFFFB8C00)),
  ];

  // -10 (extremo Norte) .. 0 (centro) .. +10 (extremo Sur)
  int _posicion = 0;
  int _idxNorte = 0; // Azul por defecto
  int _idxSur = 1; // Rojo por defecto
  bool _rotarNorte = true;

  _OpcionColorJugador get _jugadorNorte => _paleta[_idxNorte];
  _OpcionColorJugador get _jugadorSur => _paleta[_idxSur];

  Color get _colorCentro =>
      Color.lerp(_jugadorNorte.color, _jugadorSur.color, 0.5)!;

  @override
  void initState() {
    super.initState();
    _cargarPreferencias();
  }

  Future<void> _cargarPreferencias() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _idxNorte = (prefs.getInt('memory_color_norte') ?? 0)
          .clamp(0, _paleta.length - 1);
      _idxSur =
          (prefs.getInt('memory_color_sur') ?? 1).clamp(0, _paleta.length - 1);
    });
  }

  Future<void> _guardarColor({required bool esNorte, required int idx}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      esNorte ? 'memory_color_norte' : 'memory_color_sur',
      idx,
    );
  }

  void _moverA(int nuevaPos) {
    final clamped = nuevaPos.clamp(-10, 10);
    if (clamped == _posicion) return;
    HapticFeedback.selectionClick();
    setState(() => _posicion = clamped);
  }

  // Norte paga memoria -> la marca avanza hacia Sur (+)
  void _pagarNorte(int coste) => _moverA(_posicion + coste);

  // Sur paga memoria -> la marca avanza hacia Norte (-)
  void _pagarSur(int coste) => _moverA(_posicion - coste);

  Color _colorTextoPara(Color fondo) {
    return ThemeData.estimateBrightnessForColor(fondo) == Brightness.dark
        ? Colors.white
        : Colors.black87;
  }

  Future<void> _seleccionarColor({required bool esNorte}) async {
    final actual = esNorte ? _idxNorte : _idxSur;
    final elegido = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                esNorte
                    ? 'Color Jugador Superior'
                    : 'Color Jugador Inferior',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                alignment: WrapAlignment.center,
                children: List.generate(_paleta.length, (i) {
                  final op = _paleta[i];
                  final seleccionado = i == actual;
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pop(ctx, i),
                    child: Container(
                      width: 74,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: seleccionado
                              ? Theme.of(ctx).colorScheme.primary
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: op.color,
                            child: seleccionado
                                ? Icon(
                                    Icons.check,
                                    size: 18,
                                    color: _colorTextoPara(op.color),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            op.nombre,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );

    if (elegido == null) return;
    setState(() {
      if (esNorte) {
        _idxNorte = elegido;
      } else {
        _idxSur = elegido;
      }
    });
    await _guardarColor(esNorte: esNorte, idx: elegido);
  }

  Widget _construirPanelJugador({required bool esNorte}) {
    final jugador = esNorte ? _jugadorNorte : _jugadorSur;
    final textoColor = _colorTextoPara(jugador.color);
    final tieneTurno = esNorte ? _posicion < 0 : _posicion > 0;

    final contenido = Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: jugador.color.withAlpha(30),
        border: Border(
          top: esNorte
              ? BorderSide.none
              : BorderSide(color: jugador.color.withAlpha(120)),
          bottom: esNorte
              ? BorderSide(color: jugador.color.withAlpha(120))
              : BorderSide.none,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _seleccionarColor(esNorte: esNorte),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: jugador.color,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.palette_outlined, size: 15, color: textoColor),
                      const SizedBox(width: 6),
                      Text(
                        'Jugador ${jugador.nombre}',
                        style: TextStyle(
                          color: textoColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: tieneTurno
                      ? jugador.color
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  tieneTurno
                      ? 'Memoria: ${_posicion.abs()}'
                      : _posicion == 0
                          ? 'En 0'
                          : 'En espera',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: tieneTurno ? textoColor : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [1, 2, 3, 4, 5].map((coste) {
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: jugador.color,
                      foregroundColor: textoColor,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      minimumSize: const Size(0, 38),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () =>
                        esNorte ? _pagarNorte(coste) : _pagarSur(coste),
                    child: Text(
                      '-$coste',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );

    if (esNorte && _rotarNorte) {
      return RotatedBox(quarterTurns: 2, child: contenido);
    }
    return contenido;
  }

  Widget _construirBarraMemoria() {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final altoTotal = constraints.maxHeight;

            void actualizarDesdeY(double dy) {
              final ratio = (dy / altoTotal).clamp(0.0, 0.9999);
              final indice = (ratio * 21).floor(); // 0..20
              _moverA(indice - 10); // -10..+10
            }

            return GestureDetector(
              onTapDown: (d) => actualizarDesdeY(d.localPosition.dy),
              onVerticalDragUpdate: (d) => actualizarDesdeY(d.localPosition.dy),
              child: Center(
                child: Container(
                  width: 148,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Theme.of(context).dividerColor,
                      width: 1.5,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: List.generate(21, (index) {
                      final pos = index - 10; // -10..+10
                      final activa = pos == _posicion;
                      final Color fondo = pos < 0
                          ? _jugadorNorte.color
                          : pos == 0
                              ? _colorCentro
                              : _jugadorSur.color;
                      final textoColor = _colorTextoPara(fondo);

                      return Expanded(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: fondo,
                            border: Border(
                              bottom: index < 20
                                  ? BorderSide(
                                      color: Colors.black.withAlpha(38),
                                      width: 0.7,
                                    )
                                  : BorderSide.none,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: activa
                              ? Container(
                                  width: 118,
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Colors.black45,
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.bolt,
                                        size: 14,
                                        color: fondo,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        '${pos.abs()}',
                                        style: const TextStyle(
                                          color: Colors.black87,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Text(
                                  '${pos.abs()}',
                                  style: TextStyle(
                                    color: textoColor.withAlpha(225),
                                    fontWeight: pos == 0
                                        ? FontWeight.w900
                                        : FontWeight.w600,
                                    fontSize: pos == 0 ? 13 : 11,
                                  ),
                                ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Memoria'),
        actions: [
          IconButton(
            tooltip: _rotarNorte
                ? 'Poner panel superior al derecho'
                : 'Girar panel superior para oponente',
            icon: Icon(
              _rotarNorte ? Icons.screen_rotation : Icons.stay_current_portrait,
            ),
            onPressed: () => setState(() => _rotarNorte = !_rotarNorte),
          ),
          IconButton(
            tooltip: 'Reiniciar a 0',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => _moverA(0),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _construirPanelJugador(esNorte: true),
            _construirBarraMemoria(),
            _construirPanelJugador(esNorte: false),
          ],
        ),
      ),
    );
  }
}