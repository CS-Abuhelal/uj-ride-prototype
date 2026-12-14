// Maps: meeting point preview, the trip map, choosing a point on the map and opening
// a point in Google Maps. Without a Maps key the app shows the place as text.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart'
    show CameraPosition, GoogleMap, LatLng, Marker, MarkerId, WebGestureHandling;
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../config.dart';
import '../style.dart';
import '../widgets.dart';

typedef MapPoint = LatLng;

// Default map centre (Jeddah).
const MapPoint jeddahCenter = LatLng(21.5850, 39.1750);

MapPoint? pointOf(dynamic lat, dynamic lng) {
  final a = lat is num ? lat.toDouble() : double.tryParse('${lat ?? ''}');
  final b = lng is num ? lng.toDouble() : double.tryParse('${lng ?? ''}');
  if (a == null || b == null) return null;
  if (a < -90 || a > 90 || b < -180 || b > 180) return null;
  return LatLng(a, b);
}

// Link that opens the point in Google Maps for directions.
Uri googleMapsLink(MapPoint point) {
  return Uri.parse(
    'https://www.google.com/maps/search/?api=1&query=${point.latitude.toStringAsFixed(6)},${point.longitude.toStringAsFixed(6)}',
  );
}

Future<void> openInGoogleMaps(BuildContext context, MapPoint point) async {
  var opened = false;
  try {
    opened = await launchUrl(googleMapsLink(point), mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    await showError(context, 'Could Not Open Google Maps');
  }
}

Future<void> openTripMap(BuildContext context, dynamic tripId, String title) async {
  MapPoint? point;
  String place = '';
  try {
    final trip = await db.from('trips').select('meeting_point, meeting_lat, meeting_lng').eq('trip_id', tripId as Object).single();
    point = pointOf(trip['meeting_lat'], trip['meeting_lng']);
    place = (trip['meeting_point'] ?? '').toString();
  } catch (e) {
    if (context.mounted) await showError(context, errorText(e));
    return;
  }
  if (!context.mounted) return;
  if (point == null) {
    await showError(
      context,
      'No Map Location',
      detail: 'The driver did not mark the meeting point on the map. Use the written meeting point or ask in the trip chat.',
    );
    return;
  }
  if (!googleMapsReady) {
    await openInGoogleMaps(context, point);
    return;
  }
  await Navigator.push<void>(context, pageRoute<void>(TripMapScreen(title: title, place: place, point: point)));
}

class MapPin extends StatelessWidget {
  const MapPin({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(
      CupertinoIcons.placemark_fill,
      size: size,
      color: Palette.red,
      shadows: const [Shadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 2))],
    );
  }
}

class CenterPin extends StatelessWidget {
  const CenterPin({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: Center(
        child: Padding(
          padding: EdgeInsets.only(bottom: 44),
          child: MapPin(),
        ),
      ),
    );
  }
}

class MapPreview extends StatelessWidget {
  const MapPreview({super.key, required this.point, required this.onTap, this.height = 150});

  final MapPoint point;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: GoogleMap(
                initialCameraPosition: CameraPosition(target: point, zoom: 15),
                onTap: (_) => onTap(),
                webGestureHandling: WebGestureHandling.none,
                scrollGesturesEnabled: false,
                zoomGesturesEnabled: false,
                rotateGesturesEnabled: false,
                tiltGesturesEnabled: false,
                zoomControlsEnabled: false,
                compassEnabled: false,
                mapToolbarEnabled: false,
                myLocationButtonEnabled: false,
              ),
            ),
            const Positioned.fill(child: CenterPin()),
          ],
        ),
      ),
    );
  }
}

// Shows the meeting point of a trip.
class TripMapScreen extends StatelessWidget {
  const TripMapScreen({super.key, required this.title, required this.place, required this.point});

  final String title;
  final String place;
  final MapPoint point;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CupertinoNavigationBar(
        middle: Text(title, overflow: TextOverflow.ellipsis),
        backgroundColor: Palette.bar,
        transitionBetweenRoutes: false,
      ),
      body: Column(
        children: [
          Expanded(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: point, zoom: 16),
              markers: <Marker>{
                Marker(markerId: const MarkerId('meeting-point'), position: point),
              },
              rotateGesturesEnabled: false,
              tiltGesturesEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              myLocationButtonEnabled: false,
            ),
          ),
          BottomBar(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (place.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        const Icon(CupertinoIcons.placemark_fill, size: 18, color: Palette.red),
                        const SizedBox(width: 8),
                        Expanded(child: Text(place, style: Txt.subhead)),
                      ],
                    ),
                  ),
                PrimaryButton(
                  'Open in Google Maps',
                  icon: CupertinoIcons.arrow_up_right_square,
                  onPressed: () => openInGoogleMaps(context, point),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Lets the driver move the map until the pin is on the meeting point.
class MapPickScreen extends StatefulWidget {
  const MapPickScreen({
    super.key,
    this.initial,
    this.title = 'Meeting Point',
    this.hint = 'Move the map until the pin is on the place where passengers should wait.',
  });

  final MapPoint? initial;
  final String title;
  final String hint;

  @override
  State<MapPickScreen> createState() => _MapPickScreenState();
}

class _MapPickScreenState extends State<MapPickScreen> {
  late MapPoint center;

  @override
  void initState() {
    super.initState();
    center = widget.initial ?? jeddahCenter;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CupertinoNavigationBar(
        middle: Tx(widget.title),
        backgroundColor: Palette.bar,
        transitionBetweenRoutes: false,
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: widget.initial ?? jeddahCenter,
                      zoom: widget.initial == null ? 12 : 16,
                    ),
                    onCameraMove: (position) => center = position.target,
                    rotateGesturesEnabled: false,
                    tiltGesturesEnabled: false,
                    compassEnabled: false,
                    mapToolbarEnabled: false,
                    myLocationButtonEnabled: false,
                  ),
                ),
                const Positioned.fill(child: CenterPin()),
              ],
            ),
          ),
          BottomBar(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Tx(
                    widget.hint,
                    textAlign: TextAlign.center,
                    style: Txt.footnote,
                  ),
                ),
                PrimaryButton(
                  'Use This Location',
                  icon: CupertinoIcons.checkmark_alt,
                  onPressed: () => Navigator.pop(context, center),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
