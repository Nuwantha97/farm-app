import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../models/market_pickup.dart';
import '../services/market_draft_store.dart';
import '../services/market_firestore.dart';
import '../widgets/market_live_builder.dart';
import '../widgets/market_maps_button.dart';
import '../widgets/sri_lanka_map.dart';
import 'market_listings_screen.dart';

const _draftId = 'shop';
const _draftType = MarketDraftType.profile;

class MyShopScreen extends StatefulWidget {
  const MyShopScreen({super.key, required this.firebaseUid});

  final String firebaseUid;

  @override
  State<MyShopScreen> createState() => _MyShopScreenState();
}

class _MyShopScreenState extends State<MyShopScreen> {
  late final _market = MarketFirestore(widget.firebaseUid);
  late final _drafts = MarketDraftStore(widget.firebaseUid);
  bool _hiding = false;

  Future<void> _hide() async {
    final confirmed = await showMarketDialog<bool>(
      context,
      widget.firebaseUid,
      (context) => AlertDialog(
        title: const Text('Hide shop?'),
        content: const Text(
          'Your shop will disappear from Market discovery. Buyers can still open existing orders.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: marketNetworkAvailable(context)
                ? () => Navigator.pop(context, true)
                : null,
            child: const Text('Hide shop'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _hiding) return;
    setState(() => _hiding = true);
    try {
      await _market.hideProfile();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not hide your shop. Check your connection and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _hiding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MarketLiveBuilder(
      firebaseUid: widget.firebaseUid,
      stream: () => _market
          .profile(widget.firebaseUid)
          .snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        final profile = snapshot.data?.data();
        if (profile?['status'] == 'closed') {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Your shop is closed. Go to Settings to finish deleting this account.',
              ),
            ),
          );
        }
        final draft = _drafts.read(_draftType, _draftId);
        final published = profile?['status'] == 'published';
        final status = snapshot.hasError
            ? 'Could not load your shop.'
            : !snapshot.hasData
            ? 'Checking your shop status…'
            : !marketDataIsCurrent(snapshot, snapshot.data?.metadata)
            ? 'Showing last known shop details.'
            : published
            ? 'Published'
            : profile == null
            ? 'Create a seller profile to appear in Market.'
            : 'Hidden';
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (profile != null)
              Text(
                profile['displayName'] as String? ?? 'My Shop',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            Text(status),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _hiding
                  ? null
                  : () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _ShopEditor(
                            market: _market,
                            drafts: _drafts,
                            initial: draft ?? profile,
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
              child: Text(
                draft != null
                    ? 'Continue draft'
                    : profile == null
                    ? 'Create seller profile'
                    : 'Edit profile',
              ),
            ),
            if (published)
              OutlinedButton(
                onPressed:
                    _hiding ||
                        !marketNetworkAvailable(context) ||
                        !marketDataIsCurrent(snapshot, snapshot.data?.metadata)
                    ? null
                    : _hide,
                child: Text(_hiding ? 'Hiding…' : 'Hide shop'),
              ),
            OutlinedButton.icon(
              onPressed: _hiding
                  ? null
                  : () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MarketListingsScreen(market: _market),
                      ),
                    ),
              icon: const Icon(Icons.eco_outlined),
              label: const Text('Produce listings'),
            ),
          ],
        );
      },
    );
  }
}

class _ShopEditor extends StatefulWidget {
  const _ShopEditor({required this.market, required this.drafts, this.initial});

  final MarketFirestore market;
  final MarketDraftStore drafts;
  final Map<String, dynamic>? initial;

  @override
  State<_ShopEditor> createState() => _ShopEditorState();
}

class _ShopEditorState extends State<_ShopEditor> {
  final _form = GlobalKey<FormState>();
  late final _displayName = TextEditingController(
    text: widget.initial?['displayName'] as String?,
  );
  late final _farmName = TextEditingController(
    text: widget.initial?['farmName'] as String?,
  );
  late final _introduction = TextEditingController(
    text: widget.initial?['introduction'] as String?,
  );
  late String? _district = widget.initial?['districtId'] as String?;
  late String? _placeId = widget.initial?['placeId'] as String?;
  late GeoPoint? _location = _initialLocation();
  late bool _usingDevice =
      widget.initial?['pickupMode'] == 'current' ||
      widget.initial?['location'] is GeoPoint;
  late final _pickupLabel = TextEditingController(
    text: widget.initial?['pickupLabel'] as String?,
  );
  int _placesRetry = 0;
  bool _busy = false;
  bool _locating = false;
  String? _error;

  GeoPoint? _initialLocation() {
    final saved = widget.initial?['location'];
    if (saved is GeoPoint) return saved;
    final latitude = widget.initial?['latitude'];
    final longitude = widget.initial?['longitude'];
    return latitude is num && longitude is num
        ? GeoPoint(latitude.toDouble(), longitude.toDouble())
        : null;
  }

  @override
  void dispose() {
    _displayName.dispose();
    _farmName.dispose();
    _introduction.dispose();
    _pickupLabel.dispose();
    super.dispose();
  }

  Future<void> _useCurrentLocation() async {
    if (_locating || _busy) return;
    setState(() {
      _locating = true;
      _error = null;
    });
    String? error;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError(
          'Turn on device location or choose a named pickup point.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        throw StateError(
          'Allow FarmApp location in device settings or choose a named pickup point.',
        );
      }
      if (permission == LocationPermission.denied) {
        throw StateError(
          'Allow location access or choose a named pickup point.',
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      final point = GeoPoint(position.latitude, position.longitude);
      if (!withinSriLankaMap(point)) {
        throw StateError(
          'This point is outside the Sri Lanka map. Choose a named pickup point in Sri Lanka.',
        );
      }
      if (mounted && _usingDevice) setState(() => _location = point);
    } on StateError catch (failure) {
      error = failure.message.toString();
    } catch (_) {
      error = 'Could not get your location. Try again outdoors or choose a named pickup point.';
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
          if (_usingDevice) _error = error;
        });
      }
    }
  }

  Future<void> _save({bool publish = false, MarketPickup? pickup}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final fields = <String, dynamic>{
      'displayName': _displayName.text.trim(),
      'farmName': _farmName.text.trim(),
      'introduction': _introduction.text.trim(),
      'districtId': _district,
      if (_usingDevice) ...{
        'pickupMode': 'current',
        'pickupLabel': _pickupLabel.text.trim(),
        'latitude': _location?.latitude,
        'longitude': _location?.longitude,
      } else
        'placeId': _placeId,
    };
    try {
      await widget.drafts.save(_draftType, _draftId, fields);
      if (publish) {
        await widget.market.publishProfile(
          displayName: fields['displayName']!,
          farmName: fields['farmName']!,
          introduction: fields['introduction']!,
          districtId: _district!,
          placeId: _usingDevice ? null : _placeId,
          pickup: pickup,
        );
        await widget.drafts.delete(_draftType, _draftId);
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = publish
              ? 'Could not finish publishing. Check your connection and pickup location, then try again.'
              : 'Could not save your draft on this device.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview(MarketPickup pickup) async {
    if (!_form.currentState!.validate()) return;
    final farm = _farmName.text.trim();
    final intro = _introduction.text.trim();
    final location = pickup.location;
    final confirmed = await showMarketDialog<bool>(
      context,
      widget.market.firebaseUid,
      (context) => AlertDialog(
        title: const Text('Preview my shop'),
        content: SingleChildScrollView(
          child: ListBody(
            children: [
              Text(
                _displayName.text.trim(),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (farm.isNotEmpty) Text(farm),
              if (intro.isNotEmpty) Text(intro),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined),
                title: Text(pickup.label),
                subtitle: Text(
                  '${location.latitude.toStringAsFixed(5)}, ${location.longitude.toStringAsFixed(5)}',
                ),
              ),
              if (withinSriLankaMap(location))
                SizedBox(
                  height: 180,
                  width: 280,
                  child: SriLankaMap(
                    pins: [
                      MarketMapPin(
                        latitude: location.latitude,
                        longitude: location.longitude,
                        label: pickup.label,
                      ),
                    ],
                  ),
                ),
              MarketMapsButton(location: location),
              const Text(
                'Signed-in Market users can see these details when you publish.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: marketNetworkAvailable(context)
                ? () => Navigator.pop(context, true)
                : null,
            child: const Text('Publish profile'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _save(publish: true, pickup: _usingDevice ? pickup : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Seller profile')),
        body: MarketLiveBuilder(
          key: ValueKey(_placesRetry),
          firebaseUid: widget.market.firebaseUid,
          stream: () => widget.market.places.snapshots(),
          builder: (context, snapshot) {
            final places =
                (snapshot.data?.docs ?? []).where((doc) {
                  final data = doc.data();
                  return data['districtId'] is String &&
                      data['name'] is String &&
                      data['location'] is GeoPoint;
                }).toList()..sort(
                  (a, b) => (a.data()['name'] as String).compareTo(
                    b.data()['name'] as String,
                  ),
                );
            final districts = _usingDevice
                ? marketDistricts
                : ({
                    for (final place in places)
                      place.data()['districtId'] as String,
                  }.toList()..sort());
            final choices = places.where(
              (doc) => doc.data()['districtId'] == _district,
            );
            final selected = choices
                .where((doc) => doc.id == _placeId)
                .firstOrNull;
            final point = _location;
            final pickup = _usingDevice
                ? (point == null || _district == null
                      ? null
                      : (label: _pickupLabel.text.trim(), location: point))
                : readMarketPickup(selected?.data(), labelField: 'name');
            return Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  TextFormField(
                    controller: _displayName,
                    enabled: !_busy,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a display name.'
                        : null,
                  ),
                  TextFormField(
                    controller: _farmName,
                    enabled: !_busy,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Farm name (optional)',
                    ),
                  ),
                  TextFormField(
                    controller: _introduction,
                    enabled: !_busy,
                    maxLength: 400,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Short introduction (optional)',
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Named place')),
                      ButtonSegment(
                        value: true,
                        label: Text('Current location'),
                      ),
                    ],
                    selected: {_usingDevice},
                    onSelectionChanged: _busy || _locating
                        ? null
                        : (selection) {
                            setState(() {
                              _usingDevice = selection.single;
                              if (_usingDevice &&
                                  !marketDistricts.contains(_district)) {
                                _district = null;
                              }
                              _error = null;
                            });
                          },
                  ),
                  const SizedBox(height: 12),
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'District'),
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: districts.contains(_district) ? _district : null,
                      items: [
                        for (final district in districts)
                          DropdownMenuItem(
                            value: district,
                            child: Text(district),
                          ),
                      ],
                      onChanged: _busy || districts.isEmpty
                          ? null
                          : (district) => setState(() {
                              _district = district;
                              _placeId = null;
                            }),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!_usingDevice)
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Town or public pickup market',
                      ),
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: selected?.id,
                        items: [
                          for (final place in choices)
                            DropdownMenuItem(
                              value: place.id,
                              child: Text(place.data()['name'] as String),
                            ),
                        ],
                        onChanged: _busy || choices.isEmpty
                            ? null
                            : (placeId) => setState(() => _placeId = placeId),
                      ),
                    ),
                  if (_usingDevice) ...[
                    OutlinedButton.icon(
                      onPressed: _busy || _locating
                          ? null
                          : _useCurrentLocation,
                      icon: const Icon(Icons.my_location),
                      label: Text(
                        _locating
                            ? 'Getting location…'
                            : 'Use current location',
                      ),
                    ),
                    if (point != null)
                      Text(
                        '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
                      ),
                    TextFormField(
                      controller: _pickupLabel,
                      enabled: !_busy,
                      maxLength: 100,
                      decoration: const InputDecoration(
                        labelText: 'Public pickup label',
                        hintText: 'Main market entrance',
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Enter a public pickup label.'
                          : null,
                    ),
                    const Text(
                      'Use a public meeting point. Your confirmed pin is shared when you publish.',
                    ),
                  ] else if (snapshot.hasError)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _placesRetry++),
                      child: const Text('Retry loading pickup locations'),
                    )
                  else if (places.isEmpty)
                    Text(
                      snapshot.hasData
                          ? 'No pickup locations are available. You can save a draft.'
                          : 'Loading pickup locations…',
                    ),
                  if (_error case final message?)
                    Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 16),
                  if (!marketNetworkAvailable(context))
                    const Text(
                      'You’re offline. Save a draft and reconnect to publish.',
                    ),
                  FilledButton(
                    onPressed: pickup == null || _busy || _locating
                        ? null
                        : () {
                            final preview = _usingDevice
                                ? (
                                    label: _pickupLabel.text.trim(),
                                    location: pickup.location,
                                  )
                                : pickup;
                            _preview(preview);
                          },
                    child: const Text('Preview my shop'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _save(),
                    child: Text(_busy ? 'Saving…' : 'Save draft'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
