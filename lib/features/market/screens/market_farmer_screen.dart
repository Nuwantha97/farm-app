import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../models/listing_values.dart';
import '../models/market_pickup.dart';
import '../services/market_firestore.dart';
import '../widgets/market_live_builder.dart';
import '../widgets/market_maps_button.dart';
import '../widgets/sri_lanka_map.dart';
import 'market_request_dialog.dart';

class MarketFarmerScreen extends StatefulWidget {
  const MarketFarmerScreen({
    super.key,
    required this.market,
    required this.sellerUid,
  });

  final MarketFirestore market;
  final String sellerUid;

  @override
  State<MarketFarmerScreen> createState() => _MarketFarmerScreenState();
}

class _MarketFarmerScreenState extends State<MarketFarmerScreen> {
  Stream<DocumentSnapshot<Map<String, dynamic>>> _watchProfile() => widget
      .market
      .profile(widget.sellerUid)
      .snapshots(includeMetadataChanges: true);

  Future<void> _request(String listingId, Map<String, dynamic> offer) async {
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MarketRequestDialog(
        market: widget.market,
        sellerUid: widget.sellerUid,
        listingId: listingId,
        offer: offer,
      ),
    );
    if (mounted && sent == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Request sent. Track it in Market → Orders → Buying.'),
        ),
      );
    }
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _watchListings() => widget.market
      .activeListings(widget.sellerUid)
      .snapshots(includeMetadataChanges: true);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Farmer profile')),
    body: MarketLiveBuilder(
      firebaseUid: widget.market.firebaseUid,
      stream: _watchProfile,
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (snapshot.hasError ||
            (snapshot.hasData && data?['status'] != 'published')) {
          return const Center(child: Text('This shop is unavailable.'));
        }
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final farm = data['farmName'] as String? ?? '';
        final introduction = data['introduction'] as String? ?? '';
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (!marketDataIsCurrent(snapshot, snapshot.data?.metadata))
              const Text('Showing last known shop details.'),
            Text(
              data['displayName'] as String? ?? 'Farmer',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (farm.isNotEmpty) Text(farm),
            _pickupDetails(data),
            if (introduction.isNotEmpty) Text(introduction),
            const SizedBox(height: 24),
            Text(
              'Active offers',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            MarketLiveBuilder(
              firebaseUid: widget.market.firebaseUid,
              stream: _watchListings,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Offers are unavailable.');
                }
                final listings = snapshot.data?.docs;
                if (listings == null) return const LinearProgressIndicator();
                if (listings.isEmpty) return const Text('No active offers.');
                final current = marketDataIsCurrent(
                  snapshot,
                  snapshot.data?.metadata,
                );
                return Column(
                  children: [
                    if (!current || !marketNetworkAvailable(context))
                      const Text(
                        'Showing last known offers. Reconnect to request a purchase.',
                      ),
                    for (final listing in listings)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.eco_outlined),
                        title: Text(
                          listing.data()['produceName'] as String? ?? 'Produce',
                        ),
                        subtitle: Text(listingSummary(listing.data())),
                        onTap:
                            widget.sellerUid != widget.market.firebaseUid &&
                                current &&
                                marketNetworkAvailable(context) &&
                                listingSummary(listing.data()).isNotEmpty
                            ? () => _request(listing.id, listing.data())
                            : null,
                        trailing: widget.sellerUid != widget.market.firebaseUid
                            ? const Icon(Icons.chevron_right)
                            : null,
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    ),
  );

  Widget _pickupDetails(Map<String, dynamic> profile) {
    final custom = readMarketPickup(profile, labelField: 'pickupLabel');
    if (custom != null) return _pickupTile(custom);
    final placeId = profile['placeId'];
    if (placeId is! String) return _pickupTile(null);
    return MarketLiveBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      key: ValueKey(placeId),
      firebaseUid: widget.market.firebaseUid,
      stream: () => widget.market.places.doc(placeId).snapshots(),
      builder: (context, snapshot) => _pickupTile(
        readMarketPickup(snapshot.data?.data(), labelField: 'name'),
      ),
    );
  }

  Widget _pickupTile(MarketPickup? pickup) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.location_on_outlined),
        title: Text(pickup?.label ?? 'Pickup area unavailable'),
      ),
      if (pickup != null) ...[
        if (withinSriLankaMap(pickup.location))
          SizedBox(
            height: 160,
            child: SriLankaMap(
              pins: [
                MarketMapPin(
                  latitude: pickup.location.latitude,
                  longitude: pickup.location.longitude,
                  label: pickup.label,
                ),
              ],
            ),
          ),
        MarketMapsButton(location: pickup.location),
      ],
    ],
  );
}
