class Reading {
  final DateTime time;
  final double left, right, humidity, battery, ambient;
  final int? batteryPercent;
  final bool motion, sensorFault;

  const Reading({required this.time, required this.left, required this.right,
      this.humidity = 0, this.battery = 0, this.ambient = 0,
      this.batteryPercent, this.motion = false, this.sensorFault = false});

  double get difference => (left - right).abs();

  static double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');

  /// Returns null when the temperatures are missing or implausible.
  static Reading? tryParse(Map<String, dynamic> j) {
    final l = _num(j['left_temperature'] ?? j['left']);
    final r = _num(j['right_temperature'] ?? j['right']);
    bool ok(double? t) => t != null && t > 20 && t < 45;
    if (!ok(l) || !ok(r)) return null;
    var fault = false;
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
      humidity: _num(j['humidity']) ?? 0,
      ambient: _num(j['ambient_temperature']) ?? 0,
      battery: _num(j['battery_voltage'] ?? j['battery']) ?? 0,
      batteryPercent: _num(j['battery_percentage'])?.round(),
      motion: j['motion'] == true,
      sensorFault: fault || j['sensor_fault'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(), 'left': left, 'right': right,
        'humidity': humidity, 'ambient_temperature': ambient, 'battery': battery,
        'battery_percentage': batteryPercent, 'motion': motion, 'sensor_fault': sensorFault,
      };
}
