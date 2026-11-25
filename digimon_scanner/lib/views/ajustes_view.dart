import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../controllers/app_controller.dart';

class AjustesView extends StatelessWidget {
  final AppController ctrl;

  const AjustesView({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes'),
      ),
      body: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              SwitchListTile(
                title: const Text('Descontar cartas usadas en decks'),
                subtitle: const Text(
                  'Resta del stock disponible las copias asignadas a tus decks',
                ),
                value: ctrl.descontarCartasEnDecks,
                onChanged: ctrl.cambiarDescontarCartasEnDecks,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.upload_file),
                title: const Text('Exportar respaldo completo'),
                subtitle: const Text('Guarda o comparte un JSON con tus datos'),
                onTap: () => ctrl.exportarRespaldoCompleto(),
              ),
              ListTile(
                leading: const Icon(Icons.download),
                title: const Text('Restaurar respaldo desde archivo'),
                subtitle: const Text('Carga un archivo .json de respaldo'),
                onTap: () async {
                  final data = await ctrl.seleccionarArchivoBackup();
                  if (data is Map<String, dynamic>) {
                    await ctrl.restaurarDatosBackup(data);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Respaldo restaurado correctamente'),
                        ),
                      );
                    }
                  }
                },
              ),
              const Divider(height: 32),
              HealthCheckDevOpsCard(ctrl: ctrl),
            ],
          );
        },
      ),
    );
  }
}

class HealthCheckDevOpsCard extends StatefulWidget {
  final AppController ctrl;

  const HealthCheckDevOpsCard({super.key, required this.ctrl});

  @override
  State<HealthCheckDevOpsCard> createState() => _HealthCheckDevOpsCardState();
}

class _HealthCheckDevOpsCardState extends State<HealthCheckDevOpsCard> {
  String _dbVersion = 'Cargando...';
  bool _sincronizando = false;

  @override
  void initState() {
    super.initState();
    _cargarInfoLocal();
  }

  Future<void> _cargarInfoLocal() async {
    final prefs = await SharedPreferences.getInstance();
    String versionDetectada = 'Local / integrada';
    for (final key in prefs.getKeys()) {
      if (key.toLowerCase().contains('version')) {
        final val = prefs.get(key);
        if (val != null) {
          versionDetectada = val.toString();
          break;
        }
      }
    }
    if (mounted) {
      setState(() => _dbVersion = versionDetectada);
    }
  }

  Future<void> _forzarActualizacionCatalogo() async {
    setState(() => _sincronizando = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final keysVersion = prefs
          .getKeys()
          .where((k) => k.toLowerCase().contains('version'))
          .toList();
      for (final k in keysVersion) {
        await prefs.remove(k);
      }
      await widget.ctrl.cargarTodo();
      await _cargarInfoLocal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Catálogo actualizado (${widget.ctrl.catalogo.length} cartas).',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sincronizando = false);
    }
  }

  void _copiarInformeDiagnostico() {
    final firebaseOk = widget.ctrl.nubeService.disponible;
    final crashlyticsOk =
        FirebaseCrashlytics.instance.isCrashlyticsCollectionEnabled;
    final deviceCorto = widget.ctrl.miDeviceId.length > 8
        ? widget.ctrl.miDeviceId.substring(0, 8)
        : widget.ctrl.miDeviceId;

    final informe = '''
DigiScanner - Health Check
• Realtime DB: ${firebaseOk ? 'Conectado' : 'Sin conexión'}
• Crashlytics: ${crashlyticsOk ? 'Activo' : 'Inactivo'}
• Catálogo: ${widget.ctrl.catalogo.length} cartas (v: $_dbVersion)
• Listas nube activas: ${widget.ctrl.inventariosNube.length}
• Device ID: $deviceCorto
'''
        .trim();

    Clipboard.setData(ClipboardData(text: informe));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Informe de diagnóstico copiado')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final firebaseOk = widget.ctrl.nubeService.disponible;
    final crashlyticsOk =
        FirebaseCrashlytics.instance.isCrashlyticsCollectionEnabled;
    final deviceCorto = widget.ctrl.miDeviceId.length > 8
        ? widget.ctrl.miDeviceId.substring(0, 8)
        : widget.ctrl.miDeviceId;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.monitor_heart_outlined, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Diagnóstico del sistema (Health Check)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                IconButton(
                  tooltip: 'Copiar informe técnico',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: _copiarInformeDiagnostico,
                ),
              ],
            ),
            const SizedBox(height: 8),
            _filaEstado(
              'Firebase Realtime Database',
              firebaseOk ? 'Conectado' : 'No disponible',
              firebaseOk ? Colors.green : Colors.red,
            ),
            _filaEstado(
              'Firebase Crashlytics',
              crashlyticsOk ? 'Monitorizando' : 'Desactivado',
              crashlyticsOk ? Colors.green : Colors.orange,
            ),
            _filaEstado(
              'Base de datos de cartas',
              '${widget.ctrl.catalogo.length} cartas ($_dbVersion)',
              widget.ctrl.catalogo.isNotEmpty ? Colors.green : Colors.red,
            ),
            _filaEstado(
              'ID de sesión (Lock)',
              deviceCorto,
              Colors.blueGrey,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed:
                    _sincronizando ? null : _forzarActualizacionCatalogo,
                icon: _sincronizando
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync, size: 18),
                label: Text(_sincronizando
                    ? 'Sincronizando catálogo...'
                    : 'Forzar actualización de cartas'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filaEstado(String etiqueta, String valor, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(Icons.circle, size: 10, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(etiqueta, style: const TextStyle(fontSize: 13)),
          ),
          Text(
            valor,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ],
      ),
    );
  }
}