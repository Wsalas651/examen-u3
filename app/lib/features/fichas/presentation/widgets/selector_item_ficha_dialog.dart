import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/widgets/selector_productos_multiple.dart';
import '../../../administracion/presentation/widgets/catalogo_estilo.dart';
import '../../domain/entities/ficha_catalogo_entities.dart';
import '../../data/repositories/fichas_repository.dart';
import '../../domain/ficha_borrador.dart';

/// Selección múltiple individual: cada cantidad respeta el stock de Farmacia.
class SelectorItemFichaDialog extends StatefulWidget {
  final FichasRepository repository;
  final String categoriaInicial;
  final Set<String> idsYaSeleccionados;
  final TemaArea tema;
  const SelectorItemFichaDialog({
    super.key,
    required this.repository,
    required this.tema,
    this.categoriaInicial = 'MEDICAMENTO',
    this.idsYaSeleccionados = const {},
  });

  @override
  State<SelectorItemFichaDialog> createState() =>
      _SelectorItemFichaDialogState();
}

class _SelectorItemFichaDialogState extends State<SelectorItemFichaDialog> {
  final _porId = <String, MedicamentoStockFicha>{};

  Future<List<ProductoParaSeleccion>> _buscarPagina(
    String consulta,
    int desde,
  ) async {
    final pagina = await widget.repository.buscarCatalogoConStock(
      busqueda: consulta,
      desde: desde,
      limite: 100,
    );
    for (final m in pagina) {
      _porId[m.id] = m;
    }
    return pagina
        .map(
          (m) => ProductoParaSeleccion(
            id: m.id,
            nombre: m.nombre,
            presentacion: m.presentacion,
            laboratorio: m.laboratorio,
            farmacia: m.farmaciaDisponible,
            almacen: m.almacenDisponible,
            transito: m.enTransito,
            activo: m.activo,
          ),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: CatalogoEstilo.tema(context, area: widget.tema),
    child: SelectorProductosMultiple(
      tema: widget.tema,
      idsYaSeleccionados: widget.idsYaSeleccionados,
      limitarPorStock: true,
      iniciarEnInsumos: widget.categoriaInicial == 'DISPOSITIVO_MEDICO',
      aviso:
          'Selecciona productos con stock en Farmacia. Las cantidades se validan nuevamente al registrar la ficha.',
      buscar: (consulta) => _buscarPagina(consulta, 0),
      buscarPagina: _buscarPagina,
      onGuardar: (seleccion) {
        Navigator.pop(
          context,
          seleccion.map((item) {
            final med = _porId[item.producto.id]!;
            return FichaItemBorrador(
              medicamentoId: med.id,
              nombreComercial: med.nombre,
              presentacion: med.presentacion,
              laboratorio: med.laboratorio,
              unidad: med.unidad,
              categoriaItem: item.esInsumo
                  ? 'DISPOSITIVO_MEDICO'
                  : 'MEDICAMENTO',
              cantidad: item.cantidad,
              farmaciaDisponible: med.farmaciaDisponible,
              precioKairos: med.precioKairos,
              origenKit: false,
              activo: med.activo,
            );
          }).toList(),
        );
      },
    ),
  );
}
