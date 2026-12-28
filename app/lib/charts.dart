import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'data.dart';
import 'style.dart';

class Line {
  const Line({required this.name, required this.color, required this.values, this.behind, this.strong = true});
  final String name;
  final Color color;
  final List<double?> values;

  /// Raw values drawn faintly behind the line.
  final List<int>? behind;
  final bool strong;
}

const _left = 40.0, _right = 10.0, _top = 24.0, _bottom = 26.0;

(int step, int top) niceTop(num most) {
  final step = const [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000].firstWhere((s) => most / s <= 5, orElse: () => 10000);
  return (step, max(step, (most / step).ceil() * step));
}

/// Lines over time. Touch or drag to read one point.
class TimeChart extends StatefulWidget {
  const TimeChart({super.key, required this.label, required this.dates, required this.lines, required this.describe, required this.ink, this.unfinishedFrom});
  final String label;
  final List<String> dates;
  final List<Line> lines;

  /// What the readout above the chart says about one point.
  final String Function(int index) describe;
  final ChartInk ink;

  /// Points from here on are shaded, because more numbers will still come in.
  final int? unfinishedFrom;

  @override
  State<TimeChart> createState() => _TimeChartState();
}

class _TimeChartState extends State<TimeChart> {
  int? _at;

  void _touch(Offset place, double width) {
    final last = widget.dates.length - 1;
    setState(() => _at = ((place.dx - _left) / (width - _left - _right) * last).round().clamp(0, last));
  }

  @override
  void didUpdateWidget(TimeChart old) {
    super.didUpdateWidget(old);
    if (old.dates.length != widget.dates.length || old.label != widget.label) _at = null;
  }

  @override
  Widget build(BuildContext context) {
    final at = _at ?? widget.dates.length - 1;
    void move(int by) => setState(() => _at = (at + by).clamp(0, widget.dates.length - 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(widget.describe(at), style: TextStyle(color: widget.ink.text, fontSize: 15)),
        ),
        const SizedBox(height: 6),
        Semantics(
          label: widget.label,
          value: widget.describe(at),
          increasedValue: widget.describe(min(at + 1, widget.dates.length - 1)),
          decreasedValue: widget.describe(max(at - 1, 0)),
          onIncrease: () => move(1),
          onDecrease: () => move(-1),
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _touch(d.localPosition, box.maxWidth),
              onHorizontalDragStart: (d) => _touch(d.localPosition, box.maxWidth),
              onHorizontalDragUpdate: (d) => _touch(d.localPosition, box.maxWidth),
              child: CustomPaint(
                size: Size(box.maxWidth, 270),
                painter: _TimePainter(widget, _at, MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimePainter extends CustomPainter {
  _TimePainter(this.chart, this.at, this.scaler);
  final TimeChart chart;
  final int? at;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = chart.ink, last = chart.dates.length - 1;
    final area = Rect.fromLTRB(_left, _top, size.width - _right, size.height - _bottom);
    final most = chart.lines.expand((l) => [...l.values.whereType<double>(), ...?l.behind]).fold<num>(1, max);
    final (step, top) = niceTop(most);
    double x(int i) => area.left + area.width * i / max(last, 1);
    double y(num v) => area.bottom - area.height * v / top;

    for (var v = 0; v <= top; v += step) {
      canvas.drawLine(Offset(area.left, y(v)), Offset(area.right, y(v)), Paint()..color = v == 0 ? ink.soft : ink.rule);
      write(canvas, count(v), Offset(area.left - 6, y(v)), ink.soft, scaler, x: -1, y: -0.5);
    }
    for (final (i, date) in chart.dates.indexed) {
      final starts = i == 0 ? date.substring(5, 7) == '01' : date.substring(0, 4) != chart.dates[i - 1].substring(0, 4);
      if (starts) write(canvas, date.substring(0, 4), Offset(x(i), size.height), ink.soft, scaler, x: x(i) > size.width - 40 ? -1 : 0, y: -1);
    }
    if (chart.unfinishedFrom case final from?) {
      canvas.drawRect(Rect.fromLTRB(x(from), area.top, area.right, area.bottom), Paint()..color = ink.soft.withValues(alpha: 0.18));
      write(canvas, 'Still incomplete', Offset(x(from) + 6, area.top + 4), ink.text, scaler);
    }
    void draw(List<num?> values, Color color, double width) {
      final path = Path();
      var down = false;
      for (final (i, v) in values.indexed) {
        if (v == null) {
          down = false;
        } else if (down) {
          path.lineTo(x(i), y(v));
        } else {
          path.moveTo(x(i), y(v));
          down = true;
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    for (final l in chart.lines) {
      if (l.behind case final values?) draw(values, l.color.withValues(alpha: l.strong ? 0.38 : 0.22), 1);
    }
    for (final l in chart.lines) {
      draw(l.values, l.color, l.strong ? 3 : 2);
    }
    if (at case final at?) {
      canvas.drawLine(Offset(x(at), area.top), Offset(x(at), area.bottom), Paint()..color = ink.text);
      for (final l in chart.lines) {
        if (l.values[at] case final v?) {
          canvas.drawCircle(Offset(x(at), y(v)), 6, Paint()..color = ink.surface);
          canvas.drawCircle(Offset(x(at), y(v)), 4.5, Paint()..color = l.color);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_TimePainter old) => old.at != at || old.chart != chart || old.scaler != scaler;
}

/// Columns for each year, side by side when there is more than one series.
class YearBars extends StatelessWidget {
  const YearBars({super.key, required this.years, required this.series, required this.ink, this.height = 200});
  final List<String> years;
  final List<({String name, Color color, List<int> values})> series;
  final ChartInk ink;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: [
      for (final s in series) '${s.name}: ${[for (final (i, y) in years.indexed) '$y, ${count(s.values[i])}'].join('; ')}',
    ].join('. '),
    child: SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(painter: _BarPainter(this, MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3))),
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.chart, this.scaler);
  final YearBars chart;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final many = chart.series.length, slot = size.width / chart.years.length;
    final area = Rect.fromLTRB(0, 24, size.width, size.height - 24);
    final most = chart.series.expand((s) => s.values).fold(1, max);
    final bar = min(many > 1 ? 24.0 : 34.0, slot / (many + 1));
    final short = many > 1 && most >= 1000 && slot < 100;
    for (final (i, year) in chart.years.indexed) {
      final middle = slot * (i + 0.5);
      for (final (j, s) in chart.series.indexed) {
        final left = middle + (j - many / 2) * (bar + 2) + 1, v = s.values[i];
        final top = area.bottom - max(area.height * v / most, v > 0 ? 2 : 0);
        canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTRB(left, top, left + bar, area.bottom), topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          Paint()..color = s.color,
        );
        final text = short && v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}K' : count(v);
        final (place, align) = switch ((many, j)) {
          (1, _) => (left + bar / 2, -0.5),
          (_, 0) => (left + bar, -1.0),
          _ => (left, 0.0),
        };
        write(canvas, text, Offset(place, top - 4), chart.ink.text, scaler, x: align, y: -1, bold: true, size: many > 1 ? 11.5 : 13);
      }
      write(canvas, year, Offset(middle, size.height), chart.ink.soft, scaler, x: -0.5, y: -1);
    }
    canvas.drawLine(area.bottomLeft, area.bottomRight, Paint()..color = chart.ink.soft);
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.chart != chart || old.scaler != scaler;
}

/// Writes text next to a point; x and y shift it by that share of its own size.
void write(Canvas canvas, String text, Offset at, Color color, TextScaler scaler, {double x = 0, double y = 0, bool bold = false, double size = 12.5}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontFamily: 'RedHatText', fontSize: size, color: color, fontWeight: bold ? FontWeight.w600 : FontWeight.w400),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  painter.paint(canvas, at + Offset(painter.width * x, painter.height * y));
  painter.dispose();
}
