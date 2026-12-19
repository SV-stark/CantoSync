import 'package:canto_sync/core/services/online_metadata_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseOpenLibrarySearchResponse', () {
    test('parses valid docs with author, cover, and year', () {
      const jsonBody = '''
{
  "docs": [
    {
      "title": "Project Hail Mary",
      "author_name": ["Andy Weir"],
      "cover_i": 12345,
      "first_publish_year": 2021
    },
    {
      "title": "Dune"
    }
  ]
}
''';

      final results = parseOpenLibrarySearchResponse(jsonBody);
      expect(results.length, 2);
      expect(results[0].title, 'Project Hail Mary');
      expect(results[0].author, 'Andy Weir');
      expect(
        results[0].coverUrl,
        'https://covers.openlibrary.org/b/id/12345-L.jpg',
      );
      expect(results[0].firstPublishYear, 2021);

      expect(results[1].title, 'Dune');
      expect(results[1].author, isNull);
      expect(results[1].coverUrl, isNull);
      expect(results[1].firstPublishYear, isNull);
    });

    test('returns empty list when docs is missing or empty', () {
      expect(parseOpenLibrarySearchResponse('{}'), isEmpty);
      expect(parseOpenLibrarySearchResponse('{"docs": []}'), isEmpty);
    });
  });

  group('parseAudibleCatalogResponse', () {
    test('parses authors, narrators, series, html summary, cover, and year', () {
      const jsonBody = '''
{
  "products": [
    {
      "title": "Harry Potter and the Philosopher's Stone (Full-Cast Edition)",
      "authors": [{"name": "J.K. Rowling"}],
      "narrators": [{"name": "Full Cast"}, {"name": "Hugh Laurie"}],
      "publisher_summary": "<p>A <b>magical</b> adventure.</p>",
      "release_date": "2025-11-04",
      "series": [{"title": "Harry Potter", "sequence": "1"}],
      "product_images": {
        "500": "https://m.media-amazon.com/images/500.jpg",
        "1000": "https://m.media-amazon.com/images/1000.jpg"
      }
    },
    {
      "title": "Minimal Book"
    }
  ]
}
''';

      final results = parseAudibleCatalogResponse(jsonBody);
      expect(results.length, 2);

      expect(
        results[0].title,
        "Harry Potter and the Philosopher's Stone (Full-Cast Edition)",
      );
      expect(results[0].author, 'J.K. Rowling');
      expect(results[0].narrator, 'Full Cast, Hugh Laurie');
      expect(results[0].description, 'A magical adventure.');
      expect(results[0].series, 'Harry Potter');
      expect(results[0].seriesIndex, 1);
      expect(
        results[0].coverUrl,
        'https://m.media-amazon.com/images/1000.jpg',
      );
      expect(results[0].firstPublishYear, 2025);
      expect(results[0].source, MetadataSource.audible);

      expect(results[1].title, 'Minimal Book');
      expect(results[1].author, isNull);
      expect(results[1].narrator, isNull);
      expect(results[1].series, isNull);
      expect(results[1].coverUrl, isNull);
    });

    test('returns empty list when products is missing or empty', () {
      expect(parseAudibleCatalogResponse('{}'), isEmpty);
      expect(parseAudibleCatalogResponse('{"products": []}'), isEmpty);
    });
  });

  group('parseItunesSearchResponse', () {
    test('parses title, author, upgraded cover, html description, and year', () {
      const jsonBody = '''
{
  "results": [
    {
      "collectionName": "Project Hail Mary",
      "artistName": "Andy Weir",
      "description": "<p>Ryland Grace is the <i>sole survivor</i>.</p>",
      "artworkUrl100": "https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg",
      "releaseDate": "2021-05-04T07:00:00Z"
    },
    {
      "trackName": "Dune"
    }
  ]
}
''';

      final results = parseItunesSearchResponse(jsonBody);
      expect(results.length, 2);

      expect(results[0].title, 'Project Hail Mary');
      expect(results[0].author, 'Andy Weir');
      expect(results[0].description, 'Ryland Grace is the sole survivor.');
      expect(
        results[0].coverUrl,
        'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg',
      );
      expect(results[0].firstPublishYear, 2021);
      expect(results[0].source, MetadataSource.itunes);

      expect(results[1].title, 'Dune');
      expect(results[1].author, isNull);
      expect(results[1].description, isNull);
      expect(results[1].coverUrl, isNull);
      expect(results[1].firstPublishYear, isNull);
    });

    test('returns empty list when results is missing or empty', () {
      expect(parseItunesSearchResponse('{}'), isEmpty);
      expect(parseItunesSearchResponse('{"results": []}'), isEmpty);
    });
  });
}
