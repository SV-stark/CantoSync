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
}
