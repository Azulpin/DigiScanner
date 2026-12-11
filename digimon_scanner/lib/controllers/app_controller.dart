import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/shared_inventory_service.dart';

class CardRuleInfo {
  final String texto;
  final String corto;
  final Color color;
  const CardRuleInfo(this.texto, this.corto, this.color);
}

class ResultadoConversionReceta {
  final bool exito;
  final List<String> errores;

  const ResultadoConversionReceta({required this.exito, required this.errores});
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

class InventarioNubeConfig {
  final String codigo;
  String nombre;
  bool puedeEditar;
  String? password;
  Map<String, int> cartas;

  InventarioNubeConfig({
    required this.codigo,
    required this.nombre,
    required this.puedeEditar,
    this.password,
    Map<String, int>? cartas,
  }) : cartas = cartas ?? {};

  Map<String, dynamic> toJson() => {
    'codigo': codigo,
    'nombre': nombre,
    'puedeEditar': puedeEditar,
    if (password != null) 'password': password,
    'cartas': cartas,
  };

  factory InventarioNubeConfig.fromJson(Map<String, dynamic> json) {
    final raw = (json['cartas'] as Map<String, dynamic>?) ?? {};
    return InventarioNubeConfig(
      codigo: json['codigo'] as String,
      nombre: json['nombre'] as String,
      puedeEditar: json['puedeEditar'] as bool? ?? false,
      password: json['password'] as String?,
      cartas: raw.map((k, v) => MapEntry(k, (v as num).toInt())),
    );
  }
}

class AppController extends ChangeNotifier {
  static const String claveBD = '__BASE_DE_DATOS__';
  static const String prefijoNube = 'cloud:';

  final SharedInventoryService nubeService = SharedInventoryService();

  Map<String, dynamic> catalogo = {};
  Map<String, Map<String, int>> decks = {};
  Map<String, Map<String, int>> deckStats = {};
  Map<String, int> inventario = {};
  Map<String, Map<String, int>> otrosInventarios = {};
  Map<String, InventarioNubeConfig> inventariosNube = {};
  Map<String, Map<String, int>> recetas = {};

  Map<String, int> escaneadasDeck = {};
  Map<String, int> escaneadasInventario = {};

  String? inventarioSeleccionado;

  String miDeviceId = '';
  String miAlias = 'Usuario';
  final Map<String, EstadoNubeInventario> estadosNube = {};
  final Map<String, StreamSubscription<EstadoNubeInventario>> _subsNube = {};
  Set<String> _solicitudesProcesadas = {};

  bool cargado = false;
  bool descontarCartasEnDecks = false;

  List<List<String>> parejasProhibidas = [];
  List<Map<String, dynamic>> gruposEleccion = [];

  static const _urlMetadata =
      'https://raw.githubusercontent.com/Azulpin/DigiScanner-release/main/metadata.json';
  static const _urlCards =
      'https://raw.githubusercontent.com/Azulpin/DigiScanner-release/main/cards.json';
  static const _keyVersionDb = 'cards_db_version';

  bool esClaveNube(String? perfil) =>
      perfil != null && perfil.startsWith(prefijoNube);

  String codigoDesdeClaveNube(String clave) =>
      clave.substring(prefijoNube.length);

  Future<String> _cargarJsonCartasConActualizacion() async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    if (kIsWeb) {
      try {
        final respCards = await http
            .get(Uri.parse('$_urlCards?t=$ts'))
            .timeout(const Duration(seconds: 10));
        if (respCards.statusCode == 200) {
          jsonDecode(respCards.body);
          return respCards.body;
        }
      } catch (_) {}
      return rootBundle.loadString('assets/cards.json');
    }

    final dir = await getApplicationDocumentsDirectory();
    final archivoLocal = File('${dir.path}/cards_cache.json');
    final prefs = await SharedPreferences.getInstance();
    final versionLocal = prefs.getInt(_keyVersionDb) ?? 0;

    try {
      final respMeta = await http
          .get(Uri.parse('$_urlMetadata?t=$ts'))
          .timeout(const Duration(seconds: 8));

      if (respMeta.statusCode == 200) {
        final meta = jsonDecode(respMeta.body) as Map<String, dynamic>;
        final versionRemota = (meta['version'] as num?)?.toInt() ?? 0;

        if (versionRemota > versionLocal || !await archivoLocal.exists()) {
          final respCards = await http
              .get(Uri.parse('$_urlCards?t=$ts'))
              .timeout(const Duration(seconds: 20));

          if (respCards.statusCode == 200) {
            jsonDecode(respCards.body);
            await archivoLocal.writeAsString(respCards.body);
            await prefs.setInt(_keyVersionDb, versionRemota);
          }
        }
      }
    } catch (e) {
      debugPrint('Error actualizando DB remota: $e');
    }

    if (await archivoLocal.exists()) {
      return archivoLocal.readAsString();
    }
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
    otrosInventarios = _decodificarMapaAnidado(
      prefs.getString('otros_inventarios'),
    );
    recetas = _decodificarMapaAnidado(prefs.getString('recetas_guardadas'));

    final invRaw = prefs.getString('inventario_guardado');
    inventario = invRaw != null
        ? Map<String, int>.from(jsonDecode(invRaw) as Map)
        : {};

    final scanDeckRaw = prefs.getString('escaneadas_deck');
    escaneadasDeck = scanDeckRaw != null
        ? Map<String, int>.from(jsonDecode(scanDeckRaw) as Map)
        : {};

    final scanInvRaw = prefs.getString('escaneadas_inventario');
    escaneadasInventario = scanInvRaw != null
        ? Map<String, int>.from(jsonDecode(scanInvRaw) as Map)
        : {};

    _solicitudesProcesadas =
        (prefs.getStringList('solicitudes_nube_procesadas') ?? []).toSet();

    final nubeRaw = prefs.getString('inventarios_nube');
    if (nubeRaw != null) {
      final decodedNube = jsonDecode(nubeRaw) as Map<String, dynamic>;
      decodedNube.forEach((k, v) {
        inventariosNube[k] = InventarioNubeConfig.fromJson(
          Map<String, dynamic>.from(v as Map),
        );
      });
    }

    var savedDeviceId = prefs.getString('device_id');
    if (savedDeviceId == null || savedDeviceId.isEmpty) {
      savedDeviceId =
          'dev_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(99999)}';
      await prefs.setString('device_id', savedDeviceId);
    }
    miDeviceId = savedDeviceId;
    miAlias = prefs.getString('user_alias') ?? 'Usuario';

    descontarCartasEnDecks =
        prefs.getBool('descontar_cartas_en_decks') ?? false;

    if (!kIsWeb) {
      for (final codigo in inventariosNube.keys) {
        _suscribirInventarioNube(codigo);
      }

      nubeService
          .limpiarInventariosCaducados(diasInactividad: 120)
          .catchError((_) => 0);
    }

    cargado = true;
    notifyListeners();
  }

  Map<String, int> obtenerEscaneadas(bool esModoInventario) =>
      esModoInventario ? escaneadasInventario : escaneadasDeck;

  void modificarCantidadEscaneada({
    required bool esModoInventario,
    required String codigo,
    required int delta,
  }) {
    final mapa = obtenerEscaneadas(esModoInventario);
    final actual = mapa[codigo] ?? 0;
    final limite = esModoInventario ? 9999 : maxCopiasCarta(codigo);
    final nuevo = (actual + delta).clamp(0, limite);

    if (nuevo <= 0) {
      mapa.remove(codigo);
    } else {
      mapa[codigo] = nuevo;
    }

    notifyListeners();
    _guardarEscaneadasEnDisco(esModoInventario);
  }

  void limpiarEscaneadas(bool esModoInventario) {
    obtenerEscaneadas(esModoInventario).clear();
    notifyListeners();
    _guardarEscaneadasEnDisco(esModoInventario);
  }

  Future<void> _guardarEscaneadasEnDisco(bool esModoInventario) async {
    final prefs = await SharedPreferences.getInstance();
    final key = esModoInventario ? 'escaneadas_inventario' : 'escaneadas_deck';
    await prefs.setString(key, jsonEncode(obtenerEscaneadas(esModoInventario)));
  }

  Future<void> actualizarAlias(String nuevoAlias) async {
    final limpio = nuevoAlias.trim();
    if (limpio.isEmpty) return;
    miAlias = limpio;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_alias', limpio);
  }

  void seleccionarInventario(String? perfil) {
    inventarioSeleccionado = perfil;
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

  Future<void> _guardarInventariosNubeEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    final map = inventariosNube.map((k, v) => MapEntry(k, v.toJson()));
    await prefs.setString('inventarios_nube', jsonEncode(map));
  }

  Future<void> _guardarRecetasEnDisco() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recetas_guardadas', jsonEncode(recetas));
  }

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

  void guardarDeck(String nombre, Map<String, int> cartas) {
    decks[nombre] = Map<String, int>.from(cartas);
    deckStats.putIfAbsent(nombre, () => {'w': 0, 'l': 0});
    notifyListeners();
    _guardarDecksEnDisco();
  }

  void actualizarStatsDeck(String nombre, int wins, int losses) {
    deckStats[nombre] = {'w': wins.clamp(0, 9999), 'l': losses.clamp(0, 9999)};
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

  Map<String, int> calcularFaltantesReceta(Map<String, int> cartasReceta) {
    final faltantes = <String, int>{};
    cartasReceta.forEach((codigo, pedidas) {
      if (pedidas <= 0) return;
      final tengo = inventario[codigo] ?? 0;
      if (pedidas > tengo) {
        faltantes[codigo] = pedidas - tengo;
      }
    });
    return faltantes;
  }

  int registrarFaltantesDeReceta(String nombreReceta) {
    final cartasReceta = recetas[nombreReceta];
    if (cartasReceta == null) return 0;

    final faltantes = calcularFaltantesReceta(cartasReceta);
    if (faltantes.isEmpty) return 0;

    int totalAgregadas = 0;
    faltantes.forEach((codigo, sumar) {
      inventario[codigo] = (inventario[codigo] ?? 0) + sumar;
      totalAgregadas += sumar;
    });

    notifyListeners();
    _guardarInventarioEnDisco();
    return totalAgregadas;
  }

  ResultadoConversionReceta validarRecetaParaDeck(
    Map<String, int> cartasReceta,
  ) {
    final errores = <String>[];
    int totalMain = 0;
    int totalEggs = 0;

    final mapaLimpio = <String, int>{};
    cartasReceta.forEach((codigo, cant) {
      if (cant > 0) mapaLimpio[codigo] = cant;
    });

    mapaLimpio.forEach((codigo, cant) {
      if (esDigiEgg(codigo)) {
        totalEggs += cant;
      } else {
        totalMain += cant;
      }

      final maxPermitidas = maxCopiasCarta(codigo);
      if (maxPermitidas == 0) {
        errores.add('$codigo está prohibida (0 copias permitidas).');
      } else if (cant > maxPermitidas) {
        errores.add(
          '$codigo tiene $cant copias (máximo legal: $maxPermitidas).',
        );
      }
    });

    if (totalMain != 50) {
      errores.add(
        'El mazo principal debe tener exactamente 50 cartas (tiene $totalMain).',
      );
    }

    if (totalEggs > 5) {
      errores.add(
        'El mazo de Digi-Eggs admite entre 0 y 5 cartas (tiene $totalEggs).',
      );
    }

    errores.addAll(validarCombinacionesDeck(mapaLimpio));

    return ResultadoConversionReceta(exito: errores.isEmpty, errores: errores);
  }

  ResultadoConversionReceta convertirRecetaADeck(
    String nombreReceta, {
    String? nombreDeck,
  }) {
    final cartasReceta = recetas[nombreReceta];
    if (cartasReceta == null) {
      return const ResultadoConversionReceta(
        exito: false,
        errores: ['No se encontró la receta seleccionada.'],
      );
    }

    final validacion = validarRecetaParaDeck(cartasReceta);
    if (!validacion.exito) return validacion;

    final destino = (nombreDeck != null && nombreDeck.trim().isNotEmpty)
        ? nombreDeck.trim()
        : nombreReceta;

    guardarDeck(destino, Map<String, int>.from(cartasReceta));
    return validacion;
  }

  void sumarAlInventario(Map<String, int> cartas) {
    sumarAlInventarioEnPerfil(inventarioSeleccionado, cartas);
  }

  void sumarAlInventarioEnPerfil(String? perfil, Map<String, int> cartas) {
    if (perfil == null || perfil == claveBD) {
      cartas.forEach((codigo, cantidad) {
        inventario[codigo] = (inventario[codigo] ?? 0) + cantidad;
      });
      notifyListeners();
      _guardarInventarioEnDisco();
      return;
    }

    if (esClaveNube(perfil)) {
      final codigoNube = codigoDesdeClaveNube(perfil);
      if (!puedeEditarNubeAhora(codigoNube)) return;
      final invNube = inventariosNube[codigoNube];
      if (invNube == null) return;
      cartas.forEach((codigo, cantidad) {
        invNube.cartas[codigo] = (invNube.cartas[codigo] ?? 0) + cantidad;
      });
      notifyListeners();
      _guardarInventariosNubeEnDisco();
      nubeService.guardarCartasNube(codigo: codigoNube, cartas: invNube.cartas);
      return;
    }

    final mapa = otrosInventarios.putIfAbsent(perfil, () => {});
    cartas.forEach((codigo, cantidad) {
      mapa[codigo] = (mapa[codigo] ?? 0) + cantidad;
    });
    notifyListeners();
    _guardarOtrosInventariosEnDisco();
  }

  void ajustarStockInventario(String codigo, int delta) {
    ajustarStockEnPerfil(null, codigo, delta);
  }

  void ajustarStockEnPerfil(String? perfil, String codigo, int delta) {
    if (perfil == null || perfil == claveBD) {
      final nuevo = (inventario[codigo] ?? 0) + delta;
      if (nuevo <= 0) {
        inventario.remove(codigo);
      } else {
        inventario[codigo] = nuevo;
      }
      notifyListeners();
      _guardarInventarioEnDisco();
      return;
    }

    if (esClaveNube(perfil)) {
      final codigoNube = codigoDesdeClaveNube(perfil);
      if (!puedeEditarNubeAhora(codigoNube)) return;
      final invNube = inventariosNube[codigoNube];
      if (invNube == null) return;
      final nuevo = (invNube.cartas[codigo] ?? 0) + delta;
      if (nuevo <= 0) {
        invNube.cartas.remove(codigo);
      } else {
        invNube.cartas[codigo] = nuevo;
      }
      notifyListeners();
      _guardarInventariosNubeEnDisco();
      nubeService.guardarCartasNube(codigo: codigoNube, cartas: invNube.cartas);
      return;
    }

    final mapa = otrosInventarios.putIfAbsent(perfil, () => {});
    final nuevo = (mapa[codigo] ?? 0) + delta;
    if (nuevo <= 0) {
      mapa.remove(codigo);
    } else {
      mapa[codigo] = nuevo;
    }
    notifyListeners();
    _guardarOtrosInventariosEnDisco();
  }

  void guardarOtroInventario(String nombre, Map<String, int> cartas) {
    otrosInventarios[nombre] = Map<String, int>.from(cartas);
    notifyListeners();
    _guardarOtrosInventariosEnDisco();
  }

  void eliminarOtroInventario(String nombre) {
    otrosInventarios.remove(nombre);
    if (inventarioSeleccionado == nombre) {
      inventarioSeleccionado = null;
    }
    notifyListeners();
    _guardarOtrosInventariosEnDisco();
  }

  void _suscribirInventarioNube(String codigo) {
    _subsNube[codigo]?.cancel();
    _subsNube[codigo] = nubeService.escucharInventario(codigo).listen((estado) {
      estadosNube[codigo] = estado;
      final config = inventariosNube[codigo];
      if (config != null && estado.existeEnNube) {
        config.cartas = Map<String, int>.from(estado.cartas);
        _guardarInventariosNubeEnDisco();
      }

      for (final sol in estado.solicitudes) {
        if (sol.solicitanteId == miDeviceId &&
            sol.estado == 'validada' &&
            !_solicitudesProcesadas.contains(sol.id)) {
          _procesarSolicitudValidadaParaMi(codigo, config?.nombre, sol);
        }
      }

      notifyListeners();
    });
  }

  Future<void> _procesarSolicitudValidadaParaMi(
    String codigo,
    String? nombreNube,
    SolicitudIntercambioNube sol,
  ) async {
    _solicitudesProcesadas.add(sol.id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'solicitudes_nube_procesadas',
      _solicitudesProcesadas.toList(),
    );

    final baseNombre =
        'Lista de ${sol.nombreInventarioNube.isNotEmpty ? sol.nombreInventarioNube : (nombreNube ?? codigo)}';
    var nombreFinal = baseNombre;
    int contador = 2;
    while (otrosInventarios.containsKey(nombreFinal)) {
      nombreFinal = '$baseNombre ($contador)';
      contador++;
    }

    if (sol.cartas.isNotEmpty) {
      otrosInventarios[nombreFinal] = Map<String, int>.from(sol.cartas);
      await _guardarOtrosInventariosEnDisco();
      notifyListeners();
    }

    await nubeService.eliminarSolicitudIntercambio(
      codigo: codigo,
      solicitudId: sol.id,
    );
  }

  Future<void> enviarSolicitudNube({
    required String codigo,
    required Map<String, int> cartas,
  }) async {
    final config = inventariosNube[codigo];
    await nubeService.crearSolicitudIntercambio(
      codigo: codigo,
      nombreInventarioNube: config?.nombre ?? codigo,
      solicitanteId: miDeviceId,
      solicitanteNombre: miAlias,
      cartas: cartas,
    );
  }

  Future<Map<String, int>> validarSolicitudNube({
    required String codigo,
    required SolicitudIntercambioNube solicitud,
  }) async {
    return nubeService.validarSolicitudIntercambio(
      codigo: codigo,
      solicitud: solicitud,
    );
  }

  Future<void> rechazarSolicitudNube({
    required String codigo,
    required String solicitudId,
  }) async {
    await nubeService.rechazarSolicitudIntercambio(
      codigo: codigo,
      solicitudId: solicitudId,
    );
  }

  bool puedeEditarNubeAhora(String codigo) {
    final config = inventariosNube[codigo];
    if (config == null || !config.puedeEditar) return false;
    final estado = estadosNube[codigo];
    return estado?.tengoElTurno(miDeviceId) ?? false;
  }

  Future<String> crearInventarioCompartidoNube({
    required String nombre,
    required String password,
    Map<String, int>? cartasIniciales,
  }) async {
    final codigo = await nubeService.crearInventarioNube(
      nombre: nombre,
      password: password,
      cartasIniciales: cartasIniciales,
    );

    inventariosNube[codigo] = InventarioNubeConfig(
      codigo: codigo,
      nombre: nombre.trim(),
      puedeEditar: true,
      password: password.trim(),
      cartas: Map<String, int>.from(cartasIniciales ?? {}),
    );
    _suscribirInventarioNube(codigo);
    inventarioSeleccionado = '$prefijoNube$codigo';
    notifyListeners();
    await _guardarInventariosNubeEnDisco();
    return codigo;
  }

  Future<bool> importarInventarioCompartidoNube({
    required String codigo,
    String? password,
  }) async {
    final res = await nubeService.importarInventarioNube(
      codigo: codigo,
      password: password,
    );
    if (res == null) return false;

    final codigoLimpio = res['codigo'] as String;
    final passLimpia = password?.trim();
    inventariosNube[codigoLimpio] = InventarioNubeConfig(
      codigo: codigoLimpio,
      nombre: res['nombre'] as String,
      puedeEditar: res['puedeEditar'] as bool,
      password: (passLimpia != null && passLimpia.isNotEmpty)
          ? passLimpia
          : inventariosNube[codigoLimpio]?.password,
      cartas: Map<String, int>.from(res['cartas'] as Map<String, int>),
    );
    _suscribirInventarioNube(codigoLimpio);
    inventarioSeleccionado = '$prefijoNube$codigoLimpio';
    notifyListeners();
    await _guardarInventariosNubeEnDisco();
    return true;
  }

  Future<bool> tomarTurnoNube(String codigo) async {
    final ok = await nubeService.tomarTurno(
      codigo: codigo,
      miDeviceId: miDeviceId,
      miAlias: miAlias,
    );
    notifyListeners();
    return ok;
  }

  Future<void> soltarTurnoNube(String codigo) async {
    await nubeService.soltarTurno(codigo: codigo, miDeviceId: miDeviceId);
    notifyListeners();
  }

  Future<void> eliminarInventarioNubeLocal(String codigo) async {
    await soltarTurnoNube(codigo);
    await _subsNube[codigo]?.cancel();
    _subsNube.remove(codigo);
    estadosNube.remove(codigo);
    inventariosNube.remove(codigo);
    if (inventarioSeleccionado == '$prefijoNube$codigo') {
      inventarioSeleccionado = null;
    }
    notifyListeners();
    await _guardarInventariosNubeEnDisco();
  }

  Map<String, int> _obtenerMapaEditable(String? perfil) {
    if (perfil == null) return inventario;
    if (esClaveNube(perfil)) {
      final cod = codigoDesdeClaveNube(perfil);
      return inventariosNube[cod]?.cartas ?? {};
    }
    return otrosInventarios.putIfAbsent(perfil, () => {});
  }

  void _persistirPerfil(String? perfil) {
    if (perfil == null) {
      _guardarInventarioEnDisco();
    } else if (esClaveNube(perfil)) {
      final cod = codigoDesdeClaveNube(perfil);
      final invNube = inventariosNube[cod];
      if (invNube != null) {
        _guardarInventariosNubeEnDisco();
        nubeService.guardarCartasNube(codigo: cod, cartas: invNube.cartas);
      }
    } else {
      _guardarOtrosInventariosEnDisco();
    }
  }

  void combinarInventarios(String? origen, String? destino, bool borrarOrigen) {
    if (esClaveNube(origen) &&
        !puedeEditarNubeAhora(codigoDesdeClaveNube(origen!)) &&
        borrarOrigen) {
      return;
    }
    if (esClaveNube(destino) &&
        !puedeEditarNubeAhora(codigoDesdeClaveNube(destino!))) {
      return;
    }

    final mapaOrigen = Map<String, int>.from(_obtenerMapaEditable(origen));
    final mapaDestino = _obtenerMapaEditable(destino);

    mapaOrigen.forEach((cod, cant) {
      mapaDestino[cod] = (mapaDestino[cod] ?? 0) + cant;
    });

    if (borrarOrigen) {
      if (origen == null) {
        inventario.clear();
      } else if (esClaveNube(origen)) {
        inventariosNube[codigoDesdeClaveNube(origen)]?.cartas.clear();
      } else {
        otrosInventarios.remove(origen);
      }
    }

    notifyListeners();
    _persistirPerfil(destino);
    if (borrarOrigen) _persistirPerfil(origen);
  }

  void transferirACrearInventario(
    String? origen,
    String nombreNuevo,
    Map<String, int> cartasAMover,
    bool restarDeOrigen,
  ) {
    if (restarDeOrigen &&
        esClaveNube(origen) &&
        !puedeEditarNubeAhora(codigoDesdeClaveNube(origen!))) {
      return;
    }

    final nuevo = Map<String, int>.from(otrosInventarios[nombreNuevo] ?? {});
    cartasAMover.forEach((cod, cant) {
      nuevo[cod] = (nuevo[cod] ?? 0) + cant;
    });
    otrosInventarios[nombreNuevo] = nuevo;

    if (restarDeOrigen) {
      final mapaOrigen = _obtenerMapaEditable(origen);
      cartasAMover.forEach((cod, cant) {
        final restante = (mapaOrigen[cod] ?? 0) - cant;
        if (restante <= 0) {
          mapaOrigen.remove(cod);
        } else {
          mapaOrigen[cod] = restante;
        }
      });
    }

    notifyListeners();
    _guardarOtrosInventariosEnDisco();
    if (restarDeOrigen) _persistirPerfil(origen);
  }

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

    final fecha = DateTime.now().toIso8601String().substring(0, 10);
    if (kIsWeb) {
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(backup)));
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType: 'application/json',
              name: 'digimon_respaldo_$fecha.json',
            ),
          ],
          text: 'Respaldo completo Digimon Scanner ($fecha)',
        ),
      );
      return;
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/digimon_respaldo_$fecha.json');
    await file.writeAsString(jsonEncode(backup));

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: 'Respaldo completo Digimon Scanner ($fecha)',
      ),
    );
  }

  Future<Map<String, dynamic>?> seleccionarArchivoBackup() async {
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

  Future<void> convertirNubeALocal(String codigo) async {
    final config = inventariosNube[codigo];
    if (config == null) return;

    var nombreLocal = config.nombre;
    if (otrosInventarios.containsKey(nombreLocal) ||
        nombreLocal.toLowerCase() == 'principal') {
      nombreLocal = '$nombreLocal (local)';
    }

    otrosInventarios[nombreLocal] = Map<String, int>.from(config.cartas);
    await _guardarOtrosInventariosEnDisco();
    await eliminarInventarioNubeLocal(codigo);
    seleccionarInventario(nombreLocal);
  }

  String _normalizarFragmentoCodigo(String raw) {
    var s = raw.toUpperCase().replaceAll(' ', '');
    if (s.startsWith('8T')) s = 'BT${s.substring(2)}';
    if (s.startsWith('5T')) s = 'ST${s.substring(2)}';
    return s.replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1');
  }

  List<String> buscarCartasSimilaresOCR(String textoCompletoOcr) {
    final textoLimpio = textoCompletoOcr.toUpperCase();
    final textoSinEspacios = textoLimpio.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (textoSinEspacios.length < 4) return [];

    final posiblesCodigos = RegExp(r'[A-Z0-9]{1,4}\s*[-–—]\s*[A-Z0-9]{0,3}')
        .allMatches(textoLimpio)
        .map((m) => _normalizarFragmentoCodigo(m.group(0)!))
        .where((f) => f.length >= 3)
        .toList();

    final coincidencias = <MapEntry<String, int>>[];

    catalogo.forEach((codigo, datos) {
      final nombre = (datos['nombre'] ?? '').toString().toUpperCase();
      final nombreNorm = nombre.replaceAll(RegExp(r'[^A-Z0-9]'), '');
      if (nombreNorm.length < 5) return;

      final coincideNombre = textoSinEspacios.contains(nombreNorm);
      int bonusCodigo = 0;

      for (final frag in posiblesCodigos) {
        if (_esSubsecuencia(frag, codigo.toUpperCase())) {
          final pts = 25 + frag.length * 4;
          if (pts > bonusCodigo) bonusCodigo = pts;
        }
      }

      if (coincideNombre || (bonusCodigo >= 45 && nombreNorm.length >= 6)) {
        final puntuacion = (coincideNombre ? 60 : 0) + bonusCodigo;
        coincidencias.add(MapEntry(codigo, puntuacion));
      }
    });

    coincidencias.sort((a, b) => b.value.compareTo(a.value));
    return coincidencias.take(3).map((e) => e.key).toList();
  }

  bool _esSubsecuencia(String fragmento, String codigoReal) {
    int i = 0;
    for (int j = 0; j < codigoReal.length && i < fragmento.length; j++) {
      if (fragmento[i] == codigoReal[j]) i++;
    }
    return i == fragmento.length;
  }

  @override
  void dispose() {
    for (final sub in _subsNube.values) {
      sub.cancel();
    }
    super.dispose();
  }
}
