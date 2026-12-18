class AppProfile {
  const AppProfile({
    required this.id,
    required this.storeId,
    required this.fullName,
    required this.role,
    this.username,
    this.phone,
    this.isActive = true,
  });

  final String id;
  final String storeId;
  final String fullName;
  final String role;
  final String? username;
  final String? phone;
  final bool isActive;

  bool get isSuperAdmin => role == 'super_admin';
  bool get isOwner => role == 'owner';
  bool get isManager => role == 'manager';
  bool get isSeller => role == 'seller';

  bool get canResetPasswords => isSuperAdmin;
  bool get canEditStoreSettings => isOwner;
  bool get canManageEmployees => isOwner;
  bool get canDecideApprovals => isOwner;
  bool get canReviewCashClosings => isOwner;
  bool get canViewReports => isOwner || isManager;

  factory AppProfile.fromMap(Map<String, dynamic> map) {
    return AppProfile(
      id: map['id'] as String,
      storeId: map['store_id'] as String,
      fullName: map['full_name'] as String,
      role: map['role'] as String,
      username: map['username'] as String?,
      phone: map['phone'] as String?,
      isActive: map['is_active'] as bool? ?? true,
    );
  }
}
