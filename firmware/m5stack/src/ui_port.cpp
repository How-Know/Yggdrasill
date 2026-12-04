#include "ui_port.h"
#include <M5Unified.h>
#include <lvgl.h>
#include "screensaver.h"
#include <LittleFS.h>
#include <Preferences.h>
#include <cstring>
#include <cctype>
#include <ctime>
#include "ota_update.h"
#include "version.h"
#include <HTTPClient.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>

// main.cpp에 정의된 전역 변수 (바인딩 추적용)
extern String studentId;
// Small bitmap font for meta text (school/grade)
extern const lv_font_t kakao_kr_16;
extern const lv_font_t kakao_kr_24;
extern const lv_font_t sw_digits_44;

// External icon declarations
LV_IMG_DECLARE(home_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(icon_back_left);
LV_IMG_DECLARE(ui_shape_back_chevron_36);
LV_IMG_DECLARE(ui_shape_sw_button_68);
LV_IMG_DECLARE(avatar_fluent_owl);
LV_IMG_DECLARE(avatar_fluent_fox);
LV_IMG_DECLARE(avatar_fluent_panda);
LV_IMG_DECLARE(avatar_fluent_tiger);
LV_IMG_DECLARE(avatar_fluent_frog);
LV_IMG_DECLARE(avatar_fluent_octopus);
LV_IMG_DECLARE(avatar_fluent_unicorn);
LV_IMG_DECLARE(avatar_fluent_monkey);
LV_IMG_DECLARE(volume_mute_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(settings_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(wifi_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(update_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(light_mode_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(battery_android_alert_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_bolt_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_1_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_2_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_3_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_4_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_5_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_6_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(battery_android_frame_full_32dp_999999_FILL0_wght400_GRAD0_opsz40);
LV_IMG_DECLARE(format_list_bulleted_90dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(timer_90dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(info_i_90dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(bottom_sheet_question_64);
LV_IMG_DECLARE(bottom_sheet_add_64);
LV_IMG_DECLARE(settings_90dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(pause_circle_90dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(play_arrow_100dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(stop_100dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(lists_100dp_999999_FILL0_wght400_GRAD0_opsz48);
LV_IMG_DECLARE(check_100dp_999999_FILL0_wght400_GRAD0_opsz48);
// Icons8 iOS 외곽선, 표시 크기 그대로(48)라 확대·축소 없이 그린다. src/icons8_menu.c
LV_IMG_DECLARE(icons8_menu_list_48);
LV_IMG_DECLARE(icons8_menu_stopwatch_48);
LV_IMG_DECLARE(icons8_menu_info_48);
LV_IMG_DECLARE(icons8_menu_settings_48);
LV_IMG_DECLARE(icons8_sheet_question_40);
LV_IMG_DECLARE(icons8_sheet_home_40);
LV_IMG_DECLARE(icons8_sheet_add_40);

extern void screensaver_attach_activity(lv_obj_t* root);

// 간단 포팅: 시뮬레이터 레이아웃을 축약 반영
static lv_obj_t* s_stage = nullptr;
static lv_obj_t* s_pages = nullptr;
static lv_obj_t* s_info_panel = nullptr;
static lv_obj_t* s_list = nullptr;
static lv_obj_t* s_waiting_list = nullptr;
static lv_obj_t* s_fab = nullptr;
static lv_obj_t* s_bottom_sheet = nullptr;
static lv_obj_t* s_bottom_handle = nullptr;
static lv_obj_t* s_settings_scr = nullptr;
static const lv_font_t* s_global_font = nullptr;
static lv_coord_t s_ui_w = 320;
static lv_coord_t s_ui_h = 240;
static lv_coord_t s_welcome_dx = 0;
static lv_coord_t s_welcome_dy = 0;

// ===== 색 묶음 (다크 / 화이트) =====
// 값은 학습앱 최신 화면(학원 탭, FabTabBarTokens / PreviewAcademyPanelStyle)에서 옮긴 것이다.
// 배치는 애플 워치 목록(검정 바탕, 둥근 회색 줄, 큰 제목 + 오른쪽 위 시계)을 따른다.
// 새로 고치는 화면은 lv_color_hex 를 직접 쓰지 말고 ui_pal() 로 색을 가져온다.
struct UiPalette {
  uint32_t surface_base;   // 화면 배경
  uint32_t surface_panel;  // 목록 줄·카드
  uint32_t surface_field;  // 눌림·보조 버튼 바탕
  uint32_t border;         // 구분선
  uint32_t text;           // 본문
  uint32_t text_sub;       // 보조 글자
  uint32_t accent;         // 강조(초록)
};
static const UiPalette kUiDark = {
  0x000000, 0x1C1C1E, 0x2C2C2E, 0x38383A, 0xFFFFFF, 0x8E8E93, 0x33A373
};
static const UiPalette kUiLight = {
  0xF8F8F8, 0xF1F1F1, 0xE5E5EA, 0xE5E5EA, 0x000000, 0x6B6B6B, 0x33A373
};
static bool s_ui_light = false;  // 기본값: 다크
static const UiPalette& ui_pal() { return s_ui_light ? kUiLight : kUiDark; }
static void ui_theme_load() {
  Preferences prefs;
  if (prefs.begin("m5cfg", true)) {
    s_ui_light = prefs.getBool("ui_light", false);
    prefs.end();
  }
}
// 색을 따로 지정하지 않은 글자는 LVGL 기본 테마 색을 쓴다. 기본 테마의 밝기와
// 버튼 글자색을 지금 모드에 맞춘다. 화면 장치가 준비된 뒤에 불러야 한다.
static lv_style_t s_ui_btn_text_style;
static bool s_ui_btn_text_style_inited = false;
static lv_theme_t s_ui_lv_theme;
static void ui_lv_theme_apply_cb(lv_theme_t* th, lv_obj_t* obj) {
  (void)th;
  if (lv_obj_check_type(obj, &lv_btn_class)) lv_obj_add_style(obj, &s_ui_btn_text_style, 0);
}
static void ui_apply_lv_theme() {
  lv_disp_t* d = lv_disp_get_default();
  if (!d) return;
  if (!s_ui_btn_text_style_inited) {
    lv_style_init(&s_ui_btn_text_style);
    s_ui_btn_text_style_inited = true;
  }
  lv_style_set_text_color(&s_ui_btn_text_style, lv_color_hex(ui_pal().text));
  lv_theme_t* base = lv_theme_default_init(d, lv_color_hex(ui_pal().accent), lv_palette_main(LV_PALETTE_RED),
                                           !s_ui_light, LV_FONT_DEFAULT);
  if (!base) return;
  s_ui_lv_theme = *base;
  lv_theme_set_parent(&s_ui_lv_theme, base);
  lv_theme_set_apply_cb(&s_ui_lv_theme, ui_lv_theme_apply_cb);
  lv_disp_set_theme(d, &s_ui_lv_theme);
  lv_obj_report_style_change(&s_ui_btn_text_style);
}
static void ui_theme_save() {
  Preferences prefs;
  if (prefs.begin("m5cfg", false)) {
    prefs.putBool("ui_light", s_ui_light);
    prefs.end();
  }
}
static lv_obj_t* s_list_count_lbl = nullptr;  // 등원 예정 리스트 머리줄의 "N명"
static lv_obj_t* s_list_clock_lbl = nullptr;  // 같은 머리줄의 시계
static lv_timer_t* s_list_clock_timer = nullptr;

static bool ui_is_round() {
#ifdef CFG_BOARD_STOPWATCH
  return true;
#else
  return false;
#endif
}
static lv_coord_t ui_w() { return s_ui_w; }
static lv_coord_t ui_h() { return s_ui_h; }
// 원 안에 들어가는 세로 여백. 가로 320 칸이 위·아래에서 잘리지 않는 위치.
static lv_coord_t ui_pad() {
  if (!ui_is_round()) return 0;
  const int r = ((s_ui_w < s_ui_h ? s_ui_w : s_ui_h) / 2) - 8;
  const int half = 156;
  if (half >= r) return 28;
  int inside = r * r - half * half;
  int dy = 0;
  while ((dy + 1) * (dy + 1) <= inside) dy++;
  int pad = s_ui_h / 2 - dy;
  if (pad < 28) pad = 28;
  return (lv_coord_t)pad;
}
static lv_coord_t ui_col_w() { return ui_is_round() ? 320 : s_ui_w; }
static lv_coord_t ui_side() { return (ui_w() - ui_col_w()) / 2; }
static lv_coord_t ui_sheet_h() { return 100; }
static lv_coord_t ui_sheet_w() { return ui_is_round() ? 300 : ui_w(); }
static lv_coord_t ui_sheet_x() { return (ui_w() - ui_sheet_w()) / 2; }
static lv_coord_t ui_sheet_closed_y() {
  if (!ui_is_round()) return ui_h();
  return ui_h() - ui_pad();
}
static lv_coord_t ui_sheet_open_y() {
  if (!ui_is_round()) return 140;
  return ui_sheet_closed_y() - ui_sheet_h();
}
static lv_coord_t ui_snack_y() { return ui_is_round() ? ui_pad() / 2 : 4; }
static void ui_metrics_refresh() {
#ifdef CFG_BOARD_STOPWATCH
  int w = M5.Display.width();
  int h = M5.Display.height();
  if (w > 200 && h > 200) {
    s_ui_w = (lv_coord_t)w;
    s_ui_h = (lv_coord_t)h;
  }
  s_welcome_dx = (s_ui_w - 320) / 2;
  s_welcome_dy = (s_ui_h - 240) / 2;
  if (s_welcome_dx < 0) s_welcome_dx = 0;
  if (s_welcome_dy < 0) s_welcome_dy = 0;
#else
  s_welcome_dx = 0;
  s_welcome_dy = 0;
#endif
}

static bool s_homeworks_mode = false; // false: 학생 리스트, true: 바인딩 후 메인 플로우
static lv_obj_t* s_empty_label = nullptr;
static lv_obj_t* s_empty_overlay = nullptr;
static lv_obj_t* s_volume_popup = nullptr;
static lv_obj_t* s_bind_confirm_popup = nullptr;
static lv_obj_t* s_raise_question_confirm_popup = nullptr;
static lv_obj_t* s_test_start_confirm_popup = nullptr;
static int s_test_start_popup_group_idx = -1;
static lv_obj_t* s_test_abort_confirm_popup = nullptr;
static lv_obj_t* s_entry_hub = nullptr;
static lv_obj_t* s_hub_topbar = nullptr;
static lv_obj_t* s_welcome_page = nullptr;
static lv_obj_t* s_welcome_hello = nullptr;
static lv_obj_t* s_welcome_avatar = nullptr;
static lv_obj_t* s_welcome_avatar_img = nullptr;
static lv_obj_t* s_welcome_avatar_lbl = nullptr;
static lv_obj_t* s_welcome_arrival = nullptr;
static lv_obj_t* s_welcome_arrival_delta = nullptr;
static bool s_arrival_delta_known = false;
static int s_arrival_delta_minutes = 0;
static lv_obj_t* s_welcome_counts = nullptr;
static lv_obj_t* s_welcome_plan = nullptr;
static lv_obj_t* s_welcome_remain = nullptr;
static lv_obj_t* s_welcome_bar = nullptr;
static lv_obj_t* s_status_badge = nullptr;
static lv_obj_t* s_status_badge_lbl = nullptr;
static lv_obj_t* s_detail_status_badge = nullptr;
static lv_obj_t* s_detail_status_lbl = nullptr;
static lv_obj_t* s_detail_clock_label = nullptr;
static lv_obj_t* s_detail_battery_label = nullptr;
static lv_obj_t* s_detail_battery_img = nullptr;
static bool s_goal_saved = false;
static int s_goal_count = -1;
static int s_homework_due_count = -1;
static int s_plan_minutes = -1;
static int s_remaining_minutes = -1;
static int s_progress_percent = 0;
// 오늘 등원 후 풀이 지표(서버 계산). 값이 없으면 -1.
static int s_today_sec_per_problem = -1;
static int s_today_accuracy_percent = -1;
static int s_today_avg_fix_x10 = -1;
static lv_obj_t* s_welcome_today = nullptr;      // 왼쪽: 한 문제당 시간
static lv_obj_t* s_welcome_accuracy = nullptr;   // 오른쪽 둘째 줄: 정답률
static lv_obj_t* s_welcome_next = nullptr;
static lv_obj_t* s_depart_btn = nullptr;
static lv_obj_t* s_depart_lbl = nullptr;
static int s_depart_hour = -1;
static int s_depart_minute = 0;
static uint8_t s_hub_page_idx = 1;
static lv_obj_t* s_hub_pager = nullptr;
static lv_obj_t* s_hub_dot_left = nullptr;
static lv_obj_t* s_hub_dot_right = nullptr;
static lv_coord_t s_hub_swipe_x = 0;
static lv_coord_t s_hub_swipe_y = 0;
static bool s_hub_swipe_tracking = false;
static bool s_hub_swipe_handled = false;
static lv_obj_t* s_entry_name_label = nullptr;
static lv_obj_t* s_hub_clock_label = nullptr;
static lv_obj_t* s_hub_battery_widget = nullptr;
static lv_obj_t* s_hub_battery_label = nullptr;
static lv_timer_t* s_hub_clock_timer = nullptr;
static lv_obj_t* s_student_info_screen = nullptr;
static lv_obj_t* s_stopwatch_screen = nullptr;
static lv_obj_t* s_sw_time_label = nullptr;
static lv_obj_t* s_sw_digits[8] = {}; // min10 min1 : sec10 sec1 . cs10 cs1
static lv_obj_t* s_sw_left_btn = nullptr;
static lv_obj_t* s_sw_right_btn = nullptr;
static lv_obj_t* s_sw_left_lbl = nullptr;
static lv_obj_t* s_sw_right_lbl = nullptr;
static lv_obj_t* s_sw_lap_list = nullptr;
static lv_timer_t* s_sw_timer = nullptr;
static uint32_t s_sw_start_tick = 0;
static uint32_t s_sw_elapsed_ms = 0;
static bool s_sw_running = false;
static int s_sw_lap_count = 0;
static const uint8_t DEFAULT_VOLUME = 50;
static const uint8_t DEFAULT_BRIGHTNESS = 128;
static uint8_t s_current_volume = DEFAULT_VOLUME;
static lv_timer_t* s_vibration_timer = nullptr;
static bool s_vibration_on = false;
static lv_obj_t* s_brightness_popup = nullptr;
static uint8_t s_current_brightness = DEFAULT_BRIGHTNESS;
static lv_obj_t* s_battery_widget = nullptr;
static lv_obj_t* s_battery_label = nullptr;
static lv_obj_t* s_ota_popup = nullptr;
static lv_obj_t* s_ota_progress_bar = nullptr;
static lv_obj_t* s_ota_status_label = nullptr;
static lv_obj_t* s_boot_status_overlay = nullptr;
static lv_obj_t* s_boot_status_label = nullptr;
static lv_obj_t* s_boot_progress_bar = nullptr;
static uint32_t s_last_refresh_ms = 0;
static String s_pending_bind_student_id = "";
static String s_pending_bind_student_name = "";
// --- PIN 로그인 / ack 대기 바인딩 상태 ---
static const uint8_t PIN_LEN = 4;
static lv_obj_t* s_pin_page = nullptr;
static lv_obj_t* s_pin_dots[PIN_LEN] = { nullptr, nullptr, nullptr, nullptr };
static lv_obj_t* s_pin_title_lbl = nullptr;
static lv_obj_t* s_pin_hint_lbl = nullptr;
static char s_pin_buf[8] = {0};
static uint8_t s_pin_len = 0;
static bool s_pin_setup_mode = false;        // true: 최초 설정, false: 입력 검증
static bool s_pin_locked = false;
static int s_pin_lock_seconds = 0;
static lv_timer_t* s_pin_lock_timer = nullptr;
static String s_pin_student_id = "";
static String s_pin_student_name = "";
static bool s_student_list_stale = false;
static bool s_student_list_signature_valid = false;
static uint32_t s_student_list_signature = 0;
static lv_obj_t* s_login_overlay = nullptr;   // "로그인 중..." 모달
static lv_timer_t* s_bind_timeout_timer = nullptr;
static bool s_bind_in_flight = false;          // 인터랙티브 로그인 진행 중에만 bind ack 처리(재접속 재announce ack 무시)
// 대기/숙제 카드 터치 게이팅 팝업
static lv_obj_t* s_main_first_popup = nullptr;
static int s_main_first_group_idx = -1;
static lv_obj_t* s_hw_check_popup = nullptr;
// 완료(확인→대기) 안내 오버레이: 카드가 실제로 사라질 때까지 잠깐 유지
static lv_obj_t* s_complete_overlay = nullptr;
static char s_complete_group_id[40] = {0};
static uint32_t s_complete_shown_ms = 0;
static lv_timer_t* s_complete_timeout_timer = nullptr;
// 테스트 수행화면: 큰 초록 도넛이 남은 시간에 따라 줄어듦 + 그룹명 + 남은시간
static lv_obj_t* s_test_perform_screen = nullptr;
static lv_obj_t* s_test_perform_arc = nullptr;
static lv_obj_t* s_test_perform_time_lbl = nullptr;
static lv_obj_t* s_test_time_digits[3] = {nullptr, nullptr, nullptr};
static lv_obj_t* s_test_time_unit = nullptr;
static lv_timer_t* s_test_perform_timer = nullptr;
static uint32_t s_test_perform_epoch = 0;
static int s_test_perform_group_idx = -1;
static char s_test_perform_group_id[40] = {0};
static int s_test_perform_tlim_sec = 0;
// 시험 종료(제한시간 소진) 알람 다이얼로그 상태 — 특정 화면에 종속되지 않는
// 전역 알람. 어떤 화면에 있든 hw_global_timer_cb에서 제한시간 소진을 감지해
// 띄우고, 확인 전까지 진동/팝업이 유지된다.
static lv_obj_t* s_test_end_popup = nullptr;
// 현재 알람이 걸린 그룹 id(팝업 표시 중). 비어있으면 알람 없음.
static char s_test_end_gid[40] = {0};
// 알람 발화 시점에 이미 서버에서 제출(phase>=3)됐는지. 확인 동작을 가른다.
//  - true  : 외부(학습앱)가 정각에 자동 제출함 → 확인은 알람만 끔(중복 제출 안 함)
//  - false : 아직 진행 중 → 확인 시 M5가 제출(transition 99)
static bool s_test_end_already_submitted = false;

// 테스트 그룹별 진행 추적: 로컬 카운트다운이 제한시간에 도달했는지(peak)와
// 알람 발화 여부를 그룹 단위로 기억해, 외부에서 phase를 먼저 3으로 바꿔도
// "시간초과로 제출됨"을 판별할 수 있게 한다.
struct TestEndTrack {
  bool used;
  char gid[40];
  int peak_cycle;   // phase 2(진행) 동안 관측한 최대 사이클(초)
  bool alarmed;     // 이 진행 세션에서 이미 알람을 띄웠는지
  bool continued;   // 시간 종료 후 계속하기(추가 시간)
};
static uint32_t s_test_alarm_until_ms = 0;
static bool s_tp_overtime = false;
static lv_obj_t* s_test_submit_hint = nullptr;
static TestEndTrack s_test_end_track[8];
static int s_tp_cycle_baseline_sec = 0;
static uint32_t s_tp_run_start_tick = 0;
static bool s_tp_running = false;
static bool s_screensaver_hid_student_info = false;
static bool s_screensaver_hid_stopwatch = false;
static String s_student_name_cache = u8"학생";
static String s_arrival_text = u8"도착 시간 확인 중";
static String s_student_school_cache = "";
static int s_student_grade_cache = -1;
static bool s_sheet_dragging = false;
static bool s_sheet_drag_moved = false;
static lv_coord_t s_drag_start_touch_y = 0;
static lv_coord_t s_drag_start_sheet_y = 240;
static const uint8_t HW_MAX_GROUPS = 8;
static const uint8_t HW_MAIN_GROUP_COUNT = 2;
static uint8_t s_homework_page_idx = 0; // 0: main, 1: waiting
static lv_coord_t s_hw_swipe_press_x = 0;
static lv_coord_t s_hw_swipe_press_y = 0;
static bool s_hw_swipe_tracking = false;
static bool s_hw_swipe_handled = false;
// 메인 페이지 당겨서 새로고침(pull-to-refresh)
static lv_obj_t* s_refresh_hint = nullptr;
static bool s_pull_refresh_armed = false;
static const lv_coord_t HW_PULL_REFRESH_TRIGGER = 60;

// 이전 과제 상태 캐시 (diff 기반 업데이트)
// phase만 보면 누적시간·문항수·제목/요약 변경 시 카드가 갱신되지 않아 앱과 어긋날 수 있음 → 1단계: 수치·주요 문자열까지 비교
struct HwCacheEntry {
  char id[64];
  int8_t phase;
  int64_t run_start_epoch;
  int32_t accumulated;
  int32_t cycle_elapsed;
  int16_t check_count;
  int16_t total_count;
  int16_t time_limit_minutes;
  int16_t order_index;
  bool is_homework;
  bool is_test;
  bool is_naesin;
  bool pending_complete;
  char group_title[40];
  char page_summary[32];
  char book_name[64];
  char m5_wait_title[128];
  char item_type[24];
  uint32_t children_fp;
};
static HwCacheEntry s_hw_cache[16];
static uint8_t s_hw_cache_cnt = 0;

static void hw_invalidate_cache(void) {
  s_hw_cache_cnt = 0;
  memset(s_hw_cache, 0, sizeof(s_hw_cache));
}
static volatile bool s_hw_updating = false;
static bool s_hw_refresh_pending = false;

// 그룹 과제 children 메모리 저장 (상세 페이지용)
struct HwChildEntry {
  char item_id[40];
  char title[32];
  char page[16];
  char memo[64];
  int16_t count;
  int16_t check_count;
  int8_t phase;
  int32_t accumulated;
};
struct HwGroupData {
  char group_id[40];
  char group_title[40];
  char book_name[64];
  char m5_wait_title[128];
  char page_summary[32];
  char item_type[24];
  int16_t order_index;
  bool is_homework;   // 하원 시 배정된 take-home 숙제 그룹(읽기 전용, 원에 "숙제" 표시)
  bool homework_future; // 검사 예정일이 오늘보다 미래
  bool is_test;       // 테스트 플로우 소속 (수행 시 테스트 카운트다운 화면)
  bool is_naesin;     // 내신기출 (1열에 "내신기출" 표기)
  bool pending_complete; // '완료' 예약 (확인 phase=4에서 4칸; 단순 확인은 3칸)
  int8_t phase; int32_t accumulated; int32_t cycle_elapsed; int16_t check_count; int16_t total_count;
  int16_t time_limit_minutes;
  uint32_t color;
  int64_t run_start_epoch;
  /** 서버 run_start 기준 1회 정렬 + lv_tick 모노토닉 표시용 (목록/상세 공통) */
  bool display_anchor_valid;
  int64_t display_anchor_run_start;
  uint32_t display_anchor_tick;
  int32_t display_segment0_sec;
  HwChildEntry children[8];
  uint8_t child_cnt;
};

static inline bool hw_is_test_group(const HwGroupData& g) {
  // 신규 테스트는 type='프린트'+테스트 플로우로 저장되므로 서버 플래그(is_test) 우선.
  // 레거시 데이터 호환을 위해 type=='테스트'도 함께 인정.
  return g.is_test || strcmp(g.item_type, u8"테스트") == 0;
}

// 테스트 속성은 첫 수행에만 적용된다. 한 번 사이클을 돈(확인 완료, check_count>0)
// 그룹은 학습앱과 동일하게 일반 과제로 강등되어 테스트 전용 수행화면/카운트다운을 쓰지 않는다.
static inline bool hw_should_treat_as_test(const HwGroupData& g) {
  return hw_is_test_group(g) && g.check_count <= 0;
}

// 그룹 내 자식 항목 변화(페이즈·문항·누적 등)까지 need_full 에 반영
static uint32_t hw_group_children_fp(const HwGroupData& g) {
  uint32_t h = 5381u;
  for (uint8_t i = 0; i < g.child_cnt; i++) {
    const HwChildEntry& c = g.children[i];
    for (const char* p = c.item_id; *p; ++p) h = ((h << 5) + h) + (uint8_t)*p;
    h = ((h << 5) + h) + (uint8_t)c.phase;
    h = ((h << 5) + h) + (uint16_t)c.count;
    h = ((h << 5) + h) + (uint16_t)c.check_count;
    h = ((h << 5) + h) + (uint32_t)c.accumulated;
  }
  h = ((h << 5) + h) + (uint8_t)g.child_cnt;
  return h;
}

static inline bool hw_server_running_group(const HwGroupData& g) {
  return g.phase == 2 && g.run_start_epoch > 0;
}

static int hw_live_segment_sec(HwGroupData& g, uint32_t now_tick) {
  if (!g.display_anchor_valid || !hw_server_running_group(g)) return 0;
  if (g.display_anchor_run_start > 0 &&
      g.run_start_epoch > 0 &&
      g.display_anchor_run_start != g.run_start_epoch) {
    return 0;
  }
  uint32_t dt = now_tick - g.display_anchor_tick;
  int delta = (int)(dt / 1000);
  int seg = g.display_segment0_sec + delta;
  if (seg < 0) seg = 0;
  return seg;
}

static HwGroupData* s_groups = nullptr;
static uint8_t s_group_cnt = 0;

static bool ensure_hw_groups_allocated(void) {
  if (s_groups) return true;
  s_groups = (HwGroupData*)calloc(HW_MAX_GROUPS, sizeof(HwGroupData));
  if (!s_groups) {
    s_group_cnt = 0;
    Serial.println("[HW] ERROR: failed to allocate group buffer");
    return false;
  }
  return true;
}
struct ChildCheckCacheEntry {
  bool used;
  bool checked;
  char item_id[40];
};
static ChildCheckCacheEntry s_child_check_cache[64];
struct ChildCheckCtx {
  char item_id[40];
  lv_obj_t* box;
  lv_obj_t* mark;
  lv_coord_t press_x;
  lv_coord_t press_y;
  bool dragged;
};

// 상세 페이지
static lv_obj_t* s_hw_detail_screen = nullptr;
// Monospaced per-glyph slots for the cycle/total time so digit-width
// differences (e.g. "1" vs "5" in kakao_kr_16) cannot shift neighbors.
// Layout: HH:MM:SS  → 10 slots (8 digits + 2 colons).
static lv_obj_t* s_hw_detail_session_slots[10] = {0};
static lv_obj_t* s_hw_detail_total_slots[10] = {0};
static lv_obj_t* s_hw_detail_session_lbl = nullptr; // = session_slots[0]
static lv_obj_t* s_hw_detail_total_lbl = nullptr;   // = total_slots[0]
static lv_obj_t* s_hw_detail_play_img = nullptr;
static lv_obj_t* s_hw_detail_play_btn = nullptr;
static lv_obj_t* s_hw_list_screen = nullptr;
static int s_detail_group_idx = -1;
static bool s_detail_playing = false;
static bool s_detail_cycle_running = false;
static int32_t s_detail_cycle_base_acc = 0;
static uint32_t s_detail_local_run_start_tick = 0;
static int32_t s_detail_cycle_frozen_sec = 0;
static int32_t s_detail_total_frozen_sec = 0;
// Local-watch baselines: cycle/total seconds at the last pause or at page open.
// While running, live value = baseline + (lv_tick_get() - run_start_tick)/1000.
// Only phase=3 (submit) resets cycle baseline; total baseline never resets
// within a single detail-page session.
static int32_t s_detail_cycle_baseline_sec = 0;
static int32_t s_detail_total_baseline_sec = 0;
static uint32_t s_detail_run_start_tick = 0;
static int8_t s_detail_last_phase_seen = -1;
static bool s_pause_hold = false;
static int64_t s_pause_hold_run_start = 0;
static uint32_t s_detail_manual_override_until_ms = 0;
static bool s_detail_manual_override_playing = false;
static lv_timer_t* s_detail_timer = nullptr;
static uint32_t s_detail_timer_epoch = 0;

// Phase 2 실시간 시간 & Phase 4 깜빡임: 글로벌 단일 타이머로 관리
struct Phase2Entry { lv_obj_t* lbl; uint8_t group_idx; };
static Phase2Entry s_p2_entries[8];
static uint8_t s_p2_cnt = 0;

static lv_obj_t* s_p4_cards[8];
static uint8_t s_p4_cnt = 0;
static uint32_t s_p4_colors[8];
static uint8_t s_p4_breath_step = 0;

static lv_timer_t* s_hw_global_timer = nullptr;
static uint32_t s_hw_timer_epoch = 0;

static const lv_opa_t BREATH_LUT[] = {
  0, 10, 25, 45, 70, 100, 130, 160, 190, 215, 235, 248, 255, 248, 235, 215,
  190, 160, 130, 100, 70, 45, 25, 10
};
#define BREATH_STEPS (sizeof(BREATH_LUT)/sizeof(BREATH_LUT[0]))

static void fmt_time_static(int secs, char* buf, size_t sz);
static void fmt_time_hms(int secs, char* buf, size_t sz);
// 화면 비종속 시험 종료(제한시간 소진) 감지/알람. 정의는 하단(팝업 정의 이후).
static void test_end_global_check(void);

static void hw_global_timer_cb(lv_timer_t* timer) {
  uint32_t epoch = (uint32_t)(uintptr_t)timer->user_data;
  if (epoch != s_hw_timer_epoch) { lv_timer_del(timer); return; }

  // 매 호출(≈100ms)마다 제한시간 소진을 감지해 알람을 띄운다(화면 무관).
  test_end_global_check();

  static uint8_t sec_tick = 0;
  sec_tick++;
  if (sec_tick >= 10) {
    sec_tick = 0;
    for (uint8_t i = 0; i < s_p2_cnt; i++) {
      if (!s_p2_entries[i].lbl || !lv_obj_is_valid(s_p2_entries[i].lbl)) continue;
      uint8_t gi = s_p2_entries[i].group_idx;
      if (gi >= s_group_cnt) continue;
      HwGroupData& gg = s_groups[gi];
      uint32_t tick = lv_tick_get();
      int seg = hw_live_segment_sec(gg, tick);
      int total = (int)gg.accumulated + seg;
      if (total < 0) total = 0;
      char buf[32]; fmt_time_static((uint32_t)total, buf, sizeof(buf));
      lv_label_set_text(s_p2_entries[i].lbl, buf);
    }
  }

  s_p4_breath_step = (s_p4_breath_step + 1) % BREATH_STEPS;
  lv_opa_t opa = BREATH_LUT[s_p4_breath_step];
  for (uint8_t i = 0; i < s_p4_cnt; i++) {
    if (!s_p4_cards[i] || !lv_obj_is_valid(s_p4_cards[i])) continue;
    lv_obj_set_style_outline_opa(s_p4_cards[i], opa, 0);
  }
}

bool g_bottom_sheet_open = false;
bool g_should_vibrate_phase4 = false;
bool g_should_vibrate_test_end = false;

static lv_obj_t* s_snackbar = nullptr;
static lv_obj_t* s_snackbar_lbl = nullptr;
static lv_obj_t* s_snackbar_dot = nullptr;
static uint8_t s_snackbar_type = 0;
static lv_obj_t* s_ota_restart_popup = nullptr;
static volatile bool s_ota_notice_pending = false;
static int8_t s_first_p4_group_idx = -1;
static bool s_rest_mode = false;
static bool s_phase4_alarm_muted = false;
static uint8_t s_prev_p4_count = 0;
static uint32_t s_snackbar_click_enable_after_ms = 0;
static uint32_t s_tap_suppress_until_ms = 0;
static lv_obj_t* s_hw_add_menu_screen = nullptr;
static char s_pending_detail_group_id[40] = "";
static bool s_screensaver_hid_hw_add_menu = false;
static const uint32_t SCROLL_TAP_SUPPRESS_MS = 180;
static const lv_coord_t TAP_MOVE_SLOP_PX = 8;
static lv_coord_t s_question_btn_press_x = 0;
static lv_coord_t s_question_btn_press_y = 0;
static bool s_question_btn_dragged = false;

static inline void suppress_tap_temporarily(uint32_t ms = SCROLL_TAP_SUPPRESS_MS) {
  uint32_t until = millis() + ms;
  if ((int32_t)(until - s_tap_suppress_until_ms) > 0) s_tap_suppress_until_ms = until;
}

static inline bool is_tap_suppressed(void) {
  return millis() < s_tap_suppress_until_ms;
}

static void style_flat_button(lv_obj_t* btn) {
  if (!btn) return;
  lv_obj_set_style_shadow_width(btn, 0, LV_PART_MAIN);
  lv_obj_set_style_shadow_width(btn, 0, LV_PART_MAIN | LV_STATE_PRESSED);
  lv_obj_set_style_shadow_opa(btn, LV_OPA_TRANSP, LV_PART_MAIN);
  lv_obj_set_style_shadow_opa(btn, LV_OPA_TRANSP, LV_PART_MAIN | LV_STATE_PRESSED);
  lv_obj_set_style_shadow_ofs_y(btn, 0, LV_PART_MAIN);
}

// 안내창(확인창·알림창) 공용 모양: 패널색 바탕, 가는 테두리, 둥근 모서리 24, 안쪽 여백 16.
// 버튼은 높이 44 캡슐(취소 = 입력칸색, 확인 = 초록)로 맞춘다.
static void style_dialog_card(lv_obj_t* box) {
  const UiPalette& pal = ui_pal();
  lv_obj_set_style_bg_color(box, lv_color_hex(pal.surface_panel), 0);
  lv_obj_set_style_bg_opa(box, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(box, 1, 0);
  lv_obj_set_style_border_color(box, lv_color_hex(pal.border), 0);
  lv_obj_set_style_radius(box, 24, 0);
  lv_obj_set_style_pad_all(box, 16, 0);
  lv_obj_set_style_shadow_width(box, 0, 0);
}

static void style_pill_confirm(lv_obj_t* btn) {
  if (!btn) return;
  style_flat_button(btn);
  lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(btn, lv_color_hex(ui_pal().accent), 0);
  lv_obj_set_style_text_color(btn, lv_color_hex(0xFFFFFF), 0);
  lv_obj_set_style_border_width(btn, 0, 0);
}

// 공용 뒤로가기: 36px 동그라미 안에 선으로 그린 꺾쇠(‹). 그림 파일이 아니라
// 선이라 또렷하고, 모드에 따라 색이 바뀐다.
static const lv_coord_t kBackBtnX = 8;
static const lv_coord_t kBackBtnY = 4;
static const lv_coord_t kPageHeaderH = 44;
static void style_back_button(lv_obj_t* btn) {
  if (!btn) return;
  style_flat_button(btn);
  lv_obj_set_size(btn, 36, 36);
  lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(btn, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_color(btn, lv_color_hex(ui_pal().surface_field), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(btn, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(btn, 0, 0);
  lv_obj_set_style_pad_all(btn, 0, 0);
  lv_obj_set_style_translate_y(btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_width(btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_height(btn, 0, LV_STATE_PRESSED);
  // 꺾쇠는 미리 매끈하게 그려 둔 그림(버튼과 같은 36x36)을 색만 입혀 쓴다.
  lv_obj_t* img = lv_img_create(btn);
  lv_img_set_src(img, &ui_shape_back_chevron_36);
  lv_obj_set_style_img_recolor(img, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_style_img_recolor_opa(img, LV_OPA_COVER, 0);
  lv_obj_set_pos(img, 0, 0);
  lv_obj_clear_flag(img, LV_OBJ_FLAG_CLICKABLE);
}

// 뒤로가기를 화면 왼쪽 위 (8,4)에 놓는다. 부모에 안쪽 여백이나 테두리가 있어도
// 그만큼 빼서, 어느 화면이든 화면 기준으로 같은 자리에 오게 한다.
// 부모는 화면 왼쪽 위(0,0)에서 시작하는 것이어야 한다.
static lv_coord_t page_origin_dx(lv_obj_t* parent) {
  return lv_obj_get_style_pad_left(parent, 0) + lv_obj_get_style_border_width(parent, 0);
}
static lv_coord_t page_origin_dy(lv_obj_t* parent) {
  return lv_obj_get_style_pad_top(parent, 0) + lv_obj_get_style_border_width(parent, 0);
}
static void place_back_button(lv_obj_t* btn) {
  lv_obj_t* parent = lv_obj_get_parent(btn);
  lv_obj_add_flag(btn, LV_OBJ_FLAG_FLOATING);
  lv_obj_set_pos(btn, kBackBtnX - page_origin_dx(parent), kBackBtnY - page_origin_dy(parent));
  // 확인용: 화면이 다 열린 뒤(0.6초) 실제 화면 좌표를 기록에 남긴다. 어느 화면이든 x=8 y=4 여야 한다.
  lv_timer_t* t = lv_timer_create([](lv_timer_t* tm) {
    lv_obj_t* b = (lv_obj_t*)tm->user_data;
    if (b && lv_obj_is_valid(b)) {
      lv_area_t a;
      lv_obj_get_coords(b, &a);
      Serial.printf("[BACK] x=%d y=%d w=%d h=%d\n", (int)a.x1, (int)a.y1, (int)lv_area_get_width(&a), (int)lv_area_get_height(&a));
    }
  }, 600, btn);
  lv_timer_set_repeat_count(t, 1);
}

// 공용 머리: 뒤로가기(8,4) + 굵은 제목. 어느 화면이든 같은 자리에 온다.
// 부모가 세로 나열(flex)이어도 자리를 지키도록 떠 있는 요소로 둔다.
static lv_obj_t* make_page_header(lv_obj_t* parent, const char* title, lv_event_cb_t back_cb) {
  lv_obj_t* back_btn = lv_btn_create(parent);
  style_back_button(back_btn);
  place_back_button(back_btn);
  if (back_cb) lv_obj_add_event_cb(back_btn, back_cb, LV_EVENT_CLICKED, NULL);
  if (title && title[0]) {
    lv_obj_t* lbl = lv_label_create(parent);
    lv_obj_add_flag(lbl, LV_OBJ_FLAG_FLOATING);
    lv_obj_set_style_text_font(lbl, &kakao_kr_24, 0);
    lv_obj_set_style_text_color(lbl, lv_color_hex(ui_pal().text), 0);
    lv_label_set_text(lbl, title);
    lv_obj_set_pos(lbl, kBackBtnX + 36 + 12 - page_origin_dx(parent), 8 - page_origin_dy(parent));
  }
  return back_btn;
}

static void list_scroll_activity_cb(lv_event_t* e) {
  lv_event_code_t code = lv_event_get_code(e);
  if (code == LV_EVENT_SCROLL_BEGIN || code == LV_EVENT_SCROLL_END) {
    suppress_tap_temporarily();
  }
  // 스크롤 종료 시 상단 복귀 보정.
  //  - 메인 페이지(s_list, 최대 2장): 카드+하단패딩이 뷰포트를 ~10px 초과해 살짝
  //    스크롤이 걸려 위에 멈추는 현상이 있어 항상 0으로 복귀(2장 모두 보이는 위치).
  //  - 그 외 리스트: 내용이 화면에 다 들어올 때만(스크롤 불필요) 0으로 스냅백.
  if (code == LV_EVENT_SCROLL_END && s_homeworks_mode) {
    lv_obj_t* list = (lv_obj_t*)lv_event_get_current_target(e);
    if (list && lv_obj_is_valid(list)) {
      lv_coord_t top = lv_obj_get_scroll_top(list);
      lv_coord_t bottom = lv_obj_get_scroll_bottom(list);
      if (top + bottom <= 0 && lv_obj_get_scroll_y(list) != 0) {
        lv_obj_scroll_to_y(list, 0, LV_ANIM_OFF);
      }
    }
  }
}

// 메인 페이지 당겨서 새로고침 힌트 표시/숨김
static void hw_show_refresh_hint(bool visible, bool armed) {
  if (!s_refresh_hint || !lv_obj_is_valid(s_refresh_hint)) return;
  if (!visible) { lv_obj_add_flag(s_refresh_hint, LV_OBJ_FLAG_HIDDEN); return; }
  lv_obj_clear_flag(s_refresh_hint, LV_OBJ_FLAG_HIDDEN);
  lv_label_set_text(s_refresh_hint, armed ? u8"놓으면 새로고침" : u8"당겨서 새로고침");
  lv_obj_set_style_text_color(s_refresh_hint, lv_color_hex(armed ? 0x33A373 : 0x8A8A8A), 0);
}

static void refresh_hint_hide_cb(lv_timer_t* t) {
  (void)t;
  if (s_refresh_hint && lv_obj_is_valid(s_refresh_hint)) {
    lv_obj_add_flag(s_refresh_hint, LV_OBJ_FLAG_HIDDEN);
  }
}

static void animate_homework_page_x(lv_obj_t* obj, lv_coord_t x) {
  if (!obj || !lv_obj_is_valid(obj)) return;
  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, obj);
  lv_anim_set_values(&a, lv_obj_get_x(obj), x);
  lv_anim_set_time(&a, 180);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_x);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_out);
  lv_anim_start(&a);
}

static void switch_homework_page(uint8_t page_idx, bool animated) {
  if (!s_list || !lv_obj_is_valid(s_list) ||
      !s_waiting_list || !lv_obj_is_valid(s_waiting_list)) return;
  if (page_idx > 1) page_idx = 1;
  s_homework_page_idx = page_idx;
  lv_coord_t main_x = page_idx == 0 ? 0 : -ui_w();
  lv_coord_t waiting_x = page_idx == 0 ? ui_w() : 0;
  if (animated) {
    animate_homework_page_x(s_list, main_x);
    animate_homework_page_x(s_waiting_list, waiting_x);
  } else {
    lv_obj_set_x(s_list, main_x);
    lv_obj_set_x(s_waiting_list, waiting_x);
  }
}

static void homework_pages_gesture_cb(lv_event_t* e) {
  (void)e;
}

static void homework_pages_swipe_cb(lv_event_t* e) {
  if (!s_homeworks_mode) return;
  lv_event_code_t code = lv_event_get_code(e);
  lv_indev_t* indev = lv_event_get_indev(e);
  if (!indev) return;

  if (code == LV_EVENT_PRESSED) {
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    s_hw_swipe_press_x = p.x;
    s_hw_swipe_press_y = p.y;
    s_hw_swipe_tracking = true;
    s_hw_swipe_handled = false;
    return;
  }

  if (code == LV_EVENT_PRESSING && s_hw_swipe_tracking && !s_hw_swipe_handled) {
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    lv_coord_t dx = p.x - s_hw_swipe_press_x;
    lv_coord_t dy = p.y - s_hw_swipe_press_y;
    lv_coord_t adx = dx < 0 ? -dx : dx;
    lv_coord_t ady = dy < 0 ? -dy : dy;
    if (adx >= 55 && adx > ady + 18) {
      (void)dx;
    } else if (dy > 0 && ady > adx + 12 && ady >= 18 &&
               s_list && lv_obj_is_valid(s_list) && lv_obj_get_scroll_y(s_list) <= 0) {
      // 메인 페이지 상단에서 아래로 당김 → 새로고침 힌트(놓으면 서버 재요청)
      bool armed = (dy >= HW_PULL_REFRESH_TRIGGER);
      hw_show_refresh_hint(true, armed);
      s_pull_refresh_armed = armed;
    }
    return;
  }

  if (code == LV_EVENT_RELEASED || code == LV_EVENT_PRESS_LOST) {
    if (s_pull_refresh_armed) {
      s_pull_refresh_armed = false;
      suppress_tap_temporarily(400);
      if (studentId.length() > 0) {
        fw_publish_list_homeworks(studentId.c_str());
        hw_show_refresh_hint(true, true);
        lv_label_set_text(s_refresh_hint, u8"새로고침 중…");
        lv_timer_t* ht = lv_timer_create(refresh_hint_hide_cb, 1200, nullptr);
        lv_timer_set_repeat_count(ht, 1);
      } else {
        hw_show_refresh_hint(false, false);
      }
    } else {
      hw_show_refresh_hint(false, false);
    }
    s_hw_swipe_tracking = false;
    s_hw_swipe_handled = false;
  }
}

static void show_volume_popup(void);
static void close_volume_popup(void);
static void show_brightness_popup(void);
static void close_brightness_popup(void);
static void close_bind_confirm_popup(void);
static void close_raise_question_confirm_popup(void);
static void close_test_start_confirm_popup(void);
static void close_test_abort_confirm_popup(void);
static void show_raise_question_confirm_popup(void);
static void show_test_start_confirm_popup(int group_idx);
static void show_test_abort_confirm_popup(void);
static bool detail_test_effective_running(const HwGroupData& g);
static void update_detail_play_button_visual(void);
static void close_homework_detail_page(void);
static void show_homework_detail_page(int group_idx);
static void show_test_perform_screen(int group_idx);
static void close_test_perform_screen(void);
static void show_test_end_popup(void);
static void close_test_end_popup(void);
static void show_entry_hub_overlay(uint8_t page_idx = 1);
static void set_hub_pager_visible(bool visible);
static void close_student_info_screen(bool show_entry_hub);
static void show_student_info_screen(void);
static void show_stopwatch_screen(void);
static void close_stopwatch_screen(bool show_hub);
static void show_bind_confirm_popup(const char* student_id, const char* student_name);

extern const lv_img_dsc_t academy_logo;

void ui_port_show_boot_status(void) {
  if (s_boot_status_overlay && lv_obj_is_valid(s_boot_status_overlay)) return;
  ui_theme_load();  // 로딩 화면은 ui_port_init 보다 먼저 뜰 수 있다
  const UiPalette& pal = ui_pal();
  lv_obj_t* parent = s_stage && lv_obj_is_valid(s_stage) ? s_stage : lv_scr_act();
  s_boot_status_overlay = lv_obj_create(parent);
  lv_obj_set_size(s_boot_status_overlay, lv_pct(100), lv_pct(100));
  lv_obj_align(s_boot_status_overlay, LV_ALIGN_TOP_LEFT, 0, 0);
  lv_obj_set_style_bg_color(s_boot_status_overlay, lv_color_hex(pal.surface_base), 0);
  lv_obj_set_style_bg_opa(s_boot_status_overlay, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_boot_status_overlay, 0, 0);
  lv_obj_set_style_radius(s_boot_status_overlay, 0, 0);
  lv_obj_set_style_pad_all(s_boot_status_overlay, 8, 0);
  lv_obj_set_style_pad_row(s_boot_status_overlay, 0, 0);
  lv_obj_set_flex_flow(s_boot_status_overlay, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_boot_status_overlay, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  lv_obj_clear_flag(s_boot_status_overlay, LV_OBJ_FLAG_SCROLLABLE);

  // 워치의 활동 고리처럼, 로고를 감싼 고리가 진행률만큼 초록으로 찬다.
  lv_obj_t* ring_box = lv_obj_create(s_boot_status_overlay);
  lv_obj_set_size(ring_box, 128, 128);
  lv_obj_set_style_bg_opa(ring_box, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(ring_box, 0, 0);
  lv_obj_set_style_pad_all(ring_box, 0, 0);
  lv_obj_clear_flag(ring_box, LV_OBJ_FLAG_SCROLLABLE);

  s_boot_progress_bar = lv_arc_create(ring_box);
  lv_obj_set_size(s_boot_progress_bar, 128, 128);
  lv_obj_center(s_boot_progress_bar);
  lv_arc_set_rotation(s_boot_progress_bar, 270);
  lv_arc_set_bg_angles(s_boot_progress_bar, 0, 360);
  lv_arc_set_range(s_boot_progress_bar, 0, 100);
  lv_arc_set_value(s_boot_progress_bar, 5);
  lv_obj_remove_style(s_boot_progress_bar, NULL, LV_PART_KNOB);
  lv_obj_clear_flag(s_boot_progress_bar, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_set_style_arc_width(s_boot_progress_bar, 6, LV_PART_MAIN);
  lv_obj_set_style_arc_width(s_boot_progress_bar, 6, LV_PART_INDICATOR);
  lv_obj_set_style_arc_color(s_boot_progress_bar, lv_color_hex(pal.surface_field), LV_PART_MAIN);
  lv_obj_set_style_arc_color(s_boot_progress_bar, lv_color_hex(pal.accent), LV_PART_INDICATOR);
  lv_obj_set_style_arc_rounded(s_boot_progress_bar, true, LV_PART_INDICATOR);

  lv_obj_t* logo_shell = lv_obj_create(ring_box);
  lv_obj_set_size(logo_shell, 100, 100);
  lv_obj_center(logo_shell);
  lv_obj_set_style_radius(logo_shell, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(logo_shell, lv_color_hex(0xFFFFFF), 0);
  lv_obj_set_style_bg_opa(logo_shell, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(logo_shell, 0, 0);
  lv_obj_set_style_pad_all(logo_shell, 0, 0);
  lv_obj_clear_flag(logo_shell, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* logo = lv_img_create(logo_shell);
  lv_img_set_src(logo, &academy_logo);
  lv_img_set_zoom(logo, 169);
  lv_obj_center(logo);

  lv_obj_t* name = lv_label_create(s_boot_status_overlay);
  lv_obj_set_style_text_color(name, lv_color_hex(pal.text), 0);
  lv_obj_set_style_text_font(name, &kakao_kr_24, 0);
  lv_label_set_text(name, u8"정현수학교습소");
  lv_obj_set_style_pad_top(name, 12, 0);

  s_boot_status_label = lv_label_create(s_boot_status_overlay);
  lv_obj_set_style_text_color(s_boot_status_label, lv_color_hex(pal.text_sub), 0);
  lv_obj_set_style_text_font(s_boot_status_label, &kakao_kr_16, 0);
  lv_label_set_long_mode(s_boot_status_label, LV_LABEL_LONG_WRAP);
  lv_obj_set_width(s_boot_status_label, 280);
  lv_obj_set_style_text_align(s_boot_status_label, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_pad_top(s_boot_status_label, 4, 0);
  lv_label_set_text(s_boot_status_label, u8"준비 중...");

  lv_obj_move_foreground(s_boot_status_overlay);
  screensaver_attach_activity(s_boot_status_overlay);
}

void ui_port_update_boot_status(const char* status, int progress) {
  if (!s_boot_status_overlay || !lv_obj_is_valid(s_boot_status_overlay)) ui_port_show_boot_status();
  if (s_boot_status_label && lv_obj_is_valid(s_boot_status_label)) {
    lv_label_set_text(s_boot_status_label, status ? status : "");
  }
  if (s_boot_progress_bar && lv_obj_is_valid(s_boot_progress_bar)) {
    if (progress < 0) progress = 0;
    if (progress > 100) progress = 100;
    lv_arc_set_value(s_boot_progress_bar, progress);
  }
}

void ui_port_hide_boot_status(void) {
  if (s_boot_status_overlay && lv_obj_is_valid(s_boot_status_overlay)) {
    lv_obj_del(s_boot_status_overlay);
  }
  s_boot_status_overlay = nullptr;
  s_boot_status_label = nullptr;
  s_boot_progress_bar = nullptr;
}
static void show_complete_overlay(void);
static void close_complete_overlay(void);
static void hw_perform_card_action(int group_idx);
static void show_main_first_popup(int group_idx);
static void close_main_first_popup(void);
static void show_homework_check_first_popup(void);
static void close_homework_check_first_popup(void);
static void show_pin_page(const char* student_id, const char* student_name, bool pin_set);
static void close_pin_page(void);
static void close_login_overlay(void);
static void begin_bind_request(const char* student_id, const char* student_name, const char* pin);
static void show_center_toast(const char* msg, uint32_t ms);
static void populate_student_info_container(lv_obj_t* target, bool include_back_header);
static void build_homeworks_ui_internal(void);
static void show_homework_child_list_page(int group_idx);
static void close_homework_child_list_page(bool animated);
static void bottom_sheet_drag_cb(lv_event_t* e);
static void update_battery_widget(void);
static lv_obj_t* battery_glyph_create(lv_obj_t* parent, uint32_t frame_color);
static void battery_glyph_set(lv_obj_t* g, int level, bool charging, uint32_t normal_color);
static void update_hub_battery(void);
static void hub_clock_timer_cb(lv_timer_t* timer);
static void hide_snackbar(void);
static void show_snackbar_ota(void);
static void show_ota_restart_dialog(void);
static void show_hw_add_menu_page(void);
static void close_hw_add_menu_page(void);
static void close_hw_add_menu_page_animated(void);
static void ui_port_try_open_pending_homework_detail(void);
static void switch_homework_page(uint8_t page_idx, bool animated);
static void snackbar_clicked_cb(lv_event_t* e) {
  (void)e;
  if (s_snackbar_type == 1) {
    uint32_t now = millis();
    if (now < s_snackbar_click_enable_after_ms) return;
    // 완료 예정은 카드에 남긴다. 일반 확인만 대기로 보내고, 알림은 한 번에 끈다.
    if (s_groups) {
      for (uint8_t i = 0; i < s_group_cnt; i++) {
        if (s_groups[i].phase != 4 || s_groups[i].pending_complete) continue;
        (void)fw_publish_group_transition(s_groups[i].group_id, 4);
      }
    }
    s_phase4_alarm_muted = true;
    g_should_vibrate_phase4 = false;
    hide_snackbar();
  } else if (s_snackbar_type == 3) {
    uint32_t now = millis();
    if (now < s_snackbar_click_enable_after_ms) return;
    show_ota_restart_dialog();
  } else if (s_snackbar_type == 4) {
    hide_snackbar();
  }
}

static void show_snackbar_phase4(int count, uint32_t color) {
  if (!s_snackbar || !lv_obj_is_valid(s_snackbar)) return;
  s_snackbar_type = 1;
  s_snackbar_click_enable_after_ms = millis() + 300;
  lv_obj_set_style_border_color(s_snackbar, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(s_snackbar, 1, 0);
  char buf[32];
  snprintf(buf, sizeof(buf), u8"확인 과제 %d건", count);
  if (s_snackbar_lbl) {
    lv_label_set_text(s_snackbar_lbl, buf);
    lv_obj_set_style_text_color(s_snackbar_lbl, lv_color_white(), 0);
    lv_obj_align(s_snackbar_lbl, LV_ALIGN_LEFT_MID, 14, 0);
  }
  if (s_snackbar_dot) {
    lv_obj_set_style_bg_color(s_snackbar_dot, lv_color_hex(color), 0);
    lv_obj_clear_flag(s_snackbar_dot, LV_OBJ_FLAG_HIDDEN);
  }
  lv_obj_clear_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_snackbar);
  lv_obj_align(s_snackbar, LV_ALIGN_TOP_MID, 0, ui_snack_y());
}

static void show_snackbar_ota(void) {
  if (!s_snackbar || !lv_obj_is_valid(s_snackbar)) return;
  s_snackbar_type = 3;
  s_snackbar_click_enable_after_ms = millis() + 300;
  lv_obj_set_style_border_color(s_snackbar, lv_color_hex(0x1E88E5), 0);
  lv_obj_set_style_border_width(s_snackbar, 1, 0);
  if (s_snackbar_lbl) {
    lv_label_set_text(s_snackbar_lbl, u8"업데이트 있음");
    lv_obj_set_style_text_color(s_snackbar_lbl, lv_color_white(), 0);
    lv_obj_align(s_snackbar_lbl, LV_ALIGN_LEFT_MID, 14, 0);
  }
  if (s_snackbar_dot) {
    lv_obj_set_style_bg_color(s_snackbar_dot, lv_color_hex(0x1E88E5), 0);
    lv_obj_clear_flag(s_snackbar_dot, LV_OBJ_FLAG_HIDDEN);
  }
  lv_obj_clear_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_snackbar);
  lv_obj_align(s_snackbar, LV_ALIGN_TOP_MID, 0, ui_snack_y());
}

static void close_ota_restart_dialog(void) {
  if (s_ota_restart_popup && lv_obj_is_valid(s_ota_restart_popup)) {
    lv_obj_del(s_ota_restart_popup);
  }
  s_ota_restart_popup = nullptr;
}

static void show_ota_restart_dialog(void) {
  if (s_ota_restart_popup && lv_obj_is_valid(s_ota_restart_popup)) return;
  hide_snackbar();

  s_ota_restart_popup = lv_obj_create(lv_layer_top());
  lv_obj_set_size(s_ota_restart_popup, 288, 180);
  lv_obj_center(s_ota_restart_popup);
  lv_obj_set_style_bg_color(s_ota_restart_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_ota_restart_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_ota_restart_popup, 1, 0);
  lv_obj_set_style_border_color(s_ota_restart_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_ota_restart_popup);
  lv_obj_set_style_pad_row(s_ota_restart_popup, 10, 0);
  lv_obj_clear_flag(s_ota_restart_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_ota_restart_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_ota_restart_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_ota_restart_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"업데이트를 위해\n다시 시작할까요?");

  lv_obj_t* row = lv_obj_create(s_ota_restart_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* cancel_btn = lv_btn_create(row);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(cancel_btn);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_ota_restart_dialog();
    show_snackbar_ota();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* confirm_btn = lv_btn_create(row);
  lv_obj_set_size(confirm_btn, 124, 44);
  style_pill_confirm(confirm_btn);
  lv_obj_set_style_border_width(confirm_btn, 0, 0);
  lv_obj_t* confirm_lbl = lv_label_create(confirm_btn);
  lv_obj_set_style_text_font(confirm_lbl, &kakao_kr_16, 0);
  lv_label_set_text(confirm_lbl, u8"재시작");
  lv_obj_center(confirm_lbl);
  lv_obj_add_event_cb(confirm_btn, [](lv_event_t* e) {
    (void)e;
    close_ota_restart_dialog();
    fw_prepare_update_restart();
    ESP.restart();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_move_foreground(s_ota_restart_popup);
}

void ui_port_notify_ota_scheduled(void) {
  s_ota_notice_pending = true;
}

void ui_port_poll_ota_notice(void) {
  if (!s_ota_notice_pending) return;
  if (!s_snackbar || !lv_obj_is_valid(s_snackbar)) return;
  s_ota_notice_pending = false;
  show_snackbar_ota();
}

static void show_snackbar_rest(void) {
  if (!s_snackbar || !lv_obj_is_valid(s_snackbar)) return;
  s_snackbar_type = 2;
  s_rest_mode = true;
  lv_obj_set_style_border_color(s_snackbar, lv_color_hex(ui_pal().accent), 0);
  lv_obj_set_style_border_width(s_snackbar, 1, 0);
  if (s_snackbar_lbl) {
    lv_label_set_text(s_snackbar_lbl, u8"휴식 중");
    lv_obj_set_style_text_color(s_snackbar_lbl, lv_color_hex(ui_pal().accent), 0);
    lv_obj_align(s_snackbar_lbl, LV_ALIGN_LEFT_MID, 2, 0);
  }
  if (s_snackbar_dot) lv_obj_add_flag(s_snackbar_dot, LV_OBJ_FLAG_HIDDEN);
  lv_obj_clear_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_snackbar);
  lv_obj_align(s_snackbar, LV_ALIGN_TOP_MID, 0, ui_snack_y());
}

static lv_timer_t* s_notice_timer = nullptr;
static portMUX_TYPE s_notice_mux = portMUX_INITIALIZER_UNLOCKED;
static volatile bool s_notice_pending = false;
static char s_notice_pending_text[64];

static void show_snackbar_notice(const char* text) {
  if (!s_snackbar || !lv_obj_is_valid(s_snackbar) || !text || !text[0]) return;
  if (s_notice_timer) { lv_timer_del(s_notice_timer); s_notice_timer = nullptr; }
  s_snackbar_type = 4;
  lv_obj_set_style_border_color(s_snackbar, lv_color_hex(ui_pal().border), 0);
  lv_obj_set_style_border_width(s_snackbar, 1, 0);
  if (s_snackbar_lbl) {
    lv_label_set_text(s_snackbar_lbl, text);
    lv_obj_set_style_text_color(s_snackbar_lbl, lv_color_white(), 0);
    lv_obj_align(s_snackbar_lbl, LV_ALIGN_LEFT_MID, 8, 0);
  }
  if (s_snackbar_dot) lv_obj_add_flag(s_snackbar_dot, LV_OBJ_FLAG_HIDDEN);
  lv_obj_clear_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_snackbar);
  lv_obj_align(s_snackbar, LV_ALIGN_TOP_MID, 0, ui_snack_y());
  s_notice_timer = lv_timer_create([](lv_timer_t* t) {
    if (s_snackbar_type == 4) hide_snackbar();
    if (s_notice_timer == t) s_notice_timer = nullptr;
  }, 4000, nullptr);
  lv_timer_set_repeat_count(s_notice_timer, 1);
}

void ui_port_queue_notice(const char* text) {
  if (!text || !text[0]) return;
  portENTER_CRITICAL(&s_notice_mux);
  strncpy(s_notice_pending_text, text, sizeof(s_notice_pending_text) - 1);
  s_notice_pending_text[sizeof(s_notice_pending_text) - 1] = '\0';
  s_notice_pending = true;
  portEXIT_CRITICAL(&s_notice_mux);
}

void ui_port_poll_notices(void) {
  if (!s_notice_pending) return;
  char local[64];
  portENTER_CRITICAL(&s_notice_mux);
  strncpy(local, s_notice_pending_text, sizeof(local) - 1);
  local[sizeof(local) - 1] = '\0';
  s_notice_pending = false;
  portEXIT_CRITICAL(&s_notice_mux);
  show_snackbar_notice(local);
}

static void hide_snackbar(void) {
  if (!s_snackbar || !lv_obj_is_valid(s_snackbar)) return;
  s_snackbar_type = 0;
  s_snackbar_click_enable_after_ms = 0;
  lv_obj_add_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
}

static int find_child_check_cache_idx(const char* item_id) {
  if (!item_id || !item_id[0]) return -1;
  const int cap = (int)(sizeof(s_child_check_cache) / sizeof(s_child_check_cache[0]));
  for (int i = 0; i < cap; i++) {
    if (!s_child_check_cache[i].used) continue;
    if (strcmp(s_child_check_cache[i].item_id, item_id) == 0) return i;
  }
  return -1;
}

static bool get_child_check_cached(const char* item_id) {
  int idx = find_child_check_cache_idx(item_id);
  if (idx < 0) return false;
  return s_child_check_cache[idx].checked;
}

static void set_child_check_cached(const char* item_id, bool checked) {
  if (!item_id || !item_id[0]) return;
  int idx = find_child_check_cache_idx(item_id);
  if (idx < 0) {
    const int cap = (int)(sizeof(s_child_check_cache) / sizeof(s_child_check_cache[0]));
    for (int i = 0; i < cap; i++) {
      if (s_child_check_cache[i].used) continue;
      idx = i;
      s_child_check_cache[i].used = true;
      strncpy(s_child_check_cache[i].item_id, item_id, sizeof(s_child_check_cache[i].item_id) - 1);
      s_child_check_cache[i].item_id[sizeof(s_child_check_cache[i].item_id) - 1] = '\0';
      break;
    }
  }
  if (idx < 0) {
    idx = 0;
    s_child_check_cache[idx].used = true;
    strncpy(s_child_check_cache[idx].item_id, item_id, sizeof(s_child_check_cache[idx].item_id) - 1);
    s_child_check_cache[idx].item_id[sizeof(s_child_check_cache[idx].item_id) - 1] = '\0';
  }
  s_child_check_cache[idx].checked = checked;
}

static void apply_child_check_visual(lv_obj_t* box, lv_obj_t* mark, bool checked) {
  if (!box || !lv_obj_is_valid(box)) return;
  if (checked) {
    lv_obj_set_style_bg_color(box, lv_color_hex(ui_pal().accent), 0);
    lv_obj_set_style_border_color(box, lv_color_hex(ui_pal().accent), 0);
    if (mark && lv_obj_is_valid(mark)) lv_obj_clear_flag(mark, LV_OBJ_FLAG_HIDDEN);
  } else {
    lv_obj_set_style_bg_color(box, lv_color_hex(ui_pal().surface_panel), 0);
    lv_obj_set_style_border_color(box, lv_color_hex(ui_pal().text_sub), 0);
    if (mark && lv_obj_is_valid(mark)) lv_obj_add_flag(mark, LV_OBJ_FLAG_HIDDEN);
  }
}

static void child_check_toggle_cb(lv_event_t* e) {
  ChildCheckCtx* c = (ChildCheckCtx*)lv_event_get_user_data(e);
  if (!c) return;
  lv_event_code_t code = lv_event_get_code(e);
  if (code == LV_EVENT_PRESSED) {
    c->dragged = false;
    lv_indev_t* indev = lv_event_get_indev(e);
    if (indev) {
      lv_point_t p;
      lv_indev_get_point(indev, &p);
      c->press_x = p.x;
      c->press_y = p.y;
    }
    return;
  }
  if (code == LV_EVENT_PRESSING) {
    if (c->dragged) return;
    lv_indev_t* indev = lv_event_get_indev(e);
    if (!indev) return;
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    lv_coord_t dx = p.x - c->press_x;
    lv_coord_t dy = p.y - c->press_y;
    if (dx < 0) dx = -dx;
    if (dy < 0) dy = -dy;
    if (dx > TAP_MOVE_SLOP_PX || dy > TAP_MOVE_SLOP_PX) {
      c->dragged = true;
      suppress_tap_temporarily();
    }
    return;
  }
  if (code != LV_EVENT_CLICKED) return;
  if (c->dragged || is_tap_suppressed()) return;
  bool next = !get_child_check_cached(c->item_id);
  set_child_check_cached(c->item_id, next);
  apply_child_check_visual(c->box, c->mark, next);
}

static void child_check_ctx_delete_cb(lv_event_t* e) {
  if (lv_event_get_code(e) != LV_EVENT_DELETE) return;
  void* ud = lv_event_get_user_data(e);
  if (ud) free(ud);
}

static void attach_child_check_toggle(lv_obj_t* target, const char* item_id, lv_obj_t* box, lv_obj_t* mark) {
  if (!target || !item_id || !item_id[0]) return;
  ChildCheckCtx* cctx = (ChildCheckCtx*)malloc(sizeof(ChildCheckCtx));
  if (!cctx) return;
  strncpy(cctx->item_id, item_id, sizeof(cctx->item_id) - 1);
  cctx->item_id[sizeof(cctx->item_id) - 1] = '\0';
  cctx->box = box;
  cctx->mark = mark;
  cctx->press_x = 0;
  cctx->press_y = 0;
  cctx->dragged = false;
  lv_obj_add_event_cb(target, child_check_toggle_cb, LV_EVENT_PRESSED, cctx);
  lv_obj_add_event_cb(target, child_check_toggle_cb, LV_EVENT_PRESSING, cctx);
  lv_obj_add_event_cb(target, child_check_toggle_cb, LV_EVENT_CLICKED, cctx);
  lv_obj_add_event_cb(target, child_check_ctx_delete_cb, LV_EVENT_DELETE, cctx);
}

// Delayed restart helper so UI message can render before reboot
static void restart_app_timer_cb(lv_timer_t* timer) {
  (void)timer;
  ESP.restart();
}
static void anim_set_bg_gray(void* obj, int32_t v) {
  uint32_t g = ((uint32_t)v) & 0xFFu;
  uint32_t hex = (g << 16) | (g << 8) | g;
  lv_obj_set_style_bg_color((lv_obj_t*)obj, lv_color_hex(hex), 0);
}


static void refresh_list_cb(lv_event_t* e) {
  if (lv_event_get_code(e) != LV_EVENT_CLICKED) return;
  if (is_tap_suppressed()) return;
  uint32_t now = millis();
  if (now - s_last_refresh_ms < 800) return;
  s_last_refresh_ms = now;
  fw_publish_list_today();
}

// 목록 끝의 "새로고침". 워치 목록 끝에 붙는 가로로 긴 캡슐 버튼 모양이다.
static void append_refresh_button() {
  if (!s_list || !lv_obj_is_valid(s_list)) return;
  const UiPalette& pal = ui_pal();
  lv_obj_t* btn = lv_obj_create(s_list);
  lv_obj_set_width(btn, lv_pct(100));
  lv_obj_set_height(btn, 44);
  lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(btn, lv_color_hex(pal.surface_field), 0);
  lv_obj_set_style_bg_color(btn, lv_color_hex(pal.border), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(btn, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(btn, 0, 0);
  lv_obj_set_style_pad_all(btn, 0, 0);
  lv_obj_set_scrollbar_mode(btn, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(btn, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* lbl = lv_label_create(btn);
  lv_obj_set_style_text_color(lbl, lv_color_hex(pal.accent), 0);
  lv_obj_set_style_text_font(lbl, &kakao_kr_16, 0);
  lv_label_set_text(lbl, u8"새로고침");
  lv_obj_center(lbl);
  lv_obj_add_event_cb(btn, refresh_list_cb, LV_EVENT_CLICKED, NULL);
}

static void append_empty_message() {
  if (!s_list || !lv_obj_is_valid(s_list)) return;
  lv_obj_t* row = lv_obj_create(s_list);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 120);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 8, 0);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* lbl = lv_label_create(row);
  lv_obj_set_style_text_color(lbl, lv_color_hex(ui_pal().text_sub), 0);
  lv_obj_set_style_text_font(lbl, &kakao_kr_16, 0);
  lv_label_set_text(lbl, u8"등원 예정 학생이 없습니다.");
  lv_obj_center(lbl);
}

static void append_homework_empty_message(lv_obj_t* list, const char* message) {
  if (!list || !lv_obj_is_valid(list)) return;
  lv_obj_t* row = lv_obj_create(list);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 64);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 8, 0);
  lv_obj_t* lbl = lv_label_create(row);
  lv_obj_set_style_text_color(lbl, lv_color_hex(ui_pal().text_sub), 0);
  if (s_global_font) lv_obj_set_style_text_font(lbl, s_global_font, 0);
  lv_label_set_text(lbl, message);
  lv_obj_center(lbl);
}

static lv_obj_t* create_homework_list_page(lv_obj_t* parent, lv_coord_t x) {
  lv_obj_t* list = lv_obj_create(parent);
  lv_obj_set_size(list, lv_pct(100), lv_pct(100));
  lv_obj_set_pos(list, x, 0);
  lv_obj_set_style_bg_color(list, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(list, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(list, 0, 0);
  lv_obj_set_style_radius(list, 0, 0);
  lv_obj_set_style_pad_top(list, ui_is_round() ? ui_pad() : 8, 0);
  lv_obj_set_style_pad_left(list, ui_is_round() ? ui_side() : 8, 0);
  lv_obj_set_style_pad_right(list, ui_is_round() ? ui_side() : 8, 0);
  lv_obj_set_style_pad_bottom(list, ui_is_round() ? ui_pad() + 24 : 28, 0);
  lv_obj_set_flex_flow(list, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(list, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_START);
  lv_obj_set_style_pad_row(list, 8, 0);
  lv_obj_set_scroll_dir(list, LV_DIR_VER);
  lv_obj_set_scrollbar_mode(list, LV_SCROLLBAR_MODE_OFF);
  lv_obj_add_flag(list, LV_OBJ_FLAG_SCROLL_ELASTIC);
  lv_obj_add_flag(list, LV_OBJ_FLAG_SCROLL_MOMENTUM);
  lv_obj_set_style_anim_time(list, 180, 0);
  lv_obj_add_event_cb(list, list_scroll_activity_cb, LV_EVENT_SCROLL_BEGIN, NULL);
  lv_obj_add_event_cb(list, list_scroll_activity_cb, LV_EVENT_SCROLL_END, NULL);
  lv_obj_add_event_cb(list, homework_pages_gesture_cb, LV_EVENT_GESTURE, NULL);
  lv_obj_add_event_cb(list, homework_pages_swipe_cb, LV_EVENT_PRESSED, NULL);
  lv_obj_add_event_cb(list, homework_pages_swipe_cb, LV_EVENT_PRESSING, NULL);
  lv_obj_add_event_cb(list, homework_pages_swipe_cb, LV_EVENT_RELEASED, NULL);
  lv_obj_add_event_cb(list, homework_pages_swipe_cb, LV_EVENT_PRESS_LOST, NULL);
  lv_obj_add_flag(list, LV_OBJ_FLAG_EVENT_BUBBLE);
  extern void screensaver_attach_activity(lv_obj_t* root);
  screensaver_attach_activity(list);
  return list;
}

static lv_coord_t clamp_sheet_y(lv_coord_t y) {
  const lv_coord_t lo = ui_sheet_open_y();
  const lv_coord_t hi = ui_sheet_closed_y();
  if (y < lo) return lo;
  if (y > hi) return hi;
  return y;
}

static void set_bottom_sheet_position(lv_coord_t sheet_y) {
  if (!s_bottom_sheet || !s_bottom_handle) return;
  lv_coord_t clamped_sheet = clamp_sheet_y(sheet_y);
  lv_coord_t handle_y = clamped_sheet - 20;
  lv_obj_set_y(s_bottom_sheet, clamped_sheet);
  lv_obj_set_y(s_bottom_handle, handle_y);
}

static void anim_set_sheet_y(void* obj, int32_t v) {
  lv_obj_set_y((lv_obj_t*)obj, clamp_sheet_y((lv_coord_t)v));
}
static void anim_set_handle_y(void* obj, int32_t v) {
  lv_coord_t clamped = clamp_sheet_y((lv_coord_t)(v + 20)) - 20;
  lv_obj_set_y((lv_obj_t*)obj, clamped);
}

static void animate_bottom_sheet_to(bool open_target) {
  if (!s_bottom_sheet || !s_bottom_handle) return;
  lv_coord_t target_sheet = open_target ? ui_sheet_open_y() : ui_sheet_closed_y();
  lv_coord_t target_handle = target_sheet - 20;

  lv_anim_del(s_bottom_sheet, anim_set_sheet_y);
  lv_anim_del(s_bottom_handle, anim_set_handle_y);
  lv_anim_del(s_bottom_sheet, (lv_anim_exec_xcb_t)lv_obj_set_y);
  lv_anim_del(s_bottom_handle, (lv_anim_exec_xcb_t)lv_obj_set_y);

  lv_anim_t a1; lv_anim_init(&a1); lv_anim_set_var(&a1, s_bottom_sheet);
  lv_anim_set_time(&a1, 230); lv_anim_set_path_cb(&a1, lv_anim_path_ease_out);
  lv_anim_set_exec_cb(&a1, anim_set_sheet_y);
  lv_anim_set_values(&a1, clamp_sheet_y(lv_obj_get_y(s_bottom_sheet)), target_sheet);

  lv_anim_t a2; lv_anim_init(&a2); lv_anim_set_var(&a2, s_bottom_handle);
  lv_anim_set_time(&a2, 230); lv_anim_set_path_cb(&a2, lv_anim_path_ease_out);
  lv_anim_set_exec_cb(&a2, anim_set_handle_y);
  lv_anim_set_values(&a2, lv_obj_get_y(s_bottom_handle), target_handle);

  lv_anim_start(&a1);
  lv_anim_start(&a2);
  g_bottom_sheet_open = open_target;
}

static void handle_drag_end(lv_event_t* e) {
  (void)e;
  if (!s_bottom_sheet || !s_bottom_handle) return;
  lv_coord_t sheet_y = clamp_sheet_y(lv_obj_get_y(s_bottom_sheet));
  lv_coord_t threshold = (ui_sheet_open_y() + ui_sheet_closed_y()) / 2;
  animate_bottom_sheet_to(sheet_y < threshold);
}

static bool is_entry_hub_visible(void) {
  return s_entry_hub && lv_obj_is_valid(s_entry_hub) && !lv_obj_has_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN);
}

static void bottom_sheet_drag_cb(lv_event_t* e) {
  if (!s_bottom_sheet || !s_bottom_handle) return;
  if (is_entry_hub_visible()) return;
  lv_event_code_t code = lv_event_get_code(e);

  // 자식 버튼(홈/추가/질문) 클릭 시 드래그 가로채기 방지
  lv_obj_t* target = lv_event_get_target(e);
  lv_obj_t* current = lv_event_get_current_target(e);
  if (target != current && target != s_bottom_handle && target != s_bottom_sheet) {
    // 자식 위젯 터치 → 드래그 무시, 진행 중이면 정리
    if (s_sheet_dragging) {
      s_sheet_dragging = false;
      s_sheet_drag_moved = false;
    }
    return;
  }

  lv_indev_t* indev = lv_event_get_indev(e);
  if (!indev) return;
  lv_point_t p;
  lv_indev_get_point(indev, &p);

  if (code == LV_EVENT_PRESSED) {
    lv_anim_del(s_bottom_sheet, anim_set_sheet_y);
    lv_anim_del(s_bottom_handle, anim_set_handle_y);
    lv_anim_del(s_bottom_sheet, (lv_anim_exec_xcb_t)lv_obj_set_y);
    lv_anim_del(s_bottom_handle, (lv_anim_exec_xcb_t)lv_obj_set_y);
    s_sheet_dragging = true;
    s_sheet_drag_moved = false;
    s_drag_start_touch_y = p.y;
    s_drag_start_sheet_y = clamp_sheet_y(lv_obj_get_y(s_bottom_sheet));
    return;
  }

  if (code == LV_EVENT_PRESSING && s_sheet_dragging) {
    lv_coord_t delta = (lv_coord_t)(p.y - s_drag_start_touch_y);
    if (delta > 3 || delta < -3) s_sheet_drag_moved = true;
    lv_coord_t raw_y = s_drag_start_sheet_y + delta;
    set_bottom_sheet_position(raw_y);
    return;
  }

  if ((code == LV_EVENT_RELEASED || code == LV_EVENT_PRESS_LOST) && s_sheet_dragging) {
    s_sheet_dragging = false;
    if (s_sheet_drag_moved) {
      suppress_tap_temporarily();
      handle_drag_end(e);
    }
  }
}

void toggle_bottom_sheet(void) {
  if (!s_bottom_sheet || !s_bottom_handle) return;
  if (is_entry_hub_visible()) return;
  animate_bottom_sheet_to(!g_bottom_sheet_open);
}

static void add_menu_close_ready_cb(lv_anim_t* a) {
  (void)a;
  if (s_hw_add_menu_screen && lv_obj_is_valid(s_hw_add_menu_screen)) {
    lv_obj_del(s_hw_add_menu_screen);
  }
  s_hw_add_menu_screen = nullptr;
}

static void close_hw_add_menu_page(void) {
  if (s_hw_add_menu_screen && lv_obj_is_valid(s_hw_add_menu_screen)) {
    lv_anim_del(s_hw_add_menu_screen, (lv_anim_exec_xcb_t)lv_obj_set_x);
    lv_obj_del(s_hw_add_menu_screen);
  }
  s_hw_add_menu_screen = nullptr;
}

static void close_hw_add_menu_page_animated(void) {
  if (!s_hw_add_menu_screen || !lv_obj_is_valid(s_hw_add_menu_screen)) return;
  lv_anim_del(s_hw_add_menu_screen, (lv_anim_exec_xcb_t)lv_obj_set_x);
  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, s_hw_add_menu_screen);
  lv_anim_set_values(&a, lv_obj_get_x(s_hw_add_menu_screen), ui_w());
  lv_anim_set_time(&a, 220);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_x);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_out);
  lv_anim_set_ready_cb(&a, add_menu_close_ready_cb);
  lv_anim_start(&a);
}

static void show_hw_add_menu_page(void) {
  if (!s_stage || !lv_obj_is_valid(s_stage)) return;
  if (!s_homeworks_mode) return;
  if (s_hw_add_menu_screen && lv_obj_is_valid(s_hw_add_menu_screen)) {
    lv_obj_move_foreground(s_hw_add_menu_screen);
    return;
  }
  s_hw_add_menu_screen = lv_obj_create(s_stage);
  lv_obj_set_size(s_hw_add_menu_screen, ui_col_w(), ui_is_round() ? 240 : ui_h());
  lv_obj_set_pos(s_hw_add_menu_screen, ui_w(), ui_is_round() ? (ui_h() - 240) / 2 : 0);
  lv_obj_set_style_bg_color(s_hw_add_menu_screen, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_hw_add_menu_screen, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_hw_add_menu_screen, 0, 0);
  lv_obj_set_style_radius(s_hw_add_menu_screen, 0, 0);
  lv_obj_set_style_pad_all(s_hw_add_menu_screen, 0, 0);
  lv_obj_set_scrollbar_mode(s_hw_add_menu_screen, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_hw_add_menu_screen, LV_OBJ_FLAG_SCROLLABLE);
  if (s_global_font) lv_obj_set_style_text_font(s_hw_add_menu_screen, s_global_font, 0);

  lv_obj_t* header = lv_obj_create(s_hw_add_menu_screen);
  lv_obj_set_size(header, ui_col_w(), 40);
  lv_obj_set_pos(header, 0, 0);
  lv_obj_set_style_bg_opa(header, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(header, 0, 0);
  lv_obj_set_style_pad_all(header, 0, 0);

  lv_obj_t* back_btn = lv_btn_create(header);
  style_back_button(back_btn);
  place_back_button(back_btn);
  lv_obj_add_event_cb(back_btn, [](lv_event_t* e) {
    (void)e;
    close_hw_add_menu_page_animated();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* title = lv_label_create(header);
  lv_obj_set_style_text_font(title, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(title, u8"과제추가");
  lv_obj_align(title, LV_ALIGN_LEFT_MID, 56, 1);

  lv_obj_t* grid = lv_obj_create(s_hw_add_menu_screen);
  lv_obj_set_size(grid, ui_col_w(), 200);
  lv_obj_set_pos(grid, 0, 40);
  lv_obj_set_style_bg_opa(grid, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(grid, 0, 0);
  lv_obj_set_style_pad_all(grid, 0, 0);
  lv_obj_clear_flag(grid, LV_OBJ_FLAG_SCROLLABLE);

  const lv_coord_t r = 37;
  const lv_coord_t d = r * 2;
  const lv_coord_t col_gap = 18;
  const lv_coord_t row_gap = 16;
  const lv_coord_t block_w = 3 * d + 2 * col_gap;
  const lv_coord_t block_h = 2 * d + row_gap;
  const lv_coord_t x0 = (ui_col_w() - block_w) / 2;
  const lv_coord_t y0 = (lv_coord_t)((200 - block_h) / 2) - 4;
  int slot = 0;
  for (int row = 0; row < 2; row++) {
    for (int col = 0; col < 3; col++) {
      lv_coord_t cx = x0 + col * (d + col_gap);
      lv_coord_t cy = y0 + row * (d + row_gap);
      if (slot == 0) {
        lv_obj_t* b = lv_btn_create(grid);
        lv_obj_set_size(b, r * 2, r * 2);
        lv_obj_set_pos(b, cx, cy);
        lv_obj_set_style_radius(b, LV_RADIUS_CIRCLE, 0);
        lv_obj_set_style_bg_color(b, lv_color_hex(0x2A4A5C), 0);
        lv_obj_set_style_border_width(b, 0, 0);
        lv_obj_set_style_shadow_width(b, 0, 0);
        lv_obj_t* lb = lv_label_create(b);
        lv_obj_set_style_text_font(lb, &kakao_kr_16, 0);
        lv_obj_set_style_text_color(lb, lv_color_hex(ui_pal().text), 0);
        lv_label_set_text(lb, u8"서술");
        lv_obj_center(lb);
        lv_obj_add_event_cb(b, [](lv_event_t* e) {
          (void)e;
          close_hw_add_menu_page();
          fw_publish_create_descriptive_writing();
        }, LV_EVENT_CLICKED, NULL);
      } else {
        lv_obj_t* ph = lv_obj_create(grid);
        lv_obj_set_size(ph, r * 2, r * 2);
        lv_obj_set_pos(ph, cx, cy);
        lv_obj_set_style_radius(ph, LV_RADIUS_CIRCLE, 0);
        lv_obj_set_style_bg_color(ph, lv_color_hex(ui_pal().surface_field), 0);
        lv_obj_set_style_bg_opa(ph, LV_OPA_40, 0);
        lv_obj_set_style_border_width(ph, 0, 0);
        lv_obj_clear_flag(ph, LV_OBJ_FLAG_CLICKABLE);
      }
      slot++;
    }
  }

  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, s_hw_add_menu_screen);
  lv_anim_set_values(&a, ui_w(), ui_side());
  lv_anim_set_time(&a, 220);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_x);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_out);
  lv_anim_start(&a);

  screensaver_attach_activity(s_hw_add_menu_screen);
}

static void create_base_container() {
  ui_metrics_refresh();
  if (s_stage) return;
  lv_obj_t* scr = lv_scr_act();
  // 단일 루트(stage)로 평탄화해 불필요한 컨테이너 중첩 제거
  s_stage = lv_obj_create(scr);
  lv_obj_set_size(s_stage, lv_pct(100), lv_pct(100));
  lv_obj_set_style_bg_color(s_stage, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_stage, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_stage, 0, 0);
  lv_obj_set_style_radius(s_stage, 0, 0);
  lv_obj_set_style_pad_all(s_stage, 0, 0);
  lv_obj_set_scrollbar_mode(s_stage, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_stage, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_style_pad_all(s_stage, 0, 0);
  lv_obj_set_scrollbar_mode(s_stage, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_stage, LV_OBJ_FLAG_SCROLLABLE);
  if (s_global_font) lv_obj_set_style_text_font(s_stage, s_global_font, 0);
  // stage 하위 라벨에도 기본 폰트 전파
  lv_obj_set_style_text_font(s_stage, s_global_font, LV_PART_MAIN | LV_STATE_DEFAULT);
}

static void show_transient_notice(const char* message) {
  if (!message || !*message) return;
  lv_obj_t* popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(popup, 220, 90);
  lv_obj_center(popup);
  lv_obj_set_style_bg_color(popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(popup, LV_OPA_90, 0);
  lv_obj_set_style_border_width(popup, 0, 0);
  style_dialog_card(popup);
  lv_obj_clear_flag(popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* label = lv_label_create(popup);
  if (s_global_font) lv_obj_set_style_text_font(label, s_global_font, 0);
  lv_obj_set_style_text_color(label, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(label, message);
  lv_obj_center(label);

  lv_timer_t* close_timer = lv_timer_create([](lv_timer_t* t) {
    lv_obj_t* target = (lv_obj_t*)t->user_data;
    if (target && lv_obj_is_valid(target)) lv_obj_del(target);
    lv_timer_del(t);
  }, 1200, popup);
  lv_timer_set_repeat_count(close_timer, 1);
}

static void close_bind_confirm_popup(void) {
  if (s_bind_confirm_popup && lv_obj_is_valid(s_bind_confirm_popup)) {
    lv_obj_del(s_bind_confirm_popup);
  }
  s_bind_confirm_popup = nullptr;
  s_pending_bind_student_id = "";
  s_pending_bind_student_name = "";
}

static void close_raise_question_confirm_popup(void) {
  if (s_raise_question_confirm_popup && lv_obj_is_valid(s_raise_question_confirm_popup)) {
    lv_obj_del(s_raise_question_confirm_popup);
  }
  s_raise_question_confirm_popup = nullptr;
}

static void close_test_start_confirm_popup(void) {
  if (s_test_start_confirm_popup && lv_obj_is_valid(s_test_start_confirm_popup)) {
    lv_obj_del(s_test_start_confirm_popup);
  }
  s_test_start_confirm_popup = nullptr;
  s_test_start_popup_group_idx = -1;
}

static void close_test_abort_confirm_popup(void) {
  if (s_test_abort_confirm_popup && lv_obj_is_valid(s_test_abort_confirm_popup)) {
    lv_obj_del(s_test_abort_confirm_popup);
  }
  s_test_abort_confirm_popup = nullptr;
}

static void show_raise_question_confirm_popup(void) {
  if (s_raise_question_confirm_popup && lv_obj_is_valid(s_raise_question_confirm_popup)) return;

  s_raise_question_confirm_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_raise_question_confirm_popup, 288, 160);
  lv_obj_center(s_raise_question_confirm_popup);
  lv_obj_set_style_bg_color(s_raise_question_confirm_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_raise_question_confirm_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_raise_question_confirm_popup, 1, 0);
  lv_obj_set_style_border_color(s_raise_question_confirm_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_raise_question_confirm_popup);
  lv_obj_set_style_pad_row(s_raise_question_confirm_popup, 10, 0);
  lv_obj_clear_flag(s_raise_question_confirm_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_raise_question_confirm_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_raise_question_confirm_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_raise_question_confirm_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"질문 하고 싶어요.");

  lv_obj_t* row = lv_obj_create(s_raise_question_confirm_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_set_scrollbar_mode(row, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* cancel_btn = lv_btn_create(row);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(cancel_btn);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_raise_question_confirm_popup();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* confirm_btn = lv_btn_create(row);
  lv_obj_set_size(confirm_btn, 124, 44);
  style_pill_confirm(confirm_btn);
  lv_obj_set_style_border_width(confirm_btn, 0, 0);
  lv_obj_t* confirm_lbl = lv_label_create(confirm_btn);
  lv_obj_set_style_text_font(confirm_lbl, &kakao_kr_16, 0);
  lv_label_set_text(confirm_lbl, u8"확인");
  lv_obj_center(confirm_lbl);
  lv_obj_add_event_cb(confirm_btn, [](lv_event_t* e) {
    (void)e;
    close_raise_question_confirm_popup();
    fw_publish_raise_question();
  }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_raise_question_confirm_popup);
}

static void show_test_start_confirm_popup(int group_idx) {
  if (group_idx < 0 || group_idx >= s_group_cnt) return;
  if (s_test_start_confirm_popup && lv_obj_is_valid(s_test_start_confirm_popup)) return;

  s_test_start_popup_group_idx = group_idx;
  const HwGroupData& g = s_groups[group_idx];
  char msgbuf[128];
  if (g.time_limit_minutes > 0) {
    snprintf(msgbuf, sizeof(msgbuf), u8"제한 시간 %d분입니다.\n시작할까요?", (int)g.time_limit_minutes);
  } else {
    snprintf(msgbuf, sizeof(msgbuf), u8"제한 시간이 없습니다.\n시작할까요?");
  }

  s_test_start_confirm_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_test_start_confirm_popup, 288, 160);
  lv_obj_center(s_test_start_confirm_popup);
  lv_obj_set_style_bg_color(s_test_start_confirm_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_test_start_confirm_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_test_start_confirm_popup, 1, 0);
  lv_obj_set_style_border_color(s_test_start_confirm_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_test_start_confirm_popup);
  lv_obj_set_style_pad_row(s_test_start_confirm_popup, 10, 0);
  lv_obj_clear_flag(s_test_start_confirm_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_test_start_confirm_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_test_start_confirm_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_test_start_confirm_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, msgbuf);

  lv_obj_t* row = lv_obj_create(s_test_start_confirm_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_set_scrollbar_mode(row, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* cancel_btn = lv_btn_create(row);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(cancel_btn);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_test_start_confirm_popup();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* confirm_btn = lv_btn_create(row);
  lv_obj_set_size(confirm_btn, 124, 44);
  style_pill_confirm(confirm_btn);
  lv_obj_set_style_border_width(confirm_btn, 0, 0);
  lv_obj_t* confirm_lbl = lv_label_create(confirm_btn);
  lv_obj_set_style_text_font(confirm_lbl, &kakao_kr_16, 0);
  lv_label_set_text(confirm_lbl, u8"확인");
  lv_obj_center(confirm_lbl);
  lv_obj_add_event_cb(confirm_btn, [](lv_event_t* e) {
    (void)e;
    int idx = s_test_start_popup_group_idx;
    close_test_start_confirm_popup();
    if (idx < 0 || idx >= s_group_cnt) return;
    HwGroupData& grp = s_groups[idx];
    Serial.printf("[TEST] start confirm group=%s idx=%d\n", grp.group_id, idx);
    // 수행 시작을 서버에 보내되, 발행 결과와 무관하게 수행화면으로 진입한다.
    // (발행 실패/지연으로 화면 진입이 막히던 문제 방지 — 카운트다운은 서버 갱신 시 동기화)
    (void)fw_publish_group_transition(grp.group_id, 1);
    show_test_perform_screen(idx);
  }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_test_start_confirm_popup);
}

static void show_test_abort_confirm_popup(void) {
  if (s_test_abort_confirm_popup && lv_obj_is_valid(s_test_abort_confirm_popup)) return;
  if (s_detail_group_idx < 0 || s_detail_group_idx >= s_group_cnt) return;

  s_test_abort_confirm_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_test_abort_confirm_popup, 288, 160);
  lv_obj_center(s_test_abort_confirm_popup);
  lv_obj_set_style_bg_color(s_test_abort_confirm_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_test_abort_confirm_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_test_abort_confirm_popup, 1, 0);
  lv_obj_set_style_border_color(s_test_abort_confirm_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_test_abort_confirm_popup);
  lv_obj_set_style_pad_row(s_test_abort_confirm_popup, 10, 0);
  lv_obj_clear_flag(s_test_abort_confirm_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_test_abort_confirm_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_test_abort_confirm_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_test_abort_confirm_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"중단하면 자동 제출 단계로\n이동합니다. 계속할까요?");

  lv_obj_t* row = lv_obj_create(s_test_abort_confirm_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_set_scrollbar_mode(row, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* cancel_btn = lv_btn_create(row);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(cancel_btn);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_test_abort_confirm_popup();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* confirm_btn = lv_btn_create(row);
  lv_obj_set_size(confirm_btn, 124, 44);
  style_pill_confirm(confirm_btn);
  lv_obj_set_style_border_width(confirm_btn, 0, 0);
  lv_obj_t* confirm_lbl = lv_label_create(confirm_btn);
  lv_obj_set_style_text_font(confirm_lbl, &kakao_kr_16, 0);
  lv_label_set_text(confirm_lbl, u8"확인");
  lv_obj_center(confirm_lbl);
  lv_obj_add_event_cb(confirm_btn, [](lv_event_t* e) {
    (void)e;
    int idx = s_detail_group_idx;
    close_test_abort_confirm_popup();
    if (idx < 0 || idx >= s_group_cnt) return;
    HwGroupData& grp = s_groups[idx];
    if (fw_publish_group_transition(grp.group_id, 99)) {
      close_homework_detail_page();
      close_test_perform_screen();
    }
  }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_test_abort_confirm_popup);
}

void close_complete_overlay(void) {
  if (s_complete_timeout_timer) { lv_timer_del(s_complete_timeout_timer); s_complete_timeout_timer = nullptr; }
  if (s_complete_overlay && lv_obj_is_valid(s_complete_overlay)) lv_obj_del(s_complete_overlay);
  s_complete_overlay = nullptr;
  s_complete_group_id[0] = '\0';
  s_complete_shown_ms = 0;
}

static void complete_overlay_timeout_cb(lv_timer_t* t) {
  s_complete_timeout_timer = nullptr;
  lv_timer_del(t);
  if (s_complete_overlay && lv_obj_is_valid(s_complete_overlay)) lv_obj_del(s_complete_overlay);
  s_complete_overlay = nullptr;
  s_complete_group_id[0] = '\0';
  s_complete_shown_ms = 0;
}

void show_complete_overlay(void) {
  extern const lv_font_t kakao_kr_16;
  close_complete_overlay();
  s_complete_shown_ms = millis();

  s_complete_overlay = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_complete_overlay, ui_w(), ui_h());
  lv_obj_set_pos(s_complete_overlay, 0, 0);
  lv_obj_set_style_bg_color(s_complete_overlay, lv_color_hex(0x000000), 0);
  lv_obj_set_style_bg_opa(s_complete_overlay, LV_OPA_60, 0);
  lv_obj_set_style_border_width(s_complete_overlay, 0, 0);
  lv_obj_set_style_radius(s_complete_overlay, 0, 0);
  lv_obj_clear_flag(s_complete_overlay, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* card = lv_obj_create(s_complete_overlay);
  lv_obj_set_size(card, 264, 112);
  lv_obj_center(card);
  lv_obj_set_style_bg_color(card, lv_color_hex(ui_pal().surface_panel), 0);
  style_dialog_card(card);
  lv_obj_clear_flag(card, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* l = lv_label_create(card);
  lv_obj_set_style_text_font(l, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(l, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_width(l, 220);
  lv_obj_set_style_text_align(l, LV_TEXT_ALIGN_CENTER, 0);
  lv_label_set_long_mode(l, LV_LABEL_LONG_WRAP);
  lv_label_set_text(l, u8"과제가 완료 됐어요.\n수고했어요 :)");
  lv_obj_center(l);

  // 완료 안내는 고정 시간 표시 후 자동으로 닫는다 (카드는 이미 목록에서 사라진 상태).
  s_complete_timeout_timer = lv_timer_create(complete_overlay_timeout_cb, 2500, nullptr);
  lv_timer_set_repeat_count(s_complete_timeout_timer, 1);
  screensaver_attach_activity(lv_scr_act());
}

static void finish_logout(bool print_notice) {
  lv_obj_t* popup = lv_obj_create(lv_layer_top());
  lv_obj_set_size(popup, 288, 112);
  lv_obj_center(popup);
  style_dialog_card(popup);
  lv_obj_set_style_bg_color(popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(popup, 1, 0);
  lv_obj_set_style_border_color(popup, lv_color_hex(ui_pal().border), 0);
  lv_obj_set_style_shadow_width(popup, 0, 0);
  lv_obj_clear_flag(popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* msg_lbl = lv_label_create(popup);
  lv_obj_set_style_text_font(msg_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg_lbl, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(msg_lbl, u8"오늘도 수고했어!");
  lv_obj_center(msg_lbl);
  fw_publish_unbind(print_notice);
  lv_timer_t* restart_timer = lv_timer_create(restart_app_timer_cb, 1800, NULL);
  lv_timer_set_repeat_count(restart_timer, 1);
}

static void show_logout_notice_popup(void) {
  lv_obj_t* popup = lv_obj_create(lv_layer_top());
  lv_obj_set_size(popup, 288, 180);
  lv_obj_center(popup);
  style_dialog_card(popup);
  lv_obj_set_style_bg_color(popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(popup, 1, 0);
  lv_obj_set_style_border_color(popup, lv_color_hex(ui_pal().border), 0);
  lv_obj_set_style_shadow_width(popup, 0, 0);
  lv_obj_clear_flag(popup, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* msg = lv_label_create(popup);
  lv_obj_set_width(msg, 252);
  lv_obj_align(msg, LV_ALIGN_TOP_MID, 0, 16);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"알림장을 인쇄할까요?");

  lv_obj_t* skip_btn = lv_btn_create(popup);
  lv_obj_set_size(skip_btn, 124, 44);
  lv_obj_align(skip_btn, LV_ALIGN_BOTTOM_LEFT, 0, 0);
  lv_obj_set_style_radius(skip_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(skip_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(skip_btn, 0, 0);
  style_flat_button(skip_btn);
  lv_obj_t* skip_lbl = lv_label_create(skip_btn);
  lv_obj_set_style_text_font(skip_lbl, &kakao_kr_16, 0);
  lv_label_set_text(skip_lbl, u8"인쇄 안 함");
  lv_obj_center(skip_lbl);
  lv_obj_add_event_cb(skip_btn, [](lv_event_t* e) {
    lv_obj_t* box = lv_obj_get_parent(lv_event_get_target(e));
    if (box && lv_obj_is_valid(box)) lv_obj_del(box);
    finish_logout(false);
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* print_btn = lv_btn_create(popup);
  lv_obj_set_size(print_btn, 124, 44);
  lv_obj_align(print_btn, LV_ALIGN_BOTTOM_RIGHT, 0, 0);
  style_pill_confirm(print_btn);
  lv_obj_t* print_lbl = lv_label_create(print_btn);
  lv_obj_set_style_text_font(print_lbl, &kakao_kr_16, 0);
  lv_label_set_text(print_lbl, u8"인쇄");
  lv_obj_center(print_lbl);
  lv_obj_add_event_cb(print_btn, [](lv_event_t* e) {
    lv_obj_t* box = lv_obj_get_parent(lv_event_get_target(e));
    if (box && lv_obj_is_valid(box)) lv_obj_del(box);
    finish_logout(true);
  }, LV_EVENT_CLICKED, NULL);
}

static void close_student_info_screen(bool show_entry_hub) {
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) {
    lv_obj_del(s_student_info_screen);
  }
  s_student_info_screen = nullptr;
  if (show_entry_hub) show_entry_hub_overlay();
}

static void populate_student_info_container(lv_obj_t* target, bool include_back_header) {
  if (!target || !lv_obj_is_valid(target)) return;
  const UiPalette& pal = ui_pal();
  lv_obj_clean(target);
  lv_obj_set_style_bg_color(target, lv_color_hex(pal.surface_base), 0);
  lv_obj_set_style_bg_opa(target, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(target, 0, 0);
  lv_obj_set_style_radius(target, 0, 0);
  lv_obj_set_style_pad_hor(target, 8, 0);
  lv_obj_set_style_pad_top(target, 0, 0);
  lv_obj_set_style_pad_bottom(target, 8, 0);
  lv_obj_set_style_pad_row(target, 4, 0);
  lv_obj_set_scrollbar_mode(target, LV_SCROLLBAR_MODE_OFF);
  lv_obj_set_style_width(target, 0, LV_PART_SCROLLBAR);
  lv_obj_set_style_bg_opa(target, LV_OPA_TRANSP, LV_PART_SCROLLBAR);
  lv_obj_clear_flag(target, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(target, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(target, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_START);

  if (include_back_header) {
    make_page_header(target, u8"정보", [](lv_event_t* e) {
      (void)e;
      close_student_info_screen(true);
    });
    // 떠 있는 머리 아래로 내용이 오도록 자리만 차지하는 빈 칸.
    lv_obj_t* gap = lv_obj_create(target);
    lv_obj_set_size(gap, 1, kPageHeaderH - 4);
    lv_obj_set_style_bg_opa(gap, LV_OPA_TRANSP, 0);
    lv_obj_set_style_border_width(gap, 0, 0);
    lv_obj_clear_flag(gap, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_clear_flag(gap, LV_OBJ_FLAG_CLICKABLE);
  }

  // 이름·학교를 한 장의 카드에 담는다.
  lv_obj_t* card = lv_obj_create(target);
  lv_obj_set_width(card, lv_pct(100));
  lv_obj_set_height(card, 84);
  lv_obj_set_flex_align(card, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_START);
  lv_obj_set_style_radius(card, 20, 0);
  lv_obj_set_style_bg_color(card, lv_color_hex(pal.surface_panel), 0);
  lv_obj_set_style_bg_opa(card, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(card, 0, 0);
  lv_obj_set_style_pad_hor(card, 16, 0);
  lv_obj_set_style_pad_ver(card, 0, 0);
  lv_obj_set_style_pad_row(card, 4, 0);
  lv_obj_set_flex_flow(card, LV_FLEX_FLOW_COLUMN);
  lv_obj_clear_flag(card, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(card, LV_OBJ_FLAG_CLICKABLE);

  lv_obj_t* name_lbl = lv_label_create(card);
  lv_obj_set_style_text_font(name_lbl, &kakao_kr_24, 0);
  lv_obj_set_style_text_color(name_lbl, lv_color_hex(pal.text), 0);
  lv_label_set_text(name_lbl, s_student_name_cache.c_str());

  lv_obj_t* sg = lv_label_create(card);
  lv_obj_set_style_text_color(sg, lv_color_hex(pal.text_sub), 0);
  lv_obj_set_style_text_font(sg, &kakao_kr_16, 0);
  char line2[128];
  if (s_student_school_cache.length() > 0 && s_student_grade_cache >= 0) {
    snprintf(line2, sizeof(line2), u8"%s · %d학년", s_student_school_cache.c_str(), s_student_grade_cache);
  } else if (s_student_school_cache.length() > 0) {
    snprintf(line2, sizeof(line2), "%s", s_student_school_cache.c_str());
  } else if (s_student_grade_cache >= 0) {
    snprintf(line2, sizeof(line2), u8"%d학년", s_student_grade_cache);
  } else {
    snprintf(line2, sizeof(line2), u8"—");
  }
  lv_label_set_text(sg, line2);

  lv_obj_t* spacer2 = lv_obj_create(target);
  lv_obj_set_width(spacer2, lv_pct(100));
  lv_obj_set_height(spacer2, 0);
  lv_obj_set_flex_grow(spacer2, 1);
  lv_obj_set_style_bg_opa(spacer2, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(spacer2, 0, 0);
  lv_obj_set_style_outline_width(spacer2, 0, 0);
  lv_obj_clear_flag(spacer2, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(spacer2, LV_OBJ_FLAG_CLICKABLE);

  // 로그아웃: 회색 캡슐에 빨간 글자(되돌릴 수 없는 동작 표시).
  lv_obj_t* logout_btn = lv_btn_create(target);
  lv_obj_set_size(logout_btn, lv_pct(100), 44);
  lv_obj_set_style_radius(logout_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(logout_btn, lv_color_hex(pal.surface_field), 0);
  lv_obj_set_style_bg_color(logout_btn, lv_color_hex(pal.border), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(logout_btn, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(logout_btn, 0, 0);
  style_flat_button(logout_btn);
  lv_obj_t* logout_lbl = lv_label_create(logout_btn);
  lv_obj_set_style_text_font(logout_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(logout_lbl, lv_color_hex(0xFF3B30), 0);
  lv_label_set_text(logout_lbl, u8"로그아웃");
  lv_obj_center(logout_lbl);
  lv_obj_add_event_cb(logout_btn, [](lv_event_t* e) {
    (void)e;
    show_logout_notice_popup();
  }, LV_EVENT_CLICKED, NULL);
}

// ─── Stopwatch ───

static void sw_format_time(uint32_t ms, char* buf, size_t len) {
  uint32_t total_cs = ms / 10;
  uint32_t cs = total_cs % 100;
  uint32_t total_sec = ms / 1000;
  uint32_t sec = total_sec % 60;
  uint32_t min = total_sec / 60;
  snprintf(buf, len, "%02lu:%02lu.%02lu", (unsigned long)min, (unsigned long)sec, (unsigned long)cs);
}

static void sw_update_display(void) {
  if (!s_sw_digits[0] || !lv_obj_is_valid(s_sw_digits[0])) return;
  uint32_t elapsed = s_sw_elapsed_ms;
  if (s_sw_running) elapsed += (lv_tick_get() - s_sw_start_tick);
  uint32_t total_cs = elapsed / 10;
  uint32_t cs = total_cs % 100;
  uint32_t total_sec = elapsed / 1000;
  uint32_t sec = total_sec % 60;
  uint32_t min = total_sec / 60;
  char d[2] = {0, 0};
  d[0] = '0' + (min / 10) % 10;  lv_label_set_text(s_sw_digits[0], d);
  d[0] = '0' + min % 10;         lv_label_set_text(s_sw_digits[1], d);
  d[0] = '0' + sec / 10;         lv_label_set_text(s_sw_digits[3], d);
  d[0] = '0' + sec % 10;         lv_label_set_text(s_sw_digits[4], d);
  d[0] = '0' + cs / 10;          lv_label_set_text(s_sw_digits[6], d);
  d[0] = '0' + cs % 10;          lv_label_set_text(s_sw_digits[7], d);
}

static void sw_timer_cb(lv_timer_t* t) {
  (void)t;
  sw_update_display();
}

static void sw_update_buttons(void);
static uint32_t s_sw_last_lap_ms = 0;

static void sw_start(void) {
  s_sw_start_tick = lv_tick_get();
  s_sw_running = true;
  if (!s_sw_timer) {
    s_sw_timer = lv_timer_create(sw_timer_cb, 50, NULL);
    lv_timer_set_repeat_count(s_sw_timer, -1);
  }
  sw_update_buttons();
}

static void sw_stop(void) {
  if (s_sw_running) {
    s_sw_elapsed_ms += (lv_tick_get() - s_sw_start_tick);
    s_sw_running = false;
  }
  sw_update_display();
  sw_update_buttons();
}

static void sw_reset(void) {
  s_sw_elapsed_ms = 0;
  s_sw_running = false;
  s_sw_lap_count = 0;
  s_sw_last_lap_ms = 0;
  if (s_sw_timer) { lv_timer_del(s_sw_timer); s_sw_timer = nullptr; }
  sw_update_display();
  if (s_sw_lap_list && lv_obj_is_valid(s_sw_lap_list)) lv_obj_clean(s_sw_lap_list);
  sw_update_buttons();
}

// 랩 한 줄: 왼쪽 "랩 N", 가운데 누적 시간(보조색), 오른쪽 이번 구간 시간. 최신이 맨 위.
static void sw_lap(void) {
  if (!s_sw_running || !s_sw_lap_list || !lv_obj_is_valid(s_sw_lap_list)) return;
  uint32_t elapsed = s_sw_elapsed_ms + (lv_tick_get() - s_sw_start_tick);
  uint32_t split = elapsed - s_sw_last_lap_ms;
  s_sw_last_lap_ms = elapsed;
  s_sw_lap_count++;
  const UiPalette& pal = ui_pal();

  lv_obj_t* row = lv_obj_create(s_sw_lap_list);
  lv_obj_set_size(row, lv_pct(100), 30);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_radius(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_border_width(row, 1, 0);
  lv_obj_set_style_border_side(row, LV_BORDER_SIDE_BOTTOM, 0);
  lv_obj_set_style_border_color(row, lv_color_hex(pal.border), 0);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_CLICKABLE);

  char buf[24];
  lv_obj_t* name = lv_label_create(row);
  lv_obj_set_style_text_font(name, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(name, lv_color_hex(pal.text), 0);
  snprintf(buf, sizeof(buf), u8"랩 %d", s_sw_lap_count);
  lv_label_set_text(name, buf);
  lv_obj_align(name, LV_ALIGN_LEFT_MID, 0, 0);

  lv_obj_t* total = lv_label_create(row);
  lv_obj_set_style_text_font(total, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(total, lv_color_hex(pal.text_sub), 0);
  sw_format_time(elapsed, buf, sizeof(buf));
  lv_label_set_text(total, buf);
  lv_obj_align(total, LV_ALIGN_CENTER, 0, 0);

  lv_obj_t* sp = lv_label_create(row);
  lv_obj_set_style_text_font(sp, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(sp, lv_color_hex(pal.text), 0);
  sw_format_time(split, buf, sizeof(buf));
  lv_label_set_text(sp, buf);
  lv_obj_align(sp, LV_ALIGN_RIGHT_MID, 0, 0);

  lv_obj_move_to_index(row, 0);
  lv_obj_scroll_to_y(s_sw_lap_list, 0, LV_ANIM_ON);
}

// 동그란 버튼 색. 왼쪽 = 회색(랩/재설정), 오른쪽 = 옅은 초록 바탕+초록 글자(시작)
// 또는 옅은 빨강 바탕+빨강 글자(중단). 바깥에 같은 색 고리를 한 겹 두른다.
static void sw_paint_round_btn(lv_obj_t* btn, lv_obj_t* lbl, uint32_t tint, bool tinted, bool enabled) {
  if (!btn || !lv_obj_is_valid(btn)) return;
  const UiPalette& pal = ui_pal();
  lv_obj_t* img = lv_obj_get_child(btn, 0);
  if (img) {
    lv_obj_set_style_img_recolor(img, lv_color_hex(tinted ? tint : pal.surface_field), 0);
    lv_obj_set_style_img_recolor_opa(img, LV_OPA_COVER, 0);
    lv_obj_set_style_img_opa(img, tinted ? LV_OPA_30 : LV_OPA_COVER, 0);
    // 누르는 동안 쓸 농도와 평소 농도를 버튼에 적어 둔다(아래 눌림 처리에서 읽음).
    lv_obj_set_user_data(btn, (void*)(uintptr_t)(tinted ? 1 : 0));
  }
  if (lbl && lv_obj_is_valid(lbl)) {
    lv_obj_set_style_text_color(lbl, lv_color_hex(tinted ? tint : pal.text), 0);
    lv_obj_set_style_text_opa(lbl, enabled ? LV_OPA_COVER : LV_OPA_40, 0);
  }
}

// 누르는 동안 그림 농도를 바꿔 눌림을 보여 준다.
static void sw_round_btn_press_cb(lv_event_t* e) {
  lv_obj_t* btn = lv_event_get_target(e);
  lv_obj_t* img = lv_obj_get_child(btn, 0);
  if (!img) return;
  const bool tinted = ((uintptr_t)lv_obj_get_user_data(btn)) == 1;
  const bool down = lv_event_get_code(e) == LV_EVENT_PRESSED;
  if (tinted) lv_obj_set_style_img_opa(img, down ? LV_OPA_50 : LV_OPA_30, 0);
  else lv_obj_set_style_img_opa(img, down ? LV_OPA_70 : LV_OPA_COVER, 0);
}

static void sw_update_buttons(void) {
  if (!s_sw_left_btn || !s_sw_right_btn) return;
  if (s_sw_running) {
    if (s_sw_left_lbl) lv_label_set_text(s_sw_left_lbl, u8"랩");
    sw_paint_round_btn(s_sw_left_btn, s_sw_left_lbl, 0, false, true);
    if (s_sw_right_lbl) lv_label_set_text(s_sw_right_lbl, u8"중단");
    sw_paint_round_btn(s_sw_right_btn, s_sw_right_lbl, 0xFF453A, true, true);
  } else {
    bool has_time = s_sw_elapsed_ms > 0;
    if (s_sw_left_lbl) lv_label_set_text(s_sw_left_lbl, u8"재설정");
    sw_paint_round_btn(s_sw_left_btn, s_sw_left_lbl, 0, false, has_time);
    if (s_sw_right_lbl) lv_label_set_text(s_sw_right_lbl, u8"시작");
    sw_paint_round_btn(s_sw_right_btn, s_sw_right_lbl, ui_pal().accent, true, true);
  }
}

static void close_stopwatch_screen(bool show_hub) {
  if (s_sw_timer) { lv_timer_del(s_sw_timer); s_sw_timer = nullptr; }
  s_sw_running = false;
  s_sw_elapsed_ms = 0;
  s_sw_lap_count = 0;
  s_sw_last_lap_ms = 0;
  if (s_stopwatch_screen && lv_obj_is_valid(s_stopwatch_screen)) {
    lv_obj_del(s_stopwatch_screen);
  }
  s_stopwatch_screen = nullptr;
  s_sw_time_label = nullptr;
  memset(s_sw_digits, 0, sizeof(s_sw_digits));
  s_sw_left_btn = nullptr;
  s_sw_right_btn = nullptr;
  s_sw_left_lbl = nullptr;
  s_sw_right_lbl = nullptr;
  s_sw_lap_list = nullptr;
  if (show_hub) show_entry_hub_overlay();
}

// iOS 스톱워치 구성: 위에 큰 시간, 그 아래 좌우 끝에 동그란 버튼 둘, 맨 아래 랩 목록.
static void show_stopwatch_screen(void) {
  if (!s_stage || !lv_obj_is_valid(s_stage)) return;
  if (s_entry_hub && lv_obj_is_valid(s_entry_hub)) {
    lv_obj_add_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN);
  }
  if (s_welcome_page && lv_obj_is_valid(s_welcome_page)) {
    lv_obj_add_flag(s_welcome_page, LV_OBJ_FLAG_HIDDEN);
  }
  if (s_hub_topbar && lv_obj_is_valid(s_hub_topbar)) {
    lv_obj_add_flag(s_hub_topbar, LV_OBJ_FLAG_HIDDEN);
  }
  set_hub_pager_visible(false);
  if (s_stopwatch_screen && lv_obj_is_valid(s_stopwatch_screen)) {
    lv_obj_move_foreground(s_stopwatch_screen);
    return;
  }
  const UiPalette& pal = ui_pal();

  s_stopwatch_screen = lv_obj_create(s_stage);
  lv_obj_set_size(s_stopwatch_screen, ui_col_w(), ui_is_round() ? 240 : ui_h());
  if (ui_is_round()) lv_obj_align(s_stopwatch_screen, LV_ALIGN_CENTER, 0, 0);
  else lv_obj_set_pos(s_stopwatch_screen, 0, 0);
  lv_obj_set_style_bg_color(s_stopwatch_screen, lv_color_hex(pal.surface_base), 0);
  lv_obj_set_style_bg_opa(s_stopwatch_screen, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_stopwatch_screen, 0, 0);
  lv_obj_set_style_radius(s_stopwatch_screen, 0, 0);
  lv_obj_set_style_pad_all(s_stopwatch_screen, 0, 0);
  lv_obj_clear_flag(s_stopwatch_screen, LV_OBJ_FLAG_SCROLLABLE);

  make_page_header(s_stopwatch_screen, u8"스톱워치", [](lv_event_t* e) {
    (void)e;
    close_stopwatch_screen(true);
  });

  // 큰 시간. 숫자마다 폭이 같은 칸에 넣어 흔들리지 않게 한다.
  s_sw_time_label = lv_obj_create(s_stopwatch_screen);
  lv_obj_remove_style_all(s_sw_time_label);
  lv_obj_set_size(s_sw_time_label, 216, 36);
  lv_obj_align(s_sw_time_label, LV_ALIGN_TOP_MID, 0, 50);
  lv_obj_set_layout(s_sw_time_label, LV_LAYOUT_FLEX);
  lv_obj_set_flex_flow(s_sw_time_label, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(s_sw_time_label, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  lv_obj_set_style_pad_column(s_sw_time_label, 0, 0);
  lv_obj_clear_flag(s_sw_time_label, LV_OBJ_FLAG_SCROLLABLE);

  const lv_coord_t dw = 28;  // 숫자 한 칸
  const lv_coord_t sw = 12;  // 구분 기호 한 칸

  auto make_digit = [&](const char* txt, lv_coord_t w) -> lv_obj_t* {
    lv_obj_t* lbl = lv_label_create(s_sw_time_label);
    lv_obj_set_style_text_font(lbl, &sw_digits_44, 0);
    lv_obj_set_style_text_color(lbl, lv_color_hex(pal.text), 0);
    lv_obj_set_width(lbl, w);
    lv_obj_set_style_text_align(lbl, LV_TEXT_ALIGN_CENTER, 0);
    lv_label_set_text(lbl, txt);
    return lbl;
  };

  // 분 두 자리, ":", 초 두 자리, ".", 1/100초 두 자리
  s_sw_digits[0] = make_digit("0", dw);
  s_sw_digits[1] = make_digit("0", dw);
  s_sw_digits[2] = make_digit(":", sw);
  s_sw_digits[3] = make_digit("0", dw);
  s_sw_digits[4] = make_digit("0", dw);
  s_sw_digits[5] = make_digit(".", sw);
  s_sw_digits[6] = make_digit("0", dw);
  s_sw_digits[7] = make_digit("0", dw);

  // 동그란 버튼 둘. 원과 바깥 고리는 미리 매끈하게 그려 둔 68x68 그림을 쓴다.
  const lv_coord_t btn_d = 68, btn_y = 96, btn_margin = 16;
  auto make_round_btn = [&](lv_coord_t x, lv_obj_t** out_lbl) -> lv_obj_t* {
    lv_obj_t* btn = lv_btn_create(s_stopwatch_screen);
    lv_obj_set_size(btn, btn_d, btn_d);
    lv_obj_set_pos(btn, x, btn_y);
    lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_bg_opa(btn, LV_OPA_TRANSP, 0);
    lv_obj_set_style_bg_opa(btn, LV_OPA_TRANSP, LV_STATE_PRESSED);
    lv_obj_set_style_border_width(btn, 0, 0);
    lv_obj_set_style_shadow_width(btn, 0, 0);
    lv_obj_set_style_outline_width(btn, 0, 0);
    lv_obj_set_style_pad_all(btn, 0, 0);
    lv_obj_set_style_translate_y(btn, 0, LV_STATE_PRESSED);
    lv_obj_set_style_transform_width(btn, 0, LV_STATE_PRESSED);
    lv_obj_set_style_transform_height(btn, 0, LV_STATE_PRESSED);
    lv_obj_t* img = lv_img_create(btn);
    lv_img_set_src(img, &ui_shape_sw_button_68);
    lv_obj_set_pos(img, 0, 0);
    lv_obj_clear_flag(img, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_t* lbl = lv_label_create(btn);
    lv_obj_set_style_text_font(lbl, &kakao_kr_16, 0);
    lv_label_set_text(lbl, "");
    lv_obj_center(lbl);
    lv_obj_add_event_cb(btn, sw_round_btn_press_cb, LV_EVENT_PRESSED, NULL);
    lv_obj_add_event_cb(btn, sw_round_btn_press_cb, LV_EVENT_RELEASED, NULL);
    lv_obj_add_event_cb(btn, sw_round_btn_press_cb, LV_EVENT_PRESS_LOST, NULL);
    *out_lbl = lbl;
    return btn;
  };
  s_sw_left_btn = make_round_btn(btn_margin, &s_sw_left_lbl);
  lv_obj_add_event_cb(s_sw_left_btn, [](lv_event_t* e) {
    (void)e;
    if (s_sw_running) sw_lap();
    else sw_reset();
  }, LV_EVENT_CLICKED, NULL);
  s_sw_right_btn = make_round_btn(ui_col_w() - btn_margin - btn_d, &s_sw_right_lbl);
  lv_obj_add_event_cb(s_sw_right_btn, [](lv_event_t* e) {
    (void)e;
    if (s_sw_running) sw_stop();
    else sw_start();
  }, LV_EVENT_CLICKED, NULL);

  // 랩 목록 (버튼 아래 ~ 화면 끝)
  const lv_coord_t list_y = btn_y + btn_d + 8;
  s_sw_lap_list = lv_obj_create(s_stopwatch_screen);
  lv_obj_set_size(s_sw_lap_list, ui_col_w() - 32, (ui_is_round() ? 240 : ui_h()) - list_y);
  lv_obj_set_pos(s_sw_lap_list, 16, list_y);
  lv_obj_set_style_bg_opa(s_sw_lap_list, LV_OPA_TRANSP, 0);
  lv_obj_set_style_radius(s_sw_lap_list, 0, 0);
  lv_obj_set_style_border_width(s_sw_lap_list, 1, 0);
  lv_obj_set_style_border_side(s_sw_lap_list, LV_BORDER_SIDE_TOP, 0);
  lv_obj_set_style_border_color(s_sw_lap_list, lv_color_hex(pal.border), 0);
  lv_obj_set_style_pad_all(s_sw_lap_list, 0, 0);
  lv_obj_set_style_pad_row(s_sw_lap_list, 0, 0);
  lv_obj_set_flex_flow(s_sw_lap_list, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_scrollbar_mode(s_sw_lap_list, LV_SCROLLBAR_MODE_OFF);
  lv_obj_set_scroll_dir(s_sw_lap_list, LV_DIR_VER);

  s_sw_elapsed_ms = 0;
  s_sw_running = false;
  s_sw_lap_count = 0;
  s_sw_last_lap_ms = 0;
  sw_update_buttons();

  screensaver_attach_activity(s_stopwatch_screen);
}

static void show_student_info_screen(void) {
  if (!s_stage || !lv_obj_is_valid(s_stage)) return;
  if (s_entry_hub && lv_obj_is_valid(s_entry_hub)) {
    lv_obj_add_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN);
  }
  if (s_welcome_page && lv_obj_is_valid(s_welcome_page)) {
    lv_obj_add_flag(s_welcome_page, LV_OBJ_FLAG_HIDDEN);
  }
  if (s_hub_topbar && lv_obj_is_valid(s_hub_topbar)) {
    lv_obj_add_flag(s_hub_topbar, LV_OBJ_FLAG_HIDDEN);
  }
  set_hub_pager_visible(false);
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) {
    lv_obj_move_foreground(s_student_info_screen);
    return;
  }
  s_student_info_screen = lv_obj_create(s_stage);
  lv_obj_set_size(s_student_info_screen, lv_pct(100), lv_pct(100));
  lv_obj_set_pos(s_student_info_screen, 0, 0);
  lv_obj_set_style_bg_color(s_student_info_screen, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_student_info_screen, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_student_info_screen, 0, 0);
  lv_obj_set_style_radius(s_student_info_screen, 0, 0);
  if (s_global_font) lv_obj_set_style_text_font(s_student_info_screen, s_global_font, 0);

  populate_student_info_container(s_student_info_screen, true);
  lv_obj_set_x(s_student_info_screen, ui_w());
  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, s_student_info_screen);
  lv_anim_set_values(&a, ui_w(), 0);
  lv_anim_set_time(&a, 220);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_x);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_out);
  lv_anim_start(&a);
  screensaver_attach_activity(s_student_info_screen);
}

static void refresh_depart_button(void);
static void save_depart_time(void);
static void refresh_welcome_stats(void);

static char s_avatar_kind[16] = "monogram";
static char s_avatar_emoji[48] = "";
static char s_avatar_url[180] = "";
static char s_avatar_shown_url[180] = "";
static char s_avatar_failed_url[180] = "";
static int s_avatar_style = 0;
static uint8_t* s_avatar_photo_px = nullptr;
static lv_img_dsc_t s_avatar_photo_dsc = {};
static const int kAvatarSide = 48;
static char s_avatar_saved_photo_url[180] = "";
static uint8_t* s_avatar_jpeg = nullptr;
static size_t s_avatar_jpeg_len = 0;
static char s_avatar_jpeg_url[180] = "";
static lv_obj_t* s_avatar_picker = nullptr;

struct AvatarFluentIcon {
  const char* id;
  const char* glyph;
  uint32_t bg;
  const lv_img_dsc_t* img;
};

static const AvatarFluentIcon kAvatarFluent[] = {
  { "owl", u8"🦉", 0x3A3A3C, &avatar_fluent_owl },
  { "fox", u8"🦊", 0xE8A87C, &avatar_fluent_fox },
  { "panda", u8"🐼", 0xE8E8ED, &avatar_fluent_panda },
  { "tiger", u8"🐯", 0xFFD54F, &avatar_fluent_tiger },
  { "frog", u8"🐸", 0x81C784, &avatar_fluent_frog },
  { "octopus", u8"🐙", 0xCE93D8, &avatar_fluent_octopus },
  { "unicorn", u8"🦄", 0xF8BBD0, &avatar_fluent_unicorn },
  { "monkey", u8"🐵", 0xBCAAA4, &avatar_fluent_monkey },
};

static const uint32_t kMonogramColors[][2] = {
  { 0xF5C542, 0x3DCC7A }, { 0x7BE0C2, 0x5B8DEF }, { 0x34C759, 0x30D158 },
  { 0xFF8A65, 0xFF5252 }, { 0xAB47BC, 0x5C6BC0 }, { 0x26C6DA, 0x42A5F5 },
  { 0xFF8A65, 0xFF6B9D }, { 0x9B6DFF, 0x5B8DEF }, { 0xFFD54F, 0xFFC107 },
  { 0x4DD0E1, 0x26C6DA }, { 0xA5D6A7, 0xFFB74D }, { 0xF8BBD0, 0xCE93D8 },
  { 0x1A237E, 0x283593 }, { 0xD4A574, 0xC49A6C }, { 0x424242, 0x616161 },
  { 0xE53935, 0xD32F2F },
};

static int utf8_cp_len(const char* s) {
  const uint8_t c = (uint8_t)s[0];
  if (c == 0) return 0;
  if (c < 0x80) return 1;
  if ((c & 0xE0) == 0xC0 && s[1]) return 2;
  if ((c & 0xF0) == 0xE0 && s[1] && s[2]) return 3;
  if ((c & 0xF8) == 0xF0 && s[1] && s[2] && s[3]) return 4;
  return 1;
}

static void monogram_label_from_name(const char* name, char* out, size_t outsz) {
  if (!out || outsz == 0) return;
  out[0] = '\0';
  if (!name) return;
  const char* starts[24];
  int count = 0;
  const char* p = name;
  while (*p && count < 24) {
    int n = utf8_cp_len(p);
    if (n <= 0) break;
    starts[count++] = p;
    p += n;
  }
  if (count <= 0) {
    snprintf(out, outsz, "?");
    return;
  }
  const char* a = count == 1 ? starts[0] : starts[count - 2];
  const char* b = p;
  size_t n = (size_t)(b - a);
  if (n >= outsz) n = outsz - 1;
  memcpy(out, a, n);
  out[n] = '\0';
}

static const AvatarFluentIcon* fluent_icon_for(const char* emoji) {
  if (!emoji || !emoji[0]) return nullptr;
  const char* id = emoji;
  if (strncmp(emoji, "fluent:", 7) == 0) id = emoji + 7;
  for (size_t i = 0; i < sizeof(kAvatarFluent) / sizeof(kAvatarFluent[0]); i++) {
    if (strcmp(id, kAvatarFluent[i].id) == 0) return &kAvatarFluent[i];
    if (strcmp(emoji, kAvatarFluent[i].glyph) == 0) return &kAvatarFluent[i];
  }
  return nullptr;
}

static bool jpeg_size(const uint8_t* d, size_t n, int* w, int* h) {
  if (!d || n < 4 || d[0] != 0xFF || d[1] != 0xD8) return false;
  size_t i = 2;
  while (i + 9 < n) {
    if (d[i] != 0xFF) { i++; continue; }
    uint8_t marker = d[i + 1];
    if (marker == 0xD8 || marker == 0xD9 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    if (i + 3 >= n) return false;
    uint16_t seglen = ((uint16_t)d[i + 2] << 8) | d[i + 3];
    if (seglen < 2 || i + 2 + seglen > n) return false;
    if (marker == 0xC0 || marker == 0xC1 || marker == 0xC2) {
      *h = ((int)d[i + 5] << 8) | d[i + 6];
      *w = ((int)d[i + 7] << 8) | d[i + 8];
      return *w > 0 && *h > 0;
    }
    i += 2 + seglen;
  }
  return false;
}

static bool decode_avatar_square(const uint8_t* data, size_t len, uint8_t* out, int side) {
  int w = 0, h = 0;
  const bool png = len > 24 && data[0] == 0x89 && data[1] == 'P' && data[2] == 'N' && data[3] == 'G';
  const bool jpg = len > 4 && data[0] == 0xFF && data[1] == 0xD8;
  if (png) {
    w = ((int)data[16] << 24) | ((int)data[17] << 16) | ((int)data[18] << 8) | data[19];
    h = ((int)data[20] << 24) | ((int)data[21] << 16) | ((int)data[22] << 8) | data[23];
  } else if (!jpg || !jpeg_size(data, len, &w, &h)) {
    return false;
  }
  if (w < 1 || h < 1 || w > 8000 || h > 8000) return false;
  const int minor = w < h ? w : h;
  float scale = (float)side / (float)minor;
  if (scale > 1.0f) scale = 1.0f;
  int dw = (int)(w * scale);
  int dh = (int)(h * scale);
  if (dw < 1) dw = 1;
  if (dh < 1) dh = 1;
  const int off_x = dw > side ? (dw - side) / 2 : 0;
  const int off_y = dh > side ? (dh - side) / 2 : 0;
  const int dx = dw > side ? 0 : (side - dw) / 2;
  const int dy = dh > side ? 0 : (side - dh) / 2;

  M5Canvas canvas(&M5.Display);
  canvas.setColorDepth(16);
  if (!canvas.createSprite(side, side)) return false;
  canvas.fillSprite(lv_color_to16(lv_color_hex(ui_pal().surface_field)));
  bool ok = jpg
      ? canvas.drawJpg(data, (uint32_t)len, dx, dy, side, side, off_x, off_y, scale, scale)
      : canvas.drawPng(data, (uint32_t)len, dx, dy, side, side, off_x, off_y, scale, scale);
  if (ok && canvas.getBuffer()) {
    memcpy(out, canvas.getBuffer(), (size_t)side * side * 2);
  } else {
    ok = false;
  }
  canvas.deleteSprite();
  return ok;
}

static void show_avatar_photo(const uint8_t* px);

static int b64_digit(char c) {
  if (c >= 'A' && c <= 'Z') return c - 'A';
  if (c >= 'a' && c <= 'z') return c - 'a' + 26;
  if (c >= '0' && c <= '9') return c - '0' + 52;
  if (c == '+') return 62;
  if (c == '/') return 63;
  return -1;
}

static size_t b64_decode(const char* in, uint8_t* out, size_t out_cap) {
  size_t n = 0;
  uint32_t acc = 0;
  int bits = 0;
  for (const char* p = in; *p; ++p) {
    if (*p == '=' || *p == '\n' || *p == '\r') continue;
    const int d = b64_digit(*p);
    if (d < 0) continue;
    acc = (acc << 6) | (uint32_t)d;
    bits += 6;
    while (bits >= 8) {
      bits -= 8;
      if (n >= out_cap) return 0;
      out[n++] = (uint8_t)((acc >> bits) & 0xFF);
    }
    if (bits == 0) {
      acc = 0;
    } else {
      acc &= (1u << bits) - 1u;
    }
  }
  return n;
}

static void store_avatar_rgb565_b64(const char* b64, const char* url) {
  if (!b64 || !b64[0] || !url || !url[0]) return;
  const size_t expected = (size_t)kAvatarSide * kAvatarSide * 2;
  uint8_t* pixels = (uint8_t*)malloc(expected);
  if (!pixels) return;
  const size_t n = b64_decode(b64, pixels, expected);
  if (n != expected) {
    free(pixels);
    Serial.printf("[AVATAR][rgb565] invalid bytes=%u expected=%u\n",
                  (unsigned)n, (unsigned)expected);
    return;
  }
  show_avatar_photo(pixels);
  free(pixels);
  strncpy(s_avatar_shown_url, url, sizeof(s_avatar_shown_url) - 1);
  s_avatar_shown_url[sizeof(s_avatar_shown_url) - 1] = '\0';
  s_avatar_failed_url[0] = '\0';
  Serial.printf("[AVATAR][rgb565] applied bytes=%u\n", (unsigned)n);
}

static void store_avatar_jpeg_b64(const char* b64, const char* url) {
  if (!b64 || !b64[0] || !url || !url[0]) return;
  if (strcmp(url, s_avatar_jpeg_url) == 0 && s_avatar_jpeg && s_avatar_jpeg_len > 32) return;
  const size_t cap = (strlen(b64) * 3) / 4 + 4;
  if (cap < 32 || cap > 24000) return;
  uint8_t* buf = (uint8_t*)malloc(cap);
  if (!buf) return;
  const size_t n = b64_decode(b64, buf, cap);
  if (n < 32 || buf[0] != 0xFF || buf[1] != 0xD8) {
    free(buf);
    return;
  }
  if (s_avatar_jpeg) free(s_avatar_jpeg);
  s_avatar_jpeg = buf;
  s_avatar_jpeg_len = n;
  strncpy(s_avatar_jpeg_url, url, sizeof(s_avatar_jpeg_url) - 1);
  s_avatar_jpeg_url[sizeof(s_avatar_jpeg_url) - 1] = '\0';
  s_avatar_failed_url[0] = '\0';
  if (strcmp(s_avatar_shown_url, url) != 0) s_avatar_shown_url[0] = '\0';
}

static void avatar_fetch_url(const char* url, char* out, size_t outsz) {
  if (!url || !out || outsz == 0) return;
  out[0] = '\0';
  const char* marker = "/storage/v1/object/public/";
  const char* hit = strstr(url, marker);
  if (!hit) {
    strncpy(out, url, outsz - 1);
    out[outsz - 1] = '\0';
    return;
  }
  const int prefix = (int)(hit - url);
  snprintf(out, outsz, "%.*s/storage/v1/render/image/public/%s?width=96&height=96&resize=cover&quality=70",
           prefix, url, hit + strlen(marker));
}

static bool download_avatar_bytes(const char* url, uint8_t** out, size_t* out_len) {
  *out = nullptr;
  *out_len = 0;
  if (!url || strncmp(url, "https://", 8) != 0) return false;
  char fetch_url[320];
  avatar_fetch_url(url, fetch_url, sizeof(fetch_url));
  WiFiClientSecure client;
  client.setInsecure();
  HTTPClient http;
  http.setTimeout(5000);
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  if (!http.begin(client, fetch_url)) return false;
  const int code = http.GET();
  if (code != HTTP_CODE_OK) {
    http.end();
    return false;
  }
  const int declared = http.getSize();
  if (declared > 65536) {
    http.end();
    return false;
  }
  const size_t cap = declared > 0 ? (size_t)declared : 65536;
  uint8_t* buf = (uint8_t*)malloc(cap);
  if (!buf) {
    http.end();
    return false;
  }
  WiFiClient* stream = http.getStreamPtr();
  size_t got = 0;
  const uint32_t start = millis();
  while (got < cap && millis() - start < 5000) {
    const int avail = stream->available();
    if (avail <= 0) {
      if (!http.connected()) break;
      delay(10);
      continue;
    }
    int n = stream->readBytes(buf + got, cap - got);
    if (n <= 0) break;
    got += (size_t)n;
    if (declared > 0 && got >= (size_t)declared) break;
  }
  http.end();
  if (got < 32) {
    free(buf);
    return false;
  }
  *out = buf;
  *out_len = got;
  return true;
}

static void show_avatar_photo(const uint8_t* px) {
  // 화면을 다시 만드는 사이에 사진이 도착하면 이전 화면의 그림 칸을 가리키고 있을 수 있다.
  if (!s_welcome_avatar_img || !lv_obj_is_valid(s_welcome_avatar_img) || !px) return;
  const size_t nbytes = (size_t)kAvatarSide * kAvatarSide * 2;
  if (!s_avatar_photo_px) s_avatar_photo_px = (uint8_t*)malloc(nbytes);
  if (!s_avatar_photo_px) return;
  memcpy(s_avatar_photo_px, px, nbytes);
  s_avatar_photo_dsc.header.cf = LV_IMG_CF_TRUE_COLOR;
  s_avatar_photo_dsc.header.always_zero = 0;
  s_avatar_photo_dsc.header.reserved = 0;
  s_avatar_photo_dsc.header.w = kAvatarSide;
  s_avatar_photo_dsc.header.h = kAvatarSide;
  s_avatar_photo_dsc.data_size = nbytes;
  s_avatar_photo_dsc.data = s_avatar_photo_px;
  lv_img_cache_invalidate_src(&s_avatar_photo_dsc);
  lv_img_set_src(s_welcome_avatar_img, &s_avatar_photo_dsc);
  lv_img_set_zoom(s_welcome_avatar_img, 256);
  lv_obj_center(s_welcome_avatar_img);
  lv_obj_clear_flag(s_welcome_avatar_img, LV_OBJ_FLAG_HIDDEN);
}

static void apply_welcome_avatar(void) {
  if (!s_welcome_avatar || !lv_obj_is_valid(s_welcome_avatar)) return;
  lv_obj_set_style_bg_grad_dir(s_welcome_avatar, LV_GRAD_DIR_NONE, 0);
  if (s_welcome_avatar_img && lv_obj_is_valid(s_welcome_avatar_img)) {
    lv_obj_add_flag(s_welcome_avatar_img, LV_OBJ_FLAG_HIDDEN);
  }
  if (s_welcome_avatar_lbl && lv_obj_is_valid(s_welcome_avatar_lbl)) {
    lv_obj_add_flag(s_welcome_avatar_lbl, LV_OBJ_FLAG_HIDDEN);
  }

  const bool photo = strcmp(s_avatar_kind, "photo") == 0 && s_avatar_url[0];
  const AvatarFluentIcon* fluent = strcmp(s_avatar_kind, "emoji") == 0
      ? fluent_icon_for(s_avatar_emoji) : nullptr;

  if (fluent) {
    lv_obj_set_style_bg_color(s_welcome_avatar, lv_color_hex(fluent->bg), 0);
    if (s_welcome_avatar_img && lv_obj_is_valid(s_welcome_avatar_img)) {
      lv_img_set_src(s_welcome_avatar_img, fluent->img);
      lv_img_set_zoom(s_welcome_avatar_img, (uint16_t)((kAvatarSide * 256) / 32));
      lv_obj_set_style_img_recolor_opa(s_welcome_avatar_img, LV_OPA_TRANSP, 0);
      lv_obj_center(s_welcome_avatar_img);
      lv_obj_clear_flag(s_welcome_avatar_img, LV_OBJ_FLAG_HIDDEN);
    }
    return;
  }

  if (photo && strcmp(s_avatar_url, s_avatar_shown_url) == 0 && s_avatar_photo_px) {
    lv_obj_set_style_bg_color(s_welcome_avatar, lv_color_hex(ui_pal().surface_field), 0);
    if (s_welcome_avatar_img && lv_obj_is_valid(s_welcome_avatar_img)) {
      lv_obj_clear_flag(s_welcome_avatar_img, LV_OBJ_FLAG_HIDDEN);
    }
    return;
  }

  if (photo && s_avatar_jpeg && s_avatar_jpeg_len > 32
      && strcmp(s_avatar_url, s_avatar_jpeg_url) == 0
      && strcmp(s_avatar_url, s_avatar_failed_url) != 0) {
    uint8_t* square = (uint8_t*)malloc((size_t)kAvatarSide * kAvatarSide * 2);
    const bool ok = square && decode_avatar_square(s_avatar_jpeg, s_avatar_jpeg_len, square, kAvatarSide);
    if (ok) {
      strncpy(s_avatar_shown_url, s_avatar_url, sizeof(s_avatar_shown_url) - 1);
      s_avatar_shown_url[sizeof(s_avatar_shown_url) - 1] = '\0';
      s_avatar_failed_url[0] = '\0';
      lv_obj_set_style_bg_color(s_welcome_avatar, lv_color_hex(ui_pal().surface_field), 0);
      show_avatar_photo(square);
      free(square);
      return;
    }
    if (square) free(square);
  }

  if (photo && strcmp(s_avatar_url, s_avatar_failed_url) != 0 && !s_avatar_jpeg) {
    fw_watchdog_pause();
    uint8_t* raw = nullptr;
    size_t raw_len = 0;
    uint8_t* square = (uint8_t*)malloc((size_t)kAvatarSide * kAvatarSide * 2);
    bool ok = square && download_avatar_bytes(s_avatar_url, &raw, &raw_len)
        && decode_avatar_square(raw, raw_len, square, kAvatarSide);
    if (raw) free(raw);
    fw_watchdog_resume();
    if (ok) {
      strncpy(s_avatar_shown_url, s_avatar_url, sizeof(s_avatar_shown_url) - 1);
      s_avatar_shown_url[sizeof(s_avatar_shown_url) - 1] = '\0';
      s_avatar_failed_url[0] = '\0';
      lv_obj_set_style_bg_color(s_welcome_avatar, lv_color_hex(ui_pal().surface_field), 0);
      show_avatar_photo(square);
      free(square);
      return;
    }
    if (square) free(square);
    strncpy(s_avatar_failed_url, s_avatar_url, sizeof(s_avatar_failed_url) - 1);
    s_avatar_failed_url[sizeof(s_avatar_failed_url) - 1] = '\0';
  }

  const int style_count = (int)(sizeof(kMonogramColors) / sizeof(kMonogramColors[0]));
  int style = s_avatar_style;
  if (style < 0 || style >= style_count) style = 0;
  lv_obj_set_style_bg_color(s_welcome_avatar, lv_color_hex(kMonogramColors[style][0]), 0);
  lv_obj_set_style_bg_grad_color(s_welcome_avatar, lv_color_hex(kMonogramColors[style][1]), 0);
  lv_obj_set_style_bg_grad_dir(s_welcome_avatar, LV_GRAD_DIR_VER, 0);
  if (s_welcome_avatar_lbl && lv_obj_is_valid(s_welcome_avatar_lbl)) {
    char label[16];
    monogram_label_from_name(s_student_name_cache.c_str(), label, sizeof(label));
    lv_label_set_text(s_welcome_avatar_lbl, label);
    lv_obj_center(s_welcome_avatar_lbl);
    lv_obj_clear_flag(s_welcome_avatar_lbl, LV_OBJ_FLAG_HIDDEN);
  }
}

void ui_port_refresh_welcome_avatar(void) {
  apply_welcome_avatar();
}

static void close_avatar_picker(void) {
  if (s_avatar_picker && lv_obj_is_valid(s_avatar_picker)) lv_obj_del(s_avatar_picker);
  s_avatar_picker = nullptr;
}

static void commit_avatar_choice(const char* kind, const char* emoji, int style) {
  strncpy(s_avatar_kind, kind, sizeof(s_avatar_kind) - 1);
  s_avatar_kind[sizeof(s_avatar_kind) - 1] = '\0';
  if (emoji && emoji[0]) {
    strncpy(s_avatar_emoji, emoji, sizeof(s_avatar_emoji) - 1);
    s_avatar_emoji[sizeof(s_avatar_emoji) - 1] = '\0';
  } else {
    s_avatar_emoji[0] = '\0';
  }
  s_avatar_style = style;
  if (strcmp(kind, "photo") == 0 && s_avatar_saved_photo_url[0]) {
    strncpy(s_avatar_url, s_avatar_saved_photo_url, sizeof(s_avatar_url) - 1);
    s_avatar_url[sizeof(s_avatar_url) - 1] = '\0';
    if (strcmp(s_avatar_url, s_avatar_shown_url) != 0) s_avatar_failed_url[0] = '\0';
  }
  const char* publish_url = strcmp(kind, "photo") == 0 ? s_avatar_url : "";
  fw_publish_set_avatar(kind, s_avatar_emoji, style, publish_url);
  apply_welcome_avatar();
  close_avatar_picker();
}

static void show_avatar_picker(void) {
  if (s_avatar_picker && lv_obj_is_valid(s_avatar_picker)) return;
  extern const lv_font_t kakao_kr_16;
  s_avatar_picker = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_avatar_picker, ui_w(), ui_h());
  lv_obj_set_style_bg_color(s_avatar_picker, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_avatar_picker, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_avatar_picker, 0, 0);
  lv_obj_set_style_radius(s_avatar_picker, 0, 0);
  lv_obj_set_style_pad_all(s_avatar_picker, 12, 0);
  lv_obj_set_style_pad_row(s_avatar_picker, 8, 0);
  lv_obj_set_flex_flow(s_avatar_picker, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_scrollbar_mode(s_avatar_picker, LV_SCROLLBAR_MODE_OFF);

  lv_obj_t* head = lv_obj_create(s_avatar_picker);
  lv_obj_set_width(head, lv_pct(100));
  lv_obj_set_height(head, 36);
  lv_obj_set_style_bg_opa(head, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(head, 0, 0);
  lv_obj_set_style_pad_all(head, 0, 0);
  lv_obj_clear_flag(head, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* title = lv_label_create(head);
  lv_obj_set_style_text_font(title, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(title, u8"프로필");
  lv_obj_align(title, LV_ALIGN_LEFT_MID, 4, 0);
  lv_obj_t* close_btn = lv_btn_create(head);
  lv_obj_set_size(close_btn, 72, 32);
  lv_obj_align(close_btn, LV_ALIGN_RIGHT_MID, 0, 0);
  style_pill_confirm(close_btn);
  lv_obj_set_style_bg_color(close_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_t* close_lbl = lv_label_create(close_btn);
  lv_obj_set_style_text_font(close_lbl, &kakao_kr_16, 0);
  lv_label_set_text(close_lbl, u8"닫기");
  lv_obj_center(close_lbl);
  lv_obj_add_event_cb(close_btn, [](lv_event_t* e) {
    (void)e;
    close_avatar_picker();
  }, LV_EVENT_CLICKED, NULL);

  if (s_avatar_saved_photo_url[0]) {
    lv_obj_t* photo_btn = lv_btn_create(s_avatar_picker);
    lv_obj_set_width(photo_btn, lv_pct(100));
    lv_obj_set_height(photo_btn, 36);
    lv_obj_set_style_radius(photo_btn, LV_RADIUS_CIRCLE, 0);
    style_flat_button(photo_btn);
    lv_obj_set_style_bg_color(photo_btn, lv_color_hex(ui_pal().surface_panel), 0);
    lv_obj_t* photo_lbl = lv_label_create(photo_btn);
    lv_obj_set_style_text_font(photo_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(photo_lbl, lv_color_hex(ui_pal().text), 0);
    lv_label_set_text(photo_lbl, u8"저장된 사진");
    lv_obj_center(photo_lbl);
    lv_obj_add_event_cb(photo_btn, [](lv_event_t* e) {
      (void)e;
      commit_avatar_choice("photo", "", s_avatar_style);
    }, LV_EVENT_CLICKED, NULL);
  }

  lv_obj_t* icons = lv_obj_create(s_avatar_picker);
  lv_obj_set_width(icons, lv_pct(100));
  lv_obj_set_height(icons, LV_SIZE_CONTENT);
  lv_obj_set_style_bg_opa(icons, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(icons, 0, 0);
  lv_obj_set_style_pad_all(icons, 0, 0);
  lv_obj_set_style_pad_column(icons, 10, 0);
  lv_obj_set_style_pad_row(icons, 8, 0);
  lv_obj_set_flex_flow(icons, LV_FLEX_FLOW_ROW_WRAP);
  lv_obj_set_flex_align(icons, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_START);
  lv_obj_clear_flag(icons, LV_OBJ_FLAG_SCROLLABLE);
  const int icon_count = (int)(sizeof(kAvatarFluent) / sizeof(kAvatarFluent[0]));
  for (int i = 0; i < icon_count; i++) {
    lv_obj_t* btn = lv_btn_create(icons);
    lv_obj_set_size(btn, 64, 64);
    lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
    style_flat_button(btn);
    lv_obj_set_style_bg_color(btn, lv_color_hex(kAvatarFluent[i].bg), 0);
    lv_obj_set_style_clip_corner(btn, true, 0);
    lv_obj_set_style_pad_all(btn, 0, 0);
    lv_obj_t* img = lv_img_create(btn);
    lv_img_set_src(img, kAvatarFluent[i].img);
    lv_img_set_zoom(img, (uint16_t)((64 * 256) / 32));
    lv_obj_center(img);
    lv_obj_clear_flag(img, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_add_event_cb(btn, [](lv_event_t* e) {
      int idx = (int)(intptr_t)lv_event_get_user_data(e);
      if (idx < 0) return;
      char emoji[32];
      snprintf(emoji, sizeof(emoji), "fluent:%s", kAvatarFluent[idx].id);
      commit_avatar_choice("emoji", emoji, s_avatar_style);
    }, LV_EVENT_CLICKED, (void*)(intptr_t)i);
  }

  lv_obj_t* mono_label = lv_label_create(s_avatar_picker);
  lv_obj_set_style_text_font(mono_label, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(mono_label, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(mono_label, u8"이니셜");

  lv_obj_t* colors = lv_obj_create(s_avatar_picker);
  lv_obj_set_width(colors, lv_pct(100));
  lv_obj_set_height(colors, LV_SIZE_CONTENT);
  lv_obj_set_style_bg_opa(colors, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(colors, 0, 0);
  lv_obj_set_style_pad_all(colors, 0, 0);
  lv_obj_set_style_pad_column(colors, 8, 0);
  lv_obj_set_style_pad_row(colors, 8, 0);
  lv_obj_set_flex_flow(colors, LV_FLEX_FLOW_ROW_WRAP);
  lv_obj_clear_flag(colors, LV_OBJ_FLAG_SCROLLABLE);
  const int style_count = (int)(sizeof(kMonogramColors) / sizeof(kMonogramColors[0]));
  for (int i = 0; i < style_count; i++) {
    lv_obj_t* btn = lv_btn_create(colors);
    lv_obj_set_size(btn, 32, 32);
    lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
    style_flat_button(btn);
    lv_obj_set_style_bg_color(btn, lv_color_hex(kMonogramColors[i][0]), 0);
    lv_obj_set_style_bg_grad_color(btn, lv_color_hex(kMonogramColors[i][1]), 0);
    lv_obj_set_style_bg_grad_dir(btn, LV_GRAD_DIR_VER, 0);
    lv_obj_add_event_cb(btn, [](lv_event_t* e) {
      int idx = (int)(intptr_t)lv_event_get_user_data(e);
      commit_avatar_choice("monogram", "", idx);
    }, LV_EVENT_CLICKED, (void*)(intptr_t)i);
  }
}

static void refresh_welcome_labels(void) {
  if (s_welcome_hello && lv_obj_is_valid(s_welcome_hello)) {
    String hello = s_student_name_cache + u8"친구, 반가워요!";
    lv_label_set_text(s_welcome_hello, hello.c_str());
  }
  if (s_welcome_arrival && lv_obj_is_valid(s_welcome_arrival)) {
    lv_label_set_text(s_welcome_arrival, s_arrival_text.c_str());
  }
  if (s_welcome_arrival_delta && lv_obj_is_valid(s_welcome_arrival_delta)) {
    if (!s_arrival_delta_known || !s_welcome_arrival || !lv_obj_is_valid(s_welcome_arrival)) {
      lv_obj_add_flag(s_welcome_arrival_delta, LV_OBJ_FLAG_HIDDEN);
    } else {
      char buf[16];
      const int minutes = s_arrival_delta_minutes < 0 ? -s_arrival_delta_minutes : s_arrival_delta_minutes;
      // 일찍 오면 초록 마이너스, 늦으면 빨강 플러스. 정시는 표시하지 않는다.
      if (s_arrival_delta_minutes == 0) {
        lv_obj_add_flag(s_welcome_arrival_delta, LV_OBJ_FLAG_HIDDEN);
      } else {
      const bool early = s_arrival_delta_minutes > 0;
      snprintf(buf, sizeof(buf), "(%s%d%s)", early ? "-" : "+", minutes, u8"분");
      lv_label_set_text(s_welcome_arrival_delta, buf);
      const uint32_t color = early ? ui_pal().accent : 0xFF3B30;
      lv_obj_set_style_text_color(s_welcome_arrival_delta, lv_color_hex(color), 0);
      lv_obj_clear_flag(s_welcome_arrival_delta, LV_OBJ_FLAG_HIDDEN);
      lv_obj_align_to(s_welcome_arrival_delta, s_welcome_arrival, LV_ALIGN_OUT_RIGHT_MID, 4, 0);
      }
    }
  }
  refresh_welcome_stats();
  refresh_depart_button();
  apply_welcome_avatar();
}

static void apply_clock_offset(const char* iso, int& hour, int& minute) {
  bool has_offset = false;
  const char* tpos = iso ? strchr(iso, 'T') : nullptr;
  if (tpos) {
    const char* p = tpos;
    while (*p && *p != 'Z' && *p != '+' && !(*p == '-' && (p - tpos) > 8)) p++;
    if (*p == '+' || *p == '-') {
      int oh = 0, om = 0;
      if (sscanf(p + 1, "%d:%d", &oh, &om) >= 1) {
        int sign = (*p == '-') ? -1 : 1;
        int total = hour * 60 + minute - sign * (oh * 60 + om) + 9 * 60;
        total = ((total % (24 * 60)) + (24 * 60)) % (24 * 60);
        hour = total / 60;
        minute = total % 60;
        has_offset = true;
      }
    }
  }
  if (!has_offset) {
    hour += 9;
    if (hour >= 24) hour -= 24;
  }
}

static void apply_planned_departure_iso(const char* iso) {
  if (!iso || !iso[0]) {
    s_depart_hour = -1;
    save_depart_time();
    return;
  }
  int year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0;
  if (sscanf(iso, "%d-%d-%dT%d:%d:%d", &year, &month, &day, &hour, &minute, &second) != 6) return;
  apply_clock_offset(iso, hour, minute);
  s_depart_hour = hour;
  s_depart_minute = minute;
  save_depart_time();
}

static void apply_arrival_iso(const char* iso) {
  int year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0;
  if (!iso || sscanf(iso, "%d-%d-%dT%d:%d:%d", &year, &month, &day, &hour, &minute, &second) != 6) {
    s_arrival_text = u8"도착 확인 중";
    refresh_welcome_labels();
    return;
  }
  apply_clock_offset(iso, hour, minute);
  char buf[32];
  snprintf(buf, sizeof(buf), "%02d:%02d 도착", hour, minute);
  s_arrival_text = buf;
  refresh_welcome_labels();
}

static void refresh_depart_button(void) {
  if (!s_depart_lbl || !lv_obj_is_valid(s_depart_lbl)) return;
  // 한 줄 요약의 뒷부분: "· 18:30 하원 >". 가운뎃점과 꺾쇠는 보조색, 시각은 본문색.
  const unsigned sub = (unsigned)(ui_pal().text_sub & 0xFFFFFF);
  char buf[72];
  if (s_depart_hour < 0) {
    snprintf(buf, sizeof(buf), u8"#%06X ·# 하원 미정 #%06X >#", sub, sub);
  } else {
    snprintf(buf, sizeof(buf), u8"#%06X ·# %02d:%02d 하원 #%06X >#", sub, s_depart_hour, s_depart_minute, sub);
  }
  lv_label_set_text(s_depart_lbl, buf);
  if (s_depart_btn && lv_obj_is_valid(s_depart_btn)) {
    lv_obj_set_width(s_depart_btn, LV_SIZE_CONTENT);
    // 도착 글자(지각/조기 표시가 있으면 그 뒤) 바로 오른쪽에 이어 붙인다.
    lv_obj_t* anchor = s_welcome_arrival;
    if (s_welcome_arrival_delta && lv_obj_is_valid(s_welcome_arrival_delta) &&
        !lv_obj_has_flag(s_welcome_arrival_delta, LV_OBJ_FLAG_HIDDEN)) {
      anchor = s_welcome_arrival_delta;
    }
    if (anchor && lv_obj_is_valid(anchor)) {
      lv_obj_align_to(s_depart_btn, anchor, LV_ALIGN_OUT_RIGHT_MID, 0, 0);
    } else {
      lv_obj_align(s_depart_btn, LV_ALIGN_TOP_LEFT, 16 + kAvatarSide + 12 + s_welcome_dx, 72 + s_welcome_dy);
    }
  }
}

static void load_depart_time(void) {
  Preferences prefs;
  prefs.begin("m5cfg", true);
  if (prefs.getBool("dep_set", false)) {
    s_depart_hour = (int)prefs.getUInt("dep_h", 18);
    s_depart_minute = (int)prefs.getUInt("dep_m", 0);
  } else {
    s_depart_hour = -1;
  }
  prefs.end();
}

static void save_depart_time(void) {
  Preferences prefs;
  prefs.begin("m5cfg", false);
  prefs.putBool("dep_set", s_depart_hour >= 0);
  if (s_depart_hour >= 0) {
    prefs.putUInt("dep_h", (uint32_t)s_depart_hour);
    prefs.putUInt("dep_m", (uint32_t)s_depart_minute);
  }
  prefs.end();
}

static int s_pick_hour = 18;
static int s_pick_minute = 0;
static lv_obj_t* s_depart_popup = nullptr;
static lv_obj_t* s_pick_hour_lbl = nullptr;
static lv_obj_t* s_pick_minute_lbl = nullptr;

static void refresh_pick_labels(void) {
  if (s_pick_hour_lbl && lv_obj_is_valid(s_pick_hour_lbl)) {
    char buf[8];
    snprintf(buf, sizeof(buf), "%02d", s_pick_hour);
    lv_label_set_text(s_pick_hour_lbl, buf);
  }
  if (s_pick_minute_lbl && lv_obj_is_valid(s_pick_minute_lbl)) {
    char buf[8];
    snprintf(buf, sizeof(buf), "%02d", s_pick_minute);
    lv_label_set_text(s_pick_minute_lbl, buf);
  }
}

static void close_depart_popup(void) {
  if (s_depart_popup && lv_obj_is_valid(s_depart_popup)) lv_obj_del(s_depart_popup);
  s_depart_popup = nullptr;
  s_pick_hour_lbl = nullptr;
  s_pick_minute_lbl = nullptr;
}

static void show_depart_popup(void) {
  if (s_depart_popup && lv_obj_is_valid(s_depart_popup)) return;
  s_pick_hour = s_depart_hour >= 0 ? s_depart_hour : 18;
  s_pick_minute = s_depart_hour >= 0 ? s_depart_minute : 0;

  s_depart_popup = lv_obj_create(lv_layer_top());
  lv_obj_set_size(s_depart_popup, 288, 208);
  lv_obj_center(s_depart_popup);
  lv_obj_set_style_bg_color(s_depart_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_depart_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_depart_popup, 1, 0);
  lv_obj_set_style_border_color(s_depart_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_depart_popup);
  lv_obj_clear_flag(s_depart_popup, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* title = lv_label_create(s_depart_popup);
  lv_obj_set_style_text_font(title, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(title, u8"희망 하원시간");
  lv_obj_align(title, LV_ALIGN_TOP_MID, 0, 0);

  auto make_step = [](lv_obj_t* parent, const char* text, lv_coord_t x, lv_event_cb_t cb) {
    lv_obj_t* btn = lv_btn_create(parent);
    lv_obj_set_size(btn, 36, 32);
    lv_obj_set_pos(btn, x, 0);
    lv_obj_set_style_radius(btn, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_bg_color(btn, lv_color_hex(ui_pal().surface_field), 0);
    lv_obj_set_style_border_width(btn, 0, 0);
    style_flat_button(btn);
    lv_obj_t* lbl = lv_label_create(btn);
    lv_obj_set_style_text_font(lbl, &lv_font_montserrat_14, 0);
    lv_label_set_text(lbl, text);
    lv_obj_center(lbl);
    lv_obj_add_event_cb(btn, cb, LV_EVENT_CLICKED, NULL);
  };

  lv_obj_t* hour_row = lv_obj_create(s_depart_popup);
  lv_obj_set_size(hour_row, 168, 36);
  lv_obj_align(hour_row, LV_ALIGN_TOP_MID, 0, 32);
  lv_obj_set_style_bg_opa(hour_row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(hour_row, 0, 0);
  lv_obj_set_style_pad_all(hour_row, 0, 0);
  lv_obj_clear_flag(hour_row, LV_OBJ_FLAG_SCROLLABLE);
  make_step(hour_row, "-", 0, [](lv_event_t* e) {
    (void)e;
    s_pick_hour = (s_pick_hour + 23) % 24;
    refresh_pick_labels();
  });
  s_pick_hour_lbl = lv_label_create(hour_row);
  lv_obj_set_style_text_font(s_pick_hour_lbl, &lv_font_montserrat_14, 0);
  lv_obj_set_style_text_color(s_pick_hour_lbl, lv_color_hex(ui_pal().text), 0);
  lv_obj_align(s_pick_hour_lbl, LV_ALIGN_CENTER, -8, 0);
  lv_obj_t* hour_unit = lv_label_create(hour_row);
  lv_obj_set_style_text_font(hour_unit, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(hour_unit, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(hour_unit, u8"시");
  lv_obj_align(hour_unit, LV_ALIGN_CENTER, 22, 0);
  make_step(hour_row, "+", 132, [](lv_event_t* e) {
    (void)e;
    s_pick_hour = (s_pick_hour + 1) % 24;
    refresh_pick_labels();
  });

  lv_obj_t* minute_row = lv_obj_create(s_depart_popup);
  lv_obj_set_size(minute_row, 168, 36);
  lv_obj_align(minute_row, LV_ALIGN_TOP_MID, 0, 74);
  lv_obj_set_style_bg_opa(minute_row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(minute_row, 0, 0);
  lv_obj_set_style_pad_all(minute_row, 0, 0);
  lv_obj_clear_flag(minute_row, LV_OBJ_FLAG_SCROLLABLE);
  make_step(minute_row, "-", 0, [](lv_event_t* e) {
    (void)e;
    s_pick_minute = (s_pick_minute + 55) % 60;
    refresh_pick_labels();
  });
  s_pick_minute_lbl = lv_label_create(minute_row);
  lv_obj_set_style_text_font(s_pick_minute_lbl, &lv_font_montserrat_14, 0);
  lv_obj_set_style_text_color(s_pick_minute_lbl, lv_color_hex(ui_pal().text), 0);
  lv_obj_align(s_pick_minute_lbl, LV_ALIGN_CENTER, -8, 0);
  lv_obj_t* minute_unit = lv_label_create(minute_row);
  lv_obj_set_style_text_font(minute_unit, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(minute_unit, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(minute_unit, u8"분");
  lv_obj_align(minute_unit, LV_ALIGN_CENTER, 22, 0);
  make_step(minute_row, "+", 132, [](lv_event_t* e) {
    (void)e;
    s_pick_minute = (s_pick_minute + 5) % 60;
    refresh_pick_labels();
  });
  refresh_pick_labels();

  lv_obj_t* cancel_btn = lv_btn_create(s_depart_popup);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_align(cancel_btn, LV_ALIGN_BOTTOM_LEFT, 0, 0);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  style_flat_button(cancel_btn);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_depart_popup();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* ok_btn = lv_btn_create(s_depart_popup);
  lv_obj_set_size(ok_btn, 124, 44);
  lv_obj_align(ok_btn, LV_ALIGN_BOTTOM_RIGHT, 0, 0);
  style_pill_confirm(ok_btn);
  lv_obj_t* ok_lbl = lv_label_create(ok_btn);
  lv_obj_set_style_text_font(ok_lbl, &kakao_kr_16, 0);
  lv_label_set_text(ok_lbl, u8"확인");
  lv_obj_center(ok_lbl);
  lv_obj_add_event_cb(ok_btn, [](lv_event_t* e) {
    (void)e;
    s_depart_hour = s_pick_hour;
    s_depart_minute = s_pick_minute;
    save_depart_time();
    fw_publish_set_planned_departure(s_depart_hour, s_depart_minute);
    refresh_depart_button();
    close_depart_popup();
  }, LV_EVENT_CLICKED, NULL);
}

// 배터리 그림: 테두리 몸통 + 잔량만큼 차는 속 + 꼭지. 그림 파일을 줄여 그리지 않아 또렷하다.
// 자식 순서: [0]=몸통(그 안 [0]=속), [1]=꼭지.
static const lv_coord_t kBatGlyphInnerW = 20;
static lv_obj_t* battery_glyph_create(lv_obj_t* parent, uint32_t frame_color) {
  lv_obj_t* g = lv_obj_create(parent);
  lv_obj_set_size(g, 27, 13);
  lv_obj_set_style_bg_opa(g, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(g, 0, 0);
  lv_obj_set_style_pad_all(g, 0, 0);
  lv_obj_clear_flag(g, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(g, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_t* body = lv_obj_create(g);
  lv_obj_set_size(body, kBatGlyphInnerW + 4, 13);
  lv_obj_set_pos(body, 0, 0);
  lv_obj_set_style_radius(body, 4, 0);
  lv_obj_set_style_bg_opa(body, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(body, 1, 0);
  lv_obj_set_style_border_color(body, lv_color_hex(frame_color), 0);
  lv_obj_set_style_pad_all(body, 1, 0);
  lv_obj_clear_flag(body, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(body, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_t* fill = lv_obj_create(body);
  lv_obj_set_size(fill, kBatGlyphInnerW, 9);
  lv_obj_set_pos(fill, 0, 0);
  lv_obj_set_style_radius(fill, 2, 0);
  lv_obj_set_style_border_width(fill, 0, 0);
  lv_obj_set_style_bg_opa(fill, LV_OPA_COVER, 0);
  lv_obj_set_style_bg_color(fill, lv_color_hex(frame_color), 0);
  lv_obj_clear_flag(fill, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(fill, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_t* nub = lv_obj_create(g);
  lv_obj_set_size(nub, 2, 5);
  lv_obj_set_pos(nub, kBatGlyphInnerW + 5, 4);
  lv_obj_set_style_radius(nub, 1, 0);
  lv_obj_set_style_border_width(nub, 0, 0);
  lv_obj_set_style_bg_opa(nub, LV_OPA_COVER, 0);
  lv_obj_set_style_bg_color(nub, lv_color_hex(frame_color), 0);
  lv_obj_clear_flag(nub, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(nub, LV_OBJ_FLAG_CLICKABLE);
  return g;
}

// 잔량 20% 이하는 빨강, 충전 중은 초록, 그 외는 본문색.
static void battery_glyph_set(lv_obj_t* g, int level, bool charging, uint32_t normal_color) {
  if (!g || !lv_obj_is_valid(g)) return;
  lv_obj_t* body = lv_obj_get_child(g, 0);
  lv_obj_t* fill = body ? lv_obj_get_child(body, 0) : nullptr;
  if (!fill) return;
  if (level < 0) level = 0;
  if (level > 100) level = 100;
  lv_coord_t w = (lv_coord_t)((kBatGlyphInnerW * level + 50) / 100);
  if (w < 2) w = 2;
  lv_obj_set_width(fill, w);
  uint32_t c = normal_color;
  if (charging) c = 0x33A373;
  else if (level <= 20) c = 0xFF3B30;
  lv_obj_set_style_bg_color(fill, lv_color_hex(c), 0);
}

static void sync_topbar_for_page(void) {
  const bool welcome = s_hub_page_idx == 0;
  if (s_entry_name_label && lv_obj_is_valid(s_entry_name_label)) {
    if (welcome) lv_obj_add_flag(s_entry_name_label, LV_OBJ_FLAG_HIDDEN);
    else lv_obj_clear_flag(s_entry_name_label, LV_OBJ_FLAG_HIDDEN);
  }
  if (s_status_badge && lv_obj_is_valid(s_status_badge)) {
    if (welcome) lv_obj_clear_flag(s_status_badge, LV_OBJ_FLAG_HIDDEN);
    else lv_obj_add_flag(s_status_badge, LV_OBJ_FLAG_HIDDEN);
  }
}

static void update_study_badge(void) {
  bool studying = false;
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    if (s_groups[i].phase == 2) { studying = true; break; }
  }
  // 공부중 = 초록 캡슐 + 흰 글자, 휴식중 = 회색 캡슐 + 보조색 글자.
  if (s_status_badge && lv_obj_is_valid(s_status_badge)) {
    lv_obj_set_style_bg_color(s_status_badge, lv_color_hex(studying ? ui_pal().accent : ui_pal().surface_field), 0);
  }
  if (s_status_badge_lbl && lv_obj_is_valid(s_status_badge_lbl)) {
    lv_label_set_text(s_status_badge_lbl, studying ? u8"공부중" : u8"휴식중");
    lv_obj_set_style_text_color(s_status_badge_lbl, lv_color_hex(studying ? 0xFFFFFF : ui_pal().text_sub), 0);
  }
  // 상세 화면은 아직 어두운 바탕 고정이라 어두운 쪽 색을 그대로 쓴다.
  if (s_detail_status_badge && lv_obj_is_valid(s_detail_status_badge)) {
    lv_obj_set_style_bg_color(s_detail_status_badge, lv_color_hex(studying ? ui_pal().accent : ui_pal().surface_field), 0);
  }
  if (s_detail_status_lbl && lv_obj_is_valid(s_detail_status_lbl)) {
    lv_label_set_text(s_detail_status_lbl, studying ? u8"공부중" : u8"휴식중");
    lv_obj_set_style_text_color(s_detail_status_lbl, lv_color_hex(studying ? 0xFFFFFF : ui_pal().text_sub), 0);
  }
}

static void format_welcome_minutes(char* buf, size_t sz, const char* prefix, int minutes) {
  if (minutes < 0) snprintf(buf, sz, "%s -", prefix);
  else if (minutes >= 60 && minutes % 60 == 0) snprintf(buf, sz, "%s %d시간", prefix, minutes / 60);
  else if (minutes >= 60) snprintf(buf, sz, "%s %d시간 %d분", prefix, minutes / 60, minutes % 60);
  else snprintf(buf, sz, "%s %d분", prefix, minutes);
}

static void refresh_welcome_stats(void) {
  // 숫자 줄은 본문색, 시간 줄과 진행 막대 채움은 보조색(회색). 목표가 없으면 전부 보조색.
  const UiPalette& pal = ui_pal();
  const uint32_t count_color = s_goal_saved ? pal.text : pal.text_sub;
  if (s_welcome_counts && lv_obj_is_valid(s_welcome_counts)) {
    char buf[48];
    if (!s_goal_saved) snprintf(buf, sizeof(buf), u8"오늘 목표 -   숙제 -");
    else snprintf(buf, sizeof(buf), u8"오늘 목표 %d   숙제 %d", s_goal_count < 0 ? 0 : s_goal_count, s_homework_due_count < 0 ? 0 : s_homework_due_count);
    lv_label_set_text(s_welcome_counts, buf);
    lv_obj_set_style_text_color(s_welcome_counts, lv_color_hex(count_color), 0);
  }
  // 오늘 등원 후 풀이 지표. 계획이 없어도 채점 기록만 있으면 보인다.
  // 둘째 줄 왼쪽에 한 문제당 시간, 오른쪽 끝에 정답률. (수정 횟수는 서버가 보내지만 화면에는 안 쓴다.)
  if (s_welcome_today && lv_obj_is_valid(s_welcome_today)) {
    char buf[64];
    const int sec = s_today_sec_per_problem;
    if (sec < 0) snprintf(buf, sizeof(buf), u8"한 문제당 -");
    else if (sec < 60) snprintf(buf, sizeof(buf), u8"한 문제당 %d초", sec);
    else if (sec >= 6000) snprintf(buf, sizeof(buf), u8"한 문제당 %d분", sec / 60);
    else snprintf(buf, sizeof(buf), u8"한 문제당 %d분 %d초", sec / 60, sec % 60);
    lv_label_set_text(s_welcome_today, buf);
    lv_obj_set_style_text_color(s_welcome_today, lv_color_hex(pal.text_sub), 0);
  }
  if (s_welcome_accuracy && lv_obj_is_valid(s_welcome_accuracy)) {
    char buf[32];
    if (s_today_accuracy_percent < 0) snprintf(buf, sizeof(buf), u8"정답률 -");
    else snprintf(buf, sizeof(buf), u8"정답률 %d%%", s_today_accuracy_percent > 100 ? 100 : s_today_accuracy_percent);
    lv_label_set_text(s_welcome_accuracy, buf);
    lv_obj_set_style_text_color(s_welcome_accuracy, lv_color_hex(pal.text_sub), 0);
  }
  if (s_welcome_plan && lv_obj_is_valid(s_welcome_plan)) {
    char buf[40];
    if (!s_goal_saved) snprintf(buf, sizeof(buf), u8"예정 -");
    else format_welcome_minutes(buf, sizeof(buf), u8"예정", s_plan_minutes);
    lv_label_set_text(s_welcome_plan, buf);
    lv_obj_set_style_text_color(s_welcome_plan, lv_color_hex(pal.text_sub), 0);
  }
  if (s_welcome_remain && lv_obj_is_valid(s_welcome_remain)) {
    char buf[40];
    if (!s_goal_saved) snprintf(buf, sizeof(buf), u8"남은 -");
    else format_welcome_minutes(buf, sizeof(buf), u8"남은", s_remaining_minutes);
    lv_label_set_text(s_welcome_remain, buf);
    lv_obj_set_style_text_color(s_welcome_remain, lv_color_hex(pal.text_sub), 0);
  }
  if (s_welcome_bar && lv_obj_is_valid(s_welcome_bar)) {
    int pct = s_goal_saved ? s_progress_percent : 0;
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    lv_obj_set_style_bg_color(s_welcome_bar, lv_color_hex(pal.text_sub), LV_PART_INDICATOR);
    lv_bar_set_value(s_welcome_bar, pct, LV_ANIM_OFF);
  }
}

static void ensure_hub_pager(void) {
  if (!s_stage || !lv_obj_is_valid(s_stage)) return;
  if (s_hub_pager && lv_obj_is_valid(s_hub_pager)) return;
  s_hub_pager = lv_obj_create(s_stage);
  lv_obj_set_size(s_hub_pager, 22, 8);
  // 홈 버튼은 화면 아래까지 닿지만 가운데 30px 틈이 있다. 점은 그 틈에만 둔다.
  lv_obj_align(s_hub_pager, LV_ALIGN_BOTTOM_MID, 0, -4);
  lv_obj_set_style_bg_opa(s_hub_pager, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(s_hub_pager, 0, 0);
  lv_obj_set_style_pad_all(s_hub_pager, 0, 0);
  lv_obj_clear_flag(s_hub_pager, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(s_hub_pager, LV_OBJ_FLAG_CLICKABLE);
  auto make_dot = [](lv_coord_t x) {
    lv_obj_t* dot = lv_obj_create(s_hub_pager);
    lv_obj_set_size(dot, 6, 6);
    lv_obj_set_pos(dot, x, 1);
    lv_obj_set_style_radius(dot, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_border_width(dot, 0, 0);
    lv_obj_set_style_pad_all(dot, 0, 0);
    lv_obj_clear_flag(dot, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_clear_flag(dot, LV_OBJ_FLAG_CLICKABLE);
    return dot;
  };
  s_hub_dot_left = make_dot(0);
  s_hub_dot_right = make_dot(16);
}

static void refresh_hub_pager(void) {
  if (!s_hub_dot_left || !lv_obj_is_valid(s_hub_dot_left)) return;
  if (!s_hub_dot_right || !lv_obj_is_valid(s_hub_dot_right)) return;
  // 반가워요 화면이 왼쪽 페이지다. 지금 보고 있는 쪽 점이 본문색(다크에서는 흰색)이다.
  const bool welcome = s_hub_page_idx == 0;
  lv_obj_set_style_bg_color(s_hub_dot_left, lv_color_hex(welcome ? ui_pal().text : ui_pal().border), 0);
  lv_obj_set_style_bg_opa(s_hub_dot_left, LV_OPA_COVER, 0);
  lv_obj_set_style_bg_color(s_hub_dot_right, lv_color_hex(welcome ? ui_pal().border : ui_pal().text), 0);
  lv_obj_set_style_bg_opa(s_hub_dot_right, LV_OPA_COVER, 0);
}

static void set_hub_pager_visible(bool visible) {
  if (!visible) {
    if (s_hub_pager && lv_obj_is_valid(s_hub_pager)) {
      lv_obj_add_flag(s_hub_pager, LV_OBJ_FLAG_HIDDEN);
    }
    return;
  }
  ensure_hub_pager();
  if (!s_hub_pager || !lv_obj_is_valid(s_hub_pager)) return;
  refresh_hub_pager();
  lv_obj_clear_flag(s_hub_pager, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_hub_pager);
}

static void switch_hub_page(uint8_t page_idx, bool animated) {
  if (!s_entry_hub || !lv_obj_is_valid(s_entry_hub) ||
      !s_welcome_page || !lv_obj_is_valid(s_welcome_page)) return;
  if (page_idx > 1) page_idx = 1;
  s_hub_page_idx = page_idx;
  lv_coord_t welcome_x = page_idx == 0 ? 0 : -ui_w();
  lv_coord_t hub_x = page_idx == 0 ? ui_w() : 0;
  if (animated) {
    animate_homework_page_x(s_welcome_page, welcome_x);
    animate_homework_page_x(s_entry_hub, hub_x);
  } else {
    lv_obj_set_x(s_welcome_page, welcome_x);
    lv_obj_set_x(s_entry_hub, hub_x);
  }
  sync_topbar_for_page();
  update_study_badge();
  if (s_hub_pager && lv_obj_is_valid(s_hub_pager) &&
      !lv_obj_has_flag(s_hub_pager, LV_OBJ_FLAG_HIDDEN)) {
    refresh_hub_pager();
    lv_obj_move_foreground(s_hub_pager);
  }
}

static void hub_pages_swipe_cb(lv_event_t* e) {
  if (!s_entry_hub || !lv_obj_is_valid(s_entry_hub)) return;
  if (lv_obj_has_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN) &&
      (!s_welcome_page || lv_obj_has_flag(s_welcome_page, LV_OBJ_FLAG_HIDDEN))) return;
  lv_event_code_t code = lv_event_get_code(e);
  lv_indev_t* indev = lv_event_get_indev(e);
  if (!indev) return;

  if (code == LV_EVENT_PRESSED) {
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    s_hub_swipe_x = p.x;
    s_hub_swipe_y = p.y;
    s_hub_swipe_tracking = true;
    s_hub_swipe_handled = false;
    return;
  }
  if (code == LV_EVENT_PRESSING && s_hub_swipe_tracking && !s_hub_swipe_handled) {
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    lv_coord_t dx = p.x - s_hub_swipe_x;
    lv_coord_t dy = p.y - s_hub_swipe_y;
    lv_coord_t adx = dx < 0 ? -dx : dx;
    lv_coord_t ady = dy < 0 ? -dy : dy;
    if (adx >= 55 && adx > ady + 18) {
      if (dx > 0 && s_hub_page_idx == 1) {
        switch_hub_page(0, true);
        s_hub_swipe_handled = true;
        suppress_tap_temporarily(320);
      } else if (dx < 0 && s_hub_page_idx == 0) {
        switch_hub_page(1, true);
        s_hub_swipe_handled = true;
        suppress_tap_temporarily(320);
      }
    }
    return;
  }
  if (code == LV_EVENT_RELEASED || code == LV_EVENT_PRESS_LOST) {
    s_hub_swipe_tracking = false;
    s_hub_swipe_handled = false;
  }
}

static void show_entry_hub_overlay(uint8_t page_idx) {
  if (!s_stage || !lv_obj_is_valid(s_stage) || !s_homeworks_mode) return;
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) {
    lv_obj_del(s_student_info_screen);
    s_student_info_screen = nullptr;
  }

  if (!s_entry_hub || !lv_obj_is_valid(s_entry_hub)) {
    s_entry_hub = lv_obj_create(s_stage);
    lv_obj_set_size(s_entry_hub, lv_pct(100), lv_pct(100));
    const UiPalette& pal = ui_pal();
    lv_obj_set_pos(s_entry_hub, 0, 0);
    lv_obj_set_style_bg_color(s_entry_hub, lv_color_hex(pal.surface_base), 0);
    lv_obj_set_style_bg_opa(s_entry_hub, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(s_entry_hub, 0, 0);
    lv_obj_set_style_radius(s_entry_hub, 0, 0);
    lv_obj_set_style_pad_all(s_entry_hub, 0, 0);
    lv_obj_set_scrollbar_mode(s_entry_hub, LV_SCROLLBAR_MODE_OFF);
    lv_obj_clear_flag(s_entry_hub, LV_OBJ_FLAG_SCROLLABLE);
    if (s_global_font) lv_obj_set_style_text_font(s_entry_hub, s_global_font, 0);

    // 두 페이지가 같이 쓰는 상단. 슬라이드와 분리해 항상 같은 자리에 둔다.
    s_hub_topbar = lv_obj_create(s_stage);
    lv_obj_set_size(s_hub_topbar, ui_is_round() ? 250 : ui_w(), 40);
    if (ui_is_round()) lv_obj_align(s_hub_topbar, LV_ALIGN_TOP_MID, 0, ui_pad() / 2);
    else lv_obj_set_pos(s_hub_topbar, 0, 0);
    lv_obj_set_style_bg_color(s_hub_topbar, lv_color_hex(pal.surface_base), 0);
    lv_obj_set_style_bg_opa(s_hub_topbar, ui_is_round() ? LV_OPA_TRANSP : LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(s_hub_topbar, 0, 0);
    lv_obj_set_style_radius(s_hub_topbar, 0, 0);
    lv_obj_set_style_pad_all(s_hub_topbar, 0, 0);
    lv_obj_clear_flag(s_hub_topbar, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_clear_flag(s_hub_topbar, LV_OBJ_FLAG_CLICKABLE);

    s_entry_name_label = lv_label_create(s_hub_topbar);
    lv_obj_set_width(s_entry_name_label, 120);
    lv_obj_set_style_text_color(s_entry_name_label, lv_color_hex(pal.text), 0);
    lv_obj_set_style_text_font(s_entry_name_label, &kakao_kr_16, 0);
    lv_label_set_long_mode(s_entry_name_label, LV_LABEL_LONG_DOT);
    lv_label_set_text(s_entry_name_label, s_student_name_cache.c_str());
    lv_obj_align(s_entry_name_label, LV_ALIGN_LEFT_MID, 16, 0);

    s_status_badge = lv_obj_create(s_hub_topbar);
    lv_obj_set_height(s_status_badge, 24);
    lv_obj_set_width(s_status_badge, LV_SIZE_CONTENT);
    lv_obj_set_style_radius(s_status_badge, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_bg_color(s_status_badge, lv_color_hex(pal.surface_field), 0);
    lv_obj_set_style_border_width(s_status_badge, 0, 0);
    lv_obj_set_style_shadow_width(s_status_badge, 0, 0);
    lv_obj_set_style_pad_hor(s_status_badge, 10, 0);
    lv_obj_set_style_pad_ver(s_status_badge, 0, 0);
    lv_obj_clear_flag(s_status_badge, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_align(s_status_badge, LV_ALIGN_LEFT_MID, 12, 0);
    lv_obj_add_flag(s_status_badge, LV_OBJ_FLAG_HIDDEN);
    s_status_badge_lbl = lv_label_create(s_status_badge);
    lv_obj_set_style_text_font(s_status_badge_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_status_badge_lbl, lv_color_hex(pal.text_sub), 0);
    lv_label_set_text(s_status_badge_lbl, u8"휴식중");
    lv_obj_center(s_status_badge_lbl);

    s_hub_clock_label = lv_label_create(s_hub_topbar);
    lv_obj_set_style_text_color(s_hub_clock_label, lv_color_hex(pal.text), 0);
    lv_obj_set_style_text_font(s_hub_clock_label, &kakao_kr_16, 0);
    struct tm ti;
    if (getLocalTime(&ti, 0)) {
      char buf[8]; snprintf(buf, sizeof(buf), "%02d:%02d", ti.tm_hour, ti.tm_min);
      lv_label_set_text(s_hub_clock_label, buf);
    } else {
      lv_label_set_text(s_hub_clock_label, "--:--");
    }
    lv_obj_align(s_hub_clock_label, LV_ALIGN_CENTER, 0, 0);

    s_hub_battery_widget = lv_obj_create(s_hub_topbar);
    lv_obj_set_size(s_hub_battery_widget, 84, 28);
    lv_obj_set_style_bg_opa(s_hub_battery_widget, LV_OPA_TRANSP, 0);
    lv_obj_set_style_border_width(s_hub_battery_widget, 0, 0);
    lv_obj_set_style_pad_all(s_hub_battery_widget, 0, 0);
    lv_obj_set_flex_flow(s_hub_battery_widget, LV_FLEX_FLOW_ROW);
    lv_obj_set_flex_align(s_hub_battery_widget, LV_FLEX_ALIGN_END, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
    lv_obj_set_style_pad_column(s_hub_battery_widget, 6, 0);
    lv_obj_clear_flag(s_hub_battery_widget, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_clear_flag(s_hub_battery_widget, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_align(s_hub_battery_widget, LV_ALIGN_RIGHT_MID, -12, 0);
    s_hub_battery_label = lv_label_create(s_hub_battery_widget);
    lv_label_set_text(s_hub_battery_label, "");
    lv_obj_set_style_text_color(s_hub_battery_label, lv_color_hex(pal.text_sub), 0);
    lv_obj_set_style_text_font(s_hub_battery_label, &kakao_kr_16, 0);
    battery_glyph_create(s_hub_battery_widget, pal.text_sub);

    // --- 2x2 grid buttons ---
    const lv_coord_t btn_w = ui_is_round() ? 138 : 116;
    const lv_coord_t btn_h = ui_is_round() ? 112 : 90;
    const lv_coord_t gap_h = ui_is_round() ? 20 : 30;
    const lv_coord_t gap_v = ui_is_round() ? 16 : 12;
    const lv_coord_t margin_x = (ui_w() - btn_w * 2 - gap_h) / 2;
    const lv_coord_t grid_h = btn_h * 2 + gap_v;
    const lv_coord_t grid_y = ui_is_round() ? (ui_h() - grid_h) / 2 + 10 : 42;
    const lv_coord_t col1_x = margin_x, col2_x = margin_x + btn_w + gap_h;
    const lv_coord_t row1_y = grid_y, row2_y = grid_y + btn_h + gap_v;

    auto make_grid_btn = [](lv_obj_t* parent, const char* text, lv_coord_t x, lv_coord_t y,
                            lv_coord_t w, lv_coord_t h,
                            const lv_img_dsc_t* icon) -> lv_obj_t* {
      lv_obj_t* btn = lv_btn_create(parent);
      lv_obj_set_size(btn, w, h);
      lv_obj_set_pos(btn, x, y);
      const UiPalette& gp = ui_pal();
      lv_obj_set_style_radius(btn, 20, 0);
      lv_obj_set_style_bg_color(btn, lv_color_hex(gp.surface_panel), 0);
      lv_obj_set_style_bg_color(btn, lv_color_hex(gp.surface_field), LV_STATE_PRESSED);
      lv_obj_set_style_border_width(btn, 0, 0);
      lv_obj_set_style_shadow_width(btn, 0, 0);
      lv_obj_set_style_pad_all(btn, 0, 0);
      if (icon) {
        lv_obj_t* img = lv_img_create(btn);
        lv_img_set_src(img, icon);
        lv_obj_set_style_img_recolor(img, lv_color_hex(gp.text), 0);
        lv_obj_set_style_img_recolor_opa(img, LV_OPA_COVER, 0);
        // 아이콘 48 + 간격 4 + 글자 한 줄을 한 묶음으로 보고 버튼 세로 가운데에 둔다.
        const lv_coord_t label_h = lv_font_get_line_height(&kakao_kr_16);
        const lv_coord_t block_top = (h - (48 + 4 + label_h)) / 2;
        lv_obj_align(img, LV_ALIGN_TOP_MID, 0, block_top);
        lv_obj_t* lbl = lv_label_create(btn);
        lv_obj_set_style_text_font(lbl, &kakao_kr_16, 0);
        lv_obj_set_style_text_color(lbl, lv_color_hex(gp.text), 0);
        lv_label_set_text(lbl, text);
        lv_obj_align(lbl, LV_ALIGN_TOP_MID, 0, block_top + 48 + 4);
      } else {
        lv_obj_t* lbl = lv_label_create(btn);
        if (s_global_font) lv_obj_set_style_text_font(lbl, s_global_font, 0);
        lv_obj_set_style_text_color(lbl, lv_color_hex(gp.text), 0);
        lv_label_set_text(lbl, text);
        lv_obj_center(lbl);
      }
      lv_obj_add_flag(btn, LV_OBJ_FLAG_EVENT_BUBBLE);
      return btn;
    };

    s_welcome_page = lv_obj_create(s_stage);
    lv_obj_set_size(s_welcome_page, ui_w(), ui_h());
    lv_obj_set_pos(s_welcome_page, -ui_w(), 0);
    lv_obj_set_style_bg_color(s_welcome_page, lv_color_hex(pal.surface_base), 0);
    lv_obj_set_style_bg_opa(s_welcome_page, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(s_welcome_page, 0, 0);
    lv_obj_set_style_radius(s_welcome_page, 0, 0);
    lv_obj_set_style_pad_all(s_welcome_page, 0, 0);
    lv_obj_clear_flag(s_welcome_page, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_add_flag(s_welcome_page, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_add_event_cb(s_welcome_page, hub_pages_swipe_cb, LV_EVENT_ALL, NULL);

    // 워치식 둥근 바탕 두 장. 글자와 버튼은 예전처럼 페이지에 직접 놓이고, 이 바탕은 뒤에 깔리기만 한다.
    auto make_platter = [](lv_obj_t* parent, lv_coord_t y, lv_coord_t h) {
      lv_obj_t* box = lv_obj_create(parent);
      lv_obj_set_size(box, 304, h);
      lv_obj_set_pos(box, 8 + s_welcome_dx, y + s_welcome_dy);
      lv_obj_set_style_radius(box, 20, 0);
      lv_obj_set_style_bg_color(box, lv_color_hex(ui_pal().surface_panel), 0);
      lv_obj_set_style_bg_opa(box, LV_OPA_COVER, 0);
      lv_obj_set_style_border_width(box, 0, 0);
      lv_obj_set_style_pad_all(box, 0, 0);
      lv_obj_clear_flag(box, LV_OBJ_FLAG_SCROLLABLE);
      lv_obj_clear_flag(box, LV_OBJ_FLAG_CLICKABLE);
    };
    // 프로필 그림(y 50~98) 오른쪽에 인사말과 도착·하원 한 줄을 두 줄로 쌓아 그림 높이에 맞춘다.
    // 하원 쪽을 누르면 시간 선택 창이 뜬다. 그 아래는 전부 오늘 목표 카드가 쓴다.
    make_platter(s_welcome_page, 116, 108);   // 오늘 목표 + 진행 (도착 줄과 18px 띄움)

    s_welcome_avatar = lv_obj_create(s_welcome_page);
    lv_obj_set_size(s_welcome_avatar, kAvatarSide, kAvatarSide);
    lv_obj_align(s_welcome_avatar, LV_ALIGN_TOP_LEFT, 16 + s_welcome_dx, 50 + s_welcome_dy);
    lv_obj_set_style_radius(s_welcome_avatar, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_clip_corner(s_welcome_avatar, true, 0);
    lv_obj_set_style_bg_color(s_welcome_avatar, lv_color_hex(ui_pal().surface_field), 0);
    lv_obj_set_style_bg_opa(s_welcome_avatar, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(s_welcome_avatar, 0, 0);
    lv_obj_set_style_pad_all(s_welcome_avatar, 0, 0);
    lv_obj_clear_flag(s_welcome_avatar, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_add_flag(s_welcome_avatar, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_add_flag(s_welcome_avatar, LV_OBJ_FLAG_EVENT_BUBBLE);
    lv_obj_add_event_cb(s_welcome_avatar, [](lv_event_t* e) {
      (void)e;
      if (is_tap_suppressed()) return;
      show_avatar_picker();
    }, LV_EVENT_CLICKED, NULL);
    s_welcome_avatar_img = lv_img_create(s_welcome_avatar);
    lv_obj_center(s_welcome_avatar_img);
    lv_obj_add_flag(s_welcome_avatar_img, LV_OBJ_FLAG_HIDDEN);
    s_welcome_avatar_lbl = lv_label_create(s_welcome_avatar);
    lv_obj_set_style_text_font(s_welcome_avatar_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_avatar_lbl, lv_color_hex(pal.text), 0);
    lv_obj_set_style_text_align(s_welcome_avatar_lbl, LV_TEXT_ALIGN_CENTER, 0);
    lv_label_set_text(s_welcome_avatar_lbl, "");
    lv_obj_center(s_welcome_avatar_lbl);

    s_welcome_hello = lv_label_create(s_welcome_page);
    lv_obj_set_width(s_welcome_hello, 228);
    lv_obj_set_style_text_font(s_welcome_hello, &kakao_kr_24, 0);
    lv_obj_set_style_text_color(s_welcome_hello, lv_color_hex(pal.text), 0);
    // 프로필 그림 바로 오른쪽에서 왼쪽 정렬 (그림 48 + 간격 12).
    lv_obj_set_style_text_align(s_welcome_hello, LV_TEXT_ALIGN_LEFT, 0);
    // 한 줄로만 보인다(이름이 길면 끝을 ...으로 줄임). 아래 줄과 합쳐 그림 높이 48에 맞춘다.
    lv_label_set_long_mode(s_welcome_hello, LV_LABEL_LONG_DOT);
    lv_obj_set_height(s_welcome_hello, lv_font_get_line_height(&kakao_kr_24));
    lv_obj_align(s_welcome_hello, LV_ALIGN_TOP_LEFT, 16 + kAvatarSide + 12 + s_welcome_dx, 48 + s_welcome_dy);

    lv_obj_t* arrival_row = lv_obj_create(s_welcome_page);
    lv_obj_set_size(arrival_row, 244, 32);
    lv_obj_align(arrival_row, LV_ALIGN_TOP_LEFT, 16 + kAvatarSide + 12 + s_welcome_dx, 72 + s_welcome_dy);
    lv_obj_clear_flag(arrival_row, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_set_style_bg_opa(arrival_row, LV_OPA_TRANSP, 0);
    lv_obj_set_style_border_width(arrival_row, 0, 0);
    lv_obj_set_style_pad_all(arrival_row, 0, 0);
    lv_obj_clear_flag(arrival_row, LV_OBJ_FLAG_SCROLLABLE);

    s_welcome_arrival = lv_label_create(arrival_row);
    lv_obj_set_style_text_font(s_welcome_arrival, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_arrival, lv_color_hex(pal.text_sub), 0);
    lv_label_set_long_mode(s_welcome_arrival, LV_LABEL_LONG_CLIP);
    lv_obj_align(s_welcome_arrival, LV_ALIGN_LEFT_MID, 0, 0);
    s_welcome_arrival_delta = lv_label_create(arrival_row);
    lv_obj_set_style_text_font(s_welcome_arrival_delta, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_arrival_delta, lv_color_hex(0x33A373), 0);
    lv_obj_add_flag(s_welcome_arrival_delta, LV_OBJ_FLAG_HIDDEN);

    load_depart_time();
    s_depart_btn = lv_btn_create(s_welcome_page);
    lv_obj_set_height(s_depart_btn, 32);
    lv_obj_set_style_radius(s_depart_btn, LV_RADIUS_CIRCLE, 0);
    // 버튼 모양 없이 글자만 보인다. 누르는 동안에만 회색 바탕이 나타난다.
    lv_obj_set_style_bg_color(s_depart_btn, lv_color_hex(pal.surface_field), 0);
    lv_obj_set_style_bg_opa(s_depart_btn, LV_OPA_TRANSP, 0);
    lv_obj_set_style_bg_opa(s_depart_btn, LV_OPA_COVER, LV_STATE_PRESSED);
    lv_obj_set_style_border_width(s_depart_btn, 0, 0);
    lv_obj_set_style_shadow_width(s_depart_btn, 0, 0);
    lv_obj_set_style_pad_hor(s_depart_btn, 4, 0);
    lv_obj_add_flag(s_depart_btn, LV_OBJ_FLAG_EVENT_BUBBLE);
    s_depart_lbl = lv_label_create(s_depart_btn);
    lv_label_set_recolor(s_depart_lbl, true);
    lv_obj_set_style_text_font(s_depart_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_depart_lbl, lv_color_hex(pal.text), 0);
    lv_obj_center(s_depart_lbl);
    lv_obj_add_event_cb(s_depart_btn, [](lv_event_t* e) {
      (void)e;
      if (is_tap_suppressed()) return;
      show_depart_popup();
    }, LV_EVENT_CLICKED, NULL);

    s_welcome_counts = lv_label_create(s_welcome_page);
    lv_obj_set_width(s_welcome_counts, 272);
    lv_obj_set_style_text_font(s_welcome_counts, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_counts, lv_color_hex(0x33A373), 0);
    lv_obj_align(s_welcome_counts, LV_ALIGN_TOP_LEFT, 24 + s_welcome_dx, 128 + s_welcome_dy);

    // 오른쪽 열(정답률·수정): 아래 "남은 시간"과 같은 오른쪽 끝(화면 296)에 맞춘다.
    auto make_right_stat = [&](lv_coord_t y) -> lv_obj_t* {
      lv_obj_t* l = lv_label_create(s_welcome_page);
      lv_obj_set_style_text_font(l, &kakao_kr_16, 0);
      lv_obj_set_style_text_color(l, lv_color_hex(pal.text_sub), 0);
      lv_obj_set_style_text_align(l, LV_TEXT_ALIGN_RIGHT, 0);
      lv_obj_align(l, LV_ALIGN_TOP_RIGHT, -24 - s_welcome_dx, y + s_welcome_dy);
      return l;
    };
    s_welcome_accuracy = make_right_stat(150);

    s_welcome_today = lv_label_create(s_welcome_page);
    lv_obj_set_width(s_welcome_today, 190);
    lv_label_set_long_mode(s_welcome_today, LV_LABEL_LONG_CLIP);
    lv_obj_set_style_text_font(s_welcome_today, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_today, lv_color_hex(pal.text_sub), 0);
    lv_obj_align(s_welcome_today, LV_ALIGN_TOP_LEFT, 24 + s_welcome_dx, 150 + s_welcome_dy);

    s_welcome_plan = lv_label_create(s_welcome_page);
    lv_obj_set_style_text_font(s_welcome_plan, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_plan, lv_color_hex(0x33A373), 0);
    lv_obj_align(s_welcome_plan, LV_ALIGN_TOP_LEFT, 24 + s_welcome_dx, 172 + s_welcome_dy);

    s_welcome_remain = lv_label_create(s_welcome_page);
    lv_obj_set_style_text_font(s_welcome_remain, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_welcome_remain, lv_color_hex(ui_pal().text_sub), 0);
    lv_obj_set_style_text_align(s_welcome_remain, LV_TEXT_ALIGN_RIGHT, 0);
    // 둥근 바탕 안쪽 오른쪽 끝(화면 296)에 맞춘다.
    lv_obj_align(s_welcome_remain, LV_ALIGN_TOP_RIGHT, -24 - s_welcome_dx, 172 + s_welcome_dy);

    s_welcome_bar = lv_bar_create(s_welcome_page);
    lv_obj_set_size(s_welcome_bar, 272, 8);
    lv_obj_align(s_welcome_bar, LV_ALIGN_TOP_LEFT, 24 + s_welcome_dx, 200 + s_welcome_dy);
    lv_obj_set_style_radius(s_welcome_bar, LV_RADIUS_CIRCLE, 0);
    // 기본 테마는 막대 바탕을 20% 농도로만 칠해 어두운 카드 위에서 거의 안 보인다.
    // 바탕은 불투명한 회색, 채움은 본문 보조색(덜 튀는 회색)으로 둔다.
    lv_obj_set_style_bg_color(s_welcome_bar, lv_color_hex(pal.surface_field), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(s_welcome_bar, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_bg_color(s_welcome_bar, lv_color_hex(pal.text_sub), LV_PART_INDICATOR);
    lv_obj_set_style_bg_opa(s_welcome_bar, LV_OPA_COVER, LV_PART_INDICATOR);
    lv_bar_set_range(s_welcome_bar, 0, 100);
    lv_bar_set_value(s_welcome_bar, 0, LV_ANIM_OFF);
    refresh_welcome_labels();

    lv_obj_add_event_cb(s_entry_hub, hub_pages_swipe_cb, LV_EVENT_ALL, NULL);

    lv_obj_t* hw_btn = make_grid_btn(s_entry_hub, u8"과제", col1_x, row1_y, btn_w, btn_h,
                                      &icons8_menu_list_48);
    lv_obj_add_event_cb(hw_btn, [](lv_event_t* e) {
      (void)e;
      if (is_tap_suppressed()) return;
      if (s_hub_clock_timer) { lv_timer_del(s_hub_clock_timer); s_hub_clock_timer = nullptr; }
      if (s_entry_hub && lv_obj_is_valid(s_entry_hub)) {
        lv_obj_add_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN);
      }
      if (s_welcome_page && lv_obj_is_valid(s_welcome_page)) {
        lv_obj_add_flag(s_welcome_page, LV_OBJ_FLAG_HIDDEN);
      }
      if (s_hub_topbar && lv_obj_is_valid(s_hub_topbar)) {
        lv_obj_add_flag(s_hub_topbar, LV_OBJ_FLAG_HIDDEN);
      }
      set_hub_pager_visible(false);
      if (s_pages && lv_obj_is_valid(s_pages)) lv_obj_clear_flag(s_pages, LV_OBJ_FLAG_HIDDEN);
      if (s_fab && lv_obj_is_valid(s_fab)) lv_obj_clear_flag(s_fab, LV_OBJ_FLAG_HIDDEN);
      if (s_bottom_handle && lv_obj_is_valid(s_bottom_handle)) lv_obj_clear_flag(s_bottom_handle, LV_OBJ_FLAG_HIDDEN);
      if (s_bottom_sheet && lv_obj_is_valid(s_bottom_sheet)) lv_obj_clear_flag(s_bottom_sheet, LV_OBJ_FLAG_HIDDEN);
      if (s_snackbar && lv_obj_is_valid(s_snackbar) && s_snackbar_type > 0) lv_obj_clear_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
    }, LV_EVENT_CLICKED, NULL);

    lv_obj_t* watch_btn = make_grid_btn(s_entry_hub, u8"스탑", col2_x, row1_y, btn_w, btn_h,
                                        &icons8_menu_stopwatch_48);
    lv_obj_add_event_cb(watch_btn, [](lv_event_t* e) {
      (void)e;
      if (is_tap_suppressed()) return;
      show_stopwatch_screen();
    }, LV_EVENT_CLICKED, NULL);

    lv_obj_t* info_btn = make_grid_btn(s_entry_hub, u8"정보", col1_x, row2_y, btn_w, btn_h,
                                       &icons8_menu_info_48);
    lv_obj_add_event_cb(info_btn, [](lv_event_t* e) {
      (void)e;
      if (is_tap_suppressed()) return;
      show_student_info_screen();
    }, LV_EVENT_CLICKED, NULL);

    lv_obj_t* settings_btn = make_grid_btn(s_entry_hub, u8"설정", col2_x, row2_y, btn_w, btn_h,
                                          &icons8_menu_settings_48);
    lv_obj_add_event_cb(settings_btn, [](lv_event_t* e) {
      (void)e;
      if (is_tap_suppressed()) return;
      ui_port_show_settings(FIRMWARE_VERSION);
    }, LV_EVENT_CLICKED, NULL);

    // Clock + battery refresh timer (30s interval)
    if (s_hub_clock_timer) { lv_timer_del(s_hub_clock_timer); s_hub_clock_timer = nullptr; }
    s_hub_clock_timer = lv_timer_create(hub_clock_timer_cb, 30000, NULL);
    lv_timer_set_repeat_count(s_hub_clock_timer, -1);
  }

  if (s_entry_name_label && lv_obj_is_valid(s_entry_name_label)) {
    lv_label_set_text(s_entry_name_label, s_student_name_cache.c_str());
  }
  refresh_welcome_labels();
  switch_hub_page(page_idx, false);
  if (s_welcome_page && lv_obj_is_valid(s_welcome_page)) {
    lv_obj_clear_flag(s_welcome_page, LV_OBJ_FLAG_HIDDEN);
    lv_obj_move_foreground(s_welcome_page);
  }
  lv_obj_clear_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_entry_hub);
  if (s_hub_topbar && lv_obj_is_valid(s_hub_topbar)) {
    lv_obj_clear_flag(s_hub_topbar, LV_OBJ_FLAG_HIDDEN);
    lv_obj_move_foreground(s_hub_topbar);
  }
  set_hub_pager_visible(true);
  if (s_pages && lv_obj_is_valid(s_pages)) lv_obj_add_flag(s_pages, LV_OBJ_FLAG_HIDDEN);
  if (s_fab && lv_obj_is_valid(s_fab)) lv_obj_add_flag(s_fab, LV_OBJ_FLAG_HIDDEN);
  if (s_bottom_handle && lv_obj_is_valid(s_bottom_handle)) lv_obj_add_flag(s_bottom_handle, LV_OBJ_FLAG_HIDDEN);
  if (s_bottom_sheet && lv_obj_is_valid(s_bottom_sheet)) lv_obj_add_flag(s_bottom_sheet, LV_OBJ_FLAG_HIDDEN);
  if (s_snackbar && lv_obj_is_valid(s_snackbar)) lv_obj_add_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
  if (g_bottom_sheet_open) {
    set_bottom_sheet_position(ui_sheet_closed_y());
    g_bottom_sheet_open = false;
  }
  update_hub_battery();
  hub_clock_timer_cb(nullptr);
  if (!s_hub_clock_timer) {
    s_hub_clock_timer = lv_timer_create(hub_clock_timer_cb, 30000, NULL);
    lv_timer_set_repeat_count(s_hub_clock_timer, -1);
  }
  screensaver_attach_activity(s_entry_hub);
}

static void show_bind_confirm_popup(const char* student_id, const char* student_name) {
  if (!student_id || !*student_id) return;
  if (s_bind_confirm_popup && lv_obj_is_valid(s_bind_confirm_popup)) return;
  s_pending_bind_student_id = student_id;
  s_pending_bind_student_name = (student_name && *student_name) ? String(student_name) : u8"학생";

  s_bind_confirm_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_bind_confirm_popup, 288, 160);
  lv_obj_center(s_bind_confirm_popup);
  lv_obj_set_style_bg_color(s_bind_confirm_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_bind_confirm_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_bind_confirm_popup, 1, 0);
  lv_obj_set_style_border_color(s_bind_confirm_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_bind_confirm_popup);
  lv_obj_set_style_pad_row(s_bind_confirm_popup, 10, 0);
  lv_obj_clear_flag(s_bind_confirm_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_bind_confirm_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_bind_confirm_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_bind_confirm_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  String message;
  message = s_pending_bind_student_name + u8" 학생으로 로그인할까요?";
  lv_label_set_text(msg, message.c_str());

  lv_obj_t* row = lv_obj_create(s_bind_confirm_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_set_scrollbar_mode(row, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* cancel_btn = lv_btn_create(row);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(cancel_btn);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_bind_confirm_popup();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* confirm_btn = lv_btn_create(row);
  lv_obj_set_size(confirm_btn, 124, 44);
  style_pill_confirm(confirm_btn);
  lv_obj_set_style_border_width(confirm_btn, 0, 0);
  lv_obj_t* confirm_lbl = lv_label_create(confirm_btn);
  lv_obj_set_style_text_font(confirm_lbl, &kakao_kr_16, 0);
  lv_label_set_text(confirm_lbl, u8"확인");
  lv_obj_center(confirm_lbl);
  lv_obj_add_event_cb(confirm_btn, [](lv_event_t* e) {
    (void)e;
    const String sid = s_pending_bind_student_id;
    const String name = s_pending_bind_student_name;
    close_bind_confirm_popup();
    if (sid.length() == 0) return;
    // ack 성공 전까지 홈으로 전환하지 않는다 (경합/실패 시 잘못된 바인딩 방지)
    begin_bind_request(sid.c_str(), name.c_str(), "");
  }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_bind_confirm_popup);
}

// ===== PIN 로그인 / ack 대기 바인딩 =====
static void update_pin_dots(void) {
  for (int i = 0; i < PIN_LEN; i++) {
    if (!s_pin_dots[i] || !lv_obj_is_valid(s_pin_dots[i])) continue;
    const bool filled = i < (int)s_pin_len;
    lv_obj_set_style_bg_color(s_pin_dots[i], lv_color_hex(filled ? ui_pal().accent : ui_pal().surface_field), 0);
    lv_obj_set_style_bg_opa(s_pin_dots[i], LV_OPA_COVER, 0);
  }
}

static void set_pin_hint(const char* text, uint32_t color) {
  if (!s_pin_hint_lbl || !lv_obj_is_valid(s_pin_hint_lbl)) return;
  lv_label_set_text(s_pin_hint_lbl, text ? text : "");
  lv_obj_set_style_text_color(s_pin_hint_lbl, lv_color_hex(color), 0);
}

static void set_pin_title_for_mode(void) {
  if (!s_pin_title_lbl || !lv_obj_is_valid(s_pin_title_lbl)) return;
  String t;
  if (s_pin_setup_mode) t = s_pin_student_name + u8" 학생 PIN번호를 설정하세요.";
  else t = s_pin_student_name + u8" 학생으로 로그인할까요?";
  lv_label_set_text(s_pin_title_lbl, t.c_str());
}

static void pin_lock_timer_cb(lv_timer_t* t) {
  (void)t;
  s_pin_lock_seconds--;
  if (s_pin_lock_seconds <= 0) {
    s_pin_locked = false;
    if (s_pin_lock_timer) { lv_timer_del(s_pin_lock_timer); s_pin_lock_timer = nullptr; }
    set_pin_hint(u8"다시 시도해 주세요", 0x33A373);
    return;
  }
  char buf[64];
  int m = s_pin_lock_seconds / 60, s = s_pin_lock_seconds % 60;
  snprintf(buf, sizeof(buf), u8"잠금됨 · %d:%02d 후 재시도", m, s);
  set_pin_hint(buf, 0xE0A23D);
}

static void start_pin_lock_countdown(int seconds) {
  if (seconds <= 0) seconds = 300;
  s_pin_locked = true;
  s_pin_lock_seconds = seconds;
  if (s_pin_lock_timer) { lv_timer_del(s_pin_lock_timer); s_pin_lock_timer = nullptr; }
  s_pin_lock_timer = lv_timer_create(pin_lock_timer_cb, 1000, nullptr);
  lv_timer_set_repeat_count(s_pin_lock_timer, -1);
  char buf[64];
  int m = seconds / 60, s = seconds % 60;
  snprintf(buf, sizeof(buf), u8"잠금됨 · %d:%02d 후 재시도", m, s);
  set_pin_hint(buf, 0xE0A23D);
}

static void pin_digit_cb(lv_event_t* e) {
  if (s_pin_locked) return;
  if (s_pin_len >= PIN_LEN) return;
  intptr_t d = (intptr_t)lv_event_get_user_data(e);
  s_pin_buf[s_pin_len++] = (char)('0' + (int)d);
  s_pin_buf[s_pin_len] = '\0';
  update_pin_dots();
  if (s_pin_len >= PIN_LEN) {
    // 4자리 완성 → 자동 제출
    begin_bind_request(s_pin_student_id.c_str(), s_pin_student_name.c_str(), s_pin_buf);
  }
}

static void pin_del_cb(lv_event_t* e) {
  (void)e;
  if (s_pin_locked) return;
  if (s_pin_len > 0) { s_pin_len--; s_pin_buf[s_pin_len] = '\0'; update_pin_dots(); }
}

static void pin_cancel_cb(lv_event_t* e) {
  (void)e;
  close_pin_page();
}

// 숫자 키는 회색 캡슐에 굵은 숫자, 취소·지우기는 바탕 없이 글자만 (워치 암호 화면 방식).
static lv_obj_t* pin_make_btn(lv_obj_t* parent, const char* text, lv_coord_t x_ofs, lv_coord_t y, lv_coord_t w, lv_coord_t h, bool digit) {
  const UiPalette& pal = ui_pal();
  lv_obj_t* b = lv_btn_create(parent);
  lv_obj_set_size(b, w, h);
  lv_obj_set_style_radius(b, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(b, lv_color_hex(pal.surface_panel), 0);
  lv_obj_set_style_bg_opa(b, digit ? LV_OPA_COVER : LV_OPA_TRANSP, 0);
  lv_obj_set_style_bg_color(b, lv_color_hex(pal.surface_field), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(b, LV_OPA_COVER, LV_STATE_PRESSED);
  lv_obj_set_style_border_width(b, 0, 0);
  lv_obj_set_style_shadow_width(b, 0, 0);
  lv_obj_set_style_pad_all(b, 0, 0);
  lv_obj_align(b, LV_ALIGN_TOP_MID, x_ofs, y);
  lv_obj_t* l = lv_label_create(b);
  lv_obj_set_style_text_font(l, digit ? &kakao_kr_24 : &kakao_kr_16, 0);
  lv_obj_set_style_text_color(l, lv_color_hex(digit ? pal.text : pal.text_sub), 0);
  lv_label_set_text(l, text);
  lv_obj_center(l);
  return b;
}

static void close_pin_page(void) {
  if (s_pin_lock_timer) { lv_timer_del(s_pin_lock_timer); s_pin_lock_timer = nullptr; }
  if (s_pin_page && lv_obj_is_valid(s_pin_page)) lv_obj_del(s_pin_page);
  s_pin_page = nullptr;
  for (int i = 0; i < PIN_LEN; i++) s_pin_dots[i] = nullptr;
  s_pin_title_lbl = nullptr;
  s_pin_hint_lbl = nullptr;
  s_pin_len = 0;
  s_pin_buf[0] = '\0';
  s_pin_locked = false;
  s_pin_lock_seconds = 0;
  if (s_student_list_stale) {
    s_student_list_stale = false;
    fw_publish_list_today();
  }
}

bool ui_port_is_pin_entry_active(void) {
  return s_pin_page && lv_obj_is_valid(s_pin_page);
}

static void show_pin_page(const char* student_id, const char* student_name, bool pin_set) {
  if (!student_id || !*student_id) return;
  fw_mark_ui_stage(20);
  close_pin_page();
  fw_mark_ui_stage(21);
  s_pin_student_id = student_id;
  s_pin_student_name = (student_name && *student_name) ? String(student_name) : u8"학생";
  s_pin_setup_mode = !pin_set;
  s_pin_len = 0;
  s_pin_buf[0] = '\0';

  s_pin_page = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_pin_page, ui_w(), ui_h());
  lv_obj_set_pos(s_pin_page, 0, 0);
  const UiPalette& pal = ui_pal();
  lv_obj_set_style_bg_color(s_pin_page, lv_color_hex(pal.surface_base), 0);
  lv_obj_set_style_bg_opa(s_pin_page, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_pin_page, 0, 0);
  lv_obj_set_style_radius(s_pin_page, 0, 0);
  lv_obj_set_style_pad_all(s_pin_page, 0, 0);
  lv_obj_clear_flag(s_pin_page, LV_OBJ_FLAG_SCROLLABLE);

  s_pin_title_lbl = lv_label_create(s_pin_page);
  lv_obj_set_style_text_font(s_pin_title_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_pin_title_lbl, lv_color_hex(pal.text), 0);
  lv_obj_set_style_text_align(s_pin_title_lbl, LV_TEXT_ALIGN_CENTER, 0);
  // 한 줄로 고정. 이름이 아주 길면 끝을 줄여서 아래 점과 겹치지 않게 한다.
  lv_label_set_long_mode(s_pin_title_lbl, LV_LABEL_LONG_DOT);
  lv_obj_set_size(s_pin_title_lbl, 300, lv_font_get_line_height(&kakao_kr_16));
  lv_obj_align(s_pin_title_lbl, LV_ALIGN_TOP_MID, 0, 8);
  set_pin_title_for_mode();

  for (int i = 0; i < PIN_LEN; i++) {
    lv_obj_t* dot = lv_obj_create(s_pin_page);
    lv_obj_set_size(dot, 12, 12);
    lv_obj_set_style_radius(dot, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_border_width(dot, 0, 0);
    lv_obj_clear_flag(dot, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_align(dot, LV_ALIGN_TOP_MID, (i - 1) * 24 - 12, 34);
    s_pin_dots[i] = dot;
  }
  update_pin_dots();

  s_pin_hint_lbl = lv_label_create(s_pin_page);
  lv_obj_set_style_text_font(s_pin_hint_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_pin_hint_lbl, lv_color_hex(pal.text_sub), 0);
  lv_obj_set_width(s_pin_hint_lbl, 300);
  lv_obj_set_style_text_align(s_pin_hint_lbl, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_align(s_pin_hint_lbl, LV_ALIGN_TOP_MID, 0, 52);
  if (s_pin_setup_mode) set_pin_hint(u8"새 PIN 4자리를 설정하세요", 0x33A373);
  else lv_label_set_text(s_pin_hint_lbl, "");

  const bool round = ui_is_round();
  // 일반 화면 키: 가로 96 x 세로 36, 가로 간격 6, 세로 간격 4. 네 줄이 74~230에 들어간다.
  const lv_coord_t bw = round ? 88 : 96;
  const lv_coord_t bh = round ? 52 : 36;
  const lv_coord_t xo[3] = { round ? (lv_coord_t)-104 : (lv_coord_t)-102, 0, round ? (lv_coord_t)104 : (lv_coord_t)102 };
  const lv_coord_t dy = round ? 60 : 40;
  const lv_coord_t y0 = round ? (ui_h() - (dy * 3 + bh)) / 2 + 24 : 74;
  if (round && s_pin_title_lbl) lv_obj_align(s_pin_title_lbl, LV_ALIGN_TOP_MID, 0, y0 - 78);
  if (round && s_pin_hint_lbl) lv_obj_align(s_pin_hint_lbl, LV_ALIGN_TOP_MID, 0, y0 - 18);
  if (round) {
    for (int i = 0; i < PIN_LEN; i++) {
      if (s_pin_dots[i]) lv_obj_align(s_pin_dots[i], LV_ALIGN_TOP_MID, (i - 1) * 28 - 14, y0 - 40);
    }
  }
  // 숫자 버튼은 PRESSED로 트리거: 작은 버튼에서 터치 미세 떨림으로 CLICKED(press+release 동일 위치)가
  // 간헐적으로 취소되어 입력이 "안 먹는" 현상을 방지한다.
  for (int n = 1; n <= 9; n++) {
    int row = (n - 1) / 3, col = (n - 1) % 3;
    char t[2] = { (char)('0' + n), 0 };
    lv_obj_t* b = pin_make_btn(s_pin_page, t, xo[col], y0 + row * dy, bw, bh, true);
    lv_obj_add_event_cb(b, pin_digit_cb, LV_EVENT_PRESSED, (void*)(intptr_t)n);
  }
  {
    lv_obj_t* b0 = pin_make_btn(s_pin_page, "0", xo[1], y0 + 3 * dy, bw, bh, true);
    lv_obj_add_event_cb(b0, pin_digit_cb, LV_EVENT_PRESSED, (void*)(intptr_t)0);
    lv_obj_t* bc = pin_make_btn(s_pin_page, u8"취소", xo[0], y0 + 3 * dy, bw, bh, false);
    lv_obj_add_event_cb(bc, pin_cancel_cb, LV_EVENT_PRESSED, nullptr);
    lv_obj_t* bd = pin_make_btn(s_pin_page, u8"지우기", xo[2], y0 + 3 * dy, bw, bh, false);
    lv_obj_add_event_cb(bd, pin_del_cb, LV_EVENT_PRESSED, nullptr);
  }
  fw_mark_ui_stage(22);
  screensaver_attach_activity(s_pin_page);
  fw_mark_ui_stage(23);
}

// 카드 클릭 콜백 안에서 곧바로 전체 화면을 만들면 LVGL이 아직 그 터치의 스크롤 관성을
// 처리하는 중이라, 새 화면이 방금 해제된 자리에 잡힐 때 망가진 참조를 따라가며
// 무한 루프에 빠진다(=기기 정지). 한 프레임 미뤄 입력 처리가 끝난 뒤에 화면을 만든다.
static char s_pending_open_sid[64] = {0};
static char s_pending_open_name[96] = {0};
static bool s_pending_open_pin_required = false;
static bool s_pending_open_pin_set = false;
static bool s_pending_open_scheduled = false;
static lv_timer_t* s_pending_open_timer = nullptr;
static uint16_t s_pending_open_wait_ms = 0;

static void open_bind_flow_deferred(lv_timer_t* timer) {
  (void)timer;
  s_pending_open_timer = nullptr;
  // 학생 카드를 누른 손가락이 아직 닿아 있으면, 그 좌표가 PIN 키로 들어가거나
  // 화면을 바꾸는 중 입력이 멈춘다. 손을 뗄 때까지 잠시 기다린다.
  if (M5.Touch.getCount() > 0 && s_pending_open_wait_ms < 800) {
    s_pending_open_wait_ms += 50;
    s_pending_open_timer = lv_timer_create(open_bind_flow_deferred, 50, nullptr);
    lv_timer_set_repeat_count(s_pending_open_timer, 1);
    return;
  }
  s_pending_open_wait_ms = 0;
  s_pending_open_scheduled = false;
  fw_mark_ui_stage(25);
  // PIN 전환은 카드 터치 뒤 80ms 후에 실행되므로, 여기서 입력 장치를 강제로
  // reset하지 않는다. 진행 중인 LVGL 입력 타이머까지 지우면 이후 timer handler가
  // 복구하지 못하고 watchdog으로 재부팅할 수 있다.
  if (s_pending_open_pin_required) {
    show_pin_page(s_pending_open_sid, s_pending_open_name, s_pending_open_pin_set);
  } else {
    show_bind_confirm_popup(s_pending_open_sid, s_pending_open_name);
  }
  fw_mark_ui_stage(26);
}

static void request_bind_flow(const char* sid, const char* name, bool pin_required, bool pin_set) {
  if (s_pending_open_scheduled) return;
  snprintf(s_pending_open_sid, sizeof(s_pending_open_sid), "%s", sid ? sid : "");
  snprintf(s_pending_open_name, sizeof(s_pending_open_name), "%s", name ? name : "");
  s_pending_open_pin_required = pin_required;
  s_pending_open_pin_set = pin_set;
  s_pending_open_wait_ms = 0;
  s_pending_open_scheduled = true;
  // 카드 CLICKED 이벤트와 같은 lv_timer_handler() 회차에서 화면을 교체하지 않는다.
  // 목록이 길고 스크롤 이벤트가 남아 있을 때 PIN 객체를 즉시 만들면 이벤트 순회가
  // 길어져 watchdog이 발생할 수 있으므로, 입력 처리가 완전히 끝난 뒤 열어 준다.
  s_pending_open_timer = lv_timer_create(open_bind_flow_deferred, 80, nullptr);
  lv_timer_set_repeat_count(s_pending_open_timer, 1);
}

static void close_login_overlay(void) {
  if (s_login_overlay && lv_obj_is_valid(s_login_overlay)) lv_obj_del(s_login_overlay);
  s_login_overlay = nullptr;
  s_bind_in_flight = false;
}

static void show_center_toast(const char* msg, uint32_t ms) {
  lv_obj_t* o = lv_obj_create(lv_scr_act());
  lv_obj_set_size(o, 264, 64);
  lv_obj_align(o, LV_ALIGN_CENTER, 0, 72);
  lv_obj_set_style_bg_color(o, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(o, LV_OPA_COVER, 0);
  style_dialog_card(o);
  lv_obj_set_style_pad_all(o, 8, 0);
  lv_obj_clear_flag(o, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* l = lv_label_create(o);
  lv_obj_set_style_text_font(l, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(l, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_width(l, 234);
  lv_obj_set_style_text_align(l, LV_TEXT_ALIGN_CENTER, 0);
  lv_label_set_long_mode(l, LV_LABEL_LONG_WRAP);
  lv_label_set_text(l, msg);
  lv_obj_center(l);
  lv_timer_t* t = lv_timer_create([](lv_timer_t* tm) {
    lv_obj_t* target = (lv_obj_t*)tm->user_data;
    if (target && lv_obj_is_valid(target)) lv_obj_del(target);
    lv_timer_del(tm);
  }, ms, o);
  lv_timer_set_repeat_count(t, 1);
  screensaver_attach_activity(lv_scr_act());
}

static void bind_timeout_timer_cb(lv_timer_t* t) {
  lv_timer_del(t);
  s_bind_timeout_timer = nullptr;
  s_bind_in_flight = false;
  close_login_overlay();
  // 응답 없음 → 리스트 새로고침 후 안내
  if (s_pin_page && lv_obj_is_valid(s_pin_page)) {
    s_pin_len = 0; s_pin_buf[0] = '\0'; update_pin_dots();
    set_pin_hint(u8"응답이 없어요. 다시 시도해 주세요.", 0xE0A23D);
  } else {
    fw_publish_list_today();
    show_center_toast(u8"응답이 없어요. 다시 시도해 주세요.", 2200);
  }
}

static void begin_bind_request(const char* student_id, const char* student_name, const char* pin) {
  if (!student_id || !*student_id) return;
  s_pending_bind_student_id = student_id;
  s_pending_bind_student_name = (student_name && *student_name) ? String(student_name) : u8"학생";
  // 별도 전체화면 오버레이 대신 PIN 페이지 힌트로 "로그인 중" 피드백을 준다.
  // (전체화면 오버레이 객체의 렌더링이 학생 수가 많은 날 워치독을 초과해 먹통을 유발했음)
  if (s_pin_page && lv_obj_is_valid(s_pin_page)) {
    set_pin_hint(u8"로그인 중...", 0x33A373);
  }
  s_bind_in_flight = true;
  fw_request_bind(student_id, pin ? pin : "");
  if (s_bind_timeout_timer) { lv_timer_del(s_bind_timeout_timer); s_bind_timeout_timer = nullptr; }
  s_bind_timeout_timer = lv_timer_create(bind_timeout_timer_cb, 7000, nullptr);
  lv_timer_set_repeat_count(s_bind_timeout_timer, 1);
}

void ui_port_on_bind_ack(bool ok, const char* reason, int attempts_left, int locked_seconds) {
  // 재접속/재announce로 인한 bind ack는 인터랙티브 로그인이 아니므로 일반적으로 무시.
  // 단, PIN 필요 학생의 부팅 무PIN 재announce가 서버에서 거부되면(=PIN 미검증)
  // 로컬 바인딩을 정리하고 로그인 화면으로 보내 PIN 재입력을 강제한다.
  if (!s_bind_in_flight) {
    if (!ok && reason) {
      if (strcmp(reason, "pin_required") == 0 ||
          strcmp(reason, "pin_invalid") == 0 ||
          strcmp(reason, "pin_setup_required") == 0 ||
          strcmp(reason, "locked") == 0) {
        fw_clear_local_binding_state();
        ui_port_force_unbind();
      }
    }
    return;
  }
  s_bind_in_flight = false;
  if (s_bind_timeout_timer) { lv_timer_del(s_bind_timeout_timer); s_bind_timeout_timer = nullptr; }
  close_login_overlay();

  if (ok) {
    const String sid = s_pending_bind_student_id;
    const String name = s_pending_bind_student_name;
    close_pin_page();
    if (sid.length() == 0) return;
    if (name.length() > 0) s_student_name_cache = name;
    fw_commit_bind(sid.c_str());
    build_homeworks_ui_internal();
    fw_publish_student_info(sid.c_str());
    show_entry_hub_overlay(0);
    return;
  }

  const char* r = reason ? reason : "";
  const bool on_pin_page = (s_pin_page && lv_obj_is_valid(s_pin_page));

  if (strcmp(r, "pin_invalid") == 0 && on_pin_page) {
    s_pin_len = 0; s_pin_buf[0] = '\0';
    update_pin_dots();
    char buf[64];
    if (attempts_left >= 0) snprintf(buf, sizeof(buf), u8"PIN이 일치하지 않습니다 (%d회 남음)", attempts_left);
    else snprintf(buf, sizeof(buf), u8"PIN이 일치하지 않습니다");
    set_pin_hint(buf, 0xE0524D);
  } else if (strcmp(r, "locked") == 0 && on_pin_page) {
    s_pin_len = 0; s_pin_buf[0] = '\0';
    update_pin_dots();
    start_pin_lock_countdown(locked_seconds);
  } else if (strcmp(r, "pin_setup_required") == 0 && on_pin_page) {
    s_pin_setup_mode = true;
    s_pin_len = 0; s_pin_buf[0] = '\0';
    update_pin_dots();
    set_pin_title_for_mode();
    set_pin_hint(u8"새 PIN 4자리를 설정하세요", 0x33A373);
  } else if (strcmp(r, "already_bound") == 0) {
    close_pin_page();
    fw_publish_list_today();
    show_center_toast(u8"이미 다른 기기에서 사용 중입니다", 2200);
  } else {
    close_pin_page();
    fw_publish_list_today();
    show_center_toast(u8"로그인에 실패했습니다. 다시 시도해 주세요.", 2200);
  }
}

static void build_student_list_ui() {
  create_base_container();
  close_bind_confirm_popup();
  close_pin_page();
  close_login_overlay();
  close_main_first_popup();
  close_homework_check_first_popup();
  close_raise_question_confirm_popup();
  close_test_start_confirm_popup();
  close_test_abort_confirm_popup();
  if (s_hub_clock_timer) { lv_timer_del(s_hub_clock_timer); s_hub_clock_timer = nullptr; }
  if (s_entry_hub && lv_obj_is_valid(s_entry_hub)) { lv_obj_del(s_entry_hub); s_entry_hub = nullptr; s_entry_name_label = nullptr; s_hub_clock_label = nullptr; s_hub_battery_widget = nullptr; s_hub_battery_label = nullptr; }
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) { lv_obj_del(s_student_info_screen); s_student_info_screen = nullptr; }
  if (s_bottom_handle && lv_obj_is_valid(s_bottom_handle)) { lv_obj_del(s_bottom_handle); s_bottom_handle = nullptr; }
  if (s_bottom_sheet && lv_obj_is_valid(s_bottom_sheet)) { lv_obj_del(s_bottom_sheet); s_bottom_sheet = nullptr; }
  if (s_fab && lv_obj_is_valid(s_fab)) { lv_obj_del(s_fab); s_fab = nullptr; }
  g_bottom_sheet_open = false;
  s_sheet_dragging = false;
  s_sheet_drag_moved = false;
  lv_obj_clean(s_stage);
  s_pages = nullptr;
  s_info_panel = nullptr;
  s_waiting_list = nullptr;
  s_refresh_hint = nullptr;
  s_pull_refresh_armed = false;
  s_homeworks_mode = false;
  s_student_list_signature_valid = false;
  // student list only
  const UiPalette& pal = ui_pal();
  s_list_count_lbl = nullptr;
  lv_obj_set_style_bg_color(s_stage, lv_color_hex(pal.surface_base), 0);
  // 머리줄(워치식): 왼쪽 큰 제목 + 인원, 오른쪽 위 시계. 목록을 내려도 그대로 있다.
  // (원형 화면은 자리가 없어 생략)
  const lv_coord_t head_h = ui_is_round() ? 0 : 44;
  if (s_list_clock_timer) { lv_timer_del(s_list_clock_timer); s_list_clock_timer = nullptr; }
  s_list_clock_lbl = nullptr;
  if (head_h > 0) {
    lv_obj_t* head = lv_obj_create(s_stage);
    lv_obj_set_size(head, ui_w(), head_h);
    lv_obj_set_pos(head, 0, 0);
    lv_obj_set_style_bg_color(head, lv_color_hex(pal.surface_base), 0);
    lv_obj_set_style_bg_opa(head, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(head, 0, 0);
    lv_obj_set_style_radius(head, 0, 0);
    lv_obj_set_style_pad_all(head, 0, 0);
    lv_obj_set_scrollbar_mode(head, LV_SCROLLBAR_MODE_OFF);
    lv_obj_clear_flag(head, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_t* title = lv_label_create(head);
    lv_obj_set_style_text_font(title, &kakao_kr_24, 0);
    lv_obj_set_style_text_color(title, lv_color_hex(pal.text), 0);
    lv_label_set_text(title, u8"등원 예정");
    lv_obj_align(title, LV_ALIGN_LEFT_MID, 16, 2);
    s_list_count_lbl = lv_label_create(head);
    lv_obj_set_style_text_font(s_list_count_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_list_count_lbl, lv_color_hex(pal.accent), 0);
    lv_label_set_text(s_list_count_lbl, "");
    lv_obj_align_to(s_list_count_lbl, title, LV_ALIGN_OUT_RIGHT_BOTTOM, 8, -3);
    s_list_clock_lbl = lv_label_create(head);
    lv_obj_set_style_text_font(s_list_clock_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_list_clock_lbl, lv_color_hex(pal.text_sub), 0);
    lv_label_set_text(s_list_clock_lbl, "");
    lv_obj_align(s_list_clock_lbl, LV_ALIGN_RIGHT_MID, -16, 2);
    lv_obj_add_event_cb(s_list_clock_lbl, [](lv_event_t* e) {
      if (lv_event_get_target(e) == s_list_clock_lbl) s_list_clock_lbl = nullptr;
    }, LV_EVENT_DELETE, NULL);
    auto tick = [](lv_timer_t* t) {
      (void)t;
      if (!s_list_clock_lbl) return;
      struct tm ti;
      if (!getLocalTime(&ti, 0)) return;
      char buf[8];
      snprintf(buf, sizeof(buf), "%d:%02d", ti.tm_hour, ti.tm_min);
      lv_label_set_text(s_list_clock_lbl, buf);
      lv_obj_align(s_list_clock_lbl, LV_ALIGN_RIGHT_MID, -16, 2);
    };
    s_list_clock_timer = lv_timer_create(tick, 5000, NULL);
    tick(nullptr);
    screensaver_attach_activity(head);
  }
  s_list = lv_obj_create(s_stage);
  lv_obj_set_size(s_list, ui_w(), ui_h() - head_h);
  lv_obj_set_pos(s_list, 0, head_h);
  lv_obj_set_style_bg_color(s_list, lv_color_hex(pal.surface_base), 0);
  lv_obj_set_style_border_width(s_list, 0, 0);
  lv_obj_set_style_radius(s_list, 0, 0);
  if (ui_is_round()) {
    lv_obj_set_style_pad_top(s_list, ui_pad(), 0);
    lv_obj_set_style_pad_bottom(s_list, ui_pad(), 0);
    lv_obj_set_style_pad_left(s_list, ui_side(), 0);
    lv_obj_set_style_pad_right(s_list, ui_side(), 0);
  } else {
    lv_obj_set_style_pad_left(s_list, 8, 0);
    lv_obj_set_style_pad_right(s_list, 8, 0);
    lv_obj_set_style_pad_top(s_list, 4, 0);
    lv_obj_set_style_pad_bottom(s_list, 12, 0);
  }
  if (s_global_font) lv_obj_set_style_text_font(s_list, s_global_font, 0);
  lv_obj_set_flex_flow(s_list, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_list, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_START);
  lv_obj_set_style_pad_row(s_list, 8, 0);
  lv_obj_set_scroll_dir(s_list, LV_DIR_VER);
  lv_obj_set_scrollbar_mode(s_list, LV_SCROLLBAR_MODE_OFF);
  lv_obj_add_flag(s_list, LV_OBJ_FLAG_SCROLL_ELASTIC);
  lv_obj_add_flag(s_list, LV_OBJ_FLAG_SCROLL_MOMENTUM);
  lv_obj_set_style_anim_time(s_list, 180, 0);
  lv_obj_add_event_cb(s_list, list_scroll_activity_cb, LV_EVENT_SCROLL_BEGIN, NULL);
  lv_obj_add_event_cb(s_list, list_scroll_activity_cb, LV_EVENT_SCROLL_END, NULL);
  // 리스트 스크롤 이벤트를 화면보호기에 직접 부착
  lv_obj_add_flag(s_list, LV_OBJ_FLAG_EVENT_BUBBLE);
  // 스크롤 감지를 위한 직접 훅 (버블만으로는 부족할 수 있음)
  extern void screensaver_attach_activity(lv_obj_t* root);
  screensaver_attach_activity(s_list);
  // empty overlay centered (default visible)
  s_empty_overlay = lv_obj_create(s_stage);
  lv_obj_set_size(s_empty_overlay, lv_pct(100), lv_pct(100));
  lv_obj_set_style_bg_opa(s_empty_overlay, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(s_empty_overlay, 0, 0);
  s_empty_label = lv_label_create(s_empty_overlay);
  lv_obj_set_style_text_color(s_empty_label, lv_color_hex(pal.text_sub), 0);
  lv_label_set_text(s_empty_label, u8"등원 예정 학생이 없습니다.");
  lv_obj_center(s_empty_label);
  lv_obj_add_flag(s_empty_overlay, LV_OBJ_FLAG_HIDDEN);
  LV_LOG_USER("empty_label created and text set");
  // Re-attach screensaver activity handlers
  screensaver_attach_activity(lv_scr_act());
  append_refresh_button();
}

static void build_homeworks_ui_internal() {
  create_base_container();
  close_bind_confirm_popup();
  close_pin_page();
  close_login_overlay();
  close_main_first_popup();
  close_homework_check_first_popup();
  close_raise_question_confirm_popup();
  close_test_start_confirm_popup();
  close_test_abort_confirm_popup();
  if (s_hub_clock_timer) { lv_timer_del(s_hub_clock_timer); s_hub_clock_timer = nullptr; }
  if (s_entry_hub && lv_obj_is_valid(s_entry_hub)) { lv_obj_del(s_entry_hub); s_entry_hub = nullptr; s_entry_name_label = nullptr; s_hub_clock_label = nullptr; s_hub_battery_widget = nullptr; s_hub_battery_label = nullptr; }
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) { lv_obj_del(s_student_info_screen); s_student_info_screen = nullptr; }
  if (s_bottom_handle && lv_obj_is_valid(s_bottom_handle)) { lv_obj_del(s_bottom_handle); s_bottom_handle = nullptr; }
  if (s_bottom_sheet && lv_obj_is_valid(s_bottom_sheet)) { lv_obj_del(s_bottom_sheet); s_bottom_sheet = nullptr; }
  if (s_fab && lv_obj_is_valid(s_fab)) { lv_obj_del(s_fab); s_fab = nullptr; }
  g_bottom_sheet_open = false;
  s_sheet_dragging = false;
  s_sheet_drag_moved = false;
  lv_obj_clean(s_stage);
  s_refresh_hint = nullptr;
  s_pull_refresh_armed = false;
  s_homeworks_mode = true;
  s_homework_page_idx = 0;
  hw_invalidate_cache();
  s_list_count_lbl = nullptr;
  if (s_list_clock_timer) { lv_timer_del(s_list_clock_timer); s_list_clock_timer = nullptr; }
  lv_obj_set_style_bg_color(s_stage, lv_color_hex(ui_pal().surface_base), 0);

  s_pages = lv_obj_create(s_stage);
  lv_obj_set_size(s_pages, ui_w(), ui_h());
  lv_obj_set_style_bg_opa(s_pages, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(s_pages, 0, 0);
  lv_obj_set_style_radius(s_pages, 0, 0);
  lv_obj_set_style_pad_all(s_pages, 0, 0);
  lv_obj_set_scrollbar_mode(s_pages, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_pages, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_add_flag(s_pages, LV_OBJ_FLAG_EVENT_BUBBLE);
  lv_obj_add_event_cb(s_pages, homework_pages_gesture_cb, LV_EVENT_GESTURE, NULL);
  lv_obj_add_event_cb(s_pages, homework_pages_swipe_cb, LV_EVENT_PRESSED, NULL);
  lv_obj_add_event_cb(s_pages, homework_pages_swipe_cb, LV_EVENT_PRESSING, NULL);
  lv_obj_add_event_cb(s_pages, homework_pages_swipe_cb, LV_EVENT_RELEASED, NULL);
  lv_obj_add_event_cb(s_pages, homework_pages_swipe_cb, LV_EVENT_PRESS_LOST, NULL);
  screensaver_attach_activity(s_pages);
  s_info_panel = nullptr;

  s_list = create_homework_list_page(s_pages, 0);
  s_waiting_list = create_homework_list_page(s_pages, ui_w());

  // 메인 페이지 상단 당겨서 새로고침 힌트 (페이지 컨테이너 고정 오버레이)
  {
    extern const lv_font_t kakao_kr_16;
    s_refresh_hint = lv_label_create(s_pages);
    lv_obj_set_style_text_font(s_refresh_hint, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(s_refresh_hint, lv_color_hex(ui_pal().text_sub), 0);
    lv_label_set_text(s_refresh_hint, u8"당겨서 새로고침");
    lv_obj_align(s_refresh_hint, LV_ALIGN_TOP_MID, 0, 4);
    lv_obj_add_flag(s_refresh_hint, LV_OBJ_FLAG_HIDDEN);
  }

  s_bottom_handle = lv_obj_create(s_stage);
  lv_obj_set_size(s_bottom_handle, 160, 30);
  // 닫힘 상태 정규 위치(시트 240 - 20 = 220)와 일치시켜 첫 표시 때 핸들이 살짝
  // 떠 보이던 간헐 현상을 방지한다.
  lv_obj_set_pos(s_bottom_handle, (ui_w() - 160) / 2, ui_sheet_closed_y() - 20);
  lv_obj_set_style_bg_opa(s_bottom_handle, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(s_bottom_handle, 0, 0);
  lv_obj_set_style_radius(s_bottom_handle, 8, 0);
  lv_obj_set_style_pad_all(s_bottom_handle, 0, 0);
  lv_obj_set_scrollbar_mode(s_bottom_handle, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_bottom_handle, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* indicator = lv_obj_create(s_bottom_handle);
  lv_obj_set_size(indicator, 60, 5);
  lv_obj_set_style_bg_color(indicator, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_style_bg_opa(indicator, LV_OPA_30, 0);
  lv_obj_set_style_radius(indicator, 3, 0);
  lv_obj_set_style_border_width(indicator, 0, 0);
  lv_obj_align(indicator, LV_ALIGN_CENTER, 0, 0);
  lv_obj_add_event_cb(s_bottom_handle, [](lv_event_t* e){
    lv_event_code_t code = lv_event_get_code(e);
    if (code == LV_EVENT_CLICKED) {
      if (s_sheet_drag_moved) {
        s_sheet_drag_moved = false;
        return;
      }
      toggle_bottom_sheet();
    }
  }, LV_EVENT_CLICKED, NULL);
  lv_obj_add_event_cb(s_bottom_handle, bottom_sheet_drag_cb, LV_EVENT_PRESSED, NULL);
  lv_obj_add_event_cb(s_bottom_handle, bottom_sheet_drag_cb, LV_EVENT_PRESSING, NULL);
  lv_obj_add_event_cb(s_bottom_handle, bottom_sheet_drag_cb, LV_EVENT_RELEASED, NULL);
  lv_obj_add_event_cb(s_bottom_handle, bottom_sheet_drag_cb, LV_EVENT_PRESS_LOST, NULL);

  s_bottom_sheet = lv_obj_create(s_stage);
  lv_obj_set_size(s_bottom_sheet, ui_sheet_w(), ui_sheet_h());
  lv_obj_set_pos(s_bottom_sheet, ui_sheet_x(), ui_sheet_closed_y());
  lv_obj_set_style_bg_color(s_bottom_sheet, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_bottom_sheet, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_bottom_sheet, 0, 0);
  lv_obj_set_style_radius(s_bottom_sheet, ui_is_round() ? 22 : 0, 0);
  lv_obj_set_style_pad_all(s_bottom_sheet, 20, 0);
  lv_obj_set_flex_flow(s_bottom_sheet, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(s_bottom_sheet, LV_FLEX_ALIGN_SPACE_EVENLY, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  lv_obj_set_scrollbar_mode(s_bottom_sheet, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_bottom_sheet, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_style_clip_corner(s_bottom_sheet, true, 0);
  lv_obj_add_event_cb(s_bottom_sheet, bottom_sheet_drag_cb, LV_EVENT_PRESSED, NULL);
  lv_obj_add_event_cb(s_bottom_sheet, bottom_sheet_drag_cb, LV_EVENT_PRESSING, NULL);
  lv_obj_add_event_cb(s_bottom_sheet, bottom_sheet_drag_cb, LV_EVENT_RELEASED, NULL);
  lv_obj_add_event_cb(s_bottom_sheet, bottom_sheet_drag_cb, LV_EVENT_PRESS_LOST, NULL);

  lv_obj_t* question_btn = lv_btn_create(s_bottom_sheet);
  lv_obj_set_size(question_btn, 50, 50);
  lv_obj_set_style_radius(question_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(question_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_bg_opa(question_btn, LV_OPA_TRANSP, 0);
  lv_obj_set_style_bg_opa(question_btn, LV_OPA_COVER, LV_STATE_PRESSED);
  lv_obj_set_style_pad_all(question_btn, 0, 0);
  lv_obj_set_style_border_width(question_btn, 0, 0);
  lv_obj_set_style_shadow_width(question_btn, 0, 0);
  lv_obj_set_style_translate_x(question_btn, -2, 0);
  lv_obj_t* question_img = lv_img_create(question_btn);
  lv_img_set_src(question_img, &icons8_sheet_question_40);
  lv_obj_set_style_img_recolor(question_img, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_style_img_recolor_opa(question_img, LV_OPA_COVER, 0);
  lv_obj_center(question_img);
  lv_obj_add_event_cb(question_btn, [](lv_event_t* e) {
    lv_indev_t* indev = lv_event_get_indev(e);
    if (!indev) return;
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    s_question_btn_press_x = p.x;
    s_question_btn_press_y = p.y;
    s_question_btn_dragged = false;
  }, LV_EVENT_PRESSED, NULL);
  lv_obj_add_event_cb(question_btn, [](lv_event_t* e) {
    lv_indev_t* indev = lv_event_get_indev(e);
    if (!indev) return;
    lv_point_t p;
    lv_indev_get_point(indev, &p);
    lv_coord_t dx = p.x - s_question_btn_press_x;
    lv_coord_t dy = p.y - s_question_btn_press_y;
    if (dx < 0) dx = -dx;
    if (dy < 0) dy = -dy;
    if (dx > TAP_MOVE_SLOP_PX || dy > TAP_MOVE_SLOP_PX) s_question_btn_dragged = true;
  }, LV_EVENT_PRESSING, NULL);
  lv_obj_add_event_cb(question_btn, [](lv_event_t* e) {
    (void)e;
    if (s_question_btn_dragged || is_tap_suppressed()) return;
    animate_bottom_sheet_to(false);
    show_raise_question_confirm_popup();
  }, LV_EVENT_CLICKED, NULL);

  // home button
  lv_obj_t* home_btn = lv_btn_create(s_bottom_sheet);
  lv_obj_set_size(home_btn, 50, 50);
  lv_obj_set_style_radius(home_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(home_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_bg_opa(home_btn, LV_OPA_TRANSP, 0);
  lv_obj_set_style_bg_opa(home_btn, LV_OPA_COVER, LV_STATE_PRESSED);
  lv_obj_set_style_pad_all(home_btn, 0, 0);
  lv_obj_set_style_border_width(home_btn, 0, 0);
  lv_obj_set_style_shadow_width(home_btn, 0, 0);
  lv_obj_set_style_translate_x(home_btn, 0, 0);
  lv_obj_t* home_img = lv_img_create(home_btn);
  lv_img_set_src(home_img, &icons8_sheet_home_40);
  lv_obj_set_style_img_recolor(home_img, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_style_img_recolor_opa(home_img, LV_OPA_COVER, 0);
  lv_obj_center(home_img);
  lv_obj_add_event_cb(home_btn, [](lv_event_t* e){ (void)e; show_entry_hub_overlay(); }, LV_EVENT_CLICKED, NULL);

  // 추가 (설정은 엔트리 허브에서 유지)
  lv_obj_t* add_btn = lv_btn_create(s_bottom_sheet);
  lv_obj_set_size(add_btn, 50, 50);
  lv_obj_set_style_radius(add_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(add_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_bg_opa(add_btn, LV_OPA_TRANSP, 0);
  lv_obj_set_style_bg_opa(add_btn, LV_OPA_COVER, LV_STATE_PRESSED);
  lv_obj_set_style_pad_all(add_btn, 0, 0);
  lv_obj_set_style_border_width(add_btn, 0, 0);
  lv_obj_set_style_shadow_width(add_btn, 0, 0);
  lv_obj_set_style_translate_x(add_btn, 2, 0);
  lv_obj_t* add_img = lv_img_create(add_btn);
  lv_img_set_src(add_img, &icons8_sheet_add_40);
  lv_obj_set_style_img_recolor(add_img, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_style_img_recolor_opa(add_img, LV_OPA_COVER, 0);
  lv_obj_center(add_img);
  lv_obj_add_event_cb(add_btn, [](lv_event_t* e) {
    (void)e;
    animate_bottom_sheet_to(false);
    show_hw_add_menu_page();
  }, LV_EVENT_CLICKED, NULL);

  s_fab = nullptr;

  // Floating snackbar (z-order above everything in s_stage)
  s_snackbar = lv_obj_create(s_stage);
  lv_obj_set_height(s_snackbar, 38);
  lv_obj_set_style_bg_color(s_snackbar, lv_color_hex(0x232326), 0);
  lv_obj_set_style_bg_opa(s_snackbar, LV_OPA_COVER, 0);
  lv_obj_set_style_border_color(s_snackbar, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(s_snackbar, 1, 0);
  lv_obj_set_style_radius(s_snackbar, 19, 0);
  lv_obj_set_style_pad_left(s_snackbar, 14, 0);
  lv_obj_set_style_pad_right(s_snackbar, 16, 0);
  lv_obj_set_style_pad_top(s_snackbar, 0, 0);
  lv_obj_set_style_pad_bottom(s_snackbar, 0, 0);
  lv_obj_set_scrollbar_mode(s_snackbar, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_snackbar, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_add_flag(s_snackbar, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_add_flag(s_snackbar, LV_OBJ_FLAG_HIDDEN);
  lv_obj_set_ext_click_area(s_snackbar, 12);
  lv_obj_add_event_cb(s_snackbar, snackbar_clicked_cb, LV_EVENT_CLICKED, NULL);

  s_snackbar_dot = lv_obj_create(s_snackbar);
  lv_obj_set_size(s_snackbar_dot, 8, 8);
  lv_obj_set_style_radius(s_snackbar_dot, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_opa(s_snackbar_dot, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_snackbar_dot, 0, 0);
  lv_obj_set_style_pad_all(s_snackbar_dot, 0, 0);
  lv_obj_align(s_snackbar_dot, LV_ALIGN_LEFT_MID, 0, 0);
  lv_obj_add_flag(s_snackbar_dot, LV_OBJ_FLAG_HIDDEN);

  s_snackbar_lbl = lv_label_create(s_snackbar);
  lv_obj_set_style_text_font(s_snackbar_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_snackbar_lbl, lv_color_white(), 0);
  lv_label_set_text(s_snackbar_lbl, "");
  lv_obj_align(s_snackbar_lbl, LV_ALIGN_LEFT_MID, 12, 0);

  lv_obj_set_width(s_snackbar, LV_SIZE_CONTENT);
  lv_obj_align(s_snackbar, LV_ALIGN_TOP_MID, 0, 2);

  s_snackbar_type = 0;
  s_first_p4_group_idx = -1;
  s_rest_mode = false;

  // Re-attach screensaver activity handlers
  screensaver_attach_activity(lv_scr_act());
}

static void on_screensaver_wake(void) {
  Serial.println("[SS-DIAG] wake_cb: enter"); Serial.flush();
  ui_after_screensaver_wake();
  Serial.println("[SS-DIAG] wake_cb: after ui_after_screensaver_wake"); Serial.flush();
  if (s_homeworks_mode && is_entry_hub_visible()) {
    Serial.println("[SS-DIAG] wake_cb: before hub_clock_timer_cb"); Serial.flush();
    hub_clock_timer_cb(nullptr);
    Serial.println("[SS-DIAG] wake_cb: after hub_clock_timer_cb"); Serial.flush();
    if (!s_hub_clock_timer) {
      s_hub_clock_timer = lv_timer_create(hub_clock_timer_cb, 30000, NULL);
      lv_timer_set_repeat_count(s_hub_clock_timer, -1);
    }
  }
  Serial.println("[SS-DIAG] wake_cb: done"); Serial.flush();
}

void ui_port_init() {
  ui_theme_load();
  ui_apply_lv_theme();
  // Load saved brightness/volume/student_id from LittleFS
  String savedStudentId = "";
  if (LittleFS.begin(true)) {
    File f;
#ifdef PROVISION_DEVICE_ID
    // USB 재배포 시 기기별 잔존 설정을 표준 기본값으로 맞춘다.
    s_current_brightness = DEFAULT_BRIGHTNESS;
    s_current_volume = DEFAULT_VOLUME;
    M5.Display.setBrightness(s_current_brightness);
    M5.Speaker.setVolume(s_current_volume);
    File settingsFile = LittleFS.open("/brightness.txt", "w");
    if (settingsFile) { settingsFile.printf("%d", s_current_brightness); settingsFile.close(); }
    settingsFile = LittleFS.open("/volume.txt", "w");
    if (settingsFile) { settingsFile.printf("%d", s_current_volume); settingsFile.close(); }
    Serial.printf("[INIT] Provision defaults brightness=%d volume=%d\n",
                  s_current_brightness, s_current_volume);
#else
    f = LittleFS.open("/brightness.txt", "r");
    if (f) {
      String val = f.readStringUntil('\n');
      s_current_brightness = val.toInt();
      if (s_current_brightness == 0) s_current_brightness = DEFAULT_BRIGHTNESS;
      Serial.printf("[INIT] Loaded brightness: %d\n", s_current_brightness);
      f.close();
    }
    M5.Display.setBrightness(s_current_brightness);
    f = LittleFS.open("/volume.txt", "r");
    if (f) {
      String val = f.readStringUntil('\n');
      s_current_volume = val.toInt();
      if (s_current_volume == 0) s_current_volume = DEFAULT_VOLUME;
      Serial.printf("[INIT] Loaded volume: %d\n", s_current_volume);
      f.close();
    }
    M5.Speaker.setVolume(s_current_volume);
#endif
    // 바인딩된 학생 ID 복원
    f = LittleFS.open("/student_id.txt", "r");
    if (f) {
      savedStudentId = f.readStringUntil('\n');
      savedStudentId.trim();
      f.close();
      Serial.printf("[INIT] Loaded student_id: %s\n", savedStudentId.c_str());
    }
    LittleFS.end();
  }
  
  // 바인딩된 학생이 있으면 과제 데이터를 준비하고 홈 허브부터 노출
  if (savedStudentId.length() > 0) {
    studentId = savedStudentId;
    build_homeworks_ui_internal();
    show_entry_hub_overlay();
    Serial.printf("[INIT] Starting in homework mode for student: %s\n", studentId.c_str());
    // MQTT 연결 후 student_info와 homeworks는 onMqttConnect에서 자동 요청됨
  } else {
    studentId = "";
    build_student_list_ui();
    Serial.println("[INIT] Starting in student list mode");
  }
  screensaver_set_wake_callback(on_screensaver_wake);
}

void ui_port_set_global_font(const lv_font_t* font) {
  s_global_font = font;
  if (s_stage && lv_obj_is_valid(s_stage)) lv_obj_set_style_text_font(s_stage, s_global_font, 0);
}

void ui_before_screen_change(void) {
  if (g_bottom_sheet_open) {
    toggle_bottom_sheet();
  }
  close_bind_confirm_popup();
  close_pin_page();
  close_login_overlay();
  close_main_first_popup();
  close_homework_check_first_popup();
  close_raise_question_confirm_popup();
  close_test_start_confirm_popup();
  close_test_abort_confirm_popup();
  close_student_info_screen(false);
  close_stopwatch_screen(false);
  close_hw_add_menu_page();
  if (s_hub_clock_timer) { lv_timer_del(s_hub_clock_timer); s_hub_clock_timer = nullptr; }
  close_volume_popup();
  close_brightness_popup();
}

// 화면보호기 전용: 오버레이를 삭제하지 않고 숨기기만 해서 복귀 시 복원
void ui_before_screensaver(void) {
  if (g_bottom_sheet_open) toggle_bottom_sheet();
  close_bind_confirm_popup();
  close_pin_page();
  close_login_overlay();
  close_main_first_popup();
  close_homework_check_first_popup();
  close_raise_question_confirm_popup();
  close_test_start_confirm_popup();
  close_test_abort_confirm_popup();
  close_volume_popup();
  close_brightness_popup();
  if (s_hub_clock_timer) { lv_timer_del(s_hub_clock_timer); s_hub_clock_timer = nullptr; }
  s_screensaver_hid_student_info = false;
  s_screensaver_hid_stopwatch = false;
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) {
    lv_obj_add_flag(s_student_info_screen, LV_OBJ_FLAG_HIDDEN);
    s_screensaver_hid_student_info = true;
  }
  if (s_stopwatch_screen && lv_obj_is_valid(s_stopwatch_screen)) {
    lv_obj_add_flag(s_stopwatch_screen, LV_OBJ_FLAG_HIDDEN);
    s_screensaver_hid_stopwatch = true;
  }
  s_screensaver_hid_hw_add_menu = false;
  if (s_hw_add_menu_screen && lv_obj_is_valid(s_hw_add_menu_screen)) {
    lv_obj_add_flag(s_hw_add_menu_screen, LV_OBJ_FLAG_HIDDEN);
    s_screensaver_hid_hw_add_menu = true;
  }
}

void ui_port_force_unbind(void) {
  s_hw_refresh_pending = false;
  hw_invalidate_cache();
  close_hw_add_menu_page();
  close_pin_page();
  close_login_overlay();
  close_complete_overlay();
  close_test_perform_screen();
  close_main_first_popup();
  close_homework_check_first_popup();
  if (s_bind_timeout_timer) { lv_timer_del(s_bind_timeout_timer); s_bind_timeout_timer = nullptr; }
  if (!s_homeworks_mode) return;
  s_hw_updating = false;
  extern void screensaver_dismiss(void);
  screensaver_dismiss();
  build_student_list_ui();
  fw_publish_list_today();
}

void ui_after_screensaver_wake(void) {
  if (s_screensaver_hid_student_info && s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) {
    lv_obj_clear_flag(s_student_info_screen, LV_OBJ_FLAG_HIDDEN);
  }
  s_screensaver_hid_student_info = false;
  if (s_screensaver_hid_stopwatch && s_stopwatch_screen && lv_obj_is_valid(s_stopwatch_screen)) {
    lv_obj_clear_flag(s_stopwatch_screen, LV_OBJ_FLAG_HIDDEN);
  }
  s_screensaver_hid_stopwatch = false;
  if (s_screensaver_hid_hw_add_menu && s_hw_add_menu_screen && lv_obj_is_valid(s_hw_add_menu_screen)) {
    lv_obj_clear_flag(s_hw_add_menu_screen, LV_OBJ_FLAG_HIDDEN);
  }
  s_screensaver_hid_hw_add_menu = false;
}

static void volume_slider_cb(lv_event_t* e) {
  lv_obj_t* slider = lv_event_get_target(e);
  s_current_volume = (uint8_t)lv_slider_get_value(slider);
  Serial.printf("Volume: %d\n", s_current_volume);
  M5.Speaker.setVolume(s_current_volume);
  // Save to LittleFS
  if (LittleFS.begin(true)) {
    File f = LittleFS.open("/volume.txt", "w");
    if (f) { f.printf("%d", s_current_volume); f.close(); }
    LittleFS.end();
  }
}

static void brightness_slider_cb(lv_event_t* e) {
  lv_obj_t* slider = lv_event_get_target(e);
  s_current_brightness = (uint8_t)lv_slider_get_value(slider);
  Serial.printf("Brightness: %d\n", s_current_brightness);
  M5.Display.setBrightness(s_current_brightness);
  // Save to LittleFS
  if (LittleFS.begin(true)) {
    File f = LittleFS.open("/brightness.txt", "w");
    if (f) { f.printf("%d", s_current_brightness); f.close(); }
    LittleFS.end();
  }
}

static void close_volume_popup(void) {
  if (s_volume_popup) {
    lv_obj_del(s_volume_popup);
    s_volume_popup = nullptr;
  }
}

static void close_brightness_popup(void) {
  if (s_brightness_popup) {
    lv_obj_del(s_brightness_popup);
    s_brightness_popup = nullptr;
  }
}

static void ota_progress_callback(int percent, const char* status) {
  if (!s_ota_popup || !lv_obj_is_valid(s_ota_popup)) return;
  if (s_ota_progress_bar && lv_obj_is_valid(s_ota_progress_bar)) {
    lv_bar_set_value(s_ota_progress_bar, percent, LV_ANIM_ON);
  }
  if (s_ota_status_label && lv_obj_is_valid(s_ota_status_label)) {
    lv_label_set_text(s_ota_status_label, status);
  }
  lv_timer_handler(); // UI 즉시 갱신
}

static void show_ota_popup(void) {
  if (s_ota_popup) return;
  
  s_ota_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_ota_popup, 288, 200);
  lv_obj_center(s_ota_popup);
  lv_obj_set_style_bg_color(s_ota_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_ota_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_color(s_ota_popup, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(s_ota_popup, 1, 0);
  style_dialog_card(s_ota_popup);
  lv_obj_set_style_pad_all(s_ota_popup, 24, 0);
  lv_obj_clear_flag(s_ota_popup, LV_OBJ_FLAG_SCROLLABLE);
  
  lv_obj_t* title = lv_label_create(s_ota_popup);
  if (s_global_font) lv_obj_set_style_text_font(title, s_global_font, 0);
  lv_label_set_text(title, u8"펌웨어 업데이트");
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  lv_obj_align(title, LV_ALIGN_TOP_MID, 0, 0);
  
  s_ota_status_label = lv_label_create(s_ota_popup);
  if (s_global_font) lv_obj_set_style_text_font(s_ota_status_label, s_global_font, 0);
  lv_label_set_text(s_ota_status_label, u8"확인 중...");
  lv_obj_set_style_text_color(s_ota_status_label, lv_color_hex(ui_pal().text_sub), 0);
  lv_obj_align(s_ota_status_label, LV_ALIGN_CENTER, 0, -20);
  
  s_ota_progress_bar = lv_bar_create(s_ota_popup);
  lv_obj_set_size(s_ota_progress_bar, 220, 12);
  lv_obj_set_style_bg_color(s_ota_progress_bar, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_bg_color(s_ota_progress_bar, lv_color_hex(0x1E88E5), LV_PART_INDICATOR);
  lv_obj_set_style_radius(s_ota_progress_bar, 6, 0);
  lv_bar_set_range(s_ota_progress_bar, 0, 100);
  lv_bar_set_value(s_ota_progress_bar, 0, LV_ANIM_OFF);
  lv_obj_align(s_ota_progress_bar, LV_ALIGN_CENTER, 0, 20);
}

static void close_ota_popup(void) {
  if (s_ota_popup) {
    lv_obj_del(s_ota_popup);
    s_ota_popup = nullptr;
    s_ota_progress_bar = nullptr;
    s_ota_status_label = nullptr;
  }
}

static void start_ota_update(void) {
  Serial.println("[OTA] User requested update check");
  fw_watchdog_pause();
  show_ota_popup();
  
  String latestVersion, downloadUrl;
  bool updateAvailable = checkForUpdate(latestVersion, downloadUrl);
  
  if (!updateAvailable) {
    if (s_ota_status_label && lv_obj_is_valid(s_ota_status_label)) {
      lv_label_set_text_fmt(s_ota_status_label, u8"최신 버전입니다\n(v%s)", FIRMWARE_VERSION);
    }
    // 3초 후 자동 닫기
    lv_timer_t* close_timer = lv_timer_create([](lv_timer_t* t){ 
      close_ota_popup(); 
      lv_timer_del(t);
    }, 3000, NULL);
    lv_timer_set_repeat_count(close_timer, 1);
    fw_watchdog_resume();
    return;
  }
  
  if (s_ota_status_label && lv_obj_is_valid(s_ota_status_label)) {
    lv_label_set_text_fmt(s_ota_status_label, u8"v%s → v%s", FIRMWARE_VERSION, latestVersion.c_str());
  }
  
  // OTA 업데이트 시작
  bool success = performOtaUpdate(downloadUrl, ota_progress_callback);
  if (!success) {
    if (s_ota_status_label && lv_obj_is_valid(s_ota_status_label)) {
      lv_label_set_text(s_ota_status_label, u8"업데이트 실패");
    }
    // 3초 후 자동 닫기
    lv_timer_t* close_timer = lv_timer_create([](lv_timer_t* t){ 
      close_ota_popup(); 
      lv_timer_del(t);
    }, 3000, NULL);
    lv_timer_set_repeat_count(close_timer, 1);
    fw_watchdog_resume();
  }
  // 성공 시 자동 재부팅
}

static void show_brightness_popup(void) {
  if (s_brightness_popup) return;
  s_brightness_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_brightness_popup, 288, 184);
  lv_obj_center(s_brightness_popup);
  screensaver_attach_activity(lv_scr_act());
  lv_obj_set_style_bg_color(s_brightness_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_brightness_popup, LV_OPA_90, 0);
  lv_obj_set_style_border_color(s_brightness_popup, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(s_brightness_popup, 1, 0);
  style_dialog_card(s_brightness_popup);
  lv_obj_set_style_pad_all(s_brightness_popup, 24, 0);
  lv_obj_set_flex_flow(s_brightness_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_brightness_popup, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  
  lv_obj_t* title = lv_label_create(s_brightness_popup);
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  if (s_global_font) lv_obj_set_style_text_font(title, s_global_font, 0);
  lv_label_set_text(title, u8"밝기 조절");
  
  lv_obj_t* slider = lv_slider_create(s_brightness_popup);
  lv_obj_set_width(slider, 230);
  lv_slider_set_range(slider, 0, 255);
  lv_slider_set_value(slider, s_current_brightness, LV_ANIM_OFF);
  lv_obj_add_event_cb(slider, brightness_slider_cb, LV_EVENT_VALUE_CHANGED, NULL);
  
  lv_obj_t* close_btn = lv_btn_create(s_brightness_popup);
  lv_obj_set_size(close_btn, 238, 44);
  lv_obj_set_style_radius(close_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(close_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(close_btn, 0, 0);
  style_flat_button(close_btn);
  lv_obj_t* cl = lv_label_create(close_btn);
  if (s_global_font) lv_obj_set_style_text_font(cl, s_global_font, 0);
  lv_label_set_text(cl, u8"닫기");
  lv_obj_center(cl);
  lv_obj_add_event_cb(close_btn, [](lv_event_t* e){ (void)e; close_brightness_popup(); }, LV_EVENT_CLICKED, NULL);
  lv_obj_add_event_cb(s_brightness_popup, [](lv_event_t* e){ 
    if (lv_event_get_code(e) == LV_EVENT_CLICKED && lv_event_get_target(e) == s_brightness_popup) close_brightness_popup();
  }, LV_EVENT_CLICKED, NULL);
}

static void update_battery_widget(void) {
  if (!s_battery_widget || !lv_obj_is_valid(s_battery_widget)) return;
  
  int32_t raw = M5.Power.getBatteryLevel();
  int level = (raw < 0 || raw > 100) ? -1 : (int)raw;
  bool charging = M5.Power.isCharging();
  
  if (s_battery_label && lv_obj_is_valid(s_battery_label)) {
    if (level < 0) lv_label_set_text(s_battery_label, "--%");
    else lv_label_set_text_fmt(s_battery_label, "%d%%", level);
  }
  if (level < 0) level = 0;
  
  battery_glyph_set(lv_obj_get_child(s_battery_widget, 1), level, charging, ui_pal().text);
}

static void update_hub_battery(void) {
  if (!s_hub_battery_widget || !lv_obj_is_valid(s_hub_battery_widget)) return;
  int32_t raw = M5.Power.getBatteryLevel();
  int level = (raw < 0 || raw > 100) ? -1 : (int)raw;
  bool charging = M5.Power.isCharging();
  if (s_hub_battery_label && lv_obj_is_valid(s_hub_battery_label)) {
    if (level < 0) lv_label_set_text(s_hub_battery_label, "--%");
    else lv_label_set_text_fmt(s_hub_battery_label, "%d%%", level);
  }
  battery_glyph_set(lv_obj_get_child(s_hub_battery_widget, 1), level, charging, ui_pal().text);
  if (s_detail_battery_label && lv_obj_is_valid(s_detail_battery_label)) {
    if (level < 0) lv_label_set_text(s_detail_battery_label, "--%");
    else lv_label_set_text_fmt(s_detail_battery_label, "%d%%", level);
  }
  battery_glyph_set(s_detail_battery_img, level, charging, ui_pal().text);
}

static void hub_clock_timer_cb(lv_timer_t* timer) {
  (void)timer;
  if (s_hub_clock_label && lv_obj_is_valid(s_hub_clock_label)) {
    struct tm ti;
    if (getLocalTime(&ti, 0)) {
      char buf[8];
      snprintf(buf, sizeof(buf), "%02d:%02d", ti.tm_hour, ti.tm_min);
      lv_label_set_text(s_hub_clock_label, buf);
      if (s_detail_clock_label && lv_obj_is_valid(s_detail_clock_label)) {
        lv_label_set_text(s_detail_clock_label, buf);
      }
    }
  }
  update_hub_battery();
}

static uint32_t student_list_hash_text(uint32_t hash, const char* text) {
  const char* value = text ? text : "";
  while (*value) {
    hash ^= (uint8_t)*value++;
    hash *= 16777619u;
  }
  hash ^= 0xFFu;  // 필드 경계
  return hash * 16777619u;
}

static uint32_t student_list_signature(const JsonArray& students) {
  uint32_t hash = 2166136261u;
  for (JsonObject student : students) {
    const char* sid = student.containsKey("student_id") ? (const char*)student["student_id"]
      : (student.containsKey("id") ? (const char*)student["id"] : "");
    hash = student_list_hash_text(hash, sid);
    hash = student_list_hash_text(hash, student["name"] | student["student_name"] | "");
    hash = student_list_hash_text(hash, student["school"] | "");

    char value[16];
    snprintf(value, sizeof(value), "%d,%d,%d,%d,%d",
             (int)(student["grade"] | 0),
             (int)(student["pin_required"] | false),
             (int)(student["pin_set"] | false),
             (int)(student["start_hour"] | -1),
             (int)(student["start_minute"] | -1));
    hash = student_list_hash_text(hash, value);
  }
  return hash;
}

static void show_volume_popup(void) {
  if (s_volume_popup) return;
  s_volume_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_volume_popup, 288, 184);
  lv_obj_center(s_volume_popup);
  screensaver_attach_activity(lv_scr_act());
  lv_obj_set_style_bg_color(s_volume_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_volume_popup, LV_OPA_90, 0);
  lv_obj_set_style_border_color(s_volume_popup, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(s_volume_popup, 1, 0);
  style_dialog_card(s_volume_popup);
  lv_obj_set_style_pad_all(s_volume_popup, 24, 0);
  lv_obj_set_flex_flow(s_volume_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_volume_popup, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  
  lv_obj_t* title = lv_label_create(s_volume_popup);
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  if (s_global_font) lv_obj_set_style_text_font(title, s_global_font, 0);
  lv_label_set_text(title, u8"음량 조절");
  
  lv_obj_t* slider = lv_slider_create(s_volume_popup);
  lv_obj_set_width(slider, 230);
  lv_slider_set_range(slider, 0, 100);
  lv_slider_set_value(slider, s_current_volume, LV_ANIM_OFF);
  lv_obj_add_event_cb(slider, volume_slider_cb, LV_EVENT_VALUE_CHANGED, NULL);
  
  lv_obj_t* close_btn = lv_btn_create(s_volume_popup);
  lv_obj_set_size(close_btn, 238, 44);
  lv_obj_set_style_radius(close_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(close_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(close_btn, 0, 0);
  style_flat_button(close_btn);
  lv_obj_t* cl = lv_label_create(close_btn);
  if (s_global_font) lv_obj_set_style_text_font(cl, s_global_font, 0);
  lv_label_set_text(cl, u8"닫기");
  lv_obj_center(cl);
  lv_obj_add_event_cb(close_btn, [](lv_event_t* e){ (void)e; close_volume_popup(); }, LV_EVENT_CLICKED, NULL);
  lv_obj_add_event_cb(s_volume_popup, [](lv_event_t* e){ 
    if (lv_event_get_code(e) == LV_EVENT_CLICKED && lv_event_get_target(e) == s_volume_popup) close_volume_popup();
  }, LV_EVENT_CLICKED, NULL);
}

void ui_port_update_students(const JsonArray& students) {
  if (!s_stage || !lv_obj_is_valid(s_stage)) build_student_list_ui();
  if (s_homeworks_mode) {
    // 학생 리스트 모드가 아니면 학생 목록 갱신은 무시
    return;
  }
  if (s_pin_page && lv_obj_is_valid(s_pin_page)) {
    // PIN 입력 중 목록 전체를 다시 그리면 그동안 터치 입력이 밀린다.
    // 갱신은 PIN 화면을 닫은 뒤 새 목록을 받아 반영한다.
    s_student_list_stale = true;
    return;
  }
  const uint32_t signature = student_list_signature(students);
  if (s_student_list_signature_valid && signature == s_student_list_signature) {
    // 하원/재연결 시 같은 목록이 여러 번 전달되어도 LVGL 객체를 다시 만들지 않는다.
    return;
  }
  struct StudentBindData {
    char sid[64];
    char name[96];
    bool pin_required;
    bool pin_set;
  };
  lv_obj_clean(s_list);
  s_empty_label = nullptr;
  size_t count = 0;
  for (JsonObject _ : students) { (void)_; ++count; }
  if (s_empty_overlay) lv_obj_add_flag(s_empty_overlay, LV_OBJ_FLAG_HIDDEN);
  const UiPalette& pal = ui_pal();
  if (s_list_count_lbl && lv_obj_is_valid(s_list_count_lbl)) {
    if (count > 0) lv_label_set_text_fmt(s_list_count_lbl, u8"%d명", (int)count);
    else lv_label_set_text(s_list_count_lbl, "");
  }
  lv_obj_scroll_to_y(s_list, 0, LV_ANIM_OFF);
  lv_obj_update_layout(s_list);  // 아래에서 목록 안쪽 너비를 쓰므로 먼저 배치를 확정한다
  if (count == 0) {
    append_empty_message();
    append_refresh_button();
    s_student_list_signature = signature;
    s_student_list_signature_valid = true;
    return;
  }
  for (JsonObject s : students) {
    const char* name = s["name"] | s["student_name"] | u8"학생";
    const char* sid = s.containsKey("student_id") ? (const char*)s["student_id"] : (s.containsKey("id") ? (const char*)s["id"] : "");
    const char* school = s["school"] | "";
    int grade = s["grade"] | 0;
    const bool pin_required = s["pin_required"] | false;
    const bool pin_set = s["pin_set"] | false;
    int sh = s.containsKey("start_hour") ? (int)s["start_hour"] : -1;
    int sm = s.containsKey("start_minute") ? (int)s["start_minute"] : -1;
    // 워치 목록 줄: 테두리 없는 둥근 회색 바탕. 왼쪽에 이름(굵게)과 학교·학년, 오른쪽에 수업 시각.
    lv_obj_t* card = lv_obj_create(s_list);
    lv_obj_set_width(card, lv_pct(100));
    lv_obj_set_height(card, 68);
    lv_obj_set_style_radius(card, 20, 0);
    lv_obj_set_style_bg_color(card, lv_color_hex(pal.surface_panel), 0);
    lv_obj_set_style_bg_color(card, lv_color_hex(pal.surface_field), LV_STATE_PRESSED);
    lv_obj_set_style_bg_opa(card, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(card, 0, 0);
    lv_obj_set_style_pad_all(card, 0, 0);
    lv_obj_set_style_pad_left(card, 16, 0);
    lv_obj_set_style_pad_right(card, 16, 0);
    lv_obj_set_scrollbar_mode(card, LV_SCROLLBAR_MODE_OFF);
    lv_obj_clear_flag(card, LV_OBJ_FLAG_SCROLLABLE);
    String meta;
    if (school && *school) {
      meta += school;
    }
    if (grade > 0) {
      if (meta.length() > 0) meta += " ";
      meta += String(grade) + u8"학년";
    }
    // 줄 안쪽 너비 = 목록 안쪽 너비 - 줄 좌우 여백
    const lv_coord_t inner_w = lv_obj_get_content_width(s_list) - 16 - 16;
    lv_coord_t time_w = 0;
    if (sh >= 0 && sm >= 0) {
      char time_buf[8];
      snprintf(time_buf, sizeof(time_buf), "%d:%02d", sh, sm);
      lv_point_t sz;
      lv_txt_get_size(&sz, time_buf, &kakao_kr_16, 0, 0, LV_COORD_MAX, LV_TEXT_FLAG_NONE);
      time_w = sz.x;
      lv_obj_t* time_lbl = lv_label_create(card);
      lv_obj_set_style_text_color(time_lbl, lv_color_hex(pal.text_sub), 0);
      lv_obj_set_style_text_font(time_lbl, &kakao_kr_16, 0);
      lv_label_set_text(time_lbl, time_buf);
      lv_obj_align(time_lbl, LV_ALIGN_RIGHT_MID, 0, 0);
    }
    const lv_coord_t text_w = inner_w - time_w - (time_w > 0 ? 12 : 0);
    const lv_coord_t name_h = lv_font_get_line_height(&kakao_kr_24);
    const lv_coord_t meta_h = lv_font_get_line_height(&kakao_kr_16);
    const bool has_meta = meta.length() > 0;
    // 이름과 아랫줄 사이 3 (학습앱 두 줄 행 간격). 두 줄을 한 묶음으로 세로 가운데에 둔다.
    const lv_coord_t block_h = has_meta ? (name_h + 3 + meta_h) : name_h;
    const lv_coord_t top = (68 - block_h) / 2;
    lv_obj_t* lbl = lv_label_create(card);
    lv_obj_set_style_text_color(lbl, lv_color_hex(pal.text), 0);
    lv_obj_set_style_text_font(lbl, &kakao_kr_24, 0);
    lv_label_set_text(lbl, name);
    lv_label_set_long_mode(lbl, LV_LABEL_LONG_DOT);
    lv_obj_set_size(lbl, text_w, name_h);
    lv_obj_align(lbl, LV_ALIGN_TOP_LEFT, 0, top);
    if (has_meta) {
      lv_obj_t* meta_lbl = lv_label_create(card);
      lv_obj_set_style_text_color(meta_lbl, lv_color_hex(pal.text_sub), 0);
      lv_obj_set_style_text_font(meta_lbl, &kakao_kr_16, 0);
      lv_label_set_text(meta_lbl, meta.c_str());
      lv_label_set_long_mode(meta_lbl, LV_LABEL_LONG_DOT);
      lv_obj_set_size(meta_lbl, text_w, meta_h);
      lv_obj_align(meta_lbl, LV_ALIGN_TOP_LEFT, 0, top + name_h + 3);
    }
    if (sid && *sid) {
      StudentBindData* bind_data = (StudentBindData*)malloc(sizeof(StudentBindData));
      if (bind_data) {
        strncpy(bind_data->sid, sid, sizeof(bind_data->sid) - 1);
        bind_data->sid[sizeof(bind_data->sid) - 1] = '\0';
        strncpy(bind_data->name, name, sizeof(bind_data->name) - 1);
        bind_data->name[sizeof(bind_data->name) - 1] = '\0';
        bind_data->pin_required = pin_required;
        bind_data->pin_set = pin_set;
        lv_obj_add_event_cb(card, [](lv_event_t* e){
          StudentBindData* data = (StudentBindData*)lv_event_get_user_data(e);
          if (!data) return;
          if (is_tap_suppressed()) return;
          request_bind_flow(data->sid, data->name, data->pin_required, data->pin_set);
          fw_mark_ui_stage(24);
        }, LV_EVENT_CLICKED, bind_data);
        lv_obj_add_event_cb(card, [](lv_event_t* e){
          if (lv_event_get_code(e) == LV_EVENT_DELETE) {
            void* ud = lv_event_get_user_data(e);
            if (ud) free(ud);
          }
        }, LV_EVENT_DELETE, bind_data);
      }
    }
  }
  append_refresh_button();
  s_student_list_signature = signature;
  s_student_list_signature_valid = true;
}

// Debounce: 그룹 순서/상태 연속 변경 시 최종 상태 누락 방지를 위해 기본 비활성화
static uint32_t s_last_homework_update_ms = 0;
static const uint32_t HOMEWORK_UPDATE_DEBOUNCE_MS = 0;
// 카드 클릭 디바운스 (500ms)
static uint32_t s_last_card_click_ms = 0;
static const uint32_t CARD_CLICK_DEBOUNCE_MS = 500;

static void extract_content_marker_value(const char* content, const char* marker, char* out, size_t out_sz) {
  if (!out || out_sz == 0) return;
  out[0] = '\0';
  if (!content || !*content || !marker || !*marker) return;
  const char* pos = strstr(content, marker);
  if (!pos) return;
  const char* start = pos + strlen(marker);
  while (*start == ' ' || *start == '\t') start++;
  const char* end = strchr(start, '\n');
  size_t len = end ? (size_t)(end - start) : strlen(start);
  while (len > 0 && (start[len - 1] == ' ' || start[len - 1] == '\r' || start[len - 1] == '\t')) len--;
  if (len > out_sz - 1) len = out_sz - 1;
  memcpy(out, start, len);
  out[len] = '\0';
}

// 과정명 약어: 공통수학1→공수1, 미적분2→미적2, 확률과 통계→확통 등
static void abbreviate_course(char* buf, size_t buf_sz) {
  if (!buf || !buf[0]) return;
  static const char* const kFull[] = {
    u8"공통수학1", u8"공통수학2", u8"미적분1", u8"미적분2", u8"확률과 통계", u8"확률과통계"
  };
  static const char* const kAbbr[] = {
    u8"공수1", u8"공수2", u8"미적1", u8"미적2", u8"확통", u8"확통"
  };
  for (size_t i = 0; i < sizeof(kFull) / sizeof(kFull[0]); ++i) {
    if (strcmp(buf, kFull[i]) == 0) {
      strncpy(buf, kAbbr[i], buf_sz - 1);
      buf[buf_sz - 1] = '\0';
      return;
    }
  }
}

static void extract_book_name(const char* content, const char* title, const char* book_id, const char* grade_label, const char* hw_type, bool is_naesin, char* out, size_t out_sz) {
  (void)hw_type;
  out[0] = '\0';
  char book_buf[96] = {0};
  char course_buf[32] = {0};
  const bool has_linked_book = (book_id && *book_id);

  // 과정: grade_label 우선 → content "과정:" → title "·" 뒤
  if (grade_label && *grade_label) {
    strncpy(course_buf, grade_label, sizeof(course_buf) - 1);
    course_buf[sizeof(course_buf) - 1] = '\0';
  } else {
    extract_content_marker_value(content, u8"과정:", course_buf, sizeof(course_buf));
  }
  if (!course_buf[0] && title && *title) {
    const char* dot = strstr(title, u8"·");
    if (dot) {
      const char* start = dot + strlen(u8"·");
      while (*start == ' ' || *start == '\t') start++;
      size_t len = strlen(start);
      while (len > 0 && (start[len - 1] == ' ' || start[len - 1] == '\t')) len--;
      if (len > sizeof(course_buf) - 1) len = sizeof(course_buf) - 1;
      memcpy(course_buf, start, len);
      course_buf[len] = '\0';
    }
  }
  abbreviate_course(course_buf, sizeof(course_buf));

  // 교재명: 내신기출이면 "내신기출"; 연결된 교재가 없는 문제은행이면 생략.
  if (is_naesin) {
    strncpy(book_buf, u8"내신기출", sizeof(book_buf) - 1);
    book_buf[sizeof(book_buf) - 1] = '\0';
  } else if (has_linked_book) {
    extract_content_marker_value(content, u8"교재:", book_buf, sizeof(book_buf));
    if (!book_buf[0] && title && *title) {
      const char* dot = strstr(title, u8"·");
      if (dot) {
        size_t len = (size_t)(dot - title);
        while (len > 0 && (title[len - 1] == ' ' || title[len - 1] == '\t')) len--;
        if (len > sizeof(book_buf) - 1) len = sizeof(book_buf) - 1;
        memcpy(book_buf, title, len);
        book_buf[len] = '\0';
      }
    }
  }
  // else(연결 교재 없음): 교재명 생략

  // 최종 1열: "교재명 · 과정"
  if (book_buf[0] && course_buf[0]) {
    if (strstr(book_buf, course_buf)) {
      strncpy(out, book_buf, out_sz - 1);
      out[out_sz - 1] = '\0';
    } else {
      snprintf(out, out_sz, "%s · %s", book_buf, course_buf);
    }
    return;
  }
  if (book_buf[0]) {
    strncpy(out, book_buf, out_sz - 1);
    out[out_sz - 1] = '\0';
    return;
  }
  if (course_buf[0]) {
    strncpy(out, course_buf, out_sz - 1);
    out[out_sz - 1] = '\0';
    return;
  }
  // 비워둠: 연결 교재 없는 문제은행은 1열 교재명 생략(호출부에서 상황에 따라 보완)
}

static void fmt_time_static(int secs, char* buf, size_t sz) {
  int h = secs / 3600; int m = (secs % 3600) / 60;
  if (h > 0) snprintf(buf, sz, "%dh %dm", h, m);
  else snprintf(buf, sz, "%dm", m);
}

static void fmt_time_hms(int secs, char* buf, size_t sz) {
  int h = secs / 3600; int m = (secs % 3600) / 60; int s = secs % 60;
  if (h > 0) snprintf(buf, sz, "%dh %dm %ds", h, m, s);
  else if (m > 0) snprintf(buf, sz, "%dm %ds", m, s);
  else snprintf(buf, sz, "%ds", s);
}

static int64_t days_from_civil_utc(int y, unsigned m, unsigned d) {
  y -= (m <= 2) ? 1 : 0;
  const int era = (y >= 0 ? y : y - 399) / 400;
  const unsigned yoe = (unsigned)(y - era * 400);                       // [0, 399]
  const int mp = (int)m + (m > 2 ? -3 : 9);
  const unsigned doy = (153u * (unsigned)mp + 2) / 5 + d - 1; // [0, 365]
  const unsigned doe = yoe * 365u + yoe / 4u - yoe / 100u + doy;        // [0, 146096]
  return (int64_t)era * 146097 + (int64_t)doe - 719468;                 // days since 1970-01-01
}

static int64_t parse_iso8601_epoch(const char* iso) {
  if (!iso || !*iso) return 0;
  int y = 0, mon = 0, day = 0, hh = 0, mm = 0, ss = 0;
  int n = 0;
  if (sscanf(iso, "%4d-%2d-%2dT%2d:%2d:%2d%n", &y, &mon, &day, &hh, &mm, &ss, &n) < 6) {
    return 0;
  }

  const char* p = iso + n;
  if (*p == '.') {
    p++;
    while (*p && isdigit((unsigned char)*p)) p++;
  }

  int tz_sign = 0;
  int tz_h = 0;
  int tz_m = 0;
  if (*p == '+' || *p == '-') {
    tz_sign = (*p == '-') ? -1 : 1;
    p++;
    if (isdigit((unsigned char)p[0]) && isdigit((unsigned char)p[1])) {
      tz_h = (p[0] - '0') * 10 + (p[1] - '0');
      p += 2;
    }
    if (*p == ':') p++;
    if (isdigit((unsigned char)p[0]) && isdigit((unsigned char)p[1])) {
      tz_m = (p[0] - '0') * 10 + (p[1] - '0');
    }
  }

  int64_t epoch =
      days_from_civil_utc(y, (unsigned)mon, (unsigned)day) * 86400LL +
      (int64_t)hh * 3600LL + (int64_t)mm * 60LL + (int64_t)ss;
  if (tz_sign != 0) {
    epoch -= (int64_t)tz_sign * ((int64_t)tz_h * 3600LL + (int64_t)tz_m * 60LL);
  }
  return epoch;
}

static void fmt_time_cycle_clock(int secs, char* buf, size_t sz) {
  if (secs < 0) secs = 0;
  int h = secs / 3600;
  int m = (secs % 3600) / 60;
  int s = secs % 60;
  snprintf(buf, sz, "%d:%02d:%02d", h, m, s);
}

static void fmt_time_hms_fixed(int secs, char* buf, size_t sz) {
  if (secs < 0) secs = 0;
  int h = secs / 3600;
  int m = (secs % 3600) / 60;
  int s = secs % 60;
  snprintf(buf, sz, "%dh %02dm %02ds", h, m, s);
}

static void apply_detail_play_button_visual(bool playing_now) {
  // 수행 중(멈춤 아이콘) = 회색 캡슐, 멈춤 상태(재생 아이콘) = 초록 캡슐.
  const UiPalette& pal = ui_pal();
  const uint32_t bg = playing_now ? pal.surface_field : pal.accent;
  const uint32_t bg_pressed = playing_now ? pal.border : pal.accent;
  const uint32_t icon = playing_now ? pal.text : 0xFFFFFF;

  if (s_hw_detail_play_btn && lv_obj_is_valid(s_hw_detail_play_btn)) {
    lv_obj_set_style_bg_color(s_hw_detail_play_btn, lv_color_hex(bg), LV_STATE_DEFAULT);
    lv_obj_set_style_bg_color(s_hw_detail_play_btn,
                              playing_now ? lv_color_hex(bg_pressed) : lv_color_darken(lv_color_hex(bg_pressed), LV_OPA_20),
                              LV_STATE_PRESSED);
  }
  if (s_hw_detail_play_img && lv_obj_is_valid(s_hw_detail_play_img)) {
    lv_img_set_src(s_hw_detail_play_img, playing_now
      ? &stop_100dp_999999_FILL0_wght400_GRAD0_opsz48
      : &play_arrow_100dp_999999_FILL0_wght400_GRAD0_opsz48);
    lv_obj_set_style_img_recolor(s_hw_detail_play_img, lv_color_hex(icon), 0);
    lv_obj_set_style_img_recolor_opa(s_hw_detail_play_img, LV_OPA_COVER, 0);
  }
}

static void update_detail_play_button_visual(void) {
  apply_detail_play_button_visual(s_detail_playing);
}

// 단계 → 채워질 칸 수(4칸 기준). 대기=0(빈 링), 수행=1, 제출=2, 확인=4(완료, 전체 채움).
static int hw_phase_indicator_step(int phase, bool pending_complete) {
  if (phase == 2) return 1;  // 수행
  if (phase == 3) return 2;  // 제출
  if (phase == 4) return pending_complete ? 4 : 3;  // 확인=3칸, 완료 예정=4칸
  return 0;                  // 대기 = 모두 꺼짐
}

// 아이패드 시도 차수: 대기·확인은 끝난 횟수, 수행·제출은 지금 차수(+1).
static int hw_attempt_index(const HwGroupData& g) {
  const int checks = g.check_count < 0 ? 0 : g.check_count;
  if (g.phase == 2 || g.phase == 3) return checks + 1;
  return checks;
}

// 우측 원형 인디케이터: 링은 단계만큼 채운다. 3~4회는 채움색만 주황, 5회부터 빨강.
// 가운데는 시도 차수. 한 번도 없으면 "대기".
static const lv_coord_t HW_RING_D = 46;       // 원 지름 (1~2번째 줄에 걸침)
static void create_hw_phase_indicator(lv_obj_t* card, const HwGroupData& g, int display_idx, uint32_t srv_color) {
  extern const lv_font_t kakao_kr_16;
  const bool unchecked_homework = g.is_homework && g.check_count <= 0;
  const int active_step = unchecked_homework ? 0 : hw_phase_indicator_step(g.phase, g.pending_complete);
  (void)display_idx;

  lv_obj_t* arc = lv_arc_create(card);
  lv_obj_set_size(arc, HW_RING_D, HW_RING_D);
  lv_obj_align(arc, LV_ALIGN_TOP_RIGHT, 0, 2);
  lv_obj_clear_flag(arc, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_clear_flag(arc, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_add_flag(arc, LV_OBJ_FLAG_EVENT_BUBBLE);
  lv_arc_set_rotation(arc, 270);                 // 0값을 12시 방향으로
  lv_arc_set_bg_angles(arc, 0, 360);             // 배경 링 전체
  lv_obj_set_style_arc_width(arc, 5, LV_PART_MAIN);
  lv_obj_set_style_arc_color(arc, lv_color_hex(ui_pal().surface_field), LV_PART_MAIN);
  lv_obj_set_style_arc_width(arc, 5, LV_PART_INDICATOR);
  const int attempt = hw_attempt_index(g);
  uint32_t arc_color = srv_color;
  if (attempt >= 5) arc_color = 0xFF3B30;
  else if (attempt >= 3) arc_color = 0xFF9F0A;
  // 노브 제거 + 내부 배경 투명
  lv_obj_set_style_bg_opa(arc, LV_OPA_TRANSP, LV_PART_KNOB);
  lv_obj_set_style_pad_all(arc, 0, LV_PART_KNOB);
  lv_obj_set_style_bg_opa(arc, LV_OPA_TRANSP, LV_PART_MAIN);
  // 진행 채움 (빈틈 없이 연속): 12시에서 시계방향으로 step/4 (확인=4/4 전체)
  if (active_step <= 0) {
    lv_arc_set_angles(arc, 0, 0);
  } else if (active_step >= 4) {
    lv_arc_set_angles(arc, 0, 359);  // 360은 빈 링으로 렌더되므로 359로 가득 채움
  } else {
    lv_arc_set_angles(arc, 0, active_step * 90);
  }
  // 각도를 정한 뒤에 칠해야 채움색이 시도 차수 색으로 남는다.
  lv_obj_set_style_arc_color(arc, lv_color_hex(arc_color), LV_PART_INDICATOR);
  lv_obj_set_style_arc_opa(arc, LV_OPA_COVER, LV_PART_INDICATOR);

  char center[8] = {0};
  uint32_t center_color = ui_pal().text;
  if (unchecked_homework) {
    snprintf(center, sizeof(center), u8"숙제");
    center_color = ui_pal().text_sub;
  } else if (attempt <= 0) {
    snprintf(center, sizeof(center), u8"대기");
    center_color = ui_pal().text_sub;
  } else {
    snprintf(center, sizeof(center), "%d", attempt);
    center_color = arc_color;
  }
  lv_obj_t* cl = lv_label_create(arc);
  lv_obj_set_style_text_font(cl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(cl, lv_color_hex(center_color), 0);
  lv_obj_set_style_text_align(cl, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_add_flag(cl, LV_OBJ_FLAG_EVENT_BUBBLE);
  lv_label_set_text(cl, center);
  lv_obj_center(cl);
}

static lv_obj_t* s_hw_early_popup = nullptr;
static int s_hw_early_group_idx = -1;

static void hw_start_group_now(int group_idx) {
  if (group_idx < 0 || group_idx >= s_group_cnt) return;
  HwGroupData& g = s_groups[group_idx];
  if (!fw_publish_group_transition(g.group_id, 1)) return;
  show_homework_detail_page(group_idx);
  s_detail_playing = true;
  s_detail_manual_override_playing = true;
  s_detail_manual_override_until_ms = millis() + 5000;
  update_detail_play_button_visual();
}

static void close_homework_early_popup(void) {
  if (s_hw_early_popup && lv_obj_is_valid(s_hw_early_popup)) lv_obj_del(s_hw_early_popup);
  s_hw_early_popup = nullptr;
  s_hw_early_group_idx = -1;
}

static void show_homework_early_popup(int group_idx) {
  extern const lv_font_t kakao_kr_16;
  if (s_hw_early_popup && lv_obj_is_valid(s_hw_early_popup)) return;
  s_hw_early_group_idx = group_idx;
  s_hw_early_popup = lv_obj_create(lv_layer_top());
  lv_obj_set_size(s_hw_early_popup, 288, 164);
  lv_obj_center(s_hw_early_popup);
  lv_obj_set_style_bg_color(s_hw_early_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_hw_early_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_hw_early_popup, 1, 0);
  lv_obj_set_style_border_color(s_hw_early_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_hw_early_popup);
  lv_obj_clear_flag(s_hw_early_popup, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* msg = lv_label_create(s_hw_early_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_align(msg, LV_ALIGN_TOP_MID, 0, 8);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"숙제를 미리 하시겠습니까?");

  lv_obj_t* cancel_btn = lv_btn_create(s_hw_early_popup);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_align(cancel_btn, LV_ALIGN_BOTTOM_LEFT, 0, 0);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  style_flat_button(cancel_btn);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e) {
    (void)e;
    close_homework_early_popup();
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* go_btn = lv_btn_create(s_hw_early_popup);
  lv_obj_set_size(go_btn, 124, 44);
  lv_obj_align(go_btn, LV_ALIGN_BOTTOM_RIGHT, 0, 0);
  lv_obj_set_style_radius(go_btn, LV_RADIUS_CIRCLE, 0);
  style_pill_confirm(go_btn);
  lv_obj_t* go_lbl = lv_label_create(go_btn);
  lv_obj_set_style_text_font(go_lbl, &kakao_kr_16, 0);
  lv_label_set_text(go_lbl, u8"진행");
  lv_obj_center(go_lbl);
  lv_obj_add_event_cb(go_btn, [](lv_event_t* e) {
    (void)e;
    int idx = s_hw_early_group_idx;
    close_homework_early_popup();
    hw_start_group_now(idx);
  }, LV_EVENT_CLICKED, NULL);
}

// 카드 phase별 실제 동작 (게이팅 통과 후 호출)
static void hw_perform_card_action(int group_idx) {
  if (group_idx < 0 || group_idx >= s_group_cnt) return;
  HwGroupData& g = s_groups[group_idx];
  const int phase = g.phase;
  if (phase == 1) {
    if (hw_should_treat_as_test(g)) {
      show_test_start_confirm_popup(group_idx);
    } else if (g.is_homework && g.check_count <= 0 && g.homework_future) {
      show_homework_early_popup(group_idx);
    } else {
      hw_start_group_now(group_idx);
    }
  } else if (phase == 2) {
    if (hw_should_treat_as_test(g)) {
      show_test_perform_screen(group_idx);
    } else {
      show_homework_detail_page(group_idx);
      s_detail_playing = true;
      s_detail_manual_override_playing = true;
      s_detail_manual_override_until_ms = millis() + 5000;
      update_detail_play_button_visual();
    }
  } else if (phase == 4) {
    if (!fw_publish_group_transition(g.group_id, 4)) return;
    // 완료 예정만 바로 완료 안내. 일반 확인은 대기로만 내려간다.
    if (g.pending_complete) show_complete_overlay();
  }
}

void close_main_first_popup(void) {
  if (s_main_first_popup && lv_obj_is_valid(s_main_first_popup)) lv_obj_del(s_main_first_popup);
  s_main_first_popup = nullptr;
  s_main_first_group_idx = -1;
}

void close_homework_check_first_popup(void) {
  if (s_hw_check_popup && lv_obj_is_valid(s_hw_check_popup)) lv_obj_del(s_hw_check_popup);
  s_hw_check_popup = nullptr;
}

// 대기 과제 터치: "메인 과제를 먼저 하세요" — 취소 / 진행(수행 진입)
void show_main_first_popup(int group_idx) {
  extern const lv_font_t kakao_kr_16;
  if (s_main_first_popup && lv_obj_is_valid(s_main_first_popup)) return;
  s_main_first_group_idx = group_idx;

  s_main_first_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_main_first_popup, 288, 164);
  lv_obj_center(s_main_first_popup);
  lv_obj_set_style_bg_color(s_main_first_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_main_first_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_main_first_popup, 1, 0);
  lv_obj_set_style_border_color(s_main_first_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_main_first_popup);
  lv_obj_set_style_pad_row(s_main_first_popup, 10, 0);
  lv_obj_clear_flag(s_main_first_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_main_first_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_main_first_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_main_first_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"메인 과제를 먼저 하세요.");

  lv_obj_t* row = lv_obj_create(s_main_first_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_set_scrollbar_mode(row, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* cancel_btn = lv_btn_create(row);
  lv_obj_set_size(cancel_btn, 124, 44);
  lv_obj_set_style_radius(cancel_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(cancel_btn);
  lv_obj_set_style_bg_color(cancel_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(cancel_btn, 0, 0);
  lv_obj_t* cancel_lbl = lv_label_create(cancel_btn);
  lv_obj_set_style_text_font(cancel_lbl, &kakao_kr_16, 0);
  lv_label_set_text(cancel_lbl, u8"취소");
  lv_obj_center(cancel_lbl);
  lv_obj_add_event_cb(cancel_btn, [](lv_event_t* e){ (void)e; close_main_first_popup(); }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* go_btn = lv_btn_create(row);
  lv_obj_set_size(go_btn, 124, 44);
  lv_obj_set_style_radius(go_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(go_btn, lv_color_hex(ui_pal().accent), 0);
  lv_obj_set_style_border_width(go_btn, 0, 0);
  style_flat_button(go_btn);
  lv_obj_t* go_lbl = lv_label_create(go_btn);
  lv_obj_set_style_text_font(go_lbl, &kakao_kr_16, 0);
  lv_label_set_text(go_lbl, u8"진행");
  lv_obj_center(go_lbl);
  lv_obj_add_event_cb(go_btn, [](lv_event_t* e){
    (void)e;
    int idx = s_main_first_group_idx;
    close_main_first_popup();
    hw_perform_card_action(idx);
  }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_main_first_popup);
}

// 숙제 과제 터치: "숙제 검사를 먼저 받으세요" — 닫기만
void show_homework_check_first_popup(void) {
  extern const lv_font_t kakao_kr_16;
  if (s_hw_check_popup && lv_obj_is_valid(s_hw_check_popup)) return;

  s_hw_check_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_hw_check_popup, 288, 164);
  lv_obj_center(s_hw_check_popup);
  lv_obj_set_style_bg_color(s_hw_check_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_hw_check_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_hw_check_popup, 1, 0);
  lv_obj_set_style_border_color(s_hw_check_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_hw_check_popup);
  lv_obj_set_style_pad_row(s_hw_check_popup, 10, 0);
  lv_obj_clear_flag(s_hw_check_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_hw_check_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_hw_check_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* msg = lv_label_create(s_hw_check_popup);
  lv_obj_set_width(msg, 252);
  lv_obj_set_style_text_align(msg, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_font(msg, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(msg, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(msg, LV_LABEL_LONG_WRAP);
  lv_label_set_text(msg, u8"숙제 검사를 먼저 받으세요.");

  lv_obj_t* close_btn = lv_btn_create(s_hw_check_popup);
  lv_obj_set_size(close_btn, 254, 44);
  lv_obj_set_style_radius(close_btn, LV_RADIUS_CIRCLE, 0);
  style_flat_button(close_btn);
  lv_obj_set_style_bg_color(close_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(close_btn, 0, 0);
  lv_obj_t* close_lbl = lv_label_create(close_btn);
  lv_obj_set_style_text_font(close_lbl, &kakao_kr_16, 0);
  lv_label_set_text(close_lbl, u8"닫기");
  lv_obj_center(close_lbl);
  lv_obj_add_event_cb(close_btn, [](lv_event_t* e){ (void)e; close_homework_check_first_popup(); }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_hw_check_popup);
}

static lv_obj_t* create_hw_card(lv_obj_t* parent, int group_idx) {
  extern const lv_font_t kakao_kr_16;
  if (group_idx < 0 || group_idx >= s_group_cnt) return nullptr;
  HwGroupData& g = s_groups[group_idx];
  int phase = g.phase;
  static const uint32_t srv_color = 0x33A373;

  lv_obj_t* card = lv_obj_create(parent);
  lv_obj_set_width(card, lv_pct(100));
  lv_obj_set_height(card, 100);
  lv_obj_set_style_radius(card, 20, 0);
  const UiPalette& pal = ui_pal();
  lv_obj_set_style_bg_color(card, lv_color_hex(pal.surface_panel), 0);
  lv_obj_set_style_bg_color(card, lv_color_hex(pal.surface_field), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(card, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(card, 0, 0);
  lv_obj_set_style_shadow_width(card, 0, 0);
  lv_obj_set_style_pad_top(card, 10, 0);
  lv_obj_set_style_pad_bottom(card, 8, 0);
  lv_obj_set_style_pad_left(card, 16, 0);
  lv_obj_set_style_pad_right(card, 16, 0);
  lv_obj_clear_flag(card, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_add_flag(card, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_add_flag(card, LV_OBJ_FLAG_EVENT_BUBBLE);

  const bool is_test_card = hw_should_treat_as_test(g);

  // 1열 좌: 내신기출/교재명; 테스트(비내신)는 「테스트」(24pt). 연결 교재 없으면 비어있을 수 있음.
  lv_obj_t* title_lbl = lv_label_create(card);
  lv_obj_set_style_text_font(title_lbl, &kakao_kr_24, 0);
  lv_obj_set_style_text_color(title_lbl, lv_color_hex(pal.text), 0);
  lv_label_set_text(title_lbl, (is_test_card && !g.is_naesin) ? u8"테스트" : g.book_name);
  lv_label_set_long_mode(title_lbl, LV_LABEL_LONG_DOT);
  lv_obj_set_width(title_lbl, 214);
  lv_obj_align(title_lbl, LV_ALIGN_TOP_LEFT, 0, 2);
  lv_obj_add_flag(title_lbl, LV_OBJ_FLAG_EVENT_BUBBLE);
  create_hw_phase_indicator(card, g, group_idx, srv_color);

  // phase별 카드 강조 스타일
  if (phase == 2) {
    lv_obj_set_style_outline_color(card, lv_color_hex(srv_color), 0);
    lv_obj_set_style_outline_width(card, 2, 0);
    lv_obj_set_style_outline_pad(card, 1, 0);
  } else if (phase == 4) {
    lv_obj_set_style_bg_color(card, lv_color_hex(pal.surface_field), 0);
    lv_obj_set_style_outline_color(card, lv_color_hex(srv_color), 0);
    lv_obj_set_style_outline_width(card, 2, 0);
    lv_obj_set_style_outline_pad(card, 1, 0);
    lv_obj_set_style_outline_opa(card, LV_OPA_TRANSP, 0);
    if (s_p4_cnt < 8) { s_p4_cards[s_p4_cnt] = card; s_p4_colors[s_p4_cnt] = srv_color; s_p4_cnt++; }
  }

  // 3열 문자열: 유형(교재/프린트/문제집) + 페이지 + 문항수
  char page_count_buf[96] = {0};
  {
    const char* page = g.page_summary;
    int count = g.total_count;
    const char* ty = g.item_type;
    char pc[64] = {0};
    if (*page && count > 0) snprintf(pc, sizeof(pc), "p.%s · %d%s", page, count, u8"문항");
    else if (*page) snprintf(pc, sizeof(pc), "p.%s", page);
    else if (count > 0) snprintf(pc, sizeof(pc), "%d%s", count, u8"문항");
    if (ty && *ty && pc[0]) snprintf(page_count_buf, sizeof(page_count_buf), "%s %s", ty, pc);
    else if (ty && *ty) snprintf(page_count_buf, sizeof(page_count_buf), "%s", ty);
    else if (pc[0]) snprintf(page_count_buf, sizeof(page_count_buf), "%s", pc);
  }

  // 2열: 제출(phase 3) = 이번 회차 수행시간(총 시간 아님); 그 외(대기/수행/확인) = 그룹 과제명
  bool line2_used_pagecount = false;
  if (phase == 3) {
    int cyc = (int)g.cycle_elapsed; if (cyc < 0) cyc = 0;
    char tb[32]; fmt_time_hms(cyc, tb, sizeof(tb));
    char l2buf[64];
    snprintf(l2buf, sizeof(l2buf), u8"%s 걸림 · 채점중", tb);
    lv_obj_t* l2 = lv_label_create(card);
    lv_obj_set_style_text_font(l2, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(l2, lv_color_hex(srv_color), 0);
    lv_label_set_text(l2, l2buf);
    lv_label_set_long_mode(l2, LV_LABEL_LONG_DOT);
    lv_obj_set_width(l2, 214);
    lv_obj_align(l2, LV_ALIGN_TOP_LEFT, 0, 40);
    lv_obj_add_flag(l2, LV_OBJ_FLAG_EVENT_BUBBLE);
  } else {
    const char* nm = g.group_title[0] ? g.group_title : page_count_buf;
    if (nm[0]) {
      lv_obj_t* l2 = lv_label_create(card);
      lv_obj_set_style_text_font(l2, &kakao_kr_16, 0);
      lv_obj_set_style_text_color(l2, lv_color_hex(pal.text_sub), 0);
      lv_label_set_text(l2, nm);
      lv_label_set_long_mode(l2, LV_LABEL_LONG_DOT);
      // 원형 인디케이터 직전까지 최대한 길게 (줄바꿈 없이 말줄임)
      lv_obj_set_width(l2, 214);
      lv_obj_align(l2, LV_ALIGN_TOP_LEFT, 0, 40);
      lv_obj_add_flag(l2, LV_OBJ_FLAG_EVENT_BUBBLE);
      if (!g.group_title[0]) line2_used_pagecount = true;  // 폴백으로 page_count 사용 → 3열 중복 방지
    }
  }

  // 3열: 유형+페이지·문항 정보 — 오른쪽 정렬 (원 아래라 전체 폭 사용 가능)
  if (page_count_buf[0] && !line2_used_pagecount) {
    lv_obj_t* l3 = lv_label_create(card);
    lv_obj_set_style_text_font(l3, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(l3, lv_color_hex(pal.text_sub), 0);
    lv_obj_set_style_text_opa(l3, LV_OPA_70, 0);
    lv_label_set_text(l3, page_count_buf);
    lv_label_set_long_mode(l3, LV_LABEL_LONG_DOT);
    lv_obj_set_width(l3, 272);
    lv_obj_set_style_text_align(l3, LV_TEXT_ALIGN_RIGHT, 0);
    lv_obj_align(l3, LV_ALIGN_TOP_RIGHT, 0, 62);
    lv_obj_add_flag(l3, LV_OBJ_FLAG_EVENT_BUBBLE);
  }

  // 클릭 핸들러
  struct HwCardData {
    int group_idx;
    char group_id[40];
    int phase;
    bool is_homework;
    lv_coord_t press_x;
    lv_coord_t press_y;
    bool dragged;
  };
  HwCardData* d = (HwCardData*)malloc(sizeof(HwCardData));
  if (d) {
    d->group_idx = group_idx;
    strncpy(d->group_id, g.group_id, sizeof(d->group_id)-1);
    d->group_id[sizeof(d->group_id)-1] = '\0';
    d->phase = phase;
    d->is_homework = g.is_homework;
    d->press_x = 0;
    d->press_y = 0;
    d->dragged = false;
    lv_obj_add_event_cb(card, [](lv_event_t* e){
      HwCardData* dd = (HwCardData*)lv_event_get_user_data(e);
      if (!dd) return;
      dd->dragged = false;
      lv_indev_t* indev = lv_event_get_indev(e);
      if (indev) {
        lv_point_t p;
        lv_indev_get_point(indev, &p);
        dd->press_x = p.x;
        dd->press_y = p.y;
      }
    }, LV_EVENT_PRESSED, d);
    lv_obj_add_event_cb(card, [](lv_event_t* e){
      HwCardData* dd = (HwCardData*)lv_event_get_user_data(e);
      if (!dd || dd->dragged) return;
      lv_indev_t* indev = lv_event_get_indev(e);
      if (!indev) return;
      lv_point_t p;
      lv_indev_get_point(indev, &p);
      lv_coord_t dx = p.x - dd->press_x;
      lv_coord_t dy = p.y - dd->press_y;
      if (dx < 0) dx = -dx;
      if (dy < 0) dy = -dy;
      if (dx > TAP_MOVE_SLOP_PX || dy > TAP_MOVE_SLOP_PX) {
        dd->dragged = true;
        suppress_tap_temporarily();
      }
    }, LV_EVENT_PRESSING, d);
    lv_obj_add_event_cb(card, [](lv_event_t* e){
      HwCardData* dd = (HwCardData*)lv_event_get_user_data(e);
      if (!dd || dd->dragged || is_tap_suppressed()) return;
      uint32_t now = millis();
      if (now - s_last_card_click_ms < CARD_CLICK_DEBOUNCE_MS) return;
      s_last_card_click_ms = now;
      hw_perform_card_action(dd->group_idx);
    }, LV_EVENT_CLICKED, d);
    lv_obj_add_event_cb(card, [](lv_event_t* e){
      if (lv_event_get_code(e) == LV_EVENT_DELETE) { void* ud = lv_event_get_user_data(e); if (ud) free(ud); }
    }, LV_EVENT_DELETE, d);
  }
  return card;
}

static void restart_hw_timer() {
  bool watch_running = false;
  if (s_groups) {
    for (uint8_t i = 0; i < s_group_cnt; i++) {
      if (s_groups[i].phase == 2) { watch_running = true; break; }
    }
  }
  if (s_p2_cnt > 0 || s_p4_cnt > 0 || watch_running) {
    uint32_t interval = s_p4_cnt > 0 ? 100 : 250;
    s_hw_global_timer = lv_timer_create(hw_global_timer_cb, interval, (void*)(uintptr_t)s_hw_timer_epoch);
    lv_timer_set_repeat_count(s_hw_global_timer, -1);
  }
}

struct HwDisplayAnchorSnap {
  char group_id[40];
  int8_t phase;
  int32_t cycle_elapsed;
  int64_t run_start_epoch;
  bool anchor_valid;
  uint32_t anchor_tick;
  int32_t segment0_sec;
};

static void hw_snapshot_display_anchors(HwDisplayAnchorSnap* snaps, uint8_t* out_cnt) {
  *out_cnt = 0;
  if (!s_groups) return;
  for (uint8_t i = 0; i < s_group_cnt && *out_cnt < HW_MAX_GROUPS; i++) {
    HwDisplayAnchorSnap& s = snaps[*out_cnt];
    strncpy(s.group_id, s_groups[i].group_id, sizeof(s.group_id) - 1);
    s.group_id[sizeof(s.group_id) - 1] = '\0';
    s.phase = s_groups[i].phase;
    s.cycle_elapsed = s_groups[i].cycle_elapsed;
    s.run_start_epoch = s_groups[i].run_start_epoch;
    s.anchor_valid = s_groups[i].display_anchor_valid;
    s.anchor_tick = s_groups[i].display_anchor_tick;
    s.segment0_sec = s_groups[i].display_segment0_sec;
    (*out_cnt)++;
  }
}

static void hw_apply_display_anchors_after_parse(const HwDisplayAnchorSnap* snaps, uint8_t snap_cnt) {
  if (!s_groups) return;
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    HwGroupData& g = s_groups[i];
    if (g.phase != 2) {
      g.display_anchor_valid = false;
      g.display_anchor_run_start = 0;
      g.display_anchor_tick = 0;
      g.display_segment0_sec = 0;
      continue;
    }

    // m5_list_homework_groups payload accumulated/cycle_elapsed are already
    // server-live values. Local segment must represent only "since payload arrived".
    const uint32_t now_tick = lv_tick_get();
    const bool has_server_start = g.run_start_epoch > 0;
    const HwDisplayAnchorSnap* same_group_snap = nullptr;
    bool same_anchor_key = false;
    for (uint8_t j = 0; j < snap_cnt; j++) {
      const HwDisplayAnchorSnap& sn = snaps[j];
      if (strcmp(sn.group_id, g.group_id) != 0) continue;

      if (!same_group_snap) same_group_snap = &sn;
      if (!sn.anchor_valid) continue;

      if (has_server_start) {
        same_anchor_key = (sn.run_start_epoch == g.run_start_epoch);
      } else {
        same_anchor_key = (sn.run_start_epoch <= 0);
      }
      if (same_anchor_key) break;
    }

    g.display_anchor_valid = true;
    g.display_anchor_run_start = g.run_start_epoch;
    g.display_anchor_tick = now_tick;

    int seg0 = 0;
    if (!same_anchor_key && !has_server_start && same_group_snap) {
      // transient gap(run_start missing) during phase=2: keep local monotonic flow
      uint32_t dt = now_tick - same_group_snap->anchor_tick;
      seg0 = same_group_snap->segment0_sec + (int)(dt / 1000);
      if (seg0 < 0) seg0 = 0;
    }
    g.display_segment0_sec = seg0;

    // Cycle elapsed must not reset on pause/resume.
    // Reset is allowed only when entering submit phase(phase=3).
    if (g.phase == 3) {
      g.cycle_elapsed = 0;
    } else if (same_group_snap &&
               same_group_snap->phase != 3 &&
               g.cycle_elapsed < same_group_snap->cycle_elapsed) {
      g.cycle_elapsed = same_group_snap->cycle_elapsed;
    }
    if (g.cycle_elapsed < 0) g.cycle_elapsed = 0;
  }
}

static void parse_groups_from_json(const JsonArray& groups) {
  if (!ensure_hw_groups_allocated()) return;
  s_group_cnt = 0;
  for (JsonObject grp : groups) {
    if (s_group_cnt >= HW_MAX_GROUPS) break;
    HwGroupData& g = s_groups[s_group_cnt];
    const char* gid = grp["group_id"] | "";
    strncpy(g.group_id, gid, sizeof(g.group_id)-1); g.group_id[sizeof(g.group_id)-1] = '\0';
    const char* gt = grp["group_title"] | u8"과제 그룹";
    strncpy(g.group_title, gt, sizeof(g.group_title)-1); g.group_title[sizeof(g.group_title)-1] = '\0';
    const char* ps = grp["page_summary"] | "";
    strncpy(g.page_summary, ps, sizeof(g.page_summary)-1); g.page_summary[sizeof(g.page_summary)-1] = '\0';
    g.order_index = grp.containsKey("order_index") ? (int)grp["order_index"] : (int)s_group_cnt;
    g.is_homework = grp["is_homework"] | false;
    g.homework_future = grp["homework_future"] | false;
    g.is_test = grp["is_test"] | false;
    g.is_naesin = grp["is_naesin"] | false;
    g.pending_complete = grp["pending_complete"] | false;
    g.phase = grp.containsKey("phase") ? (int)grp["phase"] : 1;
    g.accumulated = grp.containsKey("accumulated") ? (int)grp["accumulated"] : 0;
    g.cycle_elapsed = grp.containsKey("cycle_elapsed") ? (int)grp["cycle_elapsed"] : 0;
    g.check_count = grp.containsKey("check_count") ? (int)grp["check_count"] : 0;
    g.total_count = grp.containsKey("total_count") ? (int)grp["total_count"] : 0;
    g.time_limit_minutes = 0;
    if (grp.containsKey("time_limit_minutes") && !grp["time_limit_minutes"].isNull()) {
      int tlm = (int)grp["time_limit_minutes"];
      if (tlm < 0) tlm = 0;
      if (tlm > 24 * 60) tlm = 24 * 60;
      g.time_limit_minutes = (int16_t)tlm;
    }
    g.color = 0x1E88E5;
    if (grp.containsKey("color")) { double v = grp["color"]; if (v > 0) g.color = ((uint32_t)v) & 0xFFFFFFu; }
    g.run_start_epoch = 0;
    if (grp.containsKey("run_start") && !grp["run_start"].isNull()) {
      const char* rs = grp["run_start"] | "";
      if (*rs) {
        g.run_start_epoch = parse_iso8601_epoch(rs);
      }
    }
    const char* content = grp["content"] | "";
    const char* hw_type = grp["type"] | "";
    strncpy(g.item_type, hw_type, sizeof(g.item_type) - 1);
    g.item_type[sizeof(g.item_type) - 1] = '\0';
    const char* book_id = grp["book_id"] | "";
    const char* grade_label = grp["grade_label"] | "";
    extract_book_name(content, gt, book_id, grade_label, hw_type, g.is_naesin, g.book_name, sizeof(g.book_name));
    if (strcmp(hw_type, u8"문제은행 과제") == 0) {
      char course[48] = {0};
      extract_content_marker_value(content, u8"과정:", course, sizeof(course));
      if (course[0]) snprintf(g.book_name, sizeof(g.book_name), u8"프린트 · %s", course);
      else if (g.book_name[0]) {
        char kept[48];
        strncpy(kept, g.book_name, sizeof(kept) - 1);
        kept[sizeof(kept) - 1] = '\0';
        snprintf(g.book_name, sizeof(g.book_name), u8"프린트 · %s", kept);
      } else {
        snprintf(g.book_name, sizeof(g.book_name), u8"프린트");
      }
    }
    // 연결 교재가 있거나 내신기출인데 파싱 실패한 경우에만 그룹명으로 보완.
    // 연결 교재 없는 문제은행은 1열 교재명을 의도적으로 비워둔다.
    if (!g.book_name[0] && ((book_id && *book_id) || g.is_naesin)) {
      strncpy(g.book_name, gt, sizeof(g.book_name)-1);
      g.book_name[sizeof(g.book_name)-1] = '\0';
    }

    g.m5_wait_title[0] = '\0';
    if (grp.containsKey("m5_wait_title") && !grp["m5_wait_title"].isNull()) {
      const char* wt = grp["m5_wait_title"] | "";
      if (*wt) {
        strncpy(g.m5_wait_title, wt, sizeof(g.m5_wait_title) - 1);
        g.m5_wait_title[sizeof(g.m5_wait_title) - 1] = '\0';
      }
    }

    // children
    g.child_cnt = 0;
    if (grp.containsKey("children")) {
      JsonArray ch = grp["children"].as<JsonArray>();
      for (JsonObject c : ch) {
        if (g.child_cnt >= 8) break;
        HwChildEntry& ce = g.children[g.child_cnt];
        const char* cid = c["item_id"] | "";
        strncpy(ce.item_id, cid, sizeof(ce.item_id)-1); ce.item_id[sizeof(ce.item_id)-1] = '\0';
        const char* ct = c["title"] | "";
        strncpy(ce.title, ct, sizeof(ce.title)-1); ce.title[sizeof(ce.title)-1] = '\0';
        const char* cp = c["page"] | "";
        strncpy(ce.page, cp, sizeof(ce.page)-1); ce.page[sizeof(ce.page)-1] = '\0';
        const char* cm = c["memo"] | "";
        strncpy(ce.memo, cm, sizeof(ce.memo)-1); ce.memo[sizeof(ce.memo)-1] = '\0';
        ce.count = c.containsKey("count") ? (int)c["count"] : 0;
        ce.check_count = c.containsKey("check_count") ? (int)c["check_count"] : 0;
        ce.phase = c.containsKey("phase") ? (int)c["phase"] : 1;
        ce.accumulated = c.containsKey("accumulated") ? (int)c["accumulated"] : 0;
        g.child_cnt++;
      }
    }
    s_group_cnt++;
  }
  // 정렬: order_index → group_id (학습앱과 동일 순서). 숙제도 뒤로 밀지 않는다.
  for (uint8_t i = 1; i < s_group_cnt; i++) {
    HwGroupData key = s_groups[i];
    int j = (int)i - 1;
    while (j >= 0 &&
           (s_groups[j].order_index > key.order_index ||
            (s_groups[j].order_index == key.order_index &&
             strcmp(s_groups[j].group_id, key.group_id) > 0))) {
      s_groups[j + 1] = s_groups[j];
      j--;
    }
    s_groups[j + 1] = key;
  }
  update_study_badge();
}

void ui_port_update_homeworks(const JsonArray& groups) {
  if (studentId.length() == 0) return;
  if (!ensure_hw_groups_allocated()) return;
  if (s_hw_updating) {
    s_hw_refresh_pending = true;
    return;
  }
  uint32_t now = millis();
  if (HOMEWORK_UPDATE_DEBOUNCE_MS > 0 &&
      now - s_last_homework_update_ms < HOMEWORK_UPDATE_DEBOUNCE_MS) return;
  s_last_homework_update_ms = now;
  s_hw_updating = true;

  if (!s_homeworks_mode) build_homeworks_ui_internal();
  if (!s_list || !lv_obj_is_valid(s_list) ||
      !s_waiting_list || !lv_obj_is_valid(s_waiting_list)) {
    s_hw_updating = false;
    Serial.println("[HW] ERROR: homework lists invalid");
    return;
  }

  HwDisplayAnchorSnap anchor_snaps[HW_MAX_GROUPS];
  uint8_t anchor_snap_cnt = 0;
  hw_snapshot_display_anchors(anchor_snaps, &anchor_snap_cnt);

  parse_groups_from_json(groups);
  hw_apply_display_anchors_after_parse(anchor_snaps, anchor_snap_cnt);

  HwCacheEntry new_cache[16];
  uint8_t new_cnt = 0;
  for (uint8_t i = 0; i < s_group_cnt && new_cnt < 16; i++) {
    HwCacheEntry& nc = new_cache[new_cnt];
    strncpy(nc.id, s_groups[i].group_id, 63); nc.id[63] = '\0';
    nc.phase = s_groups[i].phase;
    nc.run_start_epoch = s_groups[i].run_start_epoch;
    nc.accumulated = s_groups[i].accumulated;
    nc.cycle_elapsed = s_groups[i].cycle_elapsed;
    nc.check_count = s_groups[i].check_count;
    nc.total_count = s_groups[i].total_count;
    nc.time_limit_minutes = s_groups[i].time_limit_minutes;
    nc.order_index = s_groups[i].order_index;
    strncpy(nc.group_title, s_groups[i].group_title, sizeof(nc.group_title) - 1);
    nc.group_title[sizeof(nc.group_title) - 1] = '\0';
    strncpy(nc.page_summary, s_groups[i].page_summary, sizeof(nc.page_summary) - 1);
    nc.page_summary[sizeof(nc.page_summary) - 1] = '\0';
    strncpy(nc.book_name, s_groups[i].book_name, sizeof(nc.book_name) - 1);
    nc.book_name[sizeof(nc.book_name) - 1] = '\0';
    strncpy(nc.m5_wait_title, s_groups[i].m5_wait_title, sizeof(nc.m5_wait_title) - 1);
    nc.m5_wait_title[sizeof(nc.m5_wait_title) - 1] = '\0';
    strncpy(nc.item_type, s_groups[i].item_type, sizeof(nc.item_type) - 1);
    nc.item_type[sizeof(nc.item_type) - 1] = '\0';
    nc.is_homework = s_groups[i].is_homework;
    nc.is_test = s_groups[i].is_test;
    nc.is_naesin = s_groups[i].is_naesin;
    nc.pending_complete = s_groups[i].pending_complete;
    nc.children_fp = hw_group_children_fp(s_groups[i]);
    new_cnt++;
  }

  bool need_full = (new_cnt != s_hw_cache_cnt);
  if (!need_full) {
    for (uint8_t i = 0; i < new_cnt; i++) {
      const HwCacheEntry& a = new_cache[i];
      const HwCacheEntry& b = s_hw_cache[i];
      if (strcmp(a.id, b.id) != 0 || a.phase != b.phase ||
          a.run_start_epoch != b.run_start_epoch ||
          a.accumulated != b.accumulated || a.cycle_elapsed != b.cycle_elapsed ||
          a.check_count != b.check_count || a.total_count != b.total_count ||
          a.time_limit_minutes != b.time_limit_minutes ||
          a.order_index != b.order_index ||
          a.children_fp != b.children_fp ||
          strcmp(a.group_title, b.group_title) != 0 ||
          strcmp(a.page_summary, b.page_summary) != 0 ||
          strcmp(a.book_name, b.book_name) != 0 ||
          strcmp(a.m5_wait_title, b.m5_wait_title) != 0 ||
          strcmp(a.item_type, b.item_type) != 0 ||
          a.is_homework != b.is_homework ||
          a.is_test != b.is_test ||
          a.is_naesin != b.is_naesin ||
          a.pending_complete != b.pending_complete) {
        need_full = true;
        break;
      }
    }
  }
  if (!need_full) {
    ui_port_try_open_pending_homework_detail();
    s_hw_updating = false;
    return;
  }

  s_hw_timer_epoch++;
  if (s_hw_global_timer) { lv_timer_del(s_hw_global_timer); s_hw_global_timer = nullptr; }
  s_p2_cnt = 0; s_p4_cnt = 0; s_p4_breath_step = 0;
  g_should_vibrate_phase4 = false;

  lv_coord_t prev_main_scroll_y = 0;
  lv_coord_t prev_waiting_scroll_y = 0;
  if (s_list && lv_obj_is_valid(s_list)) {
    prev_main_scroll_y = lv_obj_get_scroll_y(s_list);
  }
  if (s_waiting_list && lv_obj_is_valid(s_waiting_list)) {
    prev_waiting_scroll_y = lv_obj_get_scroll_y(s_waiting_list);
  }

  lv_obj_add_flag(s_list, LV_OBJ_FLAG_HIDDEN);
  lv_obj_add_flag(s_waiting_list, LV_OBJ_FLAG_HIDDEN);
  lv_obj_clean(s_list);
  lv_obj_clean(s_waiting_list);
  uint8_t main_cnt = 0;
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    create_hw_card(s_list, i);
    main_cnt++;
  }
  if (main_cnt == 0) append_homework_empty_message(s_list, u8"진행할 과제가 없습니다.");
  lv_obj_clear_flag(s_list, LV_OBJ_FLAG_HIDDEN);
  if (s_waiting_list && lv_obj_is_valid(s_waiting_list)) {
    lv_obj_add_flag(s_waiting_list, LV_OBJ_FLAG_HIDDEN);
  }
  switch_homework_page(0, false);
  lv_obj_update_layout(s_list);
  lv_obj_update_layout(s_waiting_list);
  if (prev_main_scroll_y != 0) {
    lv_obj_scroll_to_y(s_list, prev_main_scroll_y, LV_ANIM_OFF);
  }
  if (prev_waiting_scroll_y != 0) {
    lv_obj_scroll_to_y(s_waiting_list, prev_waiting_scroll_y, LV_ANIM_OFF);
  }

  // 완료 감지: 직전 목록에 있던 비숙제 그룹이 사라지면 채점자가 완료 처리한 것.
  // 완료(complete)는 확인(phase 4)→대기(phase 1)로 내려간 뒤 기록·종료되며 사라진다.
  // 따라서 사라지는 시점의 캐시 phase가 1(대기)일 수 있으므로 phase 1~4를 모두 본다.
  // 단, 한 번도 확인받지 않은(=check_count 0) 그룹은 단순 재배정/삭제일 수 있어 제외해 오탐을 막는다.
  if (s_hw_cache_cnt > 0) {
    bool completed_any = false;
    for (uint8_t oi = 0; oi < s_hw_cache_cnt && !completed_any; oi++) {
      const HwCacheEntry& oc = s_hw_cache[oi];
      if (oc.is_homework) continue;
      if (oc.phase < 1 || oc.phase > 4) continue;
      if (oc.check_count <= 0) continue;
      bool still = false;
      for (uint8_t ni = 0; ni < new_cnt; ni++) {
        if (strcmp(new_cache[ni].id, oc.id) == 0) { still = true; break; }
      }
      if (!still) completed_any = true;
    }
    // 카드에서 이미 완료 안내를 띄운 경우에는 목록 갱신이 같은 안내를 다시 열지 않는다.
    if (completed_any && !(s_complete_overlay && lv_obj_is_valid(s_complete_overlay))) {
      show_complete_overlay();
    }
  }

  memcpy(s_hw_cache, new_cache, sizeof(HwCacheEntry) * new_cnt);
  s_hw_cache_cnt = new_cnt;
  hw_show_refresh_hint(false, false);  // 새 데이터 도착 → 새로고침 힌트 숨김
  restart_hw_timer();

  s_first_p4_group_idx = -1;
  for (uint8_t i = 0; i < new_cnt; i++) {
    if (new_cache[i].phase == 4) { s_first_p4_group_idx = (int8_t)i; break; }
  }
  bool has_active = false;
  for (uint8_t i = 0; i < new_cnt; i++) {
    if (new_cache[i].phase == 2) { has_active = true; break; }
  }
  if (has_active && s_rest_mode) { s_rest_mode = false; }

  if (s_p4_cnt == 0) {
    s_phase4_alarm_muted = false;
  } else if (s_p4_cnt > s_prev_p4_count) {
    s_phase4_alarm_muted = false;
  }
  s_prev_p4_count = s_p4_cnt;
  g_should_vibrate_phase4 = (s_p4_cnt > 0 && !s_phase4_alarm_muted);

  if (s_p4_cnt > 0) {
    if (!s_phase4_alarm_muted) show_snackbar_phase4(s_p4_cnt, s_p4_colors[0]);
    else hide_snackbar();
  } else if (s_rest_mode) {
    show_snackbar_rest();
  } else {
    hide_snackbar();
  }

  // 상세 페이지가 열려있으면 데이터 갱신
  if (s_hw_detail_screen && lv_obj_is_valid(s_hw_detail_screen) && s_detail_group_idx >= 0) {
    if (s_detail_group_idx >= s_group_cnt) {
      close_homework_detail_page();
    } else {
      HwGroupData& dg = s_groups[s_detail_group_idx];
      bool server_running = hw_server_running_group(dg);
      if (s_pause_hold) {
        if (!server_running || dg.phase != 2) {
          s_pause_hold = false;
        } else if (s_pause_hold_run_start > 0 && dg.run_start_epoch != s_pause_hold_run_start) {
          s_pause_hold = false;
          s_detail_playing = true;
        } else {
          s_detail_playing = false;
          s_detail_manual_override_playing = false;
          s_detail_manual_override_until_ms = millis() + 3000;
        }
      }
      bool has_manual_override = millis() < s_detail_manual_override_until_ms;
      if (!s_detail_cycle_running && server_running) {
        s_detail_local_run_start_tick = lv_tick_get();
      }
      // Note: cycle display is driven by local watch (detail_timer_cb).
      // We intentionally do NOT seed s_detail_cycle_frozen_sec from the
      // server payload here so that pause/resume on the server cannot
      // rewind the cycle value before submit-phase transition.

      if (server_running == s_detail_manual_override_playing) {
        s_detail_manual_override_until_ms = 0;
      }
      bool desired_playing = server_running;
      if (millis() < s_detail_manual_override_until_ms) {
        desired_playing = s_detail_manual_override_playing;
      }
      s_detail_cycle_running = desired_playing;
      bool was_playing = s_detail_playing;
      s_detail_playing = desired_playing;
      if (was_playing != s_detail_playing) update_detail_play_button_visual();
      if (dg.phase >= 3) {
        if (millis() < s_detail_manual_override_until_ms) {
          show_snackbar_notice(u8"선생님 변경으로 상태가 바뀌었습니다");
        }
        s_detail_manual_override_until_ms = 0;
        close_homework_detail_page();
      }
    }
  }
  ui_port_try_open_pending_homework_detail();
  s_hw_updating = false;
  if (s_hw_refresh_pending) {
    s_hw_refresh_pending = false;
    if (studentId.length() > 0) {
      fw_publish_list_homeworks(studentId.c_str());
    }
  }
}

// ========== 수행 상세 페이지 (음악 앱 스타일) ==========

// Paints HH:MM:SS into 10 per-glyph slots with always-two-digit hours.
//   slots[0..1] = hours, slots[2] = ':', slots[3..4] = minutes,
//   slots[5] = ':', slots[6..7] = seconds, slots[8..9] unused.
static void hw_detail_paint_time(lv_obj_t* const* slots, int secs,
                                 bool /*unused*/, int /*unused*/) {
  if (secs < 0) secs = 0;
  int h = secs / 3600;
  int m = (secs % 3600) / 60;
  int s = secs % 60;
  char digits[6];
  digits[0] = (char)('0' + (h / 10) % 10);
  digits[1] = (char)('0' + h % 10);
  digits[2] = (char)('0' + (m / 10) % 10);
  digits[3] = (char)('0' + m % 10);
  digits[4] = (char)('0' + (s / 10) % 10);
  digits[5] = (char)('0' + s % 10);
  const int digit_slot_map[6] = {0, 1, 3, 4, 6, 7};
  for (int i = 0; i < 6; i++) {
    lv_obj_t* s_obj = slots[digit_slot_map[i]];
    if (!s_obj || !lv_obj_is_valid(s_obj)) continue;
    char buf[2];
    buf[0] = digits[i];
    buf[1] = '\0';
    lv_label_set_text(s_obj, buf);
  }
  if (slots[2] && lv_obj_is_valid(slots[2])) lv_label_set_text(slots[2], ":");
  if (slots[5] && lv_obj_is_valid(slots[5])) lv_label_set_text(slots[5], ":");
  if (slots[8] && lv_obj_is_valid(slots[8])) lv_label_set_text(slots[8], "");
  if (slots[9] && lv_obj_is_valid(slots[9])) lv_label_set_text(slots[9], "");
}

static bool detail_test_effective_running(const HwGroupData& g) {
  if (!hw_should_treat_as_test(g)) return false;
  bool server_running = hw_server_running_group(g);
  bool effective_running = server_running || s_detail_playing;
  if (millis() < s_detail_manual_override_until_ms) {
    effective_running = s_detail_manual_override_playing;
  }
  return effective_running;
}

static void detail_timer_cb(lv_timer_t* timer) {
  uint32_t epoch = (uint32_t)(uintptr_t)timer->user_data;
  if (epoch != s_detail_timer_epoch) { lv_timer_del(timer); return; }
  if (s_detail_group_idx < 0 || s_detail_group_idx >= s_group_cnt) return;
  HwGroupData& g = s_groups[s_detail_group_idx];

  // Detect submit-phase transition: only place the cycle baseline resets.
  if (s_detail_last_phase_seen != 3 && g.phase == 3) {
    s_detail_cycle_baseline_sec = 0;
  }
  s_detail_last_phase_seen = g.phase;

  bool server_running = hw_server_running_group(g);
  if (s_pause_hold) {
    if (!server_running || g.phase != 2) {
      s_pause_hold = false;
      s_detail_playing = false;
      s_detail_manual_override_playing = false;
      s_detail_manual_override_until_ms = 0;
    } else if (s_pause_hold_run_start > 0 && g.run_start_epoch != s_pause_hold_run_start) {
      s_pause_hold = false;
      s_detail_playing = true;
      s_detail_manual_override_until_ms = 0;
    } else {
      s_detail_playing = false;
      s_detail_manual_override_playing = false;
      s_detail_manual_override_until_ms = millis() + 3000;
    }
    if (s_detail_playing != (s_detail_cycle_running && !s_pause_hold)) {
      update_detail_play_button_visual();
    }
  } else if (s_detail_manual_override_until_ms &&
      millis() >= s_detail_manual_override_until_ms &&
      server_running != s_detail_manual_override_playing &&
      g.phase < 3 &&
      s_detail_manual_override_playing) {
    show_snackbar_notice(u8"시작이 서버에 반영되지 않았습니다");
    s_detail_playing = server_running;
    s_detail_manual_override_until_ms = 0;
    update_detail_play_button_visual();
  }
  bool effective_running = s_pause_hold ? false : (server_running || s_detail_playing);
  if (millis() < s_detail_manual_override_until_ms) {
    effective_running = s_detail_manual_override_playing;
  }

  // Edge: not-running -> running. Anchor a new local run_start.
  if (!s_detail_cycle_running && effective_running) {
    s_detail_run_start_tick = lv_tick_get();
    s_detail_local_run_start_tick = s_detail_run_start_tick;
  }
  // Edge: running -> not-running. Freeze baselines at the last shown values.
  if (s_detail_cycle_running && !effective_running) {
    s_detail_cycle_baseline_sec = s_detail_cycle_frozen_sec;
    s_detail_total_baseline_sec = s_detail_total_frozen_sec;
  }
  s_detail_cycle_running = effective_running;

  int segment_sec = 0;
  if (effective_running) {
    segment_sec = (int)((lv_tick_get() - s_detail_run_start_tick) / 1000);
    if (segment_sec < 0) segment_sec = 0;
  }

  int cycle_sec = s_detail_cycle_baseline_sec + segment_sec;
  int total_sec = s_detail_total_baseline_sec + segment_sec;
  if (cycle_sec < 0) cycle_sec = 0;
  if (total_sec < 0) total_sec = 0;

  // Reconcile with server values. Only allow forward jumps so local watch
  // never rewinds, but follow the server when it has a larger authoritative
  // value (e.g. this group accumulated time while we were viewing another
  // detail page, or we came back to an existing detail page).
  int server_total = (int)g.accumulated + hw_live_segment_sec(g, lv_tick_get());
  if (server_total > total_sec) {
    int delta = server_total - total_sec;
    s_detail_total_baseline_sec += delta;
    total_sec = server_total;
  }
  int server_cycle = (int)g.cycle_elapsed;
  if (server_cycle > cycle_sec) {
    int delta = server_cycle - cycle_sec;
    s_detail_cycle_baseline_sec += delta;
    cycle_sec = server_cycle;
  }

  s_detail_cycle_frozen_sec = cycle_sec;
  s_detail_total_frozen_sec = total_sec;

  int tlim_sec = (g.time_limit_minutes > 0) ? ((int)g.time_limit_minutes * 60) : 0;
  bool test_countdown = hw_should_treat_as_test(g) && tlim_sec > 0 && effective_running;

  if (s_hw_detail_session_slots[0] && lv_obj_is_valid(s_hw_detail_session_slots[0])) {
    int show_sec = cycle_sec;
    if (test_countdown) {
      show_sec = tlim_sec - cycle_sec;
      if (show_sec < 0) show_sec = 0;
    }
    hw_detail_paint_time(s_hw_detail_session_slots, show_sec, false, 0);
  }
  if (s_hw_detail_total_slots[0] && lv_obj_is_valid(s_hw_detail_total_slots[0])) {
    hw_detail_paint_time(s_hw_detail_total_slots, total_sec, false, 0);
  }
}

static void list_page_anim_del_cb(lv_anim_t* a) {
  if (!a) return;
  lv_obj_t* obj = (lv_obj_t*)a->var;
  if (obj && lv_obj_is_valid(obj)) lv_obj_del(obj);
}

static void close_homework_child_list_page(bool animated) {
  if (!s_hw_list_screen || !lv_obj_is_valid(s_hw_list_screen)) return;
  lv_obj_t* target = s_hw_list_screen;
  s_hw_list_screen = nullptr;
  if (!animated) {
    lv_obj_del(target);
    return;
  }
  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, target);
  lv_anim_set_values(&a, 0, ui_h());
  lv_anim_set_time(&a, 180);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_y);
  lv_anim_set_ready_cb(&a, list_page_anim_del_cb);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_in);
  lv_anim_start(&a);
}

static void show_homework_child_list_page(int group_idx) {
  if (group_idx < 0 || group_idx >= s_group_cnt) return;
  if (!s_stage || !lv_obj_is_valid(s_stage)) return;

  close_homework_child_list_page(false);
  HwGroupData& g = s_groups[group_idx];

  s_hw_list_screen = lv_obj_create(s_stage);
  lv_obj_set_size(s_hw_list_screen, ui_w(), ui_h());
  lv_obj_set_pos(s_hw_list_screen, 0, ui_h());
  lv_obj_set_style_bg_color(s_hw_list_screen, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_hw_list_screen, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_hw_list_screen, 0, 0);
  lv_obj_set_style_radius(s_hw_list_screen, 0, 0);
  lv_obj_set_style_pad_all(s_hw_list_screen, 0, 0);
  lv_obj_clear_flag(s_hw_list_screen, LV_OBJ_FLAG_SCROLLABLE);
  screensaver_attach_activity(s_hw_list_screen);

  make_page_header(s_hw_list_screen, u8"상세 과제", [](lv_event_t* e){ (void)e; close_homework_child_list_page(true); });

  lv_obj_t* list = lv_obj_create(s_hw_list_screen);
  lv_obj_set_size(list, 304, 194);
  lv_obj_align(list, LV_ALIGN_TOP_MID, 0, 46);
  lv_obj_set_style_bg_opa(list, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(list, 0, 0);
  lv_obj_set_style_pad_left(list, 0, 0);
  lv_obj_set_style_pad_right(list, 0, 0);
  lv_obj_set_style_pad_top(list, 2, 0);
  lv_obj_set_style_pad_bottom(list, 12, 0);
  lv_obj_set_style_pad_row(list, 8, 0);
  lv_obj_set_scroll_dir(list, LV_DIR_VER);
  lv_obj_set_scrollbar_mode(list, LV_SCROLLBAR_MODE_OFF);
  lv_obj_add_flag(list, LV_OBJ_FLAG_SCROLL_ELASTIC);
  lv_obj_add_flag(list, LV_OBJ_FLAG_SCROLL_MOMENTUM);
  lv_obj_set_style_anim_time(list, 180, 0);
  lv_obj_add_event_cb(list, list_scroll_activity_cb, LV_EVENT_SCROLL_BEGIN, NULL);
  lv_obj_add_event_cb(list, list_scroll_activity_cb, LV_EVENT_SCROLL_END, NULL);
  lv_obj_set_flex_flow(list, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(list, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_START);

  for (uint8_t i = 0; i < g.child_cnt; i++) {
    HwChildEntry& ce = g.children[i];
    lv_obj_t* row = lv_obj_create(list);
    lv_obj_set_width(row, 304);
    lv_obj_set_style_height(row, 84, 0);
    lv_obj_set_style_min_height(row, 84, 0);
    lv_obj_set_style_max_height(row, 84, 0);
    lv_obj_set_flex_grow(row, 0);
    lv_obj_set_style_radius(row, 16, 0);
    lv_obj_set_style_bg_color(row, lv_color_hex(ui_pal().surface_panel), 0);
    lv_obj_set_style_bg_opa(row, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(row, 0, 0);
    lv_obj_set_style_pad_left(row, 14, 0);
    lv_obj_set_style_pad_right(row, 14, 0);
    lv_obj_set_style_pad_top(row, 8, 0);
    lv_obj_set_style_pad_bottom(row, 8, 0);
    lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_add_flag(row, LV_OBJ_FLAG_CLICKABLE);

    const lv_coord_t text_x = 36;
    const lv_coord_t text_w = 240;
    bool checked = get_child_check_cached(ce.item_id);
    lv_obj_t* check_box = lv_btn_create(row);
    lv_obj_set_size(check_box, 24, 24);
    lv_obj_align(check_box, LV_ALIGN_LEFT_MID, 0, 0);
    lv_obj_set_style_radius(check_box, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_border_width(check_box, 2, 0);
    lv_obj_set_style_shadow_width(check_box, 0, 0);
    lv_obj_set_style_pad_all(check_box, 0, 0);
    lv_obj_clear_flag(check_box, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_t* check_mark = lv_label_create(check_box);
    lv_obj_set_style_text_font(check_mark, &lv_font_montserrat_14, 0);
    lv_obj_set_style_text_color(check_mark, lv_color_hex(0xFFFFFF), 0);
    lv_label_set_text(check_mark, LV_SYMBOL_OK);
    lv_obj_center(check_mark);
    apply_child_check_visual(check_box, check_mark, checked);
    if (ce.item_id[0]) {
      attach_child_check_toggle(check_box, ce.item_id, check_box, check_mark);
      attach_child_check_toggle(row, ce.item_id, check_box, check_mark);
    }

    lv_obj_t* r1 = lv_label_create(row);
    lv_obj_set_style_text_font(r1, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(r1, lv_color_hex(ui_pal().text), 0);
    lv_label_set_long_mode(r1, LV_LABEL_LONG_DOT);
    lv_obj_set_width(r1, text_w);
    lv_label_set_text(r1, ce.title[0] ? ce.title : u8"과제");
    lv_obj_align(r1, LV_ALIGN_TOP_LEFT, text_x, 0);
    lv_obj_add_flag(r1, LV_OBJ_FLAG_EVENT_BUBBLE);

    char page_count[64] = {0};
    if (ce.page[0] && ce.count > 0) snprintf(page_count, sizeof(page_count), "p.%s · %d%s", ce.page, ce.count, u8"문항");
    else if (ce.page[0]) snprintf(page_count, sizeof(page_count), "p.%s", ce.page);
    else if (ce.count > 0) snprintf(page_count, sizeof(page_count), "%d%s", ce.count, u8"문항");
    else snprintf(page_count, sizeof(page_count), "-");

    lv_obj_t* r2 = lv_label_create(row);
    lv_obj_set_style_text_font(r2, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(r2, lv_color_hex(ui_pal().text_sub), 0);
    lv_label_set_long_mode(r2, LV_LABEL_LONG_DOT);
    lv_obj_set_width(r2, text_w);
    lv_label_set_text(r2, page_count);
    lv_obj_align(r2, LV_ALIGN_TOP_LEFT, text_x, 21);
    lv_obj_add_flag(r2, LV_OBJ_FLAG_EVENT_BUBBLE);

    lv_obj_t* r3 = lv_label_create(row);
    lv_obj_set_style_text_font(r3, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(r3, lv_color_hex(ui_pal().text_sub), 0);
    lv_obj_set_style_text_opa(r3, LV_OPA_70, 0);
    lv_obj_set_style_text_align(r3, LV_TEXT_ALIGN_RIGHT, 0);
    lv_label_set_long_mode(r3, LV_LABEL_LONG_DOT);
    lv_obj_set_width(r3, text_w);
    lv_label_set_text(r3, ce.memo[0] ? ce.memo : "-");
    lv_obj_align(r3, LV_ALIGN_BOTTOM_LEFT, text_x, 0);
    lv_obj_add_flag(r3, LV_OBJ_FLAG_EVENT_BUBBLE);
  }

  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, s_hw_list_screen);
  lv_anim_set_values(&a, ui_h(), 0);
  lv_anim_set_time(&a, 200);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_y);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_out);
  lv_anim_start(&a);
}

static void close_homework_detail_page(void) {
  close_test_abort_confirm_popup();
  s_detail_timer_epoch++;
  close_homework_child_list_page(false);
  if (s_detail_timer) { lv_timer_del(s_detail_timer); s_detail_timer = nullptr; }
  if (s_hw_detail_screen && lv_obj_is_valid(s_hw_detail_screen)) {
    lv_obj_del(s_hw_detail_screen);
  }
  s_hw_detail_screen = nullptr;
  s_detail_clock_label = nullptr;
  s_detail_battery_label = nullptr;
  s_detail_battery_img = nullptr;
  s_detail_status_badge = nullptr;
  s_detail_status_lbl = nullptr;
  s_hw_detail_session_lbl = nullptr;
  s_hw_detail_total_lbl = nullptr;
  for (int i = 0; i < 10; i++) {
    s_hw_detail_session_slots[i] = nullptr;
    s_hw_detail_total_slots[i] = nullptr;
  }
  s_hw_detail_play_img = nullptr;
  s_hw_detail_play_btn = nullptr;
  s_detail_group_idx = -1;
  s_detail_cycle_running = false;
  s_detail_cycle_base_acc = 0;
  s_detail_local_run_start_tick = 0;
  s_detail_run_start_tick = 0;
  s_detail_cycle_frozen_sec = 0;
  s_detail_total_frozen_sec = 0;
  s_detail_cycle_baseline_sec = 0;
  s_detail_total_baseline_sec = 0;
  s_detail_last_phase_seen = -1;
  s_detail_manual_override_until_ms = 0;
  s_pause_hold = false;
}

// ===== 테스트 수행화면 (줄어드는 도넛 + 그룹명 + 남은시간) =====
static void close_test_perform_screen(void) {
  s_test_perform_epoch++;
  if (s_test_perform_timer) { lv_timer_del(s_test_perform_timer); s_test_perform_timer = nullptr; }
  if (s_test_perform_screen && lv_obj_is_valid(s_test_perform_screen)) {
    lv_obj_del(s_test_perform_screen);
  }
  s_test_perform_screen = nullptr;
  s_test_perform_arc = nullptr;
  s_test_perform_time_lbl = nullptr;
  s_test_time_digits[0] = s_test_time_digits[1] = s_test_time_digits[2] = nullptr;
  s_test_time_unit = nullptr;
  s_test_perform_group_idx = -1;
  s_test_perform_group_id[0] = '\0';
  s_test_perform_tlim_sec = 0;
  s_tp_cycle_baseline_sec = 0;
  s_tp_run_start_tick = 0;
  s_tp_running = false;
  s_tp_overtime = false;
  s_test_submit_hint = nullptr;
  // 시험 종료 알람은 전역(hw_global_timer_cb)에서 관리하므로 여기서 끄지 않는다.
  // (수행화면을 벗어나도 확인 전까지 알람/진동 유지)
}

static void close_test_end_popup(void) {
  if (s_test_end_popup && lv_obj_is_valid(s_test_end_popup)) lv_obj_del(s_test_end_popup);
  s_test_end_popup = nullptr;
}

static void apply_test_perform_overtime_visual(void) {
  s_tp_overtime = true;
  if (s_test_perform_arc && lv_obj_is_valid(s_test_perform_arc)) {
    lv_obj_set_style_arc_color(s_test_perform_arc, lv_color_hex(0xFF9F0A), LV_PART_MAIN);
    lv_obj_set_style_arc_color(s_test_perform_arc, lv_color_hex(0xFF9F0A), LV_PART_INDICATOR);
    lv_arc_set_angles(s_test_perform_arc, 0, 359);
  }
}

static void enter_test_overtime(const char* gid) {
  g_should_vibrate_test_end = false;
  M5.Power.setVibration(0);
  s_test_alarm_until_ms = 0;
  if (gid && gid[0]) {
    for (int i = 0; i < (int)(sizeof(s_test_end_track) / sizeof(s_test_end_track[0])); i++) {
      if (s_test_end_track[i].used && strcmp(s_test_end_track[i].gid, gid) == 0) {
        s_test_end_track[i].continued = true;
        break;
      }
    }
  }
  s_test_end_gid[0] = '\0';
  close_test_end_popup();
  if (s_test_perform_screen && lv_obj_is_valid(s_test_perform_screen) &&
      (!gid || !gid[0] || strcmp(s_test_perform_group_id, gid) == 0)) {
    apply_test_perform_overtime_visual();
  }
}

static void submit_test_group(const char* gid) {
  g_should_vibrate_test_end = false;
  M5.Power.setVibration(0);
  s_test_alarm_until_ms = 0;
  s_test_end_gid[0] = '\0';
  close_test_end_popup();
  if (gid && gid[0]) (void)fw_publish_group_transition(gid, 99);
  if (s_test_perform_screen && lv_obj_is_valid(s_test_perform_screen)) {
    close_test_perform_screen();
  }
}

// 제한시간이 모두 소진되면 표시. 제출을 고르거나, 계속하기/무입력으로 추가 시간에 들어간다.
static void show_test_end_popup(void) {
  extern const lv_font_t kakao_kr_16;
  if (s_test_end_popup && lv_obj_is_valid(s_test_end_popup)) return;

  s_test_alarm_until_ms = millis() + 15000;
  s_test_end_popup = lv_obj_create(lv_scr_act());
  lv_obj_set_size(s_test_end_popup, 288, 180);
  lv_obj_center(s_test_end_popup);
  lv_obj_set_style_bg_color(s_test_end_popup, lv_color_hex(ui_pal().surface_panel), 0);
  lv_obj_set_style_bg_opa(s_test_end_popup, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_test_end_popup, 1, 0);
  lv_obj_set_style_border_color(s_test_end_popup, lv_color_hex(ui_pal().border), 0);
  style_dialog_card(s_test_end_popup);
  lv_obj_set_style_pad_row(s_test_end_popup, 10, 0);
  lv_obj_clear_flag(s_test_end_popup, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(s_test_end_popup, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_test_end_popup, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* title = lv_label_create(s_test_end_popup);
  lv_obj_set_width(title, 252);
  lv_obj_set_style_text_font(title, &kakao_kr_16, 0);
  lv_obj_set_style_text_align(title, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_style_text_color(title, lv_color_hex(ui_pal().text), 0);
  lv_label_set_long_mode(title, LV_LABEL_LONG_WRAP);
  lv_label_set_text(title, u8"시간이 종료되었습니다");

  lv_obj_t* row = lv_obj_create(s_test_end_popup);
  lv_obj_set_width(row, lv_pct(100));
  lv_obj_set_height(row, 50);
  lv_obj_set_style_bg_opa(row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(row, 0, 0);
  lv_obj_set_style_pad_all(row, 0, 0);
  lv_obj_set_style_pad_column(row, 12, 0);
  lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);

  lv_obj_t* continue_btn = lv_btn_create(row);
  lv_obj_set_size(continue_btn, 124, 44);
  lv_obj_set_style_radius(continue_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(continue_btn, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(continue_btn, 0, 0);
  style_flat_button(continue_btn);
  lv_obj_t* continue_lbl = lv_label_create(continue_btn);
  lv_obj_set_style_text_font(continue_lbl, &kakao_kr_16, 0);
  lv_label_set_text(continue_lbl, u8"계속하기");
  lv_obj_center(continue_lbl);
  lv_obj_add_event_cb(continue_btn, [](lv_event_t* e) {
    (void)e;
    char gid[40];
    strncpy(gid, s_test_end_gid, sizeof(gid) - 1);
    gid[sizeof(gid) - 1] = '\0';
    enter_test_overtime(gid);
  }, LV_EVENT_CLICKED, NULL);

  lv_obj_t* submit_btn = lv_btn_create(row);
  lv_obj_set_size(submit_btn, 124, 44);
  style_pill_confirm(submit_btn);
  lv_obj_t* submit_lbl = lv_label_create(submit_btn);
  lv_obj_set_style_text_font(submit_lbl, &kakao_kr_16, 0);
  lv_label_set_text(submit_lbl, u8"제출");
  lv_obj_center(submit_lbl);
  lv_obj_add_event_cb(submit_btn, [](lv_event_t* e) {
    (void)e;
    char gid[40];
    strncpy(gid, s_test_end_gid, sizeof(gid) - 1);
    gid[sizeof(gid) - 1] = '\0';
    submit_test_group(gid);
  }, LV_EVENT_CLICKED, NULL);

  screensaver_attach_activity(s_test_end_popup);
}

// 그룹 id로 추적 슬롯을 찾거나 새로 만든다(없으면 빈 슬롯 사용).
static TestEndTrack* test_end_track_get(const char* gid) {
  int free_idx = -1;
  for (int i = 0; i < (int)(sizeof(s_test_end_track) / sizeof(s_test_end_track[0])); i++) {
    if (s_test_end_track[i].used) {
      if (strcmp(s_test_end_track[i].gid, gid) == 0) return &s_test_end_track[i];
    } else if (free_idx < 0) {
      free_idx = i;
    }
  }
  if (free_idx < 0) return nullptr;
  TestEndTrack* t = &s_test_end_track[free_idx];
  t->used = true;
  strncpy(t->gid, gid, sizeof(t->gid) - 1);
  t->gid[sizeof(t->gid) - 1] = '\0';
  t->peak_cycle = 0;
  t->alarmed = false;
  t->continued = false;
  return t;
}

// 화면과 무관하게 "테스트 그룹의 제한시간 소진"을 감지해 시험 종료 알람을 띄운다.
//
// 핵심: 실사용에서는 학습앱이 제한시간 정각에 서버측에서 먼저 제출(phase→3)하고
// M5는 이를 따라간다. 따라서 phase==2 만 보면 외부 제출에 매번 밀린다.
// 대신 진행 중(phase 2) 동안 로컬 카운트다운의 최대치(peak)를 그룹별로 기억해 두고,
//  (a) 진행 중 peak가 제한시간에 도달했거나,
//  (b) 외부에서 막 제출(phase>=3)됐는데 peak가 제한시간 근처였으면 → "시간초과"로 보고 발화.
// (b)에서는 이미 제출됐으므로 확인은 알람만 끈다(중복 제출 방지).
static void test_end_global_check(void) {
  if (!s_groups || s_group_cnt == 0) return;
  uint32_t tick = lv_tick_get();
  const int GRACE = 3;  // 외부 제출과 로컬 시계의 미세한 차이를 흡수

  // 알람이 이미 떠 있는 경우: 팝업이 사라졌는데 진동 플래그가 남아있으면 복구
  if (s_test_end_gid[0]) {
    if (s_test_alarm_until_ms && (int32_t)(millis() - s_test_alarm_until_ms) >= 0) {
      char gid[40];
      strncpy(gid, s_test_end_gid, sizeof(gid) - 1);
      gid[sizeof(gid) - 1] = '\0';
      enter_test_overtime(gid);
      return;
    }
    if (!s_test_end_popup || !lv_obj_is_valid(s_test_end_popup)) {
      if (g_should_vibrate_test_end) {
        show_test_end_popup();
      } else {
        s_test_end_gid[0] = '\0';
      }
    }
    return;  // 알람 진행 중에는 새 발화 검사 생략
  }

  // 0) 사라진 그룹의 추적 슬롯 회수
  for (int k = 0; k < (int)(sizeof(s_test_end_track) / sizeof(s_test_end_track[0])); k++) {
    if (!s_test_end_track[k].used) continue;
    bool found = false;
    for (uint8_t i = 0; i < s_group_cnt; i++) {
      if (strcmp(s_groups[i].group_id, s_test_end_track[k].gid) == 0) { found = true; break; }
    }
    if (!found) s_test_end_track[k].used = false;
  }

  // 1) 추적 갱신: 진행 중 테스트의 peak 기록, 새 세션이면 무장 재설정
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    HwGroupData& g = s_groups[i];
    int tlim = (g.time_limit_minutes > 0) ? ((int)g.time_limit_minutes * 60) : 0;
    if (!hw_is_test_group(g) || tlim <= 0) continue;
    TestEndTrack* t = test_end_track_get(g.group_id);
    if (!t) continue;
    if (g.phase <= 1) {
      // 대기 단계로 (재)진입 = 새 수행 세션 → 무장 재설정
      t->peak_cycle = 0;
      t->alarmed = false;
      t->continued = false;
    } else if (hw_server_running_group(g)) {
      int live_cycle = (int)g.cycle_elapsed + hw_live_segment_sec(g, tick);
      if (live_cycle > t->peak_cycle) t->peak_cycle = live_cycle;
    }
  }

  // 2) 발화 판정
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    HwGroupData& g = s_groups[i];
    int tlim = (g.time_limit_minutes > 0) ? ((int)g.time_limit_minutes * 60) : 0;
    if (!hw_is_test_group(g) || tlim <= 0) continue;
    TestEndTrack* t = test_end_track_get(g.group_id);
    if (!t || t->alarmed) continue;

    bool running = hw_server_running_group(g);
    int live_cycle = running ? ((int)g.cycle_elapsed + hw_live_segment_sec(g, tick)) : t->peak_cycle;

    if (t->continued) continue;
    bool reached_running = running && (live_cycle >= tlim);
    bool submitted_timeout = (g.phase >= 3) && (t->peak_cycle >= tlim - GRACE) && (t->peak_cycle > 0);
    if (!reached_running && !submitted_timeout) continue;

    t->alarmed = true;
    if (g.phase >= 3) {
      show_snackbar_notice(u8"제출되었습니다");
      break;
    }
    s_test_end_already_submitted = false;
    strncpy(s_test_end_gid, g.group_id, sizeof(s_test_end_gid) - 1);
    s_test_end_gid[sizeof(s_test_end_gid) - 1] = '\0';
    g_should_vibrate_test_end = true;
    show_test_end_popup();
    break;
  }
}

static const uint32_t kTestGreen = 0x33A373;
static const uint32_t kTestOrange = 0xFF9F0A;

static void paint_test_minutes(int totalSec, bool overtime) {
  int sec = totalSec < 0 ? 0 : totalSec;
  int mins = (sec == 0) ? 0 : (sec + 59) / 60;
  if (mins > 999) mins = 999;
  char txt[4];
  snprintf(txt, sizeof(txt), "%3d", mins);
  const uint32_t color = overtime ? kTestOrange : kTestGreen;
  for (int i = 0; i < 3; i++) {
    if (!s_test_time_digits[i] || !lv_obj_is_valid(s_test_time_digits[i])) continue;
    if (txt[i] == ' ') lv_label_set_text(s_test_time_digits[i], "");
    else {
      char one[2] = { txt[i], '\0' };
      lv_label_set_text(s_test_time_digits[i], one);
    }
    lv_obj_set_style_text_color(s_test_time_digits[i], lv_color_hex(color), 0);
  }
  if (s_test_time_unit && lv_obj_is_valid(s_test_time_unit)) {
    lv_obj_set_style_text_color(s_test_time_unit, lv_color_hex(color), 0);
  }
  if (s_test_submit_hint && lv_obj_is_valid(s_test_submit_hint)) {
    lv_obj_set_style_text_color(s_test_submit_hint, lv_color_hex(overtime ? kTestOrange : kTestGreen), 0);
  }
}

static void test_perform_timer_cb(lv_timer_t* timer) {
  uint32_t epoch = (uint32_t)(uintptr_t)timer->user_data;
  if (epoch != s_test_perform_epoch) { lv_timer_del(timer); return; }
  // 목록 갱신으로 인덱스가 바뀔 수 있으므로 group_id로 매번 재해석
  int idx = -1;
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    if (strcmp(s_groups[i].group_id, s_test_perform_group_id) == 0) { idx = (int)i; break; }
  }
  if (idx < 0) { close_test_perform_screen(); return; }       // 그룹이 사라짐 → 종료
  s_test_perform_group_idx = idx;
  HwGroupData& g = s_groups[idx];
  if (g.phase >= 3) { close_test_perform_screen(); return; }  // 제출/확인 단계로 진입 → 종료
  if (!s_test_perform_arc || !lv_obj_is_valid(s_test_perform_arc)) return;
  for (int k = 0; k < (int)(sizeof(s_test_end_track) / sizeof(s_test_end_track[0])); k++) {
    if (s_test_end_track[k].used && s_test_end_track[k].continued &&
        strcmp(s_test_end_track[k].gid, s_test_perform_group_id) == 0) {
      s_tp_overtime = true;
      break;
    }
  }

  // 상세 페이지와 동일한 사이클 계산: 로컬 워치 + 서버값과 전진 동기화
  bool running = hw_server_running_group(g);
  uint32_t tick = lv_tick_get();
  if (!s_tp_running && running) s_tp_run_start_tick = tick;
  int segment = (running) ? (int)((tick - s_tp_run_start_tick) / 1000) : 0;
  if (segment < 0) segment = 0;
  s_tp_running = running;

  int cycle = s_tp_cycle_baseline_sec + segment;
  if (cycle < 0) cycle = 0;
  int server_cycle = (int)g.cycle_elapsed;
  if (server_cycle > cycle) {
    s_tp_cycle_baseline_sec += (server_cycle - cycle);
    cycle = server_cycle;
  }

  int tlim = s_test_perform_tlim_sec;
  int remaining = tlim - cycle;
  if (remaining < 0) remaining = 0;
  int extra = cycle - tlim;
  if (extra < 0) extra = 0;

  if (s_tp_overtime) {
    lv_obj_set_style_arc_color(s_test_perform_arc, lv_color_hex(kTestOrange), LV_PART_MAIN);
    lv_obj_set_style_arc_color(s_test_perform_arc, lv_color_hex(kTestOrange), LV_PART_INDICATOR);
    lv_arc_set_angles(s_test_perform_arc, 0, 359);
    paint_test_minutes(extra, true);
  } else {
    int angle = (tlim > 0) ? (int)((int64_t)remaining * 360 / tlim) : 0;
    if (angle < 0) angle = 0; if (angle > 360) angle = 360;
    lv_arc_set_angles(s_test_perform_arc, 0, angle);
    paint_test_minutes(remaining, false);
  }

  if (!s_tp_overtime && tlim > 0 && cycle >= tlim && !s_test_end_gid[0]) {
    TestEndTrack* t = test_end_track_get(s_test_perform_group_id);
    if (t && !t->alarmed && !t->continued) {
      t->alarmed = true;
      if (cycle > t->peak_cycle) t->peak_cycle = cycle;
      strncpy(s_test_end_gid, s_test_perform_group_id, sizeof(s_test_end_gid) - 1);
      s_test_end_gid[sizeof(s_test_end_gid) - 1] = '\0';
      g_should_vibrate_test_end = true;
      show_test_end_popup();
    }
  }

  // 제한시간 종료 감지/알람은 전역 타이머(hw_global_timer_cb)에서 처리한다.
  // 수행화면 타이머는 도넛/남은시간 표시만 담당.
}

static void show_test_perform_screen(int group_idx) {
  extern const lv_font_t kakao_kr_16;
  if (group_idx < 0 || group_idx >= s_group_cnt) {
    Serial.printf("[TEST] perform abort: bad idx=%d cnt=%d\n", group_idx, s_group_cnt);
    return;
  }
  if (!s_stage || !lv_obj_is_valid(s_stage)) {
    Serial.println("[TEST] perform abort: stage invalid");
    return;
  }
  Serial.printf("[TEST] perform open idx=%d phase=%d tlim=%d\n",
                group_idx, (int)s_groups[group_idx].phase, (int)s_groups[group_idx].time_limit_minutes);

  close_homework_detail_page();
  close_test_perform_screen();
  s_test_perform_group_idx = group_idx;
  HwGroupData& g = s_groups[group_idx];
  strncpy(s_test_perform_group_id, g.group_id, sizeof(s_test_perform_group_id) - 1);
  s_test_perform_group_id[sizeof(s_test_perform_group_id) - 1] = '\0';
  s_test_perform_tlim_sec = (g.time_limit_minutes > 0) ? ((int)g.time_limit_minutes * 60) : 0;
  int seed_cycle = g.cycle_elapsed;
  if (seed_cycle < 0) seed_cycle = 0;
  s_tp_cycle_baseline_sec = seed_cycle;
  s_tp_run_start_tick = lv_tick_get();
  s_tp_running = hw_server_running_group(g);

  s_test_perform_screen = lv_obj_create(s_stage);
  lv_obj_set_size(s_test_perform_screen, ui_col_w(), ui_is_round() ? 240 : ui_h());
  if (ui_is_round()) lv_obj_align(s_test_perform_screen, LV_ALIGN_CENTER, 0, 0);
  else lv_obj_set_pos(s_test_perform_screen, 0, 0);
  lv_obj_set_style_bg_color(s_test_perform_screen, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_test_perform_screen, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_test_perform_screen, 0, 0);
  lv_obj_set_style_radius(s_test_perform_screen, 0, 0);
  lv_obj_set_style_pad_all(s_test_perform_screen, 0, 0);
  lv_obj_clear_flag(s_test_perform_screen, LV_OBJ_FLAG_SCROLLABLE);
  screensaver_attach_activity(s_test_perform_screen);

  // 뒤로가기(중단 확인) 버튼
  lv_obj_t* back_btn = lv_btn_create(s_test_perform_screen);
  style_back_button(back_btn);
  place_back_button(back_btn);
  lv_obj_add_event_cb(back_btn, [](lv_event_t* e){
    (void)e;
    // 수행 중이면 중단 확인 팝업(상세와 동일 흐름), 아니면 그냥 닫기
    if (s_test_perform_group_idx >= 0 && s_test_perform_group_idx < s_group_cnt &&
        hw_server_running_group(s_groups[s_test_perform_group_idx])) {
      s_detail_group_idx = s_test_perform_group_idx;  // 중단 팝업이 참조
      show_test_abort_confirm_popup();
      return;
    }
    close_test_perform_screen();
  }, LV_EVENT_CLICKED, NULL);

  // 큰 초록 도넛 (남은 시간 비율만큼 채움 → 줄어듦)
  lv_obj_t* arc = lv_arc_create(s_test_perform_screen);
  lv_obj_set_size(arc, 188, 188);
  lv_obj_align(arc, LV_ALIGN_CENTER, 0, 6);
  lv_obj_clear_flag(arc, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_clear_flag(arc, LV_OBJ_FLAG_SCROLLABLE);
  lv_arc_set_rotation(arc, 270);
  lv_arc_set_bg_angles(arc, 0, 360);
  lv_obj_set_style_arc_width(arc, 14, LV_PART_MAIN);
  lv_obj_set_style_arc_color(arc, lv_color_hex(ui_pal().surface_field), LV_PART_MAIN);
  lv_obj_set_style_arc_rounded(arc, false, LV_PART_MAIN);
  lv_obj_set_style_arc_width(arc, 14, LV_PART_INDICATOR);
  lv_obj_set_style_arc_color(arc, lv_color_hex(0x33A373), LV_PART_INDICATOR);
  // 끝을 둥글게 처리하면 12시 기준에서 살짝 넘어가 보이므로 각진(반경 방향) 처리
  lv_obj_set_style_arc_rounded(arc, false, LV_PART_INDICATOR);
  lv_obj_set_style_bg_opa(arc, LV_OPA_TRANSP, LV_PART_KNOB);
  lv_obj_set_style_pad_all(arc, 0, LV_PART_KNOB);
  lv_arc_set_angles(arc, 0, 360);
  s_test_perform_arc = arc;

  // 원 안쪽을 누르면 초록/주황 상태 모두 제출한다.
  lv_obj_t* hit = lv_btn_create(s_test_perform_screen);
  lv_obj_set_size(hit, 148, 148);
  lv_obj_align(hit, LV_ALIGN_CENTER, 0, 6);
  lv_obj_set_style_radius(hit, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_opa(hit, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(hit, 0, 0);
  style_flat_button(hit);
  lv_obj_add_event_cb(hit, [](lv_event_t* e) {
    (void)e;
    if (s_test_end_popup && lv_obj_is_valid(s_test_end_popup)) return;
    submit_test_group(s_test_perform_group_id);
  }, LV_EVENT_CLICKED, NULL);

  const char* title = g.group_title[0] ? g.group_title : (g.book_name[0] ? g.book_name : u8"테스트");
  lv_obj_t* name_lbl = lv_label_create(hit);
  lv_obj_set_style_text_font(name_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(name_lbl, lv_color_hex(ui_pal().text_sub), 0);
  lv_obj_set_style_text_align(name_lbl, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_width(name_lbl, 130);
  lv_label_set_long_mode(name_lbl, LV_LABEL_LONG_DOT);
  lv_label_set_text(name_lbl, title);
  lv_obj_align(name_lbl, LV_ALIGN_CENTER, 0, -28);
  lv_obj_clear_flag(name_lbl, LV_OBJ_FLAG_CLICKABLE);

  lv_obj_t* time_row = lv_obj_create(hit);
  lv_obj_set_size(time_row, 132, 36);
  lv_obj_align(time_row, LV_ALIGN_CENTER, 0, -2);
  lv_obj_set_style_bg_opa(time_row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(time_row, 0, 0);
  lv_obj_set_style_pad_all(time_row, 0, 0);
  lv_obj_set_style_pad_column(time_row, 0, 0);
  lv_obj_clear_flag(time_row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(time_row, LV_OBJ_FLAG_CLICKABLE);
  lv_obj_set_flex_flow(time_row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(time_row, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  s_test_perform_time_lbl = time_row;
  for (int i = 0; i < 3; i++) {
    lv_obj_t* digit = lv_label_create(time_row);
    lv_obj_set_width(digit, 22);
    lv_obj_set_style_text_font(digit, &lv_font_montserrat_28, 0);
    lv_obj_set_style_text_color(digit, lv_color_hex(kTestGreen), 0);
    lv_obj_set_style_text_align(digit, LV_TEXT_ALIGN_CENTER, 0);
    lv_label_set_text(digit, "");
    lv_obj_clear_flag(digit, LV_OBJ_FLAG_CLICKABLE);
    s_test_time_digits[i] = digit;
  }
  s_test_time_unit = lv_label_create(time_row);
  lv_obj_set_style_text_font(s_test_time_unit, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_test_time_unit, lv_color_hex(kTestGreen), 0);
  lv_label_set_text(s_test_time_unit, u8"분");
  lv_obj_set_style_pad_left(s_test_time_unit, 2, 0);
  lv_obj_clear_flag(s_test_time_unit, LV_OBJ_FLAG_CLICKABLE);

  s_test_submit_hint = lv_label_create(hit);
  lv_obj_set_style_text_font(s_test_submit_hint, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_test_submit_hint, lv_color_hex(kTestGreen), 0);
  lv_label_set_text(s_test_submit_hint, u8"제출");
  lv_obj_align(s_test_submit_hint, LV_ALIGN_CENTER, 0, 28);
  lv_obj_clear_flag(s_test_submit_hint, LV_OBJ_FLAG_CLICKABLE);
  for (int k = 0; k < (int)(sizeof(s_test_end_track) / sizeof(s_test_end_track[0])); k++) {
    if (s_test_end_track[k].used && s_test_end_track[k].continued &&
        strcmp(s_test_end_track[k].gid, g.group_id) == 0) {
      s_tp_overtime = true;
      break;
    }
  }

  s_test_perform_epoch++;
  s_test_perform_timer = lv_timer_create(test_perform_timer_cb, 250, (void*)(uintptr_t)s_test_perform_epoch);
  lv_timer_set_repeat_count(s_test_perform_timer, -1);
  test_perform_timer_cb(s_test_perform_timer);
}

static void show_homework_detail_page(int group_idx) {
  extern const lv_font_t kakao_kr_16;
  if (group_idx < 0 || group_idx >= s_group_cnt) return;
  if (!s_stage || !lv_obj_is_valid(s_stage)) return;

  close_homework_detail_page();
  s_detail_group_idx = group_idx;
  HwGroupData& g = s_groups[group_idx];
  s_detail_playing = hw_server_running_group(g);
  s_detail_cycle_running = s_detail_playing;
  s_detail_cycle_base_acc = (int)(g.accumulated - g.cycle_elapsed);
  uint32_t now_tick = lv_tick_get();
  s_detail_local_run_start_tick = now_tick;
  s_detail_run_start_tick = now_tick;
  int32_t seed_cycle = g.cycle_elapsed;
  if (seed_cycle < 0) seed_cycle = 0;
  int32_t seed_total = (int)g.accumulated + hw_live_segment_sec(g, now_tick);
  if (seed_total < 0) seed_total = 0;
  s_detail_cycle_frozen_sec = seed_cycle;
  s_detail_total_frozen_sec = seed_total;
  s_detail_cycle_baseline_sec = seed_cycle;
  s_detail_total_baseline_sec = seed_total;
  s_detail_last_phase_seen = g.phase;
  s_detail_manual_override_until_ms = 0;
  s_pause_hold = false;

  s_hw_detail_screen = lv_obj_create(s_stage);
  lv_obj_set_size(s_hw_detail_screen, ui_w(), ui_h());
  lv_obj_set_pos(s_hw_detail_screen, 0, 0);
  if (ui_is_round()) {
    lv_obj_set_style_pad_top(s_hw_detail_screen, ui_pad(), 0);
    lv_obj_set_style_pad_bottom(s_hw_detail_screen, ui_pad() / 2, 0);
  }
  lv_obj_set_style_bg_color(s_hw_detail_screen, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(s_hw_detail_screen, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(s_hw_detail_screen, 0, 0);
  lv_obj_set_style_radius(s_hw_detail_screen, 0, 0);
  lv_obj_set_style_pad_all(s_hw_detail_screen, 0, 0);
  lv_obj_set_scrollbar_mode(s_hw_detail_screen, LV_SCROLLBAR_MODE_OFF);
  lv_obj_clear_flag(s_hw_detail_screen, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_set_style_pad_row(s_hw_detail_screen, 0, 0);
  lv_obj_set_flex_flow(s_hw_detail_screen, LV_FLEX_FLOW_COLUMN);
  lv_obj_set_flex_align(s_hw_detail_screen, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  screensaver_attach_activity(s_hw_detail_screen);

  lv_obj_t* detail_bar = lv_obj_create(s_hw_detail_screen);
  lv_obj_set_size(detail_bar, ui_col_w(), kPageHeaderH);
  if (ui_is_round()) lv_obj_align(detail_bar, LV_ALIGN_TOP_MID, 0, ui_pad() / 3);
  else lv_obj_set_pos(detail_bar, 0, 0);
  lv_obj_add_flag(detail_bar, LV_OBJ_FLAG_FLOATING);
  lv_obj_set_style_bg_color(detail_bar, lv_color_hex(ui_pal().surface_base), 0);
  lv_obj_set_style_bg_opa(detail_bar, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(detail_bar, 0, 0);
  lv_obj_set_style_radius(detail_bar, 0, 0);
  lv_obj_set_style_pad_all(detail_bar, 0, 0);
  lv_obj_clear_flag(detail_bar, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_t* detail_badge = lv_obj_create(detail_bar);
  lv_obj_set_height(detail_badge, 24);
  lv_obj_set_width(detail_badge, LV_SIZE_CONTENT);
  lv_obj_set_style_radius(detail_badge, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(detail_badge, lv_color_hex(ui_pal().surface_field), 0);
  lv_obj_set_style_border_width(detail_badge, 0, 0);
  lv_obj_set_style_shadow_width(detail_badge, 0, 0);
  lv_obj_set_style_pad_hor(detail_badge, 10, 0);
  lv_obj_set_style_pad_ver(detail_badge, 0, 0);
  lv_obj_clear_flag(detail_badge, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_align(detail_badge, LV_ALIGN_LEFT_MID, 12, 0);
  s_detail_status_badge = detail_badge;
  s_detail_status_lbl = lv_label_create(detail_badge);
  lv_obj_set_style_text_font(s_detail_status_lbl, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_detail_status_lbl, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(s_detail_status_lbl, u8"휴식중");
  lv_obj_center(s_detail_status_lbl);
  update_study_badge();
  s_detail_clock_label = lv_label_create(detail_bar);
  lv_obj_set_style_text_font(s_detail_clock_label, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_detail_clock_label, lv_color_hex(ui_pal().text), 0);
  lv_label_set_text(s_detail_clock_label, "--:--");
  lv_obj_align(s_detail_clock_label, LV_ALIGN_CENTER, 0, 0);
  s_detail_battery_label = lv_label_create(detail_bar);
  lv_obj_set_style_text_font(s_detail_battery_label, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(s_detail_battery_label, lv_color_hex(ui_pal().text_sub), 0);
  lv_label_set_text(s_detail_battery_label, "");
  lv_obj_align(s_detail_battery_label, LV_ALIGN_RIGHT_MID, -45, 0);
  s_detail_battery_img = battery_glyph_create(detail_bar, ui_pal().text_sub);
  lv_obj_align(s_detail_battery_img, LV_ALIGN_RIGHT_MID, -12, 0);
  hub_clock_timer_cb(nullptr);

  // -- 뒤로가기 헤더 (36px) --
  lv_obj_t* header = lv_obj_create(s_hw_detail_screen);
  lv_obj_set_size(header, ui_col_w(), kPageHeaderH);
  lv_obj_set_style_bg_opa(header, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(header, 0, 0);
  lv_obj_set_style_pad_all(header, 0, 0);
  lv_obj_clear_flag(header, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(header, LV_OBJ_FLAG_CLICKABLE);

  // 이 화면만 뒤로가기를 바탕 없는 꺾쇠로 쓰고, 공부중 배지 바로 아래(교재명 줄 왼쪽)에 둔다.
  // 누르는 동안에만 회색 원이 보인다. 꺾쇠 왼쪽 끝이 배지 왼쪽 끝(x 12)과 거의 맞는다.
  lv_obj_t* back_btn = lv_btn_create(s_hw_detail_screen);
  style_back_button(back_btn);
  lv_obj_set_style_bg_opa(back_btn, LV_OPA_TRANSP, 0);
  lv_obj_set_style_bg_color(back_btn, lv_color_hex(ui_pal().surface_field), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(back_btn, LV_OPA_COVER, LV_STATE_PRESSED);
  lv_obj_add_flag(back_btn, LV_OBJ_FLAG_FLOATING);
  lv_obj_set_pos(back_btn, 0, kPageHeaderH);
  lv_obj_add_event_cb(back_btn, [](lv_event_t* e){
    (void)e;
    if (s_detail_group_idx >= 0 && s_detail_group_idx < s_group_cnt) {
      HwGroupData& gg = s_groups[s_detail_group_idx];
      if (detail_test_effective_running(gg)) {
        show_test_abort_confirm_popup();
        return;
      }
    }
    close_homework_detail_page();
  }, LV_EVENT_CLICKED, NULL);

  // -- 1열: 교재명+과정 (가운데, 큰 글자) --
  lv_obj_t* row1 = lv_label_create(s_hw_detail_screen);
  lv_obj_set_style_text_font(row1, &kakao_kr_24, 0);
  lv_obj_set_style_text_color(row1, lv_color_hex(ui_pal().text), 0);
  lv_obj_set_style_text_align(row1, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_width(row1, 240);
  lv_label_set_long_mode(row1, LV_LABEL_LONG_DOT);
  lv_label_set_text(row1, hw_should_treat_as_test(g) ? u8"테스트" : g.book_name);
  lv_obj_set_style_pad_top(row1, 10, 0);
  // 뒤로가기(y=40, 36px) 중심과 교재명 중심을 맞춘다. 레이아웃은 그대로라
  // 시간·버튼 Y는 변하지 않고, 아래 두 줄만 같은 만큼 내려간다.
  const lv_coord_t title_drop = 10;
  lv_obj_set_style_translate_y(row1, 0, 0);
  // 뒤로가기 꺾쇠(36px 상자의 가운데)를 교재명 글자 줄의 가운데 높이에 맞춘다.
  lv_obj_update_layout(s_hw_detail_screen);
  lv_obj_set_pos(back_btn, 0,
                 lv_obj_get_y(row1) + 10 + lv_font_get_line_height(&kakao_kr_24) / 2 - 18);

  // -- 2열: 그룹 과제명 (가운데) --
  lv_obj_t* row2 = lv_label_create(s_hw_detail_screen);
  lv_obj_set_style_text_font(row2, &kakao_kr_16, 0);
  lv_obj_set_style_text_color(row2, lv_color_hex(ui_pal().text_sub), 0);
  lv_obj_set_style_text_align(row2, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_set_width(row2, 312);
  lv_label_set_long_mode(row2, LV_LABEL_LONG_DOT);
  lv_label_set_text(row2, g.group_title);
  lv_obj_set_style_pad_top(row2, 4, 0);
  lv_obj_set_style_translate_y(row2, title_drop, 0);

  // -- 3열: 페이지 (가운데) --
  if (g.page_summary[0]) {
    char pg_buf[80];
    snprintf(pg_buf, sizeof(pg_buf), "p.%s", g.page_summary);
    lv_obj_t* row3 = lv_label_create(s_hw_detail_screen);
    lv_obj_set_style_text_font(row3, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(row3, lv_color_hex(ui_pal().text_sub), 0);
    lv_obj_set_style_text_align(row3, LV_TEXT_ALIGN_CENTER, 0);
    lv_obj_set_width(row3, 300);
    lv_label_set_text(row3, pg_buf);
    lv_obj_set_style_pad_top(row3, 2, 0);
    lv_obj_set_style_translate_y(row3, title_drop, 0);
  }

  // -- 4열: 현재 진행시간 / 총 진행시간 --
  // Layout strategy:
  //   - Outer "time_row" is sized to fully contain the 22px glyph slots
  //     plus top/bottom spacing so the next flex sibling (btn_row) starts
  //     *below* the digits. This removes the visual clipping where the
  //     button row used to overlap the bottom of the time digits.
  //   - "time_row" spans the full parent width (320) so session and total
  //     blocks can be placed with symmetric left/right margins measured
  //     from the screen edges.
  //   - Each digit lives in its own fixed-width slot (monospaced) so
  //     digit-width variation in kakao_kr_16 (e.g. "1" vs "5") cannot
  //     shift neighboring characters. Session block aligns each digit to
  //     the left edge of its slot; total block to the right edge.
  // time_row band is 33px; slots sit at y=16 so they hang 5px past the
  // band (overflow is visible). The btn_row below uses a pad_top of 1
  // and has bg_opa=TRANSP, so the overflow region is empty and the
  // digits cannot be clipped. The absolute Y of the circular buttons is
  // unchanged (flex: time_row_h + btn_row.pad_top = 33 + 1 = 34).
  const lv_coord_t time_row_h = 33;
  const lv_coord_t time_row_top_pad = 16;   // was 11; +5 extra drop (visual only)
  // Horizontal offsets. Session keeps its left edge at 15.
  // Total is pulled an additional 5px to the right (negative inset so it
  // extends past the right edge in absolute terms, which keeps the
  // rendered digits flush with the screen's right margin).
  // 보이는 숫자(블록 100 중 앞 78px)의 양 끝이 화면 가장자리에서 24px씩 떨어지게 한다.
  // 아래 캡슐 버튼(바깥 끝 18px)의 둥근 끝보다 조금 안쪽이라 눈으로 볼 때 같은 선에 놓인다.
  const lv_coord_t side_margin_left = 24;
  const lv_coord_t side_margin_right = 2;   // 오른쪽 블록: 320 - 2 - 100 = 218, 숫자 끝 296
  lv_obj_t* time_row = lv_obj_create(s_hw_detail_screen);
  lv_obj_set_size(time_row, ui_col_w(), time_row_h);
  lv_obj_set_style_bg_opa(time_row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(time_row, 0, 0);
  lv_obj_set_style_shadow_width(time_row, 0, 0);
  lv_obj_set_style_outline_width(time_row, 0, 0);
  lv_obj_set_style_radius(time_row, 0, 0);
  lv_obj_set_style_pad_all(time_row, 0, 0);
  lv_obj_clear_flag(time_row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_add_flag(time_row, LV_OBJ_FLAG_OVERFLOW_VISIBLE);
  // 아래 버튼을 화면 밑으로 내린 만큼 시간 줄도 같이 내린다(보이는 위치만).
  lv_obj_set_style_translate_y(time_row, 12, 0);

  auto clear_container_visuals = [](lv_obj_t* c) {
    lv_obj_set_style_bg_opa(c, LV_OPA_TRANSP, 0);
    lv_obj_set_style_bg_opa(c, LV_OPA_TRANSP, LV_STATE_FOCUSED);
    lv_obj_set_style_bg_opa(c, LV_OPA_TRANSP, LV_STATE_PRESSED);
    lv_obj_set_style_border_width(c, 0, 0);
    lv_obj_set_style_border_width(c, 0, LV_STATE_FOCUSED);
    lv_obj_set_style_shadow_width(c, 0, 0);
    lv_obj_set_style_shadow_spread(c, 0, 0);
    lv_obj_set_style_shadow_opa(c, LV_OPA_TRANSP, 0);
    lv_obj_set_style_outline_width(c, 0, 0);
    lv_obj_set_style_outline_opa(c, LV_OPA_TRANSP, 0);
    lv_obj_set_style_radius(c, 0, 0);
    lv_obj_set_style_pad_all(c, 0, 0);
    lv_obj_clear_flag(c, LV_OBJ_FLAG_SCROLLABLE);
  };

  // Monospaced time block:
  //   layout HH:MM:SS inside a fixed container using per-glyph slots.
  //   digit_w/colon_w are chosen to match kakao_kr_16 advance metrics so
  //   the block looks natural while keeping columns identical.
  const lv_coord_t digit_w = 11;
  const lv_coord_t colon_w = 6;
  const lv_coord_t slot_h = 22;
  // Width: 8 digits + 2 colons (HH:MM:SS form)
  const lv_coord_t block_w = digit_w * 8 + colon_w * 2; // 100
  // Character layout offsets inside the block (HH : MM : SS).
  const lv_coord_t slot_offsets[10] = {
    0,
    digit_w,
    digit_w * 2,
    digit_w * 2 + colon_w,
    digit_w * 3 + colon_w,
    digit_w * 4 + colon_w,
    digit_w * 4 + colon_w * 2,
    digit_w * 5 + colon_w * 2,
    digit_w * 6 + colon_w * 2,
    digit_w * 7 + colon_w * 2
  };

  auto make_time_block = [&](lv_obj_t* parent, uint32_t color_hex,
                             lv_coord_t x_left, lv_text_align_t slot_align,
                             lv_obj_t** out_slots) {
    lv_obj_t* block = lv_obj_create(parent);
    lv_obj_set_size(block, block_w, slot_h);
    lv_obj_set_pos(block, x_left, time_row_top_pad);
    clear_container_visuals(block);
    for (int i = 0; i < 10; i++) {
      lv_obj_t* ch = lv_label_create(block);
      lv_obj_set_style_text_font(ch, &kakao_kr_16, 0);
      lv_obj_set_style_text_color(ch, lv_color_hex(color_hex), 0);
      lv_obj_set_style_bg_opa(ch, LV_OPA_TRANSP, 0);
      lv_obj_set_style_pad_all(ch, 0, 0);
      lv_obj_set_style_border_width(ch, 0, 0);
      lv_obj_set_style_shadow_width(ch, 0, 0);
      bool is_colon = (i == 2 || i == 5);
      lv_coord_t w = is_colon ? colon_w : digit_w;
      lv_obj_set_size(ch, w, slot_h);
      lv_label_set_long_mode(ch, LV_LABEL_LONG_CLIP);
      // Colons stay centered so they sit visually between paired digits;
      // digit slots follow the caller-specified alignment (session → LEFT,
      // total → RIGHT) so the whole block hugs its respective screen edge.
      lv_obj_set_style_text_align(ch, is_colon ? LV_TEXT_ALIGN_CENTER : slot_align, 0);
      lv_label_set_text(ch, is_colon ? ":" : "0");
      lv_obj_set_pos(ch, slot_offsets[i], 0);
      out_slots[i] = ch;
    }
    return block;
  };

  // Both blocks are offset +5px rightwards from a fully-symmetric layout.
  make_time_block(time_row, ui_pal().accent, side_margin_left, LV_TEXT_ALIGN_LEFT,
                  s_hw_detail_session_slots);
  s_hw_detail_session_lbl = s_hw_detail_session_slots[0]; // back-compat sentinel

  make_time_block(time_row, ui_pal().text_sub, ui_col_w() - side_margin_right - block_w,
                  LV_TEXT_ALIGN_RIGHT, s_hw_detail_total_slots);
  s_hw_detail_total_lbl = s_hw_detail_total_slots[0]; // back-compat sentinel

  {
    int init_total = (int)g.accumulated + hw_live_segment_sec(g, lv_tick_get());
    hw_detail_paint_time(s_hw_detail_total_slots, init_total, false, 0);
    hw_detail_paint_time(s_hw_detail_session_slots, 0, false, 0);
  }

  // -- 5열: 3개 버튼 --
  // pad_top is 1 (was 6) so the buttons stay at the same absolute Y after
  // we grew time_row by 5px above. Net flex offset for buttons: unchanged.
  lv_obj_t* btn_row = lv_obj_create(s_hw_detail_screen);
  lv_obj_set_size(btn_row, 300, 56);
  lv_obj_set_style_bg_opa(btn_row, LV_OPA_TRANSP, 0);
  lv_obj_set_style_border_width(btn_row, 0, 0);
  lv_obj_set_style_pad_all(btn_row, 0, 0);
  lv_obj_clear_flag(btn_row, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_add_flag(btn_row, LV_OBJ_FLAG_OVERFLOW_VISIBLE);
  // 위 내용 줄 수와 상관없이 화면 맨 아래(여백 8)에 고정한다.
  lv_obj_add_flag(btn_row, LV_OBJ_FLAG_FLOATING);
  lv_obj_align(btn_row, LV_ALIGN_BOTTOM_MID, 0, -8);

  auto make_circle_btn = [&](lv_obj_t* parent, const lv_img_dsc_t* icon_src, uint16_t icon_zoom, uint32_t icon_color, lv_coord_t x, lv_coord_t y, uint32_t bg_color, lv_coord_t size) -> lv_obj_t* {
    lv_obj_t* btn = lv_btn_create(parent);
    lv_obj_set_size(btn, size, size);
    lv_obj_set_pos(btn, x, y);
    lv_obj_set_style_radius(btn, size / 2, 0);
    lv_color_t base = lv_color_hex(bg_color);
    lv_obj_set_style_bg_color(btn, base, LV_STATE_DEFAULT);
    lv_obj_set_style_bg_color(btn, lv_color_darken(base, LV_OPA_20), LV_STATE_PRESSED);
    lv_obj_set_style_border_width(btn, 0, 0);
    lv_obj_set_style_shadow_width(btn, 0, 0);
    lv_obj_set_style_translate_y(btn, 0, LV_STATE_PRESSED);
    lv_obj_set_style_transform_width(btn, 0, LV_STATE_PRESSED);
    lv_obj_set_style_transform_height(btn, 0, LV_STATE_PRESSED);
    lv_obj_t* img = lv_img_create(btn);
    lv_img_set_src(img, icon_src);
    lv_obj_set_style_img_recolor(img, lv_color_hex(icon_color), 0);
    lv_obj_set_style_img_recolor_opa(img, LV_OPA_COVER, 0);
    lv_img_set_zoom(img, icon_zoom);
    lv_obj_center(img);
    return btn;
  };

  // L (리스트) 버튼
  // 회색 캡슐 + "목록" 글자. 오른쪽 "제출"(x 208~292)과 좌우 대칭(x 8~92).
  lv_obj_t* list_btn = lv_btn_create(btn_row);
  lv_obj_set_size(list_btn, 84, 48);
  lv_obj_set_pos(list_btn, 8, 8);
  lv_obj_set_style_radius(list_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(list_btn, lv_color_hex(ui_pal().surface_field), LV_STATE_DEFAULT);
  lv_obj_set_style_bg_color(list_btn, lv_color_hex(ui_pal().border), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(list_btn, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(list_btn, 0, 0);
  lv_obj_set_style_shadow_width(list_btn, 0, 0);
  lv_obj_set_style_pad_all(list_btn, 0, 0);
  lv_obj_set_style_translate_y(list_btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_width(list_btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_height(list_btn, 0, LV_STATE_PRESSED);
  {
    lv_obj_t* list_lbl = lv_label_create(list_btn);
    lv_obj_set_style_text_font(list_lbl, &kakao_kr_24, 0);
    lv_obj_set_style_text_color(list_lbl, lv_color_hex(ui_pal().text), 0);
    lv_label_set_text(list_lbl, u8"목록");
    lv_obj_center(list_lbl);
  }
  struct ListPageCtx { int group_idx; };
  ListPageCtx* lctx = (ListPageCtx*)malloc(sizeof(ListPageCtx));
  if (lctx) {
    lctx->group_idx = group_idx;
    lv_obj_add_event_cb(list_btn, [](lv_event_t* e){
      ListPageCtx* c = (ListPageCtx*)lv_event_get_user_data(e);
      if (!c) return;
      show_homework_child_list_page(c->group_idx);
    }, LV_EVENT_CLICKED, lctx);
    lv_obj_add_event_cb(list_btn, [](lv_event_t* e){
      if (lv_event_get_code(e) == LV_EVENT_DELETE) { void* ud = lv_event_get_user_data(e); if (ud) free(ud); }
    }, LV_EVENT_DELETE, lctx);
  }

  // 재생/멈춤 버튼
  lv_obj_t* play_btn = lv_btn_create(btn_row);
  lv_obj_set_size(play_btn, 84, 48);
  lv_obj_set_pos(play_btn, 108, 8);
  lv_obj_set_style_radius(play_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_opa(play_btn, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(play_btn, 0, 0);
  lv_obj_set_style_shadow_width(play_btn, 0, 0);
  lv_obj_set_style_pad_all(play_btn, 0, 0);
  lv_obj_set_style_translate_y(play_btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_width(play_btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_height(play_btn, 0, LV_STATE_PRESSED);
  {
    lv_obj_t* play_img = lv_img_create(play_btn);
    lv_img_set_src(play_img, s_detail_playing ? &stop_100dp_999999_FILL0_wght400_GRAD0_opsz48
                                              : &play_arrow_100dp_999999_FILL0_wght400_GRAD0_opsz48);
    lv_img_set_zoom(play_img, 92);
    lv_obj_center(play_img);
  }
  s_hw_detail_play_btn = play_btn;
  s_hw_detail_play_img = lv_obj_get_child(play_btn, 0);
  lv_obj_clear_flag(play_btn, LV_OBJ_FLAG_SCROLL_CHAIN);
  lv_obj_add_flag(play_btn, LV_OBJ_FLAG_PRESS_LOCK);
  update_detail_play_button_visual();

  struct DetailCtx { int group_idx; };
  DetailCtx* ctx = (DetailCtx*)malloc(sizeof(DetailCtx));
  if (ctx) {
    ctx->group_idx = group_idx;
    lv_obj_add_event_cb(play_btn, [](lv_event_t* e){
      DetailCtx* c = (DetailCtx*)lv_event_get_user_data(e);
      if (lv_event_get_code(e) != LV_EVENT_CLICKED) return;
      if (c->group_idx < 0 || c->group_idx >= s_group_cnt) return;
      HwGroupData& grp = s_groups[c->group_idx];
      if (s_detail_playing) {
        if (hw_is_test_group(grp) && detail_test_effective_running(grp)) {
          update_detail_play_button_visual();
          show_test_abort_confirm_popup();
          return;
        }
        // Freeze baselines at the last displayed values so the next resume
        // continues from here (local-watch monotonic, no server rewind).
        s_detail_cycle_baseline_sec = s_detail_cycle_frozen_sec;
        s_detail_total_baseline_sec = s_detail_total_frozen_sec;
        s_detail_playing = false;
        s_detail_cycle_running = false;
        s_pause_hold = true;
        s_pause_hold_run_start = grp.run_start_epoch;
        s_detail_manual_override_playing = false;
        s_detail_manual_override_until_ms = millis() + 12000;
        update_detail_play_button_visual();
        if (!fw_publish_pause_all()) {
          show_snackbar_notice(u8"중지를 서버에 전달하지 못했습니다");
        }
      } else {
        if (!fw_publish_group_transition(grp.group_id, 1)) {
          update_detail_play_button_visual();
          return;
        }
        s_pause_hold = false;
        uint32_t now_tick = lv_tick_get();
        s_detail_local_run_start_tick = now_tick;
        s_detail_run_start_tick = now_tick;
        s_detail_cycle_running = true;
        s_detail_playing = true;
        s_detail_manual_override_playing = true;
        s_detail_manual_override_until_ms = millis() + 12000;
        update_detail_play_button_visual();
      }
    }, LV_EVENT_CLICKED, ctx);
    lv_obj_clear_flag(play_btn, LV_OBJ_FLAG_SCROLL_CHAIN);
    lv_obj_add_flag(play_btn, LV_OBJ_FLAG_PRESS_LOCK);
    lv_obj_add_event_cb(play_btn, [](lv_event_t* e){
      if (lv_event_get_code(e) == LV_EVENT_DELETE) { void* ud = lv_event_get_user_data(e); if (ud) free(ud); }
    }, LV_EVENT_DELETE, ctx);
  }

  // 완료 버튼
  // 초록 캡슐 + "제출" 글자. 재생 버튼(세로 중심 43)과 같은 높이에 둔다.
  lv_obj_t* done_btn = lv_btn_create(btn_row);
  lv_obj_set_size(done_btn, 84, 48);
  lv_obj_set_pos(done_btn, 208, 8);
  lv_obj_set_style_radius(done_btn, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_bg_color(done_btn, lv_color_hex(ui_pal().accent), LV_STATE_DEFAULT);
  lv_obj_set_style_bg_color(done_btn, lv_color_darken(lv_color_hex(ui_pal().accent), LV_OPA_20), LV_STATE_PRESSED);
  lv_obj_set_style_bg_opa(done_btn, LV_OPA_COVER, 0);
  lv_obj_set_style_border_width(done_btn, 0, 0);
  lv_obj_set_style_shadow_width(done_btn, 0, 0);
  lv_obj_set_style_pad_all(done_btn, 0, 0);
  lv_obj_set_style_translate_y(done_btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_width(done_btn, 0, LV_STATE_PRESSED);
  lv_obj_set_style_transform_height(done_btn, 0, LV_STATE_PRESSED);
  {
    lv_obj_t* done_lbl = lv_label_create(done_btn);
    lv_obj_set_style_text_font(done_lbl, &kakao_kr_24, 0);
    lv_obj_set_style_text_color(done_lbl, lv_color_hex(0xFFFFFF), 0);
    lv_label_set_text(done_lbl, u8"제출");
    lv_obj_center(done_lbl);
  }
  struct DoneCtx { int group_idx; };
  DoneCtx* dctx = (DoneCtx*)malloc(sizeof(DoneCtx));
  if (dctx) {
    dctx->group_idx = group_idx;
    lv_obj_add_event_cb(done_btn, [](lv_event_t* e){
      DoneCtx* c = (DoneCtx*)lv_event_get_user_data(e);
      if (c->group_idx < 0 || c->group_idx >= s_group_cnt) return;
      HwGroupData& grp = s_groups[c->group_idx];
      if (fw_publish_group_transition(grp.group_id, 99)) {
        close_homework_detail_page();
      }
    }, LV_EVENT_CLICKED, dctx);
    lv_obj_add_event_cb(done_btn, [](lv_event_t* e){
      if (lv_event_get_code(e) == LV_EVENT_DELETE) { void* ud = lv_event_get_user_data(e); if (ud) free(ud); }
    }, LV_EVENT_DELETE, dctx);
  }

  // Note: do NOT move_foreground(time_row) here. The parent uses a flex
  // column layout where child order == vertical layout order; moving
  // time_row to the foreground would shift it visually *below* btn_row.
  // Instead we keep the slots fully inside the 28px band so btn_row can
  // never clip the digits.

  // 슬라이드 인 애니메이션
  lv_obj_set_x(s_hw_detail_screen, ui_w());
  lv_anim_t a;
  lv_anim_init(&a);
  lv_anim_set_var(&a, s_hw_detail_screen);
  lv_anim_set_values(&a, ui_w(), 0);
  lv_anim_set_time(&a, 220);
  lv_anim_set_exec_cb(&a, (lv_anim_exec_xcb_t)lv_obj_set_x);
  lv_anim_set_path_cb(&a, lv_anim_path_ease_out);
  lv_anim_start(&a);

  // 타이머 시작
  s_detail_timer_epoch++;
  s_detail_timer = lv_timer_create(detail_timer_cb, 1000, (void*)(uintptr_t)s_detail_timer_epoch);
  lv_timer_set_repeat_count(s_detail_timer, -1);
  detail_timer_cb(s_detail_timer);
}

static void ui_port_try_open_pending_homework_detail(void) {
  if (!s_pending_detail_group_id[0]) return;
  int idx = -1;
  for (uint8_t i = 0; i < s_group_cnt; i++) {
    if (strcmp(s_groups[i].group_id, s_pending_detail_group_id) == 0) {
      idx = (int)i;
      break;
    }
  }
  if (idx < 0) return;
  if (s_groups[idx].phase != 2) return;
  s_pending_detail_group_id[0] = '\0';
  close_hw_add_menu_page();
  show_homework_detail_page(idx);
}

void ui_port_on_device_ack_json(const char* body) {
  if (!body || !body[0]) return;
  StaticJsonDocument<384> doc;
  DeserializationError err = deserializeJson(doc, body);
  if (err) return;
  const char* action = doc["action"] | "";
  if (strcmp(action, "create_descriptive_writing") != 0) return;
  if (!doc["ok"].as<bool>()) return;
  const char* gid = doc["group_id"] | "";
  if (!gid || !gid[0]) return;
  strncpy(s_pending_detail_group_id, gid, sizeof(s_pending_detail_group_id) - 1);
  s_pending_detail_group_id[sizeof(s_pending_detail_group_id) - 1] = '\0';
  ui_port_try_open_pending_homework_detail();
}

void ui_port_update_student_info(const JsonObject& info) {
  if (!s_homeworks_mode) {
    build_homeworks_ui_internal();
  }
  const char* name = info["name"] | u8"학생";
  const char* school = info["school"] | "";
  const int grade = info.containsKey("grade") ? (int)info["grade"] : -1;
  s_student_name_cache = name;
  s_student_school_cache = school;
  s_student_grade_cache = grade;
  const char* avatar_kind = info["avatar_kind"] | "monogram";
  const char* avatar_emoji = info["avatar_emoji"] | "";
  const char* avatar_url = info["avatar_url"] | "";
  strncpy(s_avatar_kind, avatar_kind, sizeof(s_avatar_kind) - 1);
  s_avatar_kind[sizeof(s_avatar_kind) - 1] = '\0';
  strncpy(s_avatar_emoji, avatar_emoji, sizeof(s_avatar_emoji) - 1);
  s_avatar_emoji[sizeof(s_avatar_emoji) - 1] = '\0';
  strncpy(s_avatar_url, avatar_url, sizeof(s_avatar_url) - 1);
  s_avatar_url[sizeof(s_avatar_url) - 1] = '\0';
  if (s_avatar_url[0]) {
    strncpy(s_avatar_saved_photo_url, s_avatar_url, sizeof(s_avatar_saved_photo_url) - 1);
    s_avatar_saved_photo_url[sizeof(s_avatar_saved_photo_url) - 1] = '\0';
  }
  store_avatar_rgb565_b64(info["avatar_rgb565_b64"] | "", s_avatar_url);
  store_avatar_jpeg_b64(info["avatar_jpeg_b64"] | "", s_avatar_url);
  s_avatar_style = info.containsKey("avatar_monogram_style")
      ? (int)(info["avatar_monogram_style"] | 0) : 0;
  s_arrival_delta_known = false;
  if (info.containsKey("arrival_delta_minutes") && !info["arrival_delta_minutes"].isNull()) {
    s_arrival_delta_minutes = (int)info["arrival_delta_minutes"];
    s_arrival_delta_known = true;
  }
  if (info.containsKey("planned_departure_at")) {
    if (info["planned_departure_at"].isNull()) apply_planned_departure_iso(nullptr);
    else apply_planned_departure_iso(info["planned_departure_at"] | "");
  }
  if (info.containsKey("arrival_time") && !info["arrival_time"].isNull()) {
    apply_arrival_iso(info["arrival_time"] | "");
  } else {
    refresh_welcome_labels();
  }
  s_goal_saved = info["goal_saved"] | false;
  if (info.containsKey("goal_count")) s_goal_count = (int)(info["goal_count"] | -1);
  if (info.containsKey("homework_due_count")) s_homework_due_count = (int)(info["homework_due_count"] | -1);
  if (info.containsKey("plan_minutes")) s_plan_minutes = (int)(info["plan_minutes"] | -1);
  if (info.containsKey("remaining_minutes")) s_remaining_minutes = (int)(info["remaining_minutes"] | -1);
  if (info.containsKey("progress_percent")) s_progress_percent = (int)(info["progress_percent"] | 0);
  // 예전 서버는 이 값들을 보내지 않는다. 그때는 -1(표시 "-")로 둔다.
  s_today_sec_per_problem = (int)(info["sec_per_problem"] | -1);
  s_today_accuracy_percent = (int)(info["accuracy_percent"] | -1);
  s_today_avg_fix_x10 = (int)(info["avg_fix_x10"] | -1);
  refresh_welcome_stats();

  if (s_info_panel && lv_obj_is_valid(s_info_panel)) {
    populate_student_info_container(s_info_panel, false);
  }
  if (s_entry_name_label && lv_obj_is_valid(s_entry_name_label)) {
    lv_label_set_text(s_entry_name_label, s_student_name_cache.c_str());
  }
  if (s_student_info_screen && lv_obj_is_valid(s_student_info_screen)) {
    populate_student_info_container(s_student_info_screen, true);
  }
}

static char s_settings_version_buf[24] = {0};

// 다크/화이트를 바꾼 즉시 지금 떠 있는 화면들을 새 색으로 다시 만든다.
// 버튼 자신의 화면을 지우므로 클릭 처리 도중이 아니라 그 직후(lv_async_call)에 실행한다.
static void ui_theme_apply_async(void* p) {
  (void)p;
  ui_apply_lv_theme();
  const bool settings_open = s_settings_scr && lv_obj_is_valid(s_settings_scr) &&
                             !lv_obj_has_flag(s_settings_scr, LV_OBJ_FLAG_HIDDEN);
  if (s_settings_scr && lv_obj_is_valid(s_settings_scr)) lv_obj_del(s_settings_scr);
  s_settings_scr = nullptr;
  s_battery_widget = nullptr;
  s_battery_label = nullptr;

  if (!s_homeworks_mode) {
    if (s_list && lv_obj_is_valid(s_list)) {
      build_student_list_ui();
      fw_publish_list_today();
    }
  } else if (s_stage && lv_obj_is_valid(s_stage)) {
    // 과제 화면 전체(목록·아래 시트·홈·상단)를 새 색으로 다시 만든다.
    const bool hub_visible = s_entry_hub && lv_obj_is_valid(s_entry_hub) &&
                             !lv_obj_has_flag(s_entry_hub, LV_OBJ_FLAG_HIDDEN);
    const uint8_t page = s_hub_page_idx;
    close_stopwatch_screen(false);
    close_homework_detail_page();
    build_homeworks_ui_internal();
    // 화면을 비우면서 같이 지워진 것들의 주소를 버린다.
    s_welcome_page = nullptr;
    s_hub_topbar = nullptr;
    s_hub_pager = nullptr;
    s_hub_dot_left = nullptr;
    s_hub_dot_right = nullptr;
    if (studentId.length() > 0) fw_publish_list_homeworks(studentId.c_str());
    if (hub_visible) show_entry_hub_overlay(page);
  }
  if (settings_open) ui_port_show_settings(s_settings_version_buf);
}

void ui_port_show_settings(const char* appVersion) {
  if (g_bottom_sheet_open) toggle_bottom_sheet();
  if (appVersion && appVersion != s_settings_version_buf) {
    strncpy(s_settings_version_buf, appVersion, sizeof(s_settings_version_buf) - 1);
    s_settings_version_buf[sizeof(s_settings_version_buf) - 1] = 0;
  }
  if (!s_settings_scr) {
    // 정보 화면과 같은 틀: 머리 44 / 내용 줄(y48, 높이 84) / 아래 캡슐(y188, 높이 44).
    const UiPalette& pal = ui_pal();
    s_settings_scr = lv_obj_create(lv_scr_act());
    lv_obj_set_size(s_settings_scr, lv_pct(100), lv_pct(100));
    lv_obj_set_style_bg_color(s_settings_scr, lv_color_hex(pal.surface_base), 0);
    lv_obj_set_style_bg_opa(s_settings_scr, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(s_settings_scr, 0, 0);
    lv_obj_set_style_radius(s_settings_scr, 0, 0);
    lv_obj_set_style_pad_all(s_settings_scr, 0, 0);
    lv_obj_clear_flag(s_settings_scr, LV_OBJ_FLAG_SCROLLABLE);

    make_page_header(s_settings_scr, u8"설정", [](lv_event_t* e) {
      (void)e;
      if (s_settings_scr) lv_obj_add_flag(s_settings_scr, LV_OBJ_FLAG_HIDDEN);
    });

    // 배터리 (오른쪽 위). 자식 순서: [0]=글자, [1]=배터리 그림.
    s_battery_widget = lv_obj_create(s_settings_scr);
    lv_obj_set_size(s_battery_widget, 84, 28);
    lv_obj_set_style_bg_opa(s_battery_widget, LV_OPA_TRANSP, 0);
    lv_obj_set_style_border_width(s_battery_widget, 0, 0);
    lv_obj_set_style_pad_all(s_battery_widget, 0, 0);
    lv_obj_set_style_pad_column(s_battery_widget, 6, 0);
    lv_obj_clear_flag(s_battery_widget, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_clear_flag(s_battery_widget, LV_OBJ_FLAG_CLICKABLE);
    lv_obj_set_flex_flow(s_battery_widget, LV_FLEX_FLOW_ROW);
    lv_obj_set_flex_align(s_battery_widget, LV_FLEX_ALIGN_END, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
    lv_obj_align(s_battery_widget, LV_ALIGN_TOP_RIGHT, -12, 8);
    s_battery_label = lv_label_create(s_battery_widget);
    lv_label_set_text(s_battery_label, "");
    lv_obj_set_style_text_color(s_battery_label, lv_color_hex(pal.text_sub), 0);
    lv_obj_set_style_text_font(s_battery_label, &kakao_kr_16, 0);
    battery_glyph_create(s_battery_widget, pal.text_sub);

    auto make_settings_tile = [](lv_obj_t* parent, const char* label, const lv_img_dsc_t* icon,
                                 lv_coord_t x, lv_event_cb_t cb) {
      const UiPalette& p = ui_pal();
      lv_obj_t* btn = lv_btn_create(parent);
      lv_obj_set_size(btn, 96, 84);
      lv_obj_align(btn, LV_ALIGN_TOP_MID, x, kPageHeaderH + 4);
      lv_obj_set_style_radius(btn, 20, 0);
      lv_obj_set_style_bg_color(btn, lv_color_hex(p.surface_panel), 0);
      lv_obj_set_style_bg_color(btn, lv_color_hex(p.surface_field), LV_STATE_PRESSED);
      lv_obj_set_style_bg_opa(btn, LV_OPA_COVER, 0);
      lv_obj_set_style_border_width(btn, 0, 0);
      lv_obj_set_style_pad_all(btn, 0, 0);
      style_flat_button(btn);
      lv_obj_t* img = lv_img_create(btn);
      lv_img_set_src(img, icon);
      lv_obj_set_style_img_recolor(img, lv_color_hex(p.text), 0);
      lv_obj_set_style_img_recolor_opa(img, LV_OPA_COVER, 0);
      lv_img_set_zoom(img, 150);
      lv_obj_align(img, LV_ALIGN_CENTER, 0, -12);
      lv_obj_t* lbl = lv_label_create(btn);
      lv_obj_set_style_text_font(lbl, &kakao_kr_16, 0);
      lv_obj_set_style_text_color(lbl, lv_color_hex(p.text), 0);
      lv_label_set_text(lbl, label);
      lv_obj_align(lbl, LV_ALIGN_BOTTOM_MID, 0, -8);
      lv_obj_add_event_cb(btn, cb, LV_EVENT_CLICKED, NULL);
    };
    make_settings_tile(s_settings_scr, u8"소리", &volume_mute_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48, -104,
                       [](lv_event_t* e){ (void)e; show_volume_popup(); });
    make_settings_tile(s_settings_scr, u8"밝기", &light_mode_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48, 0,
                       [](lv_event_t* e){ (void)e; show_brightness_popup(); });
    make_settings_tile(s_settings_scr, u8"업데이트", &update_64dp_E3E3E3_FILL0_wght400_GRAD0_opsz48, 104,
                       [](lv_event_t* e){ (void)e; start_ota_update(); });

    if (s_settings_version_buf[0]) {
      lv_obj_t* ver = lv_label_create(s_settings_scr);
      lv_obj_set_style_text_font(ver, &kakao_kr_16, 0);
      lv_obj_set_style_text_color(ver, lv_color_hex(pal.text_sub), 0);
      lv_label_set_text_fmt(ver, u8"버전 %s", s_settings_version_buf);
      lv_obj_align(ver, LV_ALIGN_TOP_MID, 0, 150);
    }

    // 아래 캡슐: 다크/화이트 전환. 누르는 즉시 이 화면과 아래 화면이 새 색으로 바뀐다.
    lv_obj_t* mode_btn = lv_btn_create(s_settings_scr);
    lv_obj_set_size(mode_btn, ui_w() - 16, 44);
    lv_obj_align(mode_btn, LV_ALIGN_BOTTOM_MID, 0, -8);
    lv_obj_set_style_radius(mode_btn, LV_RADIUS_CIRCLE, 0);
    lv_obj_set_style_bg_color(mode_btn, lv_color_hex(pal.surface_field), 0);
    lv_obj_set_style_bg_color(mode_btn, lv_color_hex(pal.border), LV_STATE_PRESSED);
    lv_obj_set_style_bg_opa(mode_btn, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(mode_btn, 0, 0);
    style_flat_button(mode_btn);
    lv_obj_t* mode_lbl = lv_label_create(mode_btn);
    lv_obj_set_style_text_font(mode_lbl, &kakao_kr_16, 0);
    lv_obj_set_style_text_color(mode_lbl, lv_color_hex(pal.text), 0);
    lv_label_set_text(mode_lbl, s_ui_light ? u8"화면 모드: 화이트" : u8"화면 모드: 다크");
    lv_obj_center(mode_lbl);
    lv_obj_add_event_cb(mode_btn, [](lv_event_t* e) {
      (void)e;
      s_ui_light = !s_ui_light;
      ui_theme_save();
      lv_async_call(ui_theme_apply_async, NULL);
    }, LV_EVENT_CLICKED, NULL);
  }
  lv_obj_clear_flag(s_settings_scr, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(s_settings_scr);
  screensaver_attach_activity(lv_scr_act());
  update_battery_widget();
}
