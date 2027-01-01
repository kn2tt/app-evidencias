import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';

class MobileAuthService {
  MobileAuthService();

  // =========================================================
  // SESIÓN MÓVIL EN MEMORIA
  // =========================================================

  // El token no se almacena en SharedPreferences ni en
  // FlutterSecureStorage.
  //
  // Mientras el proceso de Flutter siga vivo, el token
  // permanece disponible incluso cuando la aplicación
  // pasa a segundo plano.
  //
  // Cuando Android destruye el proceso, este valor desaparece.
  static String? _sessionToken;

  /// Recupera el token de la sesión móvil actual.
  Future<String?> obtenerToken() async {
    return _sessionToken;
  }

  /// Comprueba si existe una sesión móvil en memoria.
  bool get tieneSesionActiva {
    return _sessionToken != null && _sessionToken!.isNotEmpty;
  }

  // =========================================================
  // CONSUMIR CÓDIGO DE LANZAMIENTO
  // =========================================================

  /// Envía el código temporal al backend y obtiene el contexto
  /// de la asignación y del ítem seleccionado en el sistema web.
  ///
  /// Si el backend reconoce el token anterior, reutiliza
  /// la sesión existente.
  ///
  /// Si no existe una sesión válida, genera un token nuevo.
  Future<Map<String, dynamic>> consumirCodigo(String code) async {
    final tokenAnterior = _sessionToken;

    final uri = Uri.parse(
      '${AppConfig.baseUrl}/auth/mobile/consume',
    );

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    // Enviar el token anterior solamente cuando existe.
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
          .timeout(
            const Duration(seconds: 30),
          );
    } catch (_) {
      throw Exception(
        'No se pudo conectar con el servidor. '
        'Verifica tu conexión a internet e inténtalo nuevamente.',
      );
    }

    Map<String, dynamic> resultado;

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException();
      }

      resultado = decoded;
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

    // El backend devuelve:
    //
    // token_sesion != null:
    //     Se creó una sesión móvil nueva.
    //
    // token_sesion == null:
    //     Se reutilizó una sesión móvil que ya existía.
    final tokenNuevo = resultado['token_sesion'];

    if (tokenNuevo is String && tokenNuevo.isNotEmpty) {
      _sessionToken = tokenNuevo;

      // Esta marca permite que main.dart sepa que debe
      // iniciar una galería vacía.
      resultado['nueva_sesion_movil'] = true;
    } else if (tokenAnterior != null && tokenAnterior.isNotEmpty) {
      // El backend reconoció el token anterior.
      // Se conserva la misma sesión y su galería.
      _sessionToken = tokenAnterior;

      resultado['nueva_sesion_movil'] = false;
    } else {
      throw Exception(
        'El servidor no proporcionó un token para iniciar la sesión.',
      );
    }

    return resultado;
  }

  // =========================================================
  // CERRAR SESIÓN MÓVIL
  // =========================================================

  /// Revoca la sesión móvil en el backend y elimina el token
  /// de la memoria local.
  ///
  /// Aunque falle la conexión, el token se elimina localmente.
  Future<void> cerrarSesion() async {
    final token = _sessionToken;

    // Eliminar primero el token local.
    // Así no se conserva la sesión aunque falle la petición.
    _sessionToken = null;

    if (token == null || token.isEmpty) {
      return;
    }

    final uri = Uri.parse(
      '${AppConfig.baseUrl}/auth/mobile/logout',
    );

    try {
      await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(
            const Duration(seconds: 10),
          );
    } catch (_) {
      // La sesión local ya fue eliminada.
      // Si no hay conexión, el backend dejará expirar
      // la sesión según sus reglas de vigencia.
    }
  }

  /// Elimina el token de la sesión local sin realizar
  /// ninguna petición al servidor.
  Future<void> eliminarToken() async {
    _sessionToken = null;
  }
}