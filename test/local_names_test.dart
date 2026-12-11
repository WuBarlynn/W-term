import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/local_names.dart';

void main() {
  test('remote names lose control and cross-platform invalid characters', () {
    expect(safeLocalFileName('a\x00b\tc<d>e:f"g|h?i*j'), 'a_b_c_d_e_f_g_h_i_j');
    expect(safeLocalFileName(' report. '), 'report');
  });
  test('empty and dot names fall back safely', () {
    expect(safeLocalFileName(''), 'file');
    expect(safeLocalFileName('  '), 'file');
    expect(safeLocalFileName('.'), 'file');
    expect(safeLocalFileName('..'), 'file');
    expect(safeLocalFileName('', fallback: 'zmodem-file'), 'zmodem-file');
  });
  test('long names keep a short extension within the limit', () {
    final name = safeLocalFileName('${'a' * 200}.tar.gz', maxLength: 40);
    expect(name.length, 40);
    expect(name.endsWith('.gz'), isTrue);
    expect(name.startsWith('a'), isTrue);
  });
}
