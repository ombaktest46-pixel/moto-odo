class OdoFormatters {
  OdoFormatters._();

  static const List<String> _weekdaysShort = <String>[
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
    'Min',
  ];

  static const List<String> _monthsShort = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  static String greetingForHour(int hour) {
    if (hour >= 4 && hour < 11) return 'Selamat Pagi';
    if (hour >= 11 && hour < 15) return 'Selamat Siang';
    if (hour >= 15 && hour < 18) return 'Selamat Sore';
    return 'Selamat Malam';
  }

  static String formatDecimal(double value, {int decimals = 1}) {
    if (!value.isFinite) return '0';
    final bool negative = value < 0;
    final double absVal = value.abs();
    final String fixed = absVal.toStringAsFixed(decimals);
    final List<String> parts = fixed.split('.');
    final String intPart = _groupThousands(parts[0]);
    final String prefix = negative ? '-' : '';
    if (decimals <= 0 || parts.length < 2) {
      return '$prefix$intPart';
    }
    return '$prefix$intPart,${parts[1]}';
  }

  static String formatInteger(num value) {
    if (!value.isFinite) return '0';
    final int rounded = value.round();
    final bool negative = rounded < 0;
    final String grouped = _groupThousands(rounded.abs().toString());
    return negative ? '-$grouped' : grouped;
  }

  static String formatDistance(
    double meters, {
    bool miles = false,
    int decimals = 1,
    bool includeUnit = true,
  }) {
    final double km = meters / 1000.0;
    final double converted = miles ? km * 0.621371 : km;
    final String numStr = formatDecimal(converted, decimals: decimals);
    if (!includeUnit) return numStr;
    return '$numStr ${miles ? 'mi' : 'km'}';
  }

  static String formatDistanceKm(
    double km, {
    bool miles = false,
    int decimals = 1,
    bool includeUnit = true,
  }) {
    final double converted = miles ? km * 0.621371 : km;
    final String numStr = formatDecimal(converted, decimals: decimals);
    if (!includeUnit) return numStr;
    return '$numStr ${miles ? 'mi' : 'km'}';
  }

  static String formatSpeed(
    double kmh, {
    bool miles = false,
    int decimals = 1,
    bool includeUnit = true,
  }) {
    final double converted = miles ? kmh * 0.621371 : kmh;
    final String numStr = formatDecimal(converted, decimals: decimals);
    if (!includeUnit) return numStr;
    return '$numStr ${miles ? 'mph' : 'km/j'}';
  }

  static String formatDurationClock(Duration duration) {
    final int totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final int hours = totalSeconds ~/ 3600;
    final int minutes = (totalSeconds % 3600) ~/ 60;
    final int seconds = totalSeconds % 60;
    final String hh = hours.toString().padLeft(2, '0');
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  static String formatTripDate(DateTime dateTime) {
    final DateTime local = dateTime.toLocal();
    final String dayName = _weekdaysShort[(local.weekday - 1).clamp(0, 6)];
    final String monthName = _monthsShort[(local.month - 1).clamp(0, 11)];
    return '$dayName, ${local.day} $monthName ${local.year}';
  }

  static String formatShortDate(DateTime dateTime) {
    final DateTime local = dateTime.toLocal();
    final String monthName = _monthsShort[(local.month - 1).clamp(0, 11)];
    return '${local.day} $monthName ${local.year}';
  }

  static String formatTimeRange(DateTime start, DateTime end) {
    final DateTime s = start.toLocal();
    final DateTime e = end.toLocal();
    final String startStr =
        '${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}';
    final String endStr =
        '${e.hour.toString().padLeft(2, '0')}:${e.minute.toString().padLeft(2, '0')}';
    return '$startStr – $endStr';
  }

  static String formatRupiah(num amount) {
    return 'Rp ${formatInteger(amount)}';
  }

  static String formatBackupTimestamp(DateTime dt) {
    final DateTime l = dt.toLocal();
    final String y = l.year.toString().padLeft(4, '0');
    final String m = l.month.toString().padLeft(2, '0');
    final String d = l.day.toString().padLeft(2, '0');
    final String hh = l.hour.toString().padLeft(2, '0');
    final String mm = l.minute.toString().padLeft(2, '0');
    final String ss = l.second.toString().padLeft(2, '0');
    return '$y$m$d-$hh$mm$ss';
  }

  static double? parseFlexibleDouble(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains(',') && trimmed.contains('.')) {
      final String normalized = trimmed.replaceAll('.', '').replaceAll(',', '.');
      return double.tryParse(normalized);
    }
    return double.tryParse(trimmed.replaceAll(',', '.'));
  }

  static String _groupThousands(String digits) {
    if (digits.length <= 3) return digits;
    final StringBuffer buffer = StringBuffer();
    final int firstGroup = digits.length % 3;
    if (firstGroup > 0) {
      buffer.write(digits.substring(0, firstGroup));
    }
    for (int i = firstGroup; i < digits.length; i += 3) {
      if (buffer.isNotEmpty) buffer.write('.');
      buffer.write(digits.substring(i, i + 3));
    }
    return buffer.toString();
  }
}
