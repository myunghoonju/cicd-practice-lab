#!/usr/bin/env bash
# macOS / Linux 용 — Jenkins(Docker) + OrbStack Kubernetes 실습 환경 준비
# (Section 2 실습과 그대로 대응합니다)
set -e

echo "1) Docker 동작 확인"
docker info > /dev/null 2>&1 || { echo "❌ Docker가 실행 중이 아닙니다. OrbStack을 먼저 실행하세요."; exit 1; }
echo "   OK"

echo "2) OrbStack Kubernetes 컨텍스트 확인"
if ! kubectl config get-contexts orbstack > /dev/null 2>&1; then
  echo "❌ 'orbstack' 컨텍스트를 찾을 수 없습니다."
  echo "   OrbStack > Settings > Kubernetes > Enable Kubernetes cluster, Use domain in kubeconfig 를 켜세요."
  exit 1
fi
echo "   OK"

echo "3) kubeconfig 경로를 .env 파일에 기록"
echo "KUBE_CONFIG_PATH=$HOME/.kube/config" > .env
cat .env

echo "4) 네임스페이스 생성 (product-service-dev / staging / prod, argo-rollouts)"
kubectl --context orbstack apply -f k8s-namespaces.yaml

echo "5) Jenkins 컨테이너 빌드 및 기동 (최초 실행 시 수 분 소요될 수 있습니다 — kustomize/kubectl 바이너리 다운로드 포함)"
docker compose down -v 
docker compose build --no-cache
docker compose up -d

echo ""
echo "완료되면 http://localhost:8080 (admin / admin123!) 으로 접속하세요."
echo "  RBAC 실습용 계정도 함께 만들어졌습니다: dev1 / dev12345!, release-mgr / release12345!"
echo "연결 상태를 확인하려면: bash verify.sh"
echo "이어서 ArgoCD를 설치하려면: bash argocd/install-argocd.sh"
