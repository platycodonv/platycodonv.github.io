---
title: "DynamoDB 테이블 비용 줄이기 (월 $326 → $0) — On-Demand 전환과 3중 검증"
date: 2026-12-17 15:00:00 +0900
categories: [dev]
tags: [aws, dynamodb, cost-optimization, cloudwatch, on-demand, finops]
when: "2026년 12월"
type: ["인프라"]
topic: ["AWS"]
---

| 구분 | 내용 |
|---|---|
| **🏷️ 유형** | <a class="badge rounded-pill text-bg-success" href="/?type=%EC%9D%B8%ED%94%84%EB%9D%BC">인프라 · 비용 최적화</a> |
| **🧩 주제** | <a class="badge rounded-pill text-bg-info" href="/?topic=AWS">AWS DynamoDB</a> <span class="badge rounded-pill text-bg-info">CloudWatch</span> <span class="badge rounded-pill text-bg-info">FinOps</span> |
| **📝 세줄요약** | 1. **문제** <br>장기간 실제 호출이 `0건`이나 매달 고정비가 지출되는 테이블 다수 존재<br><br>2. **판단 및 실행** <br>CloudWatch + 소스코드 + 타 AWS 서비스 의존성 교차 검증<br>**`On-Demand(종량제)` 전환 + `최대 처리량 상한`** <br><br>3. **결과** <br>대상 테이블 모두 무중단으로 전환<br>**처리량 고정비를 월 약 $326 → $0**  <br>장애 리스크와 요금 폭탄 우려 차단 |
{: .post-meta }

## 1. 배경 — DynamoDB의 2가지 과금 방식과 숨은 고정비 발견

AWS DynamoDB는 처리량(읽기/쓰기)에 대해 **2가지 과금 방식**을 제공합니다.

| 과금 방식 | 동작 원리 | 트래픽 `0건` 시 과금 | 적합한 경우 |
|---|---|---|---|
| **Provisioned** (월정액) | 읽기(RCU)·쓰기(WCU) 사전 예약 | **예약 용량만큼 고정 과금** | 트래픽이 크고 일정한 현역 테이블 |
| **On-Demand** (종량제) | 실제 요청 건수만큼 사후 과금 | **`$0` (처리량 비용 없음)** | 트래픽이 불규칙하거나 미사용 테이블 |

문제는 **`Provisioned`(월정액)** 방식으로 생성된 테이블들 중 일부에서  
실제 호출량이 0인데도 예약된 RCU/WCU 자리값 때문에  
매달 수십만 원의 고정비가 그대로 나가고 있다는 점이었습니다.  
*<u>(참고로 DynamoDB에 대한 별도 RI 계약은 진행되지 않은 상태였습니다.)</u>*

비용 절감을 위해 현재 **`Provisioned` 방식으로 고정비가 발생 중인 테이블**을  
1차 점검 대상으로 특정한 후, 그중 실제로 사용하지 않는 테이블을 가려내기 시작했습니다.

---

## 2. 검증 — CloudWatch, 소스코드, 의존성

다음과 같은 3단계를 거쳐 대상을 확정했습니다.

| 단계 | 검증 기준 | 핵심 확인 사항 |
|---|---|---|
| **1단계: CloudWatch 15개월** | `Consumed` RCU/WCU 455일 합계 | 실사용 중인 현역 테이블 제외 |
| **2단계: 전체 코드 교차 검증** | 전체 운영 리포지토리 테이블명 검색 | 🔴 **호출 0건이지만 코드에 매핑된 테이블 → 제외 대상** |
| **3단계: 의존성** | Stream · Lambda 트리거 연결 여부 | 트리거 설정 유무 |

> ❗ **CloudWatch만 맹신하면 안 되는 이유**
> 1단계에서 최근 1년~15개월 호출이 `0건`으로 확인된 테이블 중 일부가 소스코드 확인 결과 **실제 운영 코드에 엔티티/매퍼로 매핑**되어 있었습니다. 당장 트래픽이 없더라도 향후 기능 재사용 시 영향을 줄 수 있고 월 비용도 소액(약 700원)이라 대상에서 제외했습니다. 3단계의 경우도 동일하나 별도의 트리거 설정은 존재하지 않았습니다.

---

## 3. 해결 전략 — 'On-Demand + 상한선' 전환

대상 테이블들 중 아예 데이터가 0건인 빈 테이블도 있었지만,  
바로 삭제(`DROP`)하지 않고 **1단계로 `On-Demand` 전환**을 선택했습니다.

근거는 다음과 같습니다.

- **장애 리스크 0%**: 테이블·스키마·IAM 권한이 그대로 유지되므로, 혹시 파악하지 못한 레거시 호출이 들어오더라도 에러가 나지 않습니다.
- **즉시 롤백 가능**: 이상 징후가 보일 시 **10초 만에 원래 `Provisioned`로 복구**할 수 있습니다.
- **비용 절감 효과 동일**: 트래픽이 0건이면 처리량 비용은 삭제한 것과 똑같이 **월 `$0`** 이 됩니다.

<details markdown="1">
<summary><strong>❗ 온디맨드로 바꾼 이후에 주의점 (상한선 설정)</strong></summary>

On-Demand의 경우 장점만 있는 것은 아닙니다.  
기본적으로 트래픽이 몰리면 초당 최대 40,000 요청까지 자동으로 받기 때문에,  
배치 무한 루프나 비정상 공격이 유입되면 예상치 못한 요금이 나올 수 있습니다.

이를 막기 위해 AWS DynamoDB의 **`최대 테이블 처리량(OnDemandThroughput)`** 옵션을 함께 설정했습니다.

- **설정값**: `MaxReadRequestUnits = 10`, `MaxWriteRequestUnits = 10` *(초당 읽기/쓰기 10건 상한)*
- **효과**:
  1. 평시(트래픽 0): 처리량 비용 **월 `$0`**
  2. 혹시 모를 단발 레거시 호출: 초당 10건까지는 정상 응답 (**장애 0%**)
  3. 비정상 폭주·공격 유입: 초당 10건 초과분은 DynamoDB가 자동 쓰로틀링(차단) → **요금 폭탄 0%**

</details>

---

## 4. CloudWatch 확인 시 유의점

작업을 진행하며 CloudWatch 확인 시 헷갈렸던 부분들이 몇 가지 있었습니다.

1. **`Provisioned` vs `Consumed` 지표 혼동 주의**
   - `ProvisionedRead/WriteCapacityUnits`는 실사용량이 아니라 **"돈 내고 예약해 둔 고정 자리 수(100/300)"**입니다. 호출이 0건이어도 그래프에 100/300 선이 그대로 찍힙니다.
   - 실제 트래픽 확인은 **`ConsumedReadCapacityUnits` · `ConsumedWriteCapacityUnits`** 로 봐야 합니다.
2. **통계는 `합계(Sum)`, 기간은 `1일(1d)` 필수**
   - `평균(Average)`으로 보면 하루에 1~2건 호출이 있어도 `0.0001`처럼 0에 묻힙니다. **`합계(Sum)`** 로 봐야 단 1건만 있어도 `1`로 뚜렷하게 보입니다.
   - AWS CloudWatch 정책상 **`5분` 지표는 63일까지만 보존**되므로, 15개월(455일) 전체를 보려면 반드시 **`기간: 1일`(또는 `1시간`)** 로 맞춰야 합니다.

---

## 5. 전환 실행 및 결과 (`Before → After`)

가장 먼저 빈 테이블 1개를 AWS 콘솔에서 직접 전환해 동작을 확인한 후,  
나머지 대상 테이블은 AWS CloudShell(CLI)로 일괄 전환했습니다.

```bash
# On-Demand(PAY_PER_REQUEST) 전환 + 최대 처리량 상한(10/10) 동시 적용
aws dynamodb update-table \
  --region ap-northeast-2 \
  --table-name <TARGET_TABLE_NAME> \
  --billing-mode PAY_PER_REQUEST \
  --on-demand-throughput MaxReadRequestUnits=10,MaxWriteRequestUnits=10
```

![DynamoDB 전환 전후 월 처리량 비용 비교](/assets/img/2026-12-17-dynamodb-idle-table-ondemand-cost-optimization/02-provisioned-vs-ondemand-cap.png)
_대상 테이블을 삭제 없이 On-Demand + Max 10/10으로 전환해 월 약 $326의 처리량 고정비를 $0으로 줄였습니다._

> ※ 본 글의 모든 금액은 실제 청구 금액이 아닌 **서울 리전(`ap-northeast-2`) DynamoDB 공식 단가 기준 단순 환산치**입니다.

---

## 6. 마치며

클라우드 자원을 정리할 때 가장 부담스러운 것은  
**"혹시라도 어디선가 쓰고 있어 운영 장애가 나진 않을까?"** 라는 불안감입니다.

DynamoDB의 경우 **바로 삭제하지 않고 `On-Demand 전환 + 최대 처리량 상한선`** 이라는 중간 단계를 두면,  
- 테이블을 지우지 않아 **장애 리스크는 0%**로 유지하면서
- 고정 처리량 비용은 **즉시 100%(`$0`) 절감**하고
- 상한선으로 **요금 폭탄까지 방어**할 수 있습니다.
