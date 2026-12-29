class Reading {
  final DateTime time;
  final double left, right, humidity, battery, ambient;
  final int? batteryPercent;
  final bool motion, sensorFault;
  final double? maxDiff;
  final int level, spot;

  const Reading({required this.time, required this.left, required this.right,
      this.humidity = 0, this.battery = 0, this.ambient = 0,
      this.batteryPercent, this.motion = false, this.sensorFault = false,
      this.maxDiff, this.level = 0, this.spot = 0});

  double get difference => maxDiff ?? (left - right).abs();

  static double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');

  /// Returns null when the temperatures are missing or implausible.
  static Reading? tryParse(Map<String, dynamic> j) {
    bool ok(double? t) => t != null && t > 20 && t < 45;
    var fault = false;
    // a side is either one number or a list of 8 sensors (average of the valid ones)
    double? side(dynamic v) {
      if (v is! List) return _num(v);
      final good = [for (final x in v) if (ok(_num(x))) _num(x)!];
      if (good.length != 8) fault = true;
      return good.isEmpty ? null : good.reduce((a, b) => a + b) / good.length;
    }

    final l = side(j['left_temperature'] ?? j['left']);
    final r = side(j['right_temperature'] ?? j['right']);
    if (!ok(l) || !ok(r)) return null;
    final s = j['sensors'];
    if (s is Map) {
      for (final side in ['left', 'right']) {
        final list = s[side];
        if (list is! List || list.length != 8 || !list.every((v) => ok(_num(v)))) {
          fault = true;
        }
      }
    }
    return Reading(
      time: DateTime.tryParse('${j['timestamp'] ?? j['time']}')?.toLocal() ?? DateTime.now(),
      left: l!,
      right: r!,
      humidity: _num(j['humidity'] ?? j['hum']) ?? 0,
      ambient: _num(j['ambient_temperature'] ?? j['room']) ?? 0,
      battery: _num(j['battery_voltage'] ?? j['battery']) ?? 0,
      batteryPercent: _num(j['battery_percentage'])?.round(),
      motion: j['motion'] == true || j['still'] == false,
      maxDiff: _num(j['maxDiff']),
      level: _num(j['level'])?.round() ?? 0,
      spot: _num(j['spot'])?.round() ?? 0,
      sensorFault: fault || j['sensor_fault'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(), 'left': left, 'right': right,
        'humidity': humidity, 'ambient_temperature': ambient, 'battery': battery,
        'battery_percentage': batteryPercent, 'motion': motion, 'sensor_fault': sensorFault,
        'maxDiff': maxDiff, 'level': level, 'spot': spot,
      };
}
