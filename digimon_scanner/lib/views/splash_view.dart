import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../controllers/app_controller.dart';

class SplashView extends StatefulWidget {
  final AppController ctrl;
  final Widget destino;

  const SplashView({
    super.key,
    required this.ctrl,
    required this.destino,
  });

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    _cargarVersion();
    _iniciar();
  }

  Future<void> _cargarVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _version = 'Ver.${info.version}';
    });
  }

  Future<void> _iniciar() async {
    await Future.delayed(const Duration(milliseconds: 1200));
    while (!widget.ctrl.cargado) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => widget.destino),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/logo_bienvenida.png',
                width: 220,
                height: 220,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 20),
              Text(
                _version.isEmpty ? 'DigiScanner' : 'DigiScanner $_version',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}