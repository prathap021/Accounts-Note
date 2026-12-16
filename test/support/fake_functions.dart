import 'package:cloud_functions/cloud_functions.dart' as cf;

/// A stand-in for Cloud Functions: each call returns [response] or throws
/// [error], and records what it was asked.
class FakeFunctions implements cf.FirebaseFunctions {
  FakeFunctions({this.response, this.error});

  Object? response;
  Object? error;
  final calls = <String, Object?>{};

  @override
  cf.HttpsCallable httpsCallable(
    String name, {
    cf.HttpsCallableOptions? options,
  }) => _Callable(this, name);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Callable implements cf.HttpsCallable {
  _Callable(this.owner, this.name);
  final FakeFunctions owner;
  final String name;

  @override
  Future<cf.HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    owner.calls[name] = parameters;
    final e = owner.error;
    if (e != null) throw e;
    return _Result<T>(owner.response as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Result<T> implements cf.HttpsCallableResult<T> {
  _Result(this.data);
  @override
  final T data;
}
