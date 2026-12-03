import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/accion_gestion.dart';
import '../../../../core/widgets/mensajes_app.dart';

/// Consentimiento explícito para copiar las próximas capturas al álbum público.
class OpcionGuardadoGaleria extends StatelessWidget {
  final bool guardar;
  final bool? resultadoGuardado;
  final ValueChanged<bool>? onChanged;
  const OpcionGuardadoGaleria({
    super.key,
    required this.guardar,
    this.resultadoGuardado,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.photo_library_outlined, color: color),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Guardar fotos en galería',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 12),
            AccionGestion(
              ayuda: 'Guardar fotos en galería',
              icono: Icons.photo_library_outlined,
              activa: guardar,
              colorTarjeta: color,
              onPressed: onChanged == null ? null : () => onChanged!(!guardar),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Se aplica a las próximas fotos que tomes.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        if (resultadoGuardado != null) ...[
          const SizedBox(height: 8),
          MensajesApp.nota(
            resultadoGuardado!
                ? 'Foto guardada en el álbum SITRA_Luz.'
                : 'No se pudo guardar la copia en galería. La foto sigue adjunta.',
            tipo: resultadoGuardado!
                ? TipoMensaje.exito
                : TipoMensaje.advertencia,
          ),
        ],
      ],
    );
  }
}
