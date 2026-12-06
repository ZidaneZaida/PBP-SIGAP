import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/network/api_client.dart';
import '../core/network/api_config.dart';
import '../features/evacuation/data/evacuation_location_service.dart';

const locationMethods = {
  'ask': 'Tanya setiap kali',
  'gps': 'Lokasi perangkat',
  'manual': 'Pilih titik di peta',
};
typedef LocationChoice = ({LatLng? point, String source});

class LocationPicker extends StatefulWidget {
  final String purpose;
  final bool optional;
  const LocationPicker({
    super.key,
    required this.purpose,
    this.optional = false,
  });
  @override
  State<LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<LocationPicker> {
  String method = 'ask';
  LatLng? point;
  String? error;
  bool busy = false;
  bool touched = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await ApiClient().get(ApiConfig.preferences);
      if (mounted &&
          !touched &&
          locationMethods.containsKey(p['location_method'])) {
        setState(() => method = p['location_method']);
      }
    } catch (_) {
      if (mounted && !touched) {
        setState(
          () =>
              error = 'Preferensi tidak tersedia. Pilih metode secara manual.',
        );
      }
    }
  }

  Future<void> gps() async {
    setState(() {
      touched = true;
      busy = true;
      point = null;
      error = null;
      method = 'gps';
    });
    final r = await DefaultEvacuationLocationService.instance
        .fetchCurrentLocation();
    if (!mounted) return;
    setState(() {
      busy = false;
      if (r.isFallback) {
        error = 'Lokasi perangkat tidak tersedia. Periksa izin atau pilih titik di peta.';
      } else {
        point = r.position;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pilih lokasi')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.purpose),
          Text('Metode: ${locationMethods[method]}'),
          OutlinedButton(
            onPressed: busy ? null : gps,
            child: Text(busy ? 'Mencari lokasi…' : 'Gunakan lokasi perangkat'),
          ),
          OutlinedButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    touched = true;
                    method = 'manual';
                    point = null;
                    error = null;
                  }),
            child: const Text('Pilih titik di peta'),
          ),
          if (method == 'manual') ...[
            const Text('Ketuk peta untuk memasang atau memindahkan pin.'),
            SizedBox(
              height: 270,
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: const LatLng(-0.9471, 100.3658),
                  initialZoom: 13,
                  onTap: (_, p) => setState(() {
                    touched = true;
                    point = p;
                  }),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'id.sigap.padang.siaga',
                  ),
                  if (point != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: point!,
                          child: const Icon(Icons.location_pin),
                        ),
                      ],
                    ),
                  const SimpleAttributionWidget(
                    source: Text('OpenStreetMap contributors'),
                  ),
                ],
              ),
            ),
          ],
          if (error != null) Text(error!),
          if (point != null)
            Text(
              '${locationMethods[method]}: ${point!.latitude.toStringAsFixed(5)}, ${point!.longitude.toStringAsFixed(5)}',
            ),
          FilledButton(
            onPressed: point == null || busy
                ? null
                : () => Navigator.pop(context, (point: point, source: method)),
            child: Text(
              widget.optional ? 'Kirim dengan titik ini' : 'Gunakan titik ini',
            ),
          ),
          if (widget.optional)
            TextButton(
              onPressed: () => Navigator.pop(context, (
                point: null as LatLng?,
                source: 'none',
              )),
              child: const Text('Kirim tanpa lokasi'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
        ],
      ),
    ),
  );
}
