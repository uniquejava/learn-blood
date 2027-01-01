import 'dart:ffi';
import 'dart:io';

void main(List<String> args) {
  final lib = DynamicLibrary.open(args.single);
  final total = lib.lookupFunction<Uint64 Function(Uint64), int Function(int)>(
    'checkout_total',
  );
  final lastTrap = lib.lookupFunction<Int32 Function(), int Function()>(
    'blood_last_trap_code',
  );
  for (final amount in [0, 99, 100]) {
    final paid = total(amount);
    final trap = lastTrap();
    if (trap != 0) {
      stderr.writeln('结账失败，错误码 $trap');
      exitCode = 1;
      return;
    }
    print('书款 $amount 元，实付 $paid 元');
  }
}
