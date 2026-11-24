import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';


class CardRuleInfo {
  final String texto;
  final String corto;
  final Color color;
  const CardRuleInfo(this.texto, this.corto, this.color);
}

class EstadoValidacionDeck {
  final bool esIlegal;
  final bool faltanCartasEnInventario;
  final List<String> motivosIlegales;
  final List<String> motivosFaltantes;

  const EstadoValidacionDeck({
    required this.esIlegal,
    required this.faltanCartasEnInventario,
    required this.motivosIlegales,
    required this.motivosFaltantes,
  });

  bool get tieneAvisos => esIlegal || faltanCartasEnInventario;
}

class AppController extends ChangeNotifier {
  Map<String, dynamic> catalogo = {};
  Map<String, Map<String, int>> decks = {};
  Map<String, Map<String, int>> deckStats = {};
  Map<String, int> inventario = {};
  Map<String, Map<String, int>> otrosInventarios = {};
  Map<String, Map<String, int>> recetas = {};

  bool cargado = false;
  bool descontarCartasEnDecks = false;

  List<List<String>> parejasProhibidas = [];
  var gruposEleccion = [];

  static const _urlMetadata =
      'https://raw.githubusercontent.com/Azulpin/DigiScanner-release/main/metadata.json';
  static const _urlCards =
      'https://raw.githubusercontent.com/Azulpin/DigiScanner-release/main/cards.json';
  static const _keyVersionDb = 'cards_db_version';

  Future<String> _cargarJsonCartasConActualizacion() async {
      final dir = await getApplicationDocumentsDirectory();
      final archivoLocal = File('${dir.path}/cards_cache.json');
      final prefs = await SharedPreferences.getInstance();
      final versionLocal = prefs.getInt(_keyVersionDb) ?? 0;
      final ts = DateTime.now().millisecondsSinceEpoch;

      try {
        final respMeta = await http
            .get(Uri.parse('$_urlMetadata?t=$ts'))
            .timeout(const Duration(seconds: 8));

        debugPrint('DB Meta status: ${respMeta.statusCode} | body: ${respMeta.body}');

        if (respMeta.statusCode == 200) {
          final meta = jsonDecode(respMeta.body) as Map<String, dynamic>;
          final versionRemota = (meta['version'] as num?)?.toInt() ?? 0;

          if (versionRemota > versionLocal || !await archivoLocal.exists()) {
            debugPrint('Descargando cards.json (v$versionLocal -> v$versionRemota)...');
            final respCards = await http
                .get(Uri.parse('$_urlCards?t=$ts'))
                .timeout(const Duration(seconds: 20));

            debugPrint('DB Cards status: ${respCards.statusCode} | bytes: ${respCards.bodyBytes.length}');

            if (respCards.statusCode == 200) {
              // Valida que sea un JSON correcto antes de guardarlo
              jsonDecode(respCards.body);
              await archivoLocal.writeAsString(respCards.body);
              await prefs.setInt(_keyVersionDb, versionRemota);
              debugPrint('DB actualizada correctamente a v$versionRemota');
            }
          } else {
            debugPrint('DB ya actualizada (v$versionLocal)');
          }
        }
      } catch (e) {
        debugPrint('Error actualizando DB remota: $e');
      }

      if (await archivoLocal.exists()) {
        debugPrint('Cargando cards desde caché local');
        return archivoLocal.readAsString();
      }
      debugPrint('Cargando cards desde assets');
      return rootBundle.loadString('assets/cards.json');
    }
  List<String> validarCombinacionesDeck(Map<String, int> cartasDeck) {
    final presentes = cartasDeck.entries
        .where((e) => e.value > 0)
        .map((e) => e.key)
        .toSet();
    final avisos = <String>[];

    for (final pareja in parejasProhibidas) {
      final coinciden = pareja.where(presentes.contains).toList();
      if (coinciden.length >= 2) {
        avisos.add('Pareja prohibida junta: ${coinciden.join(" + ")}');
      }
    }

    for (final grupo in gruposEleccion) {
      final titulo = grupo['titulo'] as String? ?? 'Restricción de elección';
      final codigosGrupo = List<String>.from(grupo['codigos'] as List? ?? []);
      final coinciden = codigosGrupo.where(presentes.contains).toList();
      if (coinciden.length >= 2) {
        avisos.add('$titulo: ${coinciden.join(", ")}');
      }
    }

    return avisos;
  }

  EstadoValidacionDeck evaluarDeck(Map<String, int> cartasDeck) {
    final motivosIlegales = <String>[];
    final motivosFaltantes = <String>[];

    for (final entry in cartasDeck.entries) {
      final codigo = entry.key;
      final pedidas = entry.value;
      if (pedidas <= 0) continue;

      final maxPermitidas = maxCopiasCarta(codigo);
      if (maxPermitidas == 0) {
        motivosIlegales.add('$codigo está baneada y no se puede jugar.');
      } else if (pedidas > maxPermitidas) {
        motivosIlegales.add(
          '$codigo permite máximo $maxPermitidas copia${maxPermitidas == 1 ? '' : 's'}, pero el deck tiene $pedidas.',
        );
      }

      final enAlmacen = inventario[codigo] ?? 0;
      if (pedidas > enAlmacen) {
        motivosFaltantes.add(
          '$codigo este deck necesita $pedidas copias pero hay $enAlmacen en almacenamiento.',
        );
      }
    }

    motivosIlegales.addAll(validarCombinacionesDeck(cartasDeck));

    return EstadoValidacionDeck(
      esIlegal: motivosIlegales.isNotEmpty,
      faltanCartasEnInventario: motivosFaltantes.isNotEmpty,
      motivosIlegales: motivosIlegales,
      motivosFaltantes: motivosFaltantes,
    );
  }

  // ==================== CARGA Y GUARDADO ====================

  Future<void> cargarTodo() async {
      final jsonStr = await _cargarJsonCartasConActualizacion();
      final prefs = await SharedPreferences.getInstance();
      final decodedCatalogo = jsonDecode(jsonStr) as Map<String, dynamic>;

    if (decodedCatalogo.containsKey('cartas') &&
        decodedCatalogo['cartas'] is Map) {
      catalogo = Map<String, dynamic>.from(decodedCatalogo['cartas'] as Map);
      parejasProhibidas =
          ((decodedCatalogo['parejas_prohibidas'] as List?) ?? [])
              .map((p) => List<String>.from(p as List))
              .toList();
      gruposEleccion = ((decodedCatalogo['grupos_eleccion'] as List?) ?? [])
          .map((g) => Map<String, dynamic>.from(g as Map))
          .toList();
    } else {
      catalogo = decodedCatalogo;
      parejasProhibidas = [];
      gruposEleccion = [];
    }

    decks = _decodificarMapaAnidado(prefs.getString('decks_guardados'));
    deckStats = _decodificarMapaAnidado(prefs.getString('decks_stats'));
    otrosInventarios =
        _decodificarMapaAnidado(prefs.getString('otros_inventarios'));
    recetas = _decodificarMapaAnidado(prefs.getString('recetas_guardadas'));

    final invRaw = prefs.getString('inventario_guardado');
    inventario = invRaw != null
        ? Map<String, int>.from(jsonDecode(invRaw) as Map)
        : {};

    descontarCartasEnDecks =
        prefs.getBool('descontar_cartas_en_decks') ?? false;

    cargado = true;
    notifyListeners();
  }

  void cambiarDescontarCartasEnDecks(bool valor) {
    descontarCartasEnDecks = valor;
    notifyListeners();
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setBool('descontar_cartas_en_decks', valor),
    );
  }

  int copiasEnDecks(String codigo) {
    int total = 0;
    for (final cartasDeck in decks.values) {
      total += cartasDeck[codigo] ?? 0;
    }
    return total;
  }

  int copiasDisponibles(String codigo) {
    final stockAlmacen = inventario[codigo] ?? 0;
    if (!descontarCartasEnDecks) return stockAlmacen;
    final enUso = copiasEnDecks(codigo);
    return (stockAlmacen - enUso).clamp(0, 999999);
  }

  int totalCopiasEnDecks() {
    int total = 0;
    for (final cartasDeck in decks.values) {
      for (final cant in cartasDeck.values) {
        total += cant;
      }
    }
    return total;
  }

  Map<String, Map<String, int>> _decodificarMapaAnidado(String? raw) {
    final Map<String, Map<String, int>> res = {};
    if (raw == null) return res;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded.forEach((k, v) {
      res[k] = Map<String, int>.from(v as Map);
    });
    return res;
  }

  Future<void> _guardarDecksEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('decks_guardados', jsonEncode(decks));
    await prefs.setString('decks_stats', jsonEncode(deckStats));
  }

  Future<void> _guardarInventarioEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('inventario_guardado', jsonEncode(inventario));
  }

  Future<void> _guardarOtrosInventariosEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('otros_inventarios', jsonEncode(otrosInventarios));
  }

  Future<void> _guardarRecetasEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recetas_guardadas', jsonEncode(recetas));
  }

  // ==================== UTILIDADES DE CARTAS ====================

  String formatearCarta(String codigo) {
    final info = catalogo[codigo];
    if (info == null) return codigo;
    return '${info['nombre']} $codigo ${info['rareza']}';
  }

  String? imagenCarta(String codigo) => catalogo[codigo]?['imagen'] as String?;

  bool esDigiEgg(String codigo) =>
      (catalogo[codigo]?['tipo'] as String? ?? '').toLowerCase() == 'digi-egg';

  int maxCopiasCarta(String codigo) {
    final max = catalogo[codigo]?['max_copias'];
    return (max is int) ? max : 4;
  }

  CardRuleInfo? infoReglaCarta(String codigo) {
    final max = catalogo[codigo]?['max_copias'];
    if (max is! int || max == 4) return null;
    if (max == 0) return const CardRuleInfo('Prohibida (0)', 'BAN', Colors.red);
    if (max == 1) {
      return const CardRuleInfo('Limitada a 1', 'LIM 1', Colors.orange);
    }
    return CardRuleInfo('Hasta $max copias', 'MAX $max', Colors.blue);
  }

  // ==================== DECKS Y RECETAS ====================

  void guardarDeck(String nombre, Map<String, int> cartas) {
    decks[nombre] = Map<String, int>.from(cartas);
    deckStats.putIfAbsent(nombre, () => {'w': 0, 'l': 0});
    notifyListeners();
    _guardarDecksEnDisco();
  }

  void actualizarStatsDeck(String nombre, int wins, int losses) {
    deckStats[nombre] = {
      'w': wins.clamp(0, 9999),
      'l': losses.clamp(0, 9999),
    };
    notifyListeners();
    _guardarDecksEnDisco();
  }

  void eliminarDeck(String nombre) {
    decks.remove(nombre);
    deckStats.remove(nombre);
    notifyListeners();
    _guardarDecksEnDisco();
  }

  void restarCartasDeDeck(String deckObjetivo, Map<String, int> cartasAQuitar) {
    final objetivo = decks[deckObjetivo];
    if (objetivo == null) return;

    cartasAQuitar.forEach((cod, cant) {
      if (objetivo.containsKey(cod)) {
        final restante = objetivo[cod]! - cant;
        if (restante <= 0) {
          objetivo.remove(cod);
        } else {
          objetivo[cod] = restante;
        }
      }
    });
    notifyListeners();
    _guardarDecksEnDisco();
  }

  void guardarReceta(String nombre, Map<String, int> cartas) {
    recetas[nombre] = Map<String, int>.from(cartas);
    notifyListeners();
    _guardarRecetasEnDisco();
  }

  void eliminarReceta(String nombre) {
    recetas.remove(nombre);
    notifyListeners();
    _guardarRecetasEnDisco();
  }

  // ==================== INVENTARIOS ====================

  void sumarAlInventario(Map<String, int> cartas) {
    cartas.forEach((codigo, cantidad) {
      inventario[codigo] = (inventario[codigo] ?? 0) + cantidad;
    });
    notifyListeners();
    _guardarInventarioEnDisco();
  }

  void ajustarStockInventario(String codigo, int delta) {
    final nuevo = (inventario[codigo] ?? 0) + delta;
    if (nuevo <= 0) {
      inventario.remove(codigo);
    } else {
      inventario[codigo] = nuevo;
    }
    notifyListeners();
    _guardarInventarioEnDisco();
  }

  void guardarOtroInventario(String nombre, Map<String, int> cartas) {
    otrosInventarios[nombre] = Map<String, int>.from(cartas);
    notifyListeners();
    _guardarOtrosInventariosEnDisco();
  }

  void eliminarOtroInventario(String nombre) {
    otrosInventarios.remove(nombre);
    notifyListeners();
    _guardarOtrosInventariosEnDisco();
  }

  void combinarInventarios(String? origen, String? destino, bool borrarOrigen) {
    final mapaOrigen = origen == null
        ? Map<String, int>.from(inventario)
        : Map<String, int>.from(otrosInventarios[origen] ?? {});

    if (destino == null) {
      mapaOrigen.forEach((cod, cant) {
        inventario[cod] = (inventario[cod] ?? 0) + cant;
      });
    } else {
      final dest = Map<String, int>.from(otrosInventarios[destino] ?? {});
      mapaOrigen.forEach((cod, cant) {
        dest[cod] = (dest[cod] ?? 0) + cant;
      });
      otrosInventarios[destino] = dest;
    }

    if (borrarOrigen) {
      if (origen == null) {
        inventario.clear();
      } else {
        otrosInventarios.remove(origen);
      }
    }

    notifyListeners();
    _guardarInventarioEnDisco();
    _guardarOtrosInventariosEnDisco();
  }

  void transferirACrearInventario(
    String? origen,
    String nombreNuevo,
    Map<String, int> cartasAMover,
    bool restarDeOrigen,
  ) {
    final nuevo = Map<String, int>.from(otrosInventarios[nombreNuevo] ?? {});
    cartasAMover.forEach((cod, cant) {
      nuevo[cod] = (nuevo[cod] ?? 0) + cant;
    });
    otrosInventarios[nombreNuevo] = nuevo;

    if (restarDeOrigen) {
      final mapaOrigen = origen == null ? inventario : otrosInventarios[origen];
      if (mapaOrigen != null) {
        cartasAMover.forEach((cod, cant) {
          final restante = (mapaOrigen[cod] ?? 0) - cant;
          if (restante <= 0) {
            mapaOrigen.remove(cod);
          } else {
            mapaOrigen[cod] = restante;
          }
        });
      }
    }

    notifyListeners();
    _guardarInventarioEnDisco();
    _guardarOtrosInventariosEnDisco();
  }

  // ==================== RESPALDOS ====================

  Future<void> exportarRespaldoCompleto() async {
    final backup = {
      'version': 1,
      'tipo': 'backup',
      'fecha': DateTime.now().toIso8601String(),
      'decks': decks,
      'deckStats': deckStats,
      'inventario': inventario,
      'otrosInventarios': otrosInventarios,
      'recetas': recetas,
    };

    final dir = await getTemporaryDirectory();
    final fecha = DateTime.now().toIso8601String().substring(0, 10);
    final file = File('${dir.path}/digimon_respaldo_$fecha.json');
    await file.writeAsString(jsonEncode(backup));

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Respaldo completo Digimon Scanner ($fecha)',
    );
  }

  Future<dynamic> seleccionarArchivoBackup() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null) return null;
    final contenido = utf8.decode(await picked.readAsBytes());
    return jsonDecode(contenido) as Map<String, dynamic>;
  }

  Future<void> restaurarDatosBackup(Map<String, dynamic> data) async {
    final nuevosDecks = <String, Map<String, int>>{};
    (data['decks'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevosDecks[k] = Map<String, int>.from(v as Map);
    });

    final nuevosStats = <String, Map<String, int>>{};
    (data['deckStats'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevosStats[k] = Map<String, int>.from(v as Map);
    });

    final nuevoInv = Map<String, int>.from(data['inventario'] as Map? ?? {});

    final nuevosOtros = <String, Map<String, int>>{};
    (data['otrosInventarios'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevosOtros[k] = Map<String, int>.from(v as Map);
    });

    final nuevasRecetas = <String, Map<String, int>>{};
    (data['recetas'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      nuevasRecetas[k] = Map<String, int>.from(v as Map);
    });

    decks = nuevosDecks;
    deckStats = nuevosStats;
    inventario = nuevoInv;
    if (data.containsKey('otrosInventarios')) otrosInventarios = nuevosOtros;
    if (data.containsKey('recetas')) recetas = nuevasRecetas;

    notifyListeners();
    await _guardarDecksEnDisco();
    await _guardarInventarioEnDisco();
    await _guardarOtrosInventariosEnDisco();
    await _guardarRecetasEnDisco();
  }
}