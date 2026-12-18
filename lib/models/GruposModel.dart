class Grupo {
  final String idGrupo;
  final String nombreGrup;
  final String destino; // MX o US
  final DateTime fechIni;
  final DateTime fechFin;
  final int status;
  final DateTime fecCrea;
  final bool modoBodega;
  final DateTime? bodegaActivadoAt;

  Grupo({
    required this.idGrupo,
    required this.nombreGrup,
    required this.destino,
    required this.fechIni,
    required this.fechFin,
    required this.status,
    required this.fecCrea,
    this.modoBodega = false,
    this.bodegaActivadoAt,
  });

  factory Grupo.fromMap(Map<String, dynamic> map) {
    return Grupo(
      idGrupo: map['IdGrupo'] ?? '',
      nombreGrup: map['NombreGrup'] ?? '',
      destino: map['destino'] ?? 'US',
      fechIni: DateTime.parse(map['FechIni']),
      fechFin: DateTime.parse(map['FechFin']),
      status: map['status'] ?? 0,
      fecCrea: DateTime.parse(map['FecCrea']),
      modoBodega: map['modoBodega'] ?? false,
      bodegaActivadoAt: map['bodegaActivadoAt'] != null
          ? DateTime.tryParse(map['bodegaActivadoAt'])
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'IdGrupo': idGrupo,
      'NombreGrup': nombreGrup,
      'destino': destino,
      'FechIni': fechIni.toIso8601String(),
      'FechFin': fechFin.toIso8601String(),
      'status': status,
      'FecCrea': fecCrea.toIso8601String(),
    };
  }

  /// Minutos restantes del modo bodega (máx 300 min = 5 horas)
  int get minutosRestantesBodega {
    if (!modoBodega || bodegaActivadoAt == null) return 0;
    final transcurridos = DateTime.now().difference(bodegaActivadoAt!).inMinutes;
    return (300 - transcurridos).clamp(0, 300);
  }

  bool get bodegaProximaAVencer => minutosRestantesBodega <= 30 && modoBodega;
  bool get bodegaVencida => modoBodega && minutosRestantesBodega == 0;
}
