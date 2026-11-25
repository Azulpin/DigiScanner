import 'dart:convert';
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'controllers/app_controller.dart';
import 'views/decks_view.dart';
import 'views/inventory_view.dart';
import 'views/scanner_view.dart';
import 'views/splash_view.dart';
import 'services/update_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'views/memory_gauge_view.dart';

late List<CameraDescription> _cameras;
final AppController _appController = AppController();
const _fileChannel = MethodChannel('DigiScanner/file_intent');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _cameras = await availableCameras();
  _appController.cargarTodo();
  await Firebase.initializeApp();

    // Envía errores de interfaz Flutter a Crashlytics
  FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;

  // Envía errores asíncronos (red, Firebase, hilos) a Crashlytics
  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      title: 'DigiScanner',
      home: SplashView(
        ctrl: _appController,
        destino: DigimonHomeShell(ctrl: _appController),
      ),
    ),
  );
}

class DigimonHomeShell extends StatefulWidget {
  final AppController ctrl;

  const DigimonHomeShell({
    super.key,
    required this.ctrl,
  });

  @override
  State<DigimonHomeShell> createState() => _DigimonHomeShellState();
}

class _DigimonHomeShellState extends State<DigimonHomeShell> {
  int _tabActual = 0;

  @override
  void initState() {
    super.initState();
    _configurarReceptorArchivos();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateService.comprobarActualizacion(context);
    });
  }

  @override
  void dispose() {
    super.dispose();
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

  Future<void> _procesarJsonExterno(String contenido) async {
    try {
      final data = jsonDecode(contenido) as Map<String, dynamic>;
      final tipo = data['tipo'];

      if (tipo == 'inventario') {
        final invExterno =
            Map<String, int>.from(data['inventario'] as Map? ?? {});
        if (!mounted) return;

        final ctrlText = TextEditingController();
        final nombrePerfil = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Inventario recibido'),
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
              ctrl: widget.ctrl,
              inventarioExterno: invExterno,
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

        await widget.ctrl.restaurarDatosBackup(data);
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
            content:
                Text('El archivo no es un JSON válido de Digimon Scanner.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.ctrl,
      builder: (context, _) {
        final Widget vistaActual = switch (_tabActual) {
          0 => ScannerView(
              key: const ValueKey('scanner_deck'),
              ctrl: widget.ctrl,
              cameras: _cameras,
              esModoInventario: false,
            ),
          1 => DecksView(ctrl: widget.ctrl),
          2 => ScannerView(
              key: const ValueKey('scanner_inventario'),
              ctrl: widget.ctrl,
              cameras: _cameras,
              esModoInventario: true,
            ),
          _ => InventoryView(ctrl: widget.ctrl),
        };

        return Scaffold(
          body: vistaActual,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabActual,
            onDestinationSelected: (index) =>
                setState(() => _tabActual = index),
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
              // Si usas NavigationBar:
              const NavigationDestination(
                icon: Icon(Icons.bolt_outlined),
                selectedIcon: Icon(Icons.bolt),
                label: 'Memoria',
              ),

              // Si usas BottomNavigationBar:
              const BottomNavigationBarItem(
                icon: Icon(Icons.bolt),
                label: 'Memoria',
              ),
            ],
          ),
        );
      },
    );
  }
}