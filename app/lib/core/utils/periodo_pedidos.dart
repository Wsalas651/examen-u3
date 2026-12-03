import 'fecha_peru.dart';

class PeriodoPedidos {
  static ({DateTime inicio, DateTime fin}) limites(
    DateTime? inicio,
    DateTime? fin,
  ) => (
    inicio: inicio ?? inicioMes(fin ?? mesActual),
    fin: fin ?? finMes(inicio ?? mesActual),
  );
  static bool incluye(
    DateTime fecha,
    bool pendiente,
    DateTime? inicio,
    DateTime? fin,
  ) {
    final rango = limites(inicio, fin);
    if (FechaPeru.enRango(fecha, rango.inicio, rango.fin)) return true;
    return pendiente &&
        esMesCompleto(inicio, fin) &&
        FechaPeru.enRango(
          fecha,
          DateTime(inicio!.year, inicio.month - 1),
          DateTime(inicio.year, inicio.month, 0),
        );
  }

  static DateTime get mesActual =>
      inicioMes(FechaPeru.calendario(DateTime.now()));
  static DateTime inicioMes(DateTime fecha) =>
      DateTime(fecha.year, fecha.month);
  static DateTime finMes(DateTime fecha) =>
      DateTime(fecha.year, fecha.month + 1, 0);
  static String fechaSql(DateTime fecha) =>
      '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}';
  static String nombreMes(DateTime fecha) =>
      '${const ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'][fecha.month - 1]} ${fecha.year}';
  static bool esMesCompleto(DateTime? inicio, DateTime? fin) =>
      inicio != null &&
      fin != null &&
      inicio.year == fin.year &&
      inicio.month == fin.month &&
      inicio.day == 1 &&
      fin.day == finMes(inicio).day;
  static String etiqueta(DateTime? inicio, DateTime? fin) =>
      inicio == null && fin == null
      ? nombreMes(mesActual)
      : esMesCompleto(inicio, fin)
      ? nombreMes(inicio!)
      : 'Rango personalizado';
}
