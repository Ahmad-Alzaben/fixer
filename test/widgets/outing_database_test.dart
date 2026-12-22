import 'package:fixer/app.dart';
import 'package:fixer/core/clock.dart';
import 'package:fixer/core/ids.dart';
import 'package:fixer/data/repositories/drift_bill_repository.dart';
import 'package:fixer/data/repositories/drift_outing_repository.dart';
import 'package:fixer/data/repositories/drift_tag_repository.dart';
import 'package:fixer/data/repositories/drift_template_repository.dart';
import 'package:fixer/features/bill/application/bill_editor.dart';
import 'package:fixer/features/bill/application/providers.dart';
import 'package:fixer/features/messaging/application/template_repository.dart';
import 'package:fixer/features/outing/application/outing_providers.dart';
import 'package:fixer/features/settings/application/settings_providers.dart';
import 'package:fixer/features/settings/data/prefs_settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/app_harness.dart';
import '../support/test_database.dart';

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  // The other widget tests use fakes for storage. This one runs the app on
  // the real database code and the real auto-save delay.
  testWidgets('an outing from first bill to settled, on the real database', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = openTestDatabase();
    var nextId = 0;
    var now = DateTime(2026, 12, 22, 12);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            PrefsSettingsRepository(prefs),
          ),
          idGeneratorProvider.overrideWithValue(() => 'id${nextId++}'),
          clockProvider.overrideWithValue(
            () => now = now.add(const Duration(seconds: 1)),
          ),
          billRepositoryProvider.overrideWithValue(DriftBillRepository(db)),
          outingRepositoryProvider.overrideWithValue(DriftOutingRepository(db)),
          tagRepositoryProvider.overrideWithValue(
            DriftTagRepository(db, idGenerator: () => 'tag'),
          ),
          templateRepositoryProvider.overrideWithValue(
            DriftTemplateRepository(db),
          ),
        ],
        child: const FixerApp(),
      ),
    );
    await tester.pumpAndSettle();
    Finder payer(String name) => find.widgetWithText(ChoiceChip, name);

    for (final name in ['Ahmad', 'Omar', 'Sara']) {
      await addPerson(tester, name); // id1, id2, id3
    }
    for (final id in ['id1', 'id2', 'id3']) {
      await addPrice(tester, id, '10');
    }
    await scrollTo(tester, find.text('Add to outing'));
    await tapOn(tester, find.text('Add to outing'));
    await tapOn(tester, find.text('Start new outing')); // no name typed
    expect(find.text('Outing 22 Dec'), findsOneWidget);
    await tapOn(tester, payer('Ahmad'));
    await tapOn(tester, find.text('Open outing'));
    await tapOn(tester, find.text('Add bill'));

    await tapOn(tester, payer('Omar'));
    // Sara is taken off and typed in again: still the same Sara.
    final beforeSara = nextId;
    await tapOn(tester, find.byTooltip('Options for Sara'));
    await tapOn(tester, find.text('Remove'));
    await addPerson(tester, 'sara');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FixerApp)),
    );
    final people = container.read(billEditorProvider).people;
    expect(people.last.id, 'id$beforeSara');
    for (final person in people) {
      await addPrice(tester, person.id, '4');
    }
    await scrollTo(tester, find.text('Open outing'));
    await tapOn(tester, find.text('Open outing')); // before auto-save runs

    expect(find.text('Omar pays Ahmad'), findsOneWidget);
    expect(find.text('2.000 JOD'), findsOneWidget);
    expect(find.text('sara pays Ahmad'), findsOneWidget);
    expect(find.text('14.000 JOD'), findsOneWidget);
    await tapOn(tester, find.text('Mark as paid').first);
    await tapOn(tester, find.text('Mark as paid').first);
    expect(find.text('All settled'), findsOneWidget);

    // Close the app and let Drift end its streams.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
