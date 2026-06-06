class Usuario {
  final String id;
  final String nombre;
  final String rol; // 'Admin' o 'Paquetero'
  final String pais; // 'MX' o 'US'
  final String claveFolio; // MX-A-001, US-P-002, etc.
  final String? telefono;

  Usuario({
    required this.id,
    required this.nombre,
    required this.rol,
    required this.pais,
    required this.claveFolio,
    this.telefono,
  });

  factory Usuario.fromMap(Map<String, dynamic> map) {
    return Usuario(
      id: map['id'] ?? '',
      nombre: map['Nombre'] ?? '',
      rol: map['RolUsr'] ?? 'Paquetero',
      pais: extraerPaisDeClave(map['ClaveFolio'] ?? ''),
      claveFolio: map['ClaveFolio'] ?? '',
      telefono: map['Telefono'],
    );
  }

  static String extraerPaisDeClave(String clave) {
    // Clave formato: MX01A o US42P
    if (clave.startsWith('MX')) return 'MX';
    if (clave.startsWith('US')) return 'US';
    return 'MX'; // default
  }

  Map<String, dynamic> toMap() {
    return {
      'Nombre': nombre,
      'RolUsr': rol,
      'Telefono': telefono,
      'ClaveFolio': claveFolio,
    };
  }

  // Helpers
  static const rolAdmin = 'Admin';
  static const rolPaquetero = 'Paquetero';
  static const paisMX = 'MX';
  static const paisUS = 'US';

  static const roles = [rolAdmin, rolPaquetero];
  static const paises = [paisMX, paisUS];

  String get rolDisplay => rol == rolAdmin ? '👑 Admin' : '📦 Paquetero';
  String get paisDisplay => pais == paisMX ? '🇲🇽 México' : '🇺🇸 USA';

  /// Genera la clave folio basada en: PAIS + NÚMERO (2 dígitos) + ROL
  /// Ej: MX01A, US42P
  static Future<String> generarClaveFolio({
    required String pais, // 'MX' o 'US'
    required String rol,   // 'Admin' o 'Paquetero'
    required int secuencial, // número secuencial
  }) async {
    final rolCode = rol == rolAdmin ? 'A' : 'P';
    final numero = secuencial.toString().padLeft(2, '0');
    return '$pais$numero$rolCode';
  }
}
