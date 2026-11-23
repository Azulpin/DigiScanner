import 'package:flutter/material.dart';
import '../controllers/app_controller.dart';

class AjustesView extends StatelessWidget {
  final AppController ctrl;

  const AjustesView({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final totalEnDecks = ctrl.totalCopiasEnDecks();

        return Scaffold(
          appBar: AppBar(
            title: const Text('Ajustes'),
          ),
          body: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Inventario y Decks',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.inventory_2_outlined),
                title: const Text('Descontar cartas en uso en decks'),
                subtitle: Text(
                  ctrl.descontarCartasEnDecks
                      ? 'Activado: se restan las copias usadas en decks del stock disponible ($totalEnDecks copias en decks)'
                      : 'Desactivado: el stock disponible muestra el total del almacén ($totalEnDecks copias en decks)',
                ),
                value: ctrl.descontarCartasEnDecks,
                onChanged: ctrl.cambiarDescontarCartasEnDecks,
              ),
              const Divider(),
            ],
          ),
        );
      },
    );
  }
}