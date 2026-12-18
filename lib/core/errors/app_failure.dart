import 'package:equatable/equatable.dart';

sealed class AppFailure extends Equatable {
  const AppFailure(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  List<Object?> get props => [message, cause];
}

final class StorageFailure extends AppFailure {
  const StorageFailure(super.message, {super.cause});
}

final class ParsingFailure extends AppFailure {
  const ParsingFailure(super.message, {super.cause});
}

final class NetworkFailure extends AppFailure {
  const NetworkFailure(super.message, {super.cause});
}

final class AuthFailure extends AppFailure {
  const AuthFailure(super.message, {super.cause});
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message, {super.cause});
}

final class PlatformFailure extends AppFailure {
  const PlatformFailure(super.message, {super.cause});
}

final class CancelledFailure extends AppFailure {
  const CancelledFailure(super.message, {super.cause});
}
