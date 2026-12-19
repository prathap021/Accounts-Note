import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import '../utils/app_log.dart';

/// Where the user is, as a country code ("IN", "DE"), from the phone's
/// approximate location.
///
/// Used once, when the app is first set up, to choose the currency. The
/// phone's geocoder turns the position into a country, and may send it to
/// Google (Android) or Apple (iOS) to do so. The app then drops it: it is
/// never saved or sent to our servers. PRIVACY.md and the Play Data safety
/// form say the same; keep them in step.
abstract class CountryLocator {
  /// Null when location is off, not allowed, or cannot be placed.
  Future<String?> countryFromLocation();
}

class DeviceCountryLocator implements CountryLocator {
  const DeviceCountryLocator();

  static const _timeout = Duration(seconds: 12);

  @override
  Future<String?> countryFromLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever ||
          permission == LocationPermission.unableToDetermine) {
        return null;
      }

      // A recent fix is enough to know the country, and instant.
      final position =
          await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: _timeout,
            ),
          );
      final places = await Geocoding()
          .placemarkFromCoordinates(position.latitude, position.longitude)
          .timeout(_timeout);
      for (final place in places) {
        final code = place.isoCountryCode;
        if (code != null && code.isNotEmpty) return code.toUpperCase();
      }
      return null;
    } catch (e) {
      // No fix, no geocoder (some devices without Google services), no
      // network for the lookup: fall back to the phone's region.
      appLog('Country from location unavailable: $e');
      return null;
    }
  }
}

final countryLocatorProvider = Provider<CountryLocator>((ref) {
  return const DeviceCountryLocator();
});
