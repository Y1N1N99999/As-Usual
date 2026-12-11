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
        'category': '影像',
        'title': '胸部CT',
        'site': '胸部',
        'modality': 'CT',
        'findings': '右肺上叶结节',
      },
      {
        'category': '影像',
        'title': '甲状腺超声',
        'site': '甲状腺',
        'modality': '超声',
        'findings': '左叶结节',
      },
      {
        'category': '影像',
        'title': '腹部CT',
        'site': '腹部',
        'modality': 'CT',
        'findings': '肝脏囊肿',
      },
    ]);
    expect(saved, hasLength(3));
    expect(saved.map((draft) => draft['title']).toList(), [
      '胸部CT',
      '甲状腺超声',
      '腹部CT',
    ]);
    expect(saved[1]['findings'], '左叶结节');
    expect(saved[2]['site'], '腹部');
    expect(recognizedDetailLines(saved[1]).join('\n'), contains('左叶结节'));
    expect(recognizedDetailLines(saved[2]).join('\n'), contains('肝脏囊肿'));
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
        'category': '影像',
        'title': '胸部CT',
        'site': '胸部',
        'modality': 'CT',
        'findings': '第一页所见',
        'follow_up': '3个月后',
        'lesions': [
          {'location': '右肺上叶', 'size1': '8', 'size2': '6'},
        ],
      },
      {
        'category': '影像',
        'title': '胸部CT',
        'findings': '第二页诊断意见',
        'change_words': '较前缩小',
        'lesions': [
          {'location': '左肺下叶', 'size1': '12'},
        ],
      },
      {
        'category': '影像',
        'findings': '第三页补充',
        'items': [
          {'name': '备注', 'value': '无'},
        ],
      },
    ]);
    expect(saved, hasLength(1));
    final draft = saved.single;
    expect(draft['findings'], contains('第一页所见'));
    expect(draft['findings'], contains('第二页诊断意见'));
    expect(draft['findings'], contains('第三页补充'));
    expect(draft['lesions'], hasLength(2));
    expect(draft['follow_up'], contains('3个月后'));
    expect(draft['change_words'], contains('较前缩小'));
    expect(draft['items'], hasLength(1));
    final shown = recognizedDetailLines(draft).join('\n');
    expect(shown, contains('第一页所见'));
    expect(shown, contains('第二页诊断意见'));
    expect(shown, contains('第三页补充'));
    expect(shown, contains('左肺下叶'));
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
      {'category': '血常规', 'title': '血常规', 'items': [{'name': '血红蛋白', 'value': '141'}]},
      {'category': '肝肾功能', 'title': '肝功能', 'items': [{'name': '谷丙转氨酶', 'value': '22'}]},
      {'category': '影像', 'title': '甲状腺超声', 'site': '甲状腺', 'findings': '未见明显异常'},
    ]);
    expect(saved, hasLength(3));
    expect(saved[0]['title'], '血常规');
    expect(saved[1]['items'], hasLength(1));
    expect((saved[1]['items'] as List).single['name'], '谷丙转氨酶');
    expect(saved[2]['findings'], '未见明显异常');
    expect(recognizedDetailLines(saved[2]).join('\n'), contains('未见明显异常'));
  });
}
