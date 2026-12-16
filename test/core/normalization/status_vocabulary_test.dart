import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/normalization/status_vocabulary.dart';

void main() {
  test('parses printed statuses onto their scales', () {
    final nil = StatusVocabulary.parse('nil')!;
    expect(nil.canonical, 'Absent');
    expect(nil.ranks[StatusScale.presence], 0);
    expect(nil.ranks[StatusScale.dipstick], 0);

    final plusPlus = StatusVocabulary.parse('++')!;
    expect(plusPlus.canonical, '2+');
    expect(plusPlus.ranks[StatusScale.dipstick], 3);

    expect(
      StatusVocabulary.parse('Occasional')!.ranks[StatusScale.quantity],
      2,
    );

    final nonReactive = StatusVocabulary.parse('Non Reactive')!;
    expect(nonReactive.canonical, 'Non-reactive');
    expect(nonReactive.isOrdered, isFalse);

    expect(StatusVocabulary.parse('2-4 /hpf')!.midpoint, 3);
    expect(StatusVocabulary.isStatus('2-4 /hpf'), isFalse);
    expect(StatusVocabulary.parse('12.5'), isNull);
  });
}
