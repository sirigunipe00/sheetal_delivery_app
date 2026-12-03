import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/services/route_service.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';

class DeliveryMap extends StatefulWidget {
  const DeliveryMap({
    super.key,
    required this.address,
    this.latitude,
    this.longitude,
    this.driver,
    this.pinLabel,
  });

  final String address;
  final double? latitude;
  final double? longitude;
  final Position? driver;
  final String? pinLabel;

  @override
  State<DeliveryMap> createState() => _DeliveryMapState();
}

class _DeliveryMapState extends State<DeliveryMap> {
  final MapController _mapController = MapController();
  LatLng? _drop;
  List<LatLng> _routePoints = const [];
  RouteResult? _route;
  bool _loading = true;
  String? _error;
  DateTime? _lastRouteAt;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant DeliveryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.latitude != widget.latitude ||
        oldWidget.longitude != widget.longitude ||
        oldWidget.address != widget.address) {
      _loading = true;
      _error = null;
      _resolve();
      return;
    }
    if (oldWidget.driver?.latitude != widget.driver?.latitude ||
        oldWidget.driver?.longitude != widget.driver?.longitude) {
      _refreshRoute();
    }
  }

  Future<void> _resolve() async {
    final address = widget.address.trim();
    if (address.isNotEmpty) {
      try {
        final marks = await Geocoding().locationFromAddress(address);
        if (!mounted) return;
        if (marks.isNotEmpty) {
          setState(() {
            _drop = LatLng(marks.first.latitude, marks.first.longitude);
            _loading = false;
            _error = null;
          });
          await _refreshRoute(force: true);
          return;
        }
      } catch (_) {}
    }

    if (widget.latitude != null && widget.longitude != null) {
      if (!mounted) return;
      setState(() {
        _drop = LatLng(widget.latitude!, widget.longitude!);
        _loading = false;
        _error = null;
      });
      await _refreshRoute(force: true);
      return;
    }

    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = address.isEmpty
          ? 'This order has no delivery address.'
          : 'Could not place this address on the map. Use Navigate to open Maps.';
    });
  }

  Future<void> _refreshRoute({bool force = false}) async {
    final drop = _drop;
    final driver = widget.driver;
    if (drop == null || driver == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitRoute());
      return;
    }
    final now = DateTime.now();
    if (!force &&
        _lastRouteAt != null &&
        now.difference(_lastRouteAt!).inSeconds < 25) {
      _fitRoute();
      return;
    }
    final result = await RouteService.fetchDrivingRoute(
      from: LatLng(driver.latitude, driver.longitude),
      to: drop,
    );
    if (!mounted) return;
    setState(() {
      _route = result;
      _routePoints = result?.points ?? const [];
      _lastRouteAt = now;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitRoute());
  }

  void _fitRoute() {
    final drop = _drop;
    if (drop == null) return;
    try {
      final points = <LatLng>[
        if (_routePoints.isNotEmpty) ..._routePoints else drop,
        if (widget.driver != null)
          LatLng(widget.driver!.latitude, widget.driver!.longitude),
      ];
      if (points.length == 1) {
        _mapController.move(drop, 15);
        return;
      }
      final bounds = LatLngBounds.fromPoints(points);
      _mapController.fitCamera(
        CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(48)),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 220,
        child: Center(child: DeliveryLoader(label: 'Finding route...')),
      );
    }
    final drop = _drop;
    if (drop == null) {
      return Container(
        height: 120,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4F8),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          _error ?? 'Map unavailable',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    final pinColor =
        widget.pinLabel == 'Store' ? AppColors.purple : AppColors.primary;
    final driverPoint = widget.driver == null
        ? null
        : LatLng(widget.driver!.latitude, widget.driver!.longitude);

    final markers = <Marker>[
      Marker(
        point: drop,
        width: 48,
        height: 48,
        child: Icon(
          widget.pinLabel == 'Store'
              ? Icons.storefront_rounded
              : Icons.location_on,
          color: pinColor,
          size: 42,
        ),
      ),
      if (driverPoint != null)
        Marker(
          point: driverPoint,
          width: 40,
          height: 40,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.purple,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(Icons.two_wheeler, color: Colors.white, size: 20),
          ),
        ),
    ];

    final etaChip = _route == null
        ? null
        : '${_route!.distanceLabel} · ~${_route!.durationMinutes} min';

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 230,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: drop,
                initialZoom: 14,
                onMapReady: _fitRoute,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'in.easycloud.sheetal_partner',
                ),
                if (_routePoints.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _routePoints,
                        color: AppColors.primary.withValues(alpha: 0.9),
                        strokeWidth: 4.5,
                      ),
                    ],
                  )
                else if (driverPoint != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [driverPoint, drop],
                        color: AppColors.primary.withValues(alpha: 0.9),
                        strokeWidth: 4,
                        pattern: const StrokePattern.dotted(spacingFactor: 1.5),
                      ),
                    ],
                  ),
                MarkerLayer(markers: markers),
                RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
            if (etaChip != null)
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Material(
                  color: Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(14),
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Text(
                      etaChip,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.plum,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
