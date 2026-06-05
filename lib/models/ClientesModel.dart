class Cliente {
  final String ClienId;
  final String ClienNomb;
  final String ClienLug;
  final String ClienDir;
  final String ClienTel;

  Cliente({
    required this.ClienId,
    required this.ClienNomb,
    required this.ClienLug,
    required this.ClienDir,
    required this.ClienTel,
  });

  // Crear un Lugar desde un mapa (por ejemplo, de Supabase)
  factory Cliente.fromMap(Map<String, dynamic> map) {
    return Cliente(
      ClienId: map['idClien'] ?? '',
      ClienNomb: map['Nombre'] ?? '',
      ClienLug: map['ClavDest'] ?? '',
      ClienDir: (map['Direccion'] ?? ''),
      ClienTel: map['Telefono'] ?? '',
    );
  }

  // Convertir un Lugar a mapa (para insertar o actualizar en Supabase)
  Map<String, dynamic> toMap() {
    return {
      'idClien': ClienId,
      'Nombre': ClienNomb,
      'ClavDest': ClienLug,
      'Direccion': ClienDir,
      'Telefono': ClienTel,
    };
  }

  Cliente copyWith({
    String? ClienId,
    String? ClienNomb,
    String? ClienLug,
    String? ClienDir,
    String? ClienTel,
  }) {
    return Cliente(
      ClienId: ClienId ?? this.ClienId,
      ClienNomb: ClienNomb ?? this.ClienNomb,
      ClienLug: ClienLug ?? this.ClienLug,
      ClienDir: ClienDir ?? this.ClienDir,
      ClienTel: ClienTel ?? this.ClienTel,
    );
  }
}
