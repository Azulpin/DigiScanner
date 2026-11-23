import 'package:flutter/material.dart';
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
            ],
          );
        },
      ),
    );
  }
}