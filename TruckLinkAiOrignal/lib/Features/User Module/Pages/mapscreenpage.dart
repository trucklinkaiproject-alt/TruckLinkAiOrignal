import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/savedAddressModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';

class MapPickerScreen extends StatefulWidget {
  final LatLng? initialLocation;
  final String? initialTitle;
  final Future<ReverseGeocodeResult> Function(double lat, double lng)?
      reverseGeocodeOverride;

  const MapPickerScreen({
    super.key,
    this.initialLocation,
    this.initialTitle,
    this.reverseGeocodeOverride,
  });

  @override
  State<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends State<MapPickerScreen> {
  final MapController mapController = MapController();
  final TextEditingController searchController = TextEditingController();


  static const double kMinSafeZoom = 4.5;
  static const double kMaxSafeZoom = 18.0;


  late LatLng selectedLocation;
  LatLng? _resolvedCoordinates;
  String addressTitle = "Finding location address...";
  String addressSubtitle = "Resolving readable street and area details";
  LocationModel? currentLocationData;

  bool loadingSearch = false;
  bool isReverseGeocoding = false;
  bool hasReverseGeocodeError = false;
  String? reverseGeocodeErrorMessage;
  List<_NominatimSearchResult> searchResults = [];
  bool showSearchResults = false;
  Timer? _debounceTimer;
  Timer? _geocodeDebounceTimer;
  int _geocodeRequestId = 0;

  bool get _canConfirmLocation {
    if (isReverseGeocoding || hasReverseGeocodeError) return false;
    final loc = currentLocationData;
    final resolved = _resolvedCoordinates;
    if (loc == null || resolved == null) return false;
    if (resolved.latitude != selectedLocation.latitude ||
        resolved.longitude != selectedLocation.longitude) {
      return false;
    }
    if (!ReverseGeocodingService.areValidCoordinates(
      loc.latitude,
      loc.longitude,
    )) {
      return false;
    }
    return ReverseGeocodingService.isValidReadableAddress(loc.address);
  }

  @override
  void initState() {
    super.initState();
    selectedLocation = widget.initialLocation ?? const LatLng(34.1688, 73.2215);
    if (widget.initialTitle != null && widget.initialTitle!.isNotEmpty) {
      addressTitle = widget.initialTitle!;
    }


    if (widget.initialLocation == null) {
      getCurrentLocation();
    } else {
      reverseGeocode(selectedLocation);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _geocodeDebounceTimer?.cancel();
    searchController.dispose();
    mapController.dispose();
    super.dispose();
  }

  void reverseGeocodeDebounced(LatLng point) {
    _geocodeDebounceTimer?.cancel();
    // Immediately invalidate any in-flight lookup and block confirmation
    // until this newest selection resolves a valid readable address.
    ++_geocodeRequestId;
    if (mounted) {
      setState(() {
        isReverseGeocoding = true;
        hasReverseGeocodeError = false;
        reverseGeocodeErrorMessage = null;
        currentLocationData = null;
        _resolvedCoordinates = null;
        addressTitle = "Finding location address...";
        addressSubtitle = "Resolving readable street and area details";
      });
    }
    _geocodeDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        reverseGeocode(point);
      }
    });
  }


  static Map<String, dynamic> _parseNominatimAddress(Map<String, dynamic> data) {
    final addr = (data['address'] as Map<String, dynamic>?) ?? {};

    final String displayName = (data['display_name'] as String?) ?? '';
    final String amenity = (addr['amenity'] as String?) ?? '';
    final String building = (addr['building'] as String?) ?? '';
    final String shop = (addr['shop'] as String?) ?? '';
    final String office = (addr['office'] as String?) ?? '';
    final String tourism = (addr['tourism'] as String?) ?? '';
    final String road = (addr['road'] as String?) ?? (addr['street'] as String?) ?? '';
    final String neighbourhood = (addr['neighbourhood'] as String?) ?? (addr['suburb'] as String?) ?? '';
    final String city = (addr['city'] as String?) ??
        (addr['town'] as String?) ??
        (addr['village'] as String?) ??
        (addr['municipality'] as String?) ??
        '';
    final String district = (addr['district'] as String?) ?? (addr['county'] as String?) ?? '';
    final String state = (addr['state'] as String?) ?? (addr['province'] as String?) ?? '';
    final String postcode = (addr['postcode'] as String?) ?? '';
    final String country = (addr['country'] as String?) ?? '';
    final String type = (data['type'] as String?) ?? (data['class'] as String?) ?? '';


    String title = '';
    if (data['name'] != null && (data['name'] as String).isNotEmpty) {
      title = data['name'];
    } else if (amenity.isNotEmpty) {
      title = amenity;
    } else if (building.isNotEmpty) {
      title = building;
    } else if (shop.isNotEmpty) {
      title = shop;
    } else if (office.isNotEmpty) {
      title = office;
    } else if (tourism.isNotEmpty) {
      title = tourism;
    } else if (road.isNotEmpty) {
      title = road;
    } else if (neighbourhood.isNotEmpty) {
      title = neighbourhood;
    } else if (city.isNotEmpty) {
      title = city;
    } else if (district.isNotEmpty) {
      title = district;
    } else {
      title = displayName.split(',').first.trim();
    }


    final List<String> subtitleParts = [];
    if (road.isNotEmpty && title != road) subtitleParts.add(road);
    if (neighbourhood.isNotEmpty && title != neighbourhood) subtitleParts.add(neighbourhood);
    if (city.isNotEmpty && title != city) subtitleParts.add(city);
    if (district.isNotEmpty && title != district && city != district) subtitleParts.add(district);
    if (state.isNotEmpty && title != state) subtitleParts.add(state);

    String subtitle = subtitleParts.join(', ');
    if (subtitle.isEmpty) {
      subtitle = displayName;
    }

    return {
      'title': title,
      'subtitle': subtitle,
      'display_name': displayName,
      'road': road,
      'neighbourhood': neighbourhood,
      'city': city.isNotEmpty ? city : (district.isNotEmpty ? district : state),
      'district': district,
      'state': state,
      'postcode': postcode,
      'country': country,
      'place_type': type,
      'building': building,
      'amenity': amenity,
    };
  }


  Future<void> reverseGeocode(LatLng point) async {
    final int currentRequestId = ++_geocodeRequestId;
    if (!mounted) return;

    if (!ReverseGeocodingService.areValidCoordinates(
      point.latitude,
      point.longitude,
    )) {
      _setGeocodeFailure(
        point,
        "Invalid coordinates selected. Please select another location.",
      );
      return;
    }

    setState(() {
      isReverseGeocoding = true;
      hasReverseGeocodeError = false;
      reverseGeocodeErrorMessage = null;
      currentLocationData = null;
      _resolvedCoordinates = null;
      addressTitle = "Finding location address...";
      addressSubtitle = "Resolving readable street and area details";
    });

    try {
      final result = widget.reverseGeocodeOverride != null
          ? await widget.reverseGeocodeOverride!(
              point.latitude,
              point.longitude,
            )
          : await ReverseGeocodingService().reverseGeocode(
              point.latitude,
              point.longitude,
              isBackgroundTracking: false,
            );

      if (!mounted || currentRequestId != _geocodeRequestId) return;
      if (selectedLocation.latitude != point.latitude ||
          selectedLocation.longitude != point.longitude) {
        return;
      }

      final String rawAddress = result.subtitle.trim().isNotEmpty
          ? result.subtitle.trim()
          : (result.address.trim().isNotEmpty
              ? result.address.trim()
              : result.displayName.trim());

      if (!result.isFallback &&
          ReverseGeocodingService.isValidReadableAddress(rawAddress)) {
        final String finalTitle = result.title.trim().isNotEmpty
            ? result.title.trim()
            : rawAddress.split(',').first.trim();
        final String finalCity = result.city.trim().isNotEmpty
            ? result.city.trim()
            : finalTitle;

        final resolvedModel = LocationModel(
          city: finalCity,
          address: rawAddress,
          latitude: point.latitude,
          longitude: point.longitude,
          displayName: result.displayName.trim().isNotEmpty
              ? result.displayName.trim()
              : rawAddress,
          country: result.country.trim().isNotEmpty
              ? result.country.trim()
              : null,
        );

        setState(() {
          currentLocationData = resolvedModel;
          _resolvedCoordinates = point;
          isReverseGeocoding = false;
          hasReverseGeocodeError = false;
          reverseGeocodeErrorMessage = null;
          addressTitle = finalTitle;
          addressSubtitle = rawAddress;
        });
      } else {
        _setGeocodeFailure(point, result.notice);
      }
    } catch (e) {
      debugPrint("Reverse geocode error: $e");
      if (mounted &&
          currentRequestId == _geocodeRequestId &&
          selectedLocation.latitude == point.latitude &&
          selectedLocation.longitude == point.longitude) {
        _setGeocodeFailure(point, null);
      }
    }
  }

  void _setGeocodeFailure(LatLng point, String? notice) {
    final String message = (notice != null && notice.trim().isNotEmpty)
        ? notice.trim()
        : "Unable to identify this location. Please select another location or try again.";
    currentLocationData = null;
    _resolvedCoordinates = null;
    if (mounted) {
      setState(() {
        isReverseGeocoding = false;
        hasReverseGeocodeError = true;
        reverseGeocodeErrorMessage = message;
        addressTitle = "Address unavailable";
        addressSubtitle = message;
      });
    }
  }


  Future<void> getCurrentLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Location services are disabled on your device.")),
          );
        }
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Location permissions are permanently denied.")),
          );
        }
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );

      if (!mounted) return;

      final current = LatLng(position.latitude, position.longitude);

      setState(() {
        selectedLocation = current;
      });

      mapController.move(current, 16.0);
      await reverseGeocode(current);
    } catch (e) {
      debugPrint("getCurrentLocation error: $e");
    }
  }


  void onSearchTextChanged(String text) {
    _debounceTimer?.cancel();
    if (text.trim().length < 2) {
      setState(() {
        searchResults = [];
        showSearchResults = false;
      });
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 450), () {
      executeSearch(text.trim());
    });
  }

  Future<void> executeSearch(String query) async {
    if (query.isEmpty) return;

    setState(() {
      loadingSearch = true;
      showSearchResults = true;
    });

    try {
      final url = Uri.parse(
        "https://nominatim.openstreetmap.org/search"
        "?q=${Uri.encodeComponent(query)}"
        "&format=jsonv2"
        "&addressdetails=1"
        "&countrycodes=pk"
        "&limit=10",
      );

      final Map<String, String> searchHeaders = {
        "Accept": "application/json",
        "Accept-Language": "en",
      };
      if (!kIsWeb) {
        searchHeaders["User-Agent"] = "TruckLinkAI-LocationPicker/1.0";
      }

      final response = await http.get(
        url,
        headers: searchHeaders,
      ).timeout(const Duration(seconds: 9));

      if (!mounted) return;

      final String trimmedBody = response.body.trimLeft();
      if (response.statusCode == 200 && !trimmedBody.startsWith('<')) {
        final List<dynamic> data = jsonDecode(response.body);
        final List<_NominatimSearchResult> results = [];

        for (var item in data) {
          final double? lat = double.tryParse(item['lat'].toString());
          final double? lon = double.tryParse(item['lon'].toString());
          if (lat == null || lon == null) continue;

          final parsed = _parseNominatimAddress(item as Map<String, dynamic>);
          final String type = (item['type'] ?? item['class'] ?? 'place').toString();

          results.add(_NominatimSearchResult(
            title: parsed['title'],
            subtitle: parsed['subtitle'],
            displayName: parsed['display_name'],
            latLng: LatLng(lat, lon),
            placeType: type,
            parsedData: parsed,
          ));
        }


        results.sort((a, b) {
          int scoreA = _getTypePriority(a.placeType);
          int scoreB = _getTypePriority(b.placeType);
          return scoreA.compareTo(scoreB);
        });

        setState(() {
          searchResults = results;
        });
      } else {
        setState(() {
          searchResults = [];
        });
      }
    } catch (e) {
      debugPrint("Search location error: $e");
      if (mounted) {
        setState(() {
          searchResults = [];
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          loadingSearch = false;
        });
      }
    }
  }

  int _getTypePriority(String type) {
    final t = type.toLowerCase();
    if (t.contains('university') || t.contains('college') || t.contains('school') || t.contains('hospital')) return 1;
    if (t.contains('building') || t.contains('shop') || t.contains('amenity') || t.contains('commercial')) return 2;
    if (t.contains('road') || t.contains('street') || t.contains('highway') || t.contains('chowk')) return 3;
    if (t.contains('neighbourhood') || t.contains('suburb') || t.contains('village') || t.contains('town')) return 4;
    if (t.contains('city') || t.contains('district')) return 5;
    if (t.contains('state') || t.contains('province') || t.contains('country')) return 6;
    return 7;
  }


  void selectSearchResult(_NominatimSearchResult result) {
    FocusScope.of(context).unfocus();
    _geocodeDebounceTimer?.cancel();
    searchController.text = result.title;

    final LatLng point = result.latLng;
    setState(() {
      selectedLocation = point;
      _resolvedCoordinates = null;
      currentLocationData = null;
      isReverseGeocoding = true;
      hasReverseGeocodeError = false;
      reverseGeocodeErrorMessage = null;
      addressTitle = "Finding location address...";
      addressSubtitle = result.subtitle.isNotEmpty
          ? result.subtitle
          : "Resolving readable street and area details";
      showSearchResults = false;
    });

    mapController.move(point, 16.0);
    reverseGeocode(point);
  }


  void confirmLocation() {
    if (!_canConfirmLocation) return;
    Navigator.pop(context, currentLocationData!);
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Stack(
          children: [

            FlutterMap(
              mapController: mapController,
              options: MapOptions(
                initialCenter: selectedLocation,
                initialZoom: 15.0,
                minZoom: kMinSafeZoom,
                maxZoom: kMaxSafeZoom,


                // Center constraint keeps camera center within world boundaries
                // without returning null on wide viewports (preventing zoom-out assertion crashes)
                cameraConstraint: CameraConstraint.containCenter(
                  bounds: LatLngBounds(
                    const LatLng(-85.0, -180.0),
                    const LatLng(85.0, 180.0),
                  ),
                ),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (tapPosition, point) {

                  setState(() {
                    selectedLocation = point;
                    showSearchResults = false;
                  });
                  reverseGeocodeDebounced(point);
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: "com.trucklinkai.app",
                  maxNativeZoom: 18,
                  maxZoom: 19,
                  minZoom: 1,
                  keepBuffer: 1,
                  panBuffer: 0,
                  errorTileCallback: (tile, error, stackTrace) {
                    debugPrint("Tile loading issue at ${tile.coordinates}: $error");
                  },
                ),
                const SimpleAttributionWidget(
                  source: Text('© OpenStreetMap contributors'),
                ),

                MarkerLayer(
                  markers: [
                    Marker(
                      point: selectedLocation,
                      width: 50,
                      height: 50,
                      alignment: Alignment.topCenter,
                      child: const Icon(
                        Icons.location_pin,
                        size: 50,
                        color: Appcolors.primaryBlue,
                      ),
                    ),
                  ],
                ),
              ],
            ),


            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _RoundIconButton(
                        icon: Icons.arrow_back,
                        onTap: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: HciModulePalette.of(context).surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: HciModulePalette.of(context).border,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              const SizedBox(width: 14),
                              Icon(
                                Icons.search_rounded,
                                size: 20,
                                color: HciModulePalette.of(context).textMuted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: searchController,
                                  style: AppTextStyles.body(
                                    size: 13.5,
                                    weight: FontWeight.w600,
                                    color: HciModulePalette.of(context).textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    filled: false,
                                    hintText: 'Search college, hospital, road, POI...',
                                    hintStyle: AppTextStyles.body(
                                      size: 13,
                                      color: HciModulePalette.of(context).textMuted,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    isCollapsed: true,
                                  ),
                                  onChanged: onSearchTextChanged,
                                  onSubmitted: (val) => executeSearch(val.trim()),
                                ),
                              ),
                              if (searchController.text.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    searchController.clear();
                                    setState(() {
                                      searchResults = [];
                                      showSearchResults = false;
                                    });
                                  },
                                ),
                              if (loadingSearch)
                                const Padding(
                                  padding: EdgeInsets.only(right: 14),
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(Appcolors.primaryBlue),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),


                  if (showSearchResults && searchResults.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      constraints: const BoxConstraints(maxHeight: 260),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          shrinkWrap: true,
                          itemCount: searchResults.length,
                          separatorBuilder: (ctx, i) => Divider(
                            height: 1,
                            thickness: 0.8,
                            color: Colors.grey[200],
                          ),
                          itemBuilder: (context, index) {
                            final item = searchResults[index];
                            return ListTile(
                              dense: true,
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Appcolors.primaryBlue.withValues(alpha: 0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _getIconForType(item.placeType),
                                  size: 18,
                                  color: Appcolors.primaryBlue,
                                ),
                              ),
                              title: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              subtitle: Text(
                                item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                              trailing: const Icon(
                                Icons.arrow_outward_rounded,
                                size: 16,
                                color: Colors.grey,
                              ),
                              onTap: () => selectSearchResult(item),
                            );
                          },
                        ),
                      ),
                    ),

                  if (showSearchResults && !loadingSearch && searchResults.isEmpty && searchController.text.trim().length >= 2)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline_rounded, color: Colors.amber[800], size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "No exact match in OSM. You can move the pin on the map manually to pick your exact spot.",
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey[700],
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),


            Positioned(
              right: 16,
              bottom: 230,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FloatingActionButton.small(
                    heroTag: "map_zoom_in_fab",
                    backgroundColor: Theme.of(context).cardColor,
                    foregroundColor: Appcolors.primaryBlue,
                    elevation: 3,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    onPressed: () {
                      final currentZoom = mapController.camera.zoom;
                      if (currentZoom < kMaxSafeZoom) {
                        mapController.move(mapController.camera.center, (currentZoom + 1.0).clamp(kMinSafeZoom, kMaxSafeZoom));
                      }
                    },
                    child: const Icon(Icons.add, size: 20),
                  ),
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: "map_zoom_out_fab",
                    backgroundColor: Theme.of(context).cardColor,
                    foregroundColor: Appcolors.primaryBlue,
                    elevation: 3,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    onPressed: () {
                      final currentZoom = mapController.camera.zoom;
                      if (currentZoom > kMinSafeZoom) {
                        mapController.move(mapController.camera.center, (currentZoom - 1.0).clamp(kMinSafeZoom, kMaxSafeZoom));
                      }
                    },
                    child: const Icon(Icons.remove, size: 20),
                  ),
                  const SizedBox(height: 12),
                  FloatingActionButton(
                    heroTag: "map_my_location_fab",
                    backgroundColor: Theme.of(context).cardColor,
                    foregroundColor: Appcolors.primaryBlue,
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    onPressed: getCurrentLocation,
                    child: const Icon(Icons.my_location_rounded, size: 24),
                  ),
                ],
              ),
            ),


            Positioned(
              bottom: 18,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (hasReverseGeocodeError
                                    ? Colors.red
                                    : Appcolors.primaryBlue)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: isReverseGeocoding
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: Padding(
                                    padding: EdgeInsets.all(2),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Appcolors.primaryBlue,
                                    ),
                                  ),
                                )
                              : Icon(
                                  hasReverseGeocodeError
                                      ? Icons.location_off_rounded
                                      : Icons.location_on_rounded,
                                  color: hasReverseGeocodeError
                                      ? Colors.red
                                      : Appcolors.primaryBlue,
                                  size: 24,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isReverseGeocoding
                                    ? "Finding location address..."
                                    : addressTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: hasReverseGeocodeError
                                      ? Colors.red.shade700
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isReverseGeocoding
                                    ? "Resolving readable street and area details"
                                    : addressSubtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: hasReverseGeocodeError
                                      ? Colors.red.shade600
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.65),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (hasReverseGeocodeError && !isReverseGeocoding)
                          TextButton.icon(
                            onPressed: () => reverseGeocode(selectedLocation),
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text(
                              "Retry",
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: Appcolors.primaryBlue,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                          ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white.withValues(alpha: 0.06)
                            : const Color(0xFFF4F6F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.gps_fixed, size: 14, color: Appcolors.secondaryPurple),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              "Lat: ${selectedLocation.latitude.toStringAsFixed(6)}   •   Lng: ${selectedLocation.longitude.toStringAsFixed(6)}",
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Appcolors.secondaryPurple,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Appcolors.primaryBlue,
                          side: BorderSide(
                            color: Appcolors.primaryBlue.withValues(alpha: 0.45),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                        onPressed: () async {
                          final navigator = Navigator.of(context);
                          final picked = await navigator.push<SavedAddressModel>(
                            MaterialPageRoute(
                              builder: (_) => const SavedAddressesPage(
                                isPickerMode: true,
                                pickerTitle: 'Choose Saved Address',
                              ),
                            ),
                          );
                          if (picked != null && mounted) {
                            final loc = picked.toLocationModel();
                            if (ReverseGeocodingService.areValidCoordinates(
                                  loc.latitude,
                                  loc.longitude,
                                ) &&
                                ReverseGeocodingService.isValidReadableAddress(
                                  loc.address,
                                )) {
                              navigator.pop(loc);
                            } else {
                              setState(() {
                                selectedLocation = LatLng(
                                  loc.latitude,
                                  loc.longitude,
                                );
                              });
                              mapController.move(selectedLocation, 16.0);
                              reverseGeocode(selectedLocation);
                            }
                          }
                        },
                        icon: const Icon(Icons.bookmark_outline_rounded, size: 18),
                        label: const Text(
                          "Choose Saved Address",
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Appcolors.primaryBlue,
                          disabledBackgroundColor:
                              Colors.grey.withValues(alpha: 0.35),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(26),
                          ),
                        ),
                        onPressed: _canConfirmLocation ? confirmLocation : null,
                        child: Text(
                          isReverseGeocoding
                              ? "Resolving Address..."
                              : "Confirm Location",
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: _canConfirmLocation
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getIconForType(String type) {
    final t = type.toLowerCase();
    if (t.contains('university') || t.contains('college') || t.contains('school')) {
      return Icons.school_rounded;
    }
    if (t.contains('hospital') || t.contains('clinic') || t.contains('pharmacy')) {
      return Icons.local_hospital_rounded;
    }
    if (t.contains('road') || t.contains('street') || t.contains('highway')) {
      return Icons.alt_route_rounded;
    }
    if (t.contains('shop') || t.contains('market') || t.contains('mall')) {
      return Icons.storefront_rounded;
    }
    if (t.contains('building') || t.contains('office') || t.contains('commercial')) {
      return Icons.business_rounded;
    }
    return Icons.place_rounded;
  }
}

class _NominatimSearchResult {
  final String title;
  final String subtitle;
  final String displayName;
  final LatLng latLng;
  final String placeType;
  final Map<String, dynamic> parsedData;

  _NominatimSearchResult({
    required this.title,
    required this.subtitle,
    required this.displayName,
    required this.latLng,
    required this.placeType,
    required this.parsedData,
  });
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _RoundIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(icon, color: p.textPrimary, size: 20),
      ),
    );
  }
}