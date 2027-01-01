import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/services/mobile_auth_service.dart';
import 'features/camera/screens/camera_home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EvidenciasApp());
}

class EvidenciasApp extends StatefulWidget {
  const EvidenciasApp({super.key});

  @override
  State<EvidenciasApp> createState() => _EvidenciasAppState();
}

class _EvidenciasAppState extends State<EvidenciasApp> {
  final AppLinks _appLinks = AppLinks();
  final MobileAuthService _authService = MobileAuthService();

  StreamSubscription<Uri>? _linkSubscription;

  final Set<String> _processedCodes = {};

  bool _isProcessing = false;

  // Aquí conservaremos el contexto devuelto por el backend.
  // Posteriormente lo conectaremos con CameraHomeScreen.
  Map<String, dynamic>? _mobileContext;

  @override
  void initState() {
    super.initState();
    _initializeAppLinks();
  }

  Future<void> _linkQueue = Future<void>.value();

  /// Inicializa la escucha de enlaces externos.
  Future<void> _initializeAppLinks() async {
    // Primero se registra el listener para no perder enlaces
    // recibidos durante la inicialización.
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleIncomingUri,
      onError: (error) {
        _showMessage('No se pudo recibir el enlace de lanzamiento.');
      },
    );

    // También se comprueba el enlace que inició la aplicación.
    try {
      final initialUri = await _appLinks.getInitialLink();

      if (initialUri != null) {
        await _handleIncomingUri(initialUri);
      }
    } catch (error) {
      _showMessage('No se pudo recuperar el enlace inicial.');
    }
  }

  /// Valida el enlace y extrae el código temporal.
  Future<void> _handleIncomingUri(Uri uri) async {
    if (uri.scheme != 'https' ||
        uri.host != AppConfig.launchHost ||
        uri.path != AppConfig.launchPath) {
      return;
    }

    final code = uri.queryParameters['code'];

    if (code == null || code.isEmpty) {
      _showMessage('El enlace no contiene un código de lanzamiento.');
      return;
    }

    // Evita procesar dos veces el mismo código.
    if (_processedCodes.contains(code)) {
      return;
    }

    _processedCodes.add(code);

    // Los nuevos enlaces se procesan en orden.
    // Así no se pierde un contexto si llega otro
    // mientras se está validando el anterior.
    _linkQueue = _linkQueue.then((_) async {
      await _consumeLaunchCode(code);
    });

    await _linkQueue;
  }

  /// Canjea el código temporal por una sesión móvil.
  Future<void> _consumeLaunchCode(String code) async {
    if (_isProcessing) return;

    setState(() {
      _isProcessing = true;
    });

    try {
      final resultado = await _authService.consumirCodigo(code);

      if (!mounted) return;

      final contexto = resultado['contexto'];

      if (contexto is! Map) {
        throw Exception(
          'El servidor no devolvió el contexto de la asignación.',
        );
      }

      setState(() {
        _mobileContext = Map<String, dynamic>.from(contexto);
      });

      _showMessage(
        'Sesión móvil iniciada correctamente.',
      );
    } catch (error) {
      if (!mounted) return;

      // Permite volver a procesar el código si el error fue
      // de conexión. El backend seguirá controlando su vigencia.
      _processedCodes.remove(code);

      _showMessage(
        error.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  /// Muestra mensajes sin modificar la pantalla de cámara.
  void _showMessage(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final messenger = ScaffoldMessenger.maybeOf(context);

      messenger?.hideCurrentSnackBar();

      messenger?.showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
        ),
      );
    });
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: CameraHomeScreen(
        mobileContext: _mobileContext,
      ),
    );
  }
}
