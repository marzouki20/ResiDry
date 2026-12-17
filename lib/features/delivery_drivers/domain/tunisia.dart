import 'package:latlong2/latlong.dart';

/// Tunisia, the only country where ResiDry drivers work.
///
/// The outline is the national boundary from OpenStreetMap (ODbL,
/// © OpenStreetMap contributors), simplified to 126 points. It includes
/// territorial waters, so islands such as Djerba and Kerkennah are inside.
class Tunisia {
  Tunisia._();

  static const countryCode = 'tn';

  /// Map limits: the country plus a small margin.
  static const south = 30.0, north = 37.95, west = 7.3, east = 12.1;

  static const centre = LatLng(34.0, 9.6);

  static const outline = <LatLng>[
    LatLng(33.9051, 7.5220),
    LatLng(33.8365, 7.5462),
    LatLng(33.7976, 7.5245),
    LatLng(33.7508, 7.5884),
    LatLng(33.7274, 7.5645),
    LatLng(33.6492, 7.5919),
    LatLng(33.4247, 7.7366),
    LatLng(33.3274, 7.7492),
    LatLng(33.3236, 7.7778),
    LatLng(33.1881, 7.8322),
    LatLng(33.0998, 8.1173),
    LatLng(33.0498, 8.1161),
    LatLng(32.8235, 8.3226),
    LatLng(32.5026, 8.3568),
    LatLng(32.0942, 9.0711),
    LatLng(30.2291, 9.5592),
    LatLng(30.3562, 9.9080),
    LatLng(30.7043, 10.2190),
    LatLng(30.8950, 10.3043),
    LatLng(31.0408, 10.2751),
    LatLng(31.0913, 10.2941),
    LatLng(31.4787, 10.1339),
    LatLng(31.6724, 10.2763),
    LatLng(31.7405, 10.3861),
    LatLng(31.7408, 10.5268),
    LatLng(31.8793, 10.6349),
    LatLng(31.9163, 10.6126),
    LatLng(31.9609, 10.6340),
    LatLng(31.9981, 10.7951),
    LatLng(32.1053, 10.8614),
    LatLng(32.4086, 11.5489),
    LatLng(32.4545, 11.5950),
    LatLng(32.5192, 11.5999),
    LatLng(32.6559, 11.4779),
    LatLng(32.9179, 11.4955),
    LatLng(33.1668, 11.5616),
    LatLng(33.3488, 11.6642),
    LatLng(33.4754, 11.3696),
    LatLng(33.6898, 11.2904),
    LatLng(33.8901, 11.2838),
    LatLng(34.0067, 11.1598),
    LatLng(34.4443, 11.2726),
    LatLng(34.5763, 11.7118),
    LatLng(34.7883, 11.8651),
    LatLng(34.8874, 11.8775),
    LatLng(35.1497, 11.6743),
    LatLng(35.2885, 11.4003),
    LatLng(35.4025, 11.2939),
    LatLng(35.5242, 11.3267),
    LatLng(35.7131, 11.2694),
    LatLng(35.8124, 11.2916),
    LatLng(35.9087, 11.2521),
    LatLng(35.9982, 11.1059),
    LatLng(35.9891, 10.8172),
    LatLng(36.1481, 10.7146),
    LatLng(36.2133, 10.7279),
    LatLng(36.3351, 11.0053),
    LatLng(36.6194, 11.1836),
    LatLng(36.7685, 11.3559),
    LatLng(36.9002, 11.3840),
    LatLng(37.1140, 11.3130),
    LatLng(37.1997, 11.2518),
    LatLng(37.2741, 11.1298),
    LatLng(37.3350, 10.8772),
    LatLng(37.3802, 10.3782),
    LatLng(37.4808, 10.3279),
    LatLng(37.5527, 10.1888),
    LatLng(37.5152, 9.9700),
    LatLng(37.5400, 9.6435),
    LatLng(37.4959, 9.4818),
    LatLng(37.4930, 9.3215),
    LatLng(37.4395, 9.1847),
    LatLng(37.5346, 9.2100),
    LatLng(37.6365, 9.1901),
    LatLng(37.7415, 9.0628),
    LatLng(37.7528, 8.8819),
    LatLng(37.6450, 8.6973),
    LatLng(37.5286, 8.6204),
    LatLng(37.4214, 8.6360),
    LatLng(37.3302, 8.7287),
    LatLng(37.2928, 8.8689),
    LatLng(37.1698, 8.7333),
    LatLng(37.1430, 8.5905),
    LatLng(36.9157, 8.6540),
    LatLng(36.8538, 8.6250),
    LatLng(36.8299, 8.6782),
    LatLng(36.7732, 8.5725),
    LatLng(36.7595, 8.4299),
    LatLng(36.6973, 8.4875),
    LatLng(36.6181, 8.4492),
    LatLng(36.4969, 8.1537),
    LatLng(36.4481, 8.2089),
    LatLng(36.4462, 8.3549),
    LatLng(36.4119, 8.4097),
    LatLng(36.3524, 8.3768),
    LatLng(36.3049, 8.3911),
    LatLng(36.2645, 8.3379),
    LatLng(36.2324, 8.3547),
    LatLng(36.1744, 8.3070),
    LatLng(36.0970, 8.3460),
    LatLng(36.0402, 8.2969),
    LatLng(35.8865, 8.2535),
    LatLng(35.7307, 8.2643),
    LatLng(35.6698, 8.3560),
    LatLng(35.4874, 8.3854),
    LatLng(35.4142, 8.3155),
    LatLng(35.3151, 8.3115),
    LatLng(35.2450, 8.4088),
    LatLng(35.2398, 8.4765),
    LatLng(35.0987, 8.3572),
    LatLng(34.9481, 8.3153),
    LatLng(34.9211, 8.2452),
    LatLng(34.7669, 8.2838),
    LatLng(34.7328, 8.3242),
    LatLng(34.6879, 8.2406),
    LatLng(34.6548, 8.2808),
    LatLng(34.6035, 8.2110),
    LatLng(34.5780, 8.2222),
    LatLng(34.4053, 7.8565),
    LatLng(34.2092, 7.7966),
    LatLng(34.1706, 7.7228),
    LatLng(34.2009, 7.6515),
    LatLng(34.1147, 7.6030),
    LatLng(34.0694, 7.5334),
    LatLng(34.0146, 7.5604),
    LatLng(33.9051, 7.5220),
  ];

  /// The 24 governorates, at their capital city, for quick picking.
  static const governorates = <Governorate>[
    Governorate('Tunis', 36.8065, 10.1815),
    Governorate('Ariana', 36.8625, 10.1956),
    Governorate('Ben Arous', 36.7531, 10.2189),
    Governorate('La Manouba', 36.8101, 10.0956),
    Governorate('Nabeul', 36.4561, 10.7376),
    Governorate('Zaghouan', 36.4029, 10.1429),
    Governorate('Bizerte', 37.2744, 9.8739),
    Governorate('Béja', 36.7256, 9.1817),
    Governorate('Jendouba', 36.5011, 8.7802),
    Governorate('Le Kef', 36.1742, 8.7049),
    Governorate('Siliana', 36.0849, 9.3708),
    Governorate('Sousse', 35.8256, 10.6084),
    Governorate('Monastir', 35.7643, 10.8113),
    Governorate('Mahdia', 35.5047, 11.0622),
    Governorate('Sfax', 34.7406, 10.7603),
    Governorate('Kairouan', 35.6781, 10.0963),
    Governorate('Kasserine', 35.1676, 8.8365),
    Governorate('Sidi Bouzid', 35.0382, 9.4849),
    Governorate('Gabès', 33.8815, 10.0982),
    Governorate('Médenine', 33.3549, 10.5055),
    Governorate('Tataouine', 32.9297, 10.4518),
    Governorate('Gafsa', 34.425, 8.7842),
    Governorate('Tozeur', 33.9197, 8.1335),
    Governorate('Kébili', 33.7044, 8.969),
  ];

  /// True when the point is in Tunisia (ray casting on [outline]).
  static bool contains(double latitude, double longitude) {
    var inside = false;
    for (var i = 0, j = outline.length - 1; i < outline.length; j = i++) {
      final a = outline[i], b = outline[j];
      final crosses = (a.latitude > latitude) != (b.latitude > latitude);
      if (crosses &&
          longitude <
              (b.longitude - a.longitude) *
                      (latitude - a.latitude) /
                      (b.latitude - a.latitude) +
                  a.longitude) {
        inside = !inside;
      }
    }
    return inside;
  }
}

class Governorate {
  const Governorate(this.name, this.latitude, this.longitude);

  final String name;
  final double latitude;
  final double longitude;
}
