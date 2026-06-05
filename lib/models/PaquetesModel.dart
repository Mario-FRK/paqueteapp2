class Paquete {
  final String idPaq;
  final String grupoId;
  final String lugarId;
  final String creoId;
  final String clienteId;
  late final String clienteNom;
  late final String telCli;
  late final String clienteDir;
  final List<dynamic>? productos;
  final String observa;
  final double peso;
  final double total;
  final int statusP;
  late final String? clavIdEnvia;
  late final String nombreEnvia;
  late final String telEnvia;
  final String? fotsPaq;
  // Bloqueo colaborativo
  final String? editandoPor;
  final String? editandoNom;
  final DateTime? editandoAt;
  // Revisión / aprobación
  final String? revisadoPor;
  final String? revisadoNom;
  final DateTime? revisadoAt;

  // ── Status constants ───────────────────────────────────────
  static const int sRecogido    = 1;
  static const int sCapturando  = 2;
  static const int sPendiente   = 3;
  static const int sEmpaquetado = 4;
  static const int sEntregado   = 5;
  static const int sCancelado   = 6;

  static const Map<int, String> statusNom = {
    1: 'Recogido',
    2: 'Capturando',
    3: 'Pendiente',
    4: 'Empaquetado',
    5: 'Entregado',
    6: 'Cancelado',
  };

  static const Map<int, int> statusColor = {
    1: 0xFF90A4AE,
    2: 0xFFFFB300,
    3: 0xFF7E57C2,
    4: 0xFF42A5F5,
    5: 0xFF66BB6A,
    6: 0xFFEF5350,
  };
  // ───────────────────────────────────────────────────────────

  Paquete({
    required this.idPaq,
    required this.grupoId,
    required this.lugarId,
    required this.creoId,
    required this.clienteId,
    required this.clienteNom,
    required this.telCli,
    required this.clienteDir,
    required this.productos,
    required this.observa,
    required this.peso,
    required this.total,
    required this.statusP,
    required this.clavIdEnvia,
    required this.nombreEnvia,
    required this.telEnvia,
    required this.fotsPaq,
    this.editandoPor,
    this.editandoNom,
    this.editandoAt,
    this.revisadoPor,
    this.revisadoNom,
    this.revisadoAt,
  });

  factory Paquete.fromMap(Map<String, dynamic> map) {
    return Paquete(
      idPaq: map['idPaq'] ?? '',
      grupoId: map['GrupoId'] ?? '',
      lugarId: map['LugarId'] ?? '',
      creoId: map['creoId'] ?? '',
      clienteId: map['ClienteId'] ?? '',
      clienteNom: map['ClienteNom'] ?? '',
      telCli: map['TelCli'] ?? '',
      clienteDir: map['ClienteDir'] ?? '',
      productos: map['Productos'] is List ? map['Productos'] : [],
      observa: map['Observa'] ?? '',
      peso: (map['Peso'] ?? 0).toDouble(),
      total: (map['Total'] ?? 0).toDouble(),
      statusP: map['StatusP'] ?? 0,
      clavIdEnvia: map['ClavIdEnvia'] ?? '',
      nombreEnvia: map['NombreEnvia'] ?? '',
      telEnvia: map['TelEnvia'] ?? '',
      fotsPaq: map['fotsPaq'] ?? '',
      editandoPor: map['editando_por'],
      editandoNom: map['editando_nom'],
      editandoAt: map['editando_at'] != null
          ? DateTime.tryParse(map['editando_at'])
          : null,
      revisadoPor: map['revisadoPor'],
      revisadoNom: map['revisadoNom'],
      revisadoAt: map['revisadoAt'] != null
          ? DateTime.tryParse(map['revisadoAt'])
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'idPaq': idPaq,
      'GrupoId': grupoId,
      'LugarId': lugarId,
      'creoId': creoId,
      'ClienteId': clienteId,
      'ClienteNom': clienteNom,
      'TelCli': telCli,
      'ClienteDir': clienteDir,
      'Productos': productos ?? [],
      'Observa': observa,
      'Peso': peso,
      'Total': total,
      'StatusP': statusP,
      'ClavIdEnvia': clavIdEnvia,
      'NombreEnvia': nombreEnvia,
      'TelEnvia': telEnvia,
      'fotsPaq': fotsPaq,
    };
  }

  bool estaEditandose({String? miUserId}) {
    if (editandoPor == null || editandoAt == null) return false;
    if (miUserId != null && editandoPor == miUserId) return false;
    return DateTime.now().difference(editandoAt!).inMinutes < 5;
  }

  Paquete copyWith({
    String? idPaq, String? grupoId, String? lugarId, String? creoId,
    String? clienteId, String? clienteNom, String? telCli, String? clienteDir,
    List<dynamic>? productos, String? observa, double? peso, double? total,
    int? statusP, String? clavIdEnvia, String? nombreEnvia, String? telEnvia,
    String? fotsPaq, String? editandoPor, String? editandoNom,
    DateTime? editandoAt, String? revisadoPor, String? revisadoNom,
    DateTime? revisadoAt,
  }) {
    return Paquete(
      idPaq: idPaq ?? this.idPaq,
      grupoId: grupoId ?? this.grupoId,
      lugarId: lugarId ?? this.lugarId,
      creoId: creoId ?? this.creoId,
      clienteId: clienteId ?? this.clienteId,
      clienteNom: clienteNom ?? this.clienteNom,
      telCli: telCli ?? this.telCli,
      clienteDir: clienteDir ?? this.clienteDir,
      productos: productos ?? this.productos,
      observa: observa ?? this.observa,
      peso: peso ?? this.peso,
      total: total ?? this.total,
      statusP: statusP ?? this.statusP,
      clavIdEnvia: clavIdEnvia ?? this.clavIdEnvia,
      nombreEnvia: nombreEnvia ?? this.nombreEnvia,
      telEnvia: telEnvia ?? this.telEnvia,
      fotsPaq: fotsPaq ?? this.fotsPaq,
      editandoPor: editandoPor ?? this.editandoPor,
      editandoNom: editandoNom ?? this.editandoNom,
      editandoAt: editandoAt ?? this.editandoAt,
      revisadoPor: revisadoPor ?? this.revisadoPor,
      revisadoNom: revisadoNom ?? this.revisadoNom,
      revisadoAt: revisadoAt ?? this.revisadoAt,
    );
  }
}
