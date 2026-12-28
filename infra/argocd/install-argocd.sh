#!/usr/bin/env bash
# ArgoCD를 (Jenkins가 배포 중인 것과) 동일한 Docker Desktop Kubernetes 클러스터에 설치합니다.
#
# 왜 K8s에 설치하나요?
#   ArgoCD는 Kubernetes API를 직접 감시·제어하는 컨트롤러입니다.
#   "Docker 컨테이너로만" 띄우는 방식은 존재하지 않습니다 — 반드시 어떤 Kubernetes 클러스터를
#   대상으로 동작해야 하므로, 이미 켜져 있는 Docker Desktop Kubernetes를 그대로 쓰는 것이
#   별도 클러스터를 새로 준비하는 것보다 훨씬 간단하고 실습하기 쉽습니다.
set -e

echo "1) argocd 네임스페이스 생성"
kubectl --context docker-desktop create namespace argocd --dry-run=client -o yaml | \
  kubectl --context docker-desktop apply -f -

echo "2) ArgoCD 설치"
kubectl --context docker-desktop apply --server-side --force-conflicts -n argocd -f \
  https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

echo "3) 컴포넌트 기동 대기 (수 분 소요될 수 있습니다)"
kubectl --context docker-desktop -n argocd rollout status deploy/argocd-server --timeout=180s

# 사내망은 GitHub TLS를 사내 CA로 재서명합니다. repo-server가 이 CA를 모르면
# "x509: certificate signed by unknown authority"로 저장소를 읽지 못하므로
# argocd-tls-certs-cm에 github.com용 CA를 등록합니다.
CORP_CA="${CORP_CA:-$(cd "$(dirname "$0")/../.." && pwd)/product-service/corp-ca.pem}"
if [ -f "$CORP_CA" ]; then
  echo "3-1) 사내 CA를 github.com용으로 등록 ($CORP_CA)"
  kubectl --context docker-desktop -n argocd create configmap argocd-tls-certs-cm \
    --from-file=github.com="$CORP_CA" --dry-run=client -o yaml | \
    kubectl --context docker-desktop -n argocd apply -f -
  kubectl --context docker-desktop -n argocd label configmap argocd-tls-certs-cm \
    app.kubernetes.io/name=argocd-tls-certs-cm app.kubernetes.io/part-of=argocd --overwrite
  kubectl --context docker-desktop -n argocd rollout restart deploy/argocd-repo-server
  kubectl --context docker-desktop -n argocd rollout status deploy/argocd-repo-server --timeout=180s
else
  echo "3-1) 사내 CA 파일이 없어 건너뜁니다 ($CORP_CA). 사내망이면 CORP_CA=<경로>로 다시 실행하세요."
fi

echo "4) 초기 admin 비밀번호"
kubectl --context docker-desktop -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d
echo ""

echo "5) UI 접속: 아래 명령 실행 후 https://localhost:8443 접속 (인증서 경고는 무시)"
echo "   kubectl --context docker-desktop port-forward svc/argocd-server -n argocd 8443:443"
