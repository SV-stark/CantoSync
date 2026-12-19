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

enum MetadataSource {
  audible('Audible'),
  itunes('iTunes / Apple Books'),
  openLibrary('Open Library');

  const MetadataSource(this.label);
  final String label;
}

enum AudibleRegion {
  us('com', 'us', 'US'),
  uk('co.uk', 'gb', 'UK'),
  au('com.au', 'au', 'AU'),
  ca('ca', 'ca', 'CA'),
  de('de', 'de', 'DE'),
  fr('fr', 'fr', 'FR'),
  jp('co.jp', 'jp', 'JP');

  const AudibleRegion(this.tld, this.countryCode, this.label);
  final String tld;
  final String countryCode;
  final String label;
}

class OnlineBookResult {
  const OnlineBookResult({
    required this.title,
    this.author,
    this.narrator,
    this.description,
    this.series,
    this.seriesIndex,
    this.coverUrl,
    this.firstPublishYear,
    this.source = MetadataSource.openLibrary,
  });

  final String title;
  final String? author;
  final String? narrator;
  final String? description;
  final String? series;
  final int? seriesIndex;
  final String? coverUrl;
  final int? firstPublishYear;
  final MetadataSource source;
}

class OnlineSearchOutcome {
  const OnlineSearchOutcome({
    required this.results,
    this.errorMessage,
  });

  final List<OnlineBookResult> results;
  final String? errorMessage;
}

class OnlineMetadataService {
  Future<List<OnlineBookResult>> searchBooks(
    String query, {
    MetadataSource source = MetadataSource.audible,
    AudibleRegion region = AudibleRegion.us,
  }) async {
    final outcome = await searchBooksWithStatus(
      query,
      source: source,
      region: region,
    );
    return outcome.results;
  }

  Future<OnlineSearchOutcome> searchBooksWithStatus(
    String query, {
    MetadataSource source = MetadataSource.audible,
    AudibleRegion region = AudibleRegion.us,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const OnlineSearchOutcome(results: []);
    }

    try {
      switch (source) {
        case MetadataSource.audible:
          final uri = Uri.https(
            'api.audible.${region.tld}',
            '/1.0/catalog/products',
            {
              'keywords': trimmed,
              'num_results': '10',
              'products_sort_by': 'Relevance',
              'response_groups':
                  'contributors,media,product_desc,product_attrs,series',
            },
          );
          final response = await http
              .get(uri, headers: {'Accept': 'application/json'})
              .timeout(const Duration(seconds: 12));
          if (response.statusCode != 200) {
            logger.w(
              'Audible (${region.label}) search returned HTTP ${response.statusCode}',
            );
            return OnlineSearchOutcome(
              results: const [],
              errorMessage:
                  'Audible (${region.label}) returned HTTP ${response.statusCode}.',
            );
          }
          return OnlineSearchOutcome(
            results: parseAudibleCatalogResponse(response.body),
          );
        case MetadataSource.itunes:
          final uri = Uri.https('itunes.apple.com', '/search', {
            'term': trimmed,
            'media': 'audiobook',
            'country': region.countryCode,
            'limit': '10',
          });
          final response = await http
              .get(uri, headers: {'Accept': 'application/json'})
              .timeout(const Duration(seconds: 12));
          if (response.statusCode != 200) {
            logger.w(
              'iTunes (${region.label}) search returned HTTP ${response.statusCode}',
            );
            return OnlineSearchOutcome(
              results: const [],
              errorMessage:
                  'iTunes (${region.label}) returned HTTP ${response.statusCode}.',
            );
          }
          return OnlineSearchOutcome(
            results: parseItunesSearchResponse(response.body),
          );
        case MetadataSource.openLibrary:
          final uri = Uri.https('openlibrary.org', '/search.json', {
            'q': trimmed,
            'limit': '8',
          });
          final response = await http
              .get(uri)
              .timeout(const Duration(seconds: 12));
          if (response.statusCode != 200) {
            logger.w(
              'OpenLibrary search returned HTTP ${response.statusCode}',
            );
            return OnlineSearchOutcome(
              results: const [],
              errorMessage:
                  'Open Library returned HTTP ${response.statusCode}.',
            );
          }
          return OnlineSearchOutcome(
            results: parseOpenLibrarySearchResponse(response.body),
          );
      }
    } catch (e, stack) {
      logger.w(
        'Online metadata search failed ($source/${region.label})',
        error: e,
        stackTrace: stack,
      );
      return OnlineSearchOutcome(
        results: const [],
        errorMessage: 'Search failed: $e',
      );
    }
  }

  Future<String?> downloadCoverToCache(String coverUrl) async {
    try {
      final response = await http
          .get(Uri.parse(coverUrl))
          .timeout(const Duration(seconds: 12));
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

String _stripHtml(String input) {
  return input
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .trim();
}

List<OnlineBookResult> parseAudibleCatalogResponse(String responseBody) {
  final decoded = json.decode(responseBody);
  if (decoded is! Map<String, dynamic>) return const [];
  final products = decoded['products'];
  if (products is! List) return const [];

  final results = <OnlineBookResult>[];
  for (final item in products) {
    if (item is! Map<String, dynamic>) continue;
    final title = item['title']?.toString().trim();
    if (title == null || title.isEmpty) continue;

    String? author;
    final authors = item['authors'];
    if (authors is List && authors.isNotEmpty) {
      final names = authors
          .whereType<Map<String, dynamic>>()
          .map((a) => a['name']?.toString().trim())
          .whereType<String>()
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) author = names.join(', ');
    }

    String? narrator;
    final narrators = item['narrators'];
    if (narrators is List && narrators.isNotEmpty) {
      final names = narrators
          .whereType<Map<String, dynamic>>()
          .map((n) => n['name']?.toString().trim())
          .whereType<String>()
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) narrator = names.join(', ');
    }

    String? description;
    final rawSummary =
        item['publisher_summary'] ?? item['merchandising_summary'];
    if (rawSummary is String && rawSummary.trim().isNotEmpty) {
      description = _stripHtml(rawSummary);
    }

    String? seriesName;
    int? seriesIndex;
    final seriesList = item['series'];
    if (seriesList is List && seriesList.isNotEmpty) {
      final firstSeries = seriesList.first;
      if (firstSeries is Map<String, dynamic>) {
        final rawSeriesTitle = firstSeries['title']?.toString().trim();
        if (rawSeriesTitle != null && rawSeriesTitle.isNotEmpty) {
          seriesName = rawSeriesTitle;
        }
        final seqStr = firstSeries['sequence']?.toString().trim();
        if (seqStr != null && seqStr.isNotEmpty) {
          final parsed = double.tryParse(seqStr);
          if (parsed != null && parsed >= 1) {
            seriesIndex = parsed.floor();
          }
        }
      }
    }

    String? coverUrl;
    final images = item['product_images'];
    if (images is Map<String, dynamic> && images.isNotEmpty) {
      for (final size in ['2400', '1000', '500']) {
        final candidate = images[size]?.toString().trim();
        if (candidate != null && candidate.isNotEmpty) {
          coverUrl = candidate;
          break;
        }
      }
      coverUrl ??= images.values
          .map((v) => v?.toString().trim())
          .whereType<String>()
          .where((v) => v.isNotEmpty)
          .firstOrNull;
    }

    int? year;
    final releaseDate = item['release_date']?.toString().trim();
    if (releaseDate != null && releaseDate.length >= 4) {
      year = int.tryParse(releaseDate.substring(0, 4));
    }

    results.add(
      OnlineBookResult(
        title: title,
        author: author,
        narrator: narrator,
        description: description,
        series: seriesName,
        seriesIndex: seriesIndex,
        coverUrl: coverUrl,
        firstPublishYear: year,
        source: MetadataSource.audible,
      ),
    );
  }
  return results;
}

List<OnlineBookResult> parseItunesSearchResponse(String responseBody) {
  final decoded = json.decode(responseBody);
  if (decoded is! Map<String, dynamic>) return const [];
  final items = decoded['results'];
  if (items is! List) return const [];

  final results = <OnlineBookResult>[];
  for (final item in items) {
    if (item is! Map<String, dynamic>) continue;
    final title = (item['collectionName'] ?? item['trackName'])
        ?.toString()
        .trim();
    if (title == null || title.isEmpty) continue;

    final author = item['artistName']?.toString().trim();

    String? description;
    final rawDesc = item['description'];
    if (rawDesc is String && rawDesc.trim().isNotEmpty) {
      description = _stripHtml(rawDesc);
    }

    String? coverUrl;
    final rawArtwork = item['artworkUrl100']?.toString().trim();
    if (rawArtwork != null && rawArtwork.isNotEmpty) {
      coverUrl = rawArtwork.replaceFirst('100x100bb', '600x600bb');
    }

    int? year;
    final releaseDate = item['releaseDate']?.toString().trim();
    if (releaseDate != null && releaseDate.length >= 4) {
      year = int.tryParse(releaseDate.substring(0, 4));
    }

    results.add(
      OnlineBookResult(
        title: title,
        author: (author != null && author.isNotEmpty) ? author : null,
        description: description,
        coverUrl: coverUrl,
        firstPublishYear: year,
        source: MetadataSource.itunes,
      ),
    );
  }
  return results;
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
        source: MetadataSource.openLibrary,
      ),
    );
  }
  return results;
}
