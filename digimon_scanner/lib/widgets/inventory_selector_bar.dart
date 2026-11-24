import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/inventario_model.dart';
import '../services/shared_inventory_service.dart';

class InventorySelectorBar extends StatelessWidget {
  final List<InventarioModel> inventarios;
  final String inventarioActivoId;
  final EstadoNubeInventario? estadoNube;
  final String miDeviceId;
  final ValueChanged<String> onSeleccionar;
  final VoidCallback onPulsarMas;
  final VoidCallback onTomarTurno;
  final VoidCallback onSoltarTurno;
  final VoidCallback onDesbloquearConPassword;

  const InventorySelectorBar({
    super.key,
    required this.inventarios,
    required this.inventarioActivoId,
    required this.estadoNube,
    required this.miDeviceId,
    required this.onSeleccionar,
    required this.onPulsarMas,
    required this.onTomarTurno,
    required this.onSoltarTurno,
    required this.onDesbloquearConPassword,
  });

  @override
  Widget build(BuildContext context) {
    final activo = inventarios.firstWhere(
      (i) => i.id == inventarioActivoId,
      orElse: () => inventarios.first,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Fila de inventarios + botón "+"
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              ...inventarios.map((inv) {
                final seleccionado = inv.id == activo.id;
                IconData? icono;
                if (inv.tipo == TipoInventario.nubeEditor) {
                  icono = Icons.cloud_done_outlined;
                } else if (inv.tipo == TipoInventario.nubeLectura) {
                  icono = Icons.visibility_outlined;
                }

                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: seleccionado,
                    avatar: icono != null ? Icon(icono, size: 16) : null,
                    label: Text(inv.nombre),
                    onSelected: (_) => onSeleccionar(inv.id),
                  ),
                );
              }),
              // Botón "+" al lado de los inventarios
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Nuevo'),
                onPressed: onPulsarMas,
              ),
            ],
          ),
        ),

        // Banner de estado si el inventario activo es compartido en la nube
        if (activo.esNube) _buildBannerNube(context, activo),
      ],
    );
  }

  Widget _buildBannerNube(BuildContext context, InventarioModel activo) {
    final colors = Theme.of(context).colorScheme;
    final codigo = activo.codigoNube ?? '';

    // 1. Modo solo lectura (importado sin contraseña)
    if (activo.tipo == TipoInventario.nubeLectura) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(Icons.visibility, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Solo lectura ($codigo)',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            TextButton.icon(
              onPressed: onDesbloquearConPassword,
              icon: const Icon(Icons.key, size: 16),
              label: const Text('Editar'),
            ),
          ],
        ),
      );
    }

    // 2. Modo editor: comprobar estado del turno en tiempo real
    final ocupadoPorOtro = estadoNube?.estaBloqueadoPorOtro(miDeviceId) ?? false;
    final tengoTurno = estadoNube?.tengoElTurno(miDeviceId) ?? false;

    if (ocupadoPorOtro) {
      final quien = estadoNube?.editorActualNombre ?? 'otro usuario';
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.hourglass_top, size: 18, color: colors.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'En uso por $quien. Esperando turno...',
                style: TextStyle(
                  fontSize: 13,
                  color: colors.onErrorContainer,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (tengoTurno) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.edit, size: 18, color: colors.onPrimaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: codigo));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Código $codigo copiado')),
                  );
                },
                child: Text(
                  'Tu turno activo • $codigo (toca para copiar)',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            FilledButton.tonal(
              onPressed: onSoltarTurno,
              child: const Text('Soltar turno'),
            ),
          ],
        ),
      );
    }

    // Libre para editar
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_open, size: 18, color: colors.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Disponible ($codigo)',
              style: TextStyle(
                fontSize: 13,
                color: colors.onSecondaryContainer,
              ),
            ),
          ),
          FilledButton(
            onPressed: onTomarTurno,
            child: const Text('Tomar turno'),
          ),
        ],
      ),
    );
  }
}