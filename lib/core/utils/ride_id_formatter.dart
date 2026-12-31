class RideIdFormatter {
  RideIdFormatter._();

  static String format(int id) {
    if (id <= 0) {
      return 'Unavailable';
    }

    return '#VEY${id.toString().padLeft(5, '0')}';
  }
}
