import 'package:cloud_firestore/cloud_firestore.dart';

const marketDistricts = [
  'Ampara',
  'Anuradhapura',
  'Badulla',
  'Batticaloa',
  'Colombo',
  'Galle',
  'Gampaha',
  'Hambantota',
  'Jaffna',
  'Kalutara',
  'Kandy',
  'Kegalle',
  'Kilinochchi',
  'Kurunegala',
  'Mannar',
  'Matale',
  'Matara',
  'Monaragala',
  'Mullaitivu',
  'Nuwara Eliya',
  'Polonnaruwa',
  'Puttalam',
  'Ratnapura',
  'Trincomalee',
  'Vavuniya',
];

const sriLankaWest = 79.35, sriLankaEast = 82.12;
const sriLankaSouth = 5.78, sriLankaNorth = 9.98;

bool withinSriLankaMap(GeoPoint point) =>
    point.latitude >= sriLankaSouth &&
    point.latitude <= sriLankaNorth &&
    point.longitude >= sriLankaWest &&
    point.longitude <= sriLankaEast;

typedef MarketPickup = ({String label, GeoPoint location});

MarketPickup? readMarketPickup(
  Map<String, dynamic>? data, {
  required String labelField,
}) {
  final label = data?[labelField];
  final location = data?['location'];
  return label is String && label.trim().isNotEmpty && location is GeoPoint
      ? (label: label, location: location)
      : null;
}
