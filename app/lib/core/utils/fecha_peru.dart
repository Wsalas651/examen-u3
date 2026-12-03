/// Calendario de presentación de Perú (America/Lima, UTC-05 para los registros
/// actuales). No usar [calendario] para persistir instantes ni para vencimientos:
/// estos últimos son fechas civiles y no se convierten de zona horaria.
abstract final class FechaPeru {
  static DateTime calendario(DateTime instante) =>
      instante.toUtc().subtract(const Duration(hours: 5));

  static DateTime? interpretar(dynamic valor) {
    final instante = valor is DateTime ? valor : DateTime.tryParse('$valor');
    return instante == null ? null : calendario(instante);
  }

  static String fechaCalendario(DateTime fecha) =>
      '${_dos(fecha.day)}/${_dos(fecha.month)}/${fecha.year}';

  static String fechaHora(DateTime? instante, {String separador = ' · '}) {
    if (instante == null) return '';
    final f = calendario(instante);
    return '${fechaCalendario(f)}$separador${_dos(f.hour)}:${_dos(f.minute)}';
  }

  static bool enRango(DateTime instante, DateTime? inicio, DateTime? fin) {
    final f = calendario(instante);
    final dia = DateTime.utc(f.year, f.month, f.day);
    return (inicio == null ||
            !dia.isBefore(
              DateTime.utc(inicio.year, inicio.month, inicio.day),
            )) &&
        (fin == null ||
            !dia.isAfter(DateTime.utc(fin.year, fin.month, fin.day)));
  }

  static String _dos(int n) => n.toString().padLeft(2, '0');
}
