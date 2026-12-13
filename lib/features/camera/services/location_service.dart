
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

class LocationData {
  final double latitude;
  final double longitude;
  final double altitude;
  final double accuracy;
  final double speed;
  final String address;

  final String street;
  final String sector;
  final String district;

  const LocationData({
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.accuracy,
    required this.speed,
    required this.address,
    this.street = '',
    this.sector = '',
    this.district = '',
  });
}

class LocationService {
  final Geocoding _geocoding = Geocoding();

  // Última posición utilizada para actualizar la dirección.
  Position? _ultimaPosicionGeocodificada;

  // Dirección conservada entre actualizaciones GPS.
  String _ultimaDireccion = 'Dirección no disponible';
  String _ultimaCalle = '';
  String _ultimoSector = '';
  String _ultimoDistrito = '';

  Future<void> _verificarPermisosUbicacion() async {
    final serviceEnabled =
        await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      throw Exception(
        'El servicio de ubicación está desactivado.',
      );
    }

    LocationPermission permission =
        await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception(
        'No se concedió el permiso de ubicación.',
      );
    }
  }

  Future<void> _actualizarDireccion(Position position) async {
    try {
      final placemarks =
          await _geocoding.placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (placemarks.isEmpty) return;

      final place = placemarks.first;

      String clean(String? value) {
        return value?.trim() ?? '';
      }

      var street = clean(place.street);

      if (street.isEmpty) {
        street = clean(place.thoroughfare);
      }

      final streetNumber = clean(place.subThoroughfare);

      if (streetNumber.isNotEmpty &&
          !street.contains(streetNumber)) {
        street = '$street $streetNumber'.trim();
      }

      final sector = clean(place.subLocality);

      var district = clean(place.locality);

      if (district.isEmpty) {
        district = clean(place.subAdministrativeArea);
      }

      if (district.isEmpty) {
        district = clean(place.administrativeArea);
      }

      final parts = <String>[
        street,
        sector,
        district,
        clean(place.administrativeArea),
        clean(place.country),
      ].where((part) => part.isNotEmpty).toList();

      if (parts.isNotEmpty) {
        _ultimaDireccion = parts.join(', ');
        _ultimaCalle = street;
        _ultimoSector = sector;
        _ultimoDistrito = district;
        _ultimaPosicionGeocodificada = position;
      }
    } catch (_) {
      // Se conserva la última dirección válida.
    }
  }

  Future<LocationData> _convertirPosicion(
    Position position, {
    bool actualizarDireccion = false,
  }) async {
    if (actualizarDireccion) {
      await _actualizarDireccion(position);
    }

    return LocationData(
      latitude: position.latitude,
      longitude: position.longitude,
      altitude: position.altitude,
      accuracy: position.accuracy,
      speed: position.speed,
      address: _ultimaDireccion,
      street: _ultimaCalle,
      sector: _ultimoSector,
      district: _ultimoDistrito,
    );
  }

  // Obtiene una ubicación puntual y actualiza la dirección.
  Future<LocationData> getCurrentLocation({
    bool actualizarDireccion = true,
  }) async {
    await _verificarPermisosUbicacion();

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: Duration(seconds: 20),
      ),
    );

    return _convertirPosicion(
      position,
      actualizarDireccion: actualizarDireccion,
    );
  }

  // Seguimiento continuo de coordenadas GPS.
  Future<Stream<LocationData>> getLocationStream() async {
    await _verificarPermisosUbicacion();

    final locationSettings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 1,
      intervalDuration: const Duration(seconds: 2),
    );

    return Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).asyncMap((position) async {
      final ultimaPosicion = _ultimaPosicionGeocodificada;

      final actualizarDireccion =
          ultimaPosicion == null ||
          Geolocator.distanceBetween(
                ultimaPosicion.latitude,
                ultimaPosicion.longitude,
                position.latitude,
                position.longitude,
              ) >=
              30;

      return _convertirPosicion(
        position,
        actualizarDireccion: actualizarDireccion,
      );
    });
  }
}
