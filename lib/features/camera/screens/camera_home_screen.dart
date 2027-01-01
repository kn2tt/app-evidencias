import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_device_compass/flutter_device_compass.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_theme.dart';
import '../models/watermark_settings.dart';
import '../services/location_service.dart';
import '../services/gallery_save_service.dart';
import '../services/watermark_composer_service.dart';
import '../services/watermark_settings_service.dart';
import '../services/mobile_evidence_service.dart';
import '../services/local_evidence_store.dart';
import '../../auth/services/mobile_auth_service.dart';
import 'watermark_settings_screen.dart';

class CameraHomeScreen extends StatefulWidget {
  final Map<String, dynamic>? mobileContext;

  // Identificador de la sesión móvil actual.
  //
  // Cambia cuando el backend entrega un token nuevo.
  final int sessionGeneration;

  const CameraHomeScreen({
    super.key,
    this.mobileContext,
    this.sessionGeneration = 0,
  });

  @override
  State<CameraHomeScreen> createState() => _CameraHomeScreenState();
}

class _CameraHomeScreenState extends State<CameraHomeScreen> {
  CameraController? _controller;

  final List<XFile> _fotografias = [];

  final WatermarkSettingsService _watermarkService =
      WatermarkSettingsService();

  final WatermarkComposerService _composerService =
      WatermarkComposerService();

  final LocationService _locationService = LocationService();

  final GlobalKey _mapBoundaryKey = GlobalKey();

  final GallerySaveService _gallerySaveService = GallerySaveService();

  final MobileEvidenceService _mobileEvidenceService =
      MobileEvidenceService();

  final MobileAuthService _mobileAuthService =
      MobileAuthService();

  final Set<String> _fotografiasEnviadas = {};

  final LocalEvidenceStore _localEvidenceStore =
      LocalEvidenceStore();

  final Map<String, LocalEvidenceRecord> _registrosLocales = {};

  // La galería comienza vacía en cada proceso nuevo.
  //
  // No se recuperan fotografías de sesiones anteriores.
  bool _cargandoGaleria = false;

  static const MethodChannel _navigationChannel =
      MethodChannel('com.example.app_evidencias/navigation');

  bool _enviandoFotografias = false;
  int _progresoEnvio = 0;
  int _totalEnvio = 0;

  WatermarkSettings _watermarkSettings =
      const WatermarkSettings();

  bool _inicializando = true;
  bool _capturando = false;
  bool _cambiandoCamara = false;
  bool _panelExpandido = false;
  bool _mapTileError = false;

  String? _error;

  FlashMode _modoFlash = FlashMode.off;

  // Control del zoom de cámara.
  double _zoomMinimo = 1.0;
  double _zoomMaximo = 3.0;
  double _zoomActual = 1.0;
  double _zoomInicioGesto = 1.0;

  // Control de actualizaciones del zoom.
  bool _procesandoZoom = false;
  double? _zoomPendiente;

  // Visibilidad temporal de la barra de zoom.
  bool _mostrarControlZoom = false;
  Timer? _temporizadorControlZoom;

  LocationData? _ubicacionActual;

  StreamSubscription<CompassEvent>? _suscripcionBrujula;
  StreamSubscription<LocationData>? _suscripcionUbicacion;

  bool _iniciandoSeguimientoUbicacion = false;

  double? _rumboActual;

  Timer? _relojTimer;

  int? get _asignacionId {
    final value = widget.mobileContext?['asignacion_id'];
    return value is int ? value : int.tryParse('$value');
  }

  int? get _itemId {
    final value = widget.mobileContext?['item_id'];
    return value is int ? value : int.tryParse('$value');
  }

  String? get _tituloItem {
    final value = widget.mobileContext?['titulo_item'];
    return value is String ? value : null;
  }

  @override
  void initState() {
    super.initState();

    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.immersiveSticky,
    );

    _configurarActualizacionFechaHora();

    // No llamar a _restaurarGaleriaLocal().
    //
    // La lista _fotografias comienza vacía y solamente
    // recibirá fotografías tomadas durante esta ejecución
    // de la aplicación.

    _cargarConfiguracionMarcaAgua();
    _inicializarCamara();
  }

  @override
  void didUpdateWidget(covariant CameraHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Si cambia la generación, significa que el backend
    // entregó un token nuevo y comenzó otra sesión móvil.
    if (oldWidget.sessionGeneration != widget.sessionGeneration) {
      // Limpiar las fotografías visibles.
      _fotografias.clear();

      // Limpiar las fotografías que figuraban como enviadas.
      _fotografiasEnviadas.clear();

      // Eliminar los metadatos de la sesión anterior.
      _registrosLocales.clear();

      // Reiniciar el estado de los envíos.
      _enviandoFotografias = false;
      _progresoEnvio = 0;
      _totalEnvio = 0;

      // Reiniciar el estado de captura.
      _capturando = false;

      // La galería está lista y vacía.
      _cargandoGaleria = false;
    }
  }

  Future<void> _guardarRegistroGaleria() async {
    await _localEvidenceStore.save(
      _fotografias
          .map((fotografia) => _registrosLocales[fotografia.path])
          .whereType<LocalEvidenceRecord>()
          .toList(),
    );
  }

  // ---------------------------------------------------------
  // CONFIGURACIÓN DE MARCA DE AGUA
  // ---------------------------------------------------------

  Future<void> _cargarConfiguracionMarcaAgua() async {
    try {
      final configuracion = await _watermarkService.load();

      if (!mounted) return;

      setState(() {
        _watermarkSettings = configuracion;
      });

      _configurarActualizacionFechaHora();

      _configurarBrujula();

      if (_requiereUbicacion) {
        _iniciarSeguimientoUbicacion();
      }
    } catch (_) {
      // Se mantienen los valores predeterminados.
    }
  }

  Future<void> _abrirConfiguracionMarcaAgua() async {
    try {
      final configuracionGuardada =
          await _watermarkService.load();

      if (!mounted) return;

      setState(() {
        _watermarkSettings = configuracionGuardada;
      });

      _configurarActualizacionFechaHora();

      _configurarBrujula();

      final resultado =
          await Navigator.of(context).push<WatermarkSettings>(
        MaterialPageRoute(
          builder: (context) => WatermarkSettingsScreen(
            initialSettings: _watermarkSettings,
          ),
        ),
      );

      if (!mounted || resultado == null) return;

      setState(() {
        _watermarkSettings = resultado;
      });

      _configurarBrujula();

      if (_requiereUbicacion) {
        await _iniciarSeguimientoUbicacion();
      } else {
        await _detenerSeguimientoUbicacion();

        if (!mounted) return;

        setState(() {
          _ubicacionActual = null;
        });
      }
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo abrir la configuración de marca de agua.',
          ),
        ),
      );
    }
  }

  // ---------------------------------------------------------
  // UBICACIÓN PARA LA VISTA PREVIA
  // ---------------------------------------------------------

  bool get _requiereUbicacion {
    return _watermarkSettings.showAddress ||
        _watermarkSettings.showCoordinates ||
        _watermarkSettings.showAltitude ||
        _watermarkSettings.showAccuracy ||
        _watermarkSettings.showSpeed ||
        _watermarkSettings.showCompass ||
        _watermarkSettings.showMap;
  }

  Future<void> _iniciarSeguimientoUbicacion() async {
    if (!_requiereUbicacion ||
        _suscripcionUbicacion != null ||
        _iniciandoSeguimientoUbicacion) {
      return;
    }

    _iniciandoSeguimientoUbicacion = true;

    try {
      // Obtener una posición inicial al abrir la cámara.
      try {
        final ubicacionInicial =
            await _locationService.getCurrentLocation();

        if (!mounted || !_requiereUbicacion) return;

        setState(() {
          _ubicacionActual = ubicacionInicial;
          _mapTileError = false;
        });
      } catch (_) {
        // Se intentará continuar mediante el seguimiento GPS.
      }

      if (!mounted || !_requiereUbicacion) return;

      final flujo =
          await _locationService.getLocationStream();

      if (!mounted || !_requiereUbicacion) return;

      _suscripcionUbicacion = flujo.listen(
        (ubicacion) {
          if (!mounted || !_requiereUbicacion) return;

          setState(() {
            _ubicacionActual = ubicacion;
            _mapTileError = false;
          });
        },
        onError: (error) {
          // La cámara continúa funcionando aunque falle el GPS.
        },
      );
    } catch (_) {
      // La cámara continúa funcionando sin seguimiento GPS.
    } finally {
      _iniciandoSeguimientoUbicacion = false;
    }
  }


  Future<void> _detenerSeguimientoUbicacion() async {
    await _suscripcionUbicacion?.cancel();
    _suscripcionUbicacion = null;
  }

  // ---------------------------------------------------------
  // ACTUALIZACIÓN DE FECHA Y HORA
  // ---------------------------------------------------------

  void _configurarActualizacionFechaHora() {
    _relojTimer?.cancel();
    _relojTimer = null;

    if (!_watermarkSettings.showDateTime) return;

    _relojTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (!mounted) return;

        setState(() {});
      },
    );
  }

  // ---------------------------------------------------------
  // BRÚJULA
  // ---------------------------------------------------------

  void _configurarBrujula() {
    if (!_watermarkSettings.showCompass) {
      _suscripcionBrujula?.cancel();
      _suscripcionBrujula = null;
      _rumboActual = null;
      return;
    }

    if (_suscripcionBrujula != null) return;

    _suscripcionBrujula = FlutterCompass.events?.listen(
      (CompassEvent event) {
        final heading = event.headingForCameraMode;

        if (!mounted || heading == null || !heading.isFinite) {
          return;
        }

        setState(() {
          _rumboActual = (heading + 360) % 360;
        });
      },
    );
  }

  // ---------------------------------------------------------
  // LÍNEAS DE VISTA PREVIA
  // ---------------------------------------------------------

  List<String> _obtenerLineasPreview() {
    final numeroSecuencia =
        _watermarkSettings.sequenceStart + _fotografias.length;

    return _composerService.buildLines(
      settings: _watermarkSettings,
      location: _ubicacionActual,
      sequenceNumber: numeroSecuencia,
      heading: _rumboActual,
    );
  }

  // ---------------------------------------------------------
  // INICIALIZACIÓN DE CÁMARA
  // ---------------------------------------------------------

    // ---------------------------------------------------------
  // INICIALIZACIÓN DE CÁMARA
  // ---------------------------------------------------------

  Future<void> _inicializarCamara({
    CameraDescription? camara,
  }) async {
    CameraController? controller;

    try {
      final camaras = await availableCameras();

      if (camaras.isEmpty) {
        throw Exception(
          'No se encontró ninguna cámara disponible.',
        );
      }

      final camaraSeleccionada = camara ??
          camaras.firstWhere(
            (element) =>
                element.lensDirection == CameraLensDirection.back,
            orElse: () => camaras.first,
          );

      controller = CameraController(
        camaraSeleccionada,
        ResolutionPreset.veryHigh,
        enableAudio: false,
      );

      await controller.initialize();

      final zoomMinimoDispositivo =
          await controller.getMinZoomLevel();

      final zoomMaximoDispositivo =
          await controller.getMaxZoomLevel();

      // Limitar el zoom máximo a 3x o al máximo
      // que admita el dispositivo si es inferior.
      final zoomMaximo = math.max(
        zoomMinimoDispositivo,
        math.min(zoomMaximoDispositivo, 3.0),
      );

      final zoomInicial = zoomMinimoDispositivo;

      await controller.setZoomLevel(zoomInicial);

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _inicializando = false;
        _error = null;
        _modoFlash = FlashMode.off;

        _zoomMinimo = zoomMinimoDispositivo;
        _zoomMaximo = zoomMaximo;
        _zoomActual = zoomInicial;

        _zoomPendiente = null;
        _procesandoZoom = false;
        _mostrarControlZoom = false;
      });
    } catch (e) {
      await controller?.dispose();

      if (!mounted) return;

      setState(() {
        _inicializando = false;
        _error = e.toString();
      });
    }
  }

  // ---------------------------------------------------------
  // CONTROL DEL ZOOM
  // ---------------------------------------------------------

  void _mostrarZoomTemporalmente() {
    _temporizadorControlZoom?.cancel();

    if (!_mostrarControlZoom) {
      setState(() {
        _mostrarControlZoom = true;
      });
    }

    // Ocultar la barra después de 1.8 segundos
    // sin interacción con el zoom.
    _temporizadorControlZoom = Timer(
      const Duration(milliseconds: 1800),
      () {
        if (!mounted) return;

        setState(() {
          _mostrarControlZoom = false;
        });
      },
    );
  }

  Future<void> _actualizarZoom(double nivel) async {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    final nuevoZoom = nivel
        .clamp(_zoomMinimo, _zoomMaximo)
        .toDouble();

    // Mostrar la barra mientras se utiliza el zoom.
    _mostrarZoomTemporalmente();

    if ((nuevoZoom - _zoomActual).abs() < 0.005) {
      return;
    }

    setState(() {
      _zoomActual = nuevoZoom;
      _zoomPendiente = nuevoZoom;
    });

    // Si hay una actualización en curso,
    // se conserva el último valor solicitado.
    if (_procesandoZoom) return;

    _procesandoZoom = true;

    double zoomAplicado = _zoomActual;

    try {
      while (_zoomPendiente != null) {
        final zoomSolicitado = _zoomPendiente!;

        _zoomPendiente = null;

        await controller.setZoomLevel(zoomSolicitado);

        zoomAplicado = zoomSolicitado;
      }
    } catch (_) {
      // Si ocurre un error, conservar el último
      // nivel de zoom que se aplicó correctamente.
      if (mounted) {
        setState(() {
          _zoomActual = zoomAplicado;
          _zoomPendiente = null;
        });
      }
    } finally {
      _procesandoZoom = false;
    }
  }

  // ---------------------------------------------------------
  // CAPTURA DE FOTOGRAFÍAS
  // ---------------------------------------------------------

  Future<void> _tomarFotografia() async {
    final controller = _controller;

    if (_cargandoGaleria ||
        controller == null ||
        !controller.value.isInitialized ||
        _capturando) {
      return;
    }

    setState(() {
      _capturando = true;
    });

    try {
      // 1. Capturar la fotografía original.
      final fotografiaOriginal = await controller.takePicture();

      // 2. Obtener la ubicación si la configuración la necesita.
      LocationData? ubicacion;

      if (_requiereUbicacion) {
        try {
          ubicacion =
              await _locationService.getCurrentLocation(
            actualizarDireccion: false,
          );

          if (mounted) {
            setState(() {
              _ubicacionActual = ubicacion;
            });
          }
        } catch (e) {
          // Se utilizan los últimos datos disponibles.
          ubicacion = _ubicacionActual;

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  ubicacion == null
                      ? 'No se pudo obtener la ubicación. '
                          'La fotografía se guardará sin datos GPS. $e'
                      : 'No se pudo actualizar la ubicación. '
                          'Se utilizarán los últimos datos disponibles.',
                ),
                duration: const Duration(seconds: 4),
              ),
            );
          }
        }
      }

      // Capturar el mapa visible para incorporarlo a la fotografía.
      final mapImageBytes = await _capturarMapaPreview();

      // 3. Calcular el número correlativo.
      final numeroSecuencia =
          _watermarkSettings.sequenceStart + _fotografias.length;

      // 4. Aplicar la marca de agua.
      final fotografiaProcesada =
          await _composerService.compose(
        imagePath: fotografiaOriginal.path,
        settings: _watermarkSettings,
        location: ubicacion,
        sequenceNumber: numeroSecuencia,
        heading: _rumboActual,
        mapImageBytes: mapImageBytes,
      );

      if (!mounted) return;

      // 5. Registrar la fotografía con el contexto
      // que estaba activo exactamente al capturarla.
      final nuevaFotografia = XFile(fotografiaProcesada.path);

      final registro = LocalEvidenceRecord(
        path: fotografiaProcesada.path,
        asignacionId: _asignacionId,
        itemId: _itemId,
        tituloItem: _tituloItem,
        enviada: false,
        capturedAt: DateTime.now().microsecondsSinceEpoch,
      );

      setState(() {
        _fotografias.add(nuevaFotografia);

        _registrosLocales[nuevaFotografia.path] = registro;
      });

      await _guardarRegistroGaleria();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Fotografía capturada y procesada correctamente.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo procesar la fotografía: $e',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _capturando = false;
        });
      }
    }
  }

  Future<void> _guardarFotografiaEnGaleria(XFile fotografia) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Guardar fotografía'),
        content: const Text(
          '¿Deseas guardar esta fotografía en la galería?',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
            },
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) {
      return;
    }

    try {
      final guardada = await _gallerySaveService.guardarFotografia(
        fotografia.path,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            guardada
                ? 'Fotografía guardada.'
                : 'Esta fotografía ya fue guardada.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo guardar la fotografía: $e'),
        ),
      );
    }
  }

  Future<void> _guardarTodasLasFotografias() async {
    if (_fotografias.isEmpty) return;

    final cantidad = _fotografias.length;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Guardar fotografías'),
        content: Text(
          '¿Deseas guardar las $cantidad fotografías en la galería ?\n\n'
          'Las fotografías que ya fueron guardadas no se duplicarán.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
            },
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Guardar todas'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) {
      return;
    }

    try {
      final cantidadGuardada = await _gallerySaveService.guardarTodas(
        _fotografias.map((fotografia) => fotografia.path).toList(),
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cantidadGuardada > 0
                ? 'Se guardaron $cantidadGuardada fotografías.'
                : 'Todas las fotografías ya fueron guardadas.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudieron guardar las fotografías: $e'),
        ),
      );
    }
  }

  Future<bool> _confirmarEnvioFotografias(int cantidad) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enviar evidencias'),
        content: Text(
          '¿Deseas enviar $cantidad fotografías al sistema?\n\n'
          'Ítem: ${_tituloItem ?? "Checklist"}\n\n'
          'Al terminar podrás decidir si deseas guardar las fotografías '
          'en la galería del dispositivo. Después regresarás al sistema web.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const Text('Enviar'),
          ),
        ],
      ),
    );

    return confirmar == true;
  }

  Future<bool> _confirmarGuardarFotografiasEnGaleria({
    required int cantidad,
    required int fallidas,
  }) async {
    final mensaje = StringBuffer();

    mensaje.writeln(
      'Se enviaron correctamente $cantidad fotografías '
      'al ítem "${_tituloItem ?? "Checklist"}".',
    );

    if (fallidas > 0) {
      mensaje.writeln();
      mensaje.writeln(
        '$fallidas fotografías no pudieron enviarse y '
        'permanecerán pendientes.',
      );
    }

    mensaje.writeln();
    mensaje.write(
      '¿Deseas guardar las $cantidad fotografías enviadas '
      'en la galería del dispositivo?',
    );

    final confirmar = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Guardar en la galería'),
        content: Text(mensaje.toString()),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext, false);
            },
            child: const Text('No, regresar'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext, true);
            },
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Sí, guardar'),
          ),
        ],
      ),
    );

    return confirmar == true;
  }

  bool get _puedeEnviarFotografias {
    return widget.mobileContext != null &&
        _asignacionId != null &&
        _itemId != null;
  }

  int get _fotografiasPendientes {
    final asignacionId = _asignacionId;
    final itemId = _itemId;

    if (asignacionId == null || itemId == null) {
      return 0;
    }

    return _fotografias.where((fotografia) {
      final registro = _registrosLocales[fotografia.path];

      return registro != null &&
          !registro.enviada &&
          registro.asignacionId == asignacionId &&
          registro.itemId == itemId;
    }).length;
  }

  Future<void> _confirmarSalida() async {
    if (_enviandoFotografias || _capturando) {
      return;
    }

    String mensaje = '¿Deseas cerrar la aplicación?';

    if (_puedeEnviarFotografias && _fotografiasPendientes > 0) {
      mensaje +=
          '\n\nTienes $_fotografiasPendientes fotografías pendientes '
          'de enviar al sistema.';
    } else if (_fotografias.isNotEmpty) {
      mensaje +=
          '\n\nLas fotografías de esta sesión dejarán de aparecer '
          'cuando cierres la aplicación. '
          'Las fotografías que ya hayas enviado permanecerán '
          'registradas en el sistema web.';
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Salir de la aplicación'),
        content: Text(mensaje),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) return;

    // Revocar la sesión móvil en el backend y eliminar
    // el token que permanece en memoria.
    await _mobileAuthService.cerrarSesion();

    if (!mounted) return;

    // Cerrar la aplicación.
    await SystemNavigator.pop();
  }

  Future<void> _enviarFotografias() async {
    if (_enviandoFotografias ||
        !_puedeEnviarFotografias ||
        _fotografias.isEmpty) {
      return;
    }

    final asignacionId = _asignacionId!;
    final itemId = _itemId!;

    // Obtener únicamente las fotografías pendientes
    // correspondientes al ítem actual del checklist.
    final pendientes = _fotografias.where((fotografia) {
      final registro = _registrosLocales[fotografia.path];

      return registro != null &&
          !registro.enviada &&
          registro.asignacionId == asignacionId &&
          registro.itemId == itemId;
    }).toList();

    if (pendientes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Todas las fotografías ya fueron enviadas.',
          ),
        ),
      );
      return;
    }

    // Confirmar el envío.
    final confirmar = await _confirmarEnvioFotografias(
      pendientes.length,
    );

    if (!confirmar || !mounted) return;

    setState(() {
      _enviandoFotografias = true;
      _progresoEnvio = 0;
      _totalEnvio = pendientes.length;
    });

    int fallidas = 0;

    // Aquí almacenamos exclusivamente las fotografías
    // cuya subida al servidor terminó correctamente.
    final fotografiasEnviadasCorrectamente = <XFile>[];

    try {
      for (final fotografia in pendientes) {
        try {
          await _mobileEvidenceService.subirFotografia(
            asignacionId: asignacionId,
            itemId: itemId,
            rutaArchivo: fotografia.path,
          );

          // Registrar el envío exitoso.
          _fotografiasEnviadas.add(fotografia.path);

          final registro = _registrosLocales[fotografia.path];

          if (registro != null) {
            _registrosLocales[fotografia.path] =
                registro.copyWith(enviada: true);

            await _guardarRegistroGaleria();
          }

          fotografiasEnviadasCorrectamente.add(fotografia);
        } catch (_) {
          fallidas++;
        }

        if (!mounted) return;

        setState(() {
          _progresoEnvio++;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _enviandoFotografias = false;
          _progresoEnvio = 0;
          _totalEnvio = 0;
        });
      }
    }

    if (!mounted) return;

    // Si ninguna fotografía pudo enviarse,
    // permanecemos en la aplicación para permitir reintentar.
    if (fotografiasEnviadasCorrectamente.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo enviar ninguna fotografía. '
            'Puedes intentarlo nuevamente.',
          ),
          duration: Duration(seconds: 5),
        ),
      );

      return;
    }

    // Preguntar si desea guardar en la galería del teléfono
    // únicamente las fotografías que se enviaron correctamente.
    final guardarEnGaleria =
        await _confirmarGuardarFotografiasEnGaleria(
      cantidad: fotografiasEnviadasCorrectamente.length,
      fallidas: fallidas,
    );

    if (!mounted) return;

    // Si el usuario acepta, copiar las fotografías al álbum
    // multimedia del dispositivo.
    if (guardarEnGaleria) {
      try {
        final cantidadGuardada =
            await _gallerySaveService.guardarTodas(
          fotografiasEnviadasCorrectamente
              .map((fotografia) => fotografia.path)
              .toList(),
        );

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cantidadGuardada > 0
                  ? 'Se guardaron $cantidadGuardada fotografías '
                      'en la galería del dispositivo.'
                  : 'Las fotografías ya estaban guardadas '
                      'en la galería del dispositivo.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );

        await Future.delayed(
          const Duration(milliseconds: 1500),
        );
      } catch (e) {
        if (!mounted) return;

        // Informar del error, pero permitir continuar
        // al sistema web sin bloquear el regreso.
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('No se pudieron guardar las fotografías'),
            content: Text(
              'Las evidencias ya fueron enviadas correctamente '
              'al sistema web, pero ocurrió un problema al guardarlas '
              'en la galería del dispositivo.\n\n'
              'Detalle: $e',
            ),
            actions: [
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                },
                child: const Text('Continuar'),
              ),
            ],
          ),
        );

        if (!mounted) return;
      }
    }

    // IMPORTANTE:
    // Tanto si el usuario acepta como si rechaza guardar
    // las fotografías, regresamos al sistema web.
    try {
      await _navigationChannel.invokeMethod<bool>(
        'moveTaskToBack',
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo regresar al sistema web. '
            'La aplicación permanece abierta.',
          ),
          duration: Duration(seconds: 4),
        ),
      );
    }
  }


  // ---------------------------------------------------------
  // CAMBIO DE CÁMARA
  // ---------------------------------------------------------

  Future<void> _cambiarCamara() async {
    if (_cambiandoCamara || _inicializando) return;

    setState(() {
      _cambiandoCamara = true;
      _inicializando = true;
      _error = null;
    });

    final camaraActual = _controller?.description;

    await _controller?.dispose();
    _controller = null;

    try {
      final camaras = await availableCameras();

      if (camaras.length < 2) {
        throw Exception(
          'No hay otra cámara disponible.',
        );
      }

      final nuevaCamara = camaras.firstWhere(
        (camara) =>
            camara.lensDirection != camaraActual?.lensDirection,
        orElse: () => camaras.first,
      );

      await _inicializarCamara(
        camara: nuevaCamara,
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _inicializando = false;
        _error = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _cambiandoCamara = false;
        });
      }
    }
  }

  // ---------------------------------------------------------
  // FLASH
  // ---------------------------------------------------------

  Future<void> _cambiarFlash() async {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    FlashMode siguienteModo;

    switch (_modoFlash) {
      case FlashMode.off:
        siguienteModo = FlashMode.auto;
        break;

      case FlashMode.auto:
        siguienteModo = FlashMode.always;
        break;

      case FlashMode.always:
        siguienteModo = FlashMode.off;
        break;

      default:
        siguienteModo = FlashMode.off;
    }

    try {
      await controller.setFlashMode(siguienteModo);

      if (!mounted) return;

      setState(() {
        _modoFlash = siguienteModo;
      });
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'El flash no está disponible en esta cámara.',
          ),
        ),
      );
    }
  }

  // ---------------------------------------------------------
  // GALERÍA INTERNA
  // ---------------------------------------------------------

  Future<void> _eliminarFotografia(int indice) async {
    if (indice < 0 || indice >= _fotografias.length) {
      return;
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar fotografía'),
        content: const Text(
          '¿Estás seguro de que deseas eliminar esta fotografía?',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
            },
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) {
      return;
    }

    if (indice < 0 || indice >= _fotografias.length) {
      return;
    }

    final fotografiaEliminada = _fotografias[indice];

    try {
      final archivo = File(fotografiaEliminada.path);

      if (await archivo.exists()) {
        await archivo.delete();
      }

      setState(() {
        _fotografias.removeAt(indice);
        _fotografiasEnviadas.remove(fotografiaEliminada.path);
        _registrosLocales.remove(fotografiaEliminada.path);
      });

      await _guardarRegistroGaleria();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo eliminar la fotografía.',
          ),
        ),
      );
    }
  }

  void _abrirFotografia(int indice) {
    if (indice < 0 || indice >= _fotografias.length) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PhotoPreviewScreen(
          fotografias: _fotografias,
          indiceInicial: indice,
          onGuardar: _guardarFotografiaEnGaleria,
          onEliminar: _eliminarFotografia,
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // CONTROLES DEL PANEL
  // ---------------------------------------------------------

  void _alternarPanel() {
    setState(() {
      _panelExpandido = !_panelExpandido;
    });
  }

  void _gestionarDeslizamientoVertical(
    DragEndDetails details,
  ) {
    final velocidad = details.primaryVelocity ?? 0;

    if (velocidad < -100 && !_panelExpandido) {
      _alternarPanel();
    } else if (velocidad > 100 && _panelExpandido) {
      _alternarPanel();
    }
  }

  // ---------------------------------------------------------
  // MAPA DE UBICACIÓN - OPENSTREETMAP
  // ---------------------------------------------------------

  Widget _construirMapaPreview({
    required double scale,
  }) {
    final settings = _watermarkSettings;
    final location = _ubicacionActual;

    if (!settings.showMap ||
        location == null ||
        _mapTileError) {
      return const SizedBox.shrink();
    }

    final mapSize = settings.mapSize * scale;
    final margin = settings.margin * scale;

    final position = settings.mapPosition;

    return Positioned(
      left: position.endsWith('Left') ? margin : null,
      right: position.endsWith('Right') ? margin : null,
      top: position.startsWith('top') ? margin : null,
      bottom: position.startsWith('bottom') ? margin : null,
      child: IgnorePointer(
        child: Opacity(
          opacity: settings.mapOpacity.clamp(0.0, 1.0),
          child: RepaintBoundary(
          key: _mapBoundaryKey,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8 * scale),
            child: SizedBox(
              width: mapSize,
              height: mapSize,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FlutterMap(
                    key: ValueKey(
                      '${location.latitude}_${location.longitude}',
                    ),
                    options: MapOptions(
                      initialCenter: LatLng(
                        location.latitude,
                        location.longitude,
                      ),
                      initialZoom: 17,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName:
                            'com.example.app_evidencias',
                        errorTileCallback: (tile, error, stackTrace) {
                          if (!mounted || _mapTileError) return;

                          setState(() {
                            _mapTileError = true;
                          });
                        },
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: LatLng(
                              location.latitude,
                              location.longitude,
                            ),
                            width: 24,
                            height: 24,
                            child: const Icon(
                              Icons.location_pin,
                              color: Colors.red,
                              size: 24,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  // Atribución obligatoria de OpenStreetMap.
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 1,
                      ),
                      color: Colors.white.withValues(alpha: 0.85),
                      child: const Text(
                        '© OpenStreetMap contributors',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 7,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }

  // ---------------------------------------------------------
  // CAPTURA DEL MAPA PARA LA FOTOGRAFÍA
  // ---------------------------------------------------------

  Future<Uint8List?> _capturarMapaPreview() async {
    if (!_watermarkSettings.showMap ||
        _ubicacionActual == null ||
        _mapTileError) {
      return null;
    }

    ui.Image? image;

    try {
      // Esperar a que Flutter termine de dibujar el mapa.
      await WidgetsBinding.instance.endOfFrame;

      // Dar tiempo a que se carguen las teselas visibles.
      await Future.delayed(
        const Duration(milliseconds: 900),
      );

      if (!mounted || _mapTileError) {
        return null;
      }

      final boundaryContext = _mapBoundaryKey.currentContext;

      final renderObject =
          boundaryContext?.findRenderObject();

      if (renderObject is! RenderRepaintBoundary ||
          renderObject.size.isEmpty) {
        return null;
      }

      final anchoMapaPreview = renderObject.size.width;

      if (anchoMapaPreview <= 0) {
        return null;
      }

      // Convertir el mapa de la vista previa al tamaño
      // configurado para la fotografía final.
      final pixelRatio = (
        _watermarkSettings.mapSize / anchoMapaPreview
      ).clamp(0.1, 8.0).toDouble();

      image = await renderObject.toImage(
        pixelRatio: pixelRatio,
      ).timeout(
        const Duration(seconds: 3),
      );

      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );

      return byteData?.buffer.asUint8List();
    } catch (_) {
      // Si falla el mapa, no se interrumpe la fotografía.
      return null;
    } finally {
      image?.dispose();
    }
  }

  // ---------------------------------------------------------
  // VISTA PREVIA DE MARCA DE AGUA
  // ---------------------------------------------------------

  Widget _construirMarcaAguaPreview({
    required double scale,
  }) {
    final settings = _watermarkSettings;
    final lines = _obtenerLineasPreview();

    final tieneLogo = settings.showLogo &&
        settings.logoPath != null &&
        File(settings.logoPath!).existsSync();

    if (lines.isEmpty && !tieneLogo) {
      return const SizedBox.shrink();
    }

    final alignment = switch (settings.position) {
      'topLeft' => Alignment.topLeft,
      'topRight' => Alignment.topRight,
      'bottomLeft' => Alignment.bottomLeft,
      'bottomRight' => Alignment.bottomRight,
      _ => Alignment.bottomRight,
    };

    final textAlignment = switch (settings.textAlignment) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      _ => TextAlign.left,
    };

    final previewFontSize = (settings.fontSize * scale)
        .clamp(1.0, 100.0)
        .toDouble();

    final previewMargin = settings.margin * scale;
    final previewPadding = settings.backgroundPadding * scale;
    final previewLogoSize = settings.logoSize * scale;
    final previewRadius = settings.backgroundRadius * scale;

    final textStyle = TextStyle(
      color: Color(settings.colorValue),
      fontSize: previewFontSize,
      fontFamily: settings.fontFamily,
      fontWeight:
          settings.bold ? FontWeight.bold : FontWeight.normal,
      fontStyle:
          settings.italic ? FontStyle.italic : FontStyle.normal,
      height: settings.lineSpacing,
      shadows: settings.textShadow
          ? const [
              Shadow(
                color: Colors.black87,
                offset: Offset(2, 2),
                blurRadius: 3,
              ),
            ]
          : null,
    );

    return Positioned.fill(
      child: IgnorePointer(
        child: Align(
          alignment: alignment,
          child: Padding(
            padding: EdgeInsets.all(previewMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment:
                  settings.textAlignment == 'center'
                      ? CrossAxisAlignment.center
                      : settings.textAlignment == 'right'
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
              children: [
                if (tieneLogo)
                  Opacity(
                    opacity:
                        settings.logoOpacity.clamp(0.0, 1.0),
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: 8 * scale,
                      ),
                      child: Image.file(
                        File(settings.logoPath!),
                        width: previewLogoSize,
                        fit: BoxFit.contain,
                        errorBuilder:
                            (context, error, stackTrace) {
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                  ),

                if (lines.isNotEmpty)
                  Container(
                    padding: EdgeInsets.all(previewPadding),
                    decoration: BoxDecoration(
                      color: Color(
                        settings.backgroundColorValue,
                      ).withValues(
                        alpha: settings.backgroundOpacity
                            .clamp(0.0, 1.0),
                      ),
                      borderRadius: BorderRadius.circular(
                        previewRadius,
                      ),
                    ),
                    child: Text(
                      lines.join('\n'),
                      textAlign: textAlignment,
                      style: textStyle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // LIBERACIÓN DE RECURSOS
  // ---------------------------------------------------------

  @override
  void dispose() {
    _relojTimer?.cancel();
    _temporizadorControlZoom?.cancel();

    _controller?.dispose();

    _suscripcionBrujula?.cancel();
    _suscripcionUbicacion?.cancel();

    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
    );

    super.dispose();
  }

  // ---------------------------------------------------------
  // INTERFAZ PRINCIPAL
  // ---------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isLandscape =
              constraints.maxWidth > constraints.maxHeight;

          if (isLandscape) {
            return Row(
              children: [
                // CÁMARA: ocupa todo el espacio disponible.
                Expanded(
                  child: _construirVistaCamara(),
                ),

                // CONTROLES: columna lateral derecha.
                _construirControlesCamaraHorizontal(),
              ],
            );
          }

          // DISTRIBUCIÓN VERTICAL ORIGINAL.
          return Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _construirVistaCamara(),

                    if (!_inicializando && _error == null)
                      Positioned(
                        top: 12,
                        left: 20,
                        right: 20,
                        child: SafeArea(
                          bottom: false,
                          child: Row(
                            children: [
                              _botonSuperior(
                                icono: Icons.arrow_back,
                                onTap: _confirmarSalida,
                              ),
                              const Spacer(),
                              _botonSuperior(
                                icono: _modoFlash == FlashMode.off
                                    ? Icons.flash_off
                                    : _modoFlash == FlashMode.auto
                                        ? Icons.flash_auto
                                        : Icons.flash_on,
                                onTap: _cambiarFlash,
                              ),
                              const SizedBox(width: 10),
                              _botonSuperior(
                                icono: Icons.flip_camera_android,
                                onTap: _cambiarCamara,
                              ),
                              const SizedBox(width: 10),
                              _botonSuperior(
                                icono: Icons.tune,
                                onTap: _abrirConfiguracionMarcaAgua,
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${_fotografias.length} fotografías',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              if (!_inicializando && _error == null)
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragEnd: _gestionarDeslizamientoVertical,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragEnd: _gestionarDeslizamientoVertical,
                    child: _construirControlesCamara(),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------
  // BOTONES SUPERIORES
  // ---------------------------------------------------------

  Widget _botonSuperior({
    required IconData icono,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            icono,
            color: Colors.white,
            size: 22,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // VISTA DE CÁMARA
  // ---------------------------------------------------------

  Widget _construirVistaCamara() {
    if (_inicializando) {
      return const Center(
        child: CircularProgressIndicator(
          color: Colors.white,
        ),
      );
    }

    if (_error != null || _controller == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.camera_alt_outlined,
                size: 56,
                color: Colors.white70,
              ),
              const SizedBox(height: 16),
              const Text(
                'No se pudo iniciar la cámara',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                _error ?? 'La cámara no está disponible.',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _inicializando = true;
                    _error = null;
                  });

                  _inicializarCamara();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final previewSize = controller.value.previewSize;

        if (previewSize == null) {
          return const Center(
            child: CircularProgressIndicator(
              color: Colors.white,
            ),
          );
        }

        // Adaptar las dimensiones reales a la orientación.
        final isLandscape =
            constraints.maxWidth > constraints.maxHeight;

        final cameraWidth = isLandscape
            ? previewSize.width
            : previewSize.height;

        final cameraHeight = isLandscape
            ? previewSize.height
            : previewSize.width;

        // Calcular la escala necesaria para cubrir el espacio.
        final scaleX = constraints.maxWidth / cameraWidth;
        final scaleY = constraints.maxHeight / cameraHeight;

        final previewScale = (scaleX > scaleY ? scaleX : scaleY)
            .clamp(0.25, 1.0)
            .toDouble();

        return SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // -------------------------------------------------
              // VISTA DE CÁMARA CON ZOOM
              // -------------------------------------------------

              ClipRect(
                child: Container(
                  color: Colors.black,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,

                    onScaleStart: (details) {
                      _zoomInicioGesto = _zoomActual;

                      if (details.pointerCount >= 2) {
                        _mostrarZoomTemporalmente();
                      }
                    },

                    onScaleUpdate: (details) {
                      if (details.pointerCount < 2) return;

                      // Sensibilidad más natural para el gesto de pellizco.
                      final factorSuavizado = math.pow(
                        details.scale,
                        0.65,
                      ).toDouble();

                      final nuevoZoom = _zoomInicioGesto * factorSuavizado;

                      _actualizarZoom(nuevoZoom);
                    },

                    child: FittedBox(
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: cameraWidth,
                        height: cameraHeight,
                        child: CameraPreview(controller),
                      ),
                    ),
                  ),
                ),
              ),

              // -------------------------------------------------
              // MAPA DE UBICACIÓN
              // -------------------------------------------------

              _construirMapaPreview(
                scale: previewScale,
              ),

              // -------------------------------------------------
              // MARCA DE AGUA
              // -------------------------------------------------

              _construirMarcaAguaPreview(
                scale: previewScale,
              ),

              // -------------------------------------------------
              // CONTROL VISUAL DEL ZOOM
              // -------------------------------------------------

              if (_zoomMaximo > _zoomMinimo)
                Positioned(
                  bottom: 18,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: IgnorePointer(
                      ignoring: !_mostrarControlZoom,
                      child: AnimatedOpacity(
                        opacity: _mostrarControlZoom ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        child: Container(
                          width: 220,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(
                              alpha: 0.65,
                            ),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.zoom_out,
                                color: Colors.white,
                                size: 20,
                              ),

                              Expanded(
                                child: Slider(
                                  min: _zoomMinimo,
                                  max: _zoomMaximo,
                                  value: _zoomActual.clamp(
                                    _zoomMinimo,
                                    _zoomMaximo,
                                  ).toDouble(),
                                  onChanged: _actualizarZoom,
                                ),
                              ),

                              const Icon(
                                Icons.zoom_in,
                                color: Colors.white,
                                size: 20,
                              ),

                              const SizedBox(width: 4),

                              Text(
                                '${_zoomActual.toStringAsFixed(1)}x',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------
  // CONTROLES INFERIORES
  // ---------------------------------------------------------

  Widget _construirControlesCamara() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      padding: EdgeInsets.fromLTRB(
        24,
        10,
        24,
        MediaQuery.of(context).padding.bottom + 28,
      ),
      decoration: const BoxDecoration(
        color: Colors.black,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: _alternarPanel,
            child: Padding(
              padding: const EdgeInsets.only(
                top: 4,
                bottom: 12,
              ),
              child: Icon(
                _panelExpandido
                    ? Icons.keyboard_arrow_down
                    : Icons.keyboard_arrow_up,
                color: Colors.white,
                size: 28,
              ),
            ),
          ),

          if (_panelExpandido &&
              _fotografias.isNotEmpty) ...[
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _fotografias.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final fotografia = _fotografias[index];

                  return SizedBox(
                    width: 76,
                    height: 76,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: GestureDetector(
                            onTap: () => _abrirFotografia(index),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(
                                File(fotografia.path),
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),

                        Positioned(
                          top: -5,
                          right: -5,
                          child: GestureDetector(
                            onTap: _enviandoFotografias
                                ? null
                                : () => _eliminarFotografia(index),
                            child: Container(
                              width: 23,
                              height: 23,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(
                                  alpha: 0.75,
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1,
                                ),
                              ),
                              child: const Icon(
                                Icons.close,
                                color: Colors.white,
                                size: 15,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 20),
          ],

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: _fotografias.isNotEmpty
                    ? () => _abrirFotografia(
                          _fotografias.length - 1,
                        )
                    : null,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(
                      alpha: 0.18,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.white54,
                    ),
                  ),
                  child: _fotografias.isNotEmpty
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.file(
                            File(_fotografias.last.path),
                            fit: BoxFit.cover,
                          ),
                        )
                      : const Icon(
                          Icons.photo_library_outlined,
                          color: Colors.white,
                          size: 25,
                        ),
                ),
              ),

              GestureDetector(
                onTap: _capturando ? null : _tomarFotografia,
                child: Container(
                  width: 76,
                  height: 76,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(
                      alpha: 0.25,
                    ),
                    border: Border.all(
                      color: Colors.white,
                      width: 3,
                    ),
                  ),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                    child: Center(
                      child: _capturando
                          ? const SizedBox(
                              width: 25,
                              height: 25,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.primaryColor,
                              ),
                            )
                          : const Icon(
                              Icons.camera_alt,
                              size: 30,
                              color: AppTheme.primaryColor,
                            ),
                    ),
                  ),
                ),
              ),

              GestureDetector(
                onTap: _fotografias.isNotEmpty &&
                        !_capturando &&
                        !_enviandoFotografias
                    ? _guardarTodasLasFotografias
                    : null,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(
                      alpha: _fotografias.isNotEmpty ? 0.18 : 0.08,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _fotografias.isNotEmpty
                          ? Colors.white54
                          : Colors.white24,
                    ),
                  ),
                  child: Icon(
                    Icons.download_for_offline_outlined,
                    color: _fotografias.isNotEmpty
                        ? Colors.white
                        : Colors.white38,
                    size: 25,
                  ),
                ),
              ),
            ],
          ),

          // BOTÓN PARA ENVIAR FOTOGRAFÍAS AL SISTEMA WEB
          if (_puedeEnviarFotografias &&
              _fotografiasPendientes > 0) ...[
            const SizedBox(height: 16),

            if (_tituloItem != null)
              Text(
                'Ítem: $_tituloItem',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                ),
              ),

            const SizedBox(height: 8),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _enviandoFotografias
                    ? null
                    : _enviarFotografias,
                icon: _enviandoFotografias
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cloud_upload_outlined),
                label: Text(
                  _enviandoFotografias
                      ? 'Enviando $_progresoEnvio/$_totalEnvio'
                      : 'Enviar $_fotografiasPendientes fotografías',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _construirControlesCamaraHorizontal() {
    return Container(
      width: 104,
      color: Colors.black,
      padding: const EdgeInsets.symmetric(
        vertical: 10,
        horizontal: 8,
      ),
      child: SafeArea(
        left: false,
        top: true,
        bottom: true,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            // VOLVER
            _botonSuperior(
              icono: Icons.arrow_back,
              onTap: _confirmarSalida,
            ),

            // FLASH
            _botonSuperior(
              icono: _modoFlash == FlashMode.off
                  ? Icons.flash_off
                  : _modoFlash == FlashMode.auto
                      ? Icons.flash_auto
                      : Icons.flash_on,
              onTap: _cambiarFlash,
            ),

            // CAMBIAR CÁMARA
            _botonSuperior(
              icono: Icons.flip_camera_android,
              onTap: _cambiarCamara,
            ),

            // CONFIGURACIÓN
            _botonSuperior(
              icono: Icons.tune,
              onTap: _abrirConfiguracionMarcaAgua,
            ),

            // CONTADOR DE FOTOGRAFÍAS
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${_fotografias.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

            // CAPTURAR FOTOGRAFÍA
            GestureDetector(
              onTap: _capturando ? null : _tomarFotografia,
              child: Container(
                width: 68,
                height: 68,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.25),
                  border: Border.all(
                    color: Colors.white,
                    width: 3,
                  ),
                ),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                  child: Center(
                    child: _capturando
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.primaryColor,
                            ),
                          )
                        : const Icon(
                            Icons.camera_alt,
                            size: 27,
                            color: AppTheme.primaryColor,
                          ),
                  ),
                ),
              ),
            ),

            // ENVIAR FOTOGRAFÍAS AL SISTEMA WEB
            if (_puedeEnviarFotografias &&
                _fotografiasPendientes > 0)
              Tooltip(
                message: _enviandoFotografias
                    ? 'Enviando $_progresoEnvio/$_totalEnvio'
                    : 'Enviar fotografías',
                child: IconButton(
                  onPressed: _enviandoFotografias
                      ? null
                      : _enviarFotografias,
                  icon: _enviandoFotografias
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.cloud_upload_outlined,
                          color: Colors.white,
                          size: 30,
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================
// PANTALLA DE VISTA PREVIA DE FOTOGRAFÍAS
// =============================================================

class PhotoPreviewScreen extends StatefulWidget {
  final List<XFile> fotografias;
  final int indiceInicial;
  final Future<void> Function(XFile) onGuardar;
  final Future<void> Function(int) onEliminar;

  const PhotoPreviewScreen({
    super.key,
    required this.fotografias,
    required this.indiceInicial,
    required this.onGuardar,
    required this.onEliminar,
  });

  @override
  State<PhotoPreviewScreen> createState() =>
      _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState
    extends State<PhotoPreviewScreen> {
  late int _indiceActual;

  late PageController _pageController;

  @override
  void initState() {
    super.initState();

    _indiceActual = widget.indiceInicial;

    _pageController = PageController(
      initialPage: _indiceActual,
    );
  }

  Future<void> _eliminarActual() async {
    if (widget.fotografias.isEmpty) {
      Navigator.of(context).pop();
      return;
    }

    await widget.onEliminar(_indiceActual);

    if (!mounted) {
      return;
    }

    if (widget.fotografias.isEmpty) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      if (_indiceActual >= widget.fotografias.length) {
        _indiceActual = widget.fotografias.length - 1;
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(_indiceActual);
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          'Fotografía ${_indiceActual + 1} de ${widget.fotografias.length}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
          ),
        ),
        actions: [
          IconButton(
            onPressed: () {
              if (widget.fotografias.isNotEmpty) {
                widget.onGuardar(
                  widget.fotografias[_indiceActual],
                );
              }
            },
            icon: const Icon(
              Icons.download,
              color: Colors.white,
            ),
            tooltip: 'Guardar en galería',
          ),
          IconButton(
            onPressed: _eliminarActual,
            icon: const Icon(
              Icons.delete_outline,
              color: Colors.white,
            ),
            tooltip: 'Eliminar fotografía',
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.fotografias.length,
        onPageChanged: (indice) {
          setState(() {
            _indiceActual = indice;
          });
        },
        itemBuilder: (context, indice) {
          final fotografia =
              widget.fotografias[indice];

          return LayoutBuilder(
            builder: (context, constraints) {
              return InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: SizedBox(
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  child: Image.file(
                    File(fotografia.path),
                    key: ValueKey(fotografia.path),
                    fit: BoxFit.contain,
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                  ),
                ),
              );
            },
          );
        },
      ),
      bottomNavigationBar: Container(
        color: Colors.black,
        padding: const EdgeInsets.all(16),
        child: SafeArea(
          child: Text(
            'Desliza hacia los lados para cambiar de fotografía.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}
