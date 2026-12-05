# 연산 모델

시간만 지정하는 개인별 자동 훈련, 공통·단원별 연산력, 정확도·속도 합산과 단계별 구현 범위는 [개인별 연산 자동 훈련과 연산력 측정 계획](ADAPTIVE_TRAINING_AND_SCORE_PLAN.md)에 정리했다.

두 항 정수 덧셈의 출제 유형, 부호 판단 시간과 4등급 과락선은 [정수 덧셈 v0.1](INTEGER_ADDITION_MODEL.md)에 정리했다.

두 항 정수 뺄셈의 자동 출제 범위와 부호 조합별 과락선은 [정수 뺄셈 v0.1](INTEGER_SUBTRACTION_MODEL.md)에 정리했다.

두 항 정수 곱셈·나눗셈의 세부 유형, 같은 유형 복습과 시간 기준은 [정수 곱셈·나눗셈 v0.1](INTEGER_MULTIPLICATION_DIVISION_MODEL.md)에 정리했다.

학습앱 왼쪽의 **미리 만든 과제 → 연산 과제 만들기**에서 자연수·정수·유리수 사칙연산을 설정한다. **목록에 저장**한 카드를 학생 카드로 끌어다 배정한다. 한 학생에게 바로 낼 때는 **과제 추가 → 연산 → 트레이닝**을 쓴다. 유리수의 초등·중등 출제 범위, 분수·소수 채점 및 시간 기준은 [유리수 사칙연산 v0.2](RATIONAL_MODEL.md)에 정리했다.

수능 목표별 연산 과락선 검토 시 [2027학년도 확통 30문항 풀이 및 기준표 v0.1](calibration/2027-csat-probability-odd.v0.1.md)을 참조한다. 미발행 초안이며, 수정안은 새 버전으로 기록한다.

자연수 덧셈은 이 문서보다 [NATURAL_ADDITION_MODEL.md](NATURAL_ADDITION_MODEL.md)가 우선이고, 출제는 [TRAINING_GENERATOR_IMPLEMENTATION.md](TRAINING_GENERATOR_IMPLEMENTATION.md)가 우선이다. 덧셈은 유형을 고르지 않고 식으로 비용과 시간을 계산한다. 나머지 연산은 아래 유형별 모델이다.

개념 탭 → 오른쪽 연산 손잡이 → 자연수 덧셈 → 자연수 덧셈 모델.

이 칸은 연산 비용, 학생 숙련도, 기준 시간을 서로 다른 숫자로 다룬다. 비용은 작업량이고, 기준 시간은 밀리초이며, 숙련도는 0~100이다. 셋은 바꾸어 쓰지 않는다.

계산식은 `packages/ygg_arithmetic`에 있다. 화면의 시뮬레이터와 보정 판정이 그 함수를 같이 쓴다. 시뮬레이터를 움직여도 운영 값, 학생 기록, 문항 점수는 바뀌지 않는다.

운영에 반영하려면 마이그레이션 `supabase/migrations/20261126040000_arithmetic_model.sql`을 적용한 뒤, 모델 칸의 설정에서 사유를 적고 발행한다. 발행은 정책 버전만 추가한다. `arithmetic_primitives`의 비용과 `est_seconds`, 이미 저장된 문항 난이도는 그대로다.

자연수 사칙연산 테스트는 학습앱에서 출제하고 학생앱에서 응시한다. 내 정보의 나의 연산에서 연산별 시간 내 정답 기록과 복습 문항을 확인한다. 뺄셈 기준은 [자연수 뺄셈 모델](NATURAL_SUBTRACTION_MODEL.md), 곱셈·나눗셈 기준은 [자연수 곱셈·나눗셈 모델](NATURAL_MULTIPLICATION_DIVISION_MODEL.md)에 있다. 보정 칸의 학생 수는 가상 입력이다. 교육과정 규칙은 [CURRICULUM_INTEGRATION.md](CURRICULUM_INTEGRATION.md).

자세한 식은 [MODEL_SPEC.md](MODEL_SPEC.md), 테이블은 [DATA_DICTIONARY.md](DATA_DICTIONARY.md), 조작은 [ADMIN_GUIDE.md](ADMIN_GUIDE.md), 남은 일은 [ROADMAP.md](ROADMAP.md).
