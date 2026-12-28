import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:safe_watch/core/config/env_config.dart';

/// Informações de um arquivo de backup encontrado no Google Drive (`appDataFolder`).
class DriveBackupMetadata {
  const DriveBackupMetadata({
    required this.fileId,
    this.modifiedTime,
    this.sizeBytes = 0,
  });

  final String fileId;
  final DateTime? modifiedTime;
  final int sizeBytes;
}

/// Serviço para autenticação Google e sincronização do backup do SafeWatch
/// na pasta privada (`appDataFolder`) do Google Drive de cada usuário.
class GoogleDriveSyncService {
  GoogleDriveSyncService({
    GoogleSignIn? googleSignIn,
    Dio? dio,
  })  : _hasCustomGoogleSignIn = googleSignIn != null,
        _googleSignIn = googleSignIn ??
            GoogleSignIn(
              clientId: (!kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.iOS &&
                      EnvConfig.iosGoogleClientId.isNotEmpty)
                  ? EnvConfig.iosGoogleClientId
                  : null,
              scopes: const [
                'email',
                'https://www.googleapis.com/auth/drive.appdata',
              ],
            ),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
              ),
            );

  static const String backupFileName = 'safewatch_backup.json';

  final bool _hasCustomGoogleSignIn;
  final GoogleSignIn _googleSignIn;
  final Dio _dio;

  bool get _isMissingIosClientId =>
      !_hasCustomGoogleSignIn &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      EnvConfig.iosGoogleClientId.isEmpty;

  GoogleSignInAccount? get currentUser => _googleSignIn.currentUser;

  Future<GoogleSignInAccount?> signInSilently() async {
    if (_isMissingIosClientId) return null;
    return _googleSignIn.signInSilently();
  }

  Future<GoogleSignInAccount?> signIn() async {
    if (_isMissingIosClientId) {
      throw StateError('IOS_GOOGLE_CLIENT_ID_MISSING');
    }
    return _googleSignIn.signIn();
  }

  Future<void> signOut() async {
    await _googleSignIn.signOut();
  }

  Future<String?> getAccessToken() async {
    final account = _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
    if (account == null) return null;
    final auth = await account.authentication;
    return auth.accessToken;
  }

  Future<DriveBackupMetadata?> findBackupFile(String accessToken) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name='$backupFileName' and trashed=false",
        'fields': 'files(id,modifiedTime,size)',
        'orderBy': 'modifiedTime desc',
        'pageSize': 5,
      },
      options: Options(
        headers: {'Authorization': 'Bearer $accessToken'},
      ),
    );
    final files = response.data?['files'] as List<dynamic>? ?? const [];
    if (files.isEmpty) return null;
    final first = files.first as Map<String, dynamic>;
    return DriveBackupMetadata(
      fileId: first['id'] as String,
      modifiedTime: first['modifiedTime'] != null
          ? DateTime.tryParse(first['modifiedTime'].toString())
          : null,
      sizeBytes: int.tryParse(first['size']?.toString() ?? '') ?? 0,
    );
  }

  Future<String> downloadBackup(String accessToken, String fileId) async {
    final response = await _dio.get<String>(
      'https://www.googleapis.com/drive/v3/files/$fileId',
      queryParameters: {'alt': 'media'},
      options: Options(
        headers: {'Authorization': 'Bearer $accessToken'},
        responseType: ResponseType.plain,
      ),
    );
    return response.data ?? '';
  }

  Future<DriveBackupMetadata> uploadBackup(
    String accessToken,
    String jsonContent, {
    String? existingFileId,
  }) async {
    final bytes = utf8.encode(jsonContent);

    if (existingFileId != null && existingFileId.isNotEmpty) {
      final response = await _dio.patch<Map<String, dynamic>>(
        'https://www.googleapis.com/upload/drive/v3/files/$existingFileId',
        queryParameters: {
          'uploadType': 'media',
          'fields': 'id,modifiedTime,size',
        },
        data: Stream.fromIterable([bytes]),
        options: Options(
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json; charset=UTF-8',
            'Content-Length': bytes.length,
          },
        ),
      );
      final data = response.data ?? const {};
      return DriveBackupMetadata(
        fileId: (data['id'] ?? existingFileId) as String,
        modifiedTime: data['modifiedTime'] != null
            ? DateTime.tryParse(data['modifiedTime'].toString())
            : DateTime.now().toUtc(),
        sizeBytes: bytes.length,
      );
    }

    const boundary = 'safewatch_drive_boundary_v1';
    final metadataJson = jsonEncode({
      'name': backupFileName,
      'parents': ['appDataFolder'],
    });
    final body = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadataJson\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$jsonContent\r\n'
        '--$boundary--\r\n';
    final bodyBytes = utf8.encode(body);

    final response = await _dio.post<Map<String, dynamic>>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: {
        'uploadType': 'multipart',
        'fields': 'id,modifiedTime,size',
      },
      data: Stream.fromIterable([bodyBytes]),
      options: Options(
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'multipart/related; boundary=$boundary',
          'Content-Length': bodyBytes.length,
        },
      ),
    );
    final data = response.data ?? const {};
    return DriveBackupMetadata(
      fileId: (data['id'] ?? '') as String,
      modifiedTime: data['modifiedTime'] != null
          ? DateTime.tryParse(data['modifiedTime'].toString())
          : DateTime.now().toUtc(),
      sizeBytes: bytes.length,
    );
  }
}
