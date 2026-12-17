// 업무 #454: 계정 창의 "Privacy policy · Terms of use" 링크.
// 네이티브는 허용 목록(policyUrls)의 2개 URL만 연다 — 웹이 임의 URL을 넘겨도 열지 않는다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bounce_tower/main.dart';

void main() {
  const privacy = 'https://dev-hojung.github.io/app-policies/bounce-tower/privacy/';
  const terms = 'https://dev-hojung.github.io/app-policies/bounce-tower/terms/';

  group('policyUriFor (허용 목록)', () {
    test('허용 목록은 app-policies 하이픈 슬러그 2개뿐이다', () {
      expect(policyUrls, {'privacy': privacy, 'terms': terms});
    });

    test('privacy·terms × en·ko', () {
      expect(policyUriFor('privacy', 'en').toString(), privacy);
      expect(policyUriFor('privacy', 'ko').toString(), '$privacy#ko');
      expect(policyUriFor('terms', 'en').toString(), terms);
      expect(policyUriFor('terms', 'ko').toString(), '$terms#ko');
      expect(policyUriFor('terms').toString(), terms);
    });

    test('허용 목록 밖의 값은 null (임의 URL을 열지 않는다)', () {
      for (final bad in <Object?>[
        'https://evil.example/',
        privacy,
        '',
        null,
        'Privacy',
        42,
        const {'kind': 'terms'},
      ]) {
        expect(policyUriFor(bad, 'en'), isNull, reason: '$bad');
      }
    });
  });

  group('계정 창 링크 줄 (index.html)', () {
    final html = File('assets/www/index.html').readAsStringSync();

    test('링크 줄이 en·ko 문구와 함께 항상 표시된다', () {
      final row = RegExp(r'<div class="skip" id="acctPolicyRow"[^>]*>.*?</div>')
          .firstMatch(html)?.group(0);
      expect(row, isNotNull);
      expect(row, isNot(contains('display:none')));
      expect(row, contains('id="acctPolicyPrivacy" data-ko="개인정보처리방침">Privacy policy<'));
      expect(row, contains('id="acctPolicyTerms" data-ko="이용약관">Terms of use<'));
    });

    test('링크 줄은 계정 창(acctmodal) 안, 광고 개인정보 설정 줄 아래에 있다', () {
      final modal = html.indexOf('<div id="acctmodal">');
      final adRow = html.indexOf('id="acctPrivacyRow"');
      final row = html.indexOf('id="acctPolicyRow"');
      final toast = html.indexOf('<div id="toast">');
      expect(modal, greaterThan(0));
      expect(adRow, greaterThan(modal));
      expect(row, greaterThan(adRow));
      expect(row, lessThan(toast));
    });

    test('탭하면 openPolicy 핸들러에 kind만 넘기고 URL은 웹에 두지 않는다', () {
      expect(html, contains("\$('acctPolicyPrivacy').onclick = () => openPolicy('privacy');"));
      expect(html, contains("\$('acctPolicyTerms').onclick = () => openPolicy('terms');"));
      expect(html, contains("callHandler('openPolicy', kind, LANG)"));
      expect(html, isNot(contains('app-policies/bounce-tower')));
    });
  });
}
