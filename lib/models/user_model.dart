class UserModel {
  final int id;
  final String name;
  final String email;
  final String phone;
  final String role;
  final bool driverApproved;
  final String? avatarUrl;

  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    this.phone = '',
    this.role = 'passenger',
    this.driverApproved = false,
    this.avatarUrl,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final approval =
        json['driver_approved'] ??
        json['veygo_driver_approved'] ??
        json['driverApproved'];

    return UserModel(
      id: _toInt(json['id'] ?? json['user_id']),
      name: (json['name'] ?? json['display_name'] ?? json['username'] ?? '')
          .toString(),
      email: (json['email'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      role: (json['role'] ?? 'passenger').toString(),
      driverApproved:
          approval == true ||
          approval == 1 ||
          approval == '1' ||
          approval == 'true',
      avatarUrl: json['avatar_url']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'phone': phone,
      'role': role,
      'driver_approved': driverApproved,
      'avatar_url': avatarUrl,
    };
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
