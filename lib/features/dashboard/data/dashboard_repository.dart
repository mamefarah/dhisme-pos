import '../../../core/services/supabase_service.dart';

class DashboardRepository {
  Future<Map<String, dynamic>> stats({bool ownerMode = false}) async {
    final data =
        await sb.rpc(ownerMode ? 'owner_dashboard_v2' : 'dashboard_stats');
    return Map<String, dynamic>.from(data as Map);
  }
}
