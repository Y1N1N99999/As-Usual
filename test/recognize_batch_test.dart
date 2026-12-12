import 'package:as_usual/recognize_batch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('three images in one upload are each recognized and saved', () {
    final groups = planUploadGroups(const [
      UploadPiece(groupId: 'chest', kind: 'image'),
      UploadPiece(groupId: 'thyroid', kind: 'image'),
      UploadPiece(groupId: 'abdomen', kind: 'image'),
    ]);
    expect(groups, hasLength(3));
    expect(groups.map((group) => group.indexes).toList(), [
      [0],
      [1],
      [2],
    ]);
    final saved = draftsForGroups(groups, [
      {
        'category': '血常规',
        'title': '血常规',
        'items': [
          {'name': '血红蛋白', 'value': '108', 'low': '115', 'high': '150'},
        ],
      },
      {
        'category': '尿常规',
        'title': '尿常规',
        'items': [
          {'name': '尿蛋白', 'value': '阴性'},
          {'name': '酮体', 'value': '+'},
        ],
      },
      {
        'category': '影像',
        'title': '甲状腺超声',
        'site': '甲状腺',
        'modality': '超声',
        'findings': '左叶结节',
      },
    ]);
    expect(saved, hasLength(3));
    expect(saved[0]['support'], 'item_list');
    expect(saved[0]['title'], '血常规');
    expect(saved[1]['category'], '尿常规');
    expect((saved[1]['items'] as List).length, 2);
    expect(saved[2]['support'], 'unsupported');
    expect(saved[2]['title'], '甲状腺超声');
    expect(saved[2]['findings'], '');
    expect(saved[2]['items'], isEmpty);
    expect(recognizedDetailLines(saved[2]), isEmpty);
  });

  test('one multi-page pdf keeps every page in the saved result', () {
    final groups = planUploadGroups(const [
      UploadPiece(groupId: 'report', kind: 'pdf'),
      UploadPiece(groupId: 'report', kind: 'pdf'),
      UploadPiece(groupId: 'report', kind: 'pdf'),
    ]);
    expect(groups, hasLength(1));
    expect(groups.single.kind, 'pdf');
    expect(groups.single.indexes, [0, 1, 2]);
    final saved = draftsForGroups(groups, [
      {
        'category': '血常规',
        'title': '血常规',
        'items': [
          {'name': '白细胞', 'value': '4.4'},
        ],
      },
      {
        'category': '血常规',
        'title': '血常规',
        'items': [
          {'name': '血红蛋白', 'value': '108', 'reference': '115-150'},
        ],
      },
      {
        'category': '血常规',
        'items': [
          {'name': '血小板', 'value': '90', 'low': '125', 'high': '350'},
        ],
      },
    ]);
    expect(saved, hasLength(1));
    final draft = saved.single;
    expect(draft['support'], 'item_list');
    expect(draft['items'], hasLength(3));
    expect((draft['items'] as List)[1]['name'], '血红蛋白');
    expect((draft['items'] as List)[2]['name'], '血小板');
    expect(draft['findings'], '');
  });

  test('multiple one-page pdfs selected together each stay separate', () {
    final groups = planUploadGroups(const [
      UploadPiece(groupId: 'pdf-a', kind: 'pdf'),
      UploadPiece(groupId: 'pdf-b', kind: 'pdf'),
      UploadPiece(groupId: 'pdf-c', kind: 'pdf'),
    ]);
    expect(groups, hasLength(3));
    expect(groups.every((group) => group.kind == 'pdf'), isTrue);
    expect(groups.map((group) => group.indexes.single).toList(), [0, 1, 2]);
    final saved = draftsForGroups(groups, [
      {
        'category': '血常规',
        'title': '血常规',
        'items': [
          {'name': '血红蛋白', 'value': '141'},
        ],
      },
      {
        'category': '肝肾功能',
        'title': '肝功能',
        'items': [
          {'name': '谷丙转氨酶', 'value': '22'},
        ],
      },
      {'category': '影像', 'title': '甲状腺超声', 'site': '甲状腺', 'findings': '未见明显异常'},
    ]);
    expect(saved, hasLength(3));
    expect(saved[0]['title'], '血常规');
    expect(saved[1]['items'], hasLength(1));
    expect((saved[1]['items'] as List).single['name'], '谷丙转氨酶');
    expect(saved[2]['support'], 'unsupported');
    expect(saved[2]['title'], '甲状腺超声');
    expect(saved[2]['findings'], '');
    expect(recognizedDetailLines(saved[2]), isEmpty);
  });
}
