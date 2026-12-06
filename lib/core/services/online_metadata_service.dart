import 'dart:convert';
import 'dart:io';
import 'package:canto_sync/core/utils/logger.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'online_metadata_service.g.dart';

@Riverpod(keepAlive: true)
OnlineMetadataService onlineMetadataService(Ref ref) {
  return OnlineMetadataService();
}

class OnlineBookResult {
  const OnlineBookResult({
    required this.title,
    this.author,
    this.coverUrl,
    this.firstPublishYear,
  });

  final String title;
  final String? author;
  final String? coverUrl;
  final int? firstPublishYear;
}

class OnlineMetadataService {
  Future<List<OnlineBookResult>> searchBooks(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    try {
      final uri = Uri.https('openlibrary.org', '/search.json', {
        'q': trimmed,
        'limit': '8',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        logger.w('OpenLibrary search returned HTTP ${response.statusCode}');
        return const [];
      }
      return parseOpenLibrarySearchResponse(response.body);
    } catch (e, stack) {
      logger.w('Online metadata search failed', error: e, stackTrace: stack);
      return const [];
    }
  }

  Future<String?> downloadCoverToCache(String coverUrl) async {
    try {
      final response = await http
          .get(Uri.parse(coverUrl))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }

      final appDir = await getApplicationDocumentsDirectory();
      final coversDir = Directory(p.join(appDir.path, 'canto_sync', 'covers'));
      if (!await coversDir.exists()) {
        await coversDir.create(recursive: true);
      }

      final hash = md5.convert(response.bodyBytes).toString();
      final coverFile = File(p.join(coversDir.path, '$hash.jpg'));
      if (!await coverFile.exists()) {
        await coverFile.writeAsBytes(response.bodyBytes);
      }
      return coverFile.path;
    } catch (e, stack) {
      logger.w('Failed to download cover art', error: e, stackTrace: stack);
      return null;
    }
  }
}

List<OnlineBookResult> parseOpenLibrarySearchResponse(String responseBody) {
  final decoded = json.decode(responseBody);
  if (decoded is! Map<String, dynamic>) return const [];
  final docs = decoded['docs'];
  if (docs is! List) return const [];

  final results = <OnlineBookResult>[];
  for (final item in docs) {
    if (item is! Map<String, dynamic>) continue;
    final title = item['title']?.toString().trim();
    if (title == null || title.isEmpty) continue;

    String? author;
    final authors = item['author_name'];
    if (authors is List && authors.isNotEmpty) {
      author = authors.first?.toString().trim();
    }

    String? coverUrl;
    final coverId = item['cover_i'];
    if (coverId is int) {
      coverUrl = 'https://covers.openlibrary.org/b/id/$coverId-L.jpg';
    }

    final year = (item['first_publish_year'] as num?)?.toInt();

    results.add(
      OnlineBookResult(
        title: title,
        author: author,
        coverUrl: coverUrl,
        firstPublishYear: year,
      ),
    );
  }
  return results;
}
