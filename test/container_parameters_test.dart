import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

class _Sketch({super.flut5}) extends Flut5;

/// Opens a container with every optional parameter set.
typedef _Open = void Function(
  Flut5 sketch, {
  void Function(SketchPointerEvent)? pointerDown,
  void Function(SketchPointerEvent)? pointerUp,
  void Function(SketchPointerEvent)? pointerMove,
  void Function(SketchPointerEvent)? pointerDragged,
});

void main() {
  late Flut5Engine engine;
  late _Sketch sketch;
  late List<String> logs;

  setUp(() {
    Flut5Console.flush();
    logs = [];
    final previous = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = previous);
    engine = Flut5Engine();
    sketch = _Sketch(flut5: engine);
    addTearDown(engine.events.dispose);
  });

  final forms = <String, _Open>{
    'beginContainer':
        (sketch, {pointerDown, pointerUp, pointerMove, pointerDragged}) =>
            sketch.beginContainer(
              20,
              30,
              100,
              60,
              id: 'box',
              borderRadius: 12,
              pointerDown: pointerDown,
              pointerUp: pointerUp,
              pointerMove: pointerMove,
              pointerDragged: pointerDragged,
            ),
    'beginLayoutContainer':
        (sketch, {pointerDown, pointerUp, pointerMove, pointerDragged}) =>
            sketch.beginLayoutContainer(
              100,
              60,
              id: 'box',
              borderRadius: 12,
              pointerDown: pointerDown,
              pointerUp: pointerUp,
              pointerMove: pointerMove,
              pointerDragged: pointerDragged,
            ),
  };

  for (final MapEntry(key: name, value: open) in forms.entries) {
    final inLayout = name == 'beginLayoutContainer';
    final origin = inLayout ? Offset.zero : const Offset(20, 30);

    void frame(void Function() begin) {
      if (inLayout) sketch.beginLayout(0, 0, 400, 400);
      begin();
      sketch.rect(0, 0, 100, 400);
      sketch.endContainer();
      if (inLayout) sketch.endLayout();
    }

    test('$name: pointer events reach their own callback, rebased', () {
      final seen = <(String, Offset)>[];
      void Function(SketchPointerEvent) log(String phase) =>
          (e) => seen.add((phase, e.location));

      final inside = origin + const Offset(10, 15);
      engine.events
        ..addPointerDown(PointerDownEvent(position: inside))
        ..addPointerMove(
          PointerMoveEvent(position: inside + const Offset(5, 0)),
        )
        ..addPointerUp(PointerUpEvent(position: inside + const Offset(6, 0)))
        ..addPointerHover(
          PointerHoverEvent(position: inside + const Offset(7, 0)),
        )
        ..addPointerDown(const PointerDownEvent(position: Offset(300, 300)));

      frame(
        () => open(
          sketch,
          pointerDown: log('down'),
          pointerUp: log('up'),
          pointerMove: log('move'),
          pointerDragged: log('drag'),
        ),
      );
      expect(seen, const [
        ('down', Offset(10, 15)),
        ('drag', Offset(15, 15)),
        ('up', Offset(16, 15)),
        ('move', Offset(17, 15)),
      ]);
    });

    test('$name: the id keeps the scroll position, borderRadius rounds', () {
      sketch.containerOverflow(Flut5ContainerOverflow.scroll);
      double scrolled() {
        engine.renderQueue.clear();
        late double y;
        frame(() => open(sketch));
        for (final item in engine.renderQueue.items) {
          if (item is TransformRenderItem &&
              item.type == TransformType.translate) {
            y = item.dy!;
          }
        }
        return y;
      }

      engine.events.addPointerScroll(
        PointerScrollEvent(
          position: origin + const Offset(10, 10),
          scrollDelta: const Offset(0, 25),
        ),
      );
      expect(scrolled(), -25);
      engine.events.clearPendingWheel();
      sketch.resetContainerScroll('other');
      expect(scrolled(), -25);
      sketch.resetContainerScroll('box');
      expect(scrolled(), 0);

      expect(
        engine.renderQueue.items.whereType<ClipRenderItem>().map(
          (clip) => clip.rrect?.tlRadiusX,
        ),
        contains(12),
      );
    });
  }

  test('beginContainer inside a layout is placed by it, with a warning', () {
    sketch.beginContainer(0, 0, 300, 300);
    sketch.beginLayout();
    sketch.beginContainer(70, 80, 100, 60);
    expect(sketch.containerContext!.x, 0);
    expect(sketch.containerContext!.y, 0);
    expect(sketch.containerContext!.width, 100);
    sketch.endContainer();
    sketch.endLayout();
    sketch.endContainer();
    Flut5Console.flush();
    expect(logs.single, contains('beginLayoutContainer(w, h)'));
  });

  test('beginLayoutContainer without a layout opens at 0, 0 and warns', () {
    sketch.beginLayoutContainer(100, 60);
    expect(sketch.containerContext!.x, 0);
    expect(sketch.containerContext!.height, 60);
    sketch.endContainer();
    expect(sketch.containerContext, isNull);
    Flut5Console.flush();
    expect(logs.single, contains('requires an open layout'));
  });
}
