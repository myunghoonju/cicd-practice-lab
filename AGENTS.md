# Agent Guide

이 저장소는 인프런 "Jenkins와 ArgoCD로 배우는 실전 GitOps CI/CD" 강의 실습용이다.

## 먼저 읽을 것

학습 계획, 진행 상태, 다음 할 일은 블로그 저장소에서 관리한다.

- 저장소: https://github.com/myunghoonju/MyungHoon_Ju
- 파일: `_pages/Study/gitops-cicd/plan.md`
- "현재 상태 / 다음 할 일" 섹션부터 읽고 이어서 진행한다.

## 환경

- 강의 자료는 Docker Desktop 기준이지만, 이 실습은 **OrbStack**으로 진행한다.
- kubectl 컨텍스트: `orbstack` (`docker-desktop` 아님)
- Jenkins 컨테이너에서 K8s API 접속: `k8s.orb.local` (OrbStack "Use domain in kubeconfig" 사용)
- 자세한 변경 사항은 plan.md의 "OrbStack 적용 사항" 참고

## 작업 규칙

- 에이전트는 실습 가이드만 제공한다. 설치, 배포, 클러스터 변경 명령은 실행하지 않고, 조회 명령도 사용자가 요청할 때만 실행한다.
- 학습 기록(plan.md, 날짜별 기록)은 사용자 허가를 받은 뒤에만 수정한다.
- commit, push는 사용자가 직접 한다.
- GitHub PAT, kubeconfig 같은 비밀 정보는 커밋하지 않는다. 강의 기본 계정(admin/admin123! 등)은 연습용이라 기록해도 된다.
