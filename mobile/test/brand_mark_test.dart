import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/constants/app_constants.dart';
import 'package:snap_filter_app/shared/widgets/brand_mark.dart';
import 'package:snap_filter_app/theme/app_branding.dart';

void main() {
  testWidgets('BrandMark shows the New Looks logo image, not a monogram', (tester) async {
    expect(AppBranding.logoAsset, 'assets/images/logo.png');
    expect(AppConstants.appName, 'New Looks');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: BrandMark(size: 72)))));
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, 'assets/images/logo.png');
    expect(find.text('N'), findsNothing);
    expect(find.bySemanticsLabel('New Looks'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the asset is declared in pubspec and loads');
  });
}
