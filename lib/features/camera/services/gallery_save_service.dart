import 'dart:io';

import 'package:saver_gallery/saver_gallery.dart';

class GallerySaveService {
  static const String _albumPath = 'AppEvidencias';

  // Evita guardar dos veces la misma fotografía durante la sesión.
  final Set<String> _fotografiasGuardadas = {};

  Future<bool> guardarFotografia(String imagePath) async {
    if (_fotografiasGuardadas.contains(imagePath)) {
      return false;
    }

    final archivo = File(imagePath);

    if (!await archivo.exists()) {
      throw Exception('No se encontró el archivo de fotografía.');
    }

    final nombreArchivo = imagePath.split(Platform.pathSeparator).last;

    final resultado = await SaverGallery.saveFile(
      filePath: imagePath,
      fileName: nombreArchivo,
      albumPath: _albumPath,
      skipIfExists: false,
    );

    if (!resultado.isSuccess) {
      throw Exception(
        resultado.errorMessage ?? 'No se pudo guardar la fotografía.',
      );
    }

    _fotografiasGuardadas.add(imagePath);

    return true;
  }

  Future<int> guardarTodas(List<String> imagePaths) async {
    final fotografiasPendientes = <String>[];

    for (final imagePath in imagePaths) {
      if (_fotografiasGuardadas.contains(imagePath)) {
        continue;
      }

      final archivo = File(imagePath);

      if (await archivo.exists()) {
        fotografiasPendientes.add(imagePath);
      }
    }

    if (fotografiasPendientes.isEmpty) {
      return 0;
    }

    final archivos = fotografiasPendientes.map((imagePath) {
      return SaveFileData(
        filePath: imagePath,
        fileName: imagePath.split(Platform.pathSeparator).last,
        albumPath: _albumPath,
      );
    }).toList();

    final resultado = await SaverGallery.saveFiles(
      archivos,
      skipIfExists: false,
    );

    if (!resultado.isSuccess) {
      throw Exception(
        resultado.errorMessage ?? 'No se pudieron guardar las fotografías.',
      );
    }

    _fotografiasGuardadas.addAll(fotografiasPendientes);

    return fotografiasPendientes.length;
  }
}
