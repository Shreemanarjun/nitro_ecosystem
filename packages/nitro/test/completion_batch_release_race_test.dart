// Regression test for the stream-release / in-flight-post race in
// NitroCompletionBatch. It compiles a real C++ probe against the shipped
// header and asserts an owned item posted by another thread is delivered
// BEFORE the release sentinel, never after it.
import 'dart:io';
import 'package:test/test.dart';

String? _findCompiler() {
  for (final c in ['clang++', 'g++', 'c++']) {
    final r = Process.runSync('sh', ['-c', 'command -v $c']);
    if (r.exitCode == 0 && (r.stdout as String).trim().isNotEmpty) return (r.stdout as String).trim();
  }
  return null;
}

void main() {
  final compiler = _findCompiler();
  final nativeDir = Directory('src/native').absolute;
  test(
    'uncoalesce waits for an in-flight synchronous post before returning',
    () {
      final tmp = Directory.systemTemp.createTempSync('nitro_batch_race_');
      try {
        final cpp = File('${tmp.path}/probe.cpp');
        cpp.writeAsStringSync(r'''
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <mutex>
#include <thread>
#include <vector>
#include "dart_api_dl.h"

static std::mutex g_mu;
static std::condition_variable g_cv;
static bool g_entered = false;
static bool g_release = false;
static std::vector<long long> g_delivered;

static bool contains777(Dart_CObject* o) {
  if (!o) return false;
  if (o->type == Dart_CObject_kInt64) return o->value.as_int64 == 777;
  if (o->type == Dart_CObject_kArray) {
    for (intptr_t i = 0; i < o->value.as_array.length; i++) {
      if (contains777(o->value.as_array.values[i])) return true;
    }
  }
  return false;
}

static bool fakePost(Dart_Port_DL, Dart_CObject* o) {
  if (contains777(o)) {
    std::unique_lock<std::mutex> lk(g_mu);
    g_entered = true;
    g_cv.notify_all();
    g_cv.wait(lk, [] { return g_release; });
  }
  std::lock_guard<std::mutex> lk(g_mu);
  long long tag = -1;
  if (o && o->type == Dart_CObject_kInt64) tag = o->value.as_int64;
  else if (contains777(o)) tag = 777;
  g_delivered.push_back(tag);
  return true;
}

#define Dart_PostCObject_DL fakePost
#include "nitro_completion_batch.h"

int main() {
  NitroCompletionBatch batch;
  batch.coalesce(42, nullptr);
  Dart_CObject item{};
  item.type = Dart_CObject_kInt64;
  item.value.as_int64 = 777;
  std::thread emitter([&] { batch.post(42, &item); });
  {
    std::unique_lock<std::mutex> lk(g_mu);
    g_cv.wait(lk, [] { return g_entered; });
  }
  std::thread releaser([&] {
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
    std::lock_guard<std::mutex> lk(g_mu);
    g_release = true;
    g_cv.notify_all();
  });
  batch.uncoalesce(42);
  Dart_CObject sentinel{};
  sentinel.type = Dart_CObject_kInt64;
  sentinel.value.as_int64 = 999;
  (fakePost)(42, &sentinel);
  emitter.join();
  releaser.join();
  for (auto v : g_delivered) std::printf("%lld\n", v);
  return 0;
}
''');
        final bin = '${tmp.path}/probe';
        final compile = Process.runSync(compiler!, ['-std=c++17', '-pthread', '-I', nativeDir.path, cpp.path, '-o', bin]);
        expect(compile.exitCode, 0, reason: 'compile failed:\n${compile.stderr}');
        final run = Process.runSync(bin, []);
        expect(run.exitCode, 0, reason: 'probe failed:\n${run.stderr}');
        final lines = (run.stdout as String).trim().split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        expect(lines, ['777', '999'], reason: 'owned item must be posted before the release sentinel');
      } finally {
        tmp.deleteSync(recursive: true);
      }
    },
    skip: compiler == null ? 'no C++ compiler available' : false,
  );
}
