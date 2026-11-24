enum TipoInventario {
  local,
  nubeEditor,
  nubeLectura,
}

class InventarioModel {
  final String id;
  String nombre;
  TipoInventario tipo;
  final String? codigoNube;
  final String? passwordHash;
  Map<String, int> cartas;

  InventarioModel({
    required this.id,
    required this.nombre,
    required this.tipo,
    this.codigoNube,
    this.passwordHash,
    Map<String, int>? cartas,
  }) : cartas = cartas ?? {};

  bool get esNube =>
      tipo == TipoInventario.nubeEditor || tipo == TipoInventario.nubeLectura;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'tipo': tipo.name,
        'codigoNube': codigoNube,
        'passwordHash': passwordHash,
        'cartas': cartas,
      };

  factory InventarioModel.fromJson(Map<String, dynamic> json) {
    final rawCartas = (json['cartas'] as Map<String, dynamic>?) ?? {};
    return InventarioModel(
      id: json['id'] as String,
      nombre: json['nombre'] as String,
      tipo: TipoInventario.values.firstWhere(
        (e) => e.name == json['tipo'],
        orElse: () => TipoInventario.local,
      ),
      codigoNube: json['codigoNube'] as String?,
      passwordHash: json['passwordHash'] as String?,
      cartas: rawCartas.map((k, v) => MapEntry(k, (v as num).toInt())),
    );
  }
}