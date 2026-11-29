---
name: 릴리스 준비 (Release)
about: release-cut.yml로 release/vX.Y.Z 분기 후 main 반영, Draft Release 발행 및 main→dev 역머지
title: "[Release] vX.Y.Z"
labels: release
---

## 릴리스 대상
- **버전**: `vX.Y.Z`
- **반영 경로**: `dev` → `release/vX.Y.Z` → `main` → `dev` (자동 Back-merge)

## 변경 요약
- 포함할 주요 기능, 버그 수정, 구조 변경 요약

## 문서 동기화 체크리스트 (필수)
- [ ] `README.md` / `README.en.md` 최신화 (블록당 단일 명령 `bash` 규칙 유지)
- [ ] GitHub Wiki (`gdtknight/dotconfig.wiki.git`) 관련 기술 페이지 업데이트
- [ ] `docs/ARCHITECTURE.ko.md` / `docs/ARCHITECTURE.md` 변경 여부 점검

## 배포 체크리스트
- [ ] `Release Cut` 워크플로우(`.github/workflows/release-cut.yml`) 실행으로 `release/vX.Y.Z` 및 Draft Release PR 생성 (필요 시 `vX.Y.Z-rc.1` Pre-release 포함)
- [ ] `release/vX.Y.Z` 안정화 및 문서 동기화 완료 후 Draft PR을 **Ready for review**로 전환
- [ ] `verify` CI 통과 후 **Create a merge commit**으로 `main` 머지 (Squash 금지)
- [ ] `main` 최신 커밋에 `git tag -a vX.Y.Z -m "Release vX.Y.Z" && git push origin vX.Y.Z` 푸시 → Draft Release 노트 검수 및 Publish
- [ ] 자동 생성된 `main` → `dev` Back-merge PR(`.github/workflows/backmerge.yml`)을 **Create a merge commit**으로 머지
- [ ] Milestone `vX.Y.Z` 종료 및 `release/vX.Y.Z` 브랜치 정리 확인