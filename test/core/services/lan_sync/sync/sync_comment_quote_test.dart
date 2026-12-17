import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_misc.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';

/// 留言引用在局域网同步记录里的形状（格式版本 11）：只在有引用时出现，
/// 普通留言与格式版本 10 的规范值逐字节相同。
void main() {
  SyncRawComment raw({String content = '写下回应', String? quote}) =>
      SyncRawComment(
        localId: 1,
        commentId: 'c-q-1',
        diaryId: 'd-1',
        content: content,
        mood: null,
        createdAt: 1700000000,
        editedAt: null,
        quote: quote,
      );

  const sampleQuote = DiaryCommentQuote(
    text: '海风很轻',
    prefix: '傍晚的',
    suffix: '，浪花拍岸',
    blockIndex: 1,
    startOffset: 3,
    endOffset: 7,
  );
  final encodedQuote = encodeDiaryCommentQuote(sampleQuote)!;

  Map<String, Object?> mainOf(SyncRecord record) =>
      record.facets[SyncFacet.main]! as Map<String, Object?>;

  test('format version is at least 11', () {
    expect(kSyncFormatVersion, greaterThanOrEqualTo(11));
  });

  test('a plain comment omits quote field', () {
    expect(mainOf(syncCommentRecord(raw())).containsKey('quote'), isFalse);
  });

  test('a quoted comment carries quote object and round-trips cleanly', () {
    final record = syncCommentRecord(raw(quote: encodedQuote));
    expect(mainOf(record)['quote'], sampleQuote.toJson());

    final columns = SyncCommentColumns.fromRecord(record, dataRoot: '/r');
    expect(columns.quote, encodedQuote);
    expect(decodeDiaryCommentQuote(columns.quote), sampleQuote);
    expect(columns.toCompanion().quote.value, encodedQuote);
  });

  test('invalid or blank quote is omitted from sync record', () {
    expect(
      mainOf(syncCommentRecord(raw(quote: '{broken'))).containsKey('quote'),
      isFalse,
    );
    expect(
      mainOf(
        syncCommentRecord(raw(quote: '{"text":"   "}')),
      ).containsKey('quote'),
      isFalse,
    );
  });

  test('non-map quote in incoming record throws FormatException', () {
    final record = syncCommentRecord(raw());
    final broken = SyncRecord(record.key, <String, Object?>{
      SyncFacet.main: <String, Object?>{...mainOf(record), 'quote': 'not-map'},
    });
    expect(
      () => SyncCommentColumns.fromRecord(broken, dataRoot: '/r'),
      throwsFormatException,
    );
  });
}
