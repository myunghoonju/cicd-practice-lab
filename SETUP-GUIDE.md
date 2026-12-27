# 처음부터 staging 승인 배포, ArgoCD 설치까지 (섹션 2~5 준비)

2026-12-23 정리. macOS + OrbStack 기준이고, dev(빌드 #8)와 staging(빌드 #10)에서 성공한 설정을 적었다.
저장소는 모두 `~/Projects` 아래에 clone했다고 가정한다. 다른 위치면 명령의 경로만 바꾼다.
PAT와 kubeconfig 내용은 비밀 값이므로 이 문서에 적지 않는다.

## 완성된 모습

```
GitHub (private)
├─ product-service            앱 코드 + Dockerfile + Jenkinsfile
└─ product-service-manifests  Kustomize 매니페스트
        │ clone (PAT)
        ▼
Mac의 OrbStack
├─ 컨테이너 jenkins-k8s-lab (localhost:8080)
│    1. Checkout      product-service clone
│    2. Build         ./gradlew bootJar
│    3. Docker Build  product-service:<빌드 번호>
│    4. Deploy        매니페스트 clone → kubectl apply -k → kubectl set image
└─ Kubernetes (https://k8s.orb.local:26443)
     └─ 네임스페이스 product-service-dev: Deployment, Service, Pod
```

## 준비물

| 항목 | 용도 | 확인 |
| --- | --- | --- |
| OrbStack | Docker와 Kubernetes | `docker info` |
| kubectl | 클러스터 조회 | `kubectl version --client` |
| git, GitHub 계정 | 저장소 2개 | `git --version` |
| JDK 17 | Mac에서 앱을 직접 빌드할 때만 | `/usr/libexec/java_home -v 17` |
| `cicd-practice-lab` | Jenkins 설치 파일 | `ls ~/Projects/cicd-practice-lab/infra` |

Jenkins, docker CLI, kustomize는 Mac에 설치하지 않아도 된다. Jenkins 이미지 안에 들어 있다.

## 1단계. OrbStack Kubernetes 켜기

OrbStack > Settings > Kubernetes에서 두 옵션을 켠다.

- **Enable Kubernetes cluster**: 클러스터를 만들고 `~/.kube/config`에 `orbstack` 컨텍스트를 기록한다.
- **Use domain in kubeconfig**: 주소를 `127.0.0.1` 대신 `k8s.orb.local`로 기록한다. 컨테이너 안에서 `127.0.0.1`은 컨테이너 자신이라, 이 옵션이 없으면 Jenkins가 클러스터에 접속하지 못한다.

```bash
kubectl config use-context orbstack
kubectl get nodes                                 # orbstack  Ready
kubectl config view --minify | grep server        # https://k8s.orb.local:26443
```

## 2단계. GitHub 저장소와 PAT

1. private 저장소 `product-service`, `product-service-manifests`를 만들고 `~/Projects`에 clone한다.
2. GitHub > Settings > Developer settings > Personal access tokens > Fine-grained tokens에서 PAT를 만든다.

| 항목 | 값 |
| --- | --- |
| Repository access | Only select repositories → 위 저장소 2개 |
| Permissions > Contents | Read and write (쓰기는 섹션 6에서 필요) |

3. PAT를 Jenkins에 넣기 전에 Mac에서 확인한다. Username은 `myunghoonju`, Password는 PAT를 입력한다.

```bash
git -c credential.helper= ls-remote https://github.com/myunghoonju/product-service.git HEAD
```

커밋 해시가 나오면 정상이다. `-c credential.helper=`는 Mac에 저장된 인증 정보를 쓰지 않게 한다.

## 3단계. 앱 저장소 `product-service`

| 파일 | 작성 방법 | 핵심 |
| --- | --- | --- |
| `src/` | `cicd-practice-lab/product-service/src`에서 복사 | `GET /api/products`, `/actuator/health` |
| `settings.gradle` | 직접 작성 | `rootProject.name='product-service'` |
| `build.gradle` | 직접 작성 | Spring Boot 3.3.4, `web`, `actuator`, `test` |
| `gradlew`, `gradle/wrapper/` | 생성 명령으로 만들기 | Gradle 8.14.9, `gradlew`는 실행 권한이 있어야 함 |
| `Dockerfile` | 직접 작성 | JDK 17로 빌드하고 `eclipse-temurin:17-jre`로 실행 |
| `Jenkinsfile` | 직접 작성 | 아래 표 |

`actuator`가 빠지면 `/actuator/health`가 없어서 Kubernetes의 probe가 실패한다.
`.gitignore`가 `*.jar`를 제외한다면 `gradle-wrapper.jar`는 예외로 둬야 한다. 없으면 Jenkins의 `./gradlew`가 실패한다.

`Jenkinsfile`에서 확인할 값:

| 위치 | 값 | 기준 |
| --- | --- | --- |
| `parameters` | 이름 `TARGET_ENV`, 선택지 `dev`, `staging`, `prod` | 매니페스트의 `overlays/` 폴더 이름과 같아야 함 |
| `MANIFESTS_REPO` | `github.com/myunghoonju/product-service-manifests.git` | `https://`는 붙이지 않음 |
| `credentialsId` | `kubeconfig-orbstack`, `gitops-repo-cred` | Jenkins에 등록한 ID와 같아야 함 |
| `kubectl --context` | `orbstack` | kubeconfig의 컨텍스트 이름 |
| 처음에 주석 처리할 단계 | Test, Approval(10단계), Update GitOps Repo(섹션 6), `post`(9단계) | `stages`와 `pipeline`을 닫는 `}` 두 개는 남겨야 함 |

이미지를 만들어 확인한 뒤 push한다.

```bash
cd ~/Projects/product-service
docker build -t product-service:local .
docker run --rm -p 8081:8080 product-service:local
# 다른 터미널에서
curl http://localhost:8081/api/products
```

8080은 Jenkins가 쓰므로 8081로 연다. `product-service:local`은 매니페스트의 기본 태그라서 만들어 두어야 한다.

## 4단계. 매니페스트 저장소 `product-service-manifests`

```
base/
├─ deployment.yaml      image: product-service:local, 8080, probe 2개
├─ service.yaml         ClusterIP 8080 → 8080
└─ kustomization.yaml   위 두 파일
overlays/
├─ dev/kustomization.yaml       namespace product-service-dev,     replicas 1
├─ staging/kustomization.yaml   namespace product-service-staging, replicas 2
└─ prod/kustomization.yaml      아직 비어 있음 (섹션 6)
```

Deployment의 `selector.matchLabels`, Pod의 `labels`, Service의 `selector`는 모두 `app: product-service`로 같아야 한다.
컨테이너 이름도 `product-service`여야 한다. `kubectl set image deployment/product-service product-service=...`에서 `=` 앞의 값이 컨테이너 이름이다.

```bash
cd ~/Projects/product-service-manifests
kubectl kustomize overlays/dev        # 적용하지 않고 결과만 출력
```

확인한 뒤 push한다. Jenkins는 Mac의 파일이 아니라 GitHub의 내용을 읽는다.

## 5단계. Jenkins 설치

```bash
cd ~/Projects/cicd-practice-lab/infra
bash setup-mac.sh      # 처음 한 번만
bash verify.sh         # 1분쯤 뒤
```

`setup-mac.sh`가 하는 일:

1. Docker와 `orbstack` 컨텍스트 확인
2. `.env`에 kubeconfig 경로 기록
3. 네임스페이스 생성 (`product-service-dev`, `-staging`, `-prod`, `argo-rollouts`)
4. Jenkins 이미지 빌드, 컨테이너 시작

**주의: 다시 실행하지 않는다.** 안에 `docker compose down -v`가 있어 Job과 Credentials가 지워진다.

이미지 빌드가 중간에 실패했다면 3번까지는 끝난 상태이므로 남은 명령만 실행한다.

```bash
docker compose --progress plain build 2>&1 | tee /tmp/jenkins-build.log
docker compose up -d
bash verify.sh
```

`verify.sh` 3)번이 `HTTP 200`, 4)번이 성공이면 http://localhost:8080 에 `admin / admin123!`로 로그인한다.

## 6단계. Jenkins Credentials 등록

Manage Jenkins > Credentials > System > Global credentials > Add Credentials

| ID | Kind | 값 | 쓰는 곳 |
| --- | --- | --- | --- |
| `gitops-repo-cred` | Username with password | `myunghoonju` + PAT | Job의 Checkout, 매니페스트 clone |
| `kubeconfig-orbstack` | Secret file | `~/.kube/config` | `kubectl` |

- `.kube`는 숨김 폴더다. 파일 선택 창에서 `Cmd+Shift+G`를 누르고 `~/.kube/config`를 입력한다.
- 파일 경로가 아니라 내용이 저장된다. 다른 Mac을 쓰거나 클러스터를 초기화하면 같은 ID로 다시 등록한다.
- 강의와 원본 Jenkinsfile의 ID는 `kubeconfig-docker-desktop`이다. 이 실습에서는 `kubeconfig-orbstack`으로 바꿨으므로 Jenkinsfile의 `credentialsId`도 같은 값으로 쓴다.

## 7단계. Pipeline Job 생성

New Item > 이름 `product-service-pipeline` > Pipeline

| 항목 | 값 |
| --- | --- |
| Definition | Pipeline script from SCM |
| SCM | Git |
| Repository URL | `https://github.com/myunghoonju/product-service.git` |
| Credentials | `gitops-repo-cred` |
| Branch Specifier | `*/main` |
| Script Path | `Jenkinsfile` |

- 이름은 `product-service`로 시작해야 한다. `casc/jenkins.yaml`의 역할이 `product-service.*`에 맞는 Job에만 적용된다.
- "이 빌드는 매개변수가 있습니다"는 직접 채우지 않는다. 첫 빌드 때 `Jenkinsfile`의 `parameters`가 등록된다.

## 8단계. 실행과 확인

첫 실행은 **Build Now**, 그다음부터는 **Build with Parameters > `dev`**.

```bash
docker images product-service                     # 빌드 번호 태그
kubectl -n product-service-dev get deploy,pods    # 1/1, Running
kubectl -n product-service-dev get deploy product-service \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
curl http://product-service.product-service-dev.svc.cluster.local:8080/api/products
```

상품 3개가 JSON으로 나오면 완료다. OrbStack에서는 Mac에서 `*.svc.cluster.local` 주소로 바로 접속된다.

## 9단계. Slack 알림 (선택)

1. Slack 앱을 만들고 워크스페이스에 설치한다. Bot token(`xoxb-`로 시작)에 `chat:write` 권한이 있어야 한다. App token, Client secret, Signing secret은 쓰지 않는다.
2. 알림을 받을 채널에서 봇을 초대한다: `/invite @<앱 이름>`
3. Jenkins Credentials에 등록한다: Kind는 Secret text, Secret은 Bot token, ID는 `slack-token`
4. `infra/casc/jenkins.yaml`의 `unclassified` 아래를 고친다.

```yaml
  slackNotifier:
    teamDomain: "running-away"        # https://<이 부분>.slack.com, 앱 이름이 아님
    tokenCredentialId: "slack-token"  # 토큰이 아니라 Credential ID
    botUser: true                     # 화면의 Custom slack app bot user
    room: "#deploy"
```

5. "다시 시작할 때"의 `docker cp`, `docker restart`로 반영한다. Jenkins는 시작할 때마다 이 파일의 값을 적용하므로, 화면에서만 바꾸면 재시작할 때 되돌아간다.
6. Manage Jenkins > System > Slack > Test Connection이 `Success`인지 확인한다.
7. `Jenkinsfile`의 `post` 블록 주석을 푼다. 빌드가 끝나면 `slackSend`가 `#deploy`로 결과를 보낸다.

토큰은 파일, 커밋, 스크린샷에 남기지 않는다. 노출되면 Slack 앱 설정에서 폐기하고 다시 발급한다.

## 10단계. staging 승인 배포

`Jenkinsfile`에서 `Approval` 단계의 주석을 풀고 아래 값을 확인한 뒤 push한다.

```groovy
when {
  expression { params.TARGET_ENV != 'dev' }   // staging, prod는 승인 필요
}
...
input message: "${params.TARGET_ENV} approve deploy?",
      submitter: 'release-mgr'                // 사용자 ID
```

`submitter`는 로그인한 사람의 사용자 ID나 그룹 이름과 비교한다. 강의의 `release-managers`는 `casc/jenkins.yaml`의 역할 이름이라 일치하지 않는다. LDAP이나 SSO를 연결하면 그룹 이름을 쓸 수 있다.

Deploy 단계의 `set image` 아래에는 한 줄을 추가한다. `set image`는 새 Pod를 기다리지 않고 끝나므로, 이 줄이 없으면 앱이 뜨지 않아도 빌드가 성공한다.

```bash
kubectl --context orbstack -n product-service-${TARGET_ENV} rollout status deployment/product-service --timeout=120s
```

**Build with Parameters > `staging`**으로 실행하고, 멈추면 시크릿 창에서 로그인해 확인한다. 같은 브라우저에서는 `admin` 로그인이 유지된다.

| 계정 | 승인 | 이유 |
| --- | --- | --- |
| `dev1` / `dev12345!` | 불가 | `submitter`와 ID가 다름 |
| `release-mgr` / `release12345!` | 가능 | `submitter`와 ID가 같음 |
| `admin` / `admin123!` | 가능 | Administer 권한이 있어 `submitter`와 상관없음. 그래서 `admin`으로는 설정이 맞는지 확인할 수 없다 |

15분 안에 승인하지 않으면 빌드가 중단된다. 이미 멈춰 있는 빌드에는 `Jenkinsfile` 수정이 반영되지 않으므로 중단하고 새로 실행한다.

```bash
kubectl -n product-service-staging get deploy,pods    # 2/2, Running
```

## 11단계. ArgoCD 설치 (섹션 5 준비)

```bash
cd ~/Projects/cicd-practice-lab/infra
bash argocd/install-argocd.sh
kubectl --context orbstack -n argocd get pods    # 7개 모두 1/1, Running
```

스크립트는 `argocd` 네임스페이스를 만들고 공식 `stable` 매니페스트를 적용한다. `stable`은 최신 버전을 따라가므로 설치 시점마다 버전이 다를 수 있다 (2026-12-27에는 v3.6.7).
스크립트는 `argocd-server`만 기다리므로 나머지 Pod는 마지막 명령으로 확인한다.

1. https://argocd-server.argocd.svc.cluster.local 에 접속한다. 인증서 경고는 무시한다. OrbStack에서는 스크립트가 안내하는 port-forward가 필요 없다.
2. `admin`과 스크립트가 4)번에 출력한 초기 비밀번호로 로그인한다.
3. User Info > Update Password에서 `admin123!`로 바꾼다.
4. Settings > Repositories > Connect Repo에서 매니페스트 저장소를 등록한다. private 저장소라 등록하지 않으면 ArgoCD가 읽지 못한다.

| 항목 | 값 |
| --- | --- |
| 연결 방식 | HTTPS |
| Type | git |
| Repository URL | `https://github.com/myunghoonju/product-service-manifests.git` |
| Username / Password | `myunghoonju` / 2단계의 PAT |

Connection Status가 `Successful`이면 완료다.

## 실제로 겪은 오류

| 메시지 | 원인 | 해결 |
| --- | --- | --- |
| `jenkins-plugin-cli ... exit code: 1` | 플러그인 다운로드 실패. 같은 파일로 다시 실행하니 성공해 일시적인 네트워크 문제로 추정 | 5단계의 `docker compose build`부터 다시 |
| `Invalid username or token` | GitHub 비밀번호를 넣었거나 PAT가 잘못됨 | 2단계 명령으로 PAT 확인 후 Credential 수정 |
| `Could not find credentials entry with ID 'kubeconfig-docker-desktop'` | Credential 미등록, 또는 Jenkinsfile과 등록한 ID가 다름 | 6단계 |
| `context "docker-desktop" does not exist` | kubeconfig에는 `orbstack`만 있음 | `--context orbstack`으로 바꾸고 push |
| Slack Test Connection: `not_in_channel` | 봇이 채널에 들어가 있지 않음 | 채널에서 `/invite @<앱 이름>` |
| `release-mgr`로 승인이 안 됨 | `submitter`에 역할 이름 `release-managers`를 적음 | 사용자 ID `release-mgr`로 변경 |
| (실행 전 발견) `Jenkinsfile`의 `}` 부족 | `stages`를 닫는 괄호까지 주석 처리 | 괄호 복구 |
| (실행 전 발견) 파라미터 Name이 `dev` | Name은 변수 이름 | `TARGET_ENV` |
| Pod 이벤트 `secret "argocd-redis" not found` | 이 Secret은 redis Pod가 시작하면서 만든다. 먼저 뜬 Pod가 잠시 찾지 못함 | 조치 불필요. 잠시 뒤 Running이 되는지만 확인 |

## 다시 시작할 때

OrbStack을 켜면 Jenkins도 자동으로 시작된다(`restart: unless-stopped`). 직접 멈췄다면 `docker start jenkins-k8s-lab`.

| 바꾼 파일 | 반영 방법 |
| --- | --- |
| `infra/Dockerfile`, `infra/plugins.txt` | `docker compose build && docker compose up -d` |
| `infra/casc/jenkins.yaml` | 다시 빌드해도 반영되지 않는다. 이 파일은 `jenkins_home` 볼륨 안에 있고, 볼륨에는 처음 만들 때의 내용이 남는다. 아래 명령으로 복사한다 |

```bash
cd ~/Projects/cicd-practice-lab/infra
docker cp casc/jenkins.yaml jenkins-k8s-lab:/var/jenkins_home/casc.yaml
docker restart jenkins-k8s-lab
```

## 아직 하지 않은 것

- `Test` 단계 주석 해제 (섹션 4 나머지)
- `overlays/prod` 작성, `Update GitOps Repo` 단계 (섹션 6)
