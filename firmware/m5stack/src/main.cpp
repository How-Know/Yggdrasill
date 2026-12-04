#include <M5Unified.h>
#include <new>
#include <WiFi.h>
#include <AsyncMqttClient.h>
#include <ArduinoJson.h>
#include "esp_wifi.h"
#include "esp_task_wdt.h"
#include <lvgl.h>
#include <LittleFS.h>
#include <Preferences.h>
#include "ui_port.h"
#include "ota_update.h"
#include "version.h"
#include "screensaver.h"
#if LV_USE_TINY_TTF
#include "extra/libs/tiny_ttf/lv_tiny_ttf.h"
#endif

// Build flags로 주입되는 설정(없으면 기본값)
#ifndef CFG_WIFI_SSID
#define CFG_WIFI_SSID "CHANGE_ME_WIFI"
#endif
#ifndef CFG_WIFI_PASSWORD
#define CFG_WIFI_PASSWORD "CHANGE_ME_PASS"
#endif
#ifndef CFG_MQTT_HOST
#define CFG_MQTT_HOST "localhost"
#endif
#ifndef CFG_MQTT_PORT
#define CFG_MQTT_PORT 1883
#endif
#ifndef CFG_ACADEMY_ID
#define CFG_ACADEMY_ID "test-academy"
#endif
#ifndef CFG_DEVICE_ID
#define CFG_DEVICE_ID "m5-001"
#endif

static const char* WIFI_SSID = CFG_WIFI_SSID;
static const char* WIFI_PASS = CFG_WIFI_PASSWORD;
static const char* MQTT_HOST = CFG_MQTT_HOST;
static const uint16_t MQTT_PORT = CFG_MQTT_PORT;
static String academyId = CFG_ACADEMY_ID;
String studentId = "";
static String deviceId;

AsyncMqttClient mqtt;
String ackFilterPrefix;
String todayListTopic;
String homeworksTopic;
String updateTopic;
String studentInfoTopic;
String unboundTopic;
static String noticeTopic;
static String deviceAckTopic;
static uint32_t nextMqttReconnectMs = 0;
// 전용 로컬 브로커만 사용한다. 공용 브로커 폴백은 게이트웨이가 접속하지 않은
// 브로커로 M5가 붙는 split-brain을 유발하므로 제거(모두 로컬 브로커로 고정).
static const char* kMqttHosts[] = { CFG_MQTT_HOST };
static int mqttHostIndex = 0;
static uint8_t mqttConsecutiveDisconnects = 0;
static char willPayloadBuf[128];
static char willTopicBuf[128];

// [WIFI-DIAG] 무선 연결 진단 누적 버퍼. setup()의 WiFi 연결 과정(스캔/RSSI/첫 시도/
// fallback/최종 결과/소요시간)을 모았다가 onMqttConnect에서 diag 토픽으로 발행한다.
// USB를 꽂으면 증상이 사라져 시리얼로는 무선 문제를 재현할 수 없으므로 원격 수집한다.
static String g_wifi_diag;
static uint32_t g_wifi_connect_start_ms = 0;
static uint32_t g_wifi_connected_ms = 0;
static bool g_wifi_diag_sent = false;
static bool g_list_diag_sent = false;

// MQTT stale watchdog states
static uint32_t g_last_mqtt_connect_ms = 0;
static uint32_t g_last_mqtt_rx_any_ms = 0;
static uint32_t g_last_mqtt_rx_ack_ms = 0;
static uint32_t g_last_mqtt_rx_homeworks_ms = 0;
static uint32_t g_last_mqtt_rx_student_info_ms = 0;
// 과제 목록이 새로 오면(채점·계획 저장 등) 반가워요 화면 숫자도 다시 받아 온다.
// 목록이 연달아 와도 서버에 몰아 묻지 않도록 15초에 한 번으로 묶고, 마지막 변경은 놓치지 않는다.
static const uint32_t STATS_REFRESH_MIN_GAP_MS = 15000;
static bool g_stats_refresh_wanted = false;
static uint32_t g_last_stats_refresh_ms = 0;
static uint32_t g_last_watchdog_soft_ms = 0;
static uint32_t g_last_watchdog_hard_ms = 0;
static bool g_has_homeworks_sync_state = false;
static uint32_t g_last_homeworks_sync_seq = 0;
static char g_last_homeworks_sync_fp[65] = {0};
static char g_last_homeworks_sync_source[48] = {0};
static unsigned int g_last_homeworks_group_count = 0;
static uint32_t g_last_homeworks_sync_status_ms = 0;
static const uint32_t HOMEWORKS_SYNC_STATUS_INTERVAL_MS = 30000;
static void publish_last_homeworks_sync_status(const char* reason);
// LittleFS 복원 등으로 studentId만 있고 bind MQTT를 아직 안 보낸 상태 — 첫 연결에서 등원(m5_record_arrival) 처리되도록 함
static bool g_mqtt_bind_announced = false;
static const uint32_t MQTT_STALE_SOFT_MS = 45000;
static const uint32_t MQTT_STALE_HARD_MS = 180000;
static const uint32_t MQTT_STALE_SOFT_COOLDOWN_MS = 15000;
static const uint32_t MQTT_STALE_HARD_COOLDOWN_MS = 90000;
// MQTT 연결은 AsyncMqttClient 내부에서 비동기로 진행된다. connected()==false인 동안에도
// CONNECTING 상태일 수 있으므로, 연결 실패 콜백이 오기 전 새 connect/disconnect를 겹치면
// 같은 clientId가 서로 session takeover를 일으킨다.
static uint32_t g_mqtt_connect_attempt_ms = 0;
static bool g_mqtt_connect_in_flight = false;
static uint8_t g_mqtt_connect_stall_count = 0;
static uint32_t g_last_mqtt_connect_stall_ms = 0;
static uint32_t g_mqtt_reconnect_backoff_ms = 2000;
static const uint32_t MQTT_CONNECT_STALL_MS = 20000;
// 안정성 우선: 재시도가 너무 뜸해지지 않도록 상한을 낮게 유지한다.
static const uint32_t MQTT_RECONNECT_BACKOFF_MIN_MS = 2000;
static const uint32_t MQTT_RECONNECT_BACKOFF_MAX_MS = 8000;
static bool g_last_tcp_probe_ok = false;
static uint32_t g_last_tcp_probe_ms = 0;
static uint32_t g_last_tcp_probe_elapsed_ms = 0;
static uint16_t g_tcp_probe_fail_count = 0;
// 느린 경로에서 핸드셰이크 직전 오탐으로 끊기지 않도록 넉넉히 준다.
static const uint32_t MQTT_TCP_PROBE_TIMEOUT_MS = 4000;
static bool g_wifi_loop_connected = false;
static const uint8_t ALERT_VIBRATION_STRENGTH = 150; // 실기기 모터 구동이 확인된 중간 출력
static uint32_t g_last_boot_status_ui_ms = 0;

// loop()가 멈추면 화면·터치·presence가 모두 죽어 사람이 전원을 뽑아야 복구됐다.
// 워치독으로 자동 재부팅시키고, 마지막으로 지나간 단계를 RTC 메모리에 남겨
// 재부팅 후 어느 구간에서 멈췄는지 확인한다.
static const uint32_t LOOP_WDT_TIMEOUT_S = 15;
static const uint32_t LOOP_STAGE_MAGIC = 0x5A6B7C8D;
RTC_NOINIT_ATTR static uint32_t g_loop_stage;
RTC_NOINIT_ATTR static uint32_t g_loop_stage_magic;
#define LOOP_STAGE(n) do { g_loop_stage = (n); } while (0)

// lv_timer_handler() 안에서 멈추면 loop 단계만으로는 UI 코드인지 LVGL 내부인지 구분이 안 된다.
// UI 쪽에서 지나간 지점을 따로 남겨 재부팅 후 함께 출력한다.
RTC_NOINIT_ATTR static uint32_t g_ui_stage;
void fw_mark_ui_stage(uint32_t stage) { g_ui_stage = stage; }

// Deferred homework update (MQTT callback -> main loop)
static portMUX_TYPE g_hw_mux = portMUX_INITIALIZER_UNLOCKED;

// MQTT 콜백(async-tcp 태스크)과 loop() 사이의 JSON 인계 슬롯.
// portENTER_CRITICAL 구간은 인터럽트를 끈 채 스핀락을 잡으므로 그 안에서
// 힙을 건드리면 안 된다(다른 코어가 힙 잠금을 쥐고 있으면 영구 대기 → 기기 정지).
// 따라서 할당/해제는 임계 구역 밖에서 하고, 안에서는 포인터만 교환한다.
class PendingPayload {
 public:
  void publish(const String& src) {
    String* fresh = new (std::nothrow) String(src);
    if (!fresh) return;
    String* stale;
    portENTER_CRITICAL(&g_hw_mux);
    stale = slot_;
    slot_ = fresh;
    portEXIT_CRITICAL(&g_hw_mux);
    delete stale;
  }

  // 소유권을 호출자에게 넘긴다. 반환값은 사용 후 delete 해야 한다.
  String* take() {
    String* taken;
    portENTER_CRITICAL(&g_hw_mux);
    taken = slot_;
    slot_ = nullptr;
    portEXIT_CRITICAL(&g_hw_mux);
    return taken;
  }

  bool pending() const { return slot_ != nullptr; }

 private:
  String* volatile slot_ = nullptr;
};

static PendingPayload g_hw_payload;
static PendingPayload g_students_payload;
static PendingPayload g_student_info_payload;

// Deferred UI work from MQTT (async-tcp) task -> executed in loop() (LVGL thread).
// LVGL is not thread-safe; building UI directly in the MQTT callback races with
// lv_timer_handler() and can overflow the async-tcp stack, causing freeze/reset.
static volatile bool g_bind_ack_pending = false;
static bool g_bind_ack_ok = false;
static char g_bind_ack_reason[32] = {0};
static int g_bind_ack_attempts_left = -1;
static int g_bind_ack_locked_seconds = -1;
static volatile bool g_force_unbind_pending = false;

// 초기 연결 안정화 보강 상태
//  - 미바인딩(학생 리스트) 화면에서 list_today 응답이 늦거나 유실될 때 자동 재요청
//  - 첫 데이터(학생 리스트/학생 정보) 수신 전까지는 절전 진입을 막아
//    "연결 중"이 빈/꺼진 화면처럼 보이지 않게 함
static volatile bool g_students_received = false;
static uint32_t g_last_list_request_ms = 0;
static const uint32_t LIST_REQUEST_RETRY_MS = 6000;
static bool g_first_ui_data_ready = false;
// 부팅 때 NVS에서 복원된 바인딩이 학생 정보/숙제 데이터를 못 받으면
// "학생" 기본명 화면에 갇히지 않도록 등원 리스트로 자동 복귀한다.
static bool g_restored_binding_guard_active = false;
static uint32_t g_restored_binding_guard_start_ms = 0;
static const uint32_t RESTORED_BINDING_DATA_TIMEOUT_MS = 30000;
// 바인딩을 당일까지만 유지하고 날짜가 바뀌면 자동 정리(좀비 바인딩 방지)
static uint32_t g_last_bind_day_check_ms = 0;
static const uint32_t BIND_DAY_CHECK_INTERVAL_MS = 60000;

// GROUP_CMD_V2 (server-authoritative group transition) states
static const char* GROUP_CMD_V2_TARGET_DEVICE = "m5-device-001";
static const uint32_t GROUP_CMD_V2_ACK_TIMEOUT_MS = 2500;
static const uint32_t GROUP_CMD_V2_TAP_LOCK_MS = 1200;
static bool g_group_transition_pending = false;
static String g_group_transition_pending_group_id;
static String g_group_transition_pending_request_id;
static uint32_t g_group_transition_pending_since_ms = 0;
static String g_group_transition_lock_group_id;
static uint32_t g_group_transition_lock_until_ms = 0;

// LVGL objects
static lv_disp_draw_buf_t g_lv_draw_buf;
static lv_color_t* g_lv_buf1 = nullptr;
static lv_color_t* g_lv_buf2 = nullptr;
static lv_disp_drv_t g_lv_disp_drv;
static lv_indev_drv_t g_lv_indev_drv;
static lv_indev_t* g_lv_indev = nullptr;
static void lvgl_touch_read_cb(lv_indev_drv_t* drv, lv_indev_data_t* data) {
  (void)drv;
  // 터치 칩이 한두 번 값을 놓치면 누르고 있는 중에도 "뗌"으로 읽혀서 드래그가 끊기고
  // 길게 누르기가 취소된다. 짧은 끊김은 계속 누른 것으로 본다.
  static const uint32_t kReleaseHoldMs = 35;
  // 손가락을 가만히 대고 있어도 좌표가 1~2픽셀씩 흔들린다. 이만큼은 움직임으로 치지 않는다.
  static const int kJitterPx = 2;
  static bool s_down = false;
  static uint32_t s_last_seen_ms = 0;
  static lv_coord_t s_x = 0;
  static lv_coord_t s_y = 0;

  const uint32_t now = millis();
  auto d = M5.Touch.getDetail();
  if (d.isPressed()) {
    // Core2는 화면 아래 테두리(y 240~279)도 터치로 잡힌다. 화면 맨 아랫줄로 붙여서
    // 테두리에서 위로 쓸어 올리는 동작이 아래 시트 손잡이에 닿게 한다.
    int x = d.x;
    int y = d.y;
    const int w = (int)lv_disp_get_hor_res(NULL);
    const int h = (int)lv_disp_get_ver_res(NULL);
    if (x < 0) x = 0;
    if (x > w - 1) x = w - 1;
    if (y < 0) y = 0;
    if (y > h - 1) y = h - 1;
    if (!s_down) {
      s_x = (lv_coord_t)x;
      s_y = (lv_coord_t)y;
    } else {
      int dx = x - s_x;
      int dy = y - s_y;
      if (dx < 0) dx = -dx;
      if (dy < 0) dy = -dy;
      if (dx > kJitterPx || dy > kJitterPx) {
        s_x = (lv_coord_t)x;
        s_y = (lv_coord_t)y;
      }
    }
    s_down = true;
    s_last_seen_ms = now;
  } else if (s_down && (now - s_last_seen_ms) >= kReleaseHoldMs) {
    s_down = false;
  }
  // 뗀 뒤에도 마지막 좌표를 넘겨야 LVGL이 뗀 자리를 정확히 안다.
  data->point.x = s_x;
  data->point.y = s_y;
  data->state = s_down ? LV_INDEV_STATE_PRESSED : LV_INDEV_STATE_RELEASED;
  data->continue_reading = 0;
}
static lv_obj_t* g_lblTitle = nullptr;
static lv_obj_t* g_lblUpdate = nullptr;
static lv_obj_t* g_lblStudents = nullptr;

static void lvgl_flush_cb(lv_disp_drv_t* disp, const lv_area_t* area, lv_color_t* color_p) {
  int32_t w = area->x2 - area->x1 + 1;
  int32_t h = area->y2 - area->y1 + 1;
  // Push 16-bit RGB565
  M5.Display.startWrite();
  M5.Display.setAddrWindow(area->x1, area->y1, w, h);
  M5.Display.pushPixels((uint16_t*)&color_p->full, w * h);
  M5.Display.endWrite();
  lv_disp_flush_ready(disp);
}

static void initLvgl() {
  lv_init();
  // Ensure color order matches LVGL buffer (RGB565)
  M5.Display.setColorDepth(16);
  M5.Display.setSwapBytes(true);
#ifdef CFG_BOARD_STOPWATCH
  M5.Display.fillScreen(TFT_BLACK);
  // CST820 기본 보정은 가로세로 233이다. 실제 유리는 466이라
  // 가운데를 누르면 화면 가장자리로 들어간다.
  if (auto* touch = M5.Display.touch()) {
    auto tcfg = touch->config();
    Serial.printf("[TOUCH] range x %u-%u y %u-%u\n",
                  tcfg.x_min, tcfg.x_max, tcfg.y_min, tcfg.y_max);
    if (tcfg.x_max < 400 || tcfg.y_max < 400) {
      tcfg.x_min = 0;
      tcfg.y_min = 0;
      tcfg.x_max = 466;
      tcfg.y_max = 466;
      touch->config(tcfg);
      if (auto* panel = M5.Display.getPanel()) panel->setTouch(touch);
    }
  }
  Serial.printf("[LCD] panel %dx%d round\n", M5.Display.width(), M5.Display.height());
#endif
#ifdef CFG_BOARD_STOPWATCH
  const int hor = M5.Display.width() > 0 ? M5.Display.width() : 480;
  const int ver = M5.Display.height() > 0 ? M5.Display.height() : 480;
  const int ver_lines = 24;
  const uint32_t buf_caps = MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT;
#else
  const int hor = 320;
  const int ver = 240;
  const int ver_lines = 40;
  const uint32_t buf_caps = MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT;
#endif
  g_lv_buf1 = (lv_color_t*)heap_caps_malloc(sizeof(lv_color_t) * hor * ver_lines, buf_caps);
  g_lv_buf2 = (lv_color_t*)heap_caps_malloc(sizeof(lv_color_t) * hor * ver_lines, buf_caps);
  if (!g_lv_buf1 || !g_lv_buf2) {
    g_lv_buf1 = (lv_color_t*)heap_caps_malloc(sizeof(lv_color_t) * hor * ver_lines, MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
    g_lv_buf2 = (lv_color_t*)heap_caps_malloc(sizeof(lv_color_t) * hor * ver_lines, MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
  }
  lv_disp_draw_buf_init(&g_lv_draw_buf, g_lv_buf1, g_lv_buf2, hor * ver_lines);

  lv_disp_drv_init(&g_lv_disp_drv);
  g_lv_disp_drv.hor_res = hor;
  g_lv_disp_drv.ver_res = ver;
  g_lv_disp_drv.flush_cb = lvgl_flush_cb;
  g_lv_disp_drv.draw_buf = &g_lv_draw_buf;
  lv_disp_drv_register(&g_lv_disp_drv);

  // Root screen style: solid black, no radius
  lv_obj_t* scr = lv_scr_act();
  lv_obj_set_style_bg_color(scr, lv_color_hex(0x0B1112), 0);
  lv_obj_set_style_bg_opa(scr, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(scr, 0, 0);

  // 내장 카카오 비트맵 폰트 16px 전역 적용
  // (상세 교재명은 ui_port.cpp에서 kakao_kr_24를 개별 적용)
  extern const lv_font_t kakao_kr_16; // src/fonts/kakao_kr_16.c
  ui_port_set_global_font(&kakao_kr_16);

  // Touch input device
  lv_indev_drv_init(&g_lv_indev_drv);
  g_lv_indev_drv.type = LV_INDEV_TYPE_POINTER;
  g_lv_indev_drv.read_cb = lvgl_touch_read_cb;
  g_lv_indev = lv_indev_drv_register(&g_lv_indev_drv);

  // KakaoSmallSans TTF를 LittleFS에서 로드하여 글로벌 폰트로 설정
  // 성능 유지 위해 런타임 TTF는 사용하지 않음
  // Build app UI skeleton
  ui_port_init();
  
  Serial.println("LVGL UI initialized");
}

static void configureMqttServer() {
  const char* host = kMqttHosts[mqttHostIndex % (sizeof(kMqttHosts)/sizeof(kMqttHosts[0]))];
  mqtt.setServer(host, MQTT_PORT);
  Serial.print("MQTT host: "); Serial.println(host);
}

// 미바인딩(학생 리스트) 화면에서 오늘 학생 목록을 요청한다.
// onMqttConnect와 loop()의 재요청 워치독에서 공통으로 사용.
static void fw_request_list_today() {
  String cmdTopic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  DynamicJsonDocument cmd(64);
  cmd["action"] = "list_today";
  String payload; serializeJson(cmd, payload);
  mqtt.publish(cmdTopic.c_str(), 1, false, payload.c_str());
  g_last_list_request_ms = millis();
  Serial.println("[MQTT] Requested list_today");
}

static bool g_ota_boot = false;

static void update_boot_status_ui(bool force = false) {
  if (g_first_ui_data_ready) {
    ui_port_hide_boot_status();
    return;
  }

  uint32_t now = millis();
  if (!force && g_last_boot_status_ui_ms > 0 && (now - g_last_boot_status_ui_ms) < 1000) return;
  g_last_boot_status_ui_ms = now;

  bool wifiOk = WiFi.status() == WL_CONNECTED;
  bool mqttOk = mqtt.connected();

  String status;
  int progress;
  if (g_ota_boot) {
    status = u8"업데이트 중입니다";
    progress = wifiOk ? 30 : 12;
  } else if (!wifiOk) {
    status = u8"WiFi 연결 중...";
    progress = 20;
  } else if (!mqttOk) {
    status = u8"서버 연결 중...";
    progress = 55;
  } else if (!g_students_received) {
    status = u8"학생 목록 불러오는 중...";
    progress = 85;
  } else {
    status = u8"완료";
    progress = 100;
  }

  ui_port_update_boot_status(status.c_str(), progress);
}

void fw_publish_list_homeworks(const char* studentIdArg);

static void persist_student_id_nvs(const String& sid) {
  Preferences prefs;
  prefs.begin("m5cfg", false);
  if (sid.length() > 0) {
    prefs.putString("student_id", sid);
  } else {
    prefs.remove("student_id");
  }
  prefs.end();
}

static String load_student_id_nvs() {
  Preferences prefs;
  prefs.begin("m5cfg", true);
  String sid = prefs.getString("student_id", "");
  prefs.end();
  sid.trim();
  return sid;
}

static void persist_bind_date_nvs(uint32_t ymd) {
  Preferences prefs;
  prefs.begin("m5cfg", false);
  if (ymd > 0) {
    prefs.putUInt("bind_date", ymd);
  } else {
    prefs.remove("bind_date");
  }
  prefs.end();
}

// 저전력 해제 요청이 서버에 도착하기 전에 전원이 끊겨도, 다음 접속에서 한 번 더 보낸다.
static void persist_bat_unbind_nvs(bool pending) {
  Preferences prefs;
  prefs.begin("m5cfg", false);
  prefs.putBool("bat_unbind", pending);
  prefs.end();
}

static bool load_bat_unbind_nvs() {
  Preferences prefs;
  prefs.begin("m5cfg", true);
  bool pending = prefs.getBool("bat_unbind", false);
  prefs.end();
  return pending;
}

static uint32_t load_bind_date_nvs() {
  Preferences prefs;
  prefs.begin("m5cfg", true);
  uint32_t ymd = prefs.getUInt("bind_date", 0);
  prefs.end();
  return ymd;
}

// 현재 KST 날짜를 YYYYMMDD로 반환. NTP 미동기화 시 0.
static uint32_t current_kst_yyyymmdd() {
  time_t now = time(nullptr);
  if (now < 1700000000) return 0; // 2023-11 이전이면 시간 미동기화로 간주
  struct tm tmv;
  localtime_r(&now, &tmv); // configTime(9h)로 KST 반영됨
  return (uint32_t)((tmv.tm_year + 1900) * 10000u + (tmv.tm_mon + 1) * 100u + tmv.tm_mday);
}

static bool is_group_cmd_v2_enabled() {
  return deviceId == GROUP_CMD_V2_TARGET_DEVICE;
}

static String make_group_transition_request_id(const char* groupId) {
  uint16_t gidHash = 0;
  if (groupId) {
    for (size_t i = 0; groupId[i] != '\0'; ++i) {
      gidHash = (uint16_t)((gidHash * 131u) ^ (uint8_t)groupId[i]);
    }
  }
  char buf[56];
  uint32_t r1 = (uint32_t)esp_random();
  uint32_t r2 = (uint32_t)esp_random();
  uint32_t tick = millis();
  snprintf(
      buf,
      sizeof(buf),
      "%08lx%08lx%08lx%04x",
      (unsigned long)r1,
      (unsigned long)r2,
      (unsigned long)tick,
      (unsigned int)gidHash);
  return String(buf);
}

static void set_group_transition_lock(const char* groupId, uint32_t nowMs) {
  if (!groupId || !*groupId) return;
  g_group_transition_lock_group_id = groupId;
  g_group_transition_lock_until_ms = nowMs + GROUP_CMD_V2_TAP_LOCK_MS;
}

static void clear_group_transition_pending(const char* reason, bool requestRefresh) {
  if (g_group_transition_pending) {
    Serial.printf(
        "[GROUP_CMD_V2] clear pending reason=%s group=%s request_id=%s refresh=%d\n",
        reason ? reason : "unknown",
        g_group_transition_pending_group_id.c_str(),
        g_group_transition_pending_request_id.c_str(),
        requestRefresh ? 1 : 0);
  }
  g_group_transition_pending = false;
  g_group_transition_pending_group_id.remove(0);
  g_group_transition_pending_request_id.remove(0);
  g_group_transition_pending_since_ms = 0;

  if (requestRefresh && studentId.length() > 0) {
    fw_publish_list_homeworks(studentId.c_str());
  }
}

static bool should_block_group_transition(const char* groupId, uint32_t nowMs) {
  if (!groupId || !*groupId) return true;

  if (g_group_transition_pending &&
      g_group_transition_pending_group_id == groupId) {
    uint32_t age = (nowMs >= g_group_transition_pending_since_ms)
        ? (nowMs - g_group_transition_pending_since_ms)
        : 0;
    if (age < GROUP_CMD_V2_ACK_TIMEOUT_MS) return true;
    clear_group_transition_pending("stale_before_send", true);
  }

  if (g_group_transition_lock_until_ms > nowMs &&
      g_group_transition_lock_group_id == groupId) {
    return true;
  }

  return false;
}

static void handle_group_transition_device_ack(const char* body) {
  if (!is_group_cmd_v2_enabled()) return;
  if (!body || !body[0]) return;

  StaticJsonDocument<384> doc;
  DeserializationError err = deserializeJson(doc, body);
  if (err) return;

  const char* action = doc["action"] | "";
  if (strcmp(action, "group_transition") != 0) return;

  const char* requestId = doc["request_id"] | "";
  if (!requestId || !requestId[0]) {
    Serial.println("[GROUP_CMD_V2] ack missing request_id");
    return;
  }

  if (!g_group_transition_pending) return;
  if (g_group_transition_pending_request_id != String(requestId)) {
    Serial.printf(
        "[GROUP_CMD_V2] ack ignored request_id=%s pending=%s\n",
        requestId,
        g_group_transition_pending_request_id.c_str());
    return;
  }

  const bool ok = doc["ok"] | false;
  const bool dedup = doc["dedup"] | false;
  const int changed = doc.containsKey("changed") ? (int)doc["changed"] : 0;
  Serial.printf(
      "[GROUP_CMD_V2] ack matched request_id=%s ok=%d dedup=%d changed=%d\n",
      requestId,
      ok ? 1 : 0,
      dedup ? 1 : 0,
      changed);

  clear_group_transition_pending("ack", !ok);
}

// 서버 하원(unbound) 또는 로컬 로그아웃 시 공통: NVS 추적용 studentId + LittleFS 정리 (MQTT 송신 없음)
void fw_clear_local_binding_state(void) {
  if (LittleFS.begin(true)) {
    if (LittleFS.exists("/student_id.txt")) {
      LittleFS.remove("/student_id.txt");
      Serial.println("[BIND] Cleared student_id.txt (local binding cleared)");
    }
    LittleFS.end();
  }
  persist_student_id_nvs("");
  persist_bind_date_nvs(0);
  studentId = "";
  g_has_homeworks_sync_state = false;
  g_last_homeworks_sync_seq = 0;
  g_last_homeworks_sync_fp[0] = '\0';
  g_last_homeworks_sync_source[0] = '\0';
  g_last_homeworks_group_count = 0;
  g_last_homeworks_sync_status_ms = 0;
  g_mqtt_bind_announced = false;
  g_group_transition_pending = false;
  g_group_transition_pending_group_id.remove(0);
  g_group_transition_pending_request_id.remove(0);
  g_group_transition_pending_since_ms = 0;
  g_group_transition_lock_group_id.remove(0);
  g_group_transition_lock_until_ms = 0;
}

void onMqttConnect(bool sessionPresent) {
  g_last_mqtt_connect_ms = millis();
  uint32_t mqttAttemptStartedMs = g_mqtt_connect_attempt_ms;
  uint8_t mqttStallsBeforeConnect = g_mqtt_connect_stall_count;
  uint32_t lastMqttStallMs = g_last_mqtt_connect_stall_ms;
  uint16_t tcpProbeFailBeforeConnect = g_tcp_probe_fail_count;
  g_last_mqtt_rx_any_ms = g_last_mqtt_connect_ms;
  g_mqtt_connect_attempt_ms = 0;
  g_mqtt_connect_in_flight = false;
  g_mqtt_connect_stall_count = 0;
  g_mqtt_reconnect_backoff_ms = MQTT_RECONNECT_BACKOFF_MIN_MS;
  g_tcp_probe_fail_count = 0;
  mqttConsecutiveDisconnects = 0;
  ackFilterPrefix = String("academies/") + academyId + "/ack/";
  String ackTopic = ackFilterPrefix + "+";
  mqtt.subscribe(ackTopic.c_str(), 1);
  todayListTopic = String("academies/") + academyId + "/devices/" + deviceId + "/students_today";
  mqtt.subscribe(todayListTopic.c_str(), 1);
  homeworksTopic = String("academies/") + academyId + "/devices/" + deviceId + "/homeworks";
  mqtt.subscribe(homeworksTopic.c_str(), 1);
  studentInfoTopic = String("academies/") + academyId + "/devices/" + deviceId + "/student_info";
  mqtt.subscribe(studentInfoTopic.c_str(), 1);
  noticeTopic = String("academies/") + academyId + "/devices/" + deviceId + "/notice";
  mqtt.subscribe(noticeTopic.c_str(), 1);
  unboundTopic = String("academies/") + academyId + "/devices/" + deviceId + "/unbound";
  mqtt.subscribe(unboundTopic.c_str(), 1);
  updateTopic = String("academies/") + academyId + "/devices/" + deviceId + "/update";
  mqtt.subscribe(updateTopic.c_str(), 1);
  deviceAckTopic = String("academies/") + academyId + "/devices/" + deviceId + "/ack";
  mqtt.subscribe(deviceAckTopic.c_str(), 1);
  Serial.printf("MQTT connected & subscribed (sessionPresent=%d)\n", sessionPresent ? 1 : 0);
  {
    Preferences prefs;
    prefs.begin("m5cfg", false);
    const bool otaUnbind = prefs.getBool("ota_unbind", false);
    if (otaUnbind) prefs.putBool("ota_unbind", false);
    prefs.end();
    if (otaUnbind) {
      Serial.println("[OTA] finish unbind after update restart");
      fw_publish_unbind();
      ui_port_force_unbind();
    }
  }
  // 배터리 1% 해제가 전원 차단으로 서버에 닿지 않았으면, 재접속 때 학생을 다시 묶기 전에 푼다.
  if (load_bat_unbind_nvs()) {
    Serial.println("[BAT] pending low-battery unbind -> publish before rebind");
    g_restored_binding_guard_active = false;
    g_restored_binding_guard_start_ms = 0;
    g_students_received = false;
    g_first_ui_data_ready = false;
    g_last_list_request_ms = 0;
    fw_publish_unbind();
    portENTER_CRITICAL(&g_hw_mux);
    g_force_unbind_pending = true;
    portEXIT_CRITICAL(&g_hw_mux);
  }
  publish_last_homeworks_sync_status("mqtt_reconnect");

  // [WIFI-DIAG] WiFi 연결 진단을 원격 수집(최초 1회). 무선 상태에서만 재현되는
  // fallback/멈춤 증상의 근본 원인(RSSI 약화/AP 다중/연결 지연)을 확인하기 위함.
  if (!g_wifi_diag_sent) {
    g_wifi_diag_sent = true;
    String diag = g_wifi_diag;
    diag += "mqtt_connect_after_wifi_ms=" + String((unsigned long)(g_last_mqtt_connect_ms - g_wifi_connected_ms)) + "\n";
    if (mqttAttemptStartedMs > 0 && g_last_mqtt_connect_ms >= mqttAttemptStartedMs) {
      diag += "mqtt_connect_attempt_ms=" + String((unsigned long)(g_last_mqtt_connect_ms - mqttAttemptStartedMs)) + "\n";
    }
    diag += "boot_to_mqtt_ms=" + String((unsigned long)(g_last_mqtt_connect_ms - g_wifi_connect_start_ms)) + "\n";
    diag += "connected_ssid=" + WiFi.SSID() + "\n";
    diag += "connected_bssid=" + WiFi.BSSIDstr() + "\n";
    diag += "connected_ch=" + String(WiFi.channel()) + "\n";
    diag += "connected_rssi=" + String((int)WiFi.RSSI()) + "\n";
    diag += "local_ip=" + WiFi.localIP().toString() + "\n";
    diag += "gateway_ip=" + WiFi.gatewayIP().toString() + "\n";
    diag += "subnet=" + WiFi.subnetMask().toString() + "\n";
    diag += "mac=" + WiFi.macAddress() + "\n";
    diag += "mqtt_host=" + String(kMqttHosts[mqttHostIndex]) + "\n";
    diag += "mqtt_port=" + String(MQTT_PORT) + "\n";
    diag += "mqtt_connect_stalls=" + String((unsigned)mqttStallsBeforeConnect) + "\n";
    diag += "last_mqtt_connect_stall_ms=" + String((unsigned long)lastMqttStallMs) + "\n";
    diag += "tcp_probe_ok=" + String(g_last_tcp_probe_ok ? 1 : 0) + "\n";
    diag += "tcp_probe_elapsed_ms=" + String((unsigned long)g_last_tcp_probe_elapsed_ms) + "\n";
    diag += "tcp_probe_fail_count=" + String((unsigned)tcpProbeFailBeforeConnect) + "\n";
    diag += "free_heap=" + String((unsigned)esp_get_free_heap_size()) + "\n";
    String diagTopic = String("academies/") + academyId + "/devices/" + deviceId + "/diag";
    mqtt.publish(diagTopic.c_str(), 1, false, diag.c_str());
    Serial.println("[WIFI-DIAG] published:\n" + diag);
  }

  // Presence (retain)
  {
    DynamicJsonDocument pres(128);
    pres["online"] = true;
    pres["at"] = "";
    String p; serializeJson(pres, p);
    String presTopic = String("academies/") + academyId + "/devices/" + deviceId + "/presence";
    mqtt.publish(presTopic.c_str(), 1, true, p.c_str());
  }
  
  // Request initial data: 바인딩된 학생이 있으면 student_info 요청, 없으면 list_today 요청
  String cmdTopic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  if (studentId.length() > 0) {
    if (g_restored_binding_guard_active && g_restored_binding_guard_start_ms == 0) {
      g_restored_binding_guard_start_ms = millis();
      Serial.printf("[BIND][GUARD] restored binding data wait start sid=%s timeout=%lums\n",
                    studentId.c_str(),
                    (unsigned long)RESTORED_BINDING_DATA_TIMEOUT_MS);
    }
    // bind가 서버에 도달해야 m5_bind_device + m5_record_arrival(등원)이 실행됨. LittleFS 복원만 한 경우 첫 연결에서 bind 필요.
    if (!g_mqtt_bind_announced) {
      Serial.printf("[MQTT] Re-announcing bind (등원/바인딩 동기화) for: %s\n", studentId.c_str());
      fw_publish_bind(studentId.c_str());
    } else {
      Serial.printf("[MQTT] Requesting student_info + list_homeworks for: %s\n", studentId.c_str());
      fw_publish_list_homeworks(studentId.c_str());
    }
    fw_publish_student_info(studentId.c_str());
  } else {
    // 바인딩 없으면 학생 리스트 요청. 응답 수신 추적을 리셋해, 응답이 늦거나
    // 유실되면 loop()의 워치독이 자동 재요청하도록 한다.
    g_students_received = false;
    g_list_diag_sent = false;
    fw_request_list_today();
  }
  
  // Optionally also check for updates once
  {
    DynamicJsonDocument doc(64);
    doc["action"] = "check_update";
    String payload; serializeJson(doc, payload);
    mqtt.publish(cmdTopic.c_str(), 1, false, payload.c_str());
  }
}

void onMqttDisconnect(AsyncMqttClientDisconnectReason reason) {
  // 화면 직접 출력은 async-tcp 스레드에서 LVGL flush와 경합하고,
  // 사용자에게 "MQTT disconnect: 0"이 그대로 노출되므로 제거. 시리얼 로그만 남김.
  Serial.print("MQTT disconnect reason: "); Serial.println((int)reason);
  Serial.printf("[MQTT] disconnect diag wifi=%d ip=%s rssi=%d bssid=%s ch=%d\n",
                WiFi.status() == WL_CONNECTED ? 1 : 0,
                WiFi.localIP().toString().c_str(),
                WiFi.status() == WL_CONNECTED ? (int)WiFi.RSSI() : 0,
                WiFi.status() == WL_CONNECTED ? WiFi.BSSIDstr().c_str() : "-",
                WiFi.status() == WL_CONNECTED ? WiFi.channel() : 0);
  g_mqtt_connect_in_flight = false;
  g_mqtt_connect_attempt_ms = 0;
  // 3초 후 재시도
  nextMqttReconnectMs = millis() + g_mqtt_reconnect_backoff_ms;
  // 짧은 끊김마다 호스트를 바꾸지 않고, 연속 실패가 누적될 때만 라운드로빈
  mqttConsecutiveDisconnects++;
  if (mqttConsecutiveDisconnects >= 3) {
    mqttConsecutiveDisconnects = 0;
    mqttHostIndex = (mqttHostIndex + 1) % (sizeof(kMqttHosts) / sizeof(kMqttHosts[0]));
    Serial.println("[MQTT] rotating host after repeated disconnects");
    configureMqttServer();
  }
}

static void start_mqtt_connect(const char* reason) {
  if (WiFi.status() != WL_CONNECTED) return;
  if (mqtt.connected()) return;
  if (g_mqtt_connect_in_flight) {
    Serial.printf("[MQTT] connect skipped; already in flight (%s, age=%lums)\n",
                  reason ? reason : "?",
                  g_mqtt_connect_attempt_ms > 0 ? (unsigned long)(millis() - g_mqtt_connect_attempt_ms) : 0UL);
    return;
  }
  const char* host = kMqttHosts[mqttHostIndex];
  {
    WiFiClient probe;
    probe.setTimeout(MQTT_TCP_PROBE_TIMEOUT_MS);
    uint32_t t0 = millis();
    bool tcpOk = probe.connect(host, MQTT_PORT, MQTT_TCP_PROBE_TIMEOUT_MS);
    uint32_t elapsed = millis() - t0;
    probe.stop();
    g_last_tcp_probe_ok = tcpOk;
    g_last_tcp_probe_ms = millis();
    g_last_tcp_probe_elapsed_ms = elapsed;
    if (tcpOk) {
      Serial.printf("[MQTT][TCP-PROBE] ok host=%s:%u elapsed=%lums ip=%s rssi=%d\n",
                    host,
                    (unsigned)MQTT_PORT,
                    (unsigned long)elapsed,
                    WiFi.localIP().toString().c_str(),
                    (int)WiFi.RSSI());
    } else {
      g_tcp_probe_fail_count++;
      Serial.printf("[MQTT][TCP-PROBE] fail host=%s:%u elapsed=%lums fails=%u ip=%s rssi=%d bssid=%s ch=%d\n",
                    host,
                    (unsigned)MQTT_PORT,
                    (unsigned long)elapsed,
                    (unsigned)g_tcp_probe_fail_count,
                    WiFi.localIP().toString().c_str(),
                    (int)WiFi.RSSI(),
                    WiFi.BSSIDstr().c_str(),
                    WiFi.channel());
      nextMqttReconnectMs = millis() + g_mqtt_reconnect_backoff_ms;
      g_mqtt_reconnect_backoff_ms = min(g_mqtt_reconnect_backoff_ms * 2, MQTT_RECONNECT_BACKOFF_MAX_MS);
      if (g_tcp_probe_fail_count > 0 && (g_tcp_probe_fail_count % 3) == 0) {
        Serial.println("[MQTT][TCP-PROBE] repeated failures -> keep WiFi, retry TCP with backoff");
      }
      update_boot_status_ui(true);
      return;
    }
  }
  g_mqtt_connect_in_flight = true;
  g_mqtt_connect_attempt_ms = millis();
  mqtt.connect();
  Serial.printf("[MQTT] connecting (%s)\n", reason ? reason : "?");
}

static void handle_mqtt_connect_stall(uint32_t now) {
  if (WiFi.status() != WL_CONNECTED) {
    g_mqtt_connect_in_flight = false;
    g_mqtt_connect_attempt_ms = 0;
    return;
  }
  if (mqtt.connected() || !g_mqtt_connect_in_flight || g_mqtt_connect_attempt_ms == 0) return;

  uint32_t ageMs = (now >= g_mqtt_connect_attempt_ms) ? (now - g_mqtt_connect_attempt_ms) : 0;
  if (ageMs < MQTT_CONNECT_STALL_MS) return;

  g_mqtt_connect_stall_count++;
  g_last_mqtt_connect_stall_ms = now;
  Serial.printf("[MQTT][CONNECT-STALL] age=%lums stalls=%u -> reset mqtt client, retry in %lums\n",
                (unsigned long)ageMs,
                (unsigned)g_mqtt_connect_stall_count,
                (unsigned long)g_mqtt_reconnect_backoff_ms);
  Serial.printf("[MQTT][CONNECT-STALL] wifi ip=%s rssi=%d bssid=%s ch=%d host=%s:%u\n",
                WiFi.localIP().toString().c_str(),
                (int)WiFi.RSSI(),
                WiFi.BSSIDstr().c_str(),
                WiFi.channel(),
                kMqttHosts[mqttHostIndex],
                (unsigned)MQTT_PORT);

  mqtt.disconnect(true);
  g_mqtt_connect_in_flight = false;
  g_mqtt_connect_attempt_ms = 0;
  nextMqttReconnectMs = now + g_mqtt_reconnect_backoff_ms;
  g_mqtt_reconnect_backoff_ms = min(g_mqtt_reconnect_backoff_ms * 2, MQTT_RECONNECT_BACKOFF_MAX_MS);

  // WiFi 재협상은 사용 중 화면을 계속 흔들어 더 나쁜 체감을 만든다.
  // 연결 경로가 막혔더라도 WiFi는 유지하고 MQTT/TCP만 백오프로 재시도한다.
  if (g_mqtt_connect_stall_count >= 3) {
    Serial.println("[MQTT][CONNECT-STALL] repeated stalls -> keep WiFi, retry MQTT with backoff");
    g_mqtt_connect_stall_count = 0;
  }
}

// AsyncMqttClient의 payload는 널 종료가 보장되지 않으므로 len 만큼만 읽는다.
static void append_mqtt_payload(String& dst, const char* payload, size_t len) {
  if (!payload || len == 0) return;
  dst.reserve(dst.length() + len + 1);
  for (size_t i = 0; i < len; ++i) dst += payload[i];
}

void onMqttMessage(char* topic, char* payload, AsyncMqttClientMessageProperties properties, size_t len, size_t index, size_t total) {
  (void)properties; (void)index; (void)total;
  String t = String(topic);
  const uint32_t nowMs = millis();
  g_last_mqtt_rx_any_ms = nowMs;
  Serial.print("MSG "); Serial.print(t); Serial.print(" len="); Serial.println((int)len);
  if (t.startsWith(ackFilterPrefix)) {
    g_last_mqtt_rx_ack_ms = nowMs;
    String body; body.reserve(len + 1);
    for (size_t i = 0; i < len; ++i) body += (char)payload[i];
    Serial.print("ACK: "); Serial.println(body);
  }
  if (t == deviceAckTopic) {
    static String da_acc;
    static size_t da_expected = 0;
    static size_t da_received = 0;
    if (index == 0) {
      da_acc.remove(0);
      da_acc.reserve(total ? total : (len + 256));
      da_expected = total ? total : len;
      da_received = 0;
    }
    append_mqtt_payload(da_acc, payload, len);
    da_received += len;
    if (total && da_received < total) { return; }
    g_last_mqtt_rx_ack_ms = nowMs;
    Serial.print("DEV_ACK: "); Serial.println(da_acc);
    handle_group_transition_device_ack(da_acc.c_str());
    ui_port_on_device_ack_json(da_acc.c_str());
    {
      StaticJsonDocument<256> ackDoc;
      if (deserializeJson(ackDoc, da_acc.c_str()) == DeserializationError::Ok) {
        const char* ackAction = ackDoc["action"] | "";
        if (strcmp(ackAction, "unbind") == 0 && (ackDoc["ok"] | false)) {
          if (load_bat_unbind_nvs()) persist_bat_unbind_nvs(false);
        }
        if (strcmp(ackAction, "bind") == 0) {
          bool ok = ackDoc["ok"] | false;
          const char* reason = ackDoc["reason"] | "";
          int attempts_left = ackDoc["attempts_left"] | -1;
          int locked_seconds = ackDoc["locked_seconds"] | -1;
          // Defer UI work to loop() (LVGL thread) — see g_bind_ack_pending notes.
          portENTER_CRITICAL(&g_hw_mux);
          g_bind_ack_ok = ok;
          strncpy(g_bind_ack_reason, reason ? reason : "", sizeof(g_bind_ack_reason) - 1);
          g_bind_ack_reason[sizeof(g_bind_ack_reason) - 1] = '\0';
          g_bind_ack_attempts_left = attempts_left;
          g_bind_ack_locked_seconds = locked_seconds;
          g_bind_ack_pending = true;
          portEXIT_CRITICAL(&g_hw_mux);
        }
      }
    }
    da_acc.remove(0);
  }
  if (t == todayListTopic) {
    static String acc; static size_t expected = 0; static size_t received = 0;
    if (index == 0) { acc.remove(0); acc.reserve(total ? total : (len + 512)); expected = total ? total : len; received = 0; }
    append_mqtt_payload(acc, payload, len);
    received += len;
    Serial.printf("students_today chunk: idx=%u len=%u total=%u recv=%u\n", (unsigned)index, (unsigned)len, (unsigned)total, (unsigned)received);
    if (total && received < total) { return; }
    // Defer parse + UI render to loop() (LVGL thread).
    g_students_payload.publish(acc);
    acc.remove(0);
  }
  if (t == homeworksTopic) {
    static String hw_acc; static size_t hw_expected = 0; static size_t hw_received = 0;
    if (index == 0) { hw_acc.remove(0); hw_acc.reserve(total ? total : (len + 512)); hw_expected = total ? total : len; hw_received = 0; }
    append_mqtt_payload(hw_acc, payload, len);
    hw_received += len;
    if (total && hw_received < total) { return; }
    g_hw_payload.publish(hw_acc);
    g_last_mqtt_rx_homeworks_ms = nowMs;
    Serial.printf("[M5SYNC][rx] device=%s student=%s len=%u\n",
                  deviceId.c_str(),
                  studentId.c_str(),
                  (unsigned)hw_acc.length());
    hw_acc.remove(0);
  }
  if (t == updateTopic) {
    if (!ota_schedule_from_payload(reinterpret_cast<const uint8_t*>(payload), len)) {
      String body; body.reserve(len + 1);
      for (size_t i = 0; i < len; ++i) body += (char)payload[i];
      Serial.print("UPDATE resp: "); Serial.println(body);
    }
  }
  if (t == noticeTopic) {
    String body;
    append_mqtt_payload(body, payload, len);
    DynamicJsonDocument doc(192);
    if (!deserializeJson(doc, body) && doc.containsKey("text")) {
      const char* text = doc["text"] | "";
      if (text[0]) ui_port_queue_notice(text);
    }
  }
  if (t == studentInfoTopic) {
    static String info_acc;
    static size_t info_received = 0;
    if (index == 0) {
      info_acc.remove(0);
      info_acc.reserve(total ? total : (len + 512));
      info_received = 0;
    }
    append_mqtt_payload(info_acc, payload, len);
    info_received += len;
    g_last_mqtt_rx_student_info_ms = nowMs;
    if (total && info_received < total) return;
    Serial.printf("[AVATAR][rx] len=%u total=%u heap=%u\n",
                  (unsigned)info_acc.length(),
                  (unsigned)total,
                  (unsigned)ESP.getFreeHeap());
    g_student_info_payload.publish(info_acc);
    info_acc.remove(0);
  }
  if (t == unboundTopic) {
    Serial.println("[MQTT] unbound received – returning to student list");
    // Defer local-state clear + UI unbind to loop() (LVGL thread).
    portENTER_CRITICAL(&g_hw_mux);
    g_force_unbind_pending = true;
    portEXIT_CRITICAL(&g_hw_mux);
  }
}

void sendCommand(const char* action, const char* itemId) {
  Serial.printf("[CMD] >>> sendCommand action=%s itemId=%s heap=%u\n", action, itemId, (unsigned)esp_get_free_heap_size());
  DynamicJsonDocument doc(256);
  doc["action"] = action;
  doc["academy_id"] = academyId;
  doc["student_id"] = studentId;
  doc["item_id"] = itemId;
  doc["idempotency_key"] = String((uint32_t)esp_random(), HEX);
  doc["at"] = "";
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/students/" + studentId + "/homework/" + itemId + "/command";
  Serial.printf("[CMD] publish topic=%s len=%d\n", topic.c_str(), (int)payload.length());
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
  Serial.println("[CMD] <<< sendCommand done");
}

// ===== UI publish bridge implementations =====
// bind ack 성공 후에만 로컬 바인딩 상태를 확정한다 (NVS + LittleFS).
void fw_commit_bind(const char* studentIdArg) {
  if (!studentIdArg || !*studentIdArg) return;
  studentId = studentIdArg; // track bound student on device
  persist_bat_unbind_nvs(false);
  persist_student_id_nvs(studentId);
  persist_bind_date_nvs(current_kst_yyyymmdd());

  // LittleFS에 바인딩된 학생 ID 저장 (재시작 후 복원용)
  if (LittleFS.begin(true)) {
    File f = LittleFS.open("/student_id.txt", "w");
    if (f) {
      f.print(studentIdArg);
      f.close();
      Serial.printf("[BIND] Saved student_id: %s\n", studentIdArg);
    }
    LittleFS.end();
  }
  g_mqtt_bind_announced = true;
}

// 재접속 재announce 전용: 이미 바인딩된 학생을 서버에 다시 알림 (서버는 same-device를 ok로 처리)
void fw_publish_bind(const char* studentIdArg) {
  if (!studentIdArg || !*studentIdArg) return;
  fw_commit_bind(studentIdArg);

  DynamicJsonDocument doc(128);
  doc["action"] = "bind";
  doc["student_id"] = studentIdArg;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

// 인터랙티브 로그인: 로컬 상태를 바꾸지 않고 bind 커맨드만 발행. ack 성공 시 fw_commit_bind로 확정.
void fw_request_bind(const char* studentIdArg, const char* pin) {
  if (!studentIdArg || !*studentIdArg) return;
  DynamicJsonDocument doc(192);
  doc["action"] = "bind";
  doc["student_id"] = studentIdArg;
  if (pin && *pin) doc["pin"] = pin;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
  Serial.printf("[BIND] request bind (await ack) student=%s pin=%s\n", studentIdArg, (pin && *pin) ? "set" : "none");
}

void fw_publish_unbind(bool print_notice) {
  DynamicJsonDocument doc(160);
  doc["action"] = "unbind";
  doc["student_id"] = studentId;
  if (print_notice) doc["print_notice"] = true;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
  fw_clear_local_binding_state();
  Serial.println("[UNBIND] local binding cleared after publish");
}

void fw_prepare_update_restart(void) {
  Preferences prefs;
  prefs.begin("m5cfg", false);
  prefs.putBool("ota_unbind", true);
  prefs.end();
  Serial.println("[OTA] unbind before update restart");
  fw_publish_unbind();
  delay(400);
}

// 바인딩을 당일까지만 유지: 날짜가 바뀌면 자동으로 서버 unbind + 등원 리스트 복귀.
// 서버에 unbind를 확실히 전달하기 위해 MQTT 연결 상태에서만 정리한다.
static void handle_bind_day_expiry(uint32_t nowTick) {
  if (studentId.length() == 0) return;
  if (!mqtt.connected()) return;
  if (g_last_bind_day_check_ms != 0 && (nowTick - g_last_bind_day_check_ms) < BIND_DAY_CHECK_INTERVAL_MS) return;
  g_last_bind_day_check_ms = nowTick;

  uint32_t today = current_kst_yyyymmdd();
  if (today == 0) return; // 시간 미동기화

  uint32_t bindDate = load_bind_date_nvs();
  if (bindDate == 0) {
    // 구버전/시간 미동기 상태에서 저장된 바인딩 -> 오늘로 채택(오탐 방지)
    persist_bind_date_nvs(today);
    return;
  }
  if (bindDate != today) {
    Serial.printf("[BIND][DAY] stale binding %lu != today %lu -> auto unbind\n",
                  (unsigned long)bindDate, (unsigned long)today);
    g_students_received = false;
    g_first_ui_data_ready = false;
    g_last_list_request_ms = 0;
    g_restored_binding_guard_active = false;
    g_restored_binding_guard_start_ms = 0;
    fw_publish_unbind();
    ui_port_force_unbind();
  }
}

// 방전으로 전원이 끊기기 전에 바인딩을 푼다. bat_unbind를 먼저 남기고
// 로컬 기록을 지운다. 서버 해제가 확인되기 전에는 표시를 유지해 다음 접속에서 다시 보낸다.
// 잔량 측정이 한 번 튀는 것만으로 풀리지 않게, 외부 전원이 없는 1% 이하가 5초 간격으로 두 번일 때 실행한다.
static const uint32_t LOW_BAT_CHECK_MS = 5000;
static const int LOW_BAT_UNBIND_LEVEL = 1;

// 고장난 배터리는 충전 전류가 없어 isCharging()이 꺼진 채 USB로만 켜진다.
// Core2는 USB가 VBUS, 어댑터 단자가 ACIN이다. 둘 중 하나라도 있으면 해제하지 않는다.
static bool external_power_present() {
  if (M5.Power.isCharging() == m5::Power_Class::is_charging) return true;
#if !defined(CFG_BOARD_STOPWATCH)
  return M5.Power.Axp192.isVBUS() || M5.Power.Axp192.isACIN();
#else
  return false;
#endif
}

static void handle_low_battery_unbind(uint32_t nowTick) {
  static uint32_t lastMs = 0;
  static uint8_t lowStreak = 0;
  if (studentId.length() == 0) {
    lowStreak = 0;
    return;
  }
  if (lastMs != 0 && (nowTick - lastMs) < LOW_BAT_CHECK_MS) return;
  lastMs = nowTick;

  int32_t raw = M5.Power.getBatteryLevel();
  if (raw < 0 || raw > 100 || external_power_present() || raw > LOW_BAT_UNBIND_LEVEL) {
    lowStreak = 0;
    return;
  }
  if (lowStreak < 255) lowStreak++;
  Serial.printf("[BAT] low level=%ld streak=%u\n", (long)raw, (unsigned)lowStreak);
  if (lowStreak < 2) return;

  Serial.printf("[BAT] auto unbind at %ld%%\n", (long)raw);
  persist_bat_unbind_nvs(true);
  g_students_received = false;
  g_first_ui_data_ready = false;
  g_last_list_request_ms = 0;
  g_restored_binding_guard_active = false;
  g_restored_binding_guard_start_ms = 0;
  fw_publish_unbind();
  ui_port_force_unbind();
  ui_port_queue_notice(u8"배터리가 부족해 연결을 끊었어요");
  lowStreak = 0;
}

void fw_publish_student_info(const char* studentIdArg) {
  if (!studentIdArg || !*studentIdArg) return;
  DynamicJsonDocument doc(128);
  doc["action"] = "student_info";
  doc["student_id"] = studentIdArg;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

void fw_publish_set_avatar(const char* kind, const char* emoji, int style, const char* url) {
  if (!kind || !*kind || studentId.length() == 0) return;
  DynamicJsonDocument doc(512);
  doc["action"] = "set_avatar";
  doc["student_id"] = studentId;
  doc["kind"] = kind;
  if (emoji && emoji[0]) doc["emoji"] = emoji;
  doc["style"] = style;
  if (url && url[0]) doc["url"] = url;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

void fw_publish_set_planned_departure(int hour, int minute) {
  if (studentId.length() == 0) return;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return;
  DynamicJsonDocument doc(192);
  doc["action"] = "set_planned_departure";
  doc["student_id"] = studentId;
  doc["hour"] = hour;
  doc["minute"] = minute;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

void fw_publish_list_homeworks(const char* studentIdArg) {
  if (!studentIdArg || !*studentIdArg) return;
  DynamicJsonDocument doc(128);
  doc["action"] = "list_homeworks";
  doc["student_id"] = studentIdArg;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

void fw_publish_homework_action(const char* action, const char* itemId) {
  if (!action || !*action || !itemId || !*itemId) return;
  DynamicJsonDocument doc(256);
  doc["action"] = action;
  doc["academy_id"] = academyId;
  doc["student_id"] = studentId;
  doc["item_id"] = itemId;
  doc["idempotency_key"] = String((uint32_t)esp_random(), HEX);
  doc["at"] = "";
  doc["updated_by"] = studentId;
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/students/" + studentId + "/homework/" + itemId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

bool fw_publish_group_transition(const char* groupId, int from_phase) {
  if (!groupId || !*groupId || !studentId.length()) return false;

  const bool useV2 = is_group_cmd_v2_enabled();
  const uint32_t nowMs = millis();
  if (useV2 && should_block_group_transition(groupId, nowMs)) {
    Serial.printf(
        "[GROUP_CMD_V2] blocked duplicate group=%s pending=%d lock_until=%lu\n",
        groupId,
        g_group_transition_pending ? 1 : 0,
        (unsigned long)g_group_transition_lock_until_ms);
    return false;
  }

  DynamicJsonDocument doc(320);
  doc["action"] = "group_transition";
  doc["academy_id"] = academyId;
  doc["student_id"] = studentId;
  doc["item_id"] = "GROUP";
  doc["group_id"] = groupId;
  if (from_phase > 0) doc["from_phase"] = from_phase;
  doc["at"] = "";
  doc["updated_by"] = studentId;

  String topic;
  String requestId;
  if (useV2) {
    requestId = make_group_transition_request_id(groupId);
    doc["request_id"] = requestId;
    doc["idempotency_key"] = requestId;
    topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  } else {
    doc["idempotency_key"] = String((uint32_t)esp_random(), HEX);
    topic = String("academies/") + academyId + "/students/" + studentId + "/homework/GROUP/command";
  }

  String payload;
  serializeJson(doc, payload);
  uint16_t pkt = mqtt.publish(topic.c_str(), 1, false, payload.c_str());
  if (pkt == 0) {
    Serial.printf("[GROUP_CMD_V2] publish failed group=%s topic=%s\n", groupId, topic.c_str());
    return false;
  }

  if (useV2) {
    g_group_transition_pending = true;
    g_group_transition_pending_group_id = groupId;
    g_group_transition_pending_request_id = requestId;
    g_group_transition_pending_since_ms = nowMs;
    set_group_transition_lock(groupId, nowMs);
    Serial.printf(
        "[GROUP_CMD_V2] sent request_id=%s group=%s phase=%d packet=%u\n",
        requestId.c_str(),
        groupId,
        from_phase,
        (unsigned)pkt);
  }

  return true;
}

bool fw_publish_pause_all() {
  if (!studentId.length()) return false;
  DynamicJsonDocument doc(192);
  doc["action"] = "pause_all";
  doc["academy_id"] = academyId;
  doc["student_id"] = studentId;
  doc["item_id"] = "ALL";
  doc["idempotency_key"] = String((uint32_t)esp_random(), HEX);
  doc["at"] = "";
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/students/" + studentId + "/homework/ALL/command";
  return mqtt.publish(topic.c_str(), 1, false, payload.c_str()) != 0;
}

void fw_publish_raise_question() {
  if (!studentId.length()) return;
  DynamicJsonDocument doc(192);
  doc["action"] = "raise_question";
  doc["academy_id"] = academyId;
  doc["student_id"] = studentId;
  String payload;
  serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

void fw_publish_create_descriptive_writing() {
  if (!studentId.length()) return;
  DynamicJsonDocument doc(192);
  doc["action"] = "create_descriptive_writing";
  doc["academy_id"] = academyId;
  doc["student_id"] = studentId;
  String payload;
  serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

static void publish_last_homeworks_sync_status(const char* reason) {
  if (!mqtt.connected() || !g_has_homeworks_sync_state ||
      !g_last_homeworks_sync_fp[0]) {
    return;
  }
  DynamicJsonDocument doc(320);
  doc["type"] = "homeworks_apply";
  doc["ok"] = true;
  doc["device_id"] = deviceId;
  doc["student_id"] = studentId;
  doc["sync_seq"] = g_last_homeworks_sync_seq;
  doc["sync_fp"] = g_last_homeworks_sync_fp;
  doc["source"] = g_last_homeworks_sync_source;
  doc["group_count"] = g_last_homeworks_group_count;
  doc["report_reason"] = reason ? reason : "status";
  doc["at"] = "";

  String payload;
  serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/sync_ack";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
  g_last_homeworks_sync_status_ms = millis();
  Serial.printf("[M5SYNC][ack] device=%s student=%s sync_seq=%lu sync_fp=%s groups=%u reason=%s\n",
                deviceId.c_str(),
                studentId.c_str(),
                (unsigned long)g_last_homeworks_sync_seq,
                g_last_homeworks_sync_fp,
                g_last_homeworks_group_count,
                reason ? reason : "status");
}

static void publish_homeworks_sync_ack(JsonObject meta, unsigned int groupCount) {
  const char* syncFp = meta["sync_fp"] | "";
  if (!syncFp || !syncFp[0]) return;
  g_last_homeworks_sync_seq = meta["sync_seq"] | 0;
  snprintf(g_last_homeworks_sync_fp, sizeof(g_last_homeworks_sync_fp), "%s", syncFp);
  snprintf(
      g_last_homeworks_sync_source,
      sizeof(g_last_homeworks_sync_source),
      "%s",
      (const char*)(meta["source"] | ""));
  g_last_homeworks_group_count = groupCount;
  g_has_homeworks_sync_state = true;
  publish_last_homeworks_sync_status("apply");
}

// OTA 다운로드는 loop()를 수 분간 점유하므로 그동안 워치독 감시에서 제외한다.
void fw_watchdog_pause() { esp_task_wdt_delete(NULL); }
void fw_watchdog_resume() { esp_task_wdt_add(NULL); esp_task_wdt_reset(); }

void fw_publish_check_update() {
  DynamicJsonDocument doc(64);
  doc["action"] = "check_update";
  String payload; serializeJson(doc, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
}

void fw_publish_list_today() {
  DynamicJsonDocument cmd(64);
  cmd["action"] = "list_today";
  String payload; serializeJson(cmd, payload);
  String topic = String("academies/") + academyId + "/devices/" + deviceId + "/command";
  mqtt.publish(topic.c_str(), 1, false, payload.c_str());
  Serial.println("[MQTT] Requested list_today (manual)");
}

void setup() {
  auto cfg = M5.config();
#ifdef CFG_BOARD_STOPWATCH
  cfg.fallback_board = m5::board_t::board_M5StopWatch;
#endif
  M5.begin(cfg);
  M5.Display.setTextSize(2);
  Serial.begin(115200);
  Serial.printf("[FW] version=%s\n", FIRMWARE_VERSION);
  g_ota_boot = ota_has_pending_update();

  if (g_loop_stage_magic == LOOP_STAGE_MAGIC) {
    Serial.printf("[WDT] previous run: last loop stage=%lu ui stage=%lu reset_reason=%d\n",
                  (unsigned long)g_loop_stage, (unsigned long)g_ui_stage,
                  (int)esp_reset_reason());
  }
  g_loop_stage_magic = LOOP_STAGE_MAGIC;
  g_loop_stage = 0;
  g_ui_stage = 0;
  esp_task_wdt_init(LOOP_WDT_TIMEOUT_S, true);
  esp_task_wdt_add(NULL);

  // NVS에서 device_id 로드 (OTA 후에도 유지)
  {
    Preferences prefs;
    prefs.begin("m5cfg", false);
#ifdef PROVISION_DEVICE_ID
    // USB 업로드: CFG_DEVICE_ID로 NVS를 강제 갱신
    deviceId = CFG_DEVICE_ID;
    prefs.putString("device_id", deviceId);
    Serial.printf("[NVS] device_id provisioned: %s\n", deviceId.c_str());
#else
    // OTA 업로드: NVS에서 읽기 (없으면 CFG_DEVICE_ID 폴백)
    String stored = prefs.getString("device_id", "");
    if (stored.length() > 0) {
      deviceId = stored;
      Serial.printf("[NVS] device_id loaded: %s\n", deviceId.c_str());
    } else {
      deviceId = CFG_DEVICE_ID;
      prefs.putString("device_id", deviceId);
      Serial.printf("[NVS] device_id fallback: %s\n", deviceId.c_str());
    }
#endif
    prefs.end();
  }
  {
    String restoredStudentId = load_student_id_nvs();
    if (restoredStudentId.length() > 0) {
      studentId = restoredStudentId;
      g_mqtt_bind_announced = false;
      g_restored_binding_guard_active = true;
      g_restored_binding_guard_start_ms = 0;
      Serial.printf("[NVS] restored student_id: %s\n", studentId.c_str());
    }
  }

  initLvgl();
  ui_port_show_boot_status();
  if (!g_ota_boot) {
    char ver_line[40];
    snprintf(ver_line, sizeof(ver_line), "버전 %s", FIRMWARE_VERSION);
    ui_port_update_boot_status(ver_line, 5);
    uint32_t shown = millis();
    uint32_t tick_mark = shown;
    while (millis() - shown < 3000) {
      uint32_t now = millis();
      lv_tick_inc(now - tick_mark);
      tick_mark = now;
      lv_timer_handler();
      delay(20);
    }
  }
  ui_port_update_boot_status(g_ota_boot ? u8"업데이트 중입니다" : u8"WiFi 연결 준비 중...", 10);
  lv_timer_handler();
  // 영문 기본 폰트 사용 (한글 비표시 깨짐 방지). 한글 폰트는 추후 내장 폰트로 교체 예정
  M5.Display.setFont(&fonts::Font0);
  // 2.4GHz만 사용, 채널 자동
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);
  WiFi.setAutoReconnect(true);
  // 채널 12/13 사용을 위해 국가 코드 설정 (KR)
  wifi_country_t kr = {"KR", 1, 13, WIFI_COUNTRY_POLICY_AUTO};
  esp_wifi_set_country(&kr);
  // SSID가 한글인 경우도 안전하게 스캔 후 채널로 접속 시도
  int targetChannel = 0;
  const char* configuredSsid = WIFI_SSID;
  const char* fallbackUtf8Ssid = u8"정현"; // UTF-8 리터럴(플래그 인코딩 이슈 대비)
  const char* ssidToUse = configuredSsid;
  bool foundMatch = false;
  uint8_t targetBssid[6] = {0};
  g_wifi_connect_start_ms = millis();
  int targetRssi = 0;
  {
    Serial.println("WiFi scanning...");
    ui_port_update_boot_status(g_ota_boot ? u8"업데이트 중입니다" : u8"WiFi 검색 중...", 15);
    lv_timer_handler();
    int n = WiFi.scanNetworks();
    g_wifi_diag += "scan_nets=" + String(n) + "\n";
    for (int i = 0; i < n; ++i) {
      String s = WiFi.SSID(i);
      int ch = WiFi.channel(i);
      int rssi = WiFi.RSSI(i);
      if (i < 6) { Serial.printf("%d) %s (ch%d rssi%d)\n", i + 1, s.c_str(), ch, rssi); }
      // 진단: 스캔된 AP 목록(최대 12개) — 단일/다중 AP, 신호세기 확인용
      if (i < 12) {
        g_wifi_diag += "ap[" + String(i) + "]=" + s + " ch" + String(ch) + " rssi" + String(rssi) + "\n";
      }
      // 같은 SSID가 여러 개여도 RSSI가 가장 강한 AP를 선택(약한 AP 고정으로 인한 첫 연결 실패 방지)
      if (s == String(configuredSsid) || s == String(fallbackUtf8Ssid)) {
        if (!foundMatch || rssi > targetRssi) {
          targetChannel = ch; ssidToUse = (s == String(configuredSsid)) ? configuredSsid : fallbackUtf8Ssid;
          foundMatch = true; targetRssi = rssi; memcpy(targetBssid, WiFi.BSSID(i), 6);
        }
      }
    }
    WiFi.scanDelete();
  }
  g_wifi_diag += "first_attempt ssid=" + String(ssidToUse) + " ch" + String(targetChannel) + " rssi" + String(targetRssi) + " matched=" + String(foundMatch ? 1 : 0) + "\n";
  if (targetChannel > 0) {
    if (foundMatch) {
      WiFi.begin(ssidToUse, WIFI_PASS, targetChannel, targetBssid);
    } else {
      WiFi.begin(ssidToUse, WIFI_PASS, targetChannel);
    }
  } else {
    WiFi.begin(ssidToUse, WIFI_PASS);
  }

  uint32_t start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 8000) {
    update_boot_status_ui(true);
    lv_timer_handler();
    delay(200);
  }
  g_wifi_diag += "first_result connected=" + String(WiFi.status() == WL_CONNECTED ? 1 : 0) + " elapsed_ms=" + String((unsigned long)(millis() - start)) + " status=" + String((int)WiFi.status()) + "\n";

  // Fallback: SSID 인코딩 문제로 실패 시, 스캔 결과를 이용해 순차 접속 시도
  if (WiFi.status() != WL_CONNECTED) {
    g_wifi_diag += "fallback entered=1\n";
    M5.Display.println("Fallback connect trials...");
    int n2 = WiFi.scanNetworks();
    for (int i = 0; i < n2; ++i) {
      String ss = WiFi.SSID(i);
      int ch = WiFi.channel(i);
      const uint8_t* bssid = WiFi.BSSID(i);
      M5.Display.printf("Try %d: %s (ch%d)\n", i + 1, ss.c_str(), ch);
      WiFi.begin(ss.c_str(), WIFI_PASS, ch, bssid);
      uint32_t t0 = millis();
      while (WiFi.status() != WL_CONNECTED && millis() - t0 < 6000) {
        update_boot_status_ui(true);
        lv_timer_handler();
        delay(200);
      }
      g_wifi_diag += "fallback_try[" + String(i) + "]=" + ss + " connected=" + String(WiFi.status() == WL_CONNECTED ? 1 : 0) + "\n";
      if (WiFi.status() == WL_CONNECTED) break;
    }
    WiFi.scanDelete();
  }
  g_wifi_connected_ms = millis();
  if (WiFi.status() == WL_CONNECTED) {
    fw_watchdog_pause();
    if (!ota_apply_pending_update()) g_ota_boot = false;
    fw_watchdog_resume();
  }
  if (WiFi.status() == WL_CONNECTED) {
    g_wifi_diag += "final connected=1 rssi=" + String((int)WiFi.RSSI()) + " total_ms=" + String((unsigned long)(g_wifi_connected_ms - g_wifi_connect_start_ms)) + "\n";
  } else {
    g_wifi_diag += "final connected=0 total_ms=" + String((unsigned long)(g_wifi_connected_ms - g_wifi_connect_start_ms)) + "\n";
  }
  update_boot_status_ui(true);
  lv_timer_handler();
  configureMqttServer();
  mqtt.setKeepAlive(30);
  mqtt.setCleanSession(true);
  mqtt.onConnect(onMqttConnect);
  mqtt.onDisconnect(onMqttDisconnect);
  mqtt.onMessage(onMqttMessage);
  // 고유 clientId는 최초 연결 전에 설정해야 함(브로커 즉시 종료 방지)
  // setClientId()는 포인터만 저장(_clientId = clientId)하고 복사하지 않으므로
  // 버퍼 수명이 프로그램 전체여야 한다. 지역 변수로 두면 setup() 종료/재연결 시
  // 스택이 덮여 clientId가 깨지고("2","U" 등), 같은 깨진 값을 가진 기기끼리
  // session takeover 핑퐁이 발생해 등원 리스트를 못 불러오는 버그가 생긴다.
  static char cid[40];
  {
    uint64_t mac = ESP.getEfuseMac();
    snprintf(cid, sizeof(cid), "m5-%llx", (unsigned long long)mac);
    mqtt.setClientId(cid);
    Serial.print("ClientId: "); Serial.println(cid);
  }
  // LWT: offline retained (버퍼에 영속 저장하여 수명 문제 방지)
  snprintf(willPayloadBuf, sizeof(willPayloadBuf), "{\"online\":false,\"at\":\"\"}");
  snprintf(willTopicBuf, sizeof(willTopicBuf), "academies/%s/devices/%s/presence", academyId.c_str(), deviceId.c_str());
  mqtt.setWill(willTopicBuf, 1, true, willPayloadBuf, strlen(willPayloadBuf));
  start_mqtt_connect("setup");
  update_boot_status_ui(true);
  Serial.print("WiFi connected, IP: "); Serial.println(WiFi.localIP());
  configTime(9 * 3600, 0, "pool.ntp.org", "time.google.com");
  Serial.println("MQTT connecting...");
  
  screensaver_init(20000);
  screensaver_attach_activity(lv_scr_act());
}

void loop() {
  esp_task_wdt_reset();
  LOOP_STAGE(1);
  M5.update();
  LOOP_STAGE(2);
  screensaver_notify_touch(M5.Touch.getCount() > 0);
  // LVGL ticking
  static uint32_t lastTick = 0;
  uint32_t nowTick = millis();
  lv_tick_inc(nowTick - lastTick);
  lastTick = nowTick;

  // [HB] 진단용 하트비트: loop() 생존 여부로 "멈춤"이 진짜 hang(영구 정지)인지
  // 단순 데이터 대기(렌더는 도는데 변화만 없음)인지 구분한다.
  {
    static uint32_t s_hb_last = 0;
    if (s_hb_last == 0 || (nowTick - s_hb_last) >= 3000) {
      s_hb_last = nowTick;
      Serial.printf("[HB] up=%lus heap=%u sid=%d srecv=%d ready=%d mqtt=%d\n",
                    (unsigned long)(nowTick / 1000),
                    (unsigned)esp_get_free_heap_size(),
                    studentId.length() > 0 ? 1 : 0,
                    g_students_received ? 1 : 0,
                    g_first_ui_data_ready ? 1 : 0,
                    mqtt.connected() ? 1 : 0);
      Serial.flush();
    }
  }

  bool wifiNowConnected = WiFi.status() == WL_CONNECTED;
  if (wifiNowConnected && (!g_wifi_loop_connected || g_wifi_connected_ms == 0)) {
    g_wifi_connected_ms = nowTick;
    g_wifi_loop_connected = true;
    Serial.printf("[WiFi] loop connected ip=%s rssi=%d bssid=%s ch=%d\n",
                  WiFi.localIP().toString().c_str(),
                  (int)WiFi.RSSI(),
                  WiFi.BSSIDstr().c_str(),
                  WiFi.channel());
    if (!mqtt.connected() && nextMqttReconnectMs == 0) {
      nextMqttReconnectMs = nowTick + 1000;
    }
  } else if (!wifiNowConnected && g_wifi_loop_connected) {
    g_wifi_loop_connected = false;
    g_wifi_connected_ms = 0;
    g_mqtt_connect_in_flight = false;
    g_mqtt_connect_attempt_ms = 0;
    nextMqttReconnectMs = nowTick + 5000;
    Serial.println("[WiFi] loop disconnected -> wait for reconnect");
  }
  LOOP_STAGE(3);
  update_boot_status_ui(false);

  LOOP_STAGE(4);
  // homeworks 토픽은 단일 슬롯에 덮어쓰기 → 처리 중·직후에 또 도착한 페이로드를 같은 루프에서 연속 소비
  for (int hw_drain = 0; hw_drain < 12 && g_hw_payload.pending(); hw_drain++) {
    String* taken = g_hw_payload.take();
    if (!taken) break;
    String json_copy = *taken;
    delete taken;
    if (json_copy.length() == 0) break;
    DynamicJsonDocument doc(json_copy.length() + 4096);
    DeserializationError err = deserializeJson(doc, json_copy.c_str(), json_copy.length());
    if (!err) {
      JsonArray arr = doc["groups"].as<JsonArray>();
      JsonObject meta = doc["meta"].as<JsonObject>();
      const char* syncFp = meta["sync_fp"] | "";
      const char* source = meta["source"] | "";
      const char* metaStudentId = meta["student_id"] | "";
      const unsigned long syncSeq = meta["sync_seq"] | 0;
      Serial.printf("[M5SYNC][apply] device=%s student=%s meta_student=%s sync_seq=%lu sync_fp=%s source=%s groups=%u len=%u\n",
                    deviceId.c_str(),
                    studentId.c_str(),
                    metaStudentId,
                    syncSeq,
                    syncFp,
                    source,
                    (unsigned)arr.size(),
                    (unsigned)json_copy.length());
      ui_port_update_homeworks(arr);
      g_first_ui_data_ready = true;
      g_restored_binding_guard_active = false;
      publish_homeworks_sync_ack(meta, (unsigned)arr.size());
      g_stats_refresh_wanted = true;
    } else {
      Serial.printf("[M5SYNC][parse_error] device=%s student=%s err=%s len=%u\n",
                    deviceId.c_str(),
                    studentId.c_str(),
                    err.c_str(),
                    (unsigned)json_copy.length());
    }
  }

  // Deferred UI work from MQTT (async-tcp) task, run here on the LVGL thread.
  if (g_bind_ack_pending) {
    bool ok; char reason[sizeof(g_bind_ack_reason)]; int attemptsLeft; int lockedSeconds;
    portENTER_CRITICAL(&g_hw_mux);
    ok = g_bind_ack_ok;
    strncpy(reason, g_bind_ack_reason, sizeof(reason));
    reason[sizeof(reason) - 1] = '\0';
    attemptsLeft = g_bind_ack_attempts_left;
    lockedSeconds = g_bind_ack_locked_seconds;
    g_bind_ack_pending = false;
    portEXIT_CRITICAL(&g_hw_mux);
    ui_port_on_bind_ack(ok, reason, attemptsLeft, lockedSeconds);
  }

  LOOP_STAGE(6);
  if (g_students_payload.pending()) {
    String* taken = g_students_payload.take();
    String json_copy;
    if (taken) { json_copy = *taken; delete taken; }
    if (json_copy.length() > 0) {
      DynamicJsonDocument doc(json_copy.length() + 2048);
      DeserializationError err = deserializeJson(doc, json_copy.c_str(), json_copy.length());
      if (err) {
        Serial.print("students_today parse error: "); Serial.println(err.c_str());
      } else {
        JsonArray arr;
        if (doc.containsKey("students") && doc["students"].is<JsonArray>()) {
          arr = doc["students"].as<JsonArray>();
        } else if (doc.is<JsonArray>()) {
          arr = doc.as<JsonArray>();
        } else if (doc.containsKey("items") && doc["items"].is<JsonArray>()) {
          arr = doc["items"].as<JsonArray>();
        } else if (doc.containsKey("data") && doc["data"].is<JsonArray>()) {
          arr = doc["data"].as<JsonArray>();
        }
        Serial.print("students_today count="); Serial.println((int)arr.size());
        ui_port_update_students(arr);
        g_students_received = true;
        g_first_ui_data_ready = true;
        if (!g_list_diag_sent && mqtt.connected()) {
          g_list_diag_sent = true;
          String diag;
          uint32_t nowMs = millis();
          diag += "list_today_received=1\n";
          diag += "list_today_count=" + String((int)arr.size()) + "\n";
          if (g_last_list_request_ms > 0 && nowMs >= g_last_list_request_ms) {
            diag += "list_today_after_request_ms=" + String((unsigned long)(nowMs - g_last_list_request_ms)) + "\n";
          }
          diag += "list_today_after_mqtt_ms=" + String(g_last_mqtt_connect_ms > 0 && nowMs >= g_last_mqtt_connect_ms ? (unsigned long)(nowMs - g_last_mqtt_connect_ms) : 0UL) + "\n";
          String diagTopic = String("academies/") + academyId + "/devices/" + deviceId + "/diag";
          mqtt.publish(diagTopic.c_str(), 1, false, diag.c_str());
          Serial.println("[LIST-DIAG] published:\n" + diag);
        }
      }
    }
  }

  if (g_stats_refresh_wanted && studentId.length() > 0 && mqtt.connected()) {
    const uint32_t nowStats = millis();
    if (g_last_stats_refresh_ms == 0 || (nowStats - g_last_stats_refresh_ms) >= STATS_REFRESH_MIN_GAP_MS) {
      g_stats_refresh_wanted = false;
      g_last_stats_refresh_ms = nowStats;
      Serial.println("[STATS] refresh student_info after homeworks update");
      fw_publish_student_info(studentId.c_str());
    }
  }

  LOOP_STAGE(7);
  if (g_student_info_payload.pending()) {
    String* taken = g_student_info_payload.take();
    String json_copy;
    if (taken) { json_copy = *taken; delete taken; }
    bool refresh_avatar = false;
    if (json_copy.length() > 0) {
      const size_t cap = json_copy.length() * 2 + 4096;
      DynamicJsonDocument doc(cap);
      DeserializationError err = deserializeJson(doc, json_copy.c_str(), json_copy.length());
      if (err) {
        Serial.printf("[AVATAR][parse] %s len=%u cap=%u heap=%u\n",
                      err.c_str(),
                      (unsigned)json_copy.length(),
                      (unsigned)cap,
                      (unsigned)ESP.getFreeHeap());
      } else if (doc.containsKey("info")) {
        JsonObject info = doc["info"].as<JsonObject>();
        ui_port_update_student_info(info);
        g_first_ui_data_ready = true;
        g_restored_binding_guard_active = false;
        refresh_avatar = true;
      }
    }
    if (refresh_avatar) ui_port_refresh_welcome_avatar();
  }

  if (g_force_unbind_pending) {
    portENTER_CRITICAL(&g_hw_mux);
    g_force_unbind_pending = false;
    portEXIT_CRITICAL(&g_hw_mux);
    fw_clear_local_binding_state();
    ui_port_force_unbind();
    g_restored_binding_guard_active = false;
    g_restored_binding_guard_start_ms = 0;
  }

  handle_bind_day_expiry(nowTick);
  handle_low_battery_unbind(nowTick);

  if (g_restored_binding_guard_active && studentId.length() > 0
      && !g_first_ui_data_ready && g_restored_binding_guard_start_ms > 0) {
    uint32_t ageMs = (nowTick >= g_restored_binding_guard_start_ms)
        ? (nowTick - g_restored_binding_guard_start_ms)
        : 0;
    if (ageMs >= RESTORED_BINDING_DATA_TIMEOUT_MS) {
      Serial.printf("[BIND][GUARD] restored binding stale %lums -> clear local binding and list_today\n",
                    (unsigned long)ageMs);
      g_restored_binding_guard_active = false;
      g_restored_binding_guard_start_ms = 0;
      g_students_received = false;
      g_first_ui_data_ready = false;
      g_last_list_request_ms = 0;
      fw_clear_local_binding_state();
      ui_port_force_unbind();
    }
  }

  LOOP_STAGE(9);
  lv_timer_handler();
  ui_port_poll_ota_notice();
  ui_port_poll_notices();
  // 첫 데이터(학생 리스트/학생 정보/과제) 수신 전에는 절전 진입을 막아
  // "연결 중" 상태가 빈 화면/꺼진 화면처럼 보이지 않게 한다.
  // PIN 입력 중에는 세이버 전환이 LVGL 입력 전환과 겹치지 않게 유지한다.
  if (!g_first_ui_data_ready || ui_port_is_pin_entry_active()) {
    screensaver_keep_awake();
  }
  LOOP_STAGE(10);
  screensaver_poll();
  screensaver_check_shake();
  
  LOOP_STAGE(11);
  // 확인 알람: 6초마다 0.2초. 시험 종료 알람: 15초 동안 4초마다 짧은 진동 2번.
  static uint32_t lastVibMs = 0;
  static bool vibrationActive = false;
  static uint32_t testVibAnchor = 0;
  static bool testVibArmed = false;
  if (g_should_vibrate_test_end) {
    if (!testVibArmed) {
      testVibAnchor = nowTick;
      testVibArmed = true;
      screensaver_dismiss();
    }
    uint32_t elapsed = nowTick - testVibAnchor;
    if (elapsed >= 15000) {
      if (vibrationActive) M5.Power.setVibration(0);
      vibrationActive = false;
    } else {
      uint32_t inCycle = elapsed % 4000;
      bool on = (inCycle < 200) || (inCycle >= 400 && inCycle < 600);
      if (on && !vibrationActive) screensaver_dismiss();
      M5.Power.setVibration(on ? ALERT_VIBRATION_STRENGTH : 0);
      vibrationActive = on;
    }
  } else {
    testVibArmed = false;
    if (g_should_vibrate_phase4 && !vibrationActive && nowTick - lastVibMs >= 6000) {
      Serial.println("[VIB] setVibration: pulse start");
      screensaver_dismiss();
      M5.Power.setVibration(ALERT_VIBRATION_STRENGTH);
      lastVibMs = nowTick;
      vibrationActive = true;
    }
    if (vibrationActive && (!g_should_vibrate_phase4 || nowTick - lastVibMs >= 200)) {
      M5.Power.setVibration(0);
      vibrationActive = false;
    }
  }
  // Physical buttons disabled (no longer needed with touch UI)

  LOOP_STAGE(12);
  // Periodic online retained presence
  static uint32_t lastPresence = 0;
  uint32_t now = millis();
  handle_mqtt_connect_stall(now);
  if (WiFi.status() == WL_CONNECTED && !mqtt.connected() && nextMqttReconnectMs && now >= nextMqttReconnectMs) {
    nextMqttReconnectMs = 0;
    start_mqtt_connect("reconnect_timer");
  }

  if (is_group_cmd_v2_enabled() && g_group_transition_pending && g_group_transition_pending_since_ms > 0) {
    uint32_t pendingAge = (now >= g_group_transition_pending_since_ms)
        ? (now - g_group_transition_pending_since_ms)
        : 0;
    if (pendingAge >= GROUP_CMD_V2_ACK_TIMEOUT_MS) {
      clear_group_transition_pending("timeout", true);
    }
  }

  // MQTT stale watchdog: 바인딩된 상태에서 수신 정체를 감지하면 재요청/재연결
  if (mqtt.connected() && studentId.length() > 0) {
    uint32_t lastInboundMs = g_last_mqtt_rx_any_ms;
    if (g_last_mqtt_rx_homeworks_ms > lastInboundMs) lastInboundMs = g_last_mqtt_rx_homeworks_ms;
    if (g_last_mqtt_rx_student_info_ms > lastInboundMs) lastInboundMs = g_last_mqtt_rx_student_info_ms;
    if (g_last_mqtt_rx_ack_ms > lastInboundMs) lastInboundMs = g_last_mqtt_rx_ack_ms;
    if (lastInboundMs == 0) lastInboundMs = g_last_mqtt_connect_ms;

    if (lastInboundMs > 0) {
      uint32_t staleMs = (now >= lastInboundMs) ? (now - lastInboundMs) : 0;
      bool canSoftRecover =
          (g_last_watchdog_soft_ms == 0) || ((now - g_last_watchdog_soft_ms) >= MQTT_STALE_SOFT_COOLDOWN_MS);
      bool canHardRecover =
          (g_last_watchdog_hard_ms == 0) || ((now - g_last_watchdog_hard_ms) >= MQTT_STALE_HARD_COOLDOWN_MS);

      if (staleMs >= MQTT_STALE_HARD_MS && canHardRecover) {
        g_last_watchdog_hard_ms = now;
        Serial.printf("[MQTT][WATCHDOG] hard stale %lu ms -> disconnect/reconnect\n", (unsigned long)staleMs);
        mqtt.disconnect();
        nextMqttReconnectMs = now + 500;
      } else if (staleMs >= MQTT_STALE_SOFT_MS && canSoftRecover) {
        g_last_watchdog_soft_ms = now;
        Serial.printf("[MQTT][WATCHDOG] soft stale %lu ms -> request student_info + list_homeworks\n", (unsigned long)staleMs);
        fw_publish_student_info(studentId.c_str());
        fw_publish_list_homeworks(studentId.c_str());
      }
    }
  }

  // 미바인딩(학생 리스트) 화면 워치독: 연결됐는데 학생 리스트가 아직 안 왔으면
  // 일정 주기로 list_today를 재요청한다(초기 요청 유실/타이밍 누락 대비).
  if (mqtt.connected() && studentId.length() == 0 && !g_students_received) {
    if (g_last_list_request_ms == 0 || (now - g_last_list_request_ms) >= LIST_REQUEST_RETRY_MS) {
      Serial.println("[MQTT][WATCHDOG] students list not received -> re-request list_today");
      fw_request_list_today();
    }
  }

  if (mqtt.connected() && studentId.length() > 0 &&
      g_has_homeworks_sync_state &&
      (g_last_homeworks_sync_status_ms == 0 ||
       (now - g_last_homeworks_sync_status_ms) >=
           HOMEWORKS_SYNC_STATUS_INTERVAL_MS)) {
    publish_last_homeworks_sync_status("periodic");
  }

  if (now - lastPresence > 15000) {
    lastPresence = now;
    DynamicJsonDocument doc(128);
    doc["online"] = true;
    doc["at"] = "";
    String payload; serializeJson(doc, payload);
    String topic = String("academies/") + academyId + "/devices/" + deviceId + "/presence";
    mqtt.publish(topic.c_str(), 1, true, payload.c_str());
  }
}


