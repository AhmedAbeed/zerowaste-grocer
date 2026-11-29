import '../mock_database.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';

class AuthMockDataSource {
  final MockDatabase _db = MockDatabase.instance;

  Future<AppUser> login(String email, String password) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.authenticate(email, password);
  }

  Future<List<Store>> getStores() async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.getStores();
  }

  Future<void> logout() async {
    _db.clearCurrentUser();
  }
}
