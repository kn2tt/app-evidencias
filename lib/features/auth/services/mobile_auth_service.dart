import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';

class MobileAuthService {
  MobileAuthService();

  static const FlutterSecureStorage _secureStorage =
      FlutterSecureStorage();

  static const String _tokenKey = 'mobile_session_token';

  /// Recupera el token móvil almacenado de forma segura.
  Future<String?> obtenerToken() async {
    return _secureStorage.read(key: _tokenKey);
  }

  /// Envía el código temporal al backend y obtiene el contexto
  /// de la asignación y del ítem seleccionado en el sistema web.
  Future<Map<String, dynamic>> consumirCodigo(String code) async {
    final tokenAnterior = await obtenerToken();

    final uri = Uri.parse(
      '${AppConfig.baseUrl}/auth/mobile/consume',
    );

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    // Si ya existe una sesión móvil, se envía para que el backend
    // pueda reutilizarla cuando corresponda.
    if (tokenAnterior != null && tokenAnterior.isNotEmpty) {
      headers['Authorization'] = 'Bearer $tokenAnterior';
    }

    late http.Response response;

    try {
      response = await http
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'code': code,
            }),
          )
          .timeout(const Duration(seconds: 30));
    } catch (error) {
      throw Exception(
        'No se pudo conectar con el servidor. '
        'Verifica tu conexión a internet e inténtalo nuevamente.',
      );
    }

    Map<String, dynamic> resultado;

    try {
      resultado = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception(
        'El servidor devolvió una respuesta que no se pudo interpretar.',
      );
    }

    if (response.statusCode != 200) {
      final detalle = resultado['detail'];

      throw Exception(
        detalle is String
            ? detalle
            : 'No se pudo validar el código de lanzamiento.',
      );
    }

    // El backend puede devolver un token nuevo o null cuando
    // reutiliza una sesión móvil que ya existía.
    final tokenNuevo = resultado['token_sesion'];

    if (tokenNuevo is String && tokenNuevo.isNotEmpty) {
      await _secureStorage.write(
        key: _tokenKey,
        value: tokenNuevo,
      );
    } else if (tokenAnterior == null || tokenAnterior.isEmpty) {
      throw Exception(
        'El servidor no proporcionó un token para iniciar la sesión.',
      );
    }

    return resultado;
  }

  /// Elimina el token almacenado localmente.
  Future<void> eliminarToken() async {
    await _secureStorage.delete(key: _tokenKey);
  }
}
