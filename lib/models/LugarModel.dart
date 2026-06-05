class Lugar {
  final String idClav;
  final String nombre;
  final String pais;
  final double precio;
  final String color;
  final bool statuslug;

  Lugar({
    required this.idClav,
    required this.nombre,
    required this.pais,
    required this.precio,
    required this.color,
    required this.statuslug,
  });

  // Crear un Lugar desde un mapa (por ejemplo, de Supabase)
  factory Lugar.fromMap(Map<String, dynamic> map) {
    return Lugar(
      idClav: map['idClav'] ?? '',
      nombre: map['Nombre'] ?? '',
      pais: map['Pais'] ?? '',
      precio: (map['Precio'] is int)
          ? (map['Precio'] as int).toDouble()
          : (map['Precio'] ?? 0.0),
      color: map['Color'] ?? '',
      statuslug: map['statuslug'] ?? false,
    );
  }

  // Convertir un Lugar a mapa (para insertar o actualizar en Supabase)
  Map<String, dynamic> toMap() {
    return {
      'idClav': idClav,
      'Nombre': nombre,
      'Pais': pais,
      'Precio': precio,
      'Color': color,
      'statuslug': statuslug,
    };
  }

  Lugar copyWith({
    String? idClav,
    String? nombre,
    String? pais,
    double? precio,
    String? color,
    bool? statuslug,
  }) {
    return Lugar(
      idClav: idClav ?? this.idClav,
      nombre: nombre ?? this.nombre,
      pais: pais ?? this.pais,
      precio: precio ?? this.precio,
      color: color ?? this.color,
      statuslug: statuslug ?? this.statuslug,
    );
  }
}
