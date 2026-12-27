import 'package:flut5/flut5.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _shared = <String, Object>{
  'backgroundColor': '#112233',
  'borderColor': 40,
  'borderWeight': 3.0,
  'borderRadius': 5.0,
  'shadow': BoxShadow(blurRadius: 4),
  'padding': EdgeInsets.all(7),
  'color': Colors.red,
  'fontFamily': 'Any',
  'fontSize': 19.0,
  'fontWeight': 700,
  'letterSpacing': 2.0,
  'lineHeight': 1.5,
};

const _sliderOnly = <String, Object>{
  'trackColor': '#223344',
  'activeTrackColor': '#334455',
  'trackHeight': 6.0,
  'trackBorderColor': 60,
  'trackBorderWeight': 2.5,
  'trackBorderRadius': 3.5,
  'thumbColor': 70,
  'thumbSize': 9.0,
  'thumbShadow': BoxShadow(blurRadius: 8),
  'thumbBorderColor': 80,
  'thumbBorderWeight': 1.25,
  'thumbBorderRadius': 4.5,
};

const _toggleOnly = <String, Object>{
  'activeBackgroundColor': '#445566',
  'trackColor': '#223344',
  'activeTrackColor': '#334455',
  'trackWidth': 60.0,
  'trackHeight': 30.0,
  'thumbColor': 70,
  'activeThumbColor': 90,
  'thumbShadow': BoxShadow(blurRadius: 8),
  'thumbBorderColor': 80,
  'thumbBorderWeight': 1.25,
  'thumbBorderRadius': 4.5,
};

const _checkboxOnly = <String, Object>{
  'activeBackgroundColor': '#445566',
  'checkColor': 100,
};

/// Calls [method] with every entry of [values] as a named argument.
void _callWith(Function method, Map<String, Object> values) => Function.apply(
  method,
  const [],
  {for (final MapEntry(:key, :value) in values.entries) Symbol(key): value},
);

void main() {
  late Flut5Widgets widgets;
  setUp(() => widgets = Flut5Widgets()..transitionDuration(0));
  tearDown(() => widgets.dispose());

  final kinds = <String, (Flut5UIElement Function(), Map<String, Object>)>{
    'button': (() => widgets.createButton('Go'), _shared),
    'label': (() => widgets.createLabel('Hi'), _shared),
    'container': (
      () =>
          widgets.createContainer()
            ..addChild(const SizedBox(width: 90, height: 20)),
      _shared,
    ),
    'slider': (() => widgets.createSlider(0, 1), {..._shared, ..._sliderOnly}),
    'toggle': (() => widgets.createToggle(), {..._shared, ..._toggleOnly}),
    'checkbox': (
      () => widgets.createCheckbox(),
      {..._shared, ..._checkboxOnly},
    ),
  };

  for (final MapEntry(key: name, value: (create, all)) in kinds.entries) {
    testWidgets('$name: every parameter arrives in all three states', (
      tester,
    ) async {
      final element = create();
      final rest = {'backgroundColor': Colors.white};
      element.style(backgroundColor: Colors.white);
      _callWith(element.hoverStyle, all);
      _callWith(element.styleFocus, {...all, 'borderWeight': 11.0});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 80,
                child: Center(
                  child: Builder(builder: element.buildInteractiveListenable),
                ),
              ),
            ),
          ),
        ),
      );
      expect(element.effectiveStyleMap(), rest);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(const Offset(400, 300));
      await tester.pump();
      expect(element.effectiveStyleMap(), all);

      await mouse.down(const Offset(400, 300));
      await tester.pump();
      expect(element.effectiveStyleMap(), {...all, 'borderWeight': 11.0});
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(element.effectiveStyleMap(), rest);

      _callWith(element.style, all);
      expect(element.effectiveStyleMap(), all);
      expect(tester.takeException(), isNull);
    });
  }

  test('a later call changes only what it is given', () {
    final button = widgets.createButton('Go')
      ..style(color: Colors.red, fontSize: 12)
      ..style(fontSize: 20, color: null);
    expect(button.effectiveStyleMap(), {'color': Colors.red, 'fontSize': 20.0});
  });

  testWidgets('an empty shadow list removes the shadow', (tester) async {
    final button = widgets.createButton('Go')
      ..style(
        backgroundColor: Colors.white,
        shadow: const BoxShadow(blurRadius: 4),
      );
    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: button.buildInteractiveListenable)),
    );
    List<BoxShadow>? shown() =>
        (tester
                    .widget<Container>(
                      find
                          .ancestor(
                            of: find.text('Go'),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration)
            .boxShadow;
    expect(shown(), hasLength(1));
    button.style(shadow: const []);
    await tester.pump();
    expect(shown(), isNull);
  });

  testWidgets('clearing goes back to what was there before', (tester) async {
    final button = widgets.createButton('Go')
      ..style(color: Colors.red)
      ..hoverStyle(color: Colors.green)
      ..styleFocus(color: Colors.blue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(builder: button.buildInteractiveListenable),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.down(tester.getCenter(find.text('Go')));
    await tester.pump();
    expect(button.effectiveStyleMap(), {'color': Colors.blue});
    button.clearStyleFocus();
    await mouse.up();
    await tester.pump();
    expect(button.effectiveStyleMap(), {'color': Colors.green});

    // The pointer leaves while there is no hover style to notice it.
    button.clearHoverStyle();
    await tester.pump();
    expect(button.effectiveStyleMap(), {'color': Colors.red});
    await mouse.moveTo(Offset.zero);
    button.hoverStyle(color: Colors.green);
    await tester.pump();
    expect(button.effectiveStyleMap(), {'color': Colors.red});

    button.clearStyle();
    expect(button.effectiveStyleMap(), isEmpty);
  });

  test('a container takes its layout from style, and keeps the rest', () {
    final container = widgets.createContainer(gap: 4, align: 'end')
      ..style(direction: 'column', justify: 'center');
    expect(container.direction, 'column');
    expect(container.justify, 'center');
    expect(container.gap, 4);
    expect(container.align, 'end');
    container
      ..style(gap: 9, align: 'center')
      ..clearStyle();
    expect(container.direction, 'column');
    expect(container.gap, 9);
    expect(container.align, 'center');
  });
}
