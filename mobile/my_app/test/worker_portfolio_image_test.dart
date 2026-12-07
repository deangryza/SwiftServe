import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/shared/widgets/worker_portfolio.dart';

void main() {
  test('portfolio accepts supported image bytes and rejects other files', () {
    expect(portfolioImageContentType([0xff, 0xd8, 0xff]), 'image/jpeg');
    expect(portfolioImageContentType([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]), 'image/png');
    expect(portfolioImageContentType('RIFF0000WEBP'.codeUnits), 'image/webp');
    expect(portfolioImageContentType('%PDF-1.7'.codeUnits), isNull);
  });
}
