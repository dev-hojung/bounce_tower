// #153 웹(index.html) 쪽 랭킹 비용 완화 배선 검사.
// 판정 로직 자체(submitPending 등)는 개발 보고서의 node 검증으로 확인했고,
// 여기서는 회귀로 조건이 빠지지 않게 문자열로 고정한다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final html = File('assets/www/index.html').readAsStringSync();

  test('commitRun: 최고점(전체·시즌)이 오른 판에서만 제출한다', () {
    final i = html.indexOf('function commitRun()');
    final body = html.substring(i, html.indexOf('function revive()', i));
    expect(
      body,
      contains(
        'const improved = score > SAVE.best || score > SAVE.season.best;',
      ),
    );
    expect(
      body.indexOf('const improved'),
      lessThan(body.indexOf('if (score > SAVE.best) SAVE.best = score;')),
      reason: '갱신 전 값과 비교해야 한다',
    );
    expect(body, contains('if (improved) submitScoreNative();'));
    expect(
      RegExp(r'^\s*submitScoreNative\(\);', multiLine: true).hasMatch(body),
      isFalse,
    );
  });

  test('앱 시작 동기화는 놓친 제출이 있을 때만 제출한다', () {
    expect(
      html,
      contains(
        'if (submitPending(loadSubmitted(), submitSnapshot())) submitScoreNative();',
      ),
    );
    expect(html, isNot(contains('if (SAVE.best > 0) submitScoreNative();')));
  });

  test('제출 완료 기록은 SAVE가 아닌 별도 키(클라우드 쓰기 없음)', () {
    expect(html, contains("const SUBMIT_KEY = 'bt_submitted_v1';"));
    expect(html, isNot(contains('SAVE.submitted')));
  });

  test('랭킹 조회는 opts(more/force/name)를 넘기고 갱신 줄·더 보기가 있다', () {
    expect(
      html,
      contains(
        '{ more: !!opts.more, force: !!opts.force, name: SAVE.nickname }',
      ),
    );
    expect(html, contains('<div class="rankmeta" id="rankMeta"></div>'));
    expect(html, contains("renderRank({ force: true })"));
    expect(html, contains("renderRank({ more: true })"));
    expect(html, contains('if (seq !== _rankSeq) return;'));
  });
}
