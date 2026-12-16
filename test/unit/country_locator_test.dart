import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding_platform_interface/geocoding_platform_interface.dart'
    as geo;
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:accounts_note/core/services/country_locator.dart';

class _Gps extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission afterRequest = LocationPermission.whileInUse;
  Position? lastKnown;
  bool failCurrent = false;
  int currentCalls = 0;

  static Position at(double lat, double lng) => Position(
    longitude: lng,
    latitude: lat,
    timestamp: DateTime(2026),
    accuracy: 1,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => afterRequest;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => lastKnown;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    currentCalls++;
    if (failCurrent) throw Exception('no fix');
    return at(12.9, 77.6);
  }
}

class _Geocoder extends geo.Geocoding {
  _Geocoder(super.params) : super.implementation();

  static List<geo.Placemark> result = const [];
  static bool fail = false;

  @override
  Future<List<geo.Placemark>> placemarkFromCoordinates(
    double latitude,
    double longitude, {
    Locale? locale,
  }) async {
    if (fail) throw Exception('no geocoder');
    return result;
  }
}

class _Factory extends geo.GeocodingPlatformFactory
    with MockPlatformInterfaceMixin {
  @override
  geo.Geocoding createGeocoding(geo.GeocodingCreationParams params) =>
      _Geocoder(params);
}

void main() {
  late _Gps gps;
  const locator = DeviceCountryLocator();

  setUp(() {
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    geo.GeocodingPlatformFactory.instance = _Factory();
    _Geocoder.fail = false;
    _Geocoder.result = const [geo.Placemark(isoCountryCode: 'in')];
  });

  test('places the user from a recent fix, upper-cased', () async {
    gps.lastKnown = _Gps.at(12.9, 77.6);
    expect(await locator.countryFromLocation(), 'IN');
    expect(gps.currentCalls, 0);
  });

  test('takes a fresh fix when none is stored', () async {
    expect(await locator.countryFromLocation(), 'IN');
    expect(gps.currentCalls, 1);
  });

  test('skips placemarks without a country code', () async {
    _Geocoder.result = const [
      geo.Placemark(isoCountryCode: ''),
      geo.Placemark(),
      geo.Placemark(isoCountryCode: 'de'),
    ];
    expect(await locator.countryFromLocation(), 'DE');
    _Geocoder.result = const [geo.Placemark()];
    expect(await locator.countryFromLocation(), isNull);
  });

  test('location off means no answer', () async {
    gps.enabled = false;
    expect(await locator.countryFromLocation(), isNull);
  });

  test('permission is asked for once, and refusal means no answer', () async {
    gps.permission = LocationPermission.denied;
    gps.afterRequest = LocationPermission.whileInUse;
    expect(await locator.countryFromLocation(), 'IN');
    gps.afterRequest = LocationPermission.denied;
    expect(await locator.countryFromLocation(), isNull);
    gps.permission = LocationPermission.deniedForever;
    expect(await locator.countryFromLocation(), isNull);
    gps.permission = LocationPermission.unableToDetermine;
    expect(await locator.countryFromLocation(), isNull);
  });

  test('a missing fix or geocoder falls back to nothing', () async {
    gps.failCurrent = true;
    expect(await locator.countryFromLocation(), isNull);
    gps.failCurrent = false;
    _Geocoder.fail = true;
    expect(await locator.countryFromLocation(), isNull);
  });

  test('the provider hands out the device locator', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(countryLocatorProvider), isA<DeviceCountryLocator>());
  });
}
