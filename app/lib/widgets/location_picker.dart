import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';
import '../core/network/api_config.dart';
import '../core/theme/app_colors.dart';
import '../features/evacuation/data/evacuation_location_service.dart';

const locationMethods = {
  'ask': 'Tanya setiap kali',
  'gps': 'Lokasi perangkat',
  'manual': 'Pilih titik di peta',
};
typedef LocationChoice = ({LatLng? point, String source});

/// Layar pemilih titik lokasi (GPS perangkat atau ketuk peta manual).
class LocationPicker extends StatefulWidget {
  static const String manualLatPrefsKey = 'sigap_manual_location_lat';
  static const String manualLngPrefsKey = 'sigap_manual_location_lng';
  static const String locationMethodPrefsKey = 'sigap_location_method';

  /// Penanda reaktif setiap kali metode atau titik lokasi pilihan diperbarui.
  static final ValueNotifier<int> locationVersion = ValueNotifier<int>(0);

  final String purpose;
  final bool optional;
  final String? initialMethod;
  final LatLng? initialPoint;

  const LocationPicker({
    super.key,
    required this.purpose,
    this.optional = false,
    this.initialMethod,
    this.initialPoint,
  });

  /// Membaca metode lokasi terakhir yang tersimpan di perangkat ini.
  static Future<String?> loadSavedLocationMethod() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final method = prefs.getString(locationMethodPrefsKey);
      if (method != null && locationMethods.containsKey(method)) {
        return method;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Menyimpan metode lokasi aktif dan memberi sinyal pembaruan ke Beranda/Peta.
  static Future<void> saveLocationMethod(String method) async {
    if (!locationMethods.containsKey(method)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getString(locationMethodPrefsKey);
      if (current == method) return;
      await prefs.setString(locationMethodPrefsKey, method);
      locationVersion.value++;
    } catch (_) {}
  }

  /// Membaca koordinat titik manual terakhir yang disimpan di perangkat ini.
  static Future<LatLng?> loadSavedManualPoint() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble(manualLatPrefsKey);
      final lng = prefs.getDouble(manualLngPrefsKey);
      if (lat == null || lng == null) return null;
      if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
      return LatLng(lat, lng);
    } catch (_) {
      return null;
    }
  }

  /// Menyimpan koordinat titik manual di perangkat agar tampil di Pengaturan, Peta & Cuaca.
  static Future<void> saveManualPoint(LatLng point) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(manualLatPrefsKey, point.latitude);
      await prefs.setDouble(manualLngPrefsKey, point.longitude);
      locationVersion.value++;
    } catch (_) {}
  }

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
    point = widget.initialPoint;
    if (widget.initialMethod != null &&
        locationMethods.containsKey(widget.initialMethod)) {
      method = widget.initialMethod!;
      touched = true;
    } else {
      _loadPreferredMethod();
    }
    _restoreSavedPoint();
  }

  Future<void> _restoreSavedPoint() async {
    final saved = await LocationPicker.loadSavedManualPoint();
    if (!mounted || point != null || saved == null) return;
    if (method == 'manual') {
      setState(() => point = saved);
    }
  }

  Future<void> _loadPreferredMethod() async {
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
          () => error = 'Preferensi tidak tersedia. Pilih metode secara manual.',
        );
      }
    }
  }

  Future<void> _useGps() async {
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
        error =
            'Lokasi perangkat tidak tersedia. Periksa izin atau pilih titik di peta.';
      } else {
        point = r.position;
      }
    });
  }

  Future<void> _confirmPoint() async {
    if (point == null) return;
    if (method == 'manual') {
      await LocationPicker.saveManualPoint(point!);
      await LocationPicker.saveLocationMethod('manual');
    } else if (method == 'gps') {
      await LocationPicker.saveLocationMethod('gps');
    }
    if (!mounted) return;
    Navigator.pop(context, (point: point, source: method));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.backgroundCream,
        appBar: AppBar(
          title: Text(
            'Pilih lokasi',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryDarkest,
            ),
          ),
          backgroundColor: AppColors.backgroundCream,
          surfaceTintColor: Colors.transparent,
          foregroundColor: AppColors.primaryDarkest,
          elevation: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.borderLight),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                widget.purpose,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  color: AppColors.textSlate,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Metode: ${locationMethods[method]}',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDarkest,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : _useGps,
                      icon: const Icon(Icons.gps_fixed_rounded, size: 18),
                      label: Text(
                        busy ? 'Mencari…' : 'Gunakan lokasi perangkat',
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryDark,
                        side: const BorderSide(color: AppColors.borderLight),
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                                touched = true;
                                method = 'manual';
                                error = null;
                              }),
                      icon: const Icon(Icons.map_outlined, size: 18),
                      label: const Text(
                        'Pilih titik di peta',
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: method == 'manual'
                            ? Colors.white
                            : AppColors.primaryDark,
                        backgroundColor: method == 'manual'
                            ? AppColors.primaryDark
                            : Colors.white,
                        side: BorderSide(
                          color: method == 'manual'
                              ? AppColors.primaryDark
                              : AppColors.borderLight,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (method == 'manual') ...[
                const SizedBox(height: 12),
                Text(
                  'Ketuk peta untuk memasang atau memindahkan pin.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryDarkest,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 320,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: FlutterMap(
                    options: MapOptions(
                      initialCenter: point ?? const LatLng(-0.9471, 100.3658),
                      initialZoom: 13.5,
                      onTap: (_, p) => setState(() {
                        touched = true;
                        point = p;
                      }),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: ApiConfig.mapTileUrl,
                        userAgentPackageName: ApiConfig.mapUserAgentPackage,
                      ),
                      if (point != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: point!,
                              width: 40,
                              height: 40,
                              child: const Icon(
                                Icons.location_pin,
                                color: Color(0xFFDC2626),
                                size: 36,
                              ),
                            ),
                          ],
                        ),
                      SimpleAttributionWidget(
                        source: Text(ApiConfig.mapAttribution),
                      ),
                    ],
                  ),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(
                  error!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    color: const Color(0xFFB45309),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (point != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.mintSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: Text(
                    '${locationMethods[method]}: '
                    '${point!.latitude.toStringAsFixed(5)}, '
                    '${point!.longitude.toStringAsFixed(5)}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDarkest,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: point == null || busy ? null : _confirmPoint,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryDark,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  widget.optional ? 'Kirim dengan titik ini' : 'Gunakan titik ini',
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                  ),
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
