import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:digimon_scanner/controllers/app_controller.dart';
import 'package:digimon_scanner/views/recetas_view.dart';

void main() {
  late AppController ctrl;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});

    ctrl = AppController();
    ctrl.catalogo = {
      'BT1-001': {'nombre': 'Koromon', 'tipo': 'Digi-Egg', 'max_copias': 4},
      'BT2-001': {'nombre': 'Tsunomon', 'tipo': 'Digi-Egg', 'max_copias': 4},
      'BT1-084': {'nombre': 'Omnimon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT2-053': {'nombre': 'Keramon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT3-001': {'nombre': 'Agumon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT4-001': {'nombre': 'Gabumon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT5-001': {'nombre': 'Greymon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT6-001': {'nombre': 'Garurumon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT7-001': {'nombre': 'MetalGreymon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT8-001': {'nombre': 'WereGarurumon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT9-001': {'nombre': 'WarGreymon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT10-001': {'nombre': 'MetalGarurumon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT11-001': {'nombre': 'Veedramon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT12-001': {'nombre': 'AeroVeedramon', 'tipo': 'Digimon', 'max_copias': 4},
      'BT13-001': {'nombre': 'UlforceVeedramon', 'tipo': 'Digimon', 'max_copias': 4},
      'EX2-007': {'nombre': 'Mother D-Reaper', 'tipo': 'Digimon', 'max_copias': 1},
      'BT5-109': {'nombre': 'Mega Digimon Fusion', 'tipo': 'Option', 'max_copias': 0},
    };
    ctrl.parejasProhibidas = [
      ['BT1-084', 'EX2-007'],
    ];
  });

  test('parsearCodigoDeck extrae nombre y cantidades correctamente', () {
    const texto = '''
    // Digimon Deck: Omnimon Control
    # Digi-Egg
    4 BT1-001
    # Main Deck
    4 BT1-084
    BT2-053 x2
    ''';

    final res = parsearCodigoDeck(texto);
    expect(res.nombreDetectado, 'Omnimon Control');
    expect(res.cartas['BT1-001'], 4);
    expect(res.cartas['BT1-084'], 4);
    expect(res.cartas['BT2-053'], 2);
  });

  test('validarRecetaParaDeck rechaza mazos que no tengan 50 cartas o superen 5 Digi-Eggs', () {
    final recetaIncompleta = {
      'BT1-001': 4,
      'BT2-001': 2, // 6 Digi-Eggs (máximo 5)
      'BT1-084': 10, // Solo 10 cartas principales (deben ser 50)
    };

    final res = ctrl.validarRecetaParaDeck(recetaIncompleta);
    expect(res.exito, isFalse);
    expect(res.errores.length, greaterThanOrEqualTo(2));
  });

  test('validarRecetaParaDeck detecta cartas prohibidas, limitadas y parejas ilegales', () {
    final recetaIlegal = {
      'BT5-109': 1, // Baneada (max 0)
      'EX2-007': 2, // Limitada a 1
      'BT1-084': 1, // Pareja prohibida con EX2-007
    };

    final res = ctrl.validarRecetaParaDeck(recetaIlegal);
    expect(res.exito, isFalse);
    expect(res.errores.any((e) => e.contains('prohibida')), isTrue);
    expect(res.errores.any((e) => e.contains('máximo legal: 1')), isTrue);
    expect(res.errores.any((e) => e.contains('Pareja prohibida')), isTrue);
  });

  test('convertirRecetaADeck crea el deck cuando cumple 50 cartas + 5 Digi-Eggs legales', () {
    ctrl.recetas['Deck Valido'] = {
      'BT1-001': 4,
      'BT2-001': 1, // 5 Digi-Eggs
      'BT1-084': 4,
      'BT2-053': 4,
      'BT3-001': 4,
      'BT4-001': 4,
      'BT5-001': 4,
      'BT6-001': 4,
      'BT7-001': 4,
      'BT8-001': 4,
      'BT9-001': 4,
      'BT10-001': 4,
      'BT11-001': 4,
      'BT12-001': 4,
      'BT13-001': 2, // Total Main Deck: 12*4 + 2 = 50
    };

    final res = ctrl.convertirRecetaADeck('Deck Valido');
    expect(res.exito, isTrue);
    expect(ctrl.decks.containsKey('Deck Valido'), isTrue);
    expect(ctrl.decks['Deck Valido']!.values.fold(0, (a, b) => a + b), 55);
  });
}