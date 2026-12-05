# Yggdrasill Design System

> UI/디자인 관련 작업 전 **반드시** 이 문서를 읽는다.  
> Cursor Rule: [`.cursor/rules/design-system.mdc`](../.cursor/rules/design-system.mdc)  
> 마지막 업데이트: 2026-07-30 | 담당: (고객 — 인터뷰 후 이름 기입)

---

## 0. 에이전트 필수 체크리스트

작업 시작 전 아래를 확인한다.

- [ ] 이 문서(`docs/design-system.md`) 전체를 읽었다
- [ ] 적용 대상 앱을 확인했다 (`yggdrasill` / `yggdrasill_manager`)
- [ ] §6 기준 화면(Golden Screens) 표를 확인했다
- [ ] **Preview 목업**으로만 UI를 작업한다 (고객 컨펌 전 프로덕션 `*_screen.dart` 수정 금지)
- [ ] 문서·기존 상수에 없는 **새 색상 / 폰트 / radius / spacing** 토큰을 만들지 않는다
- [ ] 기존 컴포넌트(§5) 재사용을 우선한다
- [ ] UI 변경과 기능(Provider, API, `onTap` 비즈니스 로직)을 분리한다
- [ ] 작업 완료 후 §10 변경 이력에 한 줄을 추가한다

---

## 1. 브랜드·UX 원칙 (고객 작성 — 인터뷰 후 채움)

아래 항목은 [§ 부록: 고객 인터뷰](#부록-고객-인터뷰-질문) 답변을 받은 뒤 채운다.

| 항목 | 내용 |
|------|------|
| 톤앤매너 | 깔끔, 통일성, 세련됨, ios |
| 정보 밀도 | 보통통 |
| 주 사용자 / 사용 환경 | 학원 선생님 / 13인치 아이패드와 27인치 windows 환경경  |
| 참고 앱·서비스 | spotify,  |
| 피하고 싶은 느낌 | _(미작성)_ |
| 강조색 `#33A373` | _(미작성 — 브랜드 고정 / 추후 변경 가능)_ |
| 절대 하지 말 것 | _(미작성)_ |

---

## 2. 팔레트 (현재 코드 스냅샷 — 추후 교체 용이)

**원칙:** 지금은 **현 상태 유지**. 색은 이 표에 HEX를 기록해 두고, 변경 시 표 → 코드 상수 순으로 동기화한다.  
장기 목표: `lib/theme/` 또는 monorepo `packages/`로 일원화 (아직 미구현).

### 2.1 레거시 메인 셸 (`main.dart` ThemeData)

소스: [`apps/yggdrasill/lib/main.dart`](../apps/yggdrasill/lib/main.dart) (약 L1076–1122)

| 토큰명 | HEX | 용도 |
|--------|-----|------|
| `scaffoldBackground` | `#1F1F1F` | 메인 Scaffold / AppBar 배경 |
| `navRailIndicator` | `#0F467D` | NavigationRail 선택 인디케이터 |
| `fabPrimary` | `#1976D2` | FloatingActionButton |
| `tooltipBg` | `#1F1F1F` | Tooltip 배경 |
| `tooltipBorder` | `Colors.white24` | Tooltip 테두리 |
| `navIconSelected` | `#FFFFFF` | NavRail 선택 아이콘 (size 30) |
| `navIconUnselected` | `#FFFFFF` @ 70% | NavRail 비선택 아이콘 |

**레이아웃 (Theme):**

| 항목 | 값 |
|------|-----|
| AppBar `toolbarHeight` | 80 |
| NavRail `minWidth` | 84 |
| Material | 3 (`useMaterial3: true`) |

### 2.2 신형 다크 틸 (`dialog_tokens` / 패널·다이얼로그)

소스: [`apps/yggdrasill/lib/widgets/dialog_tokens.dart`](../apps/yggdrasill/lib/widgets/dialog_tokens.dart)

| 토큰명 (코드) | HEX | 용도 |
|---------------|-----|------|
| `kDlgBg` | `#0B1112` | 다이얼로그·패널 배경 |
| `kDlgPanelBg` | `#10171A` | 패널 내부 |
| `kDlgFieldBg` | `#15171C` | 입력 필드 배경 |
| `kDlgBorder` | `#223131` | 테두리 |
| `kDlgText` | `#EAF2F2` | 본문 텍스트 |
| `kDlgTextSub` | `#9FB3B3` | 보조 텍스트 |
| `kDlgAccent` | `#33A373` | 강조(초록) |
| `_chipSelected` | `#1B6B63` | 필터 칩 선택 |
| `_chipBg` | `#2A2A2A` | 필터 칩 비선택 배경 |
| `_chipText` | `#CDD5D5` | 필터 칩 비선택 텍스트 |

**동일 팔레트 — private 복제 (`right_side_sheet.dart`):**

| private 상수 | HEX | = dialog_tokens |
|--------------|-----|-----------------|
| `_rsBg` | `#0B1112` | `kDlgBg` |
| `_rsPanelBg` | `#10171A` | `kDlgPanelBg` |
| `_rsFieldBg` | `#15171C` | `kDlgFieldBg` |
| `_rsBorder` | `#223131` | `kDlgBorder` |
| `_rsText` | `#EAF2F2` | `kDlgText` |
| `_rsTextSub` | `#9FB3B3` | `kDlgTextSub` |
| `_rsAccent` | `#33A373` | `kDlgAccent` |

### 2.3 기타 반복 색상

| HEX | 용도 | 소스 |
|-----|------|------|
| `#151C21` | PillTabSelector 트랙 배경 | `pill_tab_selector.dart` |
| `#1B6B63` | PillTab / CustomTabBar 인디케이터 | `pill_tab_selector.dart`, `custom_tab_bar.dart` |
| `#7E8A8A` | PillTab 비선택 라벨 | `pill_tab_selector.dart` |
| `#2A2A2A` | SnackBar 배경 | `app_snackbar.dart` |
| `#0B1112` | CustomNavigationRail 배경, DarkPanelRoute | `navigation_rail.dart`, `dark_panel_route.dart` |
| `#223131` | CustomNavigationRail indicator | `navigation_rail.dart` |
| `#EAF2F2` | CustomNavigationRail 아이콘 | `navigation_rail.dart` |
| `#1976D2` | 업데이트 UI primary (배포) | `tools/RELEASE_GUIDE.md` |
| `#232326` | 업데이트 UI surface (배포) | `tools/RELEASE_GUIDE.md` |

### 2.4 화면 유형별 사용 규칙 (현 상태 유지)

| 화면 유형 | 사용 팔레트 | 비고 |
|-----------|-------------|------|
| 메인 셸 (NavRail, Scaffold, AppBar) | **레거시** §2.1 | `#1F1F1F` — 무단 변경 시 고객 승인 |
| 다이얼로그 / RightSideSheet / DarkPanel / 학습 패널 | **신형 티** §2.2 | `dialog_tokens` / `_rs*` 우선 |
| Pill·밑줄 탭 | §2.3 공통 | `#151C21`, `#1B6B63` |
| SnackBar | `#2A2A2A` | `showAppSnackBar` |
| 신형 Nav (`CustomNavigationRail`) | `#0B1112` 배경 | 레거시 Theme NavRail과 **공존** — 혼용 주의 |

**금지:** 레거시 Scaffold에 신형 틀 배경을 무단 적용하거나, 그 반대 (§9 참고).

### 2.5 동일 HEX 중복 정의 목록 (일원화 대비)

| HEX 세트 | 정의 위치 |
|----------|-----------|
| `kDlg*` 7색 | `dialog_tokens.dart` (canonical) |
| `_rs*` 7색 | `right_side_sheet.dart` |
| `_rs*` 복제 | `file_shortcut_tab.dart` (주석: private 접근 불가로 중복) |
| `_rsBg` 등 | `problem_bank_view.dart` (로컬 static) |

색상 변경 시 **위 파일들을 함께** 검색·동기화할 것.

### 2.6 색상 변경 시 절차

1. 이 문서 §2 표의 HEX 수정
2. `dialog_tokens.dart` 및 §2.5 목록의 중복 파일 동기화
3. Preview 목업에서 영향 화면 스모크 확인
4. 고객 승인 후 프로덕션 반영
5. §10 변경 이력 기록

### 2.7 Light / Dark 대응 원칙

화이트모드 대응은 새 화면부터 **역할 토큰(semantic token)** 기준으로 작성한다.
개별 위젯에서 `Color(0xFF...)`를 직접 고르는 방식은 다크모드 고착을 만든다.

| 역할 | Dark 예시 | Light 예시(초안) | 사용처 |
|------|-----------|------------------|--------|
| `surfaceBase` | `#000000` (확정) | `#FFFFFF` | 화면 배경 |
| `surfacePanel` | `#10171A` | `#FFFFFF` | 카드/패널 |
| `surfaceField` | `#15171C` | `#F0F3F2` | 입력 필드 |
| `borderSubtle` | `#223131` | `#D9E2DF` | 구분선/테두리 |
| `textPrimary` | `#EAF2F2` | `#17201F` | 본문 |
| `textSecondary` | `#9FB3B3` | `#60706D` | 보조 텍스트 |
| `accentPrimary` | `#33A373` | `#1D8B61` | 주요 액션 |

**규칙**

- 새 UI는 `Theme.of(context).colorScheme` 또는 역할 토큰만 사용한다.
- 기존 `kDlg*`, `_rs*`는 Dark 역할 토큰의 현재 구현으로 본다.
- Light 대응 시 화면별 HEX 치환이 아니라, 먼저 역할을 정하고 토큰 값을 교체한다.
- Preview 앱: **Space** — Light / Dark 전환, **Enter**(Dark만) — `surfaceBase` 다크 후보 순환. 토큰: [`ygg_semantic_colors.dart`](../apps/yggdrasill/lib/theme/ygg_semantic_colors.dart).

---

## 3. 타이포그래피

소스: [`main.dart`](../apps/yggdrasill/lib/main.dart), [`pubspec.yaml`](../apps/yggdrasill/pubspec.yaml)

| 역할 | 폰트 패밀리 | Theme / 용도 |
|------|-------------|--------------|
| 본문·라벨 | `KakaoSmallSans` | `fontFamily` 기본, `body*`, `label*` |
| 제목·헤드라인 | `KakaoBigSans` | `display*`, `headline*`, `title*` |
| 문제은행·PDF | `HCRBatang`, `KoPubWorldBatangPro`, `ChosunNm` 등 | 도메인별 — UI 공통 규칙과 분리 |

**코드에서 자주 쓰는 실측 예시:**

| 용도 | fontSize | fontWeight | 출처 |
|------|----------|------------|------|
| 다이얼로그 섹션 제목 | 15 | w800 | `YggDialogSectionHeader` |
| 필터 칩 라벨 | 13 | w600 | `YggDialogFilterChip` |
| PillTab 라벨 | 17 (기본) | w600 | `PillTabSelector` |
| CustomTabBar 라벨 | (탭별) | — | `custom_tab_bar.dart` |

**금지:** UI 화면에 문서·Theme에 없는 새 폰트 패밀리 추가 (도메인 PDF/문제 렌더링 제외).

---

## 4. Spacing & Radius

**허용 spacing 스케일:** `4`, `8`, `10`, `12`, `16`, `24`  
임의 값(예: 13, 17, 19px padding)은 **새 UI에 사용 금지**. 기존 화면에 이미 있으면 Preview 리팩터 시 스케일로 맞출 것.

| 토큰 / 패턴 | 값 | 출처 |
|-------------|-----|------|
| 섹션 헤더 `padding` | `bottom: 10`, `top: 2` | `YggDialogSectionHeader` |
| 섹션 헤더 악센트 바 | `4×16`, radius `2` | `YggDialogSectionHeader` |
| 아이콘 간격 (헤더) | `10`, `8` | `YggDialogSectionHeader` |
| 필터 칩 padding | `horizontal: 14`, `vertical: 8` | `YggDialogFilterChip` |
| 필터 칩 height | `36` | `YggDialogFilterChip` |
| 필터 칩 radius | `18` | `YggDialogFilterChip` |
| 다이얼로그 확인·닫기 | `120×52`, 캡슐 | `AppDialogConfirmButton`, `AppDialogCloseButton` |
| 홈 완료 버튼 | `140×56`, 캡슐 | `AppConfirmButton` |
| PillTab 기본 크기 | `288×48`, padding `4` | `PillTabSelector` |
| PillTab radius | `height/2` (캡슐) | `PillTabSelector` |
| CustomTabBar 높이 | `48` | `CustomTabBar` |
| CustomTabBar 탭 너비·간격 | `120`, gap `21` | `CustomTabBar` |
| CustomTabBar 인디케이터 | `6` 높이, radius `3` | `CustomTabBar` |
| NavRail leading padding | `top: 6`, `bottom: 8` | `navigation_rail.dart` |
| Nav 아이콘 size | `26` (rail), `30` (Theme legacy) | `navigation_rail.dart`, `main.dart` |
| DarkPanel 전환 | `280ms` / `220ms` reverse | `dark_panel_route.dart` |
| 칩 애니메이션 | `160ms` | `YggDialogFilterChip` |
| PillTab 애니메이션 | `250ms`, `easeOutCubic` | `PillTabSelector` |

---

## 5. 컴포넌트 카탈로그 (재사용 우선)

경로 기준: `apps/yggdrasill/lib/widgets/` (unless noted)

| 컴포넌트 | 파일 | 언제 쓰나 |
|----------|------|-----------|
| `YggDialogSectionHeader` | `dialog_tokens.dart` | 다이얼로그 섹션 제목 |
| `YggDialogFilterChip` | `dialog_tokens.dart` | 다이얼로그 필터·토글 칩 |
| `PillTabSelector` | `pill_tab_selector.dart` | Pill + 슬라이딩 인디케이터 탭 |
| `CustomTabBar` | `custom_tab_bar.dart` | 밑줄 인디케이터 탭 |
| `CustomNavigationRail` | `navigation_rail.dart` | 신형 틀 좌측 네비 (`#0B1112`) |
| `DarkPanelRoute` | `dark_panel_route.dart` | 풀스크린 다크 패널 전환 |
| `showAppSnackBar` | `app_snackbar.dart` | 짧은 피드백 메시지 |
| `CustomFormDropdown` | `custom_form_dropdown.dart` | 폼 드롭다운 |
| `ClassCard`, `StudentCard`, `TeacherCard` | `class_card.dart` 등 | 엔티티 카드 |
| `MainFab` / `MainFabAlternative` | `main_fab.dart` 등 | FAB 패턴 |
| `AppConfirmButton` | `app_confirm_button.dart` | 홈 우하단 큰 확인(140×56) |
| `AppDialogConfirmButton`, `AppDialogCloseButton` | `app_dialog_action_button.dart` | 다이얼로그·시트 안의 작은 확인/닫기(120×52) |
| `BottomDialog`, `BottomDialogPrompt`, `BottomDialogActionTile`, `BottomDialogCancelButton` | `bottom_dialog.dart` | 화면 하단 글래스 확인 창. 제목·큰/중간/작은 글씨·선택 목록·여백 (§5.3) |
| `SharedBackButton` | `shared_back_button.dart` | 화면을 한 단계 뒤로. 자료 탭 문항 카드 목록과 같은 원형 (§5.4) |
| RightSideSheet 계열 | `right_side_sheet/` | 우측 시트·채점·메모 |
| PDF 다이얼로그 | `pdf/*.dart` | 교재·숙제 뷰어 |
| `CoverOverlayStyle`, `CoverScrim`, `CoverHairline`, `CoverPill` | `packages/yggdrasill_ui`의 `cover_overlay.dart` (학습앱은 같은 파일을 다시 내보냄) | 표지 이미지 위에 정보를 올리는 카드 (§5.1) |
| `TimetableCell`, `TimetableCapacityBand` | `screens/timetable/views/components/timetable_cell.dart` | 시간표 칸·인원 단계 띠·오버레이 칩 (§5.2) |
| `ConceptTypeChip`, `ConceptTypeTag`, `ConceptTypeBar`, `ConceptTypeFilterChip`, `conceptTypeStyle` | 매니저 `screens/curriculum/widgets/concept_type_chip.dart` | 개념 유형 표시(색·앞 글자). 개념 유형을 보이는 곳은 새로 만들지 말고 이것을 쓴다 |

**금지:** 위와 **동일 역할**의 새 위젯을 임의 생성. 필요 시 기존 위젯 확장 또는 고객 승인.

**아이콘:** `material_symbols_icons` (`Symbols.*`) — Material Icons와 혼용 시 기존 화면 톤 유지.

### 5.1 표지 오버레이 카드 (고객 승인 스타일, 2026-10-08)

교재 표지·출력물·단색 배경 **위에 글자를 직접 올리는** 카드는 모두 이 규칙을 따른다.
기준 구현: 채점모드 과제카드(`_SubmittedHomeworkCard._buildCoverArea`)와 정답리스트 교재 카드(`_GradingAnswerBookCard`), 둘 다 `grading_mode_page.dart`.
새 화면에서도 같은 위젯(`packages/yggdrasill_ui`의 `cover_overlay.dart`)을 가져다 쓰고, 색·알파값을 화면에서 새로 고르지 않는다. 학습앱은 `apps/yggdrasill/lib/widgets/cover_overlay.dart`로 같은 위젯을 다시 내보낸다.

**핵심 원칙**

1. **표지는 가리지 않는다.** 전체를 덮는 어두운 막 대신 위·아래 **띠만** 어둡게 한다(`CoverScrim`). 표지 중앙은 원본 그대로 보인다.
2. **정보는 위·아래 두 묶음.** 위쪽은 카드를 **고르는 기준**(학생 이름, 상태 배지, 학년), 아래쪽은 카드의 **내용**(페이지·과제번호, 교재명·설명). 가운데 영역에는 글자를 두지 않는다. 채점 과제카드에서 이름과 경과·숙제 배지가 한 줄에 들어가면 배지는 오른쪽 끝이다. 너비가 모자라면 이름은 첫 줄 전체를 쓰고, 배지는 다음 줄 왼쪽으로 내려간다.
3. **한 줄 정렬.** 모든 정보는 같은 여백 안에서 **왼쪽 정렬**한다. 가운데 정렬·오른쪽 끝 단독 배치를 섞지 않는다. 예외는 채점 과제카드에서 이름과 경과·숙제 배지가 한 줄에 있을 때뿐이다. 배지가 다음 줄로 내려가면 왼쪽 정렬이다.
4. **짧은 값은 배지로.** 경과시간·종류·번호·학년처럼 짧은 값은 글자만 띄우지 말고 `CoverPill`에 넣는다. 배지가 대비를 보장하므로 어떤 표지에서도 읽힌다.
5. **글자 그림자는 은은하게.** 흰 글자에만 `blur 10, 검정 42%(이미지) / 18%(단색)`. 진한 외곽 그림자 금지.
6. **밝은 표지는 반전.** 출력물·밝은 단색 표지는 흰 띠 + 검은 글자(`#111418`) + 흰 배지로 자동 전환(`CoverOverlayStyle.onDark = false`).

**수치**

| 항목 | 값 |
|------|-----|
| 카드 반경 | `FabTabBarTokens.previewAcademyGroupedCardRadius` (28) — 자료메뉴 교재 카드와 동일 |
| 가장자리 여백 | `16` (카드 축소 시 `CoverOverlayStyle.padFor(scale)`, 최소 10) |
| 묶음 안 간격 | `8` (`gapFor(scale)`, 최소 5), 같은 종류 여러 줄 사이 `2` |
| 채점 과제카드 위쪽 | 이름과 경과·숙제 배지가 한 줄에 들어가면 배지는 오른쪽 끝, 앞 간격은 아래 페이지와 과제번호 배지 사이와 같이 `gap + 2`. 너비가 모자라면 이름은 첫 줄 전체, 배지는 다음 줄 왼쪽, 줄 사이는 묶음 간격 `gap`. 과제번호 배지는 글자 너비 |
| 위 띠 | 0 → 40% 지점에서 투명, 시작 알파 이미지 0.66 / 단색 0.30 / 밝은 표지(흰색) 0.88. 채점 과제카드·정답책 카드는 `showTop: false`(롤백 시 true) |
| 아래 띠 | 56% 지점부터, 끝 알파 이미지 0.78 / 단색 0.36 / 밝은 표지(흰색) 0.92. 아래 글이 많으면 `bottomStart`를 앞당긴다(정답카드 0.42) |
| 안쪽 테두리 | 1px, 흰색 10% (밝은 표지 검정 8%), 카드와 같은 반경 |
| 제목 | `previewAcademyMainTitleStyle` 32 w700, 자간 -0.4 (`titleStyle(context)`) |
| 본문 줄(페이지 등) | Pretendard 22 w700, 자간 -0.2, 숫자 고정폭. 채점 과제카드 페이지 글자만 왼쪽 2 |
| 설명 문단 | Pretendard 20 w400, 흰색 82% (`inkSecondary`) |
| 배지 | 높이 32 캡슐, 좌우 12(아이콘 있으면 왼쪽 10), Pretendard 17 w600, 아이콘 17 + 간격 6 |
| 배지 neutral | 검정 46% + 흰 테두리 16% (밝은 표지: 흰색 86% + 검정 테두리 8%) |
| 배지 accent | `#0F2A20` 88% + `kDlgAccent` 테두리 60%, 글자 `#9FE3C6`, 앞에 7px 점 (밝은 표지: `#E8F6EF` + 글자 `kDlgAccent`) |
| 식별 코드 배지 | `emphasize: true` → w700, 자간 0.8 |

**하지 말 것**

- 배지에 블러(`BackdropFilter`)를 쓰지 않는다. 카드가 여러 장 겹치는 목록에서 스크롤이 버벅인다.
- 표지 전체를 30% 이상 덮는 단색 막을 깔지 않는다(확인 대기·여는 중 같은 **상태 표시용 막은 예외**).
- 배지 종류를 늘릴 때 새 색을 만들지 말고 `CoverPillTone`(neutral / accent)에 먼저 맞춰 본다. 꼭 필요하면 tone을 추가하고 이 표를 갱신한다.

**사용 예**

```dart
final overlay = CoverOverlayStyle(onDark: !useDarkText, hasImage: hasImage);
Stack(fit: StackFit.expand, children: [
  coverImage,
  Positioned.fill(child: CoverScrim(style: overlay)),
  Positioned.fill(child: CoverHairline(style: overlay, radius: 28)),
  Positioned(left: 16, right: 16, top: 16, child: /* 제목 + CoverPill */),
  Positioned(left: 16, right: 16, bottom: 16, child: /* 본문 줄 + CoverPill */),
]);
```

### 5.2 시간표 인원 표시 — 단계 띠 (고객 승인 스타일, 2026-10-08)

시간 메뉴 시간표(`classes_view.dart` + `components/timetable_cell.dart`)의 시간대별 인원은 **3단계 띠**로 보여 준다.
비교 시안: Preview 허브의 `timetable_capacity_preview_screen.dart`(현재 히트맵 / ① 70% 통일 / ② 선 제거 / ③ 추천 중 ③ 채택).
1명 단위로 밝기를 바꾸던 히트맵은 칸마다 색이 달라 눈이 어지러워서 폐기했다.

**색 규칙 (세 가지뿐)**

| 의미 | 색 |
|------|-----|
| 인원 양 | 회색조 2단계만: 여유(정원 70% 미만) ink 6%, 혼잡(70~99%) ink 15% (다크: 흰색, 라이트: 검정) |
| 지금·오늘·선택 | `kDlgAccent` 초록 |
| 정원 도달 | 앰버 `#F2B45B` — 정원에 닿았을 때만 |

**수치**

| 항목 | 값 |
|------|-----|
| 단계 | `timetableCapacityLevel(인원, 정원)` — 0 비어 있음 / 1 여유 / 2 혼잡 / 3 정원. 정원은 `academySettings.defaultCapacity` |
| 띠 | 같은 단계가 이어지는 칸을 `TimetableCapacityBand` 하나로 묶는다. 위·아래 여백 `kTimetableBandInset`(6), 양 끝 3, 반경 10. 요일 행 Stack에서 칸 **뒤**에 그린다 |
| 정원 띠 | 앰버 16% 바탕 + 앰버 55% 테두리 1px |
| 세로선 | 정시(:00) 칸 왼쪽에만, `divider` 60%. 30분 칸 선은 없다 |
| 인원 숫자 | 왼쪽 12, 위 13, Pretendard 13 w700, 숫자 고정폭. 띠 시작 칸은 `panelStyle.title`(정원 띠는 앰버), 띠 안에서 인원이 바뀐 칸·마우스가 올라간 칸은 `hint`, 나머지는 숨김 |
| 시간 축 | 칸 숫자와 같은 왼쪽 12에 정렬. 정시 15 w700, 30분 13 w500, 모두 `hint`(지금은 초록), Pretendard 숫자 고정폭 |
| 요일 | Pretendard 17 w700 (`요일` 머리글은 13 w600 `hint`) |
| 호버 열 | 같은 시간 열 전체에 ink 3% |
| 휴식 | 사선(간격 10, ink 6%) + `휴식` 13 w600 `hint` |
| 선택·등록 대기 | `kDlgAccent` 12%, 드래그 중 파랑 18% (기존 동작 유지) |
| 보강·추가·시범·문의 칩 | 같은 모양 하나: 높이 27 캡슐, ink 6% 바탕 + ink 10% 테두리, 아이콘 14(`hint`) + 간격 6 + 글자 12.5 w600. 완료는 투명도 45%. 종류는 **아이콘으로만** 구분(보강 `replay`, 추가 `add`, 시범 `auto_awesome`, 문의 `help_outline`) |

**하지 말 것**

- 인원 구간마다 색을 바꾸지 않는다(초록·노랑·빨강 단계 금지). 양은 밝기, 경고는 앰버 하나.
- 인원 1명마다 밝기를 바꾸지 않는다. 회색은 여유·혼잡 2단계만 쓴다.
- 30분 칸마다 세로선을 다시 긋지 않는다. 띠가 끊겨 보인다.
- 칩 종류별로 바탕색을 다르게 주지 않는다. 구분은 아이콘이 맡는다.
- 칸 위에 별도 막대·리본·배지를 겹쳐 인원을 다시 표시하지 않는다.

### 5.3 하단 글래스 다이얼로그 (숙제 검사 대상 창 기준, 2026-10-27)

화면 아래에서 올라와 붙는 확인 창은 `bottom_dialog.dart`를 쓴다. 기준 화면은 숙제 검사 대상 창. 글자 크기와 간격을 화면마다 다시 고르지 않는다.

| 역할 | 위젯 | 크기·굵기 | 색 |
|------|------|-----------|----|
| 창 제목 | `BottomDialog`의 `title` | 20 w800, 한 줄 | `headerText`. 앞 아이콘 24, 간격 10 |
| 큰 글씨 | `BottomDialogLargeText` | 18 w900 | `text` |
| 중간 글씨 | `BottomDialogMediumText` | 14 w600 | `textSub` |
| 작은 글씨 | `BottomDialogActionTile` 설명 | 13 w600, 줄높이 1.25 | `textSub` |
| 목록 이름 | 같은 타일 | 16 w800 | `text` |

**여백**

| 항목 | 값 |
|------|-----|
| 창 바깥 | 좌우 28, 아래 18. 최대 너비 616(560×1.1), 최대 높이 화면의 72%와 640 중 작은 값. 반경 28 |
| 제목 줄 | 왼쪽 22, 위 14, 오른쪽 12, 아래 8. 그 아래 구분선 |
| 본문 | 좌우 22, 위아래 24 |
| 큰 글씨 → 중간 글씨 | 4 |
| 중간 글씨 → 목록 | 18 |
| 목록 사이 | 10 |
| 목록 카드 | 반경 18, 안쪽 좌우 14·위아래 12. 아이콘 22(`kDlgAccent`), 글자와 12, 이름과 설명 3, 오른쪽 `chevron_right` 22(`textSub`). 누르면 카드 전체가 밝아짐 |
| 하단 취소 | 오른쪽 정렬. 높이 52, 좌우 18, Pretendard 18·자간 1.4·w400. 아래 여백 14 |
| 뒤 막 | 검정 18% |

본문이 길면 `shrinkWrap`을 끄고 본문만 스크롤한다. 너비를 더 넓게 잡아야 하면 `preferredWidth`를 넘긴다. 좌우 28을 뺀 화면보다 넓히지는 않고, 값을 안 넘기면 상한 616이다. 높이를 더 키워야 하면 `maxHeight`를 넘긴다. 아래 18을 뺀 화면보다 키우지는 않고, 값을 안 넘기면 화면 72%와 640 중 작은 값이다. 새 색은 없다.

### 5.4 뒤로가기 버튼 (자료 탭 문항 카드 목록 기준, 2026-10-28)

화면을 한 단계 뒤로 보내는 버튼은 `SharedBackButton`만 쓴다. 기준은 자료 탭에서 교재의 문항 카드 목록에 들어갔을 때의 왼쪽 위 버튼이다.

| 항목 | 값 |
|------|-----|
| 크기 | 56 (`FabTabBarTokens.fabBarHeight`) |
| 아이콘 | `arrow_back_rounded`, 24 (`previewAcademyBaseFontSize + 8`) |
| 바탕 | 라이트 흰색, 다크 검정 (`SolidCapsuleActionBarTokens`) |
| 테두리 | 라이트 검정 4%, 다크 흰색 12% |
| 그림자 | 아래 12, 흐림 28. 라이트 검정 8%, 다크 검정 22% |
| 아이콘 색 | 라이트 검정, 다크 `#F4F5F5` |

툴팁 문구만 화면마다 바꿀 수 있다. 화살표·크기·색을 화면에서 다시 고르지 않는다.

---

## 6. 기준 화면 (Golden Screens) — 고객이 채움

디자인·리팩터 시 **이 화면들의 밀도·색·컴포넌트 사용을 우선 복제**한다.

| 화면명 | 파일 경로 | 왜 기준인가 | 스크린샷 |
|--------|-----------|-------------|----------|
| _(비어 있음)_ | | | |
| _(비어 있음)_ | | | |
| _(비어 있음)_ | | | |

**손대면 안 되는 화면 (레거시 유지):**

| 화면명 | 파일 경로 | 사유 |
|--------|-----------|------|
| _(비어 있음)_ | | |

---

## 7. Preview 목업 워크플로 (필수)

```mermaid
flowchart LR
  brief[요구사항] --> preview[PreviewScreen_목업]
  preview --> review[고객_HotReload_리뷰]
  review -->|수정| preview
  review -->|컨펌| apply[실제_화면_UI_이식]
  apply --> wire[기능_연결_별도]
```

### 규칙

1. UI 변경은 **`lib/screens/design_preview/`** 또는 **`*_preview_screen.dart`** 에서 먼저 수행한다.
2. **mock 데이터만** 사용한다. Provider / API / 비즈니스 `onTap` 연결 금지.
3. **고객 컨펌 전** 프로덕션 `*_screen.dart` 및 기능 로직 파일 수정 금지.
4. 컨펌 후: **UI 위젯 트리만** 이식하고, diff는 최소화한다.
5. 기능 연결(상태, API)은 **별도 작업**으로 분리한다.

### Preview 실행 (완전 분리)

Preview는 본앱과 같은 `build/windows/.../Debug` 산출물을 공유하지 않도록
**별도 Flutter 앱**에서 실행한다.

```powershell
cd apps\yggdrasill_design_preview
flutter run -d windows
```

본앱 실행과 Preview 실행은 서로 다른 Flutter 프로젝트이므로 Windows DLL 잠금 충돌을 피한다.

시안 개수: 한 Preview 화면에 **최대 2~3안(A/B/C)**. 그 이상은 통일성 저하.

### 에이전트 프롬프트 템플릿

```text
docs/design-system.md를 먼저 읽고 준수해.
Preview 목업만 만들고, 프로덕션 *_screen.dart는 건드리지 마.
새 색상/폰트/spacing/radius를 만들지 말고 문서 §2~§4와 기존 위젯(§5)만 사용해.
기능 로직(Provider, API, onTap)은 연결하지 마.
```

### Preview 폴더 구조 (앱·M5 분리)

**학습앱** — `apps/yggdrasill/lib/screens/design_preview/`

```
design_preview/
  design_preview_hub_screen.dart
  yggdrasill/                    # 학습앱 화면 (설정 등)
    settings/
      settings_preview_screen.dart
  m5/                            # M5 기기 UI (바인딩 히스토리 등)
    README.md
```

**매니저앱** — `apps/yggdrasill_manager/lib/screens/design_preview/`

```
design_preview/
  design_preview_hub_screen.dart
  yggdrasill_manager/
    settings/
      management_settings_preview_screen.dart
```

**별도 창 (권장 — 실사용 디버그 앱과 동시 실행):**

| 터미널 | 명령 |
|--------|------|
| 본앱 | `cd apps\yggdrasill; flutter run -d windows` |
| 디자인 Preview | `cd apps\yggdrasill_design_preview; flutter run -d windows` |

Preview 루트에서 **학습앱 Preview** 또는 **매니저앱 Preview**를 선택한다.

---

## 8. 앱별 차이

| 항목 | yggdrasill | yggdrasill_manager |
|------|------------|-------------------|
| Scaffold 배경 | `#1F1F1F` + 신형 틀 혼용 | `#1F1F1F` |
| ColorScheme seed | (Theme 직접 색) | `#33A373` |
| 폰트 | KakaoSmallSans / KakaoBigSans | 동일 |
| dialog_tokens | 사용 | (화면별 확인) |
| 공통 규칙 | §2~§7 | §2~§7 + 본 표 |

매니저 앱 전용 예외는 추후 §8에 추가한다.

---

## 9. 안티패턴 (하지 말 것)

- 스크린샷·Figma만 보고 레이아웃 **전면 재설계** (기능 맥락 무시)
- 문서·`dialog_tokens`에 없는 `Color(0xFF...)` **신규 하드코딩**
- 레거시 Scaffold ↔ 신형 틀 팔레트 **무단 교차 적용**
- UI 작업 PR에 Provider / API / 대규모 `onPressed` 로직 변경 포함
- 동일 역할 위젯 중복 생성 (§5 무시)
- 컨펌 없이 프로덕션 화면 직접 수정
- spacing 스케일(§4) 밖 임의 값 남발

---

## 10. 변경 이력

2026-12-05 · 학습앱 왼쪽 시트의 ‘미리 만든 과제’ 탭에 ‘연산 과제 만들기’ 버튼을 복구했다. 연산을 고르고 ‘목록에 저장’한 뒤 같은 탭에서 학생 카드로 끌어다 배정한다.

2026-12-04 · 학습앱 연산 출제와 학생앱 ‘나의 연산’에 정수 덧셈을 추가했다. 같은 모눈 덧셈 표지를 쓰고 연산명으로 구분한다. 정수 덧셈 재연습에서는 답 입력칸의 ± 버튼으로 부호를 바꿀 수 있다.

2026-12-04 · 정수 뺄셈도 같은 과제 선택과 ‘나의 연산’ 흐름을 쓴다. 과제 표지는 모눈 두 칸 너비의 빼기 기호이며, 재연습에서는 ± 버튼으로 음수 답을 입력할 수 있다.

2026-12-04 · 정수 곱셈·나눗셈은 기존 모눈 표지의 ×·÷와 부호 입력 방식을 공유한다. 정수 나눗셈은 정수 몫 하나를 받는다. ‘나의 연산’에서 음수의 위치와 계산 절차를 함께 표시한다.

2026-12-04 · 유리수 과제는 같은 모눈 표지와 ‘나의 연산’ 시트를 사용한다. 학습앱은 자릿수 대신 표기와 분모 범위를 보여준다. 학생앱은 분수를 세로로, 순환마디는 윗줄로 그리며 시험 하단의 키보드 버튼으로 필기와 직접 입력을 전환한다.

| 날짜 | 변경 | 승인자 |
|------|------|--------|
| 2026-05-29 | 초안 생성 (코드 스냅샷, Preview 워크플로, Cursor Rule 연동) | — |
| 2026-05-29 | Preview 폴더 분리 (yggdrasill / manager / m5), 설정 목업·kDebugMode 라우트 | — |
| 2026-05-30 | 앱 내부 Preview 진입점 실험 (이후 완전 분리 방식으로 대체) | — |
| 2026-05-31 | `apps/yggdrasill_design_preview` 완전 분리 Preview 앱 생성 | — |
| 2026-06-02 | Preview 앱 Space 키 Light/Dark 전환, Light/Dark 역할 토큰 원칙 추가 | — |
| 2026-06-02 | `surfaceBase` ThemeExtension·Preview Enter 순환(`#0B1112`/`#1F1F1F`/`#000000`), Light `#FFFFFF` | — |
| 2026-06-02 | `surfaceBase` Dark `#000000` 확정, 설정 탭(학원/선생님/일반) 배경 토큰 적용 | — |
| 2026-06-03 | 채점모드 과제 카드: 문제은행 출처(추출 교재)는 표지 대신 어두운 회색(`#2B2B2B`) 배경 | — |
| 2026-06-03 | Preview 설정·학원 탭: 기준 본문 `16` (`FabTabBarTokens.previewAcademyBaseFontSize`), FAB 탭 라벨 동일 | — |
| 2026-06-26 | 매니저앱 문항 로드맵 초안 편집 화면 추가 | — |
| 2026-07-23 | 홈메뉴 숙제 초안: 효과가 이어지는 컴팩트 확장, 3줄 마감일, 우측 정렬 `숙제 내기` 버튼 | — |
| 2026-07-26 | 과제 추가 다이얼로그: 하위과제 리스트를 우측 패널에 임베드, 자동/수동 UI 분기, 교재 트리 뒤로가기 | — |
| 2026-07-30 | 홈 상단 출석 순위: `showUtilityGlassDialog` + 점수 점분포(beeswarm) | — |
| 2026-08-23 | 시간제한 테스트: 앱 과제양식 기본값, 제출 문항 수·현재 순번·남은 시간 중심 학생 응시 UI | 사용자 |
| 2026-08-23 | 채점 정답 리스트: 페이지를 카드와 같은 행이 아니라 가로선+본문색 섹션 구획으로 표시 | 사용자 |
| 2026-08-23 | 채점 시트: 같은 학생·교재의 아래 과제가 있으면 확인 후 연속 전환하는 `다음` 버튼 표시 | 사용자 |
| 2026-08-23 | 채점모드: 숙제 검사에서도 `다음` 연속 전환 지원, 당일 배정 미제출 숙제는 숨김 | 사용자 |
| 2026-09-28 | 매니저앱 Think 화면(대화·기억·사용량 탭) 추가, 설정 화면 OpenAI 키 입력 카드를 서버 비밀값 안내로 교체. 기존 매니저 팔레트만 사용 | 사용자(Preview 생략 요청) |
| 2026-09-29 | Think 대화 목록을 정리 트리(정리 안 됨·주제 폴더·발췌, 36px 행, 깊이당 16 들여쓰기, 끌어 옮기기)로 교체. 960px 미만에서는 56px 접힘 막대. 답변 머리에 제외·발췌 버튼, 제외 문답은 50% 투명. 기존 Think 팔레트만 사용 | 사용자(Preview 생략 요청) |
| 2026-09-29 | Think에 "코드 조사" 탭 추가(420px 요청 목록 + 상세, 상태 배지, 작업자 켜짐 점, 결과·제안·원문 접기). 답변 머리에 "코드 조사 요청" 버튼, 요청 작성 창(640px), 사용량 탭에 하루 한도 칸. 기존 Think 팔레트·간격만 사용 | 사용자(Preview 생략 요청) |
| 2026-09-30 | Think "코드 조사" 탭 제거, 채팅 안 카드(최대 760px, 반경 12)로 통합: 코드 조사·수정 제안, 코드 요청 진행·결과·diff(파일별 접기), 대화 분류 제안, 삭제 확인(빨간 테두리). 처리된 제안은 한 줄로 접음. 트리에 제안 폴더 강조(초록 테두리 + "제안")와 새 폴더 흐린 행, 맥락 패널에 "코드 작업" 칸, "전체 코드 요청" 창. 기존 Think 팔레트만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-01 | Think 채팅 카드에 "Cursor와 조율"(악수 아이콘, 회차 N/3, 회차별 "Think가 보낸 질문·반론")과 "조율본" 승인 카드(갈린 점은 인용 배경 상자에 Think/Cursor 두 줄, "정해 주셔야 할 것", 이대로 구현·고쳐서 구현·거절) 추가. 기존 카드 틀·Think 팔레트만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-02 | 조율본 카드에 객관식 질문 칸 추가: "질문 n" 머리, 보기 행(반경 8, 테두리 `kThinkBorder`/선택 시 `kThinkAccent`, 선택 배경 `kThinkQuote`, 라디오 아이콘 18, "추천" 배지 `kThinkSuccess`, 설명 12px), 직접 입력 칸(`thinkInputDecoration`), "n/m개 답함". 기존 Think 팔레트·간격(4/8/12/16)만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-05 | 코드 수정 카드: 끝나지 못한 수정(확인 필요·실패·취소)에 "같은 내용으로 다시 수정" 보조 버튼(`thinkOutlineButton`, `Icons.replay`)과 확인 창 추가 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-07 | 코드 수정 카드: "자동 검사" 칸(요약 한 줄 12px 굵게, 항목 줄 아이콘 16 + 이름·상태·이유, 상태색 통과 `kThinkSuccess`·실패 `kThinkError`·미실행 `kThinkHint`·원래도 실패 `kThinkLink`, 실패 항목은 펼침, 출력 상자 `kThinkQuote` 반경 8·최대 높이 240), 준비됨 안내를 검사 결과별 색으로, 적용 확인 창 맨 위 경고와 실패 시 빨간 "그래도 적용", 재수정 카드 머리 "검사 실패로 다시 고침 n회째". diff 영역 "검증 보고" 버튼 제거. 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-07 | 학습앱 하원 다이얼로그를 숙제 선택 창에서 요약 창으로 교체(`departure_summary_dialog.dart`): `UtilityGlassDialogShell`(반경 28) 안에 요약 한 줄, "숙제로 나감"·"다음 수업으로"(흐리게) 그룹 카드(`cardBg`/`cardBorder`), 검사일 칩, 알림장 칸(인쇄 스위치·미리보기·행동 체크/± 카운터), 하단 취소(Outlined)·하원(Filled `kDlgAccent`, Stadium 44). `YggDialogColors`·간격 4/8/10/12/16/24만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-08 | Think 채팅: 코드 블록(회색 상자 `kThinkField` 반경 8, 안쪽 12)을 가로 스크롤 대신 상자 폭을 채우고 긴 줄을 접게 바꿈(상자 안 어디서 끌어도 선택·복사). 입력창 안내에 "이미지는 Ctrl+V", 파일 없이 놓인 드롭은 오류 스낵바로 안내. 코드 카드에 "이어받는 앞 수정"·"이어받은 패치" 줄(12px `kThinkSub`, 안내 `kThinkHint`). 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-08 | 표지 오버레이 카드 규칙(§5.1)과 공용 위젯 `cover_overlay.dart` 추가. 채점모드 과제카드: 위·아래 띠 스크림, 이름 왼쪽 정렬, 경과시간(`n분 전`)·숙제·과제번호를 32px 캡슐 배지로, 페이지·과제번호를 아래쪽으로. 정답리스트 교재 카드: 반경 14→28, 같은 스크림·테두리, 학년 배지를 왼쪽 위 캡슐로(학년 여러 개면 전환 아이콘) | 사용자(Preview 생략 요청) |
| 2026-10-08 | 시간표 인원 표시를 히트맵으로 교체(§5.2): 칸 밝기 = 인원 ÷ 정원, 정원 도달만 앰버, 인원 숫자는 왼쪽 위(변화 시만 밝게), 호버 열 표시, 휴식 사선. 기존 막대·리본 표시 제거. 보강·추가·시범·문의 칩을 아이콘 + 중립 캡슐 하나로 통일 | 사용자(Preview B안 선택) |
| 2026-10-08 | 히트맵이 어지러워 단계 띠로 교체(§5.2): 회색 2단계(여유·혼잡) + 정원 앰버, 같은 단계는 둥근 띠 하나로, 세로선은 정시만, 숫자는 띠 시작(밝게)·띠 안 변화(흐리게)만. 시간 축을 칸 숫자 선에 왼쪽 정렬(정시 15 w700 / 30분 13 w500), 요일 17 w700, 모두 Pretendard | 사용자(Preview ③ 선택) |
| 2026-10-09 | Think 대화 나누기: 나누기 카드(다섯 칸 요약, 빈 칸은 `kThinkHint` "없음", 나눠서 이어가기·고쳐서 나누기·여기서 계속하기, 막힌 이유 문구, 만료·거절은 한 줄), 고치기 창(제목·폴더·요약 다섯 칸), 나눈 대화 위쪽 안내(`kThinkQuote` 반경 8, `Icons.call_split`, 요약 접기·최대 높이 280, "원본 대화로 가기"), 복사한 메시지 위 "원본 대화에서 복사한 메시지" 줄, 맥락 패널 "대화 나누기" 칸(기능 상태·제안 받기 토글·"연결·기능 상태 보기" 버튼), 상태 창 "기능 상태"(사용 가능 `kThinkSuccess` / 준비 필요 `kThinkLink` / 확인 불가 `kThinkError`). 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-10 | Think 커서 문의: Cursor가 보낸 질문 위에 `Icons.smart_toy_outlined` 14 + 배지 "커서가 물음 / 작업자 커서가 물음"(`kThinkLink`), 답변 아래 판정 상자(`kThinkBg` 반경 8, 테두리 60% — "기존 결정 근거" `kThinkSuccess` + 근거 기억 제목 / "사장님 확인 필요" `kThinkAccent` + 확인 질문, 13px `kThinkSub`), 트리의 커서 대화 행은 같은 아이콘 `kThinkLink`와 툴팁. 사용량 기능 이름 "커서 문의 답변". 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-11 | 학생 메뉴 페이지 타이틀: 홈 '수업 현황'과 같이 제목은 학생·성향이 같은 줄(아이콘 40, 간격 20, 색 `title`). 학생은 Member, 성향은 Puzzle(제목 채움 2790). 성향 탭은 우측 캡슐이 없어도 줄 높이 58을 유지해 제목 Y를 학생 탭과 같게 함. 하단 탭은 홈과 같이 32px, 평소 선·선택 시 채움(학생 21997/22115, 성향 1775/2790) | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-11 | 채점모드 비동기 피드백: 채점 초안을 저장하는 동안 해당 카드 중앙에 공용 `YggLoadingIndicator`를 표시하고 입력을 막음. 저장 중인 카드가 하나라도 있거나 일괄 완료 처리 중이면 우하단 완료 버튼 비활성화. 완료 버튼은 누를 때 0.96 축소 후 복귀하며, 일괄 완료는 체크를 먼저 치운 뒤 서버 확정하고 성공·실패를 스낵바로 안내(실패 체크 복원) | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-10 | 홈 수업 현황 머리: 등원 수 옆에 공부중·휴식중·제출을 같은 줄에 추가. 라벨 15 `hint` w500, 숫자 18 `title` w700 Pretendard, 사이 구분선은 `hint` 28%. 항목마다 새 색 없음. 공부중·휴식중은 등원 카드와 같은 기준(미완료 과제 수행 여부), 제출은 채점 대기 과제 수 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-10 | Think 코드 제안·조율본 카드에 "Cursor 작업 강도" 선택(`ThinkEffortPicker`): 기존 `ThinkToggleChip` 3개(보통·medium / 높음·high / 최고·xhigh, 아이콘 `signal_cellular_alt_1_bar`·`_2_bar`·`signal_cellular_alt`, 툴팁에 기준), 아래 12px `kThinkSub`로 Think 판단 이유와 "틀릴 수 있음"/"바꾼 강도로 보냄" 안내. 보낸 요청의 요청 내용에 "요청한 작업 강도", 회차 정보에 "모델 · 강도 X". 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-10 | Think 코드 카드: 시간 제한으로 멈춘 패치를 이어받은 요청은 제목 아래 기존 `ThinkNotice`(`kThinkAccent`, `warning_amber_outlined`)로 "미완성 패치에서 시작: … 검사된 적이 없습니다" 경고, 회차 칸 제목 "미완성 패치에서 시작"과 12px `kThinkHint` 안내. 요청 내용 문구 "최종 패치" → "마지막 패치". 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-11 | Think 역할: CustomPainter 아바타 4종(총괄 별 `kThinkAccent`·교육 책 `kThinkSuccess`·제품 카드 `kThinkLink`·개발 꺾쇠 괄호 `kThinkBlue`, 답하는 중 고리 맥동, 모션 감소면 고정 고리), 대화 위 역할 머리("Think(역할)" 14 w700, 역할 칩 Stadium·선택 시 역할색 16% 배경, 720px 미만은 아바타+툴팁, 부서 역할이면 `ThinkToggleChip` "다른 부서 참조", 잠김·새 대화 안내 12px `kThinkHint`), 답변 머리 "이 답변에 쓴 자료 보기"(`library_books_outlined`)와 맥락 패널 자료 칸(실제 전달 자료 배지 기억/문서, "앞부분만", 스냅샷 없으면 "기록 없음", 연결 자료와 연결·해제·검색 창), 기억 범위 선택(`ThinkToggleChip` 공통/부서 3개, 레거시는 레거시 기억에만, 역할 제안은 "적용" 버튼). "생각하는 중…" → "응답 준비 중…", "마지막 답변" 기술 정보 접기. Preview `ThinkRolesPreviewScreen`(매니저 Preview 허브 "Think 역할"). 기존 Think 팔레트·간격만 사용 | — (Preview 추가, 사용자 확인 필요) |
| 2026-10-11 | Think 기억 저장 카드: 기존 `_CardFrame`(`bookmark_add_outlined`, 배지 "승인 대기"/"고쳐진 카드 · 승인 대기" `kThinkLink`), 종류 배지 결정/원칙(`kThinkAccent`), 제목 15 w800, 결정·배경·이유·대안 칸(원칙이면 결정 전용 칸 숨김), "Think가 지금 제안한 이유", 대체할 기억은 `ThinkNotice`(`swap_horiz`), 역할 기능이 준비되면 기존 기억 범위 선택(Think 제안 범위가 선택된 채 12px `kThinkHint` 안내), 버튼 "승인하고 저장"/"고쳐서 승인"/"거절". 고치기 창은 분할 고치기 창과 같은 모양(종류 `ThinkToggleChip` 2개 + 입력 칸 + 범위 선택). 기억 카드 변경 카드(`edit_note`, 배지 "수정/새 카드로 대체/삭제 · 승인 대기", 버튼 "… 승인"). 끝난 카드는 기존 `_ClosedLine` 한 줄. 상태 창 "기억 저장 제안" 줄. 기존 Think 팔레트·간격만 사용 | — (Preview 생략, 사용자 확인 필요) |
| 2026-10-13 | 왼쪽 시트 등원 목록: 수행 중 그룹 과제명의 네모 칩(배경·최소 너비·깜빡임)을 없애고 Pretendard 16 w500 `hint` 한 줄로 표시. 여러 개면 ` · `로 잇는다 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-12 | 과제 추가 내신 셀 그리드: 셀이 늘어나 칸이 꽉 찰 때 헤더 높이를 18로 잡아 아래가 0.2px 넘치던 것을, 헤더를 20으로 고정하고 연결 표시 줄까지 뺀 실제 높이로 칸을 나누게 수정 | 사용자(오버플로우 확인 요청) |
| 2026-10-12 | 시간 메뉴 페이지 제목: 수업 탭 ‘선택’ 글자 버튼이 아이콘(40)보다 커서 오른쪽 캡슐이 61이 되고 제목이 1.5px 내려가 있던 것을, 버튼 높이를 40으로 맞춰 일정 탭과 같은 58 줄에 둠 | 사용자(정렬 확인 요청) |
| 2026-10-12 | 시간 메뉴 하단 탭: 홈·학생과 같이 32px, 평소 선·선택 시 채움(수업 Timetable 34980/34990, 일정 Calendar 23/10053). 페이지 제목은 시즌·월만 유지 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-12 | 과제 추가 다이얼로그: 학생 프로필의 `진도 인정`을 실제 과제 완료 횟수(`1/1`)와 합산하지 않고 별도 상태 문구로 표시. 기존 `kDlgAccent` 상태색만 사용 | 사용자(오표시 수정 요청) |
| 2026-10-12 | 시간 메뉴 시간 등록·수정 알림을 하단 `SnackBar`에서 기존 상단 글래스 스낵바(`showAppSnackBar`)로 통일. 새 색·간격 없음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-12 | 과제 추가 내신 칸: 한 변 58→72. 점수·내준 날짜 아래 내준 횟수(`N회`, 10px `kDlgTextSub`). 기존 칸 색만 사용 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-12 | Think 부서: 역할 아바타 4종을 14×14 픽셀 캐릭터로 교체(같은 몸 + 소품: 총괄 왕관·교육 학사모·문제 풀이 연필·개발 헤드폰, 몸색은 기존 역할색, 그림자는 역할색과 `kThinkBg` 40% 섞음, 눈 `kThinkBg`, 소품 `kThinkSub`/`kThinkPanel`/`kThinkText`). 상태별 움직임: 답하는 중 위아래 1칸, 협의 중 위아래 + 눈 좌우, Cursor 작업 팔 번갈아, 승인 대기 위를 보는 눈(정지), 쉬는 중 정지. 모션 감소면 첫 장면에서 멈춤. 대화 트리 최상위를 4부서 칸으로: 부서 머리(캐릭터 32 + 이름 14 w800 + 요약 12 `kThinkHint` + 상태 12, 상태색 쉬는 중 `kThinkHint`·승인 대기 `kThinkLink`·그 밖 역할색, 접기, "부서 새 폴더" 버튼, 끌어 놓으면 역할색 16% 배경), 칸 안 "미분류"(들여쓰기 16) + 폴더 트리. 대화 행 trailing에 "승인 대기 N"/"Cursor 작업"(`kThinkLink` w700)과 폴더 부서와 다른 대화의 "X 관점"(`kThinkSub`). 부서 이동 확인 창, "다른 부서로 보내기" 선택 창(캐릭터 24), 폴더 선택 창 부서별 묶음. 부서 넘기기 카드(기존 `_CardFrame`, `swap_horiz`, 지금 → 받을 부서 캐릭터 40, 이유, `ThinkNotice`, "X 부서로 넘기기"/"여기서 계속"). 제품 → "문제 풀이"(기억 범위 아이콘 `quiz_outlined`). 상태 창 "부서 트리·협의·넘기기" 줄. Preview `ThinkDepartmentsPreviewScreen`(매니저 Preview 허브 "Think 부서"). 기존 Think 팔레트·간격만 사용 | — (Preview 추가, 사용자 확인 필요) |
| 2026-10-12 | Think 자동 정리 제안: 답변 아래 정리 카드(분류·나누기·기억·부서 넘기기·맥락 제외·중요 표시·진행 요약·부서 기준)를 "정리 제안 N건 · 종류" 한 줄(최대 760, 반경 8, 테두리 `kThinkBorder`, 안쪽 12/10, `playlist_add_check` 16 `kThinkLink`, 13 w700, "처리 못 한 N건" `kThinkError`, "확인하기 ›" `kThinkLink`)로 접음. 대화 머리 `ThinkBadge` "정리 제안 N"(`kThinkLink`). 정리 패널: 1180px 이상은 맥락 패널 자리(폭 340, 기존 `ThinkPanel`), 좁으면 바텀시트(높이 88%, 위 반경 16, `kThinkPanel`). 머리 "이번 대화 정리 제안" 15 w800 + 건수 배지 + 자동 제안 `ThinkToggleChip`, 항목 상자(`kThinkBg` 반경 12, 테두리 `kThinkBorder`/오류 `kThinkError` 60%/답변에서 연 항목 `kThinkLink` 60%, 기존 체크박스 모양·처음엔 해제, 종류 아이콘 16 + 이름 12 w700, "고침" 배지 `kThinkAccent`, 무엇을 바꾸는지 14 w700, "왜 지금 제안했나" 접기, 대상 메시지 행·연결 자료 경고는 기존 `ThinkNotice`), 아래 "나중에 보기"(Outlined)·"선택한 항목 승인 (N)"(Filled). 결과 줄 "처리함: 기억 1건 저장 · 분류 완료"(기존 `ThinkNotice`, 모두 성공 `kThinkSuccess`·실패가 섞이면 `kThinkLink`)와 실패 이유. 진행 요약 보기(다섯 칸, 빈 칸 "없음" `kThinkHint`, 제안은 "Think 제안 · 승인 전" 배지), 부서 기준 전후(추가 "+" `kThinkAccent`, 삭제 "−" 취소선 `kThinkHint`), 진행 요약 고치기 창(640)·부서 기준 고치기 창(600)·부서 기준 보기 창. 중요 표시: 답변 머리 "중요" 배지(`kThinkAccent`)와 깃발 버튼(`flag`/`flag_outlined` 16, 표시 시 `kThinkAccent`), 질문은 마우스를 올리면 깃발. 맥락 패널 "진행 요약"·"정리 제안" 칸, 상태 창 "자동 정리 제안" 줄. 기존 Think 팔레트·간격(4/8/10/12/16)만 사용 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-13 | 홈 과제 현황: 공용 글래스 다이얼로그 셸과 밝기별 의미 색상을 적용하고, 즉시 로딩·중복 열기 방지·2단계 병렬/관련 과제 범위 조회로 전환. 완료 그룹 카드에 내준 날짜와 그룹 과제 코드 배지 추가. 기존 다이얼로그 토큰·간격만 사용 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-14 | 시간 메뉴 수업 시트: 수업 목록·학생 검색·요일별 등원 목록을 학원 패널 스타일(그룹 카드 배경, 반경 28 시트, 카드 16, Pretendard, 강조색 `#33A373`)로 맞춤. 이중 목록 프레임은 제거하고 헤더는 글자만 둠 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-15 | 채점 과제카드 위 그라데이션만 제거(`CoverScrim.showTop: false`). 아래 띠와 정답 교재 카드 위 띠는 유지. 롤백은 `showTop: true` | 사용자(Preview 생략, 시험 적용) |
| 2026-10-15 | 홈 채점 탭에서도 왼쪽 레일 + 버튼을 숨기지 않음. 자료 탐색처럼 `hideGlobalMainFab`가 켜진 화면에서는 그대로 숨김 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-14 | 매니저 문항검수 탭 Preview: 머리("문항검수" 24 w900, 범위 버튼, "적재 확인 다시 실행"), 7단계 카드(반경 12, 번호·제목 14 w800, 진행 막대 4, 상태 12 w700: 결정 N건 남음 `kThinkAccent`·보류 `kThinkLink`·완료 `kThinkSuccess`·대기 `kThinkSub`·준비 전 `kThinkHint`, 누르면 그 단계로 거르기), 결정 안내 `ThinkNotice`. 왼쪽 문항 목록 320(`ThinkToggleChip` 결정 필요/보류/통과/전체, 세 축 점, 수동 보호 자물쇠), 오른쪽 상세 2단(근거 칸 248: 문항·채점 정답·AI 독립 풀이·해설 / 검수 항목 카드: "꼭 고칠 것" 배지, 축·단계·출처, "무엇이 문제인가"·"어떻게 고칠까"(지금 값 취소선 → 바꿀 값, 근거·바뀌는 것·그대로 두는 것), 옛 값 기준 제안은 제목 바로 아래 `kThinkError` 안내 + 반영 버튼 잠금, 메모, 제안대로 반영/직접 고치기/문제 없음/보류). 직접 고치기 편집기(대상 칩 채점 정답·해설 위치·교정 의견, 고친 이유, 보호 안내), 결정 기록(지우지 않고 쌓임). Preview `TextbookReviewPreviewScreen`(매니저 Preview 허브 "문항검수"). 기존 Think 팔레트·간격(4/8/10/12/16/24)만 사용 | — (Preview 추가, 사용자 확인 필요) |
| 2026-10-15 | 매니저 개념 화면 Think 대화 패널: 개념 라이브러리 오른쪽에 기존 `ThinkPanel`(폭 = 영역 40%, 360~520, 간격 16), 툴바 OutlinedButton "Think 대화"/"Think 대화 숨기기"(`forum`/`forum_outlined`, 기존 "새 폴더"와 같은 모양). 패널 머리(`forum_outlined` 18 `kThinkAccent` + "Think와 개념 정리" 15 w800, Think에서 열기·닫기 아이콘 18 `kThinkSub`), 연결 칸(높이 40 두 줄: 대화 = 부서 캐릭터 20 + 제목 13 w700 + 보관됨/커서 문의 `ThinkBadge` + "고르기/바꾸기" 12 `kThinkLink`, 참고 개념 = `menu_book_outlined` 16 + 이름 + 정의/정리 배지 `kThinkAccent` + 해제, 아래 12px `kThinkHint` 안내 "저장하지 않은 편집은 읽지 않습니다"), 연결 전 빈 화면(`forum_outlined` 40 + 15 w800 + 13 `kThinkSub` + `thinkPrimaryButton` "대화 고르기"), 대화 고르기 창(480×480, 검색 칸, 행 = 캐릭터 24 + 제목 14 w700 + "Think(부서) · 시간 · 메시지 N개" 12 `kThinkSub`, 연결된 행은 `kThinkAccent` 16% 배경·50% 테두리 + "연결됨" 배지). 메시지는 기존 `ThinkMessageTile`·`ThinkActionCard`·`ThinkOrganizeEntry`·`ThinkCodeRequestCard`, 입력은 Think 채팅과 같은 첨부 칩·`ThinkToggleChip`(웹 검색·깊게 생각)·보내기/중지(좁은 폭에서 칩 자리를 지키려고 라벨은 "보내기" 고정, 막힌 이유는 위 `ThinkNotice`). 서버가 읽은 결과 `ThinkNotice`(읽음 `kThinkSuccess`·잘림/경로 끊김/건너뜀 `kThinkAccent`·못 찾음/오류/옛 서버 `kThinkError`). 개념 칩: 참고 중이면 채움(종류색 16%)·테두리 100%·`forum_outlined` 14, 오른쪽 클릭 메뉴 "Think 대화 참고로 선택", 개념 창 버튼 같은 문구. 기존 Think 팔레트·간격만 사용(개념 화면 팔레트와 같음), 새 색 없음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-16 | 홈 완료 버튼: 서버 처리 중 문구를 `처리 중...`으로 바꾸고 앞 아이콘을 숨김. 평소 `완료`와 아이콘은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-16 | 홈 숙제 카드: 숙제 검사 초안은 phase 1이어도 저장 중·완료 대기 체크를 표시. 제출(phase 3) 카드와 같은 체크 오버레이 | 사용자(체크 누락 수정) |
| 2026-10-17 | 채점 탭 숙제 칩: 검사일 등원 시각을 제출 시점으로 보고 제출 카드와 같은 `n분 전` 배지를 표시. 등원 전에는 기존 숙제 배지. 경과 배지도 숙제 구분용 초록 테두리(`CoverPillTone.accent`)를 유지 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-18 | 정답 PDF 뷰어 하단 버튼 높이를 공용 확인·닫기와 같은 52로, 해설·완료·확인 너비는 120으로. 상단 하위 과제 목록 최대 너비 10% 확대(화면 29%→31.9%, 상한 380→418). 분수·근호·시그마는 display 스타일로 쌓아 그림 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-18 | 정답 PDF 상단 과제 목록: 접히면 그룹 과제명·합친 페이지·문항수, 펼치면 하위 과제 목록. 그룹명은 접기 머리로 유지 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-18 | 오른쪽 채점 시트 폭을 524로 고정(`kRightSideSheetPanelWidth`). 정답 PDF가 오른쪽에서 비우는 간격도 같은 값 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-18 | 정답 리스트 접힌 상단 바: 이름·과제명·미기록·과제번호를 페이지 `모두 정답` 버튼과 같은 15로 맞추고 높이를 48로 재조정. 과제번호는 틀린것만 보기 체크박스 바로 왼쪽 | 사용자(오버플로우 수정) |
| 2026-10-18 | 다이얼로그용 공용 확인·닫기 버튼(`AppDialogConfirmButton`, `AppDialogCloseButton`, 120×52, 캡슐, Pretendard 18, 자간 1.4). 확인은 Icons8 Done(3061) 20, 닫기는 Close(46) 20, 선 굵기 1.6, 아이콘과 글자 사이 8, 묶음은 오른쪽 10만큼 밀어 아이콘 왼쪽 여백을 줄이고 아이콘은 1 위로. 하단 정답·총점은 닫기와 확인 사이 가운데. 정답 리스트 하단 닫기·확인·완료·다음이 이 크기를 쓴다. 홈 완료 버튼(140×56)은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-16 | 매니저 개념 탭을 정리 기준(왼쪽) ↔ 개념 라이브러리(오른쪽) 작업 공간으로 개편(`ConceptWorkspace`, `concept-library.md`): 칸 자리 고정, 크게 보는 쪽 2/3·다른 쪽 요약 1/3(간격 16, 220ms easeOutCubic, 모션 감소면 즉시). 칸 머리 `ConceptPaneHeader`(아이콘 18 `kThinkAccent` + 제목 15 w800 + `ThinkBadge`, 요약 칸은 "크게 보기" `open_in_full` 16 TextButton `kThinkAccent`), 소제목 13 w800 `kThinkSub`, 안내 12 `kThinkHint`. 작업 영역 880 미만은 `ThinkPillTabs` 칸 전환(정리 기준·개념 라이브러리·Think 대화). Think 대화 패널 폭을 영역 40%(360~520) → 30%(340~460)로, 옆에 두면 남는 폭이 440 미만일 때는 칸으로. 기준 상세: 목록 248(좁으면 위 176) + 편집(제목·내용 칸, 배지 새 항목·확정 vN·초안 있음/확정 전 초안·기본 틀·저장 안 됨, 확정 창·확정 기록 창). 개념 상세: "기존 구분: 정의·정리" 배지(툴팁 "지식 분류와 같은 것이 아님"), "출처 N개" 칩(툴팁 최대 5줄, 누르면 출처 창, 읽지 못하면 `kThinkError`), 이은 기준 칩. 툴바 "개념책 불러오기"(기존 OutlinedButton 모양), 개념책 창(책 목록 300 + "개념서만" `ThinkToggleChip`, 단원 카드, 쪽 칩 "N쪽 · 개념 페이지 / 문항 N개", 연습문제 배지). 기존 Think 팔레트·간격만 사용, 새 색 없음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-16 | 개념책 창 보완: 책 항목에 "X 시리즈" `ThinkBadge`(개념서 시리즈면 `kThinkLink`)와 "소단원 N개 · 문항 기록 N개" 줄(12 `kThinkSub`). 단원 구조·문항 기록이 없으면 쪽 칸 위에 `ThinkNotice` 한 번, 이름·학년이 같은 항목 안내 상자(`kThinkPanel`, `kThinkLink` 0.5 테두리, "문항 기록이 N개인 항목 보기" `swap_horiz` OutlinedButton). 문항 묶음 대체 칸에 "문항 묶음" 배지. 아래 버튼 줄의 "출처로 잇기"는 좁으면 줄어듦(Flexible, 말줄임). 새 색 없음 | 사용자(개념+유형 단원 트리 오류 수정 요청, Preview 생략) |
| 2026-10-17 | 개념 초안(`concept-library.md` §7): 개념책 소단원 카드에 "개념 초안 만들기"(`auto_awesome_outlined` 16 OutlinedButton 12 w700, 12쪽 넘으면 잠금·툴팁에 이유). 만들기 창(640, 머리 아이콘 20 `kThinkAccent` + 18 w800, 쪽 `ThinkBadge` "N쪽 · 전사 있음/한 번 읽음/전사 전"(두 번 다 읽었으면 `kThinkSuccess`), 남은 읽기·예상 비용 `ConceptHint`, 정리 기준 `ThinkToggleChip`(`rule_folder_outlined`) 최대 10, 단계 줄 아이콘 대기 `kThinkHint`·진행 `kThinkAccent`·완료 `kThinkSuccess`·실패 `kThinkError`, 실패는 `ThinkNotice`, "폴더 제안 없이 검토하기"). 검토 창(화면 −32, 폭 최대 1440): 넓으면 왼쪽 360 요약 칸(결과 요약, 쓴 기준, Think 질문, 검사 배지, 빠진·뺀 블록 접기, 폴더 제안 설명과 트리 행 = 영역 `account_tree_outlined`/폴더 `folder_outlined` + 개념 수 + "새 폴더" `ThinkBadge` `kThinkAccent`·새 폴더 이름 바꾸기, 폴더 미정은 `ThinkNotice` `kThinkError`, "원본 쪽 이미지 불러오기"), 오른쪽 개념 카드(`kThinkPanel` 반경 10, 고쳐서면 테두리 `kThinkLink` 60%, 빼기면 55% 투명; 번호·이름 칸, AI 유형 배지, 세부 유형 드롭다운, 그대로·고쳐서·빼기 `ThinkToggleChip`, 내용 `LatexTextRenderer`/고치기 칸, 폴더 경로는 새 단계만 `kThinkAccent`, "폴더 정하기/바꾸기", 확인 필요 `ThinkNotice` `kThinkAccent`·수식 경고, 출처 쪽, "근거 보기" 접기 = `kThinkBg` 반경 8 상자에 블록·원본에서 잘라 본 이미지(폭 최대 640)·두 번 읽기 차이 `ThinkNotice` `kThinkLink`), 아래 줄(저장 상태, "초안 버리기"·"검토 저장"·"확정하고 라이브러리에 넣기 (N개)"). 폴더 고르기 창(560×620, 검색, 경로 행, "경로 직접 쓰기"). 개념 탭 툴바 "개념 초안"(`fact_check_outlined`, 기존 OutlinedButton 모양) → 초안 목록 창(720×620, "검토 중만" 토글, 행 = 책·학년·단원·쪽·개념 수·상태 배지·"폴더 제안 없음"). 기존 Think 팔레트·간격만 사용, 새 색 없음 | 사용자(시범 HTML 보고서 확인 후 적용 요청, Preview 생략) |
| 2026-10-17 | 개념 유형(`concept-library.md` §7.1): 검토 창 개념 카드의 세부 유형 드롭다운을 유형 고르기 드롭다운으로 바꿈(확정 유형 + 거절하지 않은 새 유형 "X · 새 유형" `kThinkAccent`, 목록에 없으면 "(목록에 없음)" `kThinkError`, 미정이면 힌트 "유형 정하기" `kThinkError`). AI 유형 배지 "AI: X" `kThinkHint`는 고른 유형과 다를 때만. 왼쪽 요약 칸 검사 뒤 "개념 유형" 칸(확정된 유형 줄 12 `kThinkSub`, 새 유형 카드 = `kThinkPanel` 반경 10, 결정 전이면 테두리 `kThinkAccent` 60%; 이름·설명·이유, 상태 `ThinkBadge` 결정 전 `kThinkAccent`·받아들임 `kThinkSuccess`·거절 `kThinkHint`, 기존 구분 드롭다운, 받아들이기·거절 `ThinkToggleChip`, 거절하면 대신 쓸 유형 안내), 검사 배지 "목록에 없는 유형 N" `kThinkError`. 확정 창에 더해질 새 유형 목록. 개념 상세에 "유형: X" `ThinkBadge` `kThinkAccent`(읽지 못하면 "유형을 읽지 못함" `kThinkError`). 새 색 없음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-17 | 검토 창 대화(`concept-library.md` §7.2): 검토 창 머리에 대화 토글(`forum`/`forum_outlined` 20, 열리면 `kThinkAccent`). 화면 폭 1280 이상이면 개념 카드 오른쪽에 400 대화 칸(여백 8, 개념 탭과 같은 `ConceptChatPanel`), 좁으면 "Think" 탭. 패널 검토 모드: 머리 "Think와 초안 검토" + "새 검토 대화"(`add_comment_outlined` 18, 확인 창), 연결 줄은 대화 한 줄 + 저장·다시 읽기 안내 12 `kThinkHint`, 빈 화면 `fact_check_outlined` 40 + 예시 질문, 보내기 전 저장 중이면 버튼 "저장 중"(14 진행 표시), 초안 읽기 결과 `ThinkNotice`(읽음 `kThinkSuccess`·잘림/닫힌 초안 `kThinkAccent`·없음/오류/옛 서버 `kThinkError`). 개념 카드 번호 자리에 항목 key(13 w800 `kThinkHint`, 툴팁), 합친 항목 안내 `ConceptHint`. 초안 카드(Think 카드 틀 그대로): 개념 초안 변경(`fact_check_outlined`, 바꿀 것 줄 목록, 새 종류, 바뀐 뒤 항목 상자 = 테두리 `kThinkBorder` 반경 8, key `ThinkBadge` `kThinkSub`, "새 항목" `kThinkAccent`·"목록에서 빠짐" `kThinkError` + 취소선, 전·후 줄 12 `kThinkSub`, "내용 전·후 보기" 접기), 정리 기준 고치기(`rule_folder_outlined`, 지금·바꿀 내용 상자 최대 높이 220), 다시 정리(`refresh`, 쓸 기준 줄, 비용 안내). 승인 막힘 이유는 `ThinkNotice` `lock_outline` `kThinkAccent`. 아래 줄에 다시 정리한 초안이면 "새 초안 열기"(`arrow_forward` OutlinedButton). 상태 배지 "다시 정리함" `kThinkHint`. 새 색 없음 | 사용자(검토 창 대화 "지금 구현" 결정, 별도 Preview 없음) |
| 2026-10-17 | 개념책 창 초안 진행(`concept-library.md` §5): 진행 막대 = 확정 `kThinkSuccess`·검토 중 `kThinkAccent`·안 함 `kThinkField` 비율(반경 높이/2). 책 항목 아래 막대 4 + "초안 N% · n/m"(12 w700, 다 하면 `kThinkSuccess`). 쪽 칸 위 진행 상자(`kThinkPanel` 반경 8, "개념 초안 진행" 14 w800 + 퍼센트 18 w800 `kThinkAccent`(다 하면 `kThinkSuccess`, 툴팁에 계산식) + "소단원 m개 중 n개" 13 `kThinkSub` + "초안 안 한 소단원만" `ThinkToggleChip`, 막대 8, 범례 10 네모 + 12 `kThinkSub`). 중단원 머리 오른쪽 막대 80×4 + "초안 n/m" 12 w700 `kThinkHint`. 소단원 카드: 앞 아이콘 16(확정 `check_circle`·검토 중 `pending_outlined`·안 함 `radio_button_unchecked`), 상태 `ThinkBadge`("초안 확정함"/"초안 검토 중"/"초안 안 함"), 확정·검토 중이면 테두리 상태색 55%·바탕 6% 섞음. 버튼: 검토 중 "검토하기"(`fact_check_outlined`, `kThinkAccent`), 확정 "다시 만들기"(`refresh`, `kThinkSub`). 새 색 없음 | 사용자(단원별 초안 구분·진행률 요청, 별도 Preview 없음) |
| 2026-10-17 | 차례로 만들기·한 번에 확정(`concept-library.md` §5): 고르기는 `check_box`/`check_box_outline_blank` 20(고름 `kThinkAccent`, 안 고름 `kThinkHint`/`kThinkSub`, 못 고름 `kThinkBorder`). 개념책 진행 상자 아래 구분선 + "중단원 n개 · 새로 만들 소단원 m개 · 20쪽 넘어 빼는 소단원 k개"(13 w700) + "고르기 취소" TextButton + "차례로 만들기"(`playlist_play`, `thinkPrimaryButton`). 이어서 만들기 창(720×680, 머리 `playlist_play` 20 + 18 w800, 소단원 줄 = 상태 아이콘 18 + 이름 14 w700 + 중단원·쪽 12 `kThinkSub` + 진행/오류 12, 오른쪽 `ThinkBadge` 대기·만드는 중·완료·폴더 제안 없음·실패·멈춤, 아래 "멈추기" TextButton `kThinkLink`). 초안 목록 아래 줄(위 테두리 `kThinkBorder`): "검토 저장한 초안 모두 고르기/모두 풀기" TextButton + 고른 수 + "고른 초안 n개 확정"(`done_all`). 확정 확인 창은 스크롤되는 AlertDialog(최대 폭 560, 소제목 13 w800, 막힌 초안 `kThinkError`). 새 색 없음 | 사용자(중단원 여러 개 직렬 처리·한 번에 확정 요청, 별도 Preview 없음) |
| 2026-10-17 | 겹침 안내(`concept-library.md` §5): 검토 창 개념 카드의 확인 필요 아래 "겹칠 수 있음: 상대 (이유) · …" `ThinkNotice` `content_copy_outlined` `kThinkAccent`. 왼쪽 폴더 칸 제안 설명 아래 "검토 중인 다른 초안 n개의 폴더도 보고 맞춘 제안 · 겹칠 수 있는 개념 n개" `ConceptHint`. 한 번에 확정 창에 "여러 초안에 같은 이름으로 있는 개념"·"Think가 겹칠 수 있다고 본 개념" 소제목(줄 `kThinkAccent`). 새 색 없음 | 사용자(비슷한 폴더·겹치는 개념 처리 방식 선택, 별도 Preview 없음) |
| 2026-10-18 | 교재 순서로 보기(`concept-library.md` §5): 개념책 진행 상자 범례 오른쪽 "교재 순서로 보기" TextButton(`format_list_numbered` 16, `kThinkLink`). 창 760×720(`thinkDialogShape`, 머리 `format_list_numbered` 20 `kThinkAccent` + 18 w800, 책·학년 14 w700, 닫기). 요약·계산 안내 `ConceptHint`. 단원 제목 13 w800, 개념 줄(`kThinkPanel` 반경 8, 테두리 `kThinkBorder`) = 번호 13 w800 `kThinkHint`(단원이 바뀌어도 이어 셈) + 이름 14 w700 + 판 `ThinkBadge` `kThinkHint`(기본 아니면) + `folder_outlined` 14 폴더 경로 12 `kThinkSub` + 쪽 "PDF X쪽 (책 Y쪽) 외 n쪽" 12 `kThinkSub` + 순서 모름 `ThinkBadge` `kThinkHint`(툴팁). 비었음·읽는 중·오류("다시 읽기") 상태. 새 색 없음 | 사용자(교재 순서 역나열 방식 선택, 별도 Preview 없음) |
| 2026-10-18 | Preview만 추가(컨펌 전, 프로덕션 미반영): 매니저 Preview 허브 "개념 라이브러리 트리"(`design_preview/yggdrasill_manager/concept_library/`). 트리 3안(A 칩 흐름·B 목록·C 폴더 카드), 폴더 줄 36(1px 안내선, 회전 화살표, 마우스 올리면 + · 더보기 메뉴, 개념 수), 찾기·유형 거르기(흐리게), 유형 칩 5종(앞 글자 원 18 + 옅은 유형색 채움, 열어 둠·Think 참고만 테두리), 칩 순서 3가지(교재 흐름·수학 순서·주제 묶음). 유형 색 제안: 정의 `#DE6A73`·표현 `#B39DDB`(새 색)·주의 `#EAB968`·성질 `#7AA9E6`·방법 `#7CC67C` | 사용자 선택(A·B 함께, 아래 줄로 반영) |
| 2026-10-19 | 홈·학생·시간 하단 탭바 안쪽 여백을 4로 맞춤. 바깥 높이 56은 그대로이고 선택 알약은 48. 아이콘 24·글자 19는 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 채점 탭 정답책 카드 위 그라데이션 제거(`CoverScrim.showTop: false`). 아래 띠는 유지. 롤백은 `showTop: true` | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 정답 리스트 페이지 구획: 모두 정답·모두 안함 알약 바깥 높이 44. 가로선 아래 29, 정답 카드 위 26. 정답 카드 테두리 사이 12. 세트형 하위 카드도 위 12. 글자 15, 좌우 24, 테두리 1, 알약 사이 8. 글자색은 닫기 버튼과 같은 패널 제목색. 페이지 번호는 오른쪽 18. 읽기 전용이면 글자만 흐리게(0.45)하고 테두리는 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 정답 리스트 하단에 다음이 있으면 닫기와 다음을 52×52 원형 아이콘으로 나란히 둠. 다음은 Icons8 Chevron Right(40022), 문구 없음. 확인은 오른쪽에 유지 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 정답 리스트 접힌 상단 바 높이를 48에서 56으로. 이름과 과제명 사이 2→6, 위아래 여백 8→10. 글자 15는 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 모두 정답·모두 안함 확인창을 화면 하단에 붙임(좌우 24, 아래 18, 아래에서 올라옴). 취소·채움 버튼 대신 오른쪽 시트와 같은 공용 닫기·확인(120×52) | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 모든 문항이 정답일 때 뜨는 완료 안내창도 같은 하단 시트. 닫기·완료는 공용 버튼 120×52. 완료할 문항이 없는 안내에는 확인만 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 정답 리스트 문항번호와 카드 테두리 사이(네 자리 기준)를 약 16으로. 번호 열 왼쪽 12→10, 열과 카드 사이 8→12. 번호에 이름이 있으면 2줄까지, 그 이상은 말줄임 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 과제 카드를 닫은 뒤 서버 잠금 해제·채점 저장이 끝날 때까지 열 때와 같은 어두운 막(0x990B1112)과 녹색 고리(굵기 2.6)를 채점 탭 카드와 홈 과제 카드에 겹침. 확인 대기 체크 아이콘은 저장이 끝난 뒤에만 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 정답 리스트 문항번호 왼쪽 여백 10→20. 오른쪽 시트 폭 524→534라 정답 카드 너비는 그대로. 번호와 카드 테두리 사이 약 16도 그대로. 페이지 구획 오른쪽 여백 10은 유지 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 그림 정답 확대 창을 공용 글래스 다이얼로그(720×680, 반경 28)로. 아래 정답·오답·안함은 공용 버튼 120×52, 글자만. 고른 쪽만 채움. 안함은 미수행 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 그림 정답 확대 창을 오른쪽 시트 안(너비 502)에 두고 막을 0.18로 옅게, 글래스 틴트 40%라 정답 PDF가 비침. 정답·오답·안함은 오른쪽 정렬. 미풀이 슬라이드 문구와 빈칸 상태 표시만 "못품"(저장값 blank는 그대로) | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-19 | 그림 정답 확대 창은 블러를 끄고 틴트 35%·그림 바탕 42%만 깔아 뒤의 정답 PDF가 비침. 위치는 그대로. 홈 완료로 체크를 서버에 넣는 동안 해당 과제 카드(홈·채점 탭)에 열 때와 같은 고리 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 그림 정답 확대 창을 다시 화면 가운데(720×680)로. 오른쪽 시트에 붙이지 않음. 비치는 유리와 오른쪽 정렬 버튼은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 그림 정답 확대 창 유리를 다른 공용 다이얼로그와 같게. 블러와 틴트 `0xB31C1C1E`, 막 0.54, 그림 바탕은 불투명. 가운데 위치와 오른쪽 정렬 버튼은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 그림 정답 확대 창의 정답·오답·안함 속은 불투명(`#1C1C1E`). 정답 리스트에 그려지는 이미지는 카드와 같은 반경 14로 모서리를 깎음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 숙제 검사 대상 창의 취소 버튼 높이를 공용 확인 버튼과 같이 52로. 글자는 Pretendard 18·자간 1.4·w400. 좌우 여백 18은 그대로라 너비는 글자 너비 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-18 | 개념 라이브러리 트리 새로 반영(`category_tree.dart`·`concept_type_chip.dart`, `concept-library.md` §4.1): 머리 = 찾기 칸 36(`thinkInputDecoration` dense, `search_rounded`, 지우기) + 칩/목록 보기 전환(28 높이 두 칸, 고른 쪽 `kThinkAccent` 16%) + 유형 거르기 칩(앞 글자 원 + 이름 + 수, 유형 순서) + 거를 때 "맞는 개념 N개" 12 w700 `kThinkHint`. 찾기·거르기는 숨기지 않고 흐리게(투명 0.28), 찾으면 맞는 폴더를 펼침. 폴더 줄 36(깊이당 16, 1px 안내선, 회전 화살표 18, 폴더 아이콘 16, 최상위 14 w700·아래 14 w600 88%), 평소 오른쪽 = 유형 비율 막대 40×4 + 개념 수 12 w700 `kThinkHint`, 마우스 올리면(또는 메뉴가 열려 있는 동안) 하위 폴더 + · 더보기 메뉴(이름 바꾸기·위로·아래로·주제 묶음 제안받기·삭제 `kThinkError`, `kThinkPanel` 반경 12). 두 번 누르기(모두 펼치기)는 이름 쪽만. 끌어 놓을 때 `kThinkAccent` 12% 배경 + 70% 테두리, 개념은 다른 폴더로 옮기기만(폴더 안 순서 바꾸기 없음). 유형 칩 30 높이 반경 15 = 앞 글자 원 18 + 이름 13 w600(+판 이름 11 w700, 글자색 60%), 채움 유형색 10%(마우스 올림 18%·열어 둠 26%), 열어 둠·Think 참고는 유형색 90% 테두리, 글자는 유형색을 흰색 쪽 40%. 유형 없음은 `kThinkSub` "?". 칩 보기: 묶음 없는 개념은 흐름(간격 8), 묶음은 둘레 상자(흰색 2% 바탕, 반경 12, 테두리 `kThinkBorder`, 안쪽 8)로 뿌리 → 붙은 개념, 겹 묶음은 안쪽 상자. 목록 보기: 줄 32, 깊이당 24 들여쓰기 + 꺾인 선(`kThinkBorder`), 유형 태그 36×20. 순서는 유형(정의 → 표현 → 주의 → 성질 → 방법 → 새 유형 → 유형 없음) → 저장 순서, 묶음 안에서도 같음. 주제 묶음 제안 창(760, 줄마다 체크 + 유형 칩 → 붙일 개념 고르기 32 + "지금: … · 이유" 12 `kThinkSub`, 고리면 `kThinkError` `ThinkNotice`로 저장 막기, "고른 줄 저장 (n)"), 개념 상세 "주제 묶음" 칸(붙은 개념 칩·이 개념에 붙은 개념 칩, "바꾸기" → 고르기 창 480: 라디오 줄, 이 개념에 붙은 개념은 40%로 막음), 검토 창 카드 "붙일 개념"(`hub_outlined` 16 + 고르기, 빠짐 `kThinkError`·폴더 다름 안내 `ConceptHint`). 유형 색 정의 `#DE6A73`·표현 `#B39DDB`(승인한 새 색)·주의 `#EAB968`·성질 `#7AA9E6`·방법 `#7CC67C` | 사용자(Preview A·B 함께, 보라 승인, 찾기·흐리게·마우스 올림·비율 막대 선택) |
| 2026-10-19 | 검토 없이 한 번에 확정(`concept-library.md` §5): 차례로 만들기 창 아래 줄에 "만든 초안 n개 한 번에 확정"(`thinkOutlineButton`, `done_all` 18, "남은 것 다시 하기" 왼쪽), 확정 중 진행 글 13 `kThinkSub` + 14 고리, 결과 `ThinkNotice`(성공 `kThinkSuccess`·실패 섞임 `kThinkError`). 초안 목록 "검토 중인 초안 모두 고르기", 저장 안 한 초안도 네모로 고름(툴팁에 "AI 초안 그대로"). 확인 창: 초안 줄 끝 " · AI 초안 그대로", "검토 없이 넣는 초안 n개" 소제목(`kThinkAccent`). 새 색 없음 | 사용자(세부 검수 없이 한 번에 확정 요청) |
| 2026-10-19 | 개념 초안 정리 진행 글(초안 만들기 창·차례로 만들기 줄·검토 창 다시 정리 알림)에 기다린 시간을 붙임: "개념 초안을 정리하는 중 (보통 1~5분)" → "(2분 11초 지남)". 글자만 바뀌고 크기·색은 그대로 | 사용자(정리 타임아웃 대응, 백그라운드 정리) |
| 2026-10-19 | 개념책 창 교재 목록에서 문항 기록 없는 예전 항목 숨김(`concept-library.md` §5): 목록 끝 줄 "같은 교재의 문항 기록 없는 예전 항목 n개 숨김" 12 `kThinkHint` + `TextButton` "보이기/숨기기". 새 색 없음 | 사용자(예전 교재 항목 숨김 요청) |
| 2026-10-20 | 개념의 여러 서술 Preview(`concept-library.md` §4.2, `ConceptStatementPreviewScreen`, 매니저 Preview 허브 "개념의 여러 서술"): 개념 상세 위 "개념 공통 내용 · 모든 서술에 해당" 상자(`kThinkAccent` 테두리, 공통 의미·적용 범위·공통 조건). A안 = 아래 `ThinkToggleChip` 서술 고르기 줄 → 고른 서술만 펼침, B안 = 서술마다 접힌 카드, 누른 카드만 펼침. 서술 칸: 확정 상태·접근 방식·원문 그대로/정리함 `ThinkBadge`, 본문 `LatexTextRenderer`, 조건과 "원문에 조건이 적혀 있나요" 표시, 용어 칩, "원문과 보완한 점" 접기, 등장 위치 줄("판 · 학교급 과목 · 단원", 모르면 "교육과정 판 미기록") + "등장 위치 더하기", "이 서술의 출처 N개" 칩. 창 목업: 서술 고치기(640), 공통 내용 고치기, 출처별 "어느 서술의 출처" 고르기, 등장 위치 더하기. 목업 데이터만, 새 색 없음 | 사용자(Preview A안 선택, 트리 칩 서술 수 표시) |
| 2026-10-20 | 개념의 여러 서술 반영(A안, `concept_statement_section.dart`·`concept_statement_dialogs.dart`): 개념 상세 본문 자리에 공통 내용 상자(`kThinkAccent` 50% 테두리, 반경 10) + "서술 N" 소제목(공통 내용 쓰기·서술 더하기 `TextButton`) + `ThinkToggleChip` 고르기 줄 + 고른 서술 상자(`kThinkLink` 50% 테두리, 반경 10, 머리 "서술 i/n · 제목" 13 w800). 머리 배지 "서술 N개"(`kThinkLink`). 서술 상자 안 등장 위치 줄(`school_outlined` 14 + 12 `kThinkSub`, 빼기 `close` 14)·"이 서술의 출처 N개" 칩(28 높이, 없으면 `kThinkHint`). 출처 창 줄 아래 "어느 서술의 출처" 드롭다운(300, `thinkInputDecoration` dense). 서술 고치기 창(640, 상태 배지, 그사이 바뀜 `ThinkNotice` `kThinkAccent` + "최신 저장본 불러오기", 닫기·초안 버리기/지우기 `kThinkError`·초안 저장 Outlined·확정 `kThinkSuccess`), 확정 메모 창(460), 등장 위치 창(520), 확정·고친 기록 창(600×440). 트리 칩·목록 줄 이름 뒤 `ConceptStatementCountMark`(`layers_outlined` 12 + 11 w700, 칩은 글자색 60%, 목록은 `kThinkHint`), 서술 2개 이상일 때만. 새 색 없음 | 사용자(Preview A안 선택) |
| 2026-10-20 | 개념 탭 Think 패널 참고 개념 줄에 보낼 서술 `ThinkBadge`(`kThinkLink`, "기본 서술" 또는 "서술 i · 제목" 16자 넘으면 줄임, 툴팁에 전체 제목과 읽는 범위). 답변 뒤 읽은 결과 `ThinkNotice` 끝에 고른 서술 한 줄(확정 판·초안·다른 서술 수·등장 위치 수), 못 찾음·읽지 못함·잘림이면 `kThinkAccent` 경고. 새 색 없음 | 사용자(3단계 진행 선택, Preview 없이 기존 패널 문구 확장) |
| 2026-10-20 | 개념 관계 판단(`concept-library.md` §4.2 4단계, `concept_relation_section.dart`): 개념 상세 서술 칸 아래 "다른 개념과의 관계" 소제목(검토 필요로 표시 `kThinkSub`·관계 더하기 `kThinkAccent` 작은 `TextButton.icon`), 열린 검토 상자(`kThinkAccent` 8% 바탕·50% 테두리, 반경 8, `flag_outlined` 16, 판단하기·비교할 개념 열기), 관계 줄(`open_in_full`/`filter_center_focus` 14 `kThinkLink` + 12 `kThinkSub`, 빼기 `close` 14), 지난 판단 12 `kThinkHint`. 머리 "검토 필요" `ThinkBadge`(`kThinkAccent`). 트리 칩·목록 줄 `ConceptReviewMark`(`flag_rounded` 12 `kThinkAccent`). 개념 고르기 창(520×440, 찾기 칸 + `kThinkPanel` 줄), 판단 창(520, `ThinkToggleChip` 판단 넷·방향 둘, "기록할 판단" `ThinkNotice` `kThinkLink`, 이유 칸), 같은 이름 검토 창(720, 묶음 상자 `kThinkPanel` 반경 10, 쌍마다 상태 12 `kThinkHint`/`kThinkAccent`/`kThinkSuccess`, "판단 전만" `ThinkToggleChip`). 초안 검토 카드 "기존 개념과" 줄(`join_inner` 16, 드롭다운, 고른 개념 `ThinkBadge` `kThinkLink`, 같은 이름 `ThinkNotice` `kThinkAccent`), 다른 서술이면 유형·폴더·붙일 개념 줄을 숨김. 고치기 창 맨 위 변경 영향 안내(서술·공통 내용은 `ThinkNotice` `kThinkLink` `account_tree_outlined`, 개념 본문 창은 기존 창 색 `0xFF3A3A3A` 테두리 + `white70`). 개념 라이브러리 머리 "같은 이름 검토" `TextButton.icon`(`kThinkAccent`). 새 색 없음 | 사용자(4단계: 관계 다섯 가지·다른 서술로 붙이기·검토 필요로 넣기·같은 이름 한 쌍씩, Preview 없이 바로) |
| 2026-10-20 | 기본 서술 수정안(`concept-library.md` §4.3 1단계, `concept_base_draft.dart`): 개념 상세 기본 서술 아래 수정안 상자(`kThinkPanel` 바탕, `kThinkAccent` 50% 테두리, 반경 8, 제목 13 w800 + "확정 전" `kThinkHint`·작성자 `kThinkSub` `ThinkBadge` + 저장 시각 12 `kThinkHint`, 이유 12 `kThinkLink`, 바탕이 바뀌면 `ThinkNotice` `kThinkAccent` `sync_problem`), 버튼 줄 "수정안 쓰기/열기"(`edit_note`, `kThinkAccent`). 머리 "수정안 있음" `ThinkBadge`(`kThinkAccent`). 수정안 창(920, 왼쪽 지금 기본 서술·오른쪽 수정안 입력 두 칸 `kThinkPanel` 반경 8 높이 260~360, 오른쪽 테두리 `kThinkAccent` 50%, 아래 이유 칸, 버리기 `kThinkError`·저장 `thinkOutlineButton`·확정 `kThinkSuccess`), 확정 이유 창(460, 이유 필수). 고친 기록 줄에 "바로 고침(이유 없음)/수정안 확정"과 이유 12 `kThinkLink`. 새 색 없음 | 사용자(여러 교재 설명 통합: 대표 = 기본 서술, 수정안·이유, 1단계부터) |
| 2026-10-20 | 학생 등록·수정 창을 선생님 추가 창과 같은 입력 시트로. 왼쪽 닫기·오른쪽 확인, 묶음 칸(이름·학교·학년·보호자 연락처·학생 연락처·등록일자·지불 방식·메모). 학년·지불은 글래스 메뉴, 등록일자는 날짜 선택. 칸이 화면보다 길면 시트가 스크롤되고, 학년 메뉴가 화면을 넘으면 메뉴 안에서 스크롤 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 출처 근거 범위(`concept-library.md` §4.3 2단계, `concept_source_evidence_view.dart`): 출처 창 폭 560 → 640. 출처 줄 아래 "근거 범위: …" `ThinkBadge`(전체 `kThinkSuccess`·일부 `kThinkLink`·관련 `kThinkSub`·미확인 `kThinkHint`, 툴팁 누가·언제), "AI 제안 승인" `kThinkSub`·"정한 뒤 서술 바뀜" `kThinkAccent` 배지, "범위 정하기"·"근거 문장 N개 보기" compact `TextButton` `kThinkLink`, 메모 12 `kThinkSub`. 근거 문장 상자(`kThinkBg` 반경 8 `kThinkBorder` 테두리, "정리한 서술이 아님" 안내, 블록 종류 11 w700(읽기 불확실은 `kThinkAccent`) + `LatexTextRenderer` 12). 창 위 서술별 "근거 범위 제안받기"(`auto_awesome_outlined` 16 `thinkOutlineButton`), 제안 요약·제안 줄 상자(`kThinkPanel` 반경 8, `kThinkAccent` 50% 테두리, 받아들이기 `kThinkSuccess`·버리기 `kThinkSub`). 범위 창(480, `ThinkToggleChip` 4개 `fact_check_outlined` + 설명 + 메모 500자, 저장 `kThinkAccent`). 새 색 없음 | 사용자(여러 교재 설명 통합 2단계: 기존 출처는 기록에서 정확히 찾은 것만 잇기, AI 범위 제안 + 사장님 승인) |
| 2026-10-20 | 하원 요약 창 너비 520→680. 하단 취소·하원은 창 너비로 늘어난 44 버튼 대신 공용 닫기·확인(높이 52, Pretendard 18, 자간 1.4). 글자가 120을 넘으면 확인 버튼만 그만큼 넓어짐 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 그룹 등록·수정 창을 선생님 추가 창과 같은 입력 시트로. 왼쪽 닫기·오른쪽 확인, 묶음 칸(그룹명·정원·제한없음 스위치·설명·색상). 제한없음이면 정원 칸은 흐리고 "제한없음". 설명은 두 줄. 색 칩 34·반경 8은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 채점 과제카드의 경과·숙제 배지를 학생 이름과 같은 줄로. 이름과 배지 사이는 아래 페이지와 과제번호 배지 사이와 같이 `gap + 2`. 왼쪽 정렬 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 채점 과제카드의 경과·숙제 배지는 이름 줄 오른쪽 끝. 과제번호 배지는 다시 글자 너비 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-20 | 오른쪽 채점 시트: 직전 미수행을 정답으로 바꿔도 수정 배지를 붙이지 않음. 오답·빈칸만 수정. 배지 모양은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-21 | 채점 과제카드 페이지 글자 왼쪽 여백 2. 채점 시트 완료 버튼 체크만 기본 1에서 3으로 올림. 확인·닫기는 1 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-21 | 채점 시트 완료 버튼만 아이콘 왼쪽 여백을 2 줄임. 묶음 오른쪽 여백 10→14(왼쪽으로 2 더 이동). 확인·닫기는 10 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-21 | 채점 시트 완료 버튼 체크만 왼쪽으로 2. 글자는 그대로. 묶음 오른쪽 여백은 다시 10 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-21 | 정답 리스트에서 정답 PNG가 없을 때 쓰는 글자를 v11 PNG와 같은 크기로. 한글 30(15pt×0.9, 1pt=160/72), 수식 약 33.3(분수는 기존 비율 유지), 줄 높이 1.2. 한 줄 카드는 PNG 한 줄 카드와 같은 높이(61+위아래 7), 둘째 줄부터 42씩. 왼쪽 들여쓰기 16은 이미지와 같게. 세트형 하위 카드 폴백도 같은 크기·최소 높이 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-22 | 시간 메뉴 시간표 본문과 칸 안 학생 목록의 세로 스크롤바를 숨김. 스크롤은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-22 | 채점 탭 정답책 레일 너비를 10% 확대. 248~280(화면의 20%) → 272.8~308(22%). 책 카드는 레일 안쪽(좌우 24)을 그대로 채워 200~232 → 224.8~260. 오른쪽 시트를 열어도 레일 너비는 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-23 | 하원 요약 창은 내용 높이만큼만 열린다. 화면보다 길면 목록만 스크롤되고 닫기·하원 버튼은 아래에 고정. 너비 680, 최대 높이 760은 그대로 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-21 | 홈 과제 현황 필터 줄: 최근 10회차 메뉴, 기간(달력, 고르면 악센트 테두리·지우기), 그 기간의 교재 메뉴(문제은행·내신 기출 포함), 완료순/교재순 칩(`YggDialogFilterChip` 36). 메뉴는 `fieldBg`·반경 12·테두리, 고른 항목은 `kDlgAccent` 16% 배경. 새 색 없음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-21 | 홈 과제 현황 기간 달력: 전체 페이지 대신 가운데 창(최대 420×600, 반경 28, 배경 `dlg.bg`)으로 띄운다. 달력 모양은 그대로 | 사용자 요청 |
| 2026-10-22 | 홈 과제 현황 위에 기존 OutlinedButton 스타일의 `이전 알림장 보기`를 추가. 저장된 하원 회차를 날짜·수업명 카드로 열고 알림장 PDF를 다시 렌더링한다. 기존 다이얼로그 색·반경·간격만 사용 | 사용자(바로 구현 요청) |
| 2026-10-22 | 알림장 학습 기록 아래 흰 타일을 2x2로. 윗줄 `완료한 숙제` · `숙제로 푼 문항`(푼 수 / 나간 수), 아랫줄 `완료한 과제` · `문항 당 진행속도`. 타일 높이 39·간격 6·반경 9 그대로, 카드 높이 변화 없음 | 사용자(바로 구현 요청) |
| 2026-10-27 | 알림장 학습 기록 큰 숫자를 세 줄로. 둘째 줄 `수정한 문제`(분모 없는 문항 수) · `수정률`, 셋째 줄 `평균 수정 횟수` · `최대 수정 횟수`. 숫자 아래 간격 24→18로 줄여 카드 높이는 그대로. 예전 알림장 확정본은 두 줄 배치를 유지 | 사용자(바로 구현 요청) |
| 2026-10-28 | 이전 알림장은 과제 현황을 닫고 목록을 연 뒤, 항목을 누르면 종이 알림장과 같은 흰 화면으로 연다. 종이에서 `외 N개`로 잘리는 목록은 그 글자를 눌러 펼치고 `접기`로 되돌린다. 색·글자 크기는 종이 알림장과 같음 | 사용자(바로 구현 요청) |
| 2026-10-20 | 새 교재 비교(`concept-library.md` §4.3 3단계, `concept_draft_review_dialog.dart`·`concept_draft_list_dialog.dart`): 검토 카드 "기존 개념과" 드롭다운에 출처만 연결·대표 서술 수정안·보류를 더함(셋 다 유형·폴더·붙일 개념 줄을 숨김). 출처만 연결은 "이을 서술" 드롭다운(13 `kThinkSub` 라벨). 기존 개념을 고른 관계 아래 `"…"과(와) 비교` `TextButton.icon`(`compare_arrows` 16 `kThinkLink`), 비교 칸(`kThinkBg` 반경 8 `kThinkBorder` 테두리, 이름 14 w700·폴더 `ConceptHint`·"출처 N줄 · 책" `ThinkBadge` `kThinkSub`·"수정안 있음" `kThinkAccent`, 소제목 12 w700 `kThinkSub` + `LatexTextRenderer` 13, 수정안 막힘 `ThinkNotice` `kThinkError` `block`, 끝에 "비교만 보여 줍니다" 안내). 아래 단추 줄에 "기존 개념과 비교 제안"(`compare_arrows` 16 outline). 카드 안 "AI 비교 제안" 상자(`kThinkAccent` 8% 바탕·40% 테두리, 반경 8, `auto_awesome_outlined` 16, 반영·무시). 개념 초안 목록 위 "보류한 항목" 칩, 보류 목록은 초안 기록별 상자(`kThinkPanel` 반경 8, 단원 14 w700 + 책·학년 12 `kThinkSub`, "N개 다시 검토" `thinkOutlineButton` `replay` 16), 항목 줄(이름 13 w600·글 두 줄 12 `kThinkSub`·버리기 `TextButton`), 버리기 창(420, 이유 500자, 버리기 `kThinkError`). 새 색 없음 | 사용자(여러 교재 설명 통합 3단계: 보류는 기록으로 남김, 수정안 있으면 막기, AI 비교 제안 이번에) |
| 2026-10-23 | 매니저 개념 탭 왼쪽 칸을 정리 기준 → 교육과정 흐름(기준 과정 탐색도, `course-map.md`, `course_map_pane.dart`)으로. 정리 기준은 툴바 "정리 기준" `OutlinedButton.icon`(`rule_folder_outlined`, 다른 툴바 버튼과 같은 모양)이 여는 창(투명 `Dialog` + 기존 기준 상세, 최대 1080×760, 머리에 닫기 `close` 18). 흐름 칸 머리: `timeline` + "기준 초안" `ThinkBadge`(`kThinkLink`, 설명 툴팁) + "저장 안 됨 N"(`kThinkError`). 과정 칩 32 높이·반경 16(고르면 `kThinkAccent` 16% 바탕·50% 테두리, 저장 안 한 편집 점 6 `kThinkError`). 목록 행 36, 왼쪽 레일 56(세로선 2 `kThinkBorder`, 맨 아래 단원 채운 점 `kThinkAccent` + 단계 숫자 12 w700 `kThinkSub`, 위 단원 빈 점 + 범위 11 `kThinkHint`), 깊이 들여쓰기 16, 번호 12 w800 `kThinkHint`, 이름 대 14 w700·중 14 w600·소 13 `kThinkSub`, 배지 새 단원(`kThinkAccent`)·자리 바뀜·이름 바뀜(`kThinkLink`). 옆 칸 320(760 미만이면 아래, 3:2). 저장 줄: 상태(저장하는 중 / 저장 안 한 변경 N곳 · 저장하면 단원 N개 보관 / 저장됨 · vN) + 되돌리기 + `thinkPrimaryButton` 저장, 실패는 `ThinkNotice` `kThinkError`. 옮기기 창 520(막힌 자리 40% + 이유 툴팁). 좁은 화면 칸 전환 "교육과정 흐름·개념 라이브러리·Think 대화". 문항로드맵 메뉴는 같은 칸을 크게. 저장 안 한 과정 편집이 있을 때 창 닫기·로그아웃은 `confirmThink`("저장하지 않은 과정 편집", 과정 이름, "버리고 계속" `kThinkError`). 새 색 없음 | 사용자(Preview 생략 선택, 창 닫기 확인 추가 선택) |
| 2026-10-23 | 개념 배치·Think 과정 카드(`course-map.md` §6·§7). 흐름 행 이름 뒤 놓인 개념 수(`menu_book_outlined` 12 + 11 w700 `kThinkHint`, 툴팁). 옆 칸 "이 단원의 개념 (N)" `ConceptSectionTitle` + "개념 넣기" compact `TextButton.icon`(`kThinkAccent`), 배치 줄(`kThinkBg` 반경 8 `kThinkBorder` 테두리, 기존 `ConceptTypeGlyph` + 이름 13 w600 두 줄, "Think 배치" `ThinkBadge` `kThinkLink`(툴팁 근거), "출처 N개" 11 `kThinkHint`, 위로·아래로 32×32, 더보기 메뉴 옮기기·빼기 `kThinkError`), 못 읽으면 `ThinkNotice`(준비 전 `kThinkBlue`·오류 `kThinkError`) + "다시 읽기". 개념 넣기 창(520, 찾기 칸, 줄 = `check_box`/`check_box_outline_blank` 20 + 이름, 이미 있음 40% + `ThinkBadge`, "넣기 (n)" `thinkPrimaryButton`), 배치 옮기기 창(520, 지금 위치 배지, 막힌 단원 40% + 툴팁). 개념 상세 등장 위치 줄의 배치는 `timeline` 아이콘 + "기준 단원" `ThinkBadge`(`kThinkAccent`)·"Think 배치"(`kThinkLink`). Think 카드(기존 `_CardFrame`, 배치 `account_tree_outlined`·개념 `edit_note`·과정 `timeline`, "승인 대기" `kThinkLink`): 항목 상자(반경 8, `kThinkBorder`/막힘 `kThinkError` 60%, 뺀 항목 50% 투명, 체크 20, 번호 12 w800 `kThinkHint`, 할 일 배지 넣기·만들기 `kThinkAccent`·옮기기·고치기 `kThinkLink`·빼기·지우기 `kThinkError`·순서 `kThinkSub`, 근거 "교재 출처" `kThinkSuccess`·"출처 없이 판단" `kThinkAccent`, 줄 12 `kThinkSub`), "단원 바꾸기" compact `TextButton.icon`(`edit_location_alt_outlined`)·"제안대로", 단원 고르기 창(520×440, 찾기 칸, 깊이 16 들여쓰기, "Think 제안"·"고름" 배지), 같은 이름·막힌 지우기·빠지는 배치는 `ThinkNotice`, 본문은 접어 `LatexTextRenderer` 12, "고른 것 승인 (n)" `thinkPrimaryButton`·모두 고르기/빼기·거절, 승인 뒤 `_ClosedLine` + 못 한 항목 12 `kThinkError`. 새 색 없음 | 사용자(Preview 생략 선택) |
| 2026-10-23 | 개념 지우기 보호(`concept-library.md` §4.4). 매니저 개념 트리의 개념 삭제는 먼저 붙은 것을 확인하고, 붙은 것이 있으면 기존 삭제 확인 창과 같은 `AlertDialog`(`0xFF2A2A2A`, 제목 흰색, 본문 `white70`)로 "삭제할 수 없음" + "붙은 자료: 출처 2 · 유형 연결 1" + 안내, "닫기"만. 폴더 삭제 확인 문구를 "폴더 "이름"와 하위 폴더를 삭제합니다. 안에 개념이 있으면 삭제하지 않습니다."로(예전 문구의 `\n`이 글자로 보이던 것도 없어짐). Think 개념 카드의 막힌 지우기 안내 문구를 "…삭제 보류"로. 모양·색 변화 없음 | — (기존 창 재사용, Preview 생략) |
| 2026-10-23 | Think 개념 검토 기록 카드(`concept-library.md` §4.5, `think_course_map_cards.dart`): 기존 과정 카드 틀·항목 상자 그대로, 아이콘 `fact_check_outlined`. 머리 아래 결과별 수 12 `kThinkSub`. 항목 머리 = 범위 `ThinkBadge`(`kThinkLink`) + 이름 13 w700 + 결과 `ThinkBadge`(문제 있음·병합 필요(삭제 보류) `kThinkError`, 비교 더 필요 `kThinkAccent`, 확인 못 함 `kThinkHint`, 문제 못 찾음 `kThinkSub` — "검증됨"·성공색 없음). 줄 12: 유형·폴더 `kThinkHint`, 확인한 것·찾은 것·근거·더 할 일 `kThinkText`(160자 넘으면 앞 120자 + "… 전체 보기" 접기, `LatexTextRenderer`), 확인 못 한 것·더 비교할 개념 `kThinkAccent`, 병합 안내 `kThinkError`, 앞선 기록·다른 대기 카드 `kThinkHint`. 승인 안내 `ThinkNotice`. 새 색 없음 | — (기존 카드 재사용, Preview 생략) |
| 2026-10-24 | 이전 채점 버튼은 홈 채점 페이지에서만 표시. 왼쪽 메뉴로 다른 화면으로 나가면 바로 숨김. 모양·색 변화 없음 | 사용자(바로 적용 요청) |
| 2026-10-23 | 개념 관계 유형(`concept-library.md` §4.6). 개념 상세 관계 줄: 유형 아이콘 14 `kThinkLink`(종류 `category_outlined`·구성 `extension_outlined`·유도 `functions`·학습 의존 `school_outlined`·확장 `open_in_full`·특수한 경우 `filter_center_focus`) + 문장 12 `kThinkSub`(맥락 포함) + "근거: …" 12 `kThinkHint`(3줄) + "유형 · 정한 길/결정 기록 없음" 11 `kThinkHint` + "다시 검토 필요" `ThinkBadge` `kThinkAccent`·"Think 카드 승인 대기 N" `kThinkLink`, 고치기 `edit_outlined`·빼기 `close` 14. 아래 "관계 이력 N건" 12 w700 `kThinkSub` + 최근 5줄 12 `kThinkHint`, 승인 대기 넣기 `ConceptHint`. 관계 창(560, 기존 판단 창 모양): A·B 14 w700, 다시 검토 `ThinkNotice` `kThinkAccent` `sync_problem`, 소제목 13 w800 `kThinkSub`, 유형 `ThinkToggleChip` 6개(툴팁에 뜻), 판단만 기록 2개(더하기만), 방향 `"A" → "B"` 칩 2개(18자 넘으면 줄임, 툴팁에 문장), 뜻·학습 의존 주의 `ConceptHint`, 맥락(필수/선택)·근거·메모 칸(`thinkInputDecoration` dense), "기록할 관계" `ThinkNotice` `kThinkLink`. Think 관계 카드: 기존 항목 카드, `hub_outlined`, 할 일 배지 넣기 `kThinkAccent`·바꾸기 `kThinkLink`·빼기 `kThinkError` + 유형 `kThinkSub` + `"A" → "B"` 13 w700, A·B 이름·폴더·id 12 `kThinkHint`, 지금 12 `kThinkSub`·바꾼 뒤·넣을·뺄 관계 12 `kThinkText`, 불확실한 점 `kThinkAccent`, 열린 같은 개념 검토 `ThinkNotice` `kThinkAccent` `flag_outlined`. 새 색 없음 | 사용자(3단계 앱=직접 고치기 선택, Preview 생략) |
| 2026-10-24 | 학습 메뉴 커리큘럼·문제은행 제목을 홈 수업 현황과 같은 공용 페이지 타이틀로. 왼쪽 정렬, 위 여백 `previewAcademyTopInset - 12`, 줄 높이 48, 글자 `previewAcademyMainTitleStyle`. 문제은행 왼쪽 범위 패널은 제목 줄 아래 12부터. 아이콘은 아직 없음 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-10-26 | 객관식·주관식·서술형·총 집계(`QuestionModeCountBar`)를 문제은행에서 오른쪽 도구 왼쪽으로. 자료 메뉴에서 교재를 연 화면 제목 오른쪽에도 같은 막대. 글자·간격·색은 문제은행과 같음. 가능 수가 더 크면 `현재 (가능)` | 사용자(바로 적용 요청) |
| 2026-10-26 | 학습 메뉴 페이지 제목 아이콘만 48→43.2(10%). 커리큘럼 Mind Map, 문제은행 Quiz. 제목 줄 높이 48·간격 20·하단 탭 크기는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-26 | 하단 탭 아이콘만 축소. 시간 메뉴 수업·일정 32→30.4(5%). 학습 메뉴 커리큘럼 32→28.8(10%), 문제은행 32→30.4(5%). 페이지 제목 아이콘은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-26 | 학습 메뉴 페이지 타이틀 아이콘. 커리큘럼은 Icons8 Mind Map, 문제은행은 Quiz. 제목은 홈과 같이 선 48·간격 20·색 `title`. 하단 탭은 32, 평소 선(1763·56576)·선택 채움(8319·25211) | 사용자(4·7번 선택) |
| 2026-10-27 | 하원 요약 창을 공용 하단 다이얼로그에 맞춤. 화면 아래(좌우 28, 아래 18), 뒤 막 18%, 제목 20, 본문 좌우 22·위아래 24, 큰 글씨 18·중간 14·목록 이름 16·설명 13, 카드 반경 18·안쪽 좌우 14. 취소·하원은 왼쪽·오른쪽 그대로. 내용이 길면 목록만 스크롤. 너비 상한 680→616, 높이 상한 760→화면 72%와 640 중 작은 값 | 사용자(바로 적용 요청) |
| 2026-10-27 | 홈 과제 현황 창을 공용 하단 다이얼로그에 맞춤. 화면 아래, 뒤 막 18%, 제목 20, 본문 좌우 22·위아래 24, 카드 반경 18·안쪽 좌우 14·위아래 12, 목록 간격 10. 필터·두 칸 목록·표시 항목·이전 알림장·추가 검사는 그대로. 너비는 화면-48과 1080 중 작은 값. 높이 상한은 화면 72%와 640 중 작은 값 | 사용자(바로 적용 요청) |
| 2026-10-27 | 채점 페이지 "보이는 숙제 안 함" 창을 공용 하단 다이얼로그에 맞춤. 화면 아래(좌우 28, 아래 18), 뒤 막 18%, 제목 20, 본문 큰 글씨 18·중간 글씨 14. 취소·안 함 처리는 왼쪽·오른쪽, 높이 52·최소 너비 120 그대로. 너비 상한 470→616, 고정 높이 248은 내용 높이로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 채점 페이지 숙제 정리 창 제목을 "숙제 정리"로, 확인 버튼을 "정리"로. 오른쪽 위 도구 툴팁도 "숙제 정리". 창 모양·버튼 크기·처리 동작은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 홈 과제 현황 창 높이를 접힌 카드 약 5장이 보이도록 780까지(화면보다 커지지 않음). 두 목록 스크롤바는 숨김. 스크롤·너비·표시 항목은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 숙제 검사 대상 창의 제목·큰/중간/작은 글씨·선택 목록·여백을 공용 하단 다이얼로그(`bottom_dialog.dart`, §5.3)로 꺼냄. 숙제 검사 창 껍질도 같은 틀. 보이는 크기·색·간격은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 학생 메뉴 오른쪽 학생 상세를 홈·설정·자료와 같은 묶음 카드로. 반경 28, 칸 안쪽 좌우 24·위아래 16, 섹션 간격 16, 제목은 라벨 16·값은 값 글자. 아이콘은 Icons8 iOS Outlined. 출석·납부·그룹·보강·잠김 색과 표시 항목·동작은 그대로. 목록 스크롤바는 숨김. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-10-27 | 학생 상세 하단의 수정·휴원·퇴원을 빼고, 학생 메뉴 추가 버튼 오른쪽에 모듬 버튼을 둠. 누르면 같은 세 동작이 위로 펼쳐짐. 학생이 없으면 버튼은 숨김. 추가·검색은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 학생 메뉴 추가 옆 버튼에서 "모듬" 글자를 뺌. 학생 상세 안 버튼 높이를 정답 리스트 확인 버튼과 같은 52로. 채움 없는 버튼은 라이트에서 흰 바탕, 다크에서는 지금처럼 투명 | 사용자(바로 적용 요청) |
| 2026-10-27 | 학생·시간 메뉴 하단 유리 막대를 탭바처럼 메인 화면이 하나만 들고(`corner_action_bar.dart`), 메뉴는 안쪽 버튼과 너비만 넘김. 학생↔시간 전환 때 막대는 남고 너비는 340ms로 바뀌며 안쪽 버튼은 180ms로 나타남. 막대·버튼 모양·크기·색은 그대로. 홈 완료 버튼은 손대지 않음 | 사용자(바로 적용 요청) |
| 2026-10-27 | 같은 하단 유리 막대에 학습 문제은행(전체·미리보기·추가·장바구니)과 자료 교재 탐색의 오른쪽 막대를 올림. 막대가 없는 메뉴로 나가면 껍질을 지우지 않고 180ms로 숨김. 교재 탐색 오른쪽 막대의 화면 오른쪽 거리(12+24)와 버튼 구성은 그대로. 왼쪽 모드 막대와 홈 완료 버튼은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 학생 메뉴에서 그룹 줄 아래 빈칸 25→24. 그 아래 상세 여백 24와 합쳐 프로필 사진 상단까지 48. 학생 현황 박스 하단에서 초등 제목 상단까지도 48. 그룹 줄이 5만큼 아래에 있던 것을 학생 현황 박스와 맞춰, 사진과 초등 아이콘 상단이 같은 높이 | 사용자(바로 적용 요청) |
| 2026-10-27 | 커리큘럼 페이지 제목 아이콘 아래 끝에서 다음 내용까지 16(홈 수업 현황과 같음). 아이콘 43.2→41.04(5%). 제목 줄 높이 48·글자·간격 20은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 홈 수업 현황 글자 아래에서 학생 프로필 사진 위쪽까지 49.1→48. 커리큘럼 글자 아래에서 행동 제목 위쪽까지도 48. 제목 줄·아이콘·카드 안 27.5·행동 제목 위 2는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 커리큘럼 페이지 제목 줄 높이를 48→56. 홈 수업 현황 제목과 같은 Y. 글자 아래에서 행동 제목 위쪽 48은 유지 | 사용자(바로 적용 요청) |
| 2026-10-27 | 커리큘럼 페이지 제목 아이콘 41.04→38.99(5%). 제목 글자 Y와 행동 제목까지 48은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 문제은행 페이지 제목 줄을 커리큘럼과 같이 56, 아이콘 38.99. 아이콘은 Icons8 Cloud Storage(180, iOS Outlined). 왼쪽 범위 패널은 제목 줄 아래 12. 하단 탭 퀴즈 아이콘은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-27 | 문제은행 문항 카드 목록 위 여백 0→16. 전체·장바구니·유형 묶음 목록 모두. 제목은 그대로 위에 겹침 | 사용자(바로 적용 요청) |
| 2026-10-27 | 문제은행 사설 교재 목록 위 여백도 16. 계정 창을 공용 하단 다이얼로그로. 화면 아래, 뒤 막 18%, 제목 20, 프로필·학원명·연락처는 카드. PIN 설정은 왼쪽, 로그아웃은 오른쪽. 사진·프로필 전환·PIN·로그아웃 동작은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 계정 창 프로필 카드 누름 하이라이트를 카드 전체로. 사진만 누르면 프로필 이미지 창. PIN 설정·PIN 입력·프로필 전환·그 안의 확인 창과 프로필 이미지 창을 같은 하단 다이얼로그로. 동작은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 학습 탭의 문제은행 아이콘을 페이지 제목과 같은 Icons8 Cloud Storage로. 보통은 iOS Outlined(180), 선택 시 iOS Filled(9948). 크기 32×0.95는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 문제은행 문항·사설 교재 목록 로딩을 공용 `YggLoadingIndicator`로. 사설 교재는 카드 최소 240으로 들어가는 만큼 칸을 잡고 남는 너비까지 늘림. 목록 스크롤바는 숨김. 사설 교재일 때 설정은 펼친 상태가 기본이고, 세부 과정 아래 교재 검색 | 사용자(바로 적용 요청) |
| 2026-10-28 | 학생 상세의 최근 활동 "상세" 알약에서 테두리를 뺌. 채움·글자·아이콘·높이는 그대로. 다른 알약 버튼은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 계정 창과 프로필 전환 창을 화면 가운데로. 프로필 전환을 열면 계정 창은 닫힌다. 다른 하단 창은 아래에 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 보강 등록의 수업 일정 선택 창을 공용 하단 다이얼로그로. 결석·예정 구분은 그대로 두고, 표 대신 수업명 카드(날짜·시간·회차). 고르면 같은 수업이 선택되고, 목록 스크롤바는 숨김 | 사용자(바로 적용 요청) |
| 2026-10-28 | 수업 일정 선택 창을 너비 1040(화면보다 넓히지 않음)으로 하고 결석·예정을 두 칸으로. 닫기는 공용 닫기 버튼(120×52). 위에 기간 필터, 기본은 오늘 기준 앞뒤 1달. 1주·3달·전체도 고를 수 있음 | 사용자(바로 적용 요청) |
| 2026-10-28 | 보강 시간 선택 창을 공용 하단 다이얼로그로. 너비 1076, 높이 상한 980(화면보다 커지지 않음). 닫기는 공용 닫기 버튼. 안의 시간표·주차 헤더·칸을 고르는 동작은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 매니저 앱 창 배경과 각 메뉴 페이지 배경을 학습 앱과 같은 검정(`#000000`)으로. 왼쪽 메뉴는 아이콘+이름 줄을 유지하고, 배경은 창과 같게, 고른 항목은 학습 앱과 같은 회색 알약(`#383838` 60%). 메뉴 안 카드·입력 칸은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 학습 앱 업데이트 알림을 하단 다이얼로그와 같은 글래스 창으로. 새 버전은 제목·본문·나중에/업데이트(공용 닫기·확인). 받는 중·준비 완료는 같은 창에 공용 로딩과 초록 진행 막대. 짧은 안내는 상단 글래스 스낵바. 창은 화면 위에 두고, 파란 카드는 뺌 | 사용자(바로 적용 요청) |
| 2026-10-28 | 이전 알림장 화면 글자·여백을 홈 메뉴 본문(16)에 맞춰 1.6배. 종이 배치는 그대로. 라이트는 종이색, 다크는 앱 배경 검정·카드 `#1C1C1E`·글자 흰색·강조 `#33A373` | 사용자(바로 적용 요청) |
| 2026-10-28 | 이전 알림장 화면에서 학생 이름을 뺀 글자를 공용 하단 다이얼로그 큰 18·중간 14·작은 13(작은 글씨 줄높이 1.25)으로. 화면 너비 30% 넓힘. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 이전 알림장 화면의 학습 리포트·학원명을 공용 페이지 제목(32, Pretendard, w700, 줄높이 1.15)으로. 그 아래 여백 16. 목록 줄 사이는 하단 다이얼로그의 이름·설명 간격 3, 중간 글씨 줄높이도 1.25. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 자료 탭 문항 카드 목록의 원형 뒤로가기를 공용 `SharedBackButton`(56, 화살표 24, 솔리드 캡슐 색)으로 지정. 이전 알림장 화면도 같은 버튼. 다른 뒤로가기는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 이전 알림장 화면의 뒤로가기·학습 리포트·학원명을 공용 페이지 제목 줄로. 위에서 12, 높이 56, 글자는 줄 가운데, 왼쪽 24. 제목 글자 아래 16. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 이전 알림장 화면 제목 줄에서 학원명과 로고를 뺌. 제목은 학습 리포트만 | 사용자(바로 적용 요청) |
| 2026-10-28 | 이전 알림장 화면 글자. 학생 이름 32, 큰 글씨 20(줄높이 1.2), 작은 글씨 16(줄높이 1.25). 리스트 제목 굵기 800, 내용 600. 줄 사이 3→4, 목록 사이도 키움. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 앱 이전 알림장의 숙제 검사 내역에서 표정 그림을 뺌. 평가 문구와 비율은 그대로. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 앱 이전 알림장의 제목·목록 수식을 학습 화면과 같이 2차원으로 그림. 수식 없는 글자는 그대로. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 앱 이전 알림장에서 수식이 있는 줄만 수식 높이만큼 늘림. 한글 줄높이 1.2·1.25는 그대로. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 학습 리포트 화면만 학습 내역을 수업 요약 아래로, 숙제·행동 리스트를 맨 아래로. 오늘 완료한 과제·수업은 요약을 먼저 보이고 "상세내역 표시"로 아래를 펼침. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 학습 리포트의 오늘 완료한 과제·수업은 그룹 과제마다 "상세내역 표시"로 따로 펼침. 두 칸 높이는 더 큰 쪽에 맞춤. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 매니저 왼쪽 메뉴 너비를 260에서 220으로. 메뉴 아이콘을 Icons8 iOS 윤곽으로 바꿈(개념 전구 75, 연산 계산기 11645, 스킬 메달 1136, 문항로드맵 여정 24609, 문제은행 구름 보관함 180, 성향조사 설문 4194, 교재 펼친 책 37917, Think 말풍선 118377, 설정 톱니 364, 로그아웃 2445). 크기 24, 고른 항목은 흰색 | 사용자(바로 적용 요청) |
| 2026-10-26 | 숙제 검사 대상 창의 선택 카드 누름 하이라이트가 글자 높이만 덮던 것을 카드 전체(반경 18, 안쪽 여백 포함)로. 색·글자는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-26 | 채점 페이지 "보이는 숙제 안 함" 창을 화면 하단에 붙임(좌우 24, 아래 18, 너비 470, 아래에서 올라옴). 늘어나던 취소·안 함 처리 대신 오른쪽 정답 시트와 같은 공용 닫기·확인(높이 52, 최소 너비 120) | 사용자(바로 적용 요청) |
| 2026-10-28 | 채점 페이지 이전 채점을 완료 버튼 옆에서 빼, 위쪽 숙제 정리와 같은 솔리드 캡슐에 왼쪽으로 둠. 아이콘·동작은 그대로. 완료 버튼은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-24 | 교육과정 흐름 배치 결과 보기(`course-map.md` §6.2·§6.3). 흐름 목록: 놓인 개념 수(`menu_book_outlined` 12 + 11 w700)를 누르는 단추로(안쪽 4, 펼치면 `kThinkAccent`), 맨 아래 단원은 접기 화살표 자리에 같은 화살표(18 `kThinkSub`). 단원 아래 개념 줄 32 높이: 레일은 세로선만(점 없음), 단원 번호 자리부터 기존 `ConceptTypeGlyph` + 이름 13 w600 `kThinkText` + "Think" `ThinkBadge` `kThinkLink`(툴팁 근거) + `open_in_new` 14 `kThinkHint`. 목록 위 "개념 펼치기/접기" compact `TextButton` `kThinkSub`. 대·중단원 이름 뒤 "개념 N · 소단원 a/b" 11 w700 `kThinkHint`(폭 420 미만이면 `menu_book_outlined` 12 + "N · a/b", 툴팁), 목록 폭 420 미만이면 안내 아래 줄에 단추를 오른쪽 정렬. 흐름 칸 머리에 `history` 18 `kThinkSub` "최근 변경 기록". 최근 변경 창(720×680, 교재 순서 창과 같은 틀): 머리 `history` 20 `kThinkAccent` + 18 w800 + 다시 읽기·닫기, 설명 12 `kThinkSub`, `ThinkToggleChip` "배치"(`timeline`)·"본문·서술"(`edit_note`), 날짜 머리 13 w800 `kThinkSub`, 줄 상자(`kThinkPanel` 반경 8 `kThinkBorder`, 안쪽 12·10): 시각 12 w700 `kThinkHint`(폭 44) + 할 일 `ThinkBadge`(놓음 `kThinkAccent`·옮김 `kThinkLink`·뺌 `kThinkError`·이름/본문 고침 `kThinkBlue`·서술 확정 `kThinkSuccess`) + 누가(Think 카드·Think 수정안 확정 `kThinkLink`, 직접·수정안 확정 `kThinkSub`) + "기록 시작 전" `kThinkHint` + 개념 이름 14 w700 + 경로 12 `kThinkSub` + 근거·메모 12 `kThinkHint`, 끝에 "더 보기" `thinkOutlineButton`(`expand_more` 16). 새 색 없음 | 사용자(트리 안 펼치기·대/중단원 합계·최근 변경은 따로 창, Preview 생략) |
| 2026-10-28 | 자료 메뉴 하단 탭(교재·시험·기타)에 홈 탭과 같은 아이콘을 넣음. 평소 iOS 윤곽, 고르면 iOS 채움, 크기 32. 교재는 닫힌 책(42763/41414), 시험은 시험지 더미, 기타는 문서(1395/2957). 글자·막대는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 교재 범위 선택에 들어오면 인쇄 필터·전체 버튼을 바로 표시. 문항 통계는 화면 아래 가운데, 높이 56으로 미리보기 버튼 막대와 같음. 글자·색은 그대로. 문제은행 집계 위치는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-28 | 교재 범위 선택의 문항 통계를 미리보기 버튼 막대와 같은 유리·글자로. 노란 밑줄은 뺌. 아래 문항·원본 탭을 빼고, 필터 오른쪽에 세로 점 세 개(Icons8 Menu Vertical 21618)로 번호 보기·문항 보기·원본 보기를 고름. 고른 항목은 초록 체크. 문항 보기 화면은 아직 없음. 문제은행 집계 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 공용 드롭다운 제목 왼쪽 여백을 18에서 22로. 오른쪽 12·위아래 12와 본문 좌우 18은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 교재 범위 선택 보기 메뉴의 마지막 항목 아래 여백을 10에서 16으로. 항목 줄의 위아래 10은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 교재 범위 선택 보기 메뉴의 첫 항목 위 여백을 10에서 16으로. 항목 줄의 위아래 10은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 교재 범위 선택 보기 메뉴에서 체크와 이름 사이를 8로. 체크는 16에서 20으로 키우고 3 내림. 다른 드롭다운 체크는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-29 | 교재 범위 선택의 문항 보기는 번호 카드 대신 문제은행과 같은 문항 카드를 보여 줌. 카드는 새로 만들지 않고 `ProblemBankQuestionCard`를 그대로 씀. 썸네일도 문제은행과 같은 서버 미리보기 | 사용자(바로 적용 요청) |
| 2026-10-29 | 학습 리포트 화면 스크롤바를 숨김. 알림장 종이는 맨 위에서 제목 글자 아래 16을 유지하고, 스크롤하면 제목 밑으로 지나감. 제목과 같은 줄 오른쪽에 공용 버튼 모음. 이전 알림장 창을 여는 버튼은 Icons8 Activity History(58761) | 사용자(바로 적용 요청) |
| 2026-10-29 | 설정 하단 탭(학원·선생님·일반)에 홈 탭과 같은 아이콘을 넣음. 평소 iOS 윤곽, 고르면 iOS 채움, 크기 32. 학원은 대학 건물(2341/9496), 선생님은 칠판 앞 사람(18879/18899), 일반은 공구(11151/11219). 글자·막대는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 자료 메뉴 폴더 트리 박스 하단 바깥 여백을 12에서 24로. 공용 탭바 하단과 같음. 좌우·위 12는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 시험 탭 접힌 최상위 폴더 줄 높이를 52로. 줄 아래 구분선 1은 그대로. 펼친 하위 폴더 줄은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 시험 탭 접힌 최상위 폴더 줄 높이를 52에서 56으로. 구분선과 하위 폴더 줄은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 시험 카드를 누르면 서버 PDF 미리보기 대신 교재와 같은 번호 보기·문항 보기로 들어감. 원본 보기는 없음. 왼쪽은 시험 문항 전체, 카드 안내는 "탭하여 번호·문항 보기" | 사용자(바로 적용 요청) |
| 2026-10-30 | 시험 카드 안 글자 왼쪽 여백을 14에서 20으로. 위 16, 오른쪽·아래 14는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 시험 카드 안 글자 왼쪽 여백을 20에서 16으로. 위 16, 오른쪽·아래 14는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 학생 상세의 최근 활동 "상세"에서 알약 박스(채움·테두리)를 뺌. 아이콘·글자·동작은 그대로. 다른 알약 버튼은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 매니저 문제은행 업로드 탭에 "모의고사 페이지 검수". 헤더 클릭 순서 내신 → 시중교재 → 모의고사. 화면 틀은 내신 기출 검수와 같다: 왼쪽 380 = 헤더(업로드 버튼) + `mock_exam/mock_exam_quick_switch_panel.dart`(내신 목록과 같은 모양, 학년 → 연도 → 회차 → 공통/선택과목 문서, 문서 칩 확정·추출중·작업중·실패, 누락 N `#E3B341`, 회차 줄 다시 추출 메뉴) + 분류 패널, 오른쪽 = 기존 문항 표·카드. 업로드 창(최대 920×780)은 내신 일괄 등록 창과 같은 틀. 기존 문제은행 팔레트만 사용 | 사용자(내신·교재와 같은 카드 사용) |
| 2026-10-30 | 학습앱 자료 → 시험 탭 "고N 모의고사" 폴더에 모의고사 카드. 시험 카드 틀을 `ExamPaperCard`(line1·line2·footer)로 빼서 내신 프리셋 카드와 함께 씀(1줄 `{yy} {m}월 {기관}`, 2줄 선택과목(고1·2는 비움), footer "탭하여 번호·문항·원본 보기"). 열면 교재 탐색기와 같은 번호 카드 → 문항 카드/원본 전환. 새 색 토큰 없음 | 사용자(시험 카드와 같은 방식) |
| 2026-11-04 | 모의고사 카드 안내를 내신과 같은 "탭하여 번호·문항 보기"로. 추출이 끝난 시험만 내신처럼 번호·문항 보기로 열리고, 추출 전 시험은 같은 카드만 보인다. 원본 보기는 없다. 새 색 토큰 없음 | 사용자(바로 적용 요청) |
| 2026-11-04 | 학습앱 시험 탭 "고N 모의고사" 아래에 시험이 있는 달만 `N월` 폴더. 학년 폴더는 그 학년 카드 전체, 월 폴더는 그달 카드. 폴더 줄 높이와 글자는 기존 시험 트리와 같다. 새 색 토큰 없음 | 사용자(바로 적용 요청) |
| 2026-10-30 | 채점 과제카드에서 학생 이름과 경과·숙제 배지가 한 줄에 다 들어가지 않으면 배지를 다음 줄 왼쪽으로 내림. 이름은 첫 줄 전체를 씀. 한 줄에 들어가면 배지는 오른쪽 끝 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 학습 리포트의 오늘 완료한 과제는 그룹 한 줄로 두고, 펼치면 하위 과제마다 진행·검사 횟수·출제 횟수를 표시. 이전에 저장된 알림장은 하위 목록이 없어 기존 누적 요약을 유지. 종이 알림장 PDF는 그대로 | 사용자(바로 적용 요청) |
| 2026-10-30 | 학생 메뉴 알림 동의 창에 알림장 체크를 추가. 등하원 알림·지각과 같은 체크. 창 너비 640에서 760. 기본은 끄고, 감나단만 켜 둠 | 사용자(바로 적용 요청) |
| 2026-10-30 | 학부모 알림장 링크 페이지. 폰 너비, 배경 `#F6F4EF`, 카드 흰색, 글자 `#1C1C1E`, 강조 `#1F7A63`. 제목은 학생 이름, 아래는 저장된 수업 요약·완료 과제·수업·숙제 검사·다음 숙제·행동. 새 앱 색 없음 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크. 수업 요약(도넛·Flow·특이 사항)과 학습 기록은 접지 않고 전부 표시. 아래 다섯 칸은 숙제 검사 내역, 다음 숙제, 오늘 완료한 과제, 수업 내용, 행동리스트 순으로 접혀 있고 헤더에 요약만 보인다. 한 칸만 열리며 다른 칸을 열면 이전 칸은 접힌다. 완료 과제·수업의 상세내역 표시는 학습 알림장과 같다. 펼침 340ms. 색은 기존 링크 페이지 그대로 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크를 종이 알림장과 같은 색 배치로. 배경 `#FFFFFF`, 칸 `#F3F3F6`, 칸 안 항목 `#FFFFFF`, 글자 `#1D1D1F`, 보조 `#636369`, 강조 `#1CA058`. 이름 아래에는 날짜·수업만 두고 등하원 시간은 아래 시간 칸에만. 학원명·이름 오른쪽 "이전 알림장" 버튼(같은 회색 칸, 12 모서리)으로 그 학생의 저장본 목록. 숙제 검사부터는 제목 아래 내용을 세로로 두고, 펼친 뒤 잘림이 없도록 함 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크. 스크롤바는 숨길 수 있는 브라우저에서만 숨김. 등원·하원·학습 시간·머문 시간은 회색 둥근 칸 네 개. 수업 요약 도넛 가운데는 "13분"과 "학습" 두 줄, 도넛을 키우고 오른쪽 목록은 좁힘. 도넛부터 학습 Flow 목록까지 줄 간격은 이전의 1.5배. 숙제 검사·다음 숙제·오늘 완료한 과제·수업 내용은 목록은 한 줄이고, 누르면 아래 상세 창 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크. 숙제 검사·다음 숙제·오늘 완료한 과제·수업 내용의 그룹 요약은 목록에 그대로 둔다. 하위 과제가 저장된 줄만 누르면 아래 창에 하위 과제만 보인다. 숙제 검사·다음 숙제 저장본에는 하위 과제가 없다 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크. 새로 저장하는 알림장은 숙제 검사·다음 숙제·오늘 완료한 과제·수업 내용의 하위 과제를 창에서 본다. 하위 과제명은 왼쪽, 페이지·문항 수와 진행 정보는 오른쪽. 이미 저장된 알림장은 당시 기록만 표시 | 사용자(바로 적용 요청) |
| 2026-10-31 | 알림장 수신에 동의한 학생은 하원 직후 하단 글래스 창에 학부모 링크를 표시. 제목 "알림장 링크", 본문은 학생 이름과 주소, 오른쪽 복사. 기존 하단 창 글자·여백·확인 버튼. 알림톡은 보내지 않음 | 사용자(바로 적용 요청) |
| 2026-10-31 | 스탠바이미 하원도 같은 알림장 링크 창. 모양은 그대로. 인쇄를 고르면 인쇄 뒤에 뜸 | 사용자(바로 적용 요청) |
| 2026-10-31 | 정현수학교습소 임시 홈페이지. 흰 배경, 로고, 학원명, 슬로건, 알림장 버튼 하나. 글자 `#1D1D1F`, 슬로건 `#6E6E73`, 버튼은 앱 확인 버튼과 같은 `#33A373` 알약. 앱 화면은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크. 목록을 펼칠 때 잘림과 누름 표시가 칸의 14 모서리를 따름. 직각 깜빡임은 없앰. 색·간격은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-31 | 하원 알림장 링크를 `https://mneme.co.kr/s?t=`로 고정. 홈페이지와 경로가 다름. 창 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학생 메뉴 오른쪽 상세 패널 아래 여백 24를 없앰. 패널이 화면 하단까지 이어짐. 위·좌우 24와 목록이 탭바 아래로 지나는 여백은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-31 | 첫 로그인 창을 계정 창과 같은 가운데 글래스 다이얼로그로 바꿈. 이메일·비밀번호 칸, Google 버튼, 안내 문구. 닫기는 헤더, 이메일 로그인은 하단 버튼 | 사용자(바로 적용 요청) |
| 2026-10-31 | 하원 알림장 링크를 `https://mneme.co.kr/s?t=`로 고정. 홈페이지와 경로가 다름. 창 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-10-31 | 학부모 알림장 링크. 수업 요약 도넛 위쪽과 오른쪽 목록 첫 줄 위쪽을 맞춤. 목록 사이 간격은 그대로. 행동리스트는 저장된 행동 항목만 보이고, 태도 문장은 빼서 없으면 "행동 없음" | 사용자(바로 적용 요청) |
| 2026-11-02 | 하원 직후 알림장 링크 창은 띄우지 않음. 하원 알림톡이 나가지 못했을 때만 같은 하단 창. 안내 문구는 "알림톡을 보내지 못했습니다. 이 주소로 알림장을 열 수 있습니다." | 사용자(바로 적용 요청) |
| 2026-11-02 | 홈페이지 알림장 버튼을 상담으로 바꿈. 상담 페이지는 같은 흰 배경·Pretendard·학원명 로고·`#33A373` 알약. 입력 칸은 `#F3F3F6`, 모서리 12. 학습앱 학생 메뉴에 학생과 성향 사이 상담 탭. 탭 아이콘은 기존처럼 Icons8 iOS 윤곽/채움(전화 78382/9730). 목록 칸은 학생 화면과 같은 묶음 카드 | 사용자(바로 적용 요청) |
| 2026-11-02 | 홈페이지 버튼을 공지·신규 상담 두 알약으로. 공지 페이지는 상담 페이지와 같은 흰 배경·로고·글자. 휴강은 날짜·제목·안내 한 줄. 학습앱 홈 오른쪽 캡슐에 공지 아이콘. 창은 출석 순위와 같은 글래스 다이얼로그. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-02 | 공지 페이지에 지난 휴강도 표시. 예정은 위, 지난 공지는 아래. 지난 제목만 `#6E6E73`. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-02 | 매니저 문항검수 카드를 학습앱 글래스 카드에 맞춤. 화면 검정, 카드 `#1C1C1E` 반경 28, 안쪽 칸 `#2C2C2E` 반경 18, 배지·버튼은 알약. 제목·범위·목록 배지가 좁은 화면에서 다음 줄로 내려가 가로 넘침이 없게 함. 검수 동작은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-02 | 홈 첫 화면 버튼은 세로 200×44. 소개 문구와 버튼 사이 30. 신규 상담은 `#33A373`, 공지는 iOS 회색 `#E5E5EA`에 글자 `#1D1D1F` | 사용자(바로 적용 요청) |
| 2026-11-02 | 홈 버튼 위 간격 40. 공지·위치는 같은 회색 알약, 신규 상담은 녹색. 위치 페이지는 공지와 같은 흰 화면. 약도는 `#F3F3F6` 칸, 길은 흰색, 도착 점은 `#33A373` | 사용자(바로 적용 요청) |
| 2026-11-02 | 위치 약도를 지도로. 땅 `#E5E5EA`, 길 흰색, 지하철 2호선 `#33A373`. 지도 바로 아래 네이버·카카오 원형 아이콘. 홈 첫 화면 모션은 `main`의 `intro`. 빼려면 그 class만 삭제 | 사용자(바로 적용 요청) |
| 2026-11-02 | 약도에 대청초·만촌자이르네·만촌우방1차·만촌3차화성·대륜중고. 글자 11, `#6E6E73`. 카카오 아이콘은 매끈한 말풍선. 휴대폰 첫 화면 상단만 학원명·검색·메뉴. 사람 사진은 넣지 않음 | 사용자(바로 적용 요청) |
| 2026-11-02 | 휴대폰에서 공지·위치·상담에도 같은 상단 막대. 막대 아래 여백은 36으로 같음. 공지·위치 오른쪽 아래는 홈과 같은 녹색 알약 "신규 상담". 상담 페이지에는 신청 버튼이 이미 있어 띄우지 않음 | 사용자(바로 적용 요청) |
| 2026-11-02 | 공지·위치 상담 버튼을 화면 아래에서 8. 24 넘게 내리면 44 원으로 줄고 맨 위에서는 글자 알약. 원 안 그림은 고르기 전 흰 말풍선 선 | 사용자(바로 적용 요청) |
| 2026-11-02 | 상담 원 안은 겹친 말풍선, 흰색. 줄어드는 움직임은 너비 하나만. 약도는 담티역이 북동, 교학로가 남서로 굽고, 동쪽 운동장 아래에 대륜중고. 만촌3차화성은 역 바로 남, 대청초는 서, 자이르네는 남서, 우방1차는 남동 | 사용자(바로 적용 요청) |
| 2026-11-02 | 약도를 다시 곧은 격자로. 교학로에서 교학로7길을 지나 학원(서쪽 블록), 그 바로 남쪽에 메가커피, 더 내려가 교학로12길과 교학로. 상담 버튼은 알약과 원을 겹쳐 두고 투명도·크기만 바꿔 사파리에서 버벅이지 않게 함 | 사용자(바로 적용 요청) |
| 2026-11-02 | 약도 길은 사용자가 표시한 다섯 길만. 달구벌대로(2호선), 역에서 남서로 내려오는 교학로, 동쪽 길, 교학로12길, 교학로. 건물은 각 길 기준 자리 | 사용자(바로 적용 요청) |
| 2026-11-02 | 약도 기준을 삼거리에 가까운 담티역 2번 출구로. 점선은 출구, 소선여중앞 정류장, 학원을 차례로 잇는다. 만촌자이르네 앞 길은 교학로12길과 수평, 삼정그린코어 추가, 대륜중고는 오른쪽 위로 | 사용자(바로 적용 요청) |
| 2026-11-02 | 2번 출구 도보 490m. 점선은 달구벌대로를 따라 삼거리에서 교학로로 꺾여 정류장과 학원까지. 학원·정류장·메가커피는 위로, 메가커피는 대청초와 같은 높이 자리가 없어 학원 아래. 동쪽 세로길은 삼정그린코어와 만촌우방1차 사이로 연장 | 사용자(바로 적용 요청) |
| 2026-11-02 | 약도 점선은 삼거리에서 교학로를 건너 서쪽 인도로 내려오고, 소선여중앞 정류장도 그 건너편. 대청초는 메가커피 아래. 메가커피 이름은 점 바로 왼쪽 | 사용자(바로 적용 요청) |
| 2026-11-02 | 소선여중앞 이름과 노선은 교학로 왼쪽. 정현수학 라벨은 도로와의 간격을 절반으로. 삼정그린코어와 만촌우방1차 사이 세로길은 아래 끝까지 이어 잘리게 | 사용자(바로 적용 요청) |
| 2026-11-03 | 위치 페이지 운영 시간의 대시 좌우에 띄어쓰기. 월 – 금, 15:00 – 22:00 | 사용자(바로 적용 요청) |
| 2026-11-03 | 약도 점선만. 삼거리 좌회전 전까지는 그대로, 이후 교학로 가운데로 내려와 학원 앞에서 우회전 | 사용자(바로 적용 요청) |
| 2026-11-03 | 약도 점선 좌회전 모서리에서 길 밖으로 튀어나갔다 돌아오던 구간 제거 | 사용자(바로 적용 요청) |
| 2026-11-04 | 매니저 설정 화면에 "학교 로고" 카드(기존 설정 카드와 같은 `0xFF18181A`·반경 16·여백 28). 학교 타일 260 폭(`0xFF1F1F1F` 반경 10, 흰 로고 칸 72×48, 학교명 14 w700, 등록·변경 `0xFF64B5F6`·지우기 `0xFFB3B3B3` TextButton). 새 색 없음 | 사용자(매니저앱 플랫폼 공용 관리 선택) |
| 2026-11-04 | 자료 교재·시험의 번호·문항·원본에서 양식·출력 드롭다운이 열린 채 하단 미리보기를 누르면 드롭다운을 닫고 바로 서버 PDF 미리보기를 연다. 다른 버튼은 첫 탭에 드롭다운만 닫힌다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-05 | 매니저 문제은행 프리셋 창(`problem_bank_export_preset_dialog.dart`) 상단에 "내신 기출 / 모의고사 기출" 전환 스위치를 두고, 각 범주 안에서 "저장된 프리셋 / 추출본" 칩으로 나눠 본다. 모의고사 프리셋 카드를 누르면 30문항 합본 PDF 미리보기·편집 창이 열린다. 기존 문제은행 다크 팔레트 그대로 | 사용자(A안 선택) |
| 2026-11-07 | 매니저 교재 탭 자동 분석·1차 검수·핀셋 추출(`textbook_migration_pane.dart`·`textbook_unit_authoring_dialog.dart`·`problem_roadmap_screen.dart`·`textbook_pincette_extract_dialog.dart`): 교재 행 `단원·분석` 옆에 `#33A373` 알약 `자동 분석` 버튼을 두고, 단원 배지와 소단원 트리에 `자동 분석 완료`와 `기존 추출`을 구분해 표시. 완료 후 열리는 1차 검수 창은 학습앱 다크 글래스 카드(`#000000` 바탕, `#1C1C1E` 반경 28 카드, `#2C2C2E` 반경 18 안쪽 칸, `#33A373` 강조 알약)로 구성하며, 왼쪽 목록을 페이지·문항번호 흐름순(`PDF N쪽` 구획 헤더·개념 페이지 배지·누락 의심 인라인 카드)으로 정렬하고 중앙 상단에 핀셋 추출 카드(AI 고정밀 재추출 + PDF 마우스 드래그 영역 지정 모달)와 헤더 `수정안 일괄 반영 및 소단원 확정` 버튼을 둠. 새 색 없음 | 사용자(계획 확정 후 바로 구현 요청) |
| 2026-11-07 | 자료 시험 탭 프리셋 카드(`exam_preset_card.dart`·`resources_screen.dart`) 하단 우측에 기타 탭 카드(`other_resource_card.dart`)와 동일한 스타일(`0xFF3A3F44`/`0xFFE4E4E4` 반경 6, 패딩 8×4, 글자 11 w700)의 `원본 보기` 버튼을 추가해 해당 학교 템플릿 서버 PDF 미리보기·편집 창(`ExamPresetPreviewLauncher`)을 바로 열 수 있게 함. 새 색 없음 | 사용자(바로 구현 요청) |
| 2026-11-07 | 학습앱 하원 리스트를 숙제 검사 창과 같은 하단 글래스 다이얼로그로. 제목 20 w800, 학생 카드 반경 18, 등원·하원 시간 알약. 하원 취소·시간 수정은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-07 | 자료·문제은행 번호 카드의 터치 반짝임을 번호 칸 안으로만. 아래 주관식·객관식 글자는 그대로 두고, 그 글자를 눌러도 선택은 된다 | 사용자(바로 적용 요청) |
| 2026-11-07 | 문항 카드(`problem_bank_question_card.dart`·`problem_bank_view.dart`·`textbook_explorer_view.dart`): 기본 높이는 고정하고, 썸네일이 넘치는 문항만 하단에 펼침·접기 화살표 버튼(`v`/`^`)을 두어 전체 길이를 펼쳐 볼 수 있게 함. 독립형 세트문항은 범위 번호(`01 - 05`)와 `공통` 배지 버튼을 가진 공통발문 카드로 묶어 체크 시 하위 문항 전체를 선택·해제하고, `공통` 배지를 누르면 아래 다른 배경색 영역(`dropdownBackground`·반경 18)에 하위 문항 카드를 가로 리스트로 펼쳐 부분 선택할 수 있게 함. 번호 카드는 그대로 | 사용자(방식 선택 후 바로 적용) |
| 2026-11-07 | 검수된 문항 카드 메타 줄 아래에 사고·연산 점수를 높이 22 캡슐로 따로 표시(`dropdownBackground`, 글자 11 w700). 검수 기록이 있는 카드만 높이를 28 늘림. 공통발문 카드에는 점수를 두지 않음. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-07 | 검수 점수를 메타 줄 오른쪽 한 줄로 옮김. 카드 높이는 다시 고정. 독립형 세트 공통발문 카드는 하위 문항 사고·연산 합계를 같은 캡슐로 표시. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-08 | 알림장 학습 Flow 줄에 교재 과정을 항상 붙임. `플로우 · 교재 (과정)`. 종이, 앱 이전 알림장, 학부모 링크가 같음. 과정이 없으면 교재 이름만. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-08 | 수력충전 개념 체크의 유형 이름을 개념 체크로 표시. 단원 마무리는 그대로 유형 미지정. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-09 | 서버 PDF 미리보기 창(`problem_bank_export_server_preview_dialog.dart`) 타이틀 카드의 `빠른정답` 토글 아래에 `빠른정답 상단 문구` 입력 칸(기존 `_buildCoverTextField` 재사용)을 추가. 기본값은 문서의 제목 페이지 상단 문구로 채워지고 사용자가 따로 수정 가능. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-09 | 매니저 교재 추출을 3단계로 재구성하며 학습앱 글래스 언어로 교체. 1단계 단원·크롭 창(`textbook_unit_authoring_dialog.dart`): 배경 `#000000`·패널 `#1C1C1E`·안쪽 `#2C2C2E`·테두리 `0x22FFFFFF`, 창 반경 28·안쪽 칩 18·작은 상자 12, 캡슐 버튼(채움 `#33A373`/윤곽), 단계 캡슐·상태 캡슐(진행 스피너), 소단원 행 작업 칩(준비됨 a/b·실패·확정), 수동 크롭(번호→본문 두 번 드래그) 상태 캡슐, 글래스 확인 창. 2단계 작업 화면(`problem_roadmap_screen.dart` workflow 모드): 소단원 진행 막대(칩 18, 선택 `#1B6B63` 35%·테두리 강조색), 상태 줄(진행 강조색·실패 `#E57373`·멈춤 `#E0B35A`), 카드 준비 배지(준비됨 강조색·코드 수정 필요 경고색·막힌 이유 오류색), 필터 칩 준비 안 됨/준비됨, 오른쪽 칸 학생 화면(V2)/원본 PDF 전환 칩과 원본 PDF 칸(`textbook_source_pdf_pane.dart`: 정답지·해설지·본문 칩, 쪽 이동, 저장된 정답 파랑 `#64B5F6`·해설 강조색 상자, 고른 영역 경고색, 캡슐 저장 버튼). 기존 토큰·간격(4/8/10/12/16/24)만 사용 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-11-09 | 서버 PDF 미리보기의 인쇄 버튼에 용지(A4·B4·8절)와 단면·양면 넘김 방식을 고르는 다이얼로그를 추가하고 선택값을 Windows 인쇄 경로에 전달. 기존 미리보기 팔레트·캡슐 버튼 사용, 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-09 | 교재 추출 "기존 추출"(예전 원스톱으로 본문만 뽑은 소단원) 구분 표시. 단원·크롭 창: 소단원 행 작업 칩 `기존 추출`(보조 글자색 `#9FB3B3`), 중단원 줄 `확정 a · 진행 b · 기존 추출 c / n`, 소단원 확정 버튼 `이어서 마무리`(채움 캡슐·빨리감기 아이콘)와 안내 문구·`기존 추출 · 본문 a/b` 태그, 선택 묶음 버튼 문구. 2단계 작업 화면: 소단원 띠 끝에 얇은 구분선 뒤 기존 추출 칩(테두리만, 흐린 글자색 `#6E7E7E`, 누르면 단원·크롭 창으로). 교재 탭 배지 `확정 · 진행 · 기존 / 총`(전부 확정 `#33A373`, 일부 `#7CC67C`, 기존만 `#9FB3B3`). 기존 토큰만 사용 | 사용자(Preview 생략, 바로 적용 요청) |
| 2026-11-09 | 단원·크롭 창 왼쪽 소단원 목록 너비 380→540. 상태 칩(`기존 추출 · 검수 a/b`)이 길어져 `n/3 완료` 칩이 오른쪽으로 넘치던 것. 칩 글자는 칸이 좁으면 말줄임. 기존 토큰만 사용 | 사용자(오버플로 수정 요청) |
| 2026-11-09 | 기존 추출 중 예전 문항 검수를 모두 마친 소단원을 `검수 완료`로 구분. 단원·크롭 창 작업 칩 `검수 완료`(강조색 `#33A373`), 일부만 검수면 `기존 추출 · 검수 a/b`, 중단원 줄에 `검수 완료 n`, 소단원 태그에 `검수 a/b`. 작업 화면 기존 추출 칩 둘째 줄 `검수 완료 · 이어서 마무리`(강조색·확인 아이콘). 교재 탭 배지에 `검수 n`. 기존 토큰만 사용 | 사용자(예전 검수 결과 반영 요청) |
| 2026-11-09 | 빠른정답·해설 부록 페이지 번호를 1부터 다시 시작하고, 과제형 본문과 같은 규칙으로 홀수 쪽 하단에 학원명, 짝수 쪽 하단에 과제명을 표시. 두 제목은 기존 `\large` 크기에 Pretendard만 적용하고, 그 위 상단 문구는 8.8pt에서 12.5pt로 확대 | 사용자(바로 적용 요청) |
| 2026-11-09 | 빠른정답·해설 제목과 상단 문구를 모두 16pt로 통일. 빠른정답 제목 아래 가로 구분선은 제거 | 사용자(바로 적용 요청) |
| 2026-11-09 | 문제은행·자료 2단 PDF에서 문항 수 `'많이'`(`maxQuestionsPerPage=99`) 선택 시 고정 등분 슬롯 대신 1차 실측 높이 기반 자연 높이 스택 배치 적용. 일반 문항 사이는 32pt 기본 여백, 독립형 세트 내부(공통발문↔하위문항·하위문항끼리)는 9pt 간격으로 붙이고 남은 단 높이를 넘는 하위문항만 다음 단으로 흘림 | 사용자(기준 선택 후 바로 적용) |
| 2026-11-09 | A4 `'많이'` 배치 간격만 조정. 공통발문 뒤 8pt, 같은 세트 하위문항 사이 12pt, 일반 문항 사이 36pt. B4·8절은 기존 9pt·32pt 유지 | 사용자(바로 적용) |
| 2026-11-11 | 학습앱 홈 과제 카드 슬라이드. 오른쪽은 제출 카드만 완료, 대기·수행은 제출, 확인·숙제는 비움. 왼쪽은 수행 중일 때만 그룹의 수행 중 하위 과제를 멈추고, 그 외에는 취소. 기존 색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 홈 과제 카드를 밀면 카드는 움직이고 밑면 동작이 틈으로 보인다. 오른쪽 밀면 왼쪽, 왼쪽 밀면 오른쪽. 면은 기존 동작 색, 글자 13 w600, 아이콘 16. 밝은 면은 `kDlgBg` 글자, 어두운 면은 `kDlgText`. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-11 | 홈 과제 카드 슬라이드 밑면. 글자 18 w800, Icons8 iOS Outlined 24(제출 Send 43442, 완료 Checkmark 11695, 멈춤 Pause 403, 취소 Cancel 3062, 삭제 Trash 1942, 출제 Upload 368). 카드는 반경 12를 유지한 채 밀리고, 밑면은 같은 반경으로 잘린다. 밝은 면은 `kDlgBg`, 어두운 면은 `kDlgText`. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-11 | 홈 과제 카드 슬라이드 밑면은 카드와 같은 칸의 밀린 틈만 채운다. 카드 높이·반경 12를 넘지 않는다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-11 | 홈 과제 카드를 밀 때는 반경 12인 카드 그대로 화면 위에 옮겨 그린다. 학생 칸 경계에서 모서리가 잘리지 않는다. 밑면은 원래 칸의 틈만. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-11 | 홈 과제 카드 슬라이드는 카드 한 장이 자기 칸(반경 12) 안에서만 움직인다. 밑면은 그 칸과 같은 높이의 밀린 틈만. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-11 | 홈 과제 카드 슬라이드시 밑면과 카드를 같은 실측 상자로 오버레이에 함께 그려 옆 학생 카드 위로 반경 12 그대로 움직이게 하고, 밑면 폭을 `밀린 거리 + 반경`만큼 받쳐 카드 안쪽 둥근 모서리 뒤에 검은 직각 모서리가 생기지 않게 정리. 새 색 없음 | 사용자(스크린샷 확인 후 수정 요청) |
| 2026-11-11 | 홈 과제 카드 터치는 펼침 대신 가운데 `BottomDialog`. 진행(시작·이번·총 시간·권장·제한시간·검사·숙제·검사 날짜·제출/확인/대기 시각·문항 회차), 하위과제 카드(유형·상태·페이지·문항·검사 횟수·권장·메모), 숙제 이력. 기존 글래스 토큰·간격만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 과제 상세 창을 넓혀 두 단으로. 왼쪽은 진행을 항상 보여주고 숙제 이력만 접힘. 오른쪽은 하위과제를 펼친 채로 표시. 기존 글래스 토큰·간격만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 과제 상세 창 좌우 목록의 스크롤막대를 숨김. 휠·드래그 스크롤은 유지 | 사용자(바로 적용 요청) |
| 2026-11-11 | 과제 상세 창의 교재·내준 정보 두 줄을 왼쪽 단으로 옮겨 오른쪽 하위과제가 맨 위에서 시작 | 사용자(바로 적용 요청) |
| 2026-11-11 | 채점탭 정답책 카드 상단 오른쪽에 왼쪽 과정 배지와 같은 `CoverPill` 모양의 임시 `정답` 버튼 추가. 누르면 2단 `BottomDialog`(왼쪽 단원트리·오른쪽 확정 소단원 정답 리스트)를 열고, 학습앱 로컬 수식·정답 표시는 V2와 같은 `KoPubWorldBatangPro` + `LatexTextRenderer`로 통일. 기존 토큰만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 채점탭 확정 소단원 정답 다이얼로그 확대(`preferredWidth: 1520`, `maxHeight: 980`), 정답 본문 폰트만 24로 조정(문항 번호·페이지 구분선 유지), 확정 소단원 연속 무한 스크롤·현재 페이지 기준 왼쪽 소단원 자동 하이라이트·상단 페이지 입력 빠른 이동(`p.` 입력 + `이동`) 추가. 기존 토큰만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 채점탭 진입 시 정답 카드 리스트 로딩을 공용 `YggLoadingIndicator`(기본 22, accent)로 교체. 기존 토큰만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 채점탭 확정 소단원 정답 다이얼로그 스크롤 성능 최적화(페이지 블록 `ListView.builder` 가상화·`ValueNotifier` 하이라이트 격리·수식 줄바꿈 마크업 사전 계산) 및 다이얼로그 내부 로딩도 `YggLoadingIndicator`로 통일. 기존 토큰만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 확정 소단원 정답·우측 정답리스트에서 부등호(`<`, `>`, `\lt`, `\gt`, 홑화살괄호류)가 일반 괄호 글리프가 아닌 수식 글리프로 렌더링되게 보정하고, 여러 줄 분수 정답을 줄별 블록 간격(8px) + 인라인 디스플레이 수식 상하 여백(3px)으로 분리해 분수끼리 위아래로 맞닿지 않게 조정. 기존 토큰만 사용 | 사용자(스크린샷 확인 후 수정 요청) |
| 2026-11-11 | 확정 소단원 정답 다이얼로그의 이미지 정답을 터치하면 우측 정답리스트와 같은 확대 뷰어(`InteractiveViewer`, 시작 2배, 0.8~8배)를 연다. 채점 버튼은 두지 않는다. 기존 토큰만 사용 | 사용자(바로 적용 요청) |
| 2026-11-11 | 로컬 수식 글리프만 보통 굵기로 넘겨 `flutter_math_fork`가 정자체 대신 V2와 같은 기울임 변수를 그리게 함. 문항 번호·한글 등 수식 밖 글자의 굵기는 유지 | 사용자(바로 적용 요청) |
| 2026-11-11 | 확정 소단원 정답 카드 오른쪽에 `해설` 버튼 추가. 누르면 교재 해설 전사(`solution_transcribed`, 없으면 AI 풀이)를 `LatexTextRenderer`로 연다. 기존 토큰만 사용 | 사용자(바로 적용 요청) |
| 2026-11-12 | 확정 소단원 해설 본문을 흰 종이·검은 글씨로, 문제은행 A4 2단 한 단 폭(595.28pt, 여백 46pt, 단 간격 18pt → 약 323dp)과 본문 11.3pt에 맞춰 표시 | 사용자(바로 적용 요청) |
| 2026-11-12 | 확정 소단원 해설 창 전체를 흰색으로 하고 글자 크기는 20으로 유지. 본문 폭만 A4 2단 한 단(약 323dp)으로 두고 좌우에 여백을 둠 | 사용자(바로 적용 요청) |
| 2026-11-13 | 매니저 문항검수: 머리 메뉴에 "메타 보충 — 개념·사고·빈 시각 태그 고르기 (N)" 항목(대상 없으면 `_kTextMuted`). 상세 메타 칸 제목을 "메타 · 3축 난이도"로 바꾸고, 기존 `_pillBadge`로 "교재 라벨 …"(`_kTextSub`)·"개념 태그 재선정 전 (예전 후보 목록)"(`_kWarn`)·"[새 개념 · 확정 때 생성] 이름 (유형)"(`_kBlue`)을 표시. 새 개념 이유는 11.5 `_kTextMuted`, 설명은 12.5 `_kTextSub`. 시각 태그 칩 맨 앞에 "없음"(고르면 다른 태그를 비움). 기존 토큰만 사용 | 사용자(교재 검수 사양 3번·5-6번 확정) |
| 2026-11-13 | 매니저 문항검수: 머리 메뉴에 "정합성 점검 — 이 소단원 / 보이는 문항 (AI 없음)", 문항검수 탭에서만 "정합성 점검 — 교재 전체 (중단원 N개)". 학생 화면 칸의 교정 의견 아래에 정합성 지적 배너(교정 의견 배너와 같은 틀: `_kWarn` 12% 바탕·50% 테두리, `fact_check_outlined` 18, 본문 12.5 `_kText`, 오른쪽 "문제 없음" 12 `_kTextSub`). 기존 토큰만 사용 | 사용자(교재 검수 사양 5-2 확정) |
| 2026-11-13 | 학습앱 확정 소단원 `해설` 버튼은 소단원 확정 때 문제은행 쪽에 저장한 교재 해설(`pb_question_solutions`)만 표시. AI 풀이 대체 표시와 그 안내 문구("교재 해설이 없어 AI 풀이를 표시합니다.")를 뺌. 교재 해설이 없으면 기존 "등록된 해설이 없습니다." 기존 토큰만 사용 | 사용자(교재 검수 사양 6-1·6-2 확정) |
| 2026-11-13 | 매니저 정합성 점검 메뉴 정리: "정합성 점검 — 교재 전체"와 교재 메뉴 작업 화면의 "정합성 점검 — 이 소단원"을 뺌(이어서 마무리·소단원 확정 때 자동으로 돌고, 1-1·1-2는 운영 스크립트로 돌림). 문항검수 탭의 "정합성 점검 — 보이는 문항 (AI 없음)"과 정합성 지적 배너는 그대로 | 사용자(메뉴 정리 요청) |
| 2026-11-14 | 학습앱 문제은행·자료 교재 탐색 문항 카드: 구워 둔 문항 PDF가 있으면 그 첫 페이지를 썸네일로 보여 준다. 없으면 기존 V2 이미지. 세트 공통발문도 구워 둔 PDF가 있으면 그것을 쓴다. 흰 페이지, 기존 카드 칸·펼침 유지. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-14 | 학생앱 교재 카드 표지를 채점 과제카드와 같은 §5.1 오버레이로 맞춤. 위는 교재명과 `N일째` 배지, 아래는 시작일·완료율과 학년·시즌 배지. 표지 가운데 글과 검정 진행 막대, 빈 표지의 책 아이콘은 뺌. 표지 아래는 정답률과 펼침만 남김. `CoverScrim`·`CoverHairline`·`CoverPill`은 `yggdrasill_ui`로 옮겨 학습앱과 같이 씀. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-14 | 학생앱 교재 카드 글자만 아이패드 미니 카드 너비에 맞춤. 채점 과제카드 기준 너비 288의 제목 32·본문 22·배지 17을 카드 너비 비율로 줄인다(약 200px이면 제목 22·본문 15·배지 12). 배지 높이도 같은 비율. 학습앱 과제카드 글자는 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-14 | 학생앱 교재 카드 표지는 교재명·경과일·시작일·완료율·학년·시즌 오버레이를 유지한다. 표지 밑 메타만 이전 구성(교재명·학년, 정답률·펼침)으로 되돌린다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-14 | 학생앱 교재 카드 표지 위는 시작일(날짜만)과 경과일 배지. 아래 완료율은 글자 대신 진행·완료 겹침 막대. 막대는 기존 흰/검 트랙과 `confirmActionColor`. 학년·시즌 배지와 표지 밑 메타는 유지. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-14 | 학생앱 교재 카드 표지 아래에서 학년·시즌 배지를 완료율 막대 위로 올림. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-15 | 학생앱 교재 카드 표지 밑 메타 호버가 내용 높이를 따라가 과정 배지가 하이라이트 밖에 나가지 않게 함. 과제 목록에서만 시도 횟수 배지를 그룹 과제명 윗줄로 옮김. 표지·상세 목록·다른 줄은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-15 | 학생앱 과제 목록: 시도가 0이면 같은 자리·같은 캡슐에 `대기`를 넣어 제목 줄이 시도 배지 있는 카드와 맞는다. 시도 1 이상은 기존 `시도 N`. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-15 | 학생앱 교재 카드 표지 위에서 시작일 글자를 뺌. `N일째` 배지는 왼쪽 위에 유지. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-16 | 학생앱 교재 카드 `N일째` 배지를 표지 오른쪽 위에 두고, 글자가 `…`로 줄지 않게 칸을 맞춤. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-16 | 학생앱 교재 카드 `N일째` 배지는 글자 길이에 맞춰 늘어난다. 너비를 미리 재지 않아 `…`가 나오지 않는다. 오른쪽 위 정렬은 유지. 다른 배지는 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-16 | 학생앱 번호 보기: 유형 라벨이 없는 문항도 라벨이 있는 번호 칸과 같은 높이를 쓴다. 번호·다른 글자는 줄이지 않음. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-16 | 학습앱 홈 그룹 과제 목록은 스크롤할 때 학생 카드 아래로 깔린다. 좌우 슬라이드는 기존 오버레이라 카드 위에 남는다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-16 | 매니저 교재 메뉴에 내신기출을 넣음. 교재 목록 맨 아래 "내신기출" 묶음(학교별, 확정/전체 수), 학교를 고르면 오른쪽에 시험지 목록(상태 배지, 검수 시작·검수 열기·이어서 진행·초안 삭제), 머리 줄 책 추가 옆 "내신기출 업로드" 버튼과 업로드 창(PDF 필수·HWPX 선택, 파일 이름에서 읽은 분류를 줄마다 고침). 검수 화면은 시중교재 작업 화면을 그대로 쓰고 글자만 "시험지"로 바꿈. 문제은행 내신 화면의 "업로드" 버튼과 일괄 등록 창은 없앰. 교재 화면과 예전 일괄 등록 창에 있던 색·간격만 사용, 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-16 | 문항검수 품질 카드의 주 버튼 "품질 검수 승인"을 "수정 후 재검토"(수정이 없으면 "이 문항 재검토")로 바꿈: 편집칸 수정을 저장하고 그 문항만 AI 가 다시 검수. 문항 검수가 미통과일 때만 옆에 작은 테두리 버튼 "그대로 통과". 기존 버튼 모양·색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-17 | 문항검수 품질 카드에 테두리 버튼 "원본 오류 교정으로 표시"(경고색) 추가. 표시한 문항은 같은 자리에 "원본 오류 교정" 알약 배지와 글자 버튼 "교정 전 본문"(대화상자)·"표시 해제". 기존 버튼·배지 모양만 사용 | 사용자(A안 선택) |
| 2026-11-17 | 문항검수 "그림 크기·위치" 편집칸 머리에 테두리 버튼 "N번 그림 직접 올리기" 추가(자동 자르기 실패 대비, 파일 선택). 기존 테두리 버튼 모양만 사용 | 사용자(요청) |
| 2026-11-17 | 문제은행 문항 카드 배점 칸 옆에 강조색 글자 "추정"(툴팁 포함)을 표시. 내신 시험지에서 점수를 못 읽어 자동으로 나눈 점수일 때만 보이고, 값을 고치면 사라진다. 새 색 없음 | 사용자(자동 분배 + 추정 표시 선택) |
| 2026-11-17 | 학생앱 과제 메뉴의 세로·가로 스크롤바를 숨김. 스크롤은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 숙제 카드는 시도·대기 칩 자리에 종료 시각을 교재 카드와 같은 `CoverPill`로 보여 준다. 오늘이면 `오늘 오후 6:30까지`, 날짜만 있으면 `11월 20일까지`. 표지의 날짜 캡슐은 빼서 한 곳에만 둔다. 수업 과제 카드의 시도 칩은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 숙제 종료 시각 칩의 높이를 21, 글자를 13으로 맞춰 같은 자리의 시도 칩과 같게 함. 캡슐 모양·색은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 숙제 종료 시각 칩 글자 굵기를 시도 칩과 같은 800으로 맞춤. 다른 배지는 600·700 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 숙제 종료 시각 칩 안쪽 여백을 시도 칩과 같이 좌우 8, 위아래 4로 맞춤. 높이를 따로 고정하지 않고 글자 배율도 시도 칩과 같이 따른다. 다른 배지 여백은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 숙제 종료 시각을 시도 칩과 같은 캡슐로 그림. 밝은 표지용 흰 배지는 카드 배경과 붙어 높이가 안 보였음. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 숙제 검사 날짜 칩만 교재 카드 위 `N일째` 칩과 같은 `CoverPill`(시계 아이콘, 높이 32, 글자 17)로 통일. 시도 칩은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-17 | 학생앱 교재 카드 표지의 과정·시즌 배지를 글자 너비의 알약으로 되돌림. 칸이 모자라야만 `…`. 며칠째 칩은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-18 | 과제 추가 다이얼로그: 교재명 오른쪽 `시즌 N` 알약·`시즌 업` 버튼, 그룹 제목 오른쪽 `반복` 체크박스(기본 해제, 완료 문항 범위 자동 제외·개별 탭은 허용), 문항 번호카드 아래 `출제 N · 완료 M`(시즌 기준, 무채색 `hint`). 학생앱 소단원 트리·완료 카드 시즌 내 다시 풀기 추가. 기존 `kDlg*`·강조색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-18 | 학생앱 숙제 검사 날짜 칩의 높이·글자·굵기·안쪽 여백을 대기 칩과 같게 맞춤(높이 21, 글자 13, 굵기 800, 좌우 8·위아래 4). 시계 아이콘과 배지 색은 유지. 교재 카드 칩은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-18 | 학생앱 숙제 검사 날짜 칩은 불투명 흰 캡슐(다크는 흰 12%)에 대기·시도 칩과 같은 높이(21)·여백(좌우 8·위아래 4)·그림자(`0x33000000`, blur 4, y 1)를 쓰고 테두리는 바깥 정렬로 그려 칩 외곽 크기를 대기·시도 칩과 맞춤. 공용 `CoverPill` 기본 폭을 `FlexFit.loose`로 되돌려 학습앱 제출된 과제 탭 배지 스타일 복구. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-19 | 학생앱 과제 카드 표지 위의 `오늘까지` 배지를 제거하고, 대기 칩 자리에 숙제 검사일자와 같은 `_HomeworkDueChip` 스타일의 `오늘 검사` 칩으로 통합. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-18 | 학습앱 채점탭 교재 정답 대화상자: 검수 확정 소단원만 열리던 것을 문항이 있는 소단원 전부로 넓힘(오른쪽 정답 시트와 같은 정답). "확정/미확정" 배지는 표시용으로 유지, 미확정이지만 열 수 있는 소단원은 문서 아이콘 | 사장님 |
| 2026-11-18 | 학생앱 번호 보기: 쎈 등 난이도 글자가 없는 문항도 난이도 있는 번호 칸과 같은 높이를 쓴다. 교재 탭·과제 바로풀기·정답입력이 같은 카드. 개념원리 분류 줄 예약은 유지. 번호·다른 글자는 줄이지 않음. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-18 | 학생앱 번호 카드의 맞음·틀림을 원본 번호와 같은 빨간 색연필 동그라미·체크로 번호 위에 표시. 채점 테두리색과 오른쪽 초록 원·빨간 엑스는 뺌. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-18 | 학생앱 번호 카드 오른쪽: 이번 시즌 미풀이는 비움, 오답은 `오답 N`, 완료는 번호와 같은 두 줄(`완료 N`, 최근 풀이 `M번`). 색연필 동그라미 겹침만 아래로 옮김. 획 결은 이전과 같음. 기존 빨강·강조색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-19 | 학생앱 문항보기 색연필 동그라미만 번호 대비 0.75배로 줄임. 번호 카드·체크 크기는 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-19 | 학생앱 문항보기·원본보기 제스처: 1.0배에서 한 손가락 가로 쓸기로 문항 이동, 손가락 더블탭으로 2.0배 확대·1.0배 복귀(확대 중에는 한 손가락 드래그가 화면 이동만 수행). 펜슬 직후 손바닥 오작동·선지 탭 지연·오른쪽 가장자리 단원 시트·하단 입력칸 분리 반영 | 사용자(바로 적용 요청) |
| 2026-11-20 | 학생앱 교재 풀기 탭: 신규 등록 교재는 `시작 전` 비활성화 효과로 표시하고 활성 교재를 위쪽에 배치. 하단에 iOS 사진 앱 스타일 접이식 `보류`·`종료됨`·`완료됨(한 번이라도 완주)` 목록 추가. 시작 전·보류·종료·완료는 시리즈별 가로 줄(높은 과정 왼쪽 → 낮은 과정 오른쪽). 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 학생앱 교재 풀기: 시작 전 교재도 활성 교재와 같은 종류 순으로 한 줄에 잇고, 교재 추가는 그 뒤 마지막 칸. 시작 전 표지는 색을 유지하고 흰 막만 살짝 올린다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-21 | 학생앱 교재 풀기: 대기·수행 중인 그룹과제가 있으면 들어가기 전에 과제를 먼저 할지 묻고, 교재로 이어 가는 선택은 `그냥 풀기`. 중단 중인 바로풀기는 묻지 않고 이어 연다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 풀이: 과제 유형이 `교재`이면 그룹과제도 배정 순서 1, 2, 3 대신 책에 인쇄된 문항 번호를 보여 준다. 자유풀이는 원래 그 번호를 쓴다. 시간제한 테스트는 `제 N문제` 유지. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱: 학습앱 홈에서 수행 중 과제를 멈추면 풀이 화면을 닫고 과제 탭으로 돌아간다. 기존 일시정지 스낵바 아이콘. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 번호 카드 목록: 그룹과제 수행 시간을 입력란 바로 위 오른쪽에 글래스 알약으로 띄움. 미니 플레이어와 같은 학습앱 글래스·시간 표기. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 번호 카드 목록: 수행 시간 알약 왼쪽에 `이번 시도/미풀이+오답`을 같은 글래스로 붙임. 답을 새로 쓰거나 고친 문항만 센다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 번호 카드 목록: 진행 숫자 옆에 같은 글자색으로 채운 짧은 막대. 트랙은 기존 흐린 글자색. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 번호 카드 목록: 진행 알약은 입력란 위 왼쪽, 시간 알약은 오른쪽. 진행 막대 너비 88. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 문항보기·원본보기: 그룹과제 진행·시간 알약을 제목 바로 아래에 두고, 본문은 알약 높이만큼 아래로 민다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 과제 상세: 왼쪽 원은 아이콘 대신 `입력`, 오른쪽 체크 원은 아이콘 없이 `제출`. 원 크기·색은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 학생앱 숙제 카드: 오늘 검사 전인 숙제만 `미리 풀어볼까요?`를 묻고, 아니면 수업 카드처럼 수행을 시작한다. 기존 확인 시트. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-25 | 학생앱 하단 검색: 교육과정 흐름에 놓이고 Think 배지가 없는 개념만 이름으로 찾는다. 목록에 유형(정의·정리·연산 등)과 등장 과정을 적고, 본문은 학습앱과 같은 수식 렌더러로 연다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-25 | 학생앱 개념 검색 결과: 가운데 다이얼로그, 개념 이름은 가운데, 정의·과정은 같은 줄 오른쪽. 닫기는 공용 `AppDialogCloseButton`. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-25 | 학생앱 개념 창: 계정 시트와 같은 껍질(반지름 34, 안쪽 16·위 12·아래 20, 머리 56, 본문 카드 28). 과정·정의는 왼쪽, 개념명은 가운데, 닫기 X는 오른쪽. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-19 | 매니저 교육과정 흐름의 개념 줄을 누르면 개념 라이브러리를 크게 열지 않고, 요약의 현재 선택한 개념만 보여 준다. 고른 개념 줄은 고른 소단원과 같은 강조(강조색 16% 채움, 60% 테두리)를 받는다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-19 | 매니저 교육과정 흐름의 개념 줄: 정의·표현은 지금 들여쓰기를 유지하고, 그 밖 유형은 단원 한 단계와 같은 16만큼 더 들여 쓴다. 순서·저장은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-19 | 매니저 교육과정 흐름의 개념 순서: 옆 칸에서 줄을 오래 눌러 끌어 같은 단원 안에서 바꾼다. Think 배치 칩을 누르면 확인으로 두고 칩을 걷는다. 기존 칩·강조색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-19 | 학습앱 오른쪽 정답 리스트의 그림 정답 창에서 정답·오답·안함을 누르면 그 채점을 반영하고 창을 닫는다. 이미 그 채점인 버튼을 다시 눌러도 닫힌다. 창 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 개념 탭 Think 대화("Think와 개념 정리")를 오른쪽 칸에서 빼 오른쪽 아래 "개념 정리" 버튼으로 접는다. 누르면 작업 영역 위에 펼치고(폭 30%, 340~460, 여백 16, 기존 `ThinkPanel`), 접으면 교육과정 흐름·개념 라이브러리가 폭을 모두 쓴다. 좁은 화면의 "Think 대화" 칸은 없앤다. 툴바 "Think 대화" 버튼은 같은 펼침을 연다. 강조색·기존 간격만 사용 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 교육과정 흐름 옆 칸의 "이 단원의 개념" 목록을 없앰. 개념 넣기는 선택한 단원에 두고, 순서·다른 단원으로 옮기기·빼기·Think 확인은 왼쪽 개념 줄에서 한다. 개념 줄은 오래 눌러 끌고, 다른 단원 줄에 놓으면 그 단원으로 옮긴다. 기존 줄·메뉴 모양만 사용 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 교육과정 흐름에서 개념 줄을 오래 눌러 끌면, 놓일 자리에 강조색 빈 칸(16% 채움, 60% 테두리, 높이 32)이 열리고 그 아래 줄이 밀린다. 다른 단원은 같은 강조로 표시한다. "현재 선택한 개념" 요약은 개념 라이브러리 요약에서 빼 옆 칸의 선택한 단원 위로 옮긴다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 교육과정 흐름 옆 칸: "개념 추가"(`+`, 강조색 글자 버튼)를 위로·아래로·옮기기·단원 추가 버튼 위로 옮김. 같은 단계 추가 버튼에서 "뒤에"를 뺌. "위로·아래로는…"와 "넣은 개념은…" 안내를 뺌. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 개념 탭은 한 화면만 보여 준다. 과정 관리 왼쪽 "연산"으로 연산 리스트를 열고, 그 머리의 "교육과정 흐름"으로 돌아온다. 연산 리스트는 연산 메뉴의 세부 연산·연산/방법 목록을 흐름 트리와 같은 줄(묶음 36, 아래 줄 36, 강조색 16% 채움·60% 테두리)로 그린다. 연산 메뉴 화면은 그대로다. 개념 라이브러리는 이 화면에 보이지 않는다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 개념 탭을 좌우 1:1로 나눔. 왼쪽은 교육과정 흐름, 오른쪽은 연산 리스트. 과정 관리 왼쪽 "개념 라이브러리"는 왼쪽만 개념 라이브러리로 바꾸고, 라이브러리 머리 "교육과정 흐름"으로 돌아온다. 오른쪽 연산 리스트는 유지. 연산 메뉴 화면은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 개념 탭 오른쪽 절반을 사고 리스트로 바꿈. 사고 메뉴의 범용 사고틀·실전 알고리즘을 흐름 트리와 같은 줄(묶음 36, 아래 줄 36, 강조색 16% 채움·60% 테두리)로 그린다. 연산 리스트는 오른쪽 가장자리 손잡이로 열고, 왼쪽을 누르면 닫히는 시트로 옮김. 사고·연산 메뉴 화면은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 교재 메뉴에 모의고사를 넣음. 교재 목록의 "내신기출" 묶음 아래 "모의고사" 묶음(고1·고2·고3, 확정/전체 구간 수), 학년을 고르면 오른쪽에 회차 목록(고3 은 회차 아래 공통·선택과목 구간 줄, 추출 상태·"확정 때 공개"·"공개 중" 배지, 검수 시작·남은 구간 검수 시작·이어서 진행·검수 열기·중단)과 "검수 전 N회 모두 시작", 머리 줄 "내신기출 업로드" 옆 "모의고사 업로드" 버튼(문제은행 모의고사 화면의 업로드 창을 그대로 씀). 내신기출 목록의 줄·배지·버튼을 `exam_review_widgets.dart` 로 묶어 두 목록이 같이 쓴다(모양은 그대로). 검수 화면은 시중교재 작업 화면을 그대로 쓰고 글자만 "구간"으로 바꿈. 문제은행 모의고사 화면은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-20 | 매니저 문항검수: 모의고사 구간의 문항 카드는 본문 끝에 배점 `[N점]`이 찍힌 카드를 쓴다(문제은행·학습앱 카드는 그대로). 렌더 엔진 보류 목록의 정답·해설 카드 자리에는 카드를 만들지 못했을 때 그 이유(조판 오류 글)를 카드 대신 보여 준다. 배치·색은 그대로 | 사용자(배점 카드 표시 선택, 카드 실패 이유 표시 요청) |
| 2026-11-20 | 매니저 문항검수 그림 설정의 위치 목록에 "선지 아래"를 넣음. 고르면 문항 카드가 본문 → 선지 → 그림 순서로 찍힌다(글 선지 문항만). 모의고사는 시험지에서 그림이 선지 아래에 있으면 자동으로 이 위치가 된다. 목록 모양은 그대로 | 사용자(원본처럼 선지 아래 선택) |
| 2026-11-21 | 문항·해설 카드와 PDF 조판: 수식 바로 뒤에 붙은 글자(`A에서`, `(단,`) 사이에서는 줄을 바꾸지 않는다. 한 줄에 들어가지 않을 때만 예외. 교재·내신·모의고사 모든 카드에 적용되어 이전에 만든 카드도 줄이 바뀌는 자리가 달라질 수 있다. 글꼴·크기·색은 그대로 | 사용자(엔진에서 고치기 선택) |
| 2026-11-21 | 학습앱 홈 과제 추가의 단원 트리(대단원·중단원·소단원 이름)를 정답 창과 같은 로컬 `LatexTextRenderer`로 그린다. `$...$`도 수식으로 그린다. 글자 크기·색·줄 수는 그대로. 자료 화면 단원 트리는 그대로 | 사용자(바로 적용 요청) |
| 2026-11-21 | 매니저 왼쪽 사고 메뉴를 커리큘럼으로 바꿈. 아이콘은 Icons8 iOS 윤곽 Curriculum(3647), 크기 24. 그 칸 화면은 배경만 둠. 범용 사고틀·실전 알고리즘은 개념 탭 오른쪽에 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-23 | 매니저 개념 탭 오른쪽 시트에 사고의 토대(C: C1 사고의 규범 4 · C2 판단의 규범 4 · C3 탐구의 태도 4, 개별 예시 36개) 추가. 연산 손잡이 아래 같은 28×72 손잡이(`compass_calibration_outlined`)를 두고 누르면 오른쪽 절반 시트로 열림(묶음 36, 아래 줄 36, 들여쓰기 28, `LatexTextRenderer` 상세·편집). 문항검수·문제은행에 사고의 토대(C) 연결·상세 보기 창 추가. 기존 `think_style.dart` 색·간격만 사용 | 사용자(오른쪽 시트 바로 적용 요청) |
| 2026-11-21 | 학습앱 홈 그룹 카드의 과제명을 더블클릭해도 수정 창은 한 번만 연다. 창 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-21 | 학습앱 홈 숙제 카드: 오늘 내준 숙제는 대기 중이면 그룹 과제명을 수정할 수 있다. 그전에 내준 숙제는 검사 전까지 수정할 수 없다. 창 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-21 | 학습앱 홈 머리 줄 출석 순위 왼쪽에 "과제카드 조회" 버튼을 넣음. 누르면 오른쪽 시트에 재원생 전체 목록(검색, 전체·미등원·하원·등원중 필터)이 열리고, 등원중 학생은 시트를 닫고 홈 열로 옮기며, 미등원·하원 학생은 같은 시트에서 과제카드·예약 과제를 보고 과제 추가(숙제·다음)·숙제 검사·일반 검사를 이어서 한다. 기존 시트·버튼·필터 칩 모양과 강조색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-23 | 학습앱 자료 시험 탭의 모의고사 카드: "탭하여 번호·문항 보기"를 위로 올리고, 그 아래 해설·정답 버튼을 둔다. 원본 보기는 서버의 문제지 PDF를 연다. 해설·정답은 서버의 해설 PDF 하나를 연다. 정답은 앞쪽 정답표, 해설은 풀이가 시작되는 쪽. 내신 카드의 원본 보기는 프리셋 그대로. 기존 카드·칩 색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-23 | 학습앱 모의고사 카드 아래 버튼은 원본·해설만 둔다. 그 PDF 뷰어는 처음 열 때 한 페이지 전체가 화면에 들어오게 맞추고, 위쪽에 다운로드·인쇄 버튼을 둔다. 교재 뷰어의 기본 배율은 그대로. 기존 원형 버튼·칩 색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-24 | 매니저 모의고사 검수 표의 구간 줄: 구간 이름 옆에 다른 구간의 문항을 쓰는 자리 수를 짧게 적는다(예: 나형 줄에 "가형 공통 4"). 같은 줄의 흐린 글자색(`kExamTextMuted`)·12pt 그대로. 새 색 없음 | 사용자(카드로 확정) |
| 2026-11-26 | 학습앱 기본 플로우 이름을 개념, 연산, 유형, 사고, 테스트, 서술, 행동 순으로 맞춤. 기존 문제 플로우는 같은 줄에서 유형으로 보이고, 연산이 그 앞에 생긴다. 줄 모양은 그대로. 새 색 없음 | 사용자(이름만 변경) |
| 2026-11-24 | 매니저 교재 메뉴 모의고사 회차 목록: "검수 전 N회 모두 시작"과 같은 줄에 월 탭을 둔다. 그 학년에 있는 달만 작은 달부터 보이고, 고른 달의 회차만 목록·집계·모두 시작에 들어간다. 처음에는 가장 이른 달. 고른 탭은 기존 강조 버튼(강조색 14% 채움, 45% 테두리, 캡슐)과 같다. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-24 | 매니저 개념 탭 `교육과정 흐름` 트리(`course_map_pane.dart`): 소단원 아래 원자개념들을 묶는 '가르치는 단위(수업 블록)' 추가. 과한 상자 테두리 대신 학습앱 다크 디자인 언어에 맞춘 절제된 좌측 2px 라운드 수직 브래킷(`kThinkAccent` 투명도 전환)과 부드러운 접기/펼치기(`AnimatedAlign`·`AnimatedRotation` `Curves.easeOutCubic`), 인라인 블록명 입력·수정, 드래그 슬롯 이동 모션 적용 | 사용자(A안 선택 및 바로 적용 확정) |
| 2026-11-21 | 매니저 개념 탭: 교육과정 메뉴와 도메인 필을 위 줄에서 빼 왼쪽 칸(교육과정 흐름·개념 라이브러리) 머리 아래로 옮김. 메뉴는 학습앱 필터 칸(`#15171C`, 테두리 `#223131`, 글자 `#EAF2F2`·`#9FB3B3`, 모서리 12), 도메인은 학습앱 필 탭(트랙 `#151C21`, 고른 칸 `#1B6B63`, 안 고른 글자 `#7E8A8A`, 높이 36)과 같은 색. 위 줄의 "개념 초안"·"Think 대화" 버튼을 뺌. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-25 | 매니저 교육과정 흐름의 수업 블록 안 개념 줄도 블록 밖과 같은 들여쓰기. 정의·표현은 블록 기본 자리, 그 밖 유형은 16만큼 더. 순서·저장은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-25 | 매니저 교육과정 흐름에서 개념·블록을 끌어 옮길 때, 줄을 놓은 뒤 오버레이를 한 번만 걷는다. 줄이 먼저 사라져도 떼는 동작이 예외로 끊기지 않는다. 새 색 없음 | 사용자(드래그가 멈춘 오류 수정) |
| 2026-11-25 | 매니저 개념 수정 창을 기존 Think 대화상자(`kThinkBg`, 반경 16, 강조 버튼)로 바꾸고 유형 배지는 한 줄 가로 스크롤. 삭제 시 그 개념과 그에만 붙은 자료를 지우고 다른 개념은 남긴다(`concept_force_delete`) | 사용자(삭제·매니저 스타일·가로 배지) |
| 2026-11-25 | 매니저 교육과정 흐름 옆 칸의 현재 선택한 개념 본문은 84px에서 자르지 않고 본문 길이만큼 보여 준다. 옆 칸 스크롤로 끝까지 본다. 새 색 없음 | 사용자(잘리지 않게 늘리기) |
| 2026-11-25 | 매니저 그림 편집 Preview: 왼쪽 작업 칸(`ThinkPillTabs` "그림 고치기"·"문제 안에서 보기", 그림 고르기 `ThinkToggleChip`, `ThinkPanel` 안 흰 종이에 엔진 그림 — 고른 글자는 `kThinkBlue` 1px 테두리, 아래 안내 12px `kThinkHint`), 오른쪽 340 칸(`ThinkPanel` 3개: "크기와 자리" = 양식·자리 `ThinkToggleChip`, 값 줄 13px `kThinkSub`/w700, "희귀 케이스" `ThinkBadge` `kThinkAccent`, 확인 필요 `ThinkNotice` `kThinkAccent`, "이 그림만 따로 정함" 칩 + 슬라이더(`kThinkAccent`/`kThinkBorder`, 굵기 4) + 이유 칸 `thinkInputDecoration` / "모양" = 점 자리 슬라이더, "모양·글자 처음으로" `thinkOutlineButton` / "상태" = 초안 `kThinkLink`·승인됨 `kThinkSuccess` 배지, 초안으로·승인 버튼). Preview `FigureEditorPreviewScreen`(매니저 Preview 허브 "그림 편집"). 기존 Think 팔레트·간격(4/8/12/16/24)만 사용, 새 색 없음 | — (Preview 추가, 사용자 확인 필요) |
| 2026-11-25 | 매니저 그림 편집기(`FigureEditorScreen`, 이 PC 의 그림 파일을 열어 고치고 저장. 아직 메뉴에는 없고 매니저 Preview 허브 "그림 편집기"에서 연다): 왼쪽 파일 목록 220(`ThinkPanel`, 고른 줄 `kThinkAccent` 16% 배경, 저장 전 "•"), 가운데 `ThinkPillTabs` + 되돌리기 `thinkOutlineButton`·저장 `thinkPrimaryButton`, 도구 줄 `ThinkToggleChip` 10개(고르기·점·선분·점선·원·다각형·색칠·직각 표시·각 표시·글자), 흰 종이 위 그림에 점 손잡이(지름 8, 끌 수 있는 점 `kThinkBlue`·계산되는 점 `kThinkHint`)와 고른 도형 강조(`kThinkBlue` 35%), 아래 안내 12px `kThinkHint`, 오른쪽 340 칸("고른 것"·"그림판" / "양식과 자리"·"크기 표 (모든 그림)"·"이 그림만", 저장 전 배지 `kThinkAccent`), 저장 안 한 변경 확인 창(`thinkDialogShape`, 버리고 넘어가기 `kThinkError`). 기존 Think 팔레트·간격(4/8/12/16/24)만 사용, 새 색 없음 | 사용자(미리보기 방향 확인 뒤 요청) |
| 2026-11-25 | 매니저 왼쪽 메뉴 "커리큘럼"(빈 화면)을 "그림"으로 이름을 바꾸고 그림 편집기를 그 안에 넣음(위쪽 제목 줄 없이). 편집기에 셋째 탭 "양식에 올려 보기"(임시): `thinkPrimaryButton` "샘플 20문항 올려 보기 (임시)"/"다시 만들기", 진행 중 16px 원형 표시(`kThinkAccent`), 만든 쪽 그림을 세로로 나열(간격 16, 최대 너비 1100), 크기를 바꾼 뒤에는 `ThinkNotice`(`kThinkAccent`)로 다시 만들라고 알림. 크기 칸의 너비·높이 한도는 0.1 글자 단위(막대 + −/+ 16px 아이콘 단추 `kThinkSub`). 탭 줄은 좁은 화면에서 줄바꿈(`Wrap` 간격 8). 새 색·새 간격 없음 | 사용자 요청 |
| 2026-11-26 | 매니저 그림 편집기 크기 칸: "이 그림의 이름표" 칸 추가(종류 `ThinkToggleChip` 5개 도형·함수·입체·함수 위 입체·대응, 크기 부류 소·중·대, 안내 12px `kThinkHint`). 크기 표 칸은 이 그림의 부류에 해당하는 칸을 고치며 제목에 부류를 적고("크기 표 · 중 (모든 그림)"), 본문 너비 비율로 정한 칸은 "본문 너비의 N%"(막대 + −/+ 1% 단추)로 보인다. "양식에 올려 보기"에 `thinkOutlineButton` "PDF 열기" 추가. 새 색·새 간격 없음 | 사용자(과제형 크기 기준 요청) |
| 2026-11-26 | 매니저 개념 탭 연산 시트의 머리 탭에 "모델"을 넣음. 개요·시뮬레이터 6개·설정·설명·이력을 기존 `ThinkPanel`·`ThinkToggleChip`·`ThinkBadge`·`thinkInputDecoration`으로 그린다. 연산 사전의 비용 편집과 왼쪽 연산 메뉴는 그대로. 새 색 없음 | 사용자(개념 시트에 두기) |
| 2026-11-26 | 매니저 개념 탭 연산 시트의 자연수 덧셈 묶음을 한 줄 "자연수 덧셈 모델"로 바꿈. 식 입력, 계수, 0~9 히트맵, 예전 10개 비교, 연습 8문항, 가상 보정이 그 안에 있다. 다른 연산 묶음과 기존 Think 색은 그대로. 새 색 없음 | 사용자(자연수 덧셈만 전환) |
| 2026-11-26 | 학습앱 과제 추가의 교재 선택 줄에 연산 플로우일 때만 "자동 생성"을 둠. 같은 창 안에서 항·자릿수·받아올림·문항 수·다섯 구간을 고르고, 비율은 접힌 슬라이더로 본다. 색은 기존 대화상자 토큰만 사용. 매니저 자연수 덧셈 모델에 "출제" 칸을 더함. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-28 | 학습앱 왼쪽 시트의 미리 만든 과제 목록 위에 "과제 만들기"를 둠. 학생을 정하지 않은 과제 추가 창과 같고, 저장하면 그 목록에 들어가 학생 카드로 끌어다 낸다. 즉석 연산 자동 생성은 이 창으로 옮기고, 학생별 과제 추가에서는 뺀다. 목록 카드와 필터는 기존 대화상자 색·알약만 사용. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-26 | 학습앱 홈 그룹 과제 상세 창: 인쇄 버튼 왼쪽에 `과제보기`. 출제 때 잠긴 서버 PDF를 인쇄와 같은 페이지·이름표로 연다. 기존 확인 버튼(채움 없음)과 교재 뷰어. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-27 | 자료 시험 탭 모의고사: 인쇄 모드에서 프리셋이 있는 카드 안내를 `탭하여 프리셋 인쇄`로 바꿈. 카드 틀·색은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-27 | 모의고사 용지 선택: 추출된 프리셋이 있으면 정답·해설 체크를 다시 두고, 안내 문구를 추출본을 문제지 뒤에 붙인다고 바꿈. 체크 칸·색은 기존과 같음 | 사용자(바로 적용 요청) |
| 2026-11-27 | 학습앱 홈 그룹 과제 상세 창: `과제보기` 옆에 `정답보기`, `해설 보기`. 인쇄와 같은 빠른 정답·해설 PDF를 교재 뷰어로 연다. 기존 확인 버튼(채움 없음). 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-27 | 학습앱 홈 그룹 과제 상세의 `해설 보기`: 추출된 원본 해설이 있으면 원본, 원본이 없고 AI 해설만 있으면 AI 해설. 둘 다 없으면 버튼을 숨긴다. 버튼 모양은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-28 | 학습앱 학생 메뉴 도구의 등록 현황 창을 출석 순위와 같은 글래스 다이얼로그로 맞춤. 기간 칩·검색·목록은 기존 대화상자 색. 고른 기간의 재원 수를 꺾은선으로 보여 줌(재원 등록일, 보관 중인 퇴원 기록. 복원된 학생은 한 번만). 이름 검색은 목록만 거름. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-28 | 학습앱 등록 현황의 기간 칩을 한 줄 가로로 둠. 칸이 좁으면 줄바꿈 대신 가로로 넘긴다. 칩 모양은 그대로. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-11-28 | 학생앱 자연수 덧셈의 선택형 콤보 도전. 제출 버튼 왼쪽에 연속 정답 수와 등급, 기존 확인 버튼 초록색의 다섯 칸 진행선을 표시한다. | 사용자 요청 |
| 2026-11-28 | 덧셈 테스트의 문항 시간은 뒤로가기 버튼 아래 별도 행에서 문제 번호와 수식 사이의 둥근 바로 표시한다. 오른쪽 상단에는 전체 남은 시간과 세로 하트 세 개를 배치한다. | 사용자 요청 |
| 2026-11-28 | 덧셈 생명력은 전체 시간 아래 문제 번호·바 오른쪽에 세로로 표시한다. 학생 결과는 공용 그룹 카드로 응시 요약·재연습·유형별 분석을 묶고 학습앱 홈 그룹과제카드에는 저장된 하위 덧셈 평가를 합산해 표시한다. | 사용자 요청 |
| 2026-11-29 | 학생앱 덧셈 테스트 과제는 아이보리 정사각 모눈에 가로·세로 두 칸 길이의 덧셈 기호를 그린다. 카드 제목은 ‘연산 트레이닝’, 부제는 배정된 연산명과 제한 시간 또는 문항 수다. | 사용자 요청 |
| 2026-11-29 | 학생앱 내 정보의 ‘나의 연산’은 점수 카드 한 장 안에서 펼친다. 강점 요약 아래 최근 응시와 다음 연습을 나란히 두고, 좁은 폭에서는 세로로 쌓는다. 유형별 현황은 같은 표면 아래에 둔다. | 사용자 승인 |
| 2026-11-29 | 내 정보의 접힌 연산 카드는 출석·과제 카드와 같은 제목·소수 한 자리 수치·한 줄 부제를 쓴다. 펼쳤을 때 최근 1~2회는 날짜와 정답 수만 모아 보여주고, 추천 식과 연습 버튼을 한 묶음에 둔다. 실제 판정이 쌓이면 유형별 현황을 표시한다. | 학생앱 화면 비교 후 수정 |
| 2026-11-29 | 학생앱 ‘나의 연산’은 iPad의 기존 한 장 시트 구성으로 복원. 요약 아래 왼쪽에 최근 기록, 오른쪽에 다음 연습을 둔다. 연습 열은 내용 너비만 쓰고 오른쪽 끝을 요약 막대와 맞춘다. 두 열 간격은 24, 좁은 화면의 세로 간격은 16이다. | 사용자 요청 |
| 2026-11-30 | 자연수 뺄셈을 학습앱 연산 출제 선택과 매니저 모델 목록에 추가했다. 학생앱은 같은 모눈 표지에 빼기 기호를 사용하고 ‘나의 연산’ 시트 안에서 덧셈과 뺄셈을 선택한다. | 사용자 요청 |
| 2026-11-29 | 홈페이지 공지. 제목 아래 홈과 같은 회색 알약 "휴강". 누르면 같은 420 칸 안에 달력이 이어져 열리고, 다시 누르면 접힌다. 오늘은 글자색 테두리. 목록은 달력 아래 그대로 | 사용자(바로 적용 요청) |
| 2026-11-29 | 홈페이지 공지 달력의 휴강일은 `#FF3B30`. 달력과 지난 공지 사이만 줄임. 목록 글자색은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-29 | 홈페이지 공지에서 "휴강 안내" 문구를 뺌. 그 높이만큼 아래가 올라감. 달력 휴강은 `#FF3B30` 빈 원, 숫자 색은 그대로 | 사용자(바로 적용 요청) |
| 2026-11-30 | 학습앱 학생 메뉴 알림 동의 창을 글래스 다이얼로그로 맞춤. 학생 본인 연락처가 있는 줄만 "학생" 체크를 켤 수 있다. 기존 대화상자 색만 사용 | 사용자(바로 적용 요청) |
| 2026-11-30 | 학생앱 연산 테스트에서 두 손가락으로 왼쪽으로 넘기면 작성한 답을 즉시 제출한다. 두 칸으로 나뉜 답은 모두 작성해야 하며, 빈 문항을 넘기면 건너뜀으로 기록한다. | 사용자 승인 |
| 2026-12-05 | 학습앱 홈 그룹 과제 카드의 연산 테스트는 다른 카드와 같은 5줄. 1행은 `연산 · 연산명`, 2행 오른쪽은 `정답 n/m`, 3행 오른쪽은 제한 시간·문항 수, 유형은 `연산 테스트`. 진행 막대는 비움. `시간 초과`·`재연습`은 펼친 뒤에만. 새 색 없음 | 사용자(바로 적용 요청) |
| 2026-12-05 | 학생앱 자동 연산 훈련은 기존 테스트와 문제 번호·시간 바·세로 하트·필기 제출 화면을 공유한다. 결과는 주로 연습한 연산의 단계, 정확도와 목표 시간, 다음 연습을 한 장에 보여 준다. | 사용자 요청 |
| 2026-12-05 | 자동 연산 훈련 결과에 첫 진단 이후 연산력·정확도·속도와 오늘의 점수 변화를 표시한다. 같은 시트에 독립 풀이로 확인한 강한 유형과 약한 유형을 각각 최대 세 개 보여 준다. | 사용자 요청 |
| 2026-12-05 | 종합 연산력에 내 점수와 희망 등급의 훈련 목표를 한 축에 표시한다. 약한 유형에는 정확도·속도·건너뜀의 근거를 붙인다. | 사용자 요청 |
| 2026-12-05 | 종합 연산력은 점수·정확도와 속도·오늘 비교 문구 세 줄을 가운데 정렬한다. 목표점은 목표선에 붙인 깃발로, 약한 유형의 정확도와 속도 차이는 희망 등급 훈련 기준 대비 빨간 수치로 표시한다. | 사용자 요청 |
| 2026-12-05 | 학생앱 연산 결과의 강한 유형·약한 유형·상세내역은 각각 접어서 연다. 유형은 한 행씩 핵심 수치와 근거를 읽고, 상세내역은 오늘 기록을 문항 순서·식·결과·풀이 시간으로 확인한다. | 사용자 요청 |
| 2026-12-05 | 자동 연산 훈련과 유형 지정 테스트에서 빈 답은 넘길 수 없다. 제출하면 화면 가운데에 정오가 잠깐 나타나고, 오른쪽 숙제 배지에 이번 응시의 배정 문항 수와 방금 추가된 수를 표시한다. | 사용자 요청 |
| 2026-12-05 | 학생앱의 자동 연산 훈련·유형 지정 테스트 결과는 내 정보와 같은 화면 배경, 점수 카드의 표면과 모서리, 그림자, 진행 막대 바탕색을 사용한다. | 사용자 요청 |
| 2026-12-05 | 자동 연산 결과에서 최근 28일간 독립적으로 답한 연산을 지문의 12개 선으로 표시한다. 첫 측정이 끝나면 완성된 지문과 함께 종합 점수·목표·유형 분석을 보여 준다. 문항별 상세내역은 오늘의 풀이에서 펼친다. | 사용자 요청 |
| 2026-12-05 | 자동 연산 결과의 측정 진행도는 사칙연산 기호 네 칸에 표시한다. 결과지를 열면 기존 기록이 먼저 차오르고 이번에 확인한 연산이 이어서 채워진다. 기호 한 칸은 자연수·정수·유리수 세 영역에 대응한다. | 사용자 요청 |

---
| 2026-11-28 | 매니저 Think의 기본 탭을 기억 지도로 변경. 유형별 분기, 태그별 한 줄 목록, 비교 후보의 원문 대조와 기억 편집을 연결. 기존 Think 색과 컴포넌트 사용 | 사용자 요청 |

## 부록: 고객 인터뷰 질문

§1·§6을 채우기 위한 질문. 답변을 주시면 본문에 반영한다.

### A. 브랜드·느낌

1. 앱을 한 문장으로 설명하면?
2. 참고하고 싶은 앱/서비스 1~3개?
3. 피하고 싶은 느낌?
4. 강조색 `#33A373` — 브랜드 고정 vs 추후 변경 가능?

### B. 정보 밀도·레이아웃

5. 정보 많이 vs 여백 많이?
6. 카드/리스트 행 높이 선호 (촘촘 vs 큰 터치 영역)?
7. 다이얼로그 최대 너비·패딩 선호?

### C. 기준 화면

8. "제일 잘 됐다"는 화면 3~5개 (파일 경로)?
9. "손대면 안 된다" 화면?

### D. Preview·승인

10. Preview 진입 방식: (a) 설정 숨김 (b) `kDebugMode` (c) `--dart-define`
11. 한 번에 시안 몇 개까지? (권장 2~3)

### E. 접근성·플랫폼

12. 최소 글자 크기 / 고대비 요구?
13. Windows만 vs 태블릿/웹 추후 고려?
