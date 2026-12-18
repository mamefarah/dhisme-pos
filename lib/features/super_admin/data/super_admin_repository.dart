import '../../../core/services/supabase_service.dart';

class SuperAdminRepository {
  /// Returns all profiles across all stores (permitted by migration 039 RLS
  /// for active `super_admin` users), joined with store name.
  Future<List<Map<String, dynamic>>> listAllUsers() async {
    final data = await sb
        .from('profiles')
        .select('id, store_id, full_name, username, phone, role, is_active, created_at, stores(name)')
        .order('created_at', ascending: true);
    return List<Map<String, dynamic>>.from(data as List);
  }
}
