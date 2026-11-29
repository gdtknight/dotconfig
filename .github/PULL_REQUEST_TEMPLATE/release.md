## 릴리스 개요
- **릴리스 버전**: `vX.Y.Z`
- **반영 경로**: `release/vX.Y.Z` → `main`

## 주요 포함 변경 사항
- 이전 릴리스 이후 `dev`에 누적된 핵심 기능·수정 요약

## 문서 동기화 체크리스트 (필수)
- [ ] `README.md` / `README.en.md` 최신 상태 반영 (단일 명령 코드 블록 유지)
- [ ] GitHub Wiki (`gdtknight/dotconfig.wiki.git`) 상세 문서 업데이트 완료
- [ ] `docs/ARCHITECTURE.ko.md` / `docs/ARCHITECTURE.md` 동기화 확인

## 검증 및 릴리스 절차
- [ ] 안정화·문서 수정 완료 후 PR을 **Ready for review**로 전환 (`verify` CI 자동 실행)
- [ ] `verify` CI 통과 후 **Create a merge commit**으로 `main` 머지 (Squash 금지)
- [ ] `main` 최신 커밋에 `git tag -a vX.Y.Z -m "Release vX.Y.Z" && git push origin vX.Y.Z` 실행
- [ ] `.github/workflows/release.yml`로 생성된 Draft Release 노트 검수 후 **Publish release** 및 Milestone 종료
- [ ] `.github/workflows/backmerge.yml`로 자동 생성된 `main` → `dev` Back-merge PR을 **Create a merge commit**으로 머지

## 관련 릴리스 이슈
- Closes #