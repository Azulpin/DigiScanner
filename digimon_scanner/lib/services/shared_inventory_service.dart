import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

class EstadoNubeInventario {
  final Map<String, int> cartas;
  final String? editorActualId;
  final String? editorActualNombre;
  final int? lockExpiraEn;
  final bool existeEnNube;

  const EstadoNubeInventario({
    required this.cartas,
    this.editorActualId,
    this.editorActualNombre,
    this.lockExpiraEn,
    this.existeEnNube = true,
  });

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
  static const int _duracionTurnoMs = 5 * 60 * 1000; // 5 minutos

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

  /// Devuelve {'nombre': String, 'puedeEditar': bool, 'cartas': Map<String, int>}
  /// o null si el código no existe. Lanza FormatException si la contraseña no coincide.
  Future<dynamic> importarInventarioNube({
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

      return EstadoNubeInventario(
        cartas: cartas,
        editorActualId: lock?['holderId'] as String?,
        editorActualNombre: lock?['holderName'] as String?,
        lockExpiraEn: (lock?['expiresAt'] as num?)?.toInt(),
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