import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateService {
  static const _urlReleases =
      'https://api.github.com/repos/Azulpin/DigiScanner-release/releases';

  static Future<void> comprobarActualizacion(BuildContext context) async {
    try {
      final info = await PackageInfo.fromPlatform();
      final versionActual = info.version; // ej: "0.8.0"

      final resp = await http
          .get(Uri.parse(_urlReleases))
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) return;

      final releases = jsonDecode(resp.body) as List<dynamic>;
      if (releases.isEmpty) return;

      final ultimo = releases.first as Map<String, dynamic>;
      final tagRemoto = (ultimo['tag_name'] as String? ?? '');
      final notas = (ultimo['body'] as String? ?? '').trim();
      final htmlUrl = ultimo['html_url'] as String? ?? '';

      if (!_esVersionMayor(tagRemoto, versionActual)) return;

      // Busca el enlace directo al .apk en los Assets; si no hay, abre la página del Release
      String urlDescarga = htmlUrl;
      final assets = (ultimo['assets'] as List<dynamic>? ?? []);
      for (final asset in assets) {
        final nombre = (asset['name'] as String? ?? '').toLowerCase();
        if (nombre.endsWith('.apk')) {
          urlDescarga = asset['browser_download_url'] as String? ?? htmlUrl;
          break;
        }
      }

      if (!context.mounted) return;

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Nueva versión disponible ($tagRemoto)'),
          content: SingleChildScrollView(
            child: Text(
              notas.isNotEmpty
                  ? notas
                  : 'Hay una nueva versión de DigiScanner lista para descargar.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Más tarde'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Actualizar'),
              onPressed: () async {
                Navigator.pop(ctx);
                final uri = Uri.parse(urlDescarga);
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('Error comprobando actualización: $e');
    }
  }

  /// Compara versiones tipo "v0.8.1-beta.1" contra "0.8.0"
  static bool _esVersionMayor(String remota, String local) {
    final reg = RegExp(r'(\d+)\.(\d+)\.(\d+)');
    final matchRemota = reg.firstMatch(remota);
    final matchLocal = reg.firstMatch(local);
    if (matchRemota == null || matchLocal == null) return false;

    for (int i = 1; i <= 3; i++) {
      final r = int.parse(matchRemota.group(i)!);
      final l = int.parse(matchLocal.group(i)!);
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }
}