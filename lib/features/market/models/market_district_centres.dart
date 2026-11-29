import 'package:cloud_firestore/cloud_firestore.dart';

// District representative points from the GeoNames Sri Lanka ADM2 dataset.
// https://download.geonames.org/export/dump/LK.zip (CC BY 4.0)
const marketDistrictCentres = {
  'Ampara': GeoPoint(7.0833, 81.75),
  'Anuradhapura': GeoPoint(8.33333, 80.5),
  'Badulla': GeoPoint(6.98472, 81.05639),
  'Batticaloa': GeoPoint(7.75, 81.4997),
  'Colombo': GeoPoint(6.8664, 80.0166),
  'Galle': GeoPoint(6.25, 80.25),
  'Gampaha': GeoPoint(7.1333, 80.0),
  'Hambantota': GeoPoint(6.2544, 81.1111),
  'Jaffna': GeoPoint(9.75, 80.08333),
  'Kalutara': GeoPoint(6.6031, 80.1026),
  'Kandy': GeoPoint(7.3044, 80.7073),
  'Kegalle': GeoPoint(7.1167, 80.3333),
  'Kilinochchi': GeoPoint(9.39487, 80.40894),
  'Kurunegala': GeoPoint(7.75, 80.25),
  'Mannar': GeoPoint(8.86667, 80.08333),
  'Matale': GeoPoint(7.6598, 80.7073),
  'Matara': GeoPoint(6.1329, 80.528),
  'Monaragala': GeoPoint(6.66667, 81.33333),
  'Mullaitivu': GeoPoint(9.25, 80.5499),
  'Nuwara Eliya': GeoPoint(6.9785, 80.7133),
  'Polonnaruwa': GeoPoint(8.0, 81.0),
  'Puttalam': GeoPoint(8.0454, 79.9319),
  'Ratnapura': GeoPoint(6.5831, 80.5833),
  'Trincomalee': GeoPoint(8.58333, 81.08333),
  'Vavuniya': GeoPoint(8.86134, 80.47576),
};
