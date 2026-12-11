import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../controllers/app_controller.dart';
import '../services/shared_inventory_service.dart';
import '../widgets/card_widgets.dart';
import 'ajustes_view.dart';
import 'transferencias_view.dart';
import 'package:flutter/foundation.dart';

class InventoryView extends StatefulWidget {
  final AppController ctrl;
  final Map<String, int>? inventarioExterno;
  final bool soloLectura;
  final String? tituloExterno;

  const InventoryView({
    super.key,
    required this.ctrl,
    this.inventarioExterno,
    this.soloLectura = false,
    this.tituloExterno,
  });

  @override
  State<InventoryView> createState() => _InventoryViewState();
}

class _InventoryViewState extends State<InventoryView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _busqueda = '';
  bool _vistaCuadricula = false;
  bool _soloCopiaUnica = false;
  bool _modoCrearReceta = false;
  final Map<String, int> _borradorReceta = {};

  bool _mostrarPasswordNube = false;
  bool _modoSolicitudNube = false;
  final Map<String, int> _borradorSolicitudNube = {};

  String? get _perfilActivo => widget.ctrl.inventarioSeleccionado;

  bool get _esBaseDeDatos => _perfilActivo == AppController.claveBD;

  bool get _esNube => widget.ctrl.esClaveNube(_perfilActivo);

  String? get _codigoNubeActivo =>
      _esNube ? widget.ctrl.codigoDesdeClaveNube(_perfilActivo!) : null;

  Map<String, int> get _invActual {
    if (widget.inventarioExterno != null) return widget.inventarioExterno!;
    if (_perfilActivo == null || _esBaseDeDatos) return widget.ctrl.inventario;
    if (_esNube) {
      return widget.ctrl.inventariosNube[_codigoNubeActivo]?.cartas ?? {};
    }
    return widget.ctrl.otrosInventarios[_perfilActivo] ?? {};
  }

  bool get _esSoloLectura {
    if (widget.soloLectura) return true;
    if (_esBaseDeDatos) return true;
    if (_esNube) {
      final cod = _codigoNubeActivo;
      return cod == null || !widget.ctrl.puedeEditarNubeAhora(cod);
    }
    return false;
  }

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
    for (final codigo in widget.ctrl.catalogo.keys) {
      if (_extraerExpansion(codigo) == expansion) count++;
    }
    return count;
  }

  // ==================== MENÚ DEL BOTÓN "+" ====================

  Future<void> _mostrarMenuMasInventarios() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Añadir inventario',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Nuevo inventario local'),
              subtitle: const Text(
                  'Ej: Cartas de la comunidad, cambios o carpeta aparte'),
              onTap: () {
                Navigator.pop(ctx);
                _dialogoNuevoInventarioLocal();
              },
            ),
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('Crear lista compartida en la nube'),
              subtitle: const Text(
                  'Genera un código para ver en vivo y una contraseña para editar'),
              onTap: () {
                Navigator.pop(ctx);
                _dialogoCrearInventarioNube();
              },
            ),
            ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Importar lista compartida'),
              subtitle: const Text(
                  'Sin contraseña = solo lectura • Con contraseña = editable por turnos'),
              onTap: () {
                Navigator.pop(ctx);
                _dialogoImportarInventarioNube();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _dialogoNuevoInventarioLocal() async {
    final ctrlNombre = TextEditingController();
    final nombre = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nuevo inventario local'),
        content: TextField(
          controller: ctrlNombre,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nombre del inventario',
            hintText: 'Ej: Comunidad, Cambios...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrlNombre.text.trim()),
            child: const Text('Crear'),
          ),
        ],
      ),
    );

    if (nombre == null || nombre.isEmpty) return;
    if (nombre == AppController.claveBD ||
        widget.ctrl.esClaveNube(nombre) ||
        nombre.toLowerCase() == 'principal') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ese nombre está reservado.')),
        );
      }
      return;
    }

    if (!widget.ctrl.otrosInventarios.containsKey(nombre)) {
      widget.ctrl.guardarOtroInventario(nombre, {});
    }
    widget.ctrl.seleccionarInventario(nombre);
  }

  Future<void> _dialogoCrearInventarioNube() async {
    final ctrlNombre = TextEditingController();
    final ctrlPass = TextEditingController();
    final ctrlAlias = TextEditingController(text: widget.ctrl.miAlias);
    String origenCopia = '__VACIO__';

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDlg) => AlertDialog(
          title: const Text('Crear lista en la nube'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrlNombre,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nombre de la lista',
                    hintText: 'Ej: Pool Comunidad',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrlPass,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Contraseña de edición',
                    hintText: 'Necesaria para modificar cartas',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrlAlias,
                  decoration: const InputDecoration(
                    labelText: 'Tu nombre visible al editar',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: origenCopia,
                  decoration: const InputDecoration(
                    labelText: 'Contenido inicial',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '__VACIO__',
                      child: Text('Lista vacía'),
                    ),
                    const DropdownMenuItem(
                      value: '__PRINCIPAL__',
                      child: Text('Copiar desde Principal'),
                    ),
                    ...widget.ctrl.otrosInventarios.keys.map(
                      (k) => DropdownMenuItem(
                        value: k,
                        child: Text('Copiar desde $k'),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setStateDlg(() => origenCopia = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Crear y publicar'),
            ),
          ],
        ),
      ),
    );

    if (confirmar != true) return;
    final nombre = ctrlNombre.text.trim();
    final pass = ctrlPass.text.trim();
    if (nombre.isEmpty || pass.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Debes indicar un nombre y una contraseña.')),
        );
      }
      return;
    }

    await widget.ctrl.actualizarAlias(ctrlAlias.text);

    Map<String, int>? iniciales;
    if (origenCopia == '__PRINCIPAL__') {
      iniciales = widget.ctrl.inventario;
    } else if (origenCopia != '__VACIO__') {
      iniciales = widget.ctrl.otrosInventarios[origenCopia];
    }

    try {
      final codigo = await widget.ctrl.crearInventarioCompartidoNube(
        nombre: nombre,
        password: pass,
        cartasIniciales: iniciales,
      );
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: codigo));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Lista compartida creada'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Comparte este código para que otros puedan importarla (se importa con este código, no con el nombre):',
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  codigo,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.5,
                    color: Theme.of(ctx).colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: codigo));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Código $codigo copiado')),
                );
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copiar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Listo'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al crear lista en la nube: $e')),
        );
      }
    }
  }

  Future<void> _dialogoImportarInventarioNube({String? codigoPrefijado}) async {
    final ctrlCodigo = TextEditingController(text: codigoPrefijado ?? '');
    final ctrlPass = TextEditingController();
    final ctrlAlias = TextEditingController(text: widget.ctrl.miAlias);

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(codigoPrefijado != null
            ? 'Desbloquear edición'
            : 'Importar lista compartida'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrlCodigo,
                readOnly: codigoPrefijado != null,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Código de la lista',
                  hintText: 'Ej: DIGI-8K2P9',
                  helperText: 'Introduce el código DIGI-XXXXX (no el nombre)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrlPass,
                obscureText: true,
                autofocus: codigoPrefijado != null,
                decoration: const InputDecoration(
                  labelText: 'Contraseña (opcional)',
                  hintText: 'Vacío = solo lectura en tiempo real',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrlAlias,
                decoration: const InputDecoration(
                  labelText: 'Tu nombre visible al editar',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Conectar'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;
    final codigo = ctrlCodigo.text.trim();
    if (codigo.isEmpty) return;

    await widget.ctrl.actualizarAlias(ctrlAlias.text);

    try {
      final ok = await widget.ctrl.importarInventarioCompartidoNube(
        codigo: codigo,
        password: ctrlPass.text,
      );
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('No existe ninguna lista con ese código.')),
        );
      }
    } on FormatException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contraseña incorrecta.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al conectar: $e')),
        );
      }
    }
  }

  Future<void> _confirmarBorrarInventario(String nombre) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar inventario'),
        content: Text('¿Seguro que quieres eliminar "$nombre"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.ctrl.eliminarOtroInventario(nombre);
    }
  }

  Future<void> _confirmarSalirNube(String codigo, String nombre) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar lista compartida'),
        content: Text(
          '¿Quitar "$nombre" ($codigo) de tu dispositivo? Podrás volver a importarla más tarde con su código.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.ctrl.eliminarInventarioNubeLocal(codigo);
    }
  }

  // ==================== REGISTRO MANUAL Y RECETAS EN BD ====================

  Future<void> _dialogoRegistrarPorCodigo() async {
    final ctrlCodigo = TextEditingController();
    int cantidad = 1;

    void cambiarCantidad(StateSetter setStateDlg, int delta) {
      setStateDlg(() {
        cantidad = (cantidad + delta).clamp(1, 999);
      });
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDlg) {
          final codigo = ctrlCodigo.text.trim().toUpperCase();
          final existe =
              codigo.isNotEmpty && widget.ctrl.catalogo.containsKey(codigo);

          return AlertDialog(
            title: const Text('Registrar carta por código'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrlCodigo,
                    autofocus: true,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Código de carta',
                      hintText: 'Ej: BT1-084, EX2-007...',
                    ),
                    onChanged: (_) => setStateDlg(() {}),
                  ),
                  const SizedBox(height: 12),
                  if (codigo.isNotEmpty)
                    existe
                        ? ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CardThumbnail(
                                ctrl: widget.ctrl, codigo: codigo),
                            title: Text(
                              widget.ctrl.formatearCarta(codigo),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            subtitle: Text(
                              'En este inventario: ${_invActual[codigo] ?? 0}',
                            ),
                          )
                        : const Text(
                            'Código no encontrado en la base de datos.',
                            style: TextStyle(color: Colors.red, fontSize: 13),
                          ),
                  const SizedBox(height: 12),
                  Text(
                    'x$cantidad',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    alignment: WrapAlignment.center,
                    children: [
                      BotonCantidadHold(
                        etiqueta: '-10',
                        onPaso: cantidad > 1
                            ? () => cambiarCantidad(setStateDlg, -10)
                            : null,
                      ),
                      BotonCantidadHold(
                        etiqueta: '-5',
                        onPaso: cantidad > 1
                            ? () => cambiarCantidad(setStateDlg, -5)
                            : null,
                      ),
                      BotonCantidadHold(
                        etiqueta: '-1',
                        onPaso: cantidad > 1
                            ? () => cambiarCantidad(setStateDlg, -1)
                            : null,
                      ),
                      BotonCantidadHold(
                        etiqueta: '+1',
                        onPaso: () => cambiarCantidad(setStateDlg, 1),
                      ),
                      BotonCantidadHold(
                        etiqueta: '+5',
                        onPaso: () => cambiarCantidad(setStateDlg, 5),
                      ),
                      BotonCantidadHold(
                        etiqueta: '+10',
                        onPaso: () => cambiarCantidad(setStateDlg, 10),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                onPressed: !existe
                    ? null
                    : () {
                        widget.ctrl.sumarAlInventarioEnPerfil(
                          _perfilActivo,
                          {codigo: cantidad},
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Añadida x$cantidad ${widget.ctrl.formatearCarta(codigo)}',
                            ),
                          ),
                        );
                        ctrlCodigo.clear();
                        setStateDlg(() => cantidad = 1);
                      },
                child: const Text('Registrar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _guardarBorradorComoReceta() async {
    if (_borradorReceta.isEmpty) return;
    final ctrlNombre = TextEditingController();

    final nombre = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Guardar receta'),
        content: TextField(
          controller: ctrlNombre,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nombre de la receta',
            hintText: 'Ej: Imperialdramon BT16',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrlNombre.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (nombre == null || nombre.isEmpty) return;

    widget.ctrl.guardarReceta(nombre, Map<String, int>.from(_borradorReceta));
    setState(() {
      _modoCrearReceta = false;
      _borradorReceta.clear();
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Receta "$nombre" guardada.')),
      );
    }
  }

  void _compartirInvitacionNube(String codigo, String nombre) {
    SharePlus.instance.share(
      ShareParams(
        text: 'Únete a mi inventario "$nombre" en DigiScanner.\n'
            'Código: $codigo\n'
            '(Entra en Inventario → + → Importar lista compartida)',
      ),
    );
  }

  // ==================== SOLICITUDES DESDE INVENTARIO NUBE ====================

  Future<void> _preguntarCrearListaDesdeNube(
    String codigoNube,
    String nombreNube,
    String cartaInicial,
  ) async {
    final stockDisponible = _invActual[cartaInicial] ?? 0;
    if (stockDisponible <= 0) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Lista desde $nombreNube'),
        content: Text(
          '¿Quieres crear una lista a partir de "$nombreNube"?\n\n'
          'No modificará el inventario compartido. Cuando un usuario con permisos la valide, recibirás las cartas en un inventario nuevo llamado "Lista de $nombreNube".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Crear lista'),
          ),
        ],
      ),
    );

    if (confirmar == true && mounted) {
      setState(() {
        _modoSolicitudNube = true;
        _vistaCuadricula = false;
        _borradorSolicitudNube.clear();
        _borradorSolicitudNube[cartaInicial] = 1;
      });
    }
  }

  Future<void> _enviarListaSolicitudNube() async {
    final codigo = _codigoNubeActivo;
    if (codigo == null || _borradorSolicitudNube.isEmpty) return;

    final nombreNube =
        widget.ctrl.inventariosNube[codigo]?.nombre ?? codigo;
    final total = _borradorSolicitudNube.values.fold(0, (a, b) => a + b);

    await widget.ctrl.enviarSolicitudNube(
      codigo: codigo,
      cartas: Map<String, int>.from(_borradorSolicitudNube),
    );

    if (!mounted) return;
    setState(() {
      _modoSolicitudNube = false;
      _borradorSolicitudNube.clear();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Lista ($total cartas) enviada. Al validarse aparecerá como "Lista de $nombreNube".',
        ),
      ),
    );
  }

  Future<void> _mostrarDialogoSolicitudesNube(
    String codigo,
    List<SolicitudIntercambioNube> pendientes,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Solicitudes pendientes (${pendientes.length})'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: pendientes.length,
            separatorBuilder: (_, __) => const Divider(),
            itemBuilder: (_, idx) {
              final sol = pendientes[idx];
              final totalCartas =
                  sol.cartas.values.fold(0, (a, b) => a + b);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'De: ${sol.solicitanteNombre} ($totalCartas cartas)',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...sol.cartas.entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '• x${e.value} ${widget.ctrl.formatearCarta(e.key)}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () async {
                          await widget.ctrl.rechazarSolicitudNube(
                            codigo: codigo,
                            solicitudId: sol.id,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Text('Rechazar'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        icon: const Icon(Icons.check, size: 16),
                        label: const Text('Validar y entregar'),
                        onPressed: () async {
                          await widget.ctrl.validarSolicitudNube(
                            codigo: codigo,
                            solicitud: sol,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Lista validada y descontada del inventario.',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  // ==================== BANNER NUBE ====================

  Widget _construirFilaPasswordNube(InventarioNubeConfig config) {
    if (!_mostrarPasswordNube) return const SizedBox.shrink();
    final pass = config.password;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(20),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const Icon(Icons.password, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                (pass != null && pass.isNotEmpty)
                    ? 'Contraseña: $pass'
                    : 'No guardada en este dispositivo (vuelve a desbloquear)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (pass != null && pass.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Copiar contraseña',
                icon: const Icon(Icons.copy, size: 16),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: pass));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Contraseña copiada')),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _construirBannerNube() {
    final codigo = _codigoNubeActivo;
    if (codigo == null) return const SizedBox.shrink();
    final config = widget.ctrl.inventariosNube[codigo];
    if (config == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    final estado = widget.ctrl.estadosNube[codigo];
    final pendientes = estado?.solicitudesPendientes ?? [];

    if (estado != null && !estado.existeEnNube) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off, size: 18, color: colors.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Lista borrada de la nube tras 4 meses sin cambios.',
                style: TextStyle(fontSize: 12, color: colors.onErrorContainer),
              ),
            ),
            FilledButton.tonal(
              onPressed: () => widget.ctrl.convertirNubeALocal(codigo),
              child: const Text('Guardar local'),
            ),
          ],
        ),
      );
    }

    if (!config.puedeEditar) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(Icons.visibility_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Solo lectura • Toca una carta para pedir lista',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            IconButton(
              tooltip: 'Compartir invitación',
              icon: const Icon(Icons.share, size: 18),
              onPressed: () => _compartirInvitacionNube(codigo, config.nombre),
            ),
            TextButton.icon(
              onPressed: () =>
                  _dialogoImportarInventarioNube(codigoPrefijado: codigo),
              icon: const Icon(Icons.key, size: 16),
              label: const Text('Editar'),
            ),
          ],
        ),
      );
    }

    final ocupadoPorOtro =
        estado?.estaBloqueadoPorOtro(widget.ctrl.miDeviceId) ?? false;
    final tengoTurno = estado?.tengoElTurno(widget.ctrl.miDeviceId) ?? false;

    if (ocupadoPorOtro) {
      final quien = estado?.editorActualNombre ?? 'otro usuario';
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.hourglass_top,
                    size: 18, color: colors.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Editando: $quien. Esperando turno...',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onErrorContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _mostrarPasswordNube
                      ? 'Ocultar contraseña'
                      : 'Consultar contraseña',
                  icon: Icon(
                    _mostrarPasswordNube
                        ? Icons.visibility_off
                        : Icons.visibility,
                    size: 18,
                    color: colors.onErrorContainer,
                  ),
                  onPressed: () => setState(
                      () => _mostrarPasswordNube = !_mostrarPasswordNube),
                ),
              ],
            ),
            _construirFilaPasswordNube(config),
          ],
        ),
      );
    }

    if (tengoTurno) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.edit, size: 18, color: colors.onPrimaryContainer),
                const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: codigo));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Código $codigo copiado')),
                      );
                    },
                    child: Text(
                      'Tu turno • $codigo',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (pendientes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.amber.shade800,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () =>
                          _mostrarDialogoSolicitudesNube(codigo, pendientes),
                      child: Text('Solicitudes (${pendientes.length})'),
                    ),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: _mostrarPasswordNube
                      ? 'Ocultar contraseña'
                      : 'Consultar contraseña',
                  icon: Icon(
                    _mostrarPasswordNube
                        ? Icons.visibility_off
                        : Icons.visibility,
                    size: 18,
                    color: colors.onPrimaryContainer,
                  ),
                  onPressed: () => setState(
                      () => _mostrarPasswordNube = !_mostrarPasswordNube),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Compartir invitación',
                  icon: Icon(Icons.share,
                      size: 18, color: colors.onPrimaryContainer),
                  onPressed: () =>
                      _compartirInvitacionNube(codigo, config.nombre),
                ),
                FilledButton.tonal(
                  onPressed: () => widget.ctrl.soltarTurnoNube(codigo),
                  child: const Text('Soltar'),
                ),
              ],
            ),
            _construirFilaPasswordNube(config),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.lock_open,
                  size: 18, color: colors.onSecondaryContainer),
              const SizedBox(width: 6),
              Expanded(
                child: InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: codigo));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Código $codigo copiado')),
                    );
                  },
                  child: Text(
                    'Disponible • $codigo',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
              if (pendientes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.amber.shade800,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () =>
                        _mostrarDialogoSolicitudesNube(codigo, pendientes),
                    child: Text('Solicitudes (${pendientes.length})'),
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _mostrarPasswordNube
                    ? 'Ocultar contraseña'
                    : 'Consultar contraseña',
                icon: Icon(
                  _mostrarPasswordNube
                      ? Icons.visibility_off
                      : Icons.visibility,
                  size: 18,
                  color: colors.onSecondaryContainer,
                ),
                onPressed: () => setState(
                    () => _mostrarPasswordNube = !_mostrarPasswordNube),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Compartir invitación',
                icon: Icon(Icons.share,
                    size: 18, color: colors.onSecondaryContainer),
                onPressed: () =>
                    _compartirInvitacionNube(codigo, config.nombre),
              ),
              FilledButton(
                onPressed: () async {
                  final ok = await widget.ctrl.tomarTurnoNube(codigo);
                  if (!ok && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                            'Otro usuario acaba de tomar el turno. Espera a que termine.'),
                      ),
                    );
                  }
                },
                child: const Text('Turno'),
              ),
            ],
          ),
          _construirFilaPasswordNube(config),
        ],
      ),
    );
  }

  // ==================== COMPARTIR / RESPALDOS JSON ====================

  Future<void> _compartirInventario() async {
    if (_esBaseDeDatos) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Cambia a Principal u otro perfil para compartir un inventario.'),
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
            final nombre = _esNube
                ? (widget.ctrl.inventariosNube[_codigoNubeActivo]?.nombre ?? 'nube')
                : (_perfilActivo ?? 'inventario');

            if (kIsWeb) {
              final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
              await SharePlus.instance.share(
                ShareParams(
                  files: [
                    XFile.fromData(
                      bytes,
                      mimeType: 'application/json',
                      name: 'digimon_${nombre}_$fecha.json',
                    ),
                  ],
                  text: 'Inventario Digimon TCG ($nombre - $fecha)',
                ),
              );
              return;
            }
      final file = File('${dir.path}/digimon_${nombre}_$fecha.json');
      await file.writeAsString(jsonEncode(payload));

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'Inventario Digimon TCG ($nombre - $fecha)',
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al compartir inventario: $e')),
        );
      }
    }
  }

  Future<void> _importarJsonEnNubeActiva() async {
    final cod = _codigoNubeActivo;
    if (cod == null || !widget.ctrl.puedeEditarNubeAhora(cod)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Toma primero el turno para importar cartas a la nube.'),
        ),
      );
      return;
    }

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
                content: Text('Este archivo no es un inventario JSON.')),
          );
        }
        return;
      }

      final invJson = Map<String, int>.from(data['inventario'] as Map? ?? {});
      widget.ctrl.sumarAlInventarioEnPerfil(_perfilActivo, invJson);
      final total = invJson.values.fold(0, (a, b) => a + b);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Se sumaron $total cartas a la nube.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al importar JSON: $e')),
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

      final ctrlText = TextEditingController();
      final nombrePerfil = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Inventario externo'),
          content: TextField(
            controller: ctrlText,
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
              onPressed: () => Navigator.pop(ctx, ctrlText.text.trim()),
              child: const Text('Guardar perfil'),
            ),
          ],
        ),
      );

      if (nombrePerfil != null && nombrePerfil.isNotEmpty) {
        widget.ctrl.guardarOtroInventario(nombrePerfil, invExterno);
        widget.ctrl.seleccionarInventario(nombrePerfil);
        return;
      }

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => InventoryView(
            ctrl: widget.ctrl,
            inventarioExterno: invExterno,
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

  Future<void> _importarRespaldo() async {
    try {
      final data = await widget.ctrl.seleccionarArchivoBackup();
      if (data == null) return;

      if (data['tipo'] != 'backup') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Este archivo no es un respaldo completo.')),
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
      await widget.ctrl.restaurarDatosBackup(data);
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

  // ==================== LISTADO Y CUADRÍCULA DE CARTAS ====================

  Widget _construirListaExpansion(List<String> codigos) {
    final esInventarioPrincipal =
        widget.inventarioExterno == null && _perfilActivo == null;

    return Column(
      children: codigos.map((codigo) {
        final cantidad = _invActual[codigo] ?? 0;
        final maxCopias = widget.ctrl.maxCopiasCarta(codigo);
        final faltaEnBD = _esBaseDeDatos && cantidad == 0;
        final regla = widget.ctrl.infoReglaCarta(codigo);
        final enBorrador = _borradorReceta[codigo] ?? 0;
        final enSolicitud = _borradorSolicitudNube[codigo] ?? 0;

        final enUso =
            esInventarioPrincipal ? widget.ctrl.copiasEnDecks(codigo) : 0;
        final disponibles = esInventarioPrincipal
            ? widget.ctrl.copiasDisponibles(codigo)
            : cantidad;

        // MODO CREAR LISTA DE INTERCAMBIO DESDE NUBE SIN TURNO/PERMISO
        if (_esNube && _esSoloLectura && _modoSolicitudNube) {
          return ListTile(
            dense: true,
            leading: CardThumbnail(ctrl: widget.ctrl, codigo: codigo),
            title: Text(
              widget.ctrl.formatearCarta(codigo),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text('Disponible en nube: $cantidad'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: enSolicitud <= 0
                      ? null
                      : () {
                          setState(() {
                            if (enSolicitud == 1) {
                              _borradorSolicitudNube.remove(codigo);
                            } else {
                              _borradorSolicitudNube[codigo] = enSolicitud - 1;
                            }
                          });
                        },
                ),
                Text(
                  '$enSolicitud/$cantidad',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: enSolicitud >= cantidad
                      ? null
                      : () => setState(() =>
                          _borradorSolicitudNube[codigo] = enSolicitud + 1),
                ),
              ],
            ),
          );
        }

        // MODO EDITABLE CON CONTROLES -10/-5/-1 Y +1/+5/+10 CON PULSACIÓN MANTENIDA
        if (!_esBaseDeDatos && !_soloCopiaUnica && !_esSoloLectura) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CardThumbnail(ctrl: widget.ctrl, codigo: codigo),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.ctrl.formatearCarta(codigo),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (regla != null)
                            Text(
                              regla.texto,
                              style: TextStyle(
                                color: regla.color,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          if (enUso > 0)
                            Text(
                              widget.ctrl.descontarCartasEnDecks
                                  ? '$enUso copias en uso ($disponibles libres)'
                                  : '$enUso copias en uso',
                              style: TextStyle(
                                color: Colors.amber.shade700,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$cantidad/$maxCopias',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color:
                              Theme.of(context).colorScheme.onPrimaryContainer,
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
                      onPaso: () => widget.ctrl
                          .ajustarStockEnPerfil(_perfilActivo, codigo, -10),
                    ),
                    const SizedBox(width: 4),
                    BotonCantidadHold(
                      etiqueta: '-5',
                      onPaso: () => widget.ctrl
                          .ajustarStockEnPerfil(_perfilActivo, codigo, -5),
                    ),
                    const SizedBox(width: 4),
                    BotonCantidadHold(
                      etiqueta: '-1',
                      onPaso: () => widget.ctrl
                          .ajustarStockEnPerfil(_perfilActivo, codigo, -1),
                    ),
                    const SizedBox(width: 10),
                    BotonCantidadHold(
                      etiqueta: '+1',
                      onPaso: () => widget.ctrl
                          .ajustarStockEnPerfil(_perfilActivo, codigo, 1),
                    ),
                    const SizedBox(width: 4),
                    BotonCantidadHold(
                      etiqueta: '+5',
                      onPaso: () => widget.ctrl
                          .ajustarStockEnPerfil(_perfilActivo, codigo, 5),
                    ),
                    const SizedBox(width: 4),
                    BotonCantidadHold(
                      etiqueta: '+10',
                      onPaso: () => widget.ctrl
                          .ajustarStockEnPerfil(_perfilActivo, codigo, 10),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        // MODO BASE DE DATOS, COPIA ÚNICA O SOLO LECTURA
        return Opacity(
          opacity: (faltaEnBD && !(_modoCrearReceta && enBorrador > 0))
              ? 0.45
              : 1.0,
          child: ListTile(
            dense: true,
            onTap: (_esNube && _esSoloLectura && !widget.soloLectura)
                ? () {
                    final codNube = _codigoNubeActivo!;
                    final nomNube =
                        widget.ctrl.inventariosNube[codNube]?.nombre ?? codNube;
                    _preguntarCrearListaDesdeNube(codNube, nomNube, codigo);
                  }
                : null,
            leading: CardThumbnail(ctrl: widget.ctrl, codigo: codigo),
            title: Text(
              widget.ctrl.formatearCarta(codigo),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: (regla != null || enUso > 0)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (regla != null)
                        Text(
                          regla.texto,
                          style: TextStyle(
                            color: regla.color,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      if (enUso > 0)
                        Text(
                          widget.ctrl.descontarCartasEnDecks
                              ? '$enUso copias en uso ($disponibles libres)'
                              : '$enUso copias en uso',
                          style: TextStyle(
                            color: Colors.amber.shade700,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  )
                : null,
            trailing: (_esBaseDeDatos && _modoCrearReceta)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: enBorrador <= 0
                            ? null
                            : () {
                                setState(() {
                                  if (enBorrador == 1) {
                                    _borradorReceta.remove(codigo);
                                  } else {
                                    _borradorReceta[codigo] = enBorrador - 1;
                                  }
                                });
                              },
                      ),
                      Text(
                        '$enBorrador/$maxCopias',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: enBorrador >= maxCopias
                            ? null
                            : () => setState(
                                () => _borradorReceta[codigo] = enBorrador + 1),
                      ),
                    ],
                  )
                : _soloCopiaUnica
                    ? Icon(
                        cantidad > 0
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: cantidad > 0 ? Colors.green : Colors.grey,
                        size: 22,
                      )
                    : Text(
                        '$cantidad/$maxCopias',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: faltaEnBD ? Colors.grey : null,
                        ),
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
          final url = widget.ctrl.imagenCarta(codigo);
          final regla = widget.ctrl.infoReglaCarta(codigo);

          return GestureDetector(
            onTap: () {
              if (_esNube && _esSoloLectura && !widget.soloLectura) {
                final codNube = _codigoNubeActivo!;
                final nomNube =
                    widget.ctrl.inventariosNube[codNube]?.nombre ?? codNube;
                _preguntarCrearListaDesdeNube(codNube, nomNube, codigo);
              } else {
                mostrarBurbujaCarta(context, widget.ctrl, codigo);
              }
            },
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
                  if (regla != null)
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

  Map<String, Map<String, int>> _construirMapaCombinable() {
    final mapa = Map<String, Map<String, int>>.from(
      widget.ctrl.otrosInventarios,
    );
    widget.ctrl.inventariosNube.forEach((cod, cfg) {
      if (widget.ctrl.puedeEditarNubeAhora(cod)) {
        mapa['${AppController.prefijoNube}$cod'] = cfg.cartas;
      }
    });
    return mapa;
  }

  @override
  Widget build(BuildContext context) {
    final perfil = _perfilActivo;
    if (perfil != null &&
        !_esBaseDeDatos &&
        !_esNube &&
        !widget.ctrl.otrosInventarios.containsKey(perfil)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.ctrl.seleccionarInventario(null);
      });
    }

    final query = _busqueda.trim().toLowerCase();
    final Iterable<String> fuenteCodigos =
        _esBaseDeDatos ? widget.ctrl.catalogo.keys : _invActual.keys;

    final codigosFiltrados = fuenteCodigos.where((codigo) {
      if (query.isEmpty) return true;
      final nombre = (widget.ctrl.catalogo[codigo]?['nombre'] as String? ?? '')
          .toLowerCase();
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
    final otrosNombres = widget.ctrl.otrosInventarios.keys.toList()..sort();
    final nubeConfigs = widget.ctrl.inventariosNube.values.toList()
      ..sort((a, b) => a.nombre.compareTo(b.nombre));

    final nubeConPermiso = _esNube &&
        (widget.ctrl.inventariosNube[_codigoNubeActivo]?.puedeEditar ?? false);

    final tituloAppBar = widget.tituloExterno != null
        ? '${widget.tituloExterno} ($totalCopias)'
        : _esBaseDeDatos
            ? 'Base de datos (${widget.ctrl.catalogo.length})'
            : _esNube
                ? '${widget.ctrl.inventariosNube[_codigoNubeActivo]?.nombre ?? 'Nube'} ($totalCopias)'
                : perfil != null
                    ? '$perfil ($totalCopias)'
                    : _soloCopiaUnica
                        ? 'Colección ($totalUnicas únicas)'
                        : 'Inventario ($totalCopias)';

    return Scaffold(
      appBar: AppBar(
        title: Text(tituloAppBar),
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
                if (opcion == 'import_nube_json') _importarJsonEnNubeActiva();
                if (opcion == 'backup_out') {
                  widget.ctrl.exportarRespaldoCompleto();
                }
                if (opcion == 'ajustes') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AjustesView(ctrl: widget.ctrl),
                    ),
                  );
                }
                if (opcion == 'backup_in') _importarRespaldo();
                if (opcion == 'merge_inv') {
                  final combinables = _construirMapaCombinable();
                  mostrarDialogoCombinarInventarios(
                    context,
                    otrosPerfiles: combinables.keys.toList()..sort(),
                    onCombinar: widget.ctrl.combinarInventarios,
                  );
                }
                if (opcion == 'transfer_inv') {
                  mostrarSheetTransferirNuevoInventario(
                    context,
                    inventarioPrincipal: widget.ctrl.inventario,
                    otrosInventarios: _construirMapaCombinable(),
                    catalogo: widget.ctrl.catalogo,
                    formatearCarta: widget.ctrl.formatearCarta,
                    miniaturaCarta: (c) =>
                        CardThumbnail(ctrl: widget.ctrl, codigo: c),
                    onConfirmar: widget.ctrl.transferirACrearInventario,
                  );
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'share_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.share),
                    title: Text('Compartir inventario actual (JSON)'),
                  ),
                ),
                if (_esNube && nubeConPermiso)
                  const PopupMenuItem(
                    value: 'import_nube_json',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.cloud_upload),
                      title: Text('Importar JSON a esta nube'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'open_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.folder_shared),
                    title: Text('Abrir / guardar archivo JSON'),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'merge_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.merge_type),
                    title: Text('Combinar inventarios'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'transfer_inv',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.drive_file_move_outline),
                    title: Text('Crear inventario transfiriendo'),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'backup_out',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.cloud_download_outlined),
                    title: Text('Exportar respaldo completo'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'backup_in',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.restore),
                    title: Text('Restaurar respaldo'),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'ajustes',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.settings),
                    title: Text('Ajustes'),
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
                    selected: perfil == null,
                    onSelected: (_) {
                      setState(() {
                        _modoCrearReceta = false;
                        _borradorReceta.clear();
                        _modoSolicitudNube = false;
                        _borradorSolicitudNube.clear();
                        _mostrarPasswordNube = false;
                      });
                      widget.ctrl.seleccionarInventario(null);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ActionChip(
                      tooltip: 'Añadir inventario local o compartido',
                      label: const Icon(Icons.add, size: 18),
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      onPressed: _mostrarMenuMasInventarios,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      avatar: const Icon(Icons.menu_book, size: 16),
                      label: const Text('Base de datos'),
                      selected: _esBaseDeDatos,
                      onSelected: (_) {
                        setState(() {
                          _modoSolicitudNube = false;
                          _borradorSolicitudNube.clear();
                          _mostrarPasswordNube = false;
                        });
                        widget.ctrl
                            .seleccionarInventario(AppController.claveBD);
                      },
                    ),
                  ),
                  ...otrosNombres.map((nombre) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: InputChip(
                          label: Text(nombre),
                          selected: perfil == nombre,
                          onSelected: (_) {
                            setState(() {
                              _modoCrearReceta = false;
                              _borradorReceta.clear();
                              _modoSolicitudNube = false;
                              _borradorSolicitudNube.clear();
                              _mostrarPasswordNube = false;
                            });
                            widget.ctrl.seleccionarInventario(nombre);
                          },
                          onDeleted: () => _confirmarBorrarInventario(nombre),
                        ),
                      )),
                  ...nubeConfigs.map((cfg) {
                    final clave = '${AppController.prefijoNube}${cfg.codigo}';
                    return Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: InputChip(
                        avatar: Icon(
                          cfg.puedeEditar
                              ? Icons.cloud_done_outlined
                              : Icons.visibility_outlined,
                          size: 16,
                        ),
                        label: Text(cfg.nombre),
                        selected: perfil == clave,
                        onSelected: (_) {
                          setState(() {
                            _modoCrearReceta = false;
                            _borradorReceta.clear();
                            _modoSolicitudNube = false;
                            _borradorSolicitudNube.clear();
                            _mostrarPasswordNube = false;
                          });
                          widget.ctrl.seleccionarInventario(clave);
                        },
                        onDeleted: () =>
                            _confirmarSalirNube(cfg.codigo, cfg.nombre),
                      ),
                    );
                  }),
                ],
              ),
            ),
          if (!widget.soloLectura && _esNube) _construirBannerNube(),
          if (!widget.soloLectura && _esBaseDeDatos)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _modoCrearReceta
                          ? 'Selecciona cartas con + y -'
                          : 'Explora el catálogo o crea una receta',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      setState(() {
                        _modoCrearReceta = !_modoCrearReceta;
                        if (_modoCrearReceta) _vistaCuadricula = false;
                        if (!_modoCrearReceta) _borradorReceta.clear();
                      });
                    },
                    icon: Icon(
                        _modoCrearReceta ? Icons.close : Icons.receipt_long),
                    label: Text(_modoCrearReceta ? 'Cancelar' : 'Crear receta'),
                  ),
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
                        child: Text(
                            'No hay cartas que coincidan con la búsqueda.'),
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
                                'exp_${perfil}_${exp}_$expandirAuto'),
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
      floatingActionButton:
          (!widget.soloLectura && !_esBaseDeDatos && !_esSoloLectura)
              ? FloatingActionButton.extended(
                  onPressed: _dialogoRegistrarPorCodigo,
                  icon: const Icon(Icons.add_card),
                  label: const Text('Por código'),
                )
              : null,
      bottomNavigationBar: (_esBaseDeDatos && _modoCrearReceta)
          ? SafeArea(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          int eggs = 0;
                          int main = 0;
                          _borradorReceta.forEach((cod, cant) {
                            if (widget.ctrl.esDigiEgg(cod)) {
                              eggs += cant;
                            } else {
                              main += cant;
                            }
                          });
                          return Text(
                            'Digi-Eggs: $eggs/5  •  Deck: $main/50',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          );
                        },
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _borradorReceta.isEmpty
                          ? null
                          : _guardarBorradorComoReceta,
                      icon: const Icon(Icons.save),
                      label: const Text('Guardar receta'),
                    ),
                  ],
                ),
              ),
            )
          : (_esNube && _modoSolicitudNube)
              ? SafeArea(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      border: Border(
                        top: BorderSide(
                          color: Theme.of(context).dividerColor,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Lista: ${_borradorSolicitudNube.values.fold(0, (a, b) => a + b)} cartas',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _modoSolicitudNube = false;
                            _borradorSolicitudNube.clear();
                          }),
                          child: const Text('Cancelar'),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.icon(
                          onPressed: _borradorSolicitudNube.isEmpty
                              ? null
                              : _enviarListaSolicitudNube,
                          icon: const Icon(Icons.send, size: 16),
                          label: const Text('Enviar lista'),
                        ),
                      ],
                    ),
                  ),
                )
              : null,
    );
  }
}