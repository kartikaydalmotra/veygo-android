import 'package:latlong2/latlong.dart';

class CampusLocation {
  final String category;
  final String name;
  final LatLng point;

  const CampusLocation({
    required this.category,
    required this.name,
    required this.point,
  });
}

class CampusLocationService {
  CampusLocationService._();

  static const Distance _distance = Distance();

  static const List<CampusLocation> locations = [
    // DEPARTMENTS AND ACADEMIC BUILDINGS

    CampusLocation(
      category: 'Departments & Academic',
      name: 'University Institute of Technology (UIT)',
      point: LatLng(31.642350, 74.814815),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Department of Agriculture',
      point: LatLng(31.641424, 74.814990),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Department of Education',
      point: LatLng(31.641740, 74.815000),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Department of Online Studies, HRDC UGC Building',
      point: LatLng(31.643655, 74.811704),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Physics Department',
      point: LatLng(31.634716, 74.824542),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Department of Mathematics',
      point: LatLng(31.634393, 74.823375),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Department of Chemistry',
      point: LatLng(31.635161, 74.827081),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Department of Pharmaceutical Sciences',
      point: LatLng(31.634877, 74.823029),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Punjabi Department',
      point: LatLng(31.635577, 74.827649),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Hindi Department',
      point: LatLng(31.635748, 74.827524),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Guru Ram Das School of Planning',
      point: LatLng(31.634375, 74.823063),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'University School of Financial Studies',
      point: LatLng(31.635019, 74.823325),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'University Business School',
      point: LatLng(31.643404, 74.826224),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Lecture Theatre Complex',
      point: LatLng(31.635919, 74.826818),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Maharaja Ranjit Singh Bhawan',
      point: LatLng(31.635294, 74.824085),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Guru Nanak Bhawan',
      point: LatLng(31.636091, 74.827601),
    ),
    CampusLocation(
      category: 'Departments & Academic',
      name: 'Sri Guru Granth Sahib Bhawan',
      point: LatLng(31.634984, 74.828242),
    ),

    // ADMINISTRATION AND FACILITIES
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Vice Chancellor Office',
      point: LatLng(31.633461, 74.824299),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Admin Block',
      point: LatLng(31.632634, 74.825307),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Dean Student Welfare',
      point: LatLng(31.637249, 74.826043),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Cash Department',
      point: LatLng(31.631505, 74.825444),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Bhai Gurdas Library',
      point: LatLng(31.635738, 74.825598),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Dashmesh Auditorium',
      point: LatLng(31.637045, 74.825074),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Golden Jubilee Convention Centre',
      point: LatLng(31.636136, 74.827974),
    ),
    CampusLocation(
      category: 'Administration & Facilities',
      name: 'Gurdwara Sahib',
      point: LatLng(31.636347, 74.827133),
    ),

    // SPORTS AND RECREATION
    CampusLocation(
      category: 'Sports & Recreation',
      name: 'UIT Ground',
      point: LatLng(31.641503, 74.816624),
    ),
    CampusLocation(
      category: 'Sports & Recreation',
      name: 'Botanical Garden',
      point: LatLng(31.632487, 74.823446),
    ),
    CampusLocation(
      category: 'Sports & Recreation',
      name: 'Badminton Court',
      point: LatLng(31.637374, 74.825802),
    ),
    CampusLocation(
      category: 'Sports & Recreation',
      name: 'Golden Jubilee Fitness Centre',
      point: LatLng(31.637254, 74.826082),
    ),

    // FOOD
    CampusLocation(
      category: 'Food',
      name: 'Canteen (near Admin)',
      point: LatLng(31.632126, 74.825401),
    ),
    CampusLocation(
      category: 'Food',
      name: 'Canteen (near Maths/Pharmacy)',
      point: LatLng(31.635288, 74.823623),
    ),
    CampusLocation(
      category: 'Food',
      name: 'Arts Cafe',
      point: LatLng(31.636918, 74.827024),
    ),
    CampusLocation(
      category: 'Food',
      name: 'Fun Bytes',
      point: LatLng(31.636058, 74.825791),
    ),
  ];

  // CONVERT COORDINATES INTO A PLACE NAME

  static String resolve(LatLng point) {
    if (!point.latitude.isFinite ||
        !point.longitude.isFinite ||
        (point.latitude == 0 && point.longitude == 0)) {
      return 'Location unavailable';
    }

    CampusLocation? nearest;

    double nearestDistance = double.infinity;

    for (final location in locations) {
      final distance = _distance.as(LengthUnit.Meter, point, location.point);

      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = location;
      }
    }

    if (nearest == null) {
      return 'GNDU Campus';
    }

    if (nearestDistance <= 10) {
      return nearest.name;
    }

    if (nearestDistance <= 150) {
      return 'Near ${nearest.name}';
    }

    if (point.latitude >= 31.625 &&
        point.latitude <= 31.650 &&
        point.longitude >= 74.805 &&
        point.longitude <= 74.840) {
      return 'GNDU Campus';
    }

    return 'Outside campus';
  }

  // CONVERT OLD BOOKING LABELS INTO PLACE NAMES

  static String cleanLabel(String value) {
    final text = value.trim();

    if (text.isEmpty) {
      return 'Location unavailable';
    }

    final pattern = RegExp(r'(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)');

    final match = pattern.firstMatch(text);

    if (match != null) {
      final latitude = double.tryParse(match.group(1)!);
      final longitude = double.tryParse(match.group(2)!);

      if (latitude != null &&
          longitude != null &&
          latitude.abs() <= 90 &&
          longitude.abs() <= 180) {
        return resolve(LatLng(latitude, longitude));
      }
    }

    return text;
  }
}
