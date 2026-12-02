import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

/// 랭킹 조회 비용 완화 (#153).
///
/// 랭킹을 열 때마다 상위 100개 문서 + count를 읽던 것을
///  · 첫 조회 상위 20개(더 보기 50개)
///  · 보드별 로컬 캐시(메모리 + shared_preferences, TTL)
///  · 내 최고점이 그대로면 count 재조회 없음, 바뀌면 가능한 한 로컬 계산
///  · 새로고침 5분 쿨다운, 실패 후 60초 재조회 금지, 중복 요청 합치기
/// 로 줄인다. Firestore 의존은 [LeaderboardSource]로 분리해 단위 테스트에서
/// 가짜 소스로 호출 수를 센다.

/// 상위 목록 한 행.
class LbEntry {
  final String id;
  final String name;
  final int best;
  const LbEntry(this.id, this.name, this.best);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'best': best};

  static LbEntry fromJson(Map<String, dynamic> m) =>
      LbEntry('${m['id'] ?? ''}', '${m['name'] ?? '???'}', _toInt(m['best']));
}

int _toInt(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// 랭킹 데이터 출처. [board]는 `'all'`(전체) 또는 시즌 ID(`'S12'`).
abstract class LeaderboardSource {
  /// best 내림차순 상위 [limit]개. 읽기 = 결과 문서 수(최소 1).
  Future<List<LbEntry>> top(String board, int limit);

  /// best가 [score]보다 큰 문서 수. 읽기 = 색인 항목 1,000개당 1(최소 1).
  Future<int> countAbove(String board, int score);
}

/// 디버그 검증용 호출 카운터 (F8). 릴리스 빌드에서는 로그를 남기지 않는다.
class LbStats {
  int queries = 0; // 상위 목록 쿼리 수
  int docsRead = 0; // 상위 목록으로 읽은 문서 수(빈 결과는 1로 계산)
  int counts = 0; // count 집계 수
  int writes = 0; // 점수 제출 쓰기 수(RankingService가 올린다)

  /// 과금 기준 읽기 추정치 = 문서 읽기 + count(1,000명 미만 가정 1회씩).
  int get billedReads => docsRead + counts;

  void reset() => queries = docsRead = counts = writes = 0;

  @override
  String toString() =>
      'queries=$queries docs=$docsRead counts=$counts writes=$writes';
}

/// 캐시된 보드 한 개.
class _Board {
  final String board;
  final String? uid; // 이 캐시를 만든 사용자(내 순위 필드의 주인)
  final int fetchedAt; // 상위 목록을 서버에서 받은 시각(ms)
  final int limit; // 요청한 개수(20 또는 50)
  final List<LbEntry> top;
  final int myBest;
  final int? myRank; // null = 아직 모름(count 실패 등)

  const _Board({
    required this.board,
    required this.uid,
    required this.fetchedAt,
    required this.limit,
    required this.top,
    required this.myBest,
    required this.myRank,
  });

  bool get full => top.length >= limit;

  _Board copyWith({List<LbEntry>? top, int? myBest, int? myRank}) => _Board(
    board: board,
    uid: uid,
    fetchedAt: fetchedAt,
    limit: limit,
    top: top ?? this.top,
    myBest: myBest ?? this.myBest,
    myRank: myRank,
  );

  Map<String, dynamic> toJson() => {
    'v': 1,
    'board': board,
    'uid': uid,
    'fetchedAt': fetchedAt,
    'limit': limit,
    'top': top.map((e) => e.toJson()).toList(),
    'myBest': myBest,
    'myRank': myRank,
  };

  static _Board? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    if (m['v'] != 1) return null;
    final list = m['top'];
    if (list is! List) return null;
    return _Board(
      board: '${m['board']}',
      uid: m['uid'] as String?,
      fetchedAt: _toInt(m['fetchedAt']),
      limit: _toInt(m['limit']),
      top: list
          .whereType<Map>()
          .map((e) => LbEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      myBest: _toInt(m['myBest']),
      myRank: m['myRank'] == null ? null : _toInt(m['myRank']),
    );
  }
}

class LeaderboardCache {
  // ── 정책 상수 (대표 확정 전 제안값: #153 spec §10) ──
  static const Duration ttlAll = Duration(hours: 6);
  static const Duration ttlSeason = Duration(minutes: 30);
  static const Duration refreshCooldown = Duration(minutes: 5);
  static const Duration failCooldown = Duration(seconds: 60);
  static const int firstLimit = 20;
  static const int moreLimit = 50;

  static const String keyPrefix = 'rank_cache_';
  static const String _seasonPrefix = 'rank_cache_season_';
  static String storageKey(String board) =>
      board == 'all' ? '${keyPrefix}all' : '$_seasonPrefix$board';

  final LeaderboardSource source;
  final DateTime Function() _now;
  final Future<SharedPreferences> Function() _prefs;
  final LbStats stats = LbStats();

  LeaderboardCache({
    required this.source,
    DateTime Function()? now,
    Future<SharedPreferences> Function()? prefs,
  }) : _now = now ?? DateTime.now,
       _prefs = prefs ?? SharedPreferences.getInstance;

  final Map<String, _Board> _mem = {};
  final Map<String, Future<Map<String, dynamic>>> _inflight = {};
  final Map<String, int> _failAt = {};
  final Map<String, String> _failCode = {};
  int _gen = 0; // clearAll()마다 증가 → 진행 중이던 조회 결과를 버린다

  int get _nowMs => _now().millisecondsSinceEpoch;

  Duration _ttl(String board) => board == 'all' ? ttlAll : ttlSeason;

  /// 보드 조회. 반환 맵은 그대로 JS로 직렬화된다.
  /// `{top:[{name,best,me}], myRank, myBest, fetchedAt, stale, count, canMore, error}`
  /// error: null | 'offline' | 'quota' | 'cooldown' | 'unknown'
  ///  - 'cooldown' + stale=false : 새로고침 5분 쿨다운에 걸려 캐시를 그대로 돌려줌
  ///  - 그 외 error + stale=true : 서버 조회 실패, 만료됐을 수 있는 이전 캐시
  ///  - top이 빈 배열 + error     : 실패했고 캐시도 없음 → 웹은 목업 + 안내
  Future<Map<String, dynamic>> get(
    String board, {
    required String? uid,
    required int myBest,
    String? myName,
    bool more = false,
    bool force = false,
  }) {
    final key = '$board|$uid|$myBest|$more|$force';
    final running = _inflight[key];
    if (running != null) return running; // 중복 요청 합치기
    final f =
        _get(
          board,
          uid: uid,
          myBest: myBest,
          myName: myName,
          more: more,
          force: force,
        ).whenComplete(() {
          // ⚠️ 블록으로 둘 것: `=> _inflight.remove(key)`는 제거된 Future(=자기 자신)를
          // 돌려줘 whenComplete가 그 완료를 기다리며 영원히 멈춘다.
          _inflight.remove(key);
        });
    _inflight[key] = f;
    return f;
  }

  Future<Map<String, dynamic>> _get(
    String board, {
    required String? uid,
    required int myBest,
    String? myName,
    required bool more,
    required bool force,
  }) async {
    final now = _nowMs;
    var entry = await _load(board);
    if (entry != null && entry.uid != uid) {
      // 다른 계정이 만든 캐시: 목록은 공용 데이터라 쓰되 내 순위는 다시 구한다.
      entry = entry.copyWith(myBest: -1, myRank: null);
    }
    final age = entry == null ? null : now - entry.fetchedAt;
    final fresh = age != null && age >= 0 && age < _ttl(board).inMilliseconds;

    // 1) 새로고침 쿨다운: 마지막 서버 조회 5분 안이면 조회하지 않는다.
    if (force &&
        entry != null &&
        age! >= 0 &&
        age < refreshCooldown.inMilliseconds) {
      return _respond(
        await _withMyRank(entry, uid, myBest, myName),
        uid: uid,
        error: 'cooldown',
      );
    }

    // 2) 조회 필요 여부
    final wantLimit = more ? moreLimit : firstLimit;
    final alreadyHasMore = entry != null && entry.limit >= moreLimit;
    final needFetch =
        force ||
        !fresh ||
        (more && !alreadyHasMore && entry!.full); // 덜 찬 목록이면 더 볼 것이 없다

    if (!needFetch && entry != null) {
      return _respond(await _withMyRank(entry, uid, myBest, myName), uid: uid);
    }

    // 3) 실패 직후 60초는 재조회하지 않는다(할당량 초과 시 반복 요청 방지).
    if (_inFailCooldown(board)) {
      return _failed(board, entry, uid, myBest, myName, _failCode[board]!);
    }

    // 4) 서버 조회
    final gen = _gen;
    final List<LbEntry> top;
    try {
      // 만료 후 재조회·새로고침은 20개로 되돌린다(비용 우선). 더 보기만 50개.
      final limit = more ? wantLimit : firstLimit;
      top = await source.top(board, limit);
      stats.queries++;
      stats.docsRead += top.isEmpty ? 1 : top.length;
      final fetched = _Board(
        board: board,
        uid: uid,
        fetchedAt: now,
        limit: limit,
        top: top,
        // 더 보기는 같은 시점 목록을 늘리는 것이라 이전 순위를 그대로 쓴다(count 생략).
        // 만료·새로고침 재조회는 다른 사람 점수가 바뀌었을 수 있어 다시 구한다.
        myBest: more && entry != null ? entry.myBest : -1,
        myRank: more && entry != null ? entry.myRank : null,
      );
      _failAt.remove(board);
      _failCode.remove(board);
      final ranked = await _withMyRank(
        fetched,
        uid,
        myBest,
        myName,
        persist: false,
      );
      if (gen == _gen) await _store(ranked);
      _log('fetch $board limit=$limit');
      return _respond(ranked, uid: uid);
    } catch (e) {
      stats.queries++;
      final code = errorCode(e);
      _failAt[board] = now;
      _failCode[board] = code;
      _log('fetch $board failed: $code');
      return _failed(board, entry, uid, myBest, myName, code);
    }
  }

  bool _inFailCooldown(String board) {
    final at = _failAt[board];
    if (at == null) return false;
    final d = _nowMs - at;
    return d >= 0 && d < failCooldown.inMilliseconds;
  }

  Future<Map<String, dynamic>> _failed(
    String board,
    _Board? entry,
    String? uid,
    int myBest,
    String? myName,
    String code,
  ) async {
    if (entry == null) {
      return {
        'top': const <Map<String, dynamic>>[],
        'myRank': 0,
        'myBest': myBest,
        'fetchedAt': 0,
        'stale': true,
        'count': 0,
        'canMore': false,
        'error': code,
      };
    }
    // 실패 상태에서는 count도 부르지 않는다. 로컬로 알 수 있는 만큼만.
    final local = _localRank(entry, uid, myBest, myName);
    final shown =
        local ??
        (entry.myBest == myBest ? entry : entry.copyWith(myBest: myBest));
    return _respond(shown, uid: uid, stale: true, error: code);
  }

  /// 내 순위를 채운다. 최고점이 그대로면 캐시값, 아니면 로컬 계산, 안 되면 count 1회.
  Future<_Board> _withMyRank(
    _Board entry,
    String? uid,
    int myBest,
    String? myName, {
    bool persist = true,
  }) async {
    if (entry.myBest == myBest && entry.myRank != null) return entry;
    var next = _localRank(entry, uid, myBest, myName);
    if (next == null) {
      int? rank;
      if (!_inFailCooldown(entry.board)) {
        try {
          final above = await source.countAbove(entry.board, myBest);
          stats.counts++;
          rank = above + 1;
        } catch (e) {
          stats.counts++;
          // 다음 진입 때 다시 시도하되, 60초 동안은 count도 막는다.
          _failAt[entry.board] = _nowMs;
          _failCode[entry.board] = errorCode(e);
        }
      }
      next = entry.copyWith(myBest: myBest, myRank: rank);
    }
    if (persist) await _store(next);
    return next;
  }

  /// 캐시 목록만으로 순위를 정할 수 있으면 계산한다.
  /// 목록이 덜 찼거나(전체가 목록 안) 내 점수가 목록 마지막 점수 이상이면,
  /// 나보다 높은 점수는 모두 목록 안에 있다. 순위 = (나보다 큰 점수 수) + 1.
  _Board? _localRank(_Board entry, String? uid, int myBest, String? myName) {
    final others = entry.top.where((e) => e.id != uid).toList();
    final lastBest = entry.top.isEmpty ? 0 : entry.top.last.best;
    final covers = !entry.full || myBest >= lastBest;
    if (!covers) return null;
    final above = others.where((e) => e.best > myBest).length;
    // 목록에 내 행을 새 점수로 반영(목록 안에 들 때만).
    List<LbEntry> top = entry.top;
    if (uid != null && myBest > 0) {
      final mine = entry.top.where((e) => e.id == uid).toList();
      final name = myName ?? (mine.isNotEmpty ? mine.first.name : null);
      final changed = mine.isEmpty || mine.first.best != myBest;
      if (name != null && changed) {
        top = [...others, LbEntry(uid, name, myBest)]
          ..sort((a, b) => b.best.compareTo(a.best));
        if (top.length > entry.limit) top = top.sublist(0, entry.limit);
      }
    }
    return entry.copyWith(top: top, myBest: myBest, myRank: above + 1);
  }

  Map<String, dynamic> _respond(
    _Board b, {
    required String? uid,
    bool stale = false,
    String? error,
  }) {
    return {
      'top': b.top
          .map(
            (e) => {
              'name': e.name,
              'best': e.best,
              'me': uid != null && e.id == uid,
            },
          )
          .toList(),
      'myRank': b.myRank ?? 0,
      'myBest': b.myBest < 0 ? 0 : b.myBest,
      'fetchedAt': b.fetchedAt,
      'stale': stale,
      'count': b.limit,
      'canMore': b.limit < moreLimit && b.full,
      'error': error,
    };
  }

  // ───────────── 저장소 ─────────────

  Future<_Board?> _load(String board) async {
    final m = _mem[board];
    if (m != null) return m;
    try {
      final p = await _prefs();
      final raw = p.getString(storageKey(board));
      if (raw == null) return null;
      final b = _Board.fromJson(jsonDecode(raw));
      if (b == null || b.board != board) return null;
      _mem[board] = b;
      return b;
    } catch (_) {
      return null;
    }
  }

  Future<void> _store(_Board b) async {
    _mem[b.board] = b;
    try {
      final p = await _prefs();
      await p.setString(storageKey(b.board), jsonEncode(b.toJson()));
      if (b.board != 'all') {
        // 시즌이 바뀌면 지난 시즌 캐시는 지운다.
        for (final k in p.getKeys().toList()) {
          if (k.startsWith(_seasonPrefix) && k != storageKey(b.board)) {
            await p.remove(k);
          }
        }
        _mem.removeWhere((k, _) => k != 'all' && k != b.board);
      }
    } catch (_) {}
  }

  /// 시즌이 바뀌었으면 현재 시즌이 아닌 캐시를 지운다.
  Future<void> dropOtherSeasons(String currentSeason) async {
    _mem.removeWhere((k, _) => k != 'all' && k != currentSeason);
    try {
      final p = await _prefs();
      for (final k in p.getKeys().toList()) {
        if (k.startsWith(_seasonPrefix) && k != storageKey(currentSeason)) {
          await p.remove(k);
        }
      }
    } catch (_) {}
  }

  /// 계정 삭제·로그아웃·계정 전환 뒤: 랭킹 캐시 전부 삭제.
  Future<void> clearAll() async {
    _gen++;
    _mem.clear();
    _failAt.clear();
    _failCode.clear();
    try {
      final p = await _prefs();
      for (final k in p.getKeys().toList()) {
        if (k.startsWith(keyPrefix)) await p.remove(k);
      }
    } catch (_) {}
  }

  /// Firestore 오류 → 브리지 오류 코드.
  static String errorCode(Object e) {
    if (e is FirebaseException) {
      switch (e.code) {
        case 'unavailable':
        case 'deadline-exceeded':
          return 'offline';
        case 'resource-exhausted':
          return 'quota';
      }
      return 'unknown';
    }
    if (e is TimeoutException) return 'offline';
    final s = '$e'.toLowerCase();
    if (s.contains('socket') || s.contains('network')) return 'offline';
    return 'unknown';
  }

  void _log(String msg) {
    if (kDebugMode) debugPrint('[rank] $msg · $stats');
  }
}
