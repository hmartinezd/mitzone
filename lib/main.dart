import 'app/mitzone_binding.dart';
import 'bootstrap.dart';

void main() async {
  await bootstrap(initializeBinding: MitzoneBinding.new);
}
