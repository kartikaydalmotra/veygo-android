import 'package:flutter/material.dart';

import '../../../../models/nearby_driver_model.dart';

// ==============================================
// VEYGO NEARBY VEHICLE MARKER
// ==============================================

class NearbyVehicleMarker extends StatelessWidget {
  final NearbyVehicleType vehicleType;

  final double size;

  final bool selected;

  final VoidCallback? onTap;

  const NearbyVehicleMarker({
    super.key,
    required this.vehicleType,
    this.size = 46,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Available ${vehicleType.label}, approximate location',
      button: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _NearbyVehiclePainter(
              vehicleType: vehicleType,
              selected: selected,
            ),
          ),
        ),
      ),
    );
  }
}

// ==============================================
// VEHICLE MARKER PAINTER
// ==============================================

class _NearbyVehiclePainter extends CustomPainter {
  final NearbyVehicleType vehicleType;

  final bool selected;

  const _NearbyVehiclePainter({
    required this.vehicleType,
    required this.selected,
  });

  // Original Veygo branding.

  static const Color _green = Color(0xFF02CA51);

  static const Color _greenDark = Color(0xFF00A943);

  static const Color _black = Color(0xFF111820);

  static const Color _white = Color(0xFFFFFFFF);

  static const Color _glass = Color(0xFFCDE4E9);

  static const Color _yellow = Color(0xFFE5B43B);

  static const Color _wheel = Color(0xFF334155);

  // ==============================================
  // PAINT MARKER
  // ==============================================

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    canvas.save();

    canvas.scale(size.width / 100, size.height / 100);

    _drawBackground(canvas);

    switch (vehicleType) {
      case NearbyVehicleType.bike:
        _drawBike(canvas);
        break;

      case NearbyVehicleType.auto:
        _drawAuto(canvas);
        break;

      case NearbyVehicleType.car:
        _drawCar(canvas);
        break;
    }

    canvas.restore();
  }

  // ==============================================
  // MARKER BACKGROUND
  // ==============================================

  void _drawBackground(Canvas canvas) {
    final markerPath = Path()
      ..moveTo(38, 72)
      ..lineTo(50, 91)
      ..lineTo(62, 72)
      ..close();

    markerPath.addOval(
      Rect.fromCircle(center: const Offset(50, 43), radius: 35),
    );

    final circlePath = Path()
      ..addOval(Rect.fromCircle(center: const Offset(50, 43), radius: 35));

    final pointerPath = Path()
      ..moveTo(38, 69)
      ..lineTo(50, 91)
      ..lineTo(62, 69)
      ..close();

    final combinedPath = Path.combine(
      PathOperation.union,
      circlePath,
      pointerPath,
    );

    canvas.drawShadow(
      markerPath,
      Colors.black.withValues(alpha: 0.25),
      3,
      true,
    );

    if (selected) {
      canvas.drawCircle(
        const Offset(50, 43),
        40,
        Paint()..color = _green.withValues(alpha: 0.18),
      );
    }

    canvas.drawPath(
      combinedPath,
      Paint()..color = selected ? const Color(0xFFE8FFF0) : _white,
    );

    canvas.drawPath(
      combinedPath,
      Paint()
        ..color = selected ? _greenDark : _green
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 3 : 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  // ==============================================
  // BIKE ILLUSTRATION
  // ==============================================

  void _drawBike(Canvas canvas) {
    final tirePaint = Paint()
      ..color = _black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;

    final framePaint = Paint()
      ..color = _black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Rear and front wheels.

    canvas.drawCircle(const Offset(29, 54), 10, tirePaint);

    canvas.drawCircle(const Offset(71, 54), 10, tirePaint);

    // Wheel hubs.

    canvas.drawCircle(const Offset(29, 54), 2.5, Paint()..color = _wheel);

    canvas.drawCircle(const Offset(71, 54), 2.5, Paint()..color = _wheel);

    // Motorcycle frame.

    final frame = Path()
      ..moveTo(29, 54)
      ..lineTo(41, 36)
      ..lineTo(54, 54)
      ..lineTo(29, 54)
      ..moveTo(54, 54)
      ..lineTo(63, 33)
      ..lineTo(71, 54);

    canvas.drawPath(frame, framePaint);

    // Fuel tank.

    final tank = Path()
      ..moveTo(41, 33)
      ..quadraticBezierTo(51, 29, 61, 34)
      ..lineTo(56, 42)
      ..lineTo(44, 41)
      ..close();

    canvas.drawPath(tank, Paint()..color = _green);

    // Seat.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(31, 30, 16, 5),
        const Radius.circular(2),
      ),
      Paint()..color = _black,
    );

    // Engine.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(44, 43, 13, 10),
        const Radius.circular(2),
      ),
      Paint()..color = _wheel,
    );

    // Handlebar.

    canvas.drawPath(
      Path()
        ..moveTo(63, 33)
        ..lineTo(65, 26)
        ..lineTo(74, 28),
      framePaint,
    );

    // Headlight.

    canvas.drawCircle(const Offset(68, 35), 3.5, Paint()..color = _yellow);
  }

  // ==============================================
  // AUTO RICKSHAW ILLUSTRATION
  // ==============================================

  void _drawAuto(Canvas canvas) {
    // Roof.

    final roof = Path()
      ..moveTo(24, 40)
      ..lineTo(30, 24)
      ..quadraticBezierTo(32, 20, 39, 20)
      ..lineTo(59, 20)
      ..quadraticBezierTo(67, 20, 71, 28)
      ..lineTo(76, 40)
      ..close();

    canvas.drawPath(roof, Paint()..color = _yellow);

    // Passenger cabin.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(30, 27, 23, 15),
        const Radius.circular(2),
      ),
      Paint()..color = _black,
    );

    // Front windscreen.

    final windshield = Path()
      ..moveTo(57, 26)
      ..lineTo(65, 27)
      ..lineTo(71, 40)
      ..lineTo(57, 40)
      ..close();

    canvas.drawPath(windshield, Paint()..color = _glass);

    // Green lower body.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(22, 40, 56, 21),
        const Radius.circular(5),
      ),
      Paint()..color = _green,
    );

    // Passenger entry.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(31, 39, 18, 16),
        const Radius.circular(2),
      ),
      Paint()..color = _black,
    );

    // Lower body accent.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(24, 55, 51, 5),
        const Radius.circular(2),
      ),
      Paint()..color = _greenDark,
    );

    // Front headlight.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(70, 44, 7, 6),
        const Radius.circular(2),
      ),
      Paint()..color = _white,
    );

    // Wheels.

    _drawWheel(canvas, const Offset(32, 61), 7.5);

    _drawWheel(canvas, const Offset(69, 61), 7.5);
  }

  // ==============================================
  // CAR ILLUSTRATION
  // ==============================================

  void _drawCar(Canvas canvas) {
    // Roof and upper body.

    final roof = Path()
      ..moveTo(24, 40)
      ..lineTo(34, 25)
      ..quadraticBezierTo(37, 22, 42, 22)
      ..lineTo(59, 22)
      ..quadraticBezierTo(64, 22, 67, 27)
      ..lineTo(77, 40)
      ..close();

    canvas.drawPath(roof, Paint()..color = _black);

    // Rear window.

    final rearWindow = Path()
      ..moveTo(37, 27)
      ..lineTo(48, 27)
      ..lineTo(48, 39)
      ..lineTo(29, 39)
      ..close();

    canvas.drawPath(rearWindow, Paint()..color = _glass);

    // Front window.

    final frontWindow = Path()
      ..moveTo(52, 27)
      ..lineTo(61, 27)
      ..lineTo(70, 39)
      ..lineTo(52, 39)
      ..close();

    canvas.drawPath(frontWindow, Paint()..color = _glass);

    // Main car body.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 39, 66, 22),
        const Radius.circular(6),
      ),
      Paint()..color = _black,
    );

    // Body reflection.

    canvas.drawLine(
      const Offset(25, 43),
      const Offset(75, 43),
      Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );

    // Door division.

    canvas.drawLine(
      const Offset(50, 40),
      const Offset(50, 57),
      Paint()
        ..color = _wheel
        ..strokeWidth = 1.5,
    );

    // Door handles.

    canvas.drawLine(
      const Offset(41, 47),
      const Offset(46, 47),
      Paint()
        ..color = _glass
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawLine(
      const Offset(57, 47),
      const Offset(62, 47),
      Paint()
        ..color = _glass
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );

    // Front headlight.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(75, 45, 7, 5),
        const Radius.circular(2),
      ),
      Paint()..color = _white,
    );

    // Rear light.

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(18, 45, 6, 5),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFE85D5D),
    );

    // Wheels.

    _drawWheel(canvas, const Offset(31, 60), 8);

    _drawWheel(canvas, const Offset(69, 60), 8);
  }

  // ==============================================
  // REUSABLE WHEEL
  // ==============================================

  void _drawWheel(Canvas canvas, Offset center, double radius) {
    canvas.drawCircle(center, radius, Paint()..color = _black);

    canvas.drawCircle(center, radius * 0.65, Paint()..color = _wheel);

    canvas.drawCircle(
      center,
      radius * 0.28,
      Paint()..color = const Color(0xFFCBD5E1),
    );
  }

  // ==============================================
  // REPAINT OPTIMIZATION
  // ==============================================

  @override
  bool shouldRepaint(covariant _NearbyVehiclePainter oldDelegate) {
    return oldDelegate.vehicleType != vehicleType ||
        oldDelegate.selected != selected;
  }
}
