// #153 랭킹 조회 비용 완화 — 가짜 소스로 Firestore 호출 수를 센다.
// 운영 Firebase에는 어떤 요청도 보내지 않는다.
import 'dart:io';

import 'package:bounce_tower/leaderboard_cache.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 점수 N명짜리 가짜 보드. 호출 수와 과금 읽기 수를 기록한다.
class FakeSource implements LeaderboardSource {
  final Map<String, List<LbEntry>> boards;
  int topCalls = 0;
  int countCalls = 0;
  int docsRead = 0;
  final List<int> limits = [];
  Object? throwOnTop;
  Object? throwOnCount;

  FakeSource(this.boards);

  int get billed => docsRead + countCalls;

  void resetCounts() {
    topCalls = countCalls = docsRead = 0;
    limits.clear();
  }

  @override
  Future<List<LbEntry>> top(String board, int limit) async {
    topCalls++;
    limits.add(limit);
    if (throwOnTop != null) throw throwOnTop!;
    final list = [...(boards[board] ?? const <LbEntry>[])]
      ..sort((a, b) => b.best.compareTo(a.best));
    final r = list.take(limit).toList();
    docsRead += r.isEmpty ? 1 : r.length;
    return r;
  }

  @override
  Future<int> countAbove(String board, int score) async {
    countCalls++;
    if (throwOnCount != null) throw throwOnCount!;
    return (boards[board] ?? const <LbEntry>[])
        .where((e) => e.best > score)
        .length;
  }
}

/// 1000점부터 10점씩 내려가는 [n]명. id = p0, p1, ...
List<LbEntry> players(int n) =>
    List.generate(n, (i) => LbEntry('p$i', 'P$i', 1000 - i * 10 + 5000));

class Clock {
  DateTime t = DateTime.utc(2026, 12, 2, 12);
  DateTime call() => t;
  void advance(Duration d) => t = t.add(d);
}

void main() {
  late FakeSource src;
  late Clock clock;
  late LeaderboardCache cache;

  LeaderboardCache newCache() => LeaderboardCache(source: src, now: clock.call);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clock = Clock();
    src = FakeSource({'all': players(200), 'S47': players(200)});
    cache = newCache();
  });

  group('비용표 대조: 진입 1회 읽기 수', () {
    test('완화 전 기준(참고): 상위 100 + count 1 = 101', () async {
      // 기존 코드 경로(limit(100) + count)를 같은 가짜 소스로 재현한 기준값.
      await src.top('all', 100);
      await src.countAbove('all', 10);
      expect(src.billed, 101);
    });

    test('완화 후 첫 조회: 문서 20 + count 최대 1 = 21 이하', () async {
      final r = await cache.get('all', uid: 'me', myBest: 10);
      expect(src.topCalls, 1);
      expect(src.limits, [20]);
      expect(src.docsRead, 20);
      expect(src.countCalls, 1);
      expect(src.billed, lessThanOrEqualTo(21));
      expect((r['top'] as List).length, 20);
      expect(r['myRank'], 201); // 200명 모두 나보다 높다
      expect(r['canMore'], isTrue);
      expect(r['count'], 20);
      expect(r['error'], isNull);
      expect(r['stale'], isFalse);
    });

    test('내가 상위 20 안이면 count 없이 로컬 계산(읽기 20)', () async {
      final r = await cache.get('all', uid: 'p3', myBest: 5970);
      expect(src.countCalls, 0);
      expect(src.billed, 20);
      expect(r['myRank'], 4);
      final me = (r['top'] as List).where((e) => e['me'] == true).toList();
      expect(me.length, 1);
    });
  });

  group('F1 캐시', () {
    test('TTL 안 재진입·탭 전환은 Firestore 호출 0회', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      await cache.get('S47', uid: 'me', myBest: 10);
      src.resetCounts();
      for (var i = 0; i < 5; i++) {
        clock.advance(const Duration(minutes: 5));
        await cache.get('all', uid: 'me', myBest: 10);
        await cache.get('S47', uid: 'me', myBest: 10);
      }
      expect(src.topCalls + src.countCalls, 0);
    });

    test('앱 재시작(새 인스턴스)도 디스크 캐시로 0회', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      src.resetCounts();
      final restarted = newCache();
      final r = await restarted.get('all', uid: 'me', myBest: 10);
      expect(src.topCalls + src.countCalls, 0);
      expect((r['top'] as List).length, 20);
      expect(r['myRank'], 201);
    });

    test('TTL 경과 후에는 1회 다시 조회 (전체 6시간, 시즌 30분)', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      await cache.get('S47', uid: 'me', myBest: 10);
      src.resetCounts();
      clock.advance(const Duration(minutes: 31));
      await cache.get('all', uid: 'me', myBest: 10);
      expect(src.topCalls, 0, reason: '전체 랭킹은 아직 6시간 안');
      await cache.get('S47', uid: 'me', myBest: 10);
      expect(src.topCalls, 1, reason: '시즌 랭킹은 30분 지남');
      clock.advance(const Duration(hours: 6));
      await cache.get('all', uid: 'me', myBest: 10);
      expect(src.topCalls, 2);
    });

    test('시즌이 바뀌면 지난 시즌 캐시를 지우고 새로 조회한다', () async {
      await cache.get('S47', uid: 'me', myBest: 10);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LeaderboardCache.storageKey('S47')), isNotNull);
      src.boards['S48'] = players(5);
      src.resetCounts();
      await cache.dropOtherSeasons('S48');
      expect(prefs.getString(LeaderboardCache.storageKey('S47')), isNull);
      final r = await cache.get('S48', uid: 'me', myBest: 10);
      expect(src.topCalls, 1);
      expect((r['top'] as List).length, 5);
      expect(r['canMore'], isFalse, reason: '5명뿐이라 더 볼 것이 없다');
    });

    test('동시에 들어온 같은 요청은 1회로 합친다', () async {
      final fs = List.generate(
        5,
        (_) => cache.get('all', uid: 'me', myBest: 10),
      );
      await Future.wait(fs);
      expect(src.topCalls, 1);
      expect(src.countCalls, 1);
    });

    test('clearAll 뒤에는 랭킹 캐시 키가 하나도 남지 않는다(계정 삭제)', () async {
      await cache.get('all', uid: 'me', myBest: 10, myName: 'Mine');
      await cache.get('S47', uid: 'me', myBest: 10, myName: 'Mine');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('unrelated', 'keep');
      await cache.clearAll();
      expect(
        prefs.getKeys().where((k) => k.startsWith(LeaderboardCache.keyPrefix)),
        isEmpty,
      );
      expect(prefs.getString('unrelated'), 'keep');
      src.resetCounts();
      await cache.get('all', uid: 'new', myBest: 0);
      expect(src.topCalls, 1, reason: '메모리 캐시도 비워졌다');
    });

    test('다른 uid의 캐시는 목록만 쓰고 내 순위·강조는 새 uid 기준', () async {
      await cache.get('all', uid: 'p3', myBest: 5970);
      src.resetCounts();
      final r = await cache.get('all', uid: 'other', myBest: 10);
      expect(src.topCalls, 0);
      expect(src.countCalls, 1);
      expect((r['top'] as List).where((e) => e['me'] == true), isEmpty);
    });
  });

  group('F2 상위 50 보기', () {
    test('더 보기 1회는 읽기 50, 이후 다시 눌러도 조회 없음', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      src.resetCounts();
      final r = await cache.get('all', uid: 'me', myBest: 10, more: true);
      expect(src.limits, [50]);
      expect(src.docsRead, 50);
      expect(src.countCalls, 0, reason: '최고점 그대로 → 캐시된 순위');
      expect((r['top'] as List).length, 50);
      expect(r['canMore'], isFalse);
      src.resetCounts();
      await cache.get('all', uid: 'me', myBest: 10, more: true);
      expect(src.topCalls, 0);
    });

    test('50위 밖 사용자도 내 순위가 나온다', () async {
      final r = await cache.get('all', uid: 'me', myBest: 10, more: true);
      expect(r['myRank'], 201);
    });
  });

  group('F3 내 순위', () {
    test('최고점이 그대로면 count 0회', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      src.resetCounts();
      await cache.get('all', uid: 'me', myBest: 10);
      expect(src.countCalls, 0);
    });

    test('새 최고점이 목록 안이면 로컬 계산(호출 0회)하고 내 행이 반영된다', () async {
      await cache.get('all', uid: 'me', myBest: 10, myName: 'Mine');
      src.resetCounts();
      final r = await cache.get('all', uid: 'me', myBest: 5965, myName: 'Mine');
      expect(src.topCalls + src.countCalls, 0);
      expect(r['myRank'], 5); // 6000,5990,5980,5970 다음
      expect(r['myBest'], 5965);
      final top = (r['top'] as List).cast<Map>();
      expect(top.length, 20);
      expect(top[4]['name'], 'Mine');
      expect(top[4]['me'], isTrue);
    });

    test('새 최고점이 목록 밖이면 count만 1회', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      src.resetCounts();
      final r = await cache.get('all', uid: 'me', myBest: 5005);
      expect(src.topCalls, 0);
      expect(src.countCalls, 1);
      expect(r['myRank'], 101);
    });

    test('동점은 기존과 같다: 순위 = 나보다 큰 점수 수 + 1', () async {
      final r = await cache.get('all', uid: 'me', myBest: 5970);
      expect(r['myRank'], 4);
    });
  });

  group('F4 새로고침', () {
    test('5분 안 10번 연타해도 서버 조회 0회 + cooldown', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      src.resetCounts();
      for (var i = 0; i < 10; i++) {
        final r = await cache.get('all', uid: 'me', myBest: 10, force: true);
        expect(r['error'], 'cooldown');
        expect(r['stale'], isFalse);
      }
      expect(src.topCalls, 0);
    });

    test('5분 지나면 1회 조회하고 fetchedAt이 지금으로 바뀐다', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      clock.advance(const Duration(minutes: 5));
      src.resetCounts();
      final r = await cache.get('all', uid: 'me', myBest: 10, force: true);
      expect(src.topCalls, 1);
      expect(r['error'], isNull);
      expect(r['fetchedAt'], clock.t.millisecondsSinceEpoch);
    });
  });

  group('F5 오프라인·한도 초과', () {
    test('캐시 없음 + 오프라인 → 빈 목록과 offline (웹은 목업 + 안내)', () async {
      src.throwOnTop = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      final r = await cache.get('all', uid: 'me', myBest: 10);
      expect(r['top'], isEmpty);
      expect(r['error'], 'offline');
    });

    test('만료 캐시 + 한도 초과 → 이전 결과(stale)와 quota', () async {
      await cache.get('all', uid: 'me', myBest: 10);
      clock.advance(const Duration(hours: 7));
      src.throwOnTop = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'resource-exhausted',
      );
      final r = await cache.get('all', uid: 'me', myBest: 10);
      expect(r['stale'], isTrue);
      expect(r['error'], 'quota');
      expect((r['top'] as List).length, 20);
      expect(r['myRank'], 201);
    });

    test('실패 후 60초 안 재진입은 서버 호출 0회, 지나면 다시 시도', () async {
      src.throwOnTop = const SocketException('no network');
      await cache.get('all', uid: 'me', myBest: 10);
      src.resetCounts();
      clock.advance(const Duration(seconds: 59));
      final r = await cache.get('all', uid: 'me', myBest: 10);
      expect(src.topCalls + src.countCalls, 0);
      expect(r['error'], 'offline');
      clock.advance(const Duration(seconds: 2));
      src.throwOnTop = null;
      final ok = await cache.get('all', uid: 'me', myBest: 10);
      expect(src.topCalls, 1);
      expect(ok['error'], isNull);
    });

    test('오류 코드 매핑', () {
      FirebaseException fe(String c) =>
          FirebaseException(plugin: 'cloud_firestore', code: c);
      expect(LeaderboardCache.errorCode(fe('unavailable')), 'offline');
      expect(LeaderboardCache.errorCode(fe('resource-exhausted')), 'quota');
      expect(LeaderboardCache.errorCode(fe('permission-denied')), 'unknown');
      expect(LeaderboardCache.errorCode(const SocketException('x')), 'offline');
    });
  });

  test('하루 시나리오: 1인 2세션 × (전체 진입 + 시즌 전환 + 재진입) 읽기 수', () async {
    // spec §3-2 완화 전 = 2 × 1.5 × 101 = 303 (세이브 제외)
    // 완화 후: 세션1 전체 21 + 시즌 21, 세션2(3시간 뒤) 전체 0 + 시즌 21(30분 지남)
    for (var session = 0; session < 2; session++) {
      await cache.get('all', uid: 'me', myBest: 10);
      await cache.get('S47', uid: 'me', myBest: 10);
      await cache.get('all', uid: 'me', myBest: 10);
      await cache.get('S47', uid: 'me', myBest: 10);
      clock.advance(const Duration(hours: 3));
    }
    expect(src.billed, 63);
  });
}
