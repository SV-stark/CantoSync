import 'package:canto_sync/core/services/backup_service.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('exportBookmarksToMarkdown', () {
    test('renders title, author, timestamps, labels, and notes', () {
      final book = Book(
        title: 'The Hobbit',
        author: 'J.R.R. Tolkien',
        bookmarks: [
          Bookmark(
            label: 'Riddles in the Dark',
            timestampSeconds: 3661,
            note: 'Great chapter!\nSecond line.',
          ),
          Bookmark(label: 'Smaug', timestampSeconds: 7200),
        ],
      );

      final md = exportBookmarksToMarkdown(book);
      expect(md, contains('# The Hobbit'));
      expect(md, contains('**Author:** J.R.R. Tolkien'));
      expect(md, contains('**[1:01:01]** Riddles in the Dark'));
      expect(md, contains('  > Great chapter!\n  > Second line.'));
      expect(md, contains('**[2:00:00]** Smaug'));
    });

    test('handles empty bookmarks gracefully', () {
      final book = Book(title: 'Empty Book', bookmarks: []);
      final md = exportBookmarksToMarkdown(book);
      expect(md, contains('# Empty Book'));
      expect(md, contains('_No bookmarks saved._'));
    });
  });
}
