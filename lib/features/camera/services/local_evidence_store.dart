import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalEvidenceRecord {
  final String path;
  final int? asignacionId;
  final int? itemId;
  final String? tituloItem;
  final bool enviada;
  final int capturedAt;

  const LocalEvidenceRecord({
    required this.path,
    required this.asignacionId,
    required this.itemId,
    required this.tituloItem,
    required this.enviada,
    required this.capturedAt,
  });

  bool get tieneDestino =>
      asignacionId != null && itemId != null;

  LocalEvidenceRecord copyWith({
    bool? enviada,
  }) {
    return LocalEvidenceRecord(
      path: path,
      asignacionId: asignacionId,
      itemId: itemId,
      tituloItem: tituloItem,
      enviada: enviada ?? this.enviada,
      capturedAt: capturedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'asignacion_id': asignacionId,
        'item_id': itemId,
        'titulo_item': tituloItem,
        'enviada': enviada,
        'captured_at': capturedAt,
      };

  factory LocalEvidenceRecord.fromJson(
    Map<String, dynamic> json,
  ) {
    return LocalEvidenceRecord(
      path: json['path'] as String,
      asignacionId: json['asignacion_id'] is int
          ? json['asignacion_id'] as int
          : int.tryParse('${json['asignacion_id']}'),
      itemId: json['item_id'] is int
          ? json['item_id'] as int
          : int.tryParse('${json['item_id']}'),
      tituloItem: json['titulo_item'] as String?,
      enviada: json['enviada'] == true,
      capturedAt: json['captured_at'] is int
          ? json['captured_at'] as int
          : 0,
    );
  }
}

class LocalEvidenceStore {
  static const String _storageKey = 'local_evidence_records_v1';

  Future<List<LocalEvidenceRecord>> load() async {
    final preferences = await SharedPreferences.getInstance();

    final records = <LocalEvidenceRecord>[];

    final storedData = preferences.getString(_storageKey);

    if (storedData != null && storedData.isNotEmpty) {
      try {
        final decoded = jsonDecode(storedData);

        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map) continue;

            try {
              final record = LocalEvidenceRecord.fromJson(
                Map<String, dynamic>.from(item),
              );

              if (await File(record.path).exists()) {
                records.add(record);
              }
            } catch (_) {
              // Se omite únicamente el registro inválido.
            }
          }
        }
      } catch (_) {
        // Se recuperarán como no asignadas las imágenes
        // que todavía existan en el directorio local.
      }
    }

    final knownPaths = records.map((record) => record.path).toSet();

    final documentsDirectory =
        await getApplicationDocumentsDirectory();

    final photosDirectory = Directory(
      '${documentsDirectory.path}/evidencias',
    );

    if (await photosDirectory.exists()) {
      final files = await photosDirectory
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();

      for (final file in files) {
        final fileName = file.uri.pathSegments.last;

        if (!fileName.startsWith('evidencia_') ||
            !fileName.toLowerCase().endsWith('.jpg') ||
            knownPaths.contains(file.path)) {
          continue;
        }

        final timestampText = fileName
            .replaceFirst('evidencia_', '')
            .replaceFirst('.jpg', '');

        records.add(
          LocalEvidenceRecord(
            path: file.path,
            asignacionId: null,
            itemId: null,
            tituloItem: null,
            enviada: false,
            capturedAt: int.tryParse(timestampText) ??
                DateTime.now().microsecondsSinceEpoch,
          ),
        );
      }
    }

    records.sort(
      (a, b) => a.capturedAt.compareTo(b.capturedAt),
    );

    await save(records);

    return records;
  }

  Future<void> save(
    List<LocalEvidenceRecord> records,
  ) async {
    final preferences = await SharedPreferences.getInstance();

    final encoded = jsonEncode(
      records.map((record) => record.toJson()).toList(),
    );

    final saved = await preferences.setString(
      _storageKey,
      encoded,
    );

    if (!saved) {
      throw Exception(
        'No se pudo guardar el registro local de fotografías.',
      );
    }
  }
}
