#!/usr/bin/env bash
# App Store Connect 스크린샷: 아이폰 6.9"(1320x2868) · 아이패드 13"(2064x2752) × 한국어·영어
set -e
cd "$(dirname "$0")"
for lang in ko en; do
  SHOT_LANG=$lang SHOT_W=440  SHOT_H=956  SHOT_SCALE=3 SHOT_OUT=screenshots-ios/iphone-6.9/$lang node shots.mjs
  SHOT_LANG=$lang SHOT_W=1032 SHOT_H=1376 SHOT_SCALE=2 SHOT_OUT=screenshots-ios/ipad-13/$lang   node shots.mjs
done
