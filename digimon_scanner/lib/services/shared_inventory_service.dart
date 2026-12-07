import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

class SolicitudIntercambioNube {
  final String id;
  final String solicitanteId;
  final String solicitanteNombre;
  final String nombreInventarioNube;
  final Map<String, int> cartas;
  final String estado;
  final int creadaEn;

  const SolicitudIntercambioNube({
    required this.id,
    required this.solicitanteId,
    required this.solicitanteNombre,
    required this.nombreInventarioNube,
    required this.cartas,
    required this.estado,
    required this.creadaEn,
  });

  factory SolicitudIntercambioNube.fromMap(
    String id,
    Map<String, dynamic> map,
  ) {
    final rawCartas = map['cartasEntregadas'] is Map
        ? Map<String, dynamic>.from(map['cartasEntregadas'] as Map)
        : map['cartas'] is Map
            ? Map<String, dynamic>.from(map['cartas'] as Map)
            : <String, dynamic>{};

    return SolicitudIntercambioNube(
      id: id,
      solicitanteId: (map['solicitanteId'] as String?) ?? '',
      solicitanteNombre: (map['solicitanteNombre'] as String?) ?? 'Usuario',
      nombreInventarioNube: (map['nombreInventarioNube'] as String?) ?? '',
      cartas: rawCartas.map((k, v) => MapEntry(k, (v as num).toInt())),
      estado: (map['estado'] as String?) ?? 'pendiente',
      creadaEn: (map['creadaEn'] as num?)?.toInt() ?? 0,
    );
  }
}

class EstadoNubeInventario {
  final Map<String, int> cartas;
  final String? editorActualId;
  final String? editorActualNombre;
  final int? lockExpiraEn;
  final bool existeEnNube;
  final List<SolicitudIntercambioNube> solicitudes;

  const EstadoNubeInventario({
    required this.cartas,
    this.editorActualId,
    this.editorActualNombre,
    this.lockExpiraEn,
    this.existeEnNube = true,
    this.solicitudes = const [],
  });

  List<SolicitudIntercambioNube> get solicitudesPendientes =>
      solicitudes.where((s) => s.estado == 'pendiente').toList();

  bool estaBloqueadoPorOtro(String miDeviceId) {
    if (editorActualId == null || editorActualId == miDeviceId) return false;
    if (lockExpiraEn != null &&
        DateTime.now().millisecondsSinceEpoch > lockExpiraEn!) {
      return false;
    }
    return true;
  }

  bool tengoElTurno(String miDeviceId) {
    if (editorActualId != miDeviceId) return false;
    if (lockExpiraEn != null &&
        DateTime.now().millisecondsSinceEpoch > lockExpiraEn!) {
      return false;
    }
    return true;
  }
}

class SharedInventoryService {
  static const int _duracionTurnoMs = 5 * 60 * 1000;

  bool get disponible => Firebase.apps.isNotEmpty;

  FirebaseDatabase get _db => FirebaseDatabase.instance;

  String hashPassword(String password) {
    return sha256.convert(utf8.encode(password.trim())).toString();
  }

  String _generarCodigo() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    final sufijo =
        List.generate(5, (_) => chars[rnd.nextInt(chars.length)]).join();
    return 'DIGI-$sufijo';
  }

  Future<String> crearInventarioNube({
    required String nombre,
    required String password,
    Map<String, int>? cartasIniciales,
  }) async {
    if (!disponible) {
      throw StateError('Firebase no está configurado todavía.');
    }
    final codigo = _generarCodigo();
    final passHash = hashPassword(password);

    await _db.ref('inventarios/$codigo').set({
      'nombre': nombre.trim(),
      'passwordHash': passHash,
      'cartas': cartasIniciales ?? {},
      'updatedAt': ServerValue.timestamp,
    });

    return codigo;
  }

  Future<Map<String, dynamic>?> importarInventarioNube({
    required String codigo,
    String? password,
  }) async {
    if (!disponible) {
      throw StateError('Firebase no está configurado todavía.');
    }
    var codigoLimpio = codigo.trim().toUpperCase();
    if (!codigoLimpio.startsWith('DIGI-') && codigoLimpio.length == 5) {
      codigoLimpio = 'DIGI-$codigoLimpio';
    }

    final event = await _db
        .ref('inventarios/$codigoLimpio')
        .once()
        .timeout(const Duration(seconds: 10));
    final snap = event.snapshot;

    if (!snap.exists || snap.value is! Map) return null;

    final data = Map<String, dynamic>.from(snap.value as Map);
    final nombre = (data['nombre'] as String?) ?? codigoLimpio;
    final hashRemoto = data['passwordHash'] as String?;

    final rawCartas = data['cartas'] is Map
        ? Map<String, dynamic>.from(data['cartas'] as Map)
        : <String, dynamic>{};
    final cartas = rawCartas.map((k, v) => MapEntry(k, (v as num).toInt()));

    bool puedeEditar = false;
    if (password != null && password.trim().isNotEmpty) {
      if (hashPassword(password) != hashRemoto) {
        throw const FormatException('Contraseña incorrecta');
      }
      puedeEditar = true;
    }

    return {
      'codigo': codigoLimpio,
      'nombre': nombre,
      'puedeEditar': puedeEditar,
      'cartas': cartas,
    };
  }

  Stream<EstadoNubeInventario> escucharInventario(String codigo) {
    if (!disponible) {
      return const Stream.empty();
    }
    return _db.ref('inventarios/$codigo').onValue.map((event) {
      if (!event.snapshot.exists || event.snapshot.value is! Map) {
        return const EstadoNubeInventario(cartas: {}, existeEnNube: false);
      }

      final data = Map<String, dynamic>.from(event.snapshot.value as Map);
      final rawCartas = data['cartas'] is Map
          ? Map<String, dynamic>.from(data['cartas'] as Map)
          : <String, dynamic>{};
      final cartas = rawCartas.map((k, v) => MapEntry(k, (v as num).toInt()));

      final lock = data['lock'] is Map
          ? Map<String, dynamic>.from(data['lock'] as Map)
          : null;

      final listaSolicitudes = <SolicitudIntercambioNube>[];
      if (data['solicitudes'] is Map) {
        final rawSol = Map<String, dynamic>.from(data['solicitudes'] as Map);
        rawSol.forEach((id, val) {
          if (val is Map) {
            listaSolicitudes.add(
              SolicitudIntercambioNube.fromMap(
                id,
                Map<String, dynamic>.from(val),
              ),
            );
          }
        });
        listaSolicitudes.sort((a, b) => b.creadaEn.compareTo(a.creadaEn));
      }

      return EstadoNubeInventario(
        cartas: cartas,
        editorActualId: lock?['holderId'] as String?,
        editorActualNombre: lock?['holderName'] as String?,
        lockExpiraEn: (lock?['expiresAt'] as num?)?.toInt(),
        solicitudes: listaSolicitudes,
      );
    });
  }

  Future<bool> tomarTurno({
    required String codigo,
    required String miDeviceId,
    required String miAlias,
  }) async {
    if (!disponible) return false;
    final lockRef = _db.ref('inventarios/$codigo/lock');
    final ahora = DateTime.now().millisecondsSinceEpoch;

    final resultado = await lockRef.runTransaction((currentData) {
      if (currentData != null && currentData is Map) {
        final holderId = currentData['holderId'] as String?;
        final expiresAt = (currentData['expiresAt'] as num?)?.toInt() ?? 0;
        if (holderId != null && holderId != miDeviceId && ahora < expiresAt) {
          return Transaction.abort();
        }
      }

      return Transaction.success({
        'holderId': miDeviceId,
        'holderName': miAlias,
        'expiresAt': ahora + _duracionTurnoMs,
      });
    });

    if (resultado.committed) {
      await lockRef.onDisconnect().remove();
    }
    return resultado.committed;
  }

  Future<void> soltarTurno({
    required String codigo,
    required String miDeviceId,
  }) async {
    if (!disponible) return;
    final lockRef = _db.ref('inventarios/$codigo/lock');
    final event = await lockRef.once();
    final snap = event.snapshot;
    if (snap.exists && snap.value is Map) {
      if ((snap.value as Map)['holderId'] == miDeviceId) {
        await lockRef.remove();
      }
    }
  }

  Future<void> guardarCartasNube({
    required String codigo,
    required Map<String, int> cartas,
  }) async {
    if (!disponible) return;
    final ahora = DateTime.now().millisecondsSinceEpoch;
    await _db.ref('inventarios/$codigo').update({
      'cartas': cartas,
      'updatedAt': ServerValue.timestamp,
      'lock/expiresAt': ahora + _duracionTurnoMs,
    });
  }

  Future<void> crearSolicitudIntercambio({
    required String codigo,
    required String nombreInventarioNube,
    required String solicitanteId,
    required String solicitanteNombre,
    required Map<String, int> cartas,
  }) async {
    if (!disponible || cartas.isEmpty) return;
    final reqId =
        'req_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}';

    await _db.ref('inventarios/$codigo/solicitudes/$reqId').set({
      'solicitanteId': solicitanteId,
      'solicitanteNombre': solicitanteNombre,
      'nombreInventarioNube': nombreInventarioNube,
      'cartas': cartas,
      'estado': 'pendiente',
      'creadaEn': ServerValue.timestamp,
    });
  }

  Future<Map<String, int>> validarSolicitudIntercambio({
    required String codigo,
    required SolicitudIntercambioNube solicitud,
  }) async {
    if (!disponible) return {};
    final snap = await _db.ref('inventarios/$codigo/cartas').once();
    final actuales = snap.snapshot.exists && snap.snapshot.value is Map
        ? Map<String, dynamic>.from(snap.snapshot.value as Map)
            .map((k, v) => MapEntry(k, (v as num).toInt()))
        : <String, int>{};

    final entregadas = <String, int>{};
    solicitud.cartas.forEach((carta, pedidas) {
      final disponibles = actuales[carta] ?? 0;
      if (disponibles > 0 && pedidas > 0) {
        final aEntregar = pedidas <= disponibles ? pedidas : disponibles;
        entregadas[carta] = aEntregar;
        final restantes = disponibles - aEntregar;
        if (restantes <= 0) {
          actuales.remove(carta);
        } else {
          actuales[carta] = restantes;
        }
      }
    });

    await _db.ref('inventarios/$codigo').update({
      'cartas': actuales,
      'updatedAt': ServerValue.timestamp,
    });

    await _db.ref('inventarios/$codigo/solicitudes/${solicitud.id}').update({
      'estado': 'validada',
      'cartasEntregadas': entregadas,
    });

    return entregadas;
  }

  Future<void> rechazarSolicitudIntercambio({
    required String codigo,
    required String solicitudId,
  }) async {
    if (!disponible) return;
    await _db.ref('inventarios/$codigo/solicitudes/$solicitudId').remove();
  }

  Future<void> eliminarSolicitudIntercambio({
    required String codigo,
    required String solicitudId,
  }) async {
    if (!disponible) return;
    await _db.ref('inventarios/$codigo/solicitudes/$solicitudId').remove();
  }

  Future<int> limpiarInventariosCaducados({int diasInactividad = 120}) async {
    if (!disponible) return 0;
    final limiteMs = DateTime.now()
        .subtract(Duration(days: diasInactividad))
        .millisecondsSinceEpoch;

    final query = _db
        .ref('inventarios')
        .orderByChild('updatedAt')
        .endAt(limiteMs);

    final event = await query.once();
    final snap = event.snapshot;
    if (!snap.exists || snap.value is! Map) return 0;

    final data = Map<String, dynamic>.from(snap.value as Map);
    int borrados = 0;
    for (final codigo in data.keys) {
      await _db.ref('inventarios/$codigo').remove();
      borrados++;
    }
    return borrados;
  }
}