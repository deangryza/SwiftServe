import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/shared/widgets/cancel_reason_dialog.dart';

void main() {
  Future<CancelReason?> Function() open(WidgetTester tester) {
    CancelReason? result;
    var closed = false;
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showCancelReasonDialog(
                  context,
                  title: 'Cancel this booking?',
                  message: 'Why?',
                  reasons: clientCancelReasons,
                  confirmLabel: 'Cancel booking',
                );
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return closed ? result : null;
    };
  }

  FilledButton confirm(WidgetTester tester) => tester.widget<FilledButton>(
    find.byKey(const ValueKey('cancel-reason-confirm')),
  );

  Future<void> pick(WidgetTester tester, String reason) async {
    await tester.tap(find.byKey(const ValueKey('cancel-reason-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(reason).last);
    await tester.pumpAndSettle();
  }

  testWidgets('confirm stays disabled until a reason is picked', (
    tester,
  ) async {
    await open(tester)();
    expect(confirm(tester).onPressed, isNull);
    await pick(tester, 'Schedule changed');
    expect(confirm(tester).onPressed, isNotNull);
  });

  testWidgets('"Other" needs a note before confirming', (tester) async {
    await open(tester)();
    await pick(tester, 'Other');
    expect(confirm(tester).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('cancel-reason-note')),
      'Moving away',
    );
    await tester.pump();
    expect(confirm(tester).onPressed, isNotNull);
  });

  testWidgets('returns the chosen reason and note', (tester) async {
    CancelReason? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showCancelReasonDialog(
              context,
              title: 'Withdraw?',
              message: 'Why?',
              reasons: workerWithdrawReasons,
              confirmLabel: 'Withdraw',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await pick(tester, 'Location too far');
    await tester.enterText(
      find.byKey(const ValueKey('cancel-reason-note')),
      '  Too far from home  ',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cancel-reason-confirm')));
    await tester.pumpAndSettle();
    expect(result?.reason, 'Location too far');
    expect(result?.note, 'Too far from home');
  });

  testWidgets('backing out returns null', (tester) async {
    CancelReason? result = const CancelReason(reason: 'unset');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showCancelReasonDialog(
              context,
              title: 'Cancel?',
              message: 'Why?',
              reasons: clientCancelReasons,
              confirmLabel: 'Cancel booking',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
