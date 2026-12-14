import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../../core/config/app_config.dart';
import '../../auth/services/mobile_auth_service.dart';

class MobileEvidenceService {
  final MobileAuthService _authService = MobileAuthService();

  static const int _maxFileSize = 10 * 1024 * 1024;

  /// Sube una fotografía procesada al ítem del checklist.
  ///
  /// El backend recibe una fotografía por petición.
  Future<Map<String, dynamic>> subirFotografia({
    required int asignacionId,
    required int itemId,
    required String rutaArchivo,
  }) async {
    final archivo = File(rutaArchivo);

    if (!await archivo.exists()) {
      throw Exception(
        'No se encontró la fotografía que se desea enviar.',
      );
    }

    final tamano = await archivo.length();

    if (tamano == 0) {
      throw Exception(
        'La fotografía está vacía.',
      );
    }

    if (tamano > _maxFileSize) {
      throw Exception(
        'La fotografía supera el límite permitido de 10 MB.',
      );
    }

    final token = await _authService.obtenerToken();

    if (token == null || token.isEmpty) {
      throw Exception(
        'No existe una sesión móvil. '
        'Vuelve a ingresar desde el sistema web.',
      );
    }

    final extension = rutaArchivo
        .split('.')
        .last
        .toLowerCase();

    final MediaType tipoContenido;

    switch (extension) {
      case 'jpg':
      case 'jpeg':
        tipoContenido = MediaType('image', 'jpeg');
        break;

      case 'png':
        tipoContenido = MediaType('image', 'png');
        break;

      case 'webp':
        tipoContenido = MediaType('image', 'webp');
        break;

      default:
        throw Exception(
          'El formato de la fotografía no está permitido.',
        );
    }

    final uri = Uri.parse(
      '${AppConfig.baseUrl}/evidencias/mobile/'
      'asignaciones/$asignacionId/items/$itemId',
    );

    final request = http.MultipartRequest(
      'POST',
      uri,
    );

    request.headers.addAll({
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    });

    request.files.add(
      await http.MultipartFile.fromPath(
        'archivo',
        rutaArchivo,
        contentType: tipoContenido,
      ),
    );

    late http.Response response;

    try {
      final streamedResponse = await request
          .send()
          .timeout(const Duration(seconds: 90));

      response = await http.Response.fromStream(
        streamedResponse,
      );
    } on SocketException {
      throw Exception(
        'No hay conexión con el servidor. '
        'Verifica tu conexión a internet.',
      );
    } on HttpException {
      throw Exception(
        'Ocurrió un problema durante el envío de la fotografía.',
      );
    } catch (error) {
      if (error is Exception) {
        rethrow;
      }

      throw Exception(
        'No se pudo completar el envío de la fotografía.',
      );
    }

    Map<String, dynamic> resultado = {};

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        resultado = decoded;
      }
    } catch (_) {
      // Se manejará la respuesta aunque no contenga JSON válido.
    }

    if (response.statusCode != 201) {
      final detalle = resultado['detail'];

      throw Exception(
        detalle is String
            ? detalle
            : 'No se pudo subir la fotografía. '
                'Código HTTP: ${response.statusCode}.',
      );
    }

    return resultado;
  }
}
