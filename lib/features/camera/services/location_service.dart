
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

class LocationData {
  final double latitude;
  final double longitude;
  final double altitude;
  final double accuracy;
  final double speed;
  final String address;

  // Campos anteriores: se conservan por compatibilidad.
  final String street;
  final String sector;
  final String district;

  // Componentes individuales de la dirección.
  final String streetName;
  final String streetNumber;
  final String locality;
  final String subLocality;
  final String province;
  final String region;
  final String postalCode;
  final String country;
  final String countryCode;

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
    this.streetName = '',
    this.streetNumber = '',
    this.locality = '',
    this.subLocality = '',
    this.province = '',
    this.region = '',
    this.postalCode = '',
    this.country = '',
    this.countryCode = '',
  });


  String formatAddress(String format) {
    String clean(String value) => value.trim();

    String joinParts(
      List<String> parts, {
      String separator = ', ',
    }) {
      final result = <String>[];

      for (final part in parts) {
        final value = clean(part);

        if (value.isEmpty) continue;

        if (result.any(
          (existing) => existing.toLowerCase() == value.toLowerCase(),
        )) {
          continue;
        }

        result.add(value);
      }

      return result.join(separator);
    }

    final number = clean(streetNumber);
    final name = clean(streetName);
    final streetWithNumber = joinParts(
      [number, name],
      separator: ' ',
    );

    final streetWithNumberAfter = joinParts(
      [name, number],
      separator: ' ',
    );

    final localityValue = clean(locality);
    final subLocalityValue = clean(subLocality);
    final provinceValue = clean(province);
    final regionValue = clean(region);
    final postalValue = clean(postalCode);
    final countryValue = clean(country);

    switch (format) {
      case 'none':
        return '';

      case 'country':
        return countryValue;

      case 'province':
        return provinceValue.isNotEmpty
            ? provinceValue
            : regionValue;

      case 'city':
        return regionValue.isNotEmpty
            ? regionValue
            : localityValue;

      case 'district':
        return localityValue.isNotEmpty
            ? localityValue
            : subLocalityValue;

      case 'locality':
        return subLocalityValue.isNotEmpty
            ? subLocalityValue
            : localityValue;

      case 'street':
        return name;

      case 'street_number_name':
        return streetWithNumber;

      case 'street_number':
        return number;

      case 'street_locality':
        return joinParts(
          [name, subLocalityValue],
          separator: '\n',
        );

      case 'full_compact':
        return joinParts([
          streetWithNumberAfter,
          joinParts([localityValue, postalValue]),
          countryValue,
        ]);

      case 'street_district_city_postal':
        return joinParts([
          streetWithNumber,
          joinParts([localityValue, regionValue, postalValue]),
        ], separator: '\n');

      case 'street_district_city_postal_no_number':
        return joinParts([
          name,
          joinParts([localityValue, regionValue, postalValue]),
        ], separator: '\n');

      case 'district_city_postal_country':
        return joinParts([
          joinParts([localityValue, regionValue, postalValue]),
          countryValue,
        ], separator: '\n');

      case 'street_district':
        return joinParts([
          streetWithNumber,
          localityValue,
        ], separator: '\n');

      case 'street_locality_district_province':
      case 'full':
        return joinParts([
          streetWithNumber,
          subLocalityValue,
          localityValue,
          provinceValue,
        ], separator: '\n');

      // Compatibilidad con la opción anterior "short".
      case 'short':
        return joinParts([
          name,
          subLocalityValue.isNotEmpty
              ? subLocalityValue
              : localityValue,
        ], separator: '\n');

      default:
        return joinParts([
          streetWithNumber,
          subLocalityValue,
          localityValue,
          provinceValue,
        ], separator: '\n');
    }
  }
}

class LocationService {
  final Geocoding _geocoding = Geocoding();

  // Última posición utilizada para actualizar la dirección.
  Position? _ultimaPosicionGeocodificada;

  // Dirección conservada entre actualizaciones GPS.
  String _ultimaDireccion = 'Dirección no disponible';

  // Campos anteriores.
  String _ultimaCalle = '';
  String _ultimoSector = '';
  String _ultimoDistrito = '';

  // Componentes individuales de la última dirección.
  String _ultimoNombreCalle = '';
  String _ultimoNumeroCalle = '';
  String _ultimaLocalidad = '';
  String _ultimaSubLocalidad = '';
  String _ultimaProvincia = '';
  String _ultimaRegion = '';
  String _ultimoCodigoPostal = '';
  String _ultimoPais = '';
  String _ultimoCodigoPais = '';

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

      // Nombre de la calle.
      var streetName = clean(place.thoroughfare);

      if (streetName.isEmpty) {
        streetName = clean(place.street);
      }

      // Número del inmueble.
      final streetNumber = clean(place.subThoroughfare);

      // Mantener el formato anterior para no afectar
      // temporalmente al compositor actual.
      var street = clean(place.street);

      if (street.isEmpty) {
        street = streetName;
      }

      if (streetNumber.isNotEmpty &&
          !street.contains(streetNumber)) {
        street = '$street $streetNumber'.trim();
      }

      // Componentes geográficos originales.
      final subLocality = clean(place.subLocality);
      final locality = clean(place.locality);
      final subAdministrativeArea =
          clean(place.subAdministrativeArea);
      final administrativeArea =
          clean(place.administrativeArea);

      final postalCode = clean(place.postalCode);
      final country = clean(place.country);
      final countryCode = clean(place.isoCountryCode);

      // Compatibilidad con los campos anteriores.
      final sector = subLocality;

      var district = locality;

      if (district.isEmpty) {
        district = subAdministrativeArea;
      }

      if (district.isEmpty) {
        district = administrativeArea;
      }

      final parts = <String>[
        street,
        sector,
        district,
        administrativeArea,
        country,
      ].where((part) => part.isNotEmpty).toList();

      if (parts.isNotEmpty) {
        _ultimaDireccion = parts.join(', ');

        // Campos anteriores.
        _ultimaCalle = street;
        _ultimoSector = sector;
        _ultimoDistrito = district;

        // Campos individuales.
        _ultimoNombreCalle = streetName;
        _ultimoNumeroCalle = streetNumber;
        _ultimaLocalidad = locality;
        _ultimaSubLocalidad = subLocality;
        _ultimaProvincia = subAdministrativeArea;
        _ultimaRegion = administrativeArea;
        _ultimoCodigoPostal = postalCode;
        _ultimoPais = country;
        _ultimoCodigoPais = countryCode;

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

      // Campos anteriores.
      street: _ultimaCalle,
      sector: _ultimoSector,
      district: _ultimoDistrito,

      // Componentes individuales.
      streetName: _ultimoNombreCalle,
      streetNumber: _ultimoNumeroCalle,
      locality: _ultimaLocalidad,
      subLocality: _ultimaSubLocalidad,
      province: _ultimaProvincia,
      region: _ultimaRegion,
      postalCode: _ultimoCodigoPostal,
      country: _ultimoPais,
      countryCode: _ultimoCodigoPais,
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
