import '../../../core/services/supabase_service.dart';

class DashboardRepository {
  DashboardRepository({Future<dynamic> Function(String name)? rpc})
      : _rpc = rpc ?? ((name) => sb.rpc(name));

  final Future<dynamic> Function(String name) _rpc;

  // owner_dashboard_v2 has no today totals or attention counts, so owners
  // also need dashboard_stats for those tiles to match their lists.
  Future<Map<String, dynamic>> stats({bool ownerMode = false}) async {
    if (!ownerMode) return _map(await _rpc('dashboard_stats'));
    final results =
        await Future.wait([_rpc('dashboard_stats'), _rpc('owner_dashboard_v2')]);
    return {..._map(results[0]), ..._map(results[1])};
  }

  static Map<String, dynamic> _map(dynamic data) =>
      Map<String, dynamic>.from(data as Map);
}
