import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../models/market_district_centres.dart';
import '../models/market_pickup.dart';
import '../services/market_firestore.dart';
import '../widgets/market_live_builder.dart';
import '../widgets/sri_lanka_map.dart';
import 'market_farmer_screen.dart';

typedef _Farmer = QueryDocumentSnapshot<Map<String, dynamic>>;
const _pageSize = 25;

class MarketExploreScreen extends StatefulWidget {
  const MarketExploreScreen({super.key, required this.firebaseUid});

  final String firebaseUid;

  @override
  State<MarketExploreScreen> createState() => _MarketExploreScreenState();
}

class _MarketExploreScreenState extends State<MarketExploreScreen> {
  late final _market = MarketFirestore(widget.firebaseUid);
  String? _district;
  bool _showMap = true;
  int _reload = 0;
  final _counts = <String, ({int total, DateTime checkedAt})>{};

  Future<void> _chooseDistrict() async {
    final selected = await showMarketDialog<String>(
      context,
      widget.firebaseUid,
      (context) => SimpleDialog(
        title: const Text('Choose district'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('All districts'),
          ),
          for (final district in marketDistricts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, district),
              child: Text(district),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _district = selected.isEmpty ? null : selected);
  }

  void _refresh() {
    setState(() {
      _counts.clear();
      _reload++;
    });
  }

  List<String> get _districts =>
      _district == null ? marketDistricts : [_district!];

  Future<Map<String, int>> _loadCounts(List<String> names) async {
    final now = DateTime.now();
    final reload = _reload;
    final recent = {
      for (final name in names)
        if (_counts[name] case final entry?
            when now.difference(entry.checkedAt) < const Duration(minutes: 1))
          name: entry.total,
    };
    final results = await _market.districtFarmerCounts(
      names.where((name) => !recent.containsKey(name)),
    );
    if (mounted && reload == _reload) {
      for (final entry in results.entries) {
        _counts[entry.key] = (total: entry.value, checkedAt: now);
      }
    }
    return {...recent, ...results};
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _chooseDistrict,
                  icon: const Icon(Icons.location_on_outlined),
                  label: Text(
                    _district ?? 'All districts',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: _refresh,
              tooltip: 'Refresh farmers',
              icon: const Icon(Icons.refresh),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _showMap = !_showMap),
              icon: Icon(_showMap ? Icons.list : Icons.map_outlined),
              label: Text(_showMap ? 'List' : 'Map'),
            ),
          ],
        ),
      ),
      Expanded(child: _showMap ? _map() : _list()),
    ],
  );

  Widget _map() {
    final online = marketNetworkAvailable(context);
    final districts = _districts;
    return MarketLiveBuilder<Map<String, int>>(
      key: ValueKey((_district, _reload, online)),
      firebaseUid: widget.firebaseUid,
      stream: () => online ? Stream.fromFuture(_loadCounts(districts)) : null,
      builder: (context, snapshot) {
        final totals =
            snapshot.data ??
            {
              for (final name in districts)
                if (_counts[name] case final count?) name: count.total,
            };
        final pins = [
          for (final entry in totals.entries)
            if (entry.value > 0)
              if (marketDistrictCentres[entry.key] case final centre?)
                MarketMapPin(
                  latitude: centre.latitude,
                  longitude: centre.longitude,
                  count: entry.value,
                  label: entry.key,
                  onTap: () => setState(() {
                    _district = entry.key;
                    _showMap = false;
                  }),
                ),
        ];
        final String? message;
        if (!online) {
          message = totals.isEmpty
              ? 'Connect to load district counts, or browse the list.'
              : 'Showing last known district counts.';
        } else if (snapshot.hasError) {
          message =
              'Could not load district counts. Refresh or browse the list.';
        } else if (snapshot.connectionState == ConnectionState.waiting) {
          message = 'Loading district counts…';
        } else if (snapshot.hasData && pins.isEmpty) {
          message = 'No published farmers in this area.';
        } else {
          message = null;
        }
        return Column(
          children: [
            if (message != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(message, textAlign: TextAlign.center),
              ),
            Expanded(child: SriLankaMap(pins: pins, showDistrictCounts: true)),
          ],
        );
      },
    );
  }

  Widget _list() {
    final district = _district;
    Query<Map<String, dynamic>> query() => _market.publishedProfiles(district);
    return MarketLiveBuilder<QuerySnapshot<Map<String, dynamic>>>(
      key: ValueKey((_district, _reload)),
      firebaseUid: widget.firebaseUid,
      stream: () =>
          query().limit(_pageSize).snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: _refresh,
              child: const Text('Could not load farmers. Retry'),
            ),
          );
        }
        final head = snapshot.data?.docs;
        if (head == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final current = marketDataIsCurrent(snapshot, snapshot.data?.metadata);
        if (head.isEmpty) {
          return Center(
            child: Text(
              current
                  ? 'No published farmers in this area.'
                  : 'No cached farmers. Connect to load the list.',
            ),
          );
        }
        return _FarmerPages(
          key: ValueKey(head.last.id),
          first: head,
          query: query,
          current: current && marketNetworkAvailable(context),
          row: _farmerTile,
        );
      },
    );
  }

  Widget _farmerTile(_Farmer farmer) {
    final data = farmer.data();
    final custom = readMarketPickup(data, labelField: 'pickupLabel');
    return ListTile(
      key: ValueKey(farmer.id),
      leading: const Icon(Icons.storefront_outlined),
      title: Text(data['displayName'] as String? ?? 'Farmer'),
      subtitle: Text(
        [
          if (custom != null) custom.label,
          data['districtId'] as String? ?? 'Sri Lanka',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              MarketFarmerScreen(market: _market, sellerUid: farmer.id),
        ),
      ),
    );
  }
}

class _FarmerPages extends StatefulWidget {
  const _FarmerPages({
    super.key,
    required this.first,
    required this.query,
    required this.current,
    required this.row,
  });

  final List<_Farmer> first;
  final Query<Map<String, dynamic>> Function() query;
  final bool current;
  final Widget Function(_Farmer) row;

  @override
  State<_FarmerPages> createState() => _FarmerPagesState();
}

class _FarmerPagesState extends State<_FarmerPages> {
  final _moreFarmers = <_Farmer>[];
  bool _loading = false;
  bool _exhausted = false;
  bool _failed = false;

  bool get _hasMore => widget.first.length == _pageSize && !_exhausted;

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || !widget.current) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final cursor = _moreFarmers.lastOrNull ?? widget.first.last;
      final result = await widget
          .query()
          .startAfterDocument(cursor)
          .limit(_pageSize)
          .get(const GetOptions(source: Source.server));
      if (!mounted) return;
      setState(() {
        _moreFarmers.addAll(result.docs);
        _exhausted = result.docs.length < _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.first.length + _moreFarmers.length;
    final notice = widget.current ? 0 : 1;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            !_failed &&
            (notification.scrollDelta ?? 0) > 0 &&
            notification.metrics.extentAfter < 450) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadMore();
          });
        }
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: count + notice + (_hasMore && widget.current ? 1 : 0),
        itemBuilder: (context, index) {
          if (notice == 1 && index == 0) {
            return const ListTile(title: Text('Showing last known farmers.'));
          }
          final offset = index - notice;
          if (offset < widget.first.length) {
            return widget.row(widget.first[offset]);
          }
          if (offset < count) {
            return widget.row(_moreFarmers[offset - widget.first.length]);
          }
          return Center(
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(),
                  )
                : TextButton(
                    onPressed: _loadMore,
                    child: Text(
                      _failed ? 'Retry loading farmers' : 'Load more farmers',
                    ),
                  ),
          );
        },
      ),
    );
  }
}
