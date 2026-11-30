import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import '../models/academy_settings.dart';
import '../models/group_info.dart';
import '../models/operating_hours.dart';
import '../models/student.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'dart:convert';
import 'runtime_flags.dart';
import 'package:sqflite/sqflite.dart' show inMemoryDatabasePath;
import '../models/student_time_block.dart';
import '../models/self_study_time_block.dart';
import '../models/class_info.dart';
import '../models/payment_record.dart';

class AcademyDbService {
  static final AcademyDbService instance = AcademyDbService._internal();
  AcademyDbService._internal();

  static Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    // server-only 모드에서는 메모리 DB를 사용해 파일 I/O를 전혀 하지 않음
    final bool mem = RuntimeFlags.serverOnly;
    final String path =
        mem ? inMemoryDatabasePath : await _resolveLocalDbPath();
    return await openDatabaseWithLog(
      path,
      version: 60,
      onConfigure: (db) async {
        // 잠금 최소화를 위한 설정은 유지
        await db.execute('PRAGMA journal_mode=WAL');
        await db.execute('PRAGMA synchronous=NORMAL');
        await db.execute('PRAGMA busy_timeout=3000');
      },
      onCreate: (Database db, int version) async {
        await db.execute('''
          CREATE TABLE academy_settings (
            id INTEGER PRIMARY KEY,
            name TEXT,
            slogan TEXT,
            address TEXT,
            default_capacity INTEGER,
            lesson_duration INTEGER,
            payment_type TEXT,
            logo BLOB,
            session_cycle INTEGER DEFAULT 1,
            active_exam_season_id INTEGER NOT NULL DEFAULT 1
          )
        ''');
        // tag_events: 수업 태그 이벤트 저장 테이블
        await db.execute('''
          CREATE TABLE IF NOT EXISTS tag_events (
            id TEXT PRIMARY KEY,
            set_id TEXT,
            tag_name TEXT,
            color_value INTEGER,
            icon_code INTEGER,
            timestamp TEXT,
            note TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE kakao_reservations (
            id TEXT PRIMARY KEY,
            created_at TEXT,
            message TEXT,
            name TEXT,
            student_name TEXT,
            phone TEXT,
            desired_datetime TEXT,
            is_read INTEGER,
            kakao_user_id TEXT,
            kakao_nickname TEXT,
            status TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE groups (
            id TEXT PRIMARY KEY,
            name TEXT,
            description TEXT,
            capacity INTEGER,
            duration INTEGER,
            color INTEGER,
            display_order INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE students (
            id TEXT PRIMARY KEY,
            name TEXT,
            school TEXT,
            education_level INTEGER,
            grade INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE student_basic_info (
            student_id TEXT PRIMARY KEY,
            phone_number TEXT,
            parent_phone_number TEXT,
            group_id TEXT,
            memo TEXT,
            flows TEXT,
            notification_consent INTEGER DEFAULT 0,
            todo_sheet_alimtalk_consent INTEGER DEFAULT 0,
            student_sheet_alimtalk_consent INTEGER DEFAULT 0,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS student_level_scales (
            level_code INTEGER PRIMARY KEY,
            display_name TEXT NOT NULL,
            upper_percent REAL NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS student_level_states (
            student_id TEXT PRIMARY KEY,
            current_level_code INTEGER,
            target_level_code INTEGER,
            desired_level_code INTEGER,
            self_assessed_top_percent INTEGER,
            desired_top_percent INTEGER,
            current_top_percent INTEGER,
            predicted_future_top_percent INTEGER,
            updated_at TEXT
          )
        ''');
        // 운영시간: 정규화된 스키마 (정수 시각 + 별도 break_times 테이블)
        await db.execute('''
          CREATE TABLE operating_hours (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            day_of_week INTEGER,
            start_hour INTEGER,
            start_minute INTEGER,
            end_hour INTEGER,
            end_minute INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE break_times (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            operating_hour_id INTEGER,
            start_hour INTEGER,
            start_minute INTEGER,
            end_hour INTEGER,
            end_minute INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS teachers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            role INTEGER,
            contact TEXT,
            email TEXT,
            description TEXT,
            display_order INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE student_time_blocks (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            day_index INTEGER,
            start_hour INTEGER,
            start_minute INTEGER,
            duration INTEGER,
            created_at TEXT,
            start_date TEXT,
            end_date TEXT,
            set_id TEXT,
            number INTEGER,
            session_type_id TEXT,
            weekly_order INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE self_study_time_blocks (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            day_index INTEGER,
            start_time TEXT,
            duration INTEGER,
            created_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE classes (
            id TEXT PRIMARY KEY,
            name TEXT,
            capacity INTEGER,
            description TEXT,
            color INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE payment_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            student_id TEXT,
            cycle INTEGER,
            due_date INTEGER,
            paid_date INTEGER,
            postpone_reason TEXT,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE attendance_records (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            date TEXT,
            class_date_time TEXT,
            class_name TEXT,
            is_present INTEGER,
            arrival_time TEXT,
            departure_time TEXT,
            notes TEXT,
            occurrence_id TEXT,
            snapshot_id TEXT,
            batch_session_id TEXT,
            created_at TEXT,
            updated_at TEXT,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE lesson_snapshot_headers (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            snapshot_at TEXT,
            effective_start TEXT,
            effective_end TEXT,
            weekly_count INTEGER,
            day_pattern TEXT,
            expected_sessions INTEGER,
            billed_amount REAL,
            unit_price REAL,
            note TEXT,
            set_ids TEXT,
            source TEXT,
            version INTEGER,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE lesson_snapshot_blocks (
            id TEXT PRIMARY KEY,
            snapshot_id TEXT,
            day_index INTEGER,
            start_hour INTEGER,
            start_minute INTEGER,
            duration INTEGER,
            number INTEGER,
            weekly_order INTEGER,
            set_id TEXT,
            session_type_id TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE lesson_batch_headers (
            id TEXT PRIMARY KEY,
            academy_id TEXT,
            student_id TEXT NOT NULL,
            snapshot_id TEXT,
            total_sessions INTEGER NOT NULL,
            expected_sessions INTEGER,
            consumed_sessions INTEGER DEFAULT 0,
            term_days INTEGER,
            next_registration_date TEXT,
            status TEXT,
            note TEXT,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE lesson_batch_sessions (
            id TEXT PRIMARY KEY,
            batch_id TEXT NOT NULL,
            student_id TEXT NOT NULL,
            session_no INTEGER,
            planned_at TEXT,
            state TEXT,
            replaced_with_session_id TEXT,
            attendance_id TEXT,
            snapshot_id TEXT,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS student_payment_info (
            id TEXT PRIMARY KEY,
            student_id TEXT UNIQUE,
            registration_date INTEGER,
            payment_method TEXT,
            tuition_fee INTEGER,
            lateness_threshold INTEGER DEFAULT 10,
            schedule_notification INTEGER DEFAULT 0,
            attendance_notification INTEGER DEFAULT 0,
            departure_notification INTEGER DEFAULT 0,
            lateness_notification INTEGER DEFAULT 0,
            payment_channel TEXT DEFAULT 'card',
            payment_note TEXT,
            created_at INTEGER,
            updated_at INTEGER,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');
        // v14: session_overrides
        await db.execute('''
          CREATE TABLE session_overrides (
            id TEXT PRIMARY KEY,
            student_id TEXT NOT NULL,
            session_type_id TEXT,
            set_id TEXT,
            occurrence_id TEXT,
            override_type TEXT NOT NULL,
            original_class_datetime TEXT,
            replacement_class_datetime TEXT,
            duration_minutes INTEGER,
            reason TEXT,
            change_reason TEXT,
            original_attendance_id TEXT,
            replacement_attendance_id TEXT,
            status TEXT NOT NULL,
            created_at TEXT,
            updated_at TEXT,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE UNIQUE INDEX idx_session_overrides_unique
          ON session_overrides(student_id, original_class_datetime, override_type)
        ''');
        await db.execute('''
          CREATE INDEX idx_session_overrides_lookup
          ON session_overrides(student_id, replacement_class_datetime)
        ''');

        // v40: lesson_occurrences (원본 회차 고정 테이블)
        await db.execute('''
          CREATE TABLE IF NOT EXISTS lesson_occurrences (
            id TEXT PRIMARY KEY,
            student_id TEXT NOT NULL,
            kind TEXT NOT NULL DEFAULT 'regular',
            cycle INTEGER NOT NULL,
            session_order INTEGER,
            original_class_datetime TEXT NOT NULL,
            original_class_end_time TEXT,
            duration_minutes INTEGER,
            session_type_id TEXT,
            set_id TEXT,
            snapshot_id TEXT,
            created_at TEXT,
            updated_at TEXT,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE INDEX IF NOT EXISTS idx_lesson_occurrences_student_cycle
          ON lesson_occurrences(student_id, cycle, session_order)
        ''');
        await db.execute('''
          CREATE INDEX IF NOT EXISTS idx_lesson_occurrences_student_dt
          ON lesson_occurrences(student_id, original_class_datetime)
        ''');
        await db.execute('''
          CREATE UNIQUE INDEX IF NOT EXISTS uidx_lesson_occurrences_student_kind_set_dt
          ON lesson_occurrences(student_id, kind, set_id, original_class_datetime)
        ''');
        await db.execute('''
          CREATE TABLE memos (
            id TEXT PRIMARY KEY,
            original TEXT,
            summary TEXT,
            scheduled_at TEXT,
            dismissed INTEGER,
            created_at TEXT,
            updated_at TEXT,
            recurrence_type TEXT,
            weekdays TEXT,
            recurrence_end TEXT,
            recurrence_count INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE schedule_events (
            id TEXT PRIMARY KEY,
            group_id TEXT, -- 같은 등록 묶음 식별자(범위 등록 시 동일)
            date TEXT,
            title TEXT,
            note TEXT,
            start_hour INTEGER,
            start_minute INTEGER,
            end_hour INTEGER,
            end_minute INTEGER,
            color INTEGER,
            tags TEXT, -- JSON 배열 문자열
            icon_key TEXT,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        // exam schedules/ranges
        await db.execute('''
          CREATE TABLE IF NOT EXISTS exam_schedules (
            school TEXT,
            level INTEGER,
            grade INTEGER,
            date TEXT,
            season_id INTEGER NOT NULL DEFAULT 1,
            names_json TEXT,
            PRIMARY KEY (school, level, grade, date, season_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS exam_ranges (
            school TEXT,
            level INTEGER,
            grade INTEGER,
            date TEXT,
            season_id INTEGER NOT NULL DEFAULT 1,
            range_text TEXT,
            PRIMARY KEY (school, level, grade, date, season_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS exam_days (
            school TEXT,
            level INTEGER,
            grade INTEGER,
            date TEXT,
            season_id INTEGER NOT NULL DEFAULT 1,
            PRIMARY KEY (school, level, grade, date, season_id)
          )
        ''');
        // Resources tables (folders/files)
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_folders (
            id TEXT PRIMARY KEY,
            name TEXT,
            description TEXT,
            color INTEGER,
            pos_x REAL,
            pos_y REAL,
            width REAL,
            height REAL,
            shape TEXT,
            parent_id TEXT,
            order_index INTEGER,
            category TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_files (
            id TEXT PRIMARY KEY,
            name TEXT,
            url TEXT,
            color INTEGER,
            grade TEXT,
            parent_id TEXT,
            pos_x REAL,
            pos_y REAL,
            width REAL,
            height REAL,
            text_color INTEGER,
            icon_code INTEGER,
            icon_image_path TEXT,
            description TEXT,
            order_index INTEGER,
            category TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_file_orders (
            scope_type TEXT NOT NULL,
            category TEXT NOT NULL,
            parent_id TEXT NOT NULL,
            file_id TEXT NOT NULL,
            order_index INTEGER,
            updated_at INTEGER,
            PRIMARY KEY (scope_type, category, parent_id, file_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_favorites (
            file_id TEXT PRIMARY KEY
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_file_links (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            file_id TEXT,
            grade TEXT,
            url TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_grades (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            order_index INTEGER
          )
        ''');
        // v31: Tag presets
        await db.execute('''
          CREATE TABLE IF NOT EXISTS tag_presets (
            id TEXT PRIMARY KEY,
            name TEXT,
            color INTEGER,
            icon_code INTEGER,
            order_index INTEGER
          )
        ''');
        // homework_items: 학습 과제 저장 테이블
        await db.execute('''
          CREATE TABLE IF NOT EXISTS homework_items (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            title TEXT,
            body TEXT,
            color INTEGER,
            flow_id TEXT,
            type TEXT,
            page TEXT,
            count INTEGER,
            content TEXT,
            default_split_parts INTEGER,
            order_index INTEGER,
            check_count INTEGER,
            status INTEGER,
            accumulated_ms INTEGER,
            run_start TEXT,
            completed_at TEXT,
            first_started_at TEXT,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS homework_assignments (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            homework_item_id TEXT,
            assigned_at TEXT,
            due_date TEXT,
            order_index INTEGER,
            status TEXT,
            carry_over_from_id TEXT,
            note TEXT,
            progress INTEGER,
            issue_type TEXT,
            issue_note TEXT,
            repeat_index INTEGER,
            split_parts INTEGER,
            split_round INTEGER,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE INDEX IF NOT EXISTS idx_homework_items_student_order
          ON homework_items(student_id, order_index)
        ''');
        await db.execute('''
          CREATE INDEX IF NOT EXISTS idx_homework_assignments_group_order
          ON homework_assignments(student_id, due_date, status, order_index)
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS homework_assignment_checks (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            homework_item_id TEXT,
            assignment_id TEXT,
            checked_at TEXT,
            progress INTEGER,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS homework_grading_return_outbox (
            id TEXT PRIMARY KEY,
            student_id TEXT NOT NULL,
            group_id TEXT NOT NULL,
            action TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending',
            attempt_count INTEGER NOT NULL DEFAULT 0,
            last_error TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE INDEX IF NOT EXISTS idx_homework_grading_return_outbox_status
          ON homework_grading_return_outbox(status, created_at)
        ''');
        await _createSeasonRoadmapTables(db);
      },
      onUpgrade: (Database db, int oldVersion, int newVersion) async {
        if (oldVersion < 32) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS tag_events (
                id TEXT PRIMARY KEY,
                set_id TEXT,
                tag_name TEXT,
                color_value INTEGER,
                icon_code INTEGER,
                timestamp TEXT,
                note TEXT
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v32: tag_events 생성 실패: $e');
          }
        }
        if (oldVersion < 33) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS homework_items (
                id TEXT PRIMARY KEY,
                student_id TEXT,
                title TEXT,
                body TEXT,
                color INTEGER,
                flow_id TEXT,
                type TEXT,
                page TEXT,
                count INTEGER,
                content TEXT,
                default_split_parts INTEGER,
                check_count INTEGER,
                status INTEGER,
                accumulated_ms INTEGER,
                run_start TEXT,
                completed_at TEXT,
                first_started_at TEXT,
                created_at TEXT,
                updated_at TEXT
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v33: homework_items 생성 실패: $e');
          }
        }
        if (oldVersion < 34) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS exam_schedules (
                school TEXT,
                level INTEGER,
                grade INTEGER,
                date TEXT,
                names_json TEXT,
                PRIMARY KEY (school, level, grade, date)
              )
            ''');
            await db.execute('''
              CREATE TABLE IF NOT EXISTS exam_ranges (
                school TEXT,
                level INTEGER,
                grade INTEGER,
                date TEXT,
                range_text TEXT,
                PRIMARY KEY (school, level, grade, date)
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v34 exam tables 생성 실패: $e');
          }
        }
        if (oldVersion < 35) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS exam_days (
                school TEXT,
                level INTEGER,
                grade INTEGER,
                date TEXT,
                PRIMARY KEY (school, level, grade, date)
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v35 exam_days 생성 실패: $e');
          }
        }
        if (oldVersion < 36) {
          try {
            final cols = await db.rawQuery('PRAGMA table_info(teachers)');
            final has =
                cols.any((c) => (c['name'] as String?) == 'display_order');
            if (!has) {
              await db.execute(
                  'ALTER TABLE teachers ADD COLUMN display_order INTEGER');
            }
          } catch (e) {
            print('[DB][마이그레이션] v36 teachers.display_order 추가 실패: $e');
          }
        }
        if (oldVersion < 38) {
          try {
            // lesson_snapshot_headers 테이블 생성
            await db.execute('''
              CREATE TABLE IF NOT EXISTS lesson_snapshot_headers (
                id TEXT PRIMARY KEY,
                student_id TEXT,
                snapshot_at TEXT,
                effective_start TEXT,
                effective_end TEXT,
                weekly_count INTEGER,
                day_pattern TEXT,
                expected_sessions INTEGER,
                billed_amount REAL,
                unit_price REAL,
                note TEXT,
                set_ids TEXT,
                source TEXT,
                version INTEGER,
                created_at TEXT,
                updated_at TEXT
              )
            ''');
            // lesson_snapshot_blocks 테이블 생성
            await db.execute('''
              CREATE TABLE IF NOT EXISTS lesson_snapshot_blocks (
                id TEXT PRIMARY KEY,
                snapshot_id TEXT,
                day_index INTEGER,
                start_hour INTEGER,
                start_minute INTEGER,
                duration INTEGER,
                number INTEGER,
                weekly_order INTEGER,
                set_id TEXT,
                session_type_id TEXT
              )
            ''');
            // attendance_records.snapshot_id 컬럼 추가
            final cols =
                await db.rawQuery("PRAGMA table_info(attendance_records)");
            final hasSnapshot = cols.any((c) => c['name'] == 'snapshot_id');
            if (!hasSnapshot) {
              await db.execute(
                  "ALTER TABLE attendance_records ADD COLUMN snapshot_id TEXT");
            }
          } catch (e) {
            print('[DB][마이그레이션] v38 lesson snapshots/snapshot_id 추가 실패: $e');
          }
        }
        if (oldVersion < 39) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS lesson_batch_headers (
                id TEXT PRIMARY KEY,
                academy_id TEXT,
                student_id TEXT NOT NULL,
                snapshot_id TEXT,
                total_sessions INTEGER NOT NULL,
                expected_sessions INTEGER,
                consumed_sessions INTEGER DEFAULT 0,
                term_days INTEGER,
                next_registration_date TEXT,
                status TEXT,
                note TEXT,
                created_at TEXT,
                updated_at TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE IF NOT EXISTS lesson_batch_sessions (
                id TEXT PRIMARY KEY,
                batch_id TEXT NOT NULL,
                student_id TEXT NOT NULL,
                session_no INTEGER,
                planned_at TEXT,
                state TEXT,
                replaced_with_session_id TEXT,
                attendance_id TEXT,
                snapshot_id TEXT,
                created_at TEXT,
                updated_at TEXT
              )
            ''');
            final cols =
                await db.rawQuery("PRAGMA table_info(attendance_records)");
            final hasBatchSession =
                cols.any((c) => c['name'] == 'batch_session_id');
            if (!hasBatchSession) {
              await db.execute(
                  "ALTER TABLE attendance_records ADD COLUMN batch_session_id TEXT");
            }
          } catch (e) {
            print('[DB][마이그레이션] v39 lesson batch/batch_session_id 추가 실패: $e');
          }
        }
        if (oldVersion < 40) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS lesson_occurrences (
                id TEXT PRIMARY KEY,
                student_id TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'regular',
                cycle INTEGER NOT NULL,
                session_order INTEGER,
                original_class_datetime TEXT NOT NULL,
                original_class_end_time TEXT,
                duration_minutes INTEGER,
                session_type_id TEXT,
                set_id TEXT,
                snapshot_id TEXT,
                created_at TEXT,
                updated_at TEXT,
                FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
              )
            ''');
            await db.execute('''
              CREATE INDEX IF NOT EXISTS idx_lesson_occurrences_student_cycle
              ON lesson_occurrences(student_id, cycle, session_order)
            ''');
            await db.execute('''
              CREATE INDEX IF NOT EXISTS idx_lesson_occurrences_student_dt
              ON lesson_occurrences(student_id, original_class_datetime)
            ''');
            await db.execute('''
              CREATE UNIQUE INDEX IF NOT EXISTS uidx_lesson_occurrences_student_kind_set_dt
              ON lesson_occurrences(student_id, kind, set_id, original_class_datetime)
            ''');

            final attCols =
                await db.rawQuery("PRAGMA table_info(attendance_records)");
            final hasOccInAttendance =
                attCols.any((c) => c['name'] == 'occurrence_id');
            if (!hasOccInAttendance) {
              await db.execute(
                  "ALTER TABLE attendance_records ADD COLUMN occurrence_id TEXT");
            }

            final ovCols =
                await db.rawQuery("PRAGMA table_info(session_overrides)");
            final hasOccInOverrides =
                ovCols.any((c) => c['name'] == 'occurrence_id');
            if (!hasOccInOverrides) {
              await db.execute(
                  "ALTER TABLE session_overrides ADD COLUMN occurrence_id TEXT");
            }
          } catch (e) {
            print(
                '[DB][마이그레이션] v40 lesson_occurrences/occurrence_id 추가 실패: $e');
          }
        }
        if (oldVersion < 41) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(student_basic_info)");
            final hasFlows = cols.any((c) => c['name'] == 'flows');
            if (!hasFlows) {
              await db.execute(
                  "ALTER TABLE student_basic_info ADD COLUMN flows TEXT");
            }
          } catch (e) {
            print('[DB][마이그레이션] v41 student_basic_info.flows 추가 실패: $e');
          }
        }
        if (oldVersion < 42) {
          try {
            final cols = await db.rawQuery("PRAGMA table_info(homework_items)");
            final hasFlowId = cols.any((c) => c['name'] == 'flow_id');
            if (!hasFlowId) {
              await db.execute(
                  "ALTER TABLE homework_items ADD COLUMN flow_id TEXT");
            }
          } catch (e) {
            print('[DB][마이그레이션] v42 homework_items.flow_id 추가 실패: $e');
          }
        }
        if (oldVersion < 43) {
          try {
            final cols = await db.rawQuery("PRAGMA table_info(homework_items)");
            final hasType = cols.any((c) => c['name'] == 'type');
            final hasPage = cols.any((c) => c['name'] == 'page');
            final hasCount = cols.any((c) => c['name'] == 'count');
            final hasContent = cols.any((c) => c['name'] == 'content');
            if (!hasType) {
              await db
                  .execute("ALTER TABLE homework_items ADD COLUMN type TEXT");
            }
            if (!hasPage) {
              await db
                  .execute("ALTER TABLE homework_items ADD COLUMN page TEXT");
            }
            if (!hasCount) {
              await db.execute(
                  "ALTER TABLE homework_items ADD COLUMN count INTEGER");
            }
            if (!hasContent) {
              await db.execute(
                  "ALTER TABLE homework_items ADD COLUMN content TEXT");
            }
          } catch (e) {
            print('[DB][마이그레이션] v43 homework_items 타입/페이지/문항수/내용 추가 실패: $e');
          }
        }
        if (oldVersion < 44) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS homework_assignments (
                id TEXT PRIMARY KEY,
                student_id TEXT,
                homework_item_id TEXT,
                assigned_at TEXT,
                due_date TEXT,
                status TEXT,
                carry_over_from_id TEXT,
                note TEXT,
                created_at TEXT,
                updated_at TEXT
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v44 homework_assignments 생성 실패: $e');
          }
        }
        if (oldVersion < 45) {
          try {
            final cols = await db.rawQuery("PRAGMA table_info(homework_items)");
            final hasCheckCount = cols.any((c) => c['name'] == 'check_count');
            if (!hasCheckCount) {
              await db.execute(
                  "ALTER TABLE homework_items ADD COLUMN check_count INTEGER");
            }
          } catch (e) {
            print('[DB][마이그레이션] v45 homework_items.check_count 추가 실패: $e');
          }
        }
        if (oldVersion < 46) {
          try {
            await db.execute(
                'ALTER TABLE homework_assignments ADD COLUMN progress INTEGER');
          } catch (e) {
            print('[DB][마이그레이션] v46 homework_assignments.progress 추가 실패: $e');
          }
          try {
            await db.execute(
                'ALTER TABLE homework_assignments ADD COLUMN issue_type TEXT');
          } catch (e) {
            print('[DB][마이그레이션] v46 homework_assignments.issue_type 추가 실패: $e');
          }
          try {
            await db.execute(
                'ALTER TABLE homework_assignments ADD COLUMN issue_note TEXT');
          } catch (e) {
            print('[DB][마이그레이션] v46 homework_assignments.issue_note 추가 실패: $e');
          }
        }
        if (oldVersion < 47) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS homework_assignment_checks (
                id TEXT PRIMARY KEY,
                student_id TEXT,
                homework_item_id TEXT,
                assignment_id TEXT,
                checked_at TEXT,
                progress INTEGER,
                created_at TEXT,
                updated_at TEXT
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v47 homework_assignment_checks 생성 실패: $e');
          }
        }
        if (oldVersion < 37) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(student_time_blocks)");
            final hasStartDate = cols.any((c) => c['name'] == 'start_date');
            final hasEndDate = cols.any((c) => c['name'] == 'end_date');
            if (!hasStartDate) {
              await db.execute(
                  'ALTER TABLE student_time_blocks ADD COLUMN start_date TEXT');
            }
            if (!hasEndDate) {
              await db.execute(
                  'ALTER TABLE student_time_blocks ADD COLUMN end_date TEXT');
            }
            await db.execute('''
              UPDATE student_time_blocks
                 SET start_date = COALESCE(start_date, SUBSTR(created_at, 1, 10))
               WHERE start_date IS NULL
            ''');
          } catch (e) {
            print(
                '[DB][마이그레이션] v37 student_time_blocks start/end_date 추가 실패: $e');
          }
        }
        if (oldVersion < 26) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS kakao_reservations (
              id TEXT PRIMARY KEY,
              created_at TEXT,
              message TEXT,
              name TEXT,
              student_name TEXT,
              phone TEXT,
              desired_datetime TEXT,
              is_read INTEGER,
              kakao_user_id TEXT,
              kakao_nickname TEXT,
              status TEXT
            )
          ''');
        }
        if (oldVersion < 27) {
          // Add parent_id to resource_folders for nested folder tree
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(resource_folders)");
            final hasParent = cols.any((c) => c['name'] == 'parent_id');
            if (!hasParent) {
              await db.execute(
                  'ALTER TABLE resource_folders ADD COLUMN parent_id TEXT');
            }
          } catch (e) {
            print('[DB][마이그레이션] v27: resource_folders.parent_id 추가 실패: $e');
          }
        }
        if (oldVersion < 28) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(resource_folders)");
            final hasOrder = cols.any((c) => c['name'] == 'order_index');
            if (!hasOrder) {
              await db.execute(
                  'ALTER TABLE resource_folders ADD COLUMN order_index INTEGER');
            }
          } catch (e) {
            print('[DB][마이그레이션] v28: resource_folders.order_index 추가 실패: $e');
          }
        }
        if (oldVersion < 29) {
          try {
            final cols = await db.rawQuery("PRAGMA table_info(resource_files)");
            final hasOrder = cols.any((c) => c['name'] == 'order_index');
            if (!hasOrder) {
              await db.execute(
                  'ALTER TABLE resource_files ADD COLUMN order_index INTEGER');
            }
            await db.execute('''
              CREATE TABLE IF NOT EXISTS resource_favorites (
                file_id TEXT PRIMARY KEY
              )
            ''');
          } catch (e) {
            print(
                '[DB][마이그레이션] v29: resource_files.order_index/resource_favorites 추가 실패: $e');
          }
        }
        if (oldVersion < 30) {
          try {
            final colsF =
                await db.rawQuery("PRAGMA table_info(resource_folders)");
            final hasCatF = colsF.any((c) => c['name'] == 'category');
            if (!hasCatF) {
              await db.execute(
                  'ALTER TABLE resource_folders ADD COLUMN category TEXT');
            }
          } catch (e) {
            print('[DB][마이그레이션] v30: resource_folders.category 추가 실패: $e');
          }
          try {
            final colsFi =
                await db.rawQuery("PRAGMA table_info(resource_files)");
            final hasCatFi = colsFi.any((c) => c['name'] == 'category');
            if (!hasCatFi) {
              await db.execute(
                  'ALTER TABLE resource_files ADD COLUMN category TEXT');
            }
          } catch (e) {
            print('[DB][마이그레이션] v30: resource_files.category 추가 실패: $e');
          }
        }
        if (oldVersion < 31) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS tag_presets (
                id TEXT PRIMARY KEY,
                name TEXT,
                color INTEGER,
                icon_code INTEGER,
                order_index INTEGER
              )
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v31: tag_presets 생성 실패: $e');
          }
        }
        // v36: groups.display_order 추가 및 백필
        if (oldVersion < 36) {
          try {
            final cols = await db.rawQuery("PRAGMA table_info(groups)");
            final hasDisplayOrder =
                cols.any((c) => c['name'] == 'display_order');
            if (!hasDisplayOrder) {
              await db.execute(
                  'ALTER TABLE groups ADD COLUMN display_order INTEGER');
              await db.execute('''
                UPDATE groups
                   SET display_order = (
                     SELECT COUNT(*) - 1 FROM groups g2 WHERE g2.name <= groups.name
                   )
                 WHERE display_order IS NULL
              ''');
            }
          } catch (e) {
            print('[DB][마이그레이션] v36 groups.display_order 추가/백필 실패: $e');
          }
        }
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS groups (
              id TEXT PRIMARY KEY,
              name TEXT,
              description TEXT,
              capacity INTEGER,
              duration INTEGER,
              color INTEGER
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS student_basic_info (
              student_id TEXT PRIMARY KEY,
              phone_number TEXT,
              parent_phone_number TEXT,
              group_id TEXT,
              memo TEXT,
              FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
            )
          ''');
          final columns = await db.rawQuery("PRAGMA table_info(students)");
          final hasPhone = columns.any((col) => col['name'] == 'phone_number');
          if (hasPhone) {
            await db.execute('''
              INSERT OR IGNORE INTO student_basic_info (student_id, phone_number, parent_phone_number, group_id)
              SELECT id, phone_number, parent_phone_number, group_id FROM students
            ''');
          }
        }
        if (oldVersion < 4) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS student_time_blocks (
              id TEXT PRIMARY KEY,
              student_id TEXT,
              group_id TEXT,
              day_index INTEGER,
              start_hour INTEGER,
              start_minute INTEGER,
              duration INTEGER,
              created_at TEXT,
              set_id TEXT,
              number INTEGER,
              session_type_id TEXT
            )
          ''');
        }
        if (oldVersion < 5) {
          // [추가] session_cycle 컬럼이 없으면 추가
          final columns =
              await db.rawQuery("PRAGMA table_info(academy_settings)");
          final hasSessionCycle =
              columns.any((col) => col['name'] == 'session_cycle');
          if (!hasSessionCycle) {
            await db.execute(
                "ALTER TABLE academy_settings ADD COLUMN session_cycle INTEGER DEFAULT 1");
          }
        }
        if (oldVersion < 6) {
          // 이전 버전 호환성을 위한 코드 (삭제됨 - 더 이상 해당 컬럼을 사용하지 않음)
        }
        final columns = await db.rawQuery("PRAGMA table_info(students)");
        final hasGroupId = columns.any((col) => col['name'] == 'group_id');
        if (!hasGroupId) {
          await db.execute("ALTER TABLE students ADD COLUMN group_id TEXT");
        }
        await db.execute('''
          CREATE TABLE IF NOT EXISTS teachers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            role INTEGER,
            contact TEXT,
            email TEXT,
            description TEXT,
            display_order INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS self_study_time_blocks (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            day_index INTEGER,
            start_time TEXT,
            duration INTEGER,
            created_at TEXT
          )
        ''');
        if (oldVersion < 7) {
          // v7: student_time_blocks에 session_type_id 컬럼 추가
          await db.execute('''
            ALTER TABLE student_time_blocks ADD COLUMN session_type_id TEXT
          ''');
        }
        if (oldVersion < 8) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS classes (
              id TEXT PRIMARY KEY,
              name TEXT,
              capacity INTEGER,
              description TEXT,
              color INTEGER
            )
          ''');
        }
        if (oldVersion < 9) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS payment_records (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              student_id TEXT,
              cycle INTEGER,
              due_date INTEGER,
              paid_date INTEGER,
              postpone_reason TEXT,
              FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
            )
          ''');
        }
        // v25: payment_records.postpone_reason 컬럼 보정 추가
        if (oldVersion < 25) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(payment_records)");
            final hasPostpone = cols.any((c) => c['name'] == 'postpone_reason');
            if (!hasPostpone) {
              await db.execute(
                  'ALTER TABLE payment_records ADD COLUMN postpone_reason TEXT');
              print('[DB][마이그레이션] v25: payment_records.postpone_reason 추가 완료');
            }
          } catch (e, st) {
            print('[DB][마이그레이션][에러] v25 postpone_reason 추가 실패: $e\n$st');
          }
        }
        if (oldVersion < 10) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS attendance_records (
              id TEXT PRIMARY KEY,
              student_id TEXT,
              date TEXT,
              class_date_time TEXT,
              class_name TEXT,
              is_present INTEGER,
              arrival_time TEXT,
              departure_time TEXT,
              notes TEXT,
              created_at TEXT,
              updated_at TEXT,
              FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
            )
          ''');
        }
        if (oldVersion < 11) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS student_payment_info (
              id TEXT PRIMARY KEY,
              student_id TEXT UNIQUE,
              registration_date INTEGER,
              payment_method TEXT,
              tuition_fee INTEGER,
              lateness_threshold INTEGER DEFAULT 10,
              schedule_notification INTEGER DEFAULT 0,
              attendance_notification INTEGER DEFAULT 0,
              departure_notification INTEGER DEFAULT 0,
              lateness_notification INTEGER DEFAULT 0,
              payment_channel TEXT DEFAULT 'card',
              payment_note TEXT,
              created_at INTEGER,
              updated_at INTEGER,
              FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
            )
          ''');
        }

        // 버전 12: students_basic_info -> student_basic_info 마이그레이션 및 컬럼 정리
        if (oldVersion < 12) {
          print(
              '[DB] 버전 12 마이그레이션 시작: students_basic_info -> student_basic_info');

          // 1. 기존 students_basic_info 테이블 존재 확인
          final tableExists = await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name='students_basic_info'");

          if (tableExists.isNotEmpty) {
            print('[DB] 기존 students_basic_info 테이블 발견, 마이그레이션 진행');

            // 2. 새 student_basic_info 테이블 생성
            await db.execute('''
              CREATE TABLE IF NOT EXISTS student_basic_info (
                student_id TEXT PRIMARY KEY,
                phone_number TEXT,
                parent_phone_number TEXT,
                group_id TEXT,
                memo TEXT,
                FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
              )
            ''');

            // 3. 기존 데이터를 새 테이블로 마이그레이션 (필요한 컬럼만)
            await db.execute('''
              INSERT OR REPLACE INTO student_basic_info (student_id, phone_number, parent_phone_number, group_id)
              SELECT student_id, phone_number, parent_phone_number, group_id 
              FROM students_basic_info
            ''');

            // 4. 기존 테이블 삭제
            await db.execute('DROP TABLE students_basic_info');

            print('[DB] students_basic_info -> student_basic_info 마이그레이션 완료');
          } else {
            print('[DB] students_basic_info 테이블이 없음, 새로 생성');
            // 테이블이 없다면 새로 생성
            await db.execute('''
              CREATE TABLE IF NOT EXISTS student_basic_info (
                student_id TEXT PRIMARY KEY,
                phone_number TEXT,
                parent_phone_number TEXT,
                group_id TEXT,
                memo TEXT,
                FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
              )
            ''');
          }
        }
        // 버전 17: student_basic_info에 memo 컬럼 추가
        if (oldVersion < 17) {
          final columns =
              await db.rawQuery("PRAGMA table_info(student_basic_info)");
          final hasMemo = columns.any((col) => col['name'] == 'memo');
          if (!hasMemo) {
            await db
                .execute('ALTER TABLE student_basic_info ADD COLUMN memo TEXT');
          }
        }
        if (oldVersion < 18) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS memos (
              id TEXT PRIMARY KEY,
              original TEXT,
              summary TEXT,
              scheduled_at TEXT,
              dismissed INTEGER,
              created_at TEXT,
              updated_at TEXT
            )
          ''');
        }
        if (oldVersion < 19) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS schedule_events (
              id TEXT PRIMARY KEY,
              group_id TEXT,
              date TEXT,
              title TEXT,
              note TEXT,
              start_hour INTEGER,
              start_minute INTEGER,
              end_hour INTEGER,
              end_minute INTEGER,
              color INTEGER,
              tags TEXT,
              icon_key TEXT,
              created_at TEXT,
              updated_at TEXT
            )
          ''');
        }
        // v20: openai_api_key - 제거됨 (platform_config로 이전)
        if (oldVersion < 21) {
          final columns = await db.rawQuery("PRAGMA table_info(memos)");
          final hasRecurrenceType =
              columns.any((c) => c['name'] == 'recurrence_type');
          if (!hasRecurrenceType) {
            await db
                .execute('ALTER TABLE memos ADD COLUMN recurrence_type TEXT');
          }
          final hasWeekdays = columns.any((c) => c['name'] == 'weekdays');
          if (!hasWeekdays) {
            await db.execute('ALTER TABLE memos ADD COLUMN weekdays TEXT');
          }
          final hasRecurrenceEnd =
              columns.any((c) => c['name'] == 'recurrence_end');
          if (!hasRecurrenceEnd) {
            await db
                .execute('ALTER TABLE memos ADD COLUMN recurrence_end TEXT');
          }
        }
        if (oldVersion < 22) {
          final columns = await db.rawQuery("PRAGMA table_info(memos)");
          final hasCount = columns.any((c) => c['name'] == 'recurrence_count');
          if (!hasCount) {
            await db.execute(
                'ALTER TABLE memos ADD COLUMN recurrence_count INTEGER');
          }
        }
        if (oldVersion < 23) {
          final cols = await db.rawQuery("PRAGMA table_info(resource_files)");
          final hasTextColor = cols.any((c) => c['name'] == 'text_color');
          if (!hasTextColor) {
            await db.execute(
                'ALTER TABLE resource_files ADD COLUMN text_color INTEGER');
          }
          final hasIconImage = cols.any((c) => c['name'] == 'icon_image_path');
          if (!hasIconImage) {
            await db.execute(
                'ALTER TABLE resource_files ADD COLUMN icon_image_path TEXT');
          }
          final hasDesc = cols.any((c) => c['name'] == 'description');
          if (!hasDesc) {
            await db.execute(
                'ALTER TABLE resource_files ADD COLUMN description TEXT');
          }
          await db.execute('''
            CREATE TABLE IF NOT EXISTS resource_file_bookmarks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              file_id TEXT,
              name TEXT,
              description TEXT,
              path TEXT,
              order_index INTEGER
            )
          ''');
        }
        if (oldVersion < 24) {
          final cols = await db.rawQuery("PRAGMA table_info(resource_files)");
          final hasIconCode = cols.any((c) => c['name'] == 'icon_code');
          if (!hasIconCode) {
            await db.execute(
                'ALTER TABLE resource_files ADD COLUMN icon_code INTEGER');
          }
        }
        // ensure new resources-related tables (links, grades)
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_file_links (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            file_id TEXT,
            grade TEXT,
            url TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS resource_grades (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            order_index INTEGER
          )
        ''');

        // 버전 13: student_time_blocks 테이블 컬럼 구조 수정
        if (oldVersion < 13) {
          print('[DB] 버전 13 마이그레이션 시작: student_time_blocks 컬럼 구조 수정');

          // 1. 기존 student_time_blocks 테이블 백업
          await db.execute('''
            CREATE TABLE student_time_blocks_backup AS 
            SELECT * FROM student_time_blocks
          ''');

          // 2. 기존 테이블 삭제
          await db.execute('DROP TABLE student_time_blocks');

          // 3. 새로운 구조로 테이블 재생성
          await db.execute('''
            CREATE TABLE student_time_blocks (
              id TEXT PRIMARY KEY,
              student_id TEXT,
              day_index INTEGER,
              start_hour INTEGER,
              start_minute INTEGER,
              duration INTEGER,
              created_at TEXT,
              set_id TEXT,
              number INTEGER,
              session_type_id TEXT,
              weekly_order INTEGER
            )
          ''');

          // 4. 백업 데이터를 새 구조로 변환하여 복원 (start_time을 start_hour, start_minute로 분리)
          final backupData =
              await db.rawQuery('SELECT * FROM student_time_blocks_backup');
          for (final row in backupData) {
            String? startTime = row['start_time'] as String?;
            int startHour = 0;
            int startMinute = 0;

            if (startTime != null && startTime.contains(':')) {
              final parts = startTime.split(':');
              if (parts.length >= 2) {
                startHour = int.tryParse(parts[0]) ?? 0;
                startMinute = int.tryParse(parts[1]) ?? 0;
              }
            }

            await db.insert('student_time_blocks', {
              'id': row['id'],
              'student_id': row['student_id'],
              'day_index': row['day_index'],
              'start_hour': startHour,
              'start_minute': startMinute,
              'duration': row['duration'],
              'created_at': row['created_at'],
              'set_id': row['set_id'],
              'number': row['number'],
              'session_type_id': row['session_type_id'],
              'weekly_order': row['weekly_order'],
            });
          }

          // 5. 백업 테이블 삭제
          await db.execute('DROP TABLE student_time_blocks_backup');

          print('[DB] 버전 13 마이그레이션 완료: student_time_blocks 컬럼 구조 수정');
        }
        // 버전 14: session_overrides 테이블 생성 및 인덱스 추가
        if (oldVersion < 14) {
          print('[DB] 버전 14 마이그레이션 시작: session_overrides 테이블 생성');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS session_overrides (
              id TEXT PRIMARY KEY,
              student_id TEXT NOT NULL,
              session_type_id TEXT,
              set_id TEXT,
              override_type TEXT NOT NULL,
              original_class_datetime TEXT,
              replacement_class_datetime TEXT,
              duration_minutes INTEGER,
              reason TEXT,
              original_attendance_id TEXT,
              replacement_attendance_id TEXT,
              status TEXT NOT NULL,
              created_at TEXT,
              updated_at TEXT,
              FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
            )
          ''');
          await db.execute('''
            CREATE UNIQUE INDEX IF NOT EXISTS idx_session_overrides_unique
            ON session_overrides(student_id, original_class_datetime, override_type)
          ''');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_session_overrides_lookup
            ON session_overrides(student_id, replacement_class_datetime)
          ''');
          print('[DB] 버전 14 마이그레이션 완료: session_overrides 테이블 생성');
        }
        // 버전 16: student_time_blocks에서 group_id 제거 및 weekly_order 컬럼 추가
        if (oldVersion < 16) {
          print(
              '[DB] 버전 16 마이그레이션 시작: student_time_blocks 테이블 재구성 (group_id 제거, weekly_order 추가)');
          // 1) 백업 테이블 생성
          await db.execute('''
            CREATE TABLE student_time_blocks_v16_backup AS
            SELECT * FROM student_time_blocks
          ''');
          // 2) 기존 테이블 삭제
          await db.execute('DROP TABLE student_time_blocks');
          // 3) 새 구조로 테이블 생성 (group_id 제거, weekly_order 추가)
          await db.execute('''
            CREATE TABLE student_time_blocks (
              id TEXT PRIMARY KEY,
              student_id TEXT,
              day_index INTEGER,
              start_hour INTEGER,
              start_minute INTEGER,
              duration INTEGER,
              created_at TEXT,
              set_id TEXT,
              number INTEGER,
              session_type_id TEXT,
              weekly_order INTEGER
            )
          ''');
          // 4) 백업 데이터 읽어서 변환 삽입
          final backupRows =
              await db.rawQuery('SELECT * FROM student_time_blocks_v16_backup');
          for (final row in backupRows) {
            // start_time -> start_hour/start_minute 변환은 v13에서 처리됨, 여기서는 그대로 사용
            await db.insert('student_time_blocks', {
              'id': row['id'],
              'student_id': row['student_id'],
              'day_index': row['day_index'],
              'start_hour': row['start_hour'],
              'start_minute': row['start_minute'],
              'duration': row['duration'],
              'created_at': row['created_at'],
              'set_id': row['set_id'],
              'number': row['number'],
              'session_type_id': row['session_type_id'],
              'weekly_order': null,
            });
          }
          // 5) 백업 테이블 삭제
          await db.execute('DROP TABLE student_time_blocks_v16_backup');
          print('[DB] 버전 16 마이그레이션 완료: student_time_blocks 재구성');
        }
        if (oldVersion < 48) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS student_level_scales (
              level_code INTEGER PRIMARY KEY,
              display_name TEXT NOT NULL,
              upper_percent REAL NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS student_level_states (
              student_id TEXT PRIMARY KEY,
              current_level_code INTEGER,
              target_level_code INTEGER,
              desired_level_code INTEGER,
              updated_at TEXT
            )
          ''');
        }
        if (oldVersion < 49) {
          try {
            final itemCols =
                await db.rawQuery("PRAGMA table_info(homework_items)");
            final hasItemOrder =
                itemCols.any((c) => c['name'] == 'order_index');
            if (!hasItemOrder) {
              await db.execute(
                'ALTER TABLE homework_items ADD COLUMN order_index INTEGER',
              );
            }
            await db.execute('''
              CREATE INDEX IF NOT EXISTS idx_homework_items_student_order
              ON homework_items(student_id, order_index)
            ''');

            final itemRows = await db.rawQuery('''
              SELECT id, student_id
              FROM homework_items
              ORDER BY student_id ASC,
                       datetime(updated_at) DESC,
                       datetime(created_at) DESC,
                       id ASC
            ''');
            final Map<String, int> nextByStudent = <String, int>{};
            for (final row in itemRows) {
              final id = (row['id'] ?? '').toString();
              final studentId = (row['student_id'] ?? '').toString();
              if (id.isEmpty || studentId.isEmpty) continue;
              final next = nextByStudent[studentId] ?? 0;
              await db.update(
                'homework_items',
                <String, Object?>{'order_index': next},
                where: 'id = ?',
                whereArgs: <Object?>[id],
              );
              nextByStudent[studentId] = next + 1;
            }
          } catch (e) {
            print('[DB][마이그레이션] v49 homework_items.order_index 추가/백필 실패: $e');
          }

          try {
            final assignCols =
                await db.rawQuery("PRAGMA table_info(homework_assignments)");
            final hasAssignOrder =
                assignCols.any((c) => c['name'] == 'order_index');
            if (!hasAssignOrder) {
              await db.execute(
                'ALTER TABLE homework_assignments ADD COLUMN order_index INTEGER',
              );
            }
            await db.execute('''
              CREATE INDEX IF NOT EXISTS idx_homework_assignments_group_order
              ON homework_assignments(student_id, due_date, status, order_index)
            ''');

            final assignmentRows = await db.rawQuery('''
              SELECT id, student_id, due_date
              FROM homework_assignments
              ORDER BY student_id ASC,
                       due_date ASC,
                       datetime(assigned_at) DESC,
                       datetime(created_at) DESC,
                       id ASC
            ''');
            final Map<String, int> nextByGroup = <String, int>{};
            for (final row in assignmentRows) {
              final id = (row['id'] ?? '').toString();
              final studentId = (row['student_id'] ?? '').toString();
              final dueDateRaw = row['due_date'];
              final dueDate = dueDateRaw == null ? '' : dueDateRaw.toString();
              if (id.isEmpty || studentId.isEmpty) continue;
              final groupKey = '$studentId|$dueDate';
              final next = nextByGroup[groupKey] ?? 0;
              await db.update(
                'homework_assignments',
                <String, Object?>{'order_index': next},
                where: 'id = ?',
                whereArgs: <Object?>[id],
              );
              nextByGroup[groupKey] = next + 1;
            }
          } catch (e) {
            print(
                '[DB][마이그레이션] v49 homework_assignments.order_index 추가/백필 실패: $e');
          }
        }
        if (oldVersion < 50) {
          try {
            await db.execute(
              'ALTER TABLE homework_assignments ADD COLUMN repeat_index INTEGER',
            );
          } catch (e) {
            print(
                '[DB][마이그레이션] v50 homework_assignments.repeat_index 추가 실패: $e');
          }
          try {
            await db.execute(
              'ALTER TABLE homework_assignments ADD COLUMN split_parts INTEGER',
            );
          } catch (e) {
            print(
                '[DB][마이그레이션] v50 homework_assignments.split_parts 추가 실패: $e');
          }
          try {
            await db.execute(
              'ALTER TABLE homework_assignments ADD COLUMN split_round INTEGER',
            );
          } catch (e) {
            print(
                '[DB][마이그레이션] v50 homework_assignments.split_round 추가 실패: $e');
          }
          try {
            await db.execute('''
              UPDATE homework_assignments
                 SET repeat_index = COALESCE(repeat_index, 1),
                     split_parts = CASE
                       WHEN split_parts IS NULL OR split_parts < 1 THEN 1
                       ELSE split_parts
                     END,
                     split_round = CASE
                       WHEN split_round IS NULL OR split_round < 1 THEN 1
                       WHEN split_parts IS NULL OR split_parts < 1 THEN 1
                       WHEN split_round > split_parts THEN split_parts
                       ELSE split_round
                     END
               WHERE repeat_index IS NULL
                  OR split_parts IS NULL
                  OR split_parts < 1
                  OR split_round IS NULL
                  OR split_round < 1
                  OR split_round > split_parts
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v50 homework_assignments 반복/분할 백필 실패: $e');
          }
        }
        if (oldVersion < 51) {
          try {
            await db.execute(
              'ALTER TABLE homework_items ADD COLUMN default_split_parts INTEGER',
            );
          } catch (e) {
            print(
                '[DB][마이그레이션] v51 homework_items.default_split_parts 추가 실패: $e');
          }
          try {
            await db.execute('''
              UPDATE homework_items
                 SET default_split_parts = CASE
                   WHEN default_split_parts IS NULL OR default_split_parts < 1 THEN 1
                   WHEN default_split_parts > 4 THEN 4
                   ELSE default_split_parts
                 END
               WHERE default_split_parts IS NULL
                  OR default_split_parts < 1
                  OR default_split_parts > 4
            ''');
          } catch (e) {
            print(
                '[DB][마이그레이션] v51 homework_items.default_split_parts 백필 실패: $e');
          }
        }
        if (oldVersion < 52) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(student_basic_info)");
            final has = cols.any((c) => c['name'] == 'notification_consent');
            if (!has) {
              await db.execute(
                "ALTER TABLE student_basic_info ADD COLUMN notification_consent INTEGER DEFAULT 0",
              );
            }
          } catch (e) {
            print(
                '[DB][마이그레이션] v52 student_basic_info.notification_consent 추가 실패: $e');
          }
        }
        if (oldVersion < 53) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(academy_settings)");
            final has = cols.any((c) => c['name'] == 'address');
            if (!has) {
              await db.execute(
                "ALTER TABLE academy_settings ADD COLUMN address TEXT",
              );
            }
          } catch (e) {
            print('[DB][마이그레이션] v53 academy_settings.address 추가 실패: $e');
          }
        }
        if (oldVersion < 54) {
          try {
            Future<void> addColIfMissing(String name, String ddl) async {
              final cols = await db.rawQuery('PRAGMA table_info(memos)');
              if (cols.any((c) => c['name'] == name)) return;
              await db.execute(ddl);
            }

            await addColIfMissing(
                'category', 'ALTER TABLE memos ADD COLUMN category TEXT');
            await addColIfMissing('inquiry_phone',
                'ALTER TABLE memos ADD COLUMN inquiry_phone TEXT');
            await addColIfMissing('inquiry_school_grade',
                'ALTER TABLE memos ADD COLUMN inquiry_school_grade TEXT');
            await addColIfMissing('inquiry_availability',
                'ALTER TABLE memos ADD COLUMN inquiry_availability TEXT');
            await addColIfMissing('inquiry_note',
                'ALTER TABLE memos ADD COLUMN inquiry_note TEXT');
            await addColIfMissing('inquiry_sort_index',
                'ALTER TABLE memos ADD COLUMN inquiry_sort_index INTEGER');
          } catch (e) {
            print('[DB][마이그레이션] v54 memos 문의 컬럼 추가 실패: $e');
          }
        }
        if (oldVersion < 55) {
          try {
            final ovCols =
                await db.rawQuery('PRAGMA table_info(session_overrides)');
            final has = ovCols.any((c) => c['name'] == 'change_reason');
            if (!has) {
              await db.execute(
                  'ALTER TABLE session_overrides ADD COLUMN change_reason TEXT');
            }
          } catch (e) {
            print('[DB][마이그레이션] v55 session_overrides.change_reason 추가 실패: $e');
          }
        }
        if (oldVersion < 56) {
          try {
            Future<void> rebuildExamTable({
              required String name,
              required String createSql,
              required String insertSelect,
            }) async {
              final info = await db.rawQuery('PRAGMA table_info($name)');
              if (info.any((c) => c['name'] == 'season_id')) return;
              final exists = await db.rawQuery(
                  "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                  [name]);
              if (exists.isEmpty) {
                await db.execute(createSql);
                return;
              }
              final tmp = '${name}_old_v55';
              await db.execute('ALTER TABLE $name RENAME TO $tmp');
              await db.execute(createSql);
              await db.execute(insertSelect);
              await db.execute('DROP TABLE $tmp');
            }

            await rebuildExamTable(
              name: 'exam_schedules',
              createSql: '''
                CREATE TABLE exam_schedules (
                  school TEXT,
                  level INTEGER,
                  grade INTEGER,
                  date TEXT,
                  season_id INTEGER NOT NULL DEFAULT 1,
                  names_json TEXT,
                  PRIMARY KEY (school, level, grade, date, season_id)
                )
              ''',
              insertSelect: '''
                INSERT INTO exam_schedules (school, level, grade, date, season_id, names_json)
                SELECT school, level, grade, date, 1, names_json FROM exam_schedules_old_v55
              ''',
            );
            await rebuildExamTable(
              name: 'exam_ranges',
              createSql: '''
                CREATE TABLE exam_ranges (
                  school TEXT,
                  level INTEGER,
                  grade INTEGER,
                  date TEXT,
                  season_id INTEGER NOT NULL DEFAULT 1,
                  range_text TEXT,
                  PRIMARY KEY (school, level, grade, date, season_id)
                )
              ''',
              insertSelect: '''
                INSERT INTO exam_ranges (school, level, grade, date, season_id, range_text)
                SELECT school, level, grade, date, 1, range_text FROM exam_ranges_old_v55
              ''',
            );
            await rebuildExamTable(
              name: 'exam_days',
              createSql: '''
                CREATE TABLE exam_days (
                  school TEXT,
                  level INTEGER,
                  grade INTEGER,
                  date TEXT,
                  season_id INTEGER NOT NULL DEFAULT 1,
                  PRIMARY KEY (school, level, grade, date, season_id)
                )
              ''',
              insertSelect: '''
                INSERT INTO exam_days (school, level, grade, date, season_id)
                SELECT school, level, grade, date, 1 FROM exam_days_old_v55
              ''',
            );

            final asCols =
                await db.rawQuery('PRAGMA table_info(academy_settings)');
            if (!asCols.any((c) => c['name'] == 'active_exam_season_id')) {
              await db.execute(
                  'ALTER TABLE academy_settings ADD COLUMN active_exam_season_id INTEGER NOT NULL DEFAULT 1');
            }
          } catch (e) {
            print(
                '[DB][마이그레이션] v56 exam season_id / active_exam_season_id 실패: $e');
          }
        }
        if (oldVersion < 57) {
          try {
            await _createSeasonRoadmapTables(db);
          } catch (e) {
            print('[DB][마이그레이션] v57 season_roadmap_entries 생성 실패: $e');
          }
        }
        if (oldVersion < 58) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS homework_grading_return_outbox (
                id TEXT PRIMARY KEY,
                student_id TEXT NOT NULL,
                group_id TEXT NOT NULL,
                action TEXT NOT NULL,
                payload_json TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'pending',
                attempt_count INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE INDEX IF NOT EXISTS idx_homework_grading_return_outbox_status
              ON homework_grading_return_outbox(status, created_at)
            ''');
          } catch (e) {
            print('[DB][마이그레이션] v58 채점 반환 outbox 생성 실패: $e');
          }
        }
        if (oldVersion < 59) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(student_basic_info)");
            final has =
                cols.any((c) => c['name'] == 'todo_sheet_alimtalk_consent');
            if (!has) {
              await db.execute(
                "ALTER TABLE student_basic_info ADD COLUMN todo_sheet_alimtalk_consent INTEGER DEFAULT 0",
              );
            }
          } catch (e) {
            print(
                '[DB][마이그레이션] v59 student_basic_info.todo_sheet_alimtalk_consent 추가 실패: $e');
          }
        }
        if (oldVersion < 60) {
          try {
            final cols =
                await db.rawQuery("PRAGMA table_info(student_basic_info)");
            final has = cols
                .any((c) => c['name'] == 'student_sheet_alimtalk_consent');
            if (!has) {
              await db.execute(
                "ALTER TABLE student_basic_info ADD COLUMN student_sheet_alimtalk_consent INTEGER DEFAULT 0",
              );
            }
          } catch (e) {
            print(
                '[DB][마이그레이션] v60 student_basic_info.student_sheet_alimtalk_consent 추가 실패: $e');
          }
        }
      },
    );
  }

  Future<String> _resolveLocalDbPath() async {
    // 우선순위 1) 빌드 타임 주입 경로(override)
    const definedPath =
        String.fromEnvironment('LOCAL_DB_PATH', defaultValue: '');
    if (definedPath.isNotEmpty) {
      return definedPath;
    }

    // 우선순위 2) Windows OneDrive(문서/Documents) 탐색
    try {
      if (Platform.isWindows) {
        final oneDrive = Platform.environment['OneDrive'] ??
            Platform.environment['OneDriveConsumer'] ??
            '';
        final userProfile = Platform.environment['USERPROFILE'] ?? '';

        final candidates = <String>[
          if (oneDrive.isNotEmpty) join(oneDrive, '문서', 'academy.db'),
          if (oneDrive.isNotEmpty) join(oneDrive, 'Documents', 'academy.db'),
          if (userProfile.isNotEmpty)
            join(userProfile, 'OneDrive', '문서', 'academy.db'),
          if (userProfile.isNotEmpty)
            join(userProfile, 'OneDrive', 'Documents', 'academy.db'),
        ];

        for (final p in candidates) {
          final parent = Directory(dirname(p));
          if (await parent.exists()) {
            return p;
          }
        }
      }
    } catch (_) {}

    // 우선순위 3) 일반 문서 디렉터리(앱 전용)
    final documentsDirectory = await getApplicationDocumentsDirectory();
    return join(documentsDirectory.path, 'academy.db');
  }

  // ======== EXAM SCHEDULE/RANGE PERSISTENCE ========
  Future<void> ensureExamTables() async {
    final dbClient = await db;
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS exam_schedules (
        school TEXT,
        level INTEGER,
        grade INTEGER,
        date TEXT,
        season_id INTEGER NOT NULL DEFAULT 1,
        names_json TEXT,
        PRIMARY KEY (school, level, grade, date, season_id)
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS exam_ranges (
        school TEXT,
        level INTEGER,
        grade INTEGER,
        date TEXT,
        season_id INTEGER NOT NULL DEFAULT 1,
        range_text TEXT,
        PRIMARY KEY (school, level, grade, date, season_id)
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS exam_days (
        school TEXT,
        level INTEGER,
        grade INTEGER,
        date TEXT,
        season_id INTEGER NOT NULL DEFAULT 1,
        PRIMARY KEY (school, level, grade, date, season_id)
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS exam_season_snapshots (
        id TEXT PRIMARY KEY,
        created_at TEXT NOT NULL,
        payload_json TEXT NOT NULL
      )
    ''');
  }

  static final _uuid = Uuid();

  Future<String> insertExamSeasonSnapshot(String payloadJson) async {
    final dbClient = await db;
    await ensureExamTables();
    final id = _uuid.v4();
    final createdAt = DateTime.now().toUtc().toIso8601String();
    await dbClient.insert('exam_season_snapshots', {
      'id': id,
      'created_at': createdAt,
      'payload_json': payloadJson,
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listExamSeasonSnapshots() async {
    final dbClient = await db;
    await ensureExamTables();
    return dbClient.query(
      'exam_season_snapshots',
      orderBy: 'created_at DESC',
    );
  }

  Future<Map<String, dynamic>?> getExamSeasonSnapshotById(String id) async {
    final dbClient = await db;
    await ensureExamTables();
    final rows = await dbClient.query(
      'exam_season_snapshots',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<void> saveExamDataForSchoolGrade({
    required String school,
    required int level,
    required int grade,
    required int seasonId,
    required Map<String, List<String>> titlesByDateIso,
    required Map<String, String> rangesByDateIso,
  }) async {
    final dbClient = await db;
    await ensureExamTables();
    await dbClient.transaction((txn) async {
      await txn.delete('exam_schedules',
          where: 'school = ? AND level = ? AND grade = ? AND season_id = ?',
          whereArgs: [school, level, grade, seasonId]);
      await txn.delete('exam_ranges',
          where: 'school = ? AND level = ? AND grade = ? AND season_id = ?',
          whereArgs: [school, level, grade, seasonId]);
      for (final e in titlesByDateIso.entries) {
        await txn.insert(
            'exam_schedules',
            {
              'school': school,
              'level': level,
              'grade': grade,
              'date': e.key,
              'season_id': seasonId,
              'names_json': e.value.isEmpty ? '[]' : jsonEncode(e.value),
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final e in rangesByDateIso.entries) {
        await txn.insert(
            'exam_ranges',
            {
              'school': school,
              'level': level,
              'grade': grade,
              'date': e.key,
              'season_id': seasonId,
              'range_text': e.value,
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<Map<String, dynamic>> loadExamDataForSchoolGrade({
    required String school,
    required int level,
    required int grade,
    required int seasonId,
  }) async {
    final dbClient = await db;
    await ensureExamTables();
    const where = 'school = ? AND level = ? AND grade = ? AND season_id = ?';
    final args = [school, level, grade, seasonId];
    final rows = await Future.wait([
      dbClient.query('exam_schedules', where: where, whereArgs: args),
      dbClient.query('exam_ranges', where: where, whereArgs: args),
      dbClient.query('exam_days', where: where, whereArgs: args),
    ]);
    return {
      'schedules': rows[0],
      'ranges': rows[1],
      'days': rows[2],
    };
  }

  Future<void> saveExamDaysForSchoolGrade({
    required String school,
    required int level,
    required int grade,
    required int seasonId,
    required List<String> daysIso,
  }) async {
    final dbClient = await db;
    await ensureExamTables();
    await dbClient.transaction((txn) async {
      await txn.delete('exam_days',
          where: 'school = ? AND level = ? AND grade = ? AND season_id = ?',
          whereArgs: [school, level, grade, seasonId]);
      for (final d in daysIso) {
        await txn.insert(
            'exam_days',
            {
              'school': school,
              'level': level,
              'grade': grade,
              'date': d,
              'season_id': seasonId,
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, dynamic>>> loadAllExamSchedules() async {
    final dbClient = await db;
    await ensureExamTables();
    return await dbClient.query('exam_schedules', orderBy: 'date ASC');
  }

  Future<List<Map<String, dynamic>>> loadAllExamSchedulesForSeason(
      int seasonId) async {
    final dbClient = await db;
    await ensureExamTables();
    return await dbClient.query('exam_schedules',
        where: 'season_id = ?', whereArgs: [seasonId], orderBy: 'date ASC');
  }

  Future<List<Map<String, dynamic>>> loadAllExamDays() async {
    final dbClient = await db;
    await ensureExamTables();
    return await dbClient.query('exam_days', orderBy: 'date ASC');
  }

  Future<List<Map<String, dynamic>>> loadAllExamDaysForSeason(
      int seasonId) async {
    final dbClient = await db;
    await ensureExamTables();
    return await dbClient.query('exam_days',
        where: 'season_id = ?', whereArgs: [seasonId], orderBy: 'date ASC');
  }

  Future<List<Map<String, dynamic>>> loadAllExamRanges() async {
    final dbClient = await db;
    await ensureExamTables();
    return await dbClient.query('exam_ranges', orderBy: 'date ASC');
  }

  Future<List<Map<String, dynamic>>> loadAllExamRangesForSeason(
      int seasonId) async {
    final dbClient = await db;
    await ensureExamTables();
    return await dbClient.query('exam_ranges',
        where: 'season_id = ?', whereArgs: [seasonId], orderBy: 'date ASC');
  }

  Future<void> deleteExamDataForSchoolGrade({
    required String school,
    required int level,
    required int grade,
    required int seasonId,
  }) async {
    final dbClient = await db;
    await ensureExamTables();
    await dbClient.transaction((txn) async {
      await txn.delete('exam_schedules',
          where: 'school = ? AND level = ? AND grade = ? AND season_id = ?',
          whereArgs: [school, level, grade, seasonId]);
      await txn.delete('exam_ranges',
          where: 'school = ? AND level = ? AND grade = ? AND season_id = ?',
          whereArgs: [school, level, grade, seasonId]);
      await txn.delete('exam_days',
          where: 'school = ? AND level = ? AND grade = ? AND season_id = ?',
          whereArgs: [school, level, grade, seasonId]);
    });
  }

  Future<void> setActiveExamSeasonId(int seasonId) async {
    final dbClient = await db;
    final info = await dbClient.rawQuery('PRAGMA table_info(academy_settings)');
    if (!info.any((c) => c['name'] == 'active_exam_season_id')) {
      await dbClient.execute(
          'ALTER TABLE academy_settings ADD COLUMN active_exam_season_id INTEGER NOT NULL DEFAULT 1');
    }
    await dbClient.update(
      'academy_settings',
      {'active_exam_season_id': seasonId},
      where: 'id = ?',
      whereArgs: [1],
    );
  }

  Future<Database> openDatabaseWithLog(String path,
      {int version = 1,
      OnDatabaseCreateFn? onCreate,
      OnDatabaseVersionChangeFn? onUpgrade,
      OnDatabaseConfigureFn? onConfigure}) async {
    print('[DB][경로] 실제 사용 DB 파일 경로: $path');

    // 메모리 DB는 파일 점검을 건너뜀
    if (path != inMemoryDatabasePath) {
      // 파일 존재 여부 확인
      final file = File(path);
      final exists = await file.exists();
      print('[DB][파일] DB 파일 존재 여부: $exists');
      if (exists) {
        final stat = await file.stat();
        print('[DB][파일] DB 파일 크기: ${stat.size} bytes, 수정일: ${stat.modified}');
      }
    } else {
      print('[DB] server-only: in-memory database in use');
    }

    return await openDatabase(path,
        version: version,
        onCreate: onCreate,
        onUpgrade: onUpgrade,
        onConfigure: onConfigure);
  }

  Future<void> saveAcademySettings(
      AcademySettings settings, String paymentType) async {
    try {
      final dbClient = await db;
      // paymentType 문자열 변환
      String paymentTypeStr = paymentType;
      if (paymentType == 'perClass' || paymentType == 'session')
        paymentTypeStr = 'session';
      if (paymentType == 'monthly') paymentTypeStr = 'monthly';
      print(
          '[DB] saveAcademySettings: $settings, paymentType: $paymentTypeStr');
      await dbClient.insert(
        'academy_settings',
        {
          'id': 1,
          'name': settings.name,
          'slogan': settings.slogan,
          'address': settings.address,
          'default_capacity': settings.defaultCapacity,
          'lesson_duration': settings.lessonDuration,
          'payment_type': paymentTypeStr,
          'logo': settings.logo,
          'session_cycle': settings.sessionCycle, // [추가]
          'active_exam_season_id': settings.activeExamSeasonId,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e, st) {
      print('[DB][ERROR] saveAcademySettings: $e\n$st');
      rethrow;
    }
  }

  // ======== MEMO CRUD ========
  Future<void> addMemo(Map<String, dynamic> map) async {
    final dbClient = await db;
    await ensureMemosTable();
    await dbClient.insert('memos', map,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateMemo(String id, Map<String, dynamic> map) async {
    final dbClient = await db;
    await ensureMemosTable();
    await dbClient.update('memos', map, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteMemo(String id) async {
    final dbClient = await db;
    await ensureMemosTable();
    await dbClient.delete('memos', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> getMemos() async {
    final dbClient = await db;
    await ensureMemosTable();
    return await dbClient.query('memos', orderBy: 'updated_at DESC');
  }

  Future<void> ensureMemosTable() async {
    final dbClient = await db;
    final result = await dbClient.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='memos'");
    if (result.isEmpty) {
      await dbClient.execute('''
        CREATE TABLE IF NOT EXISTS memos (
          id TEXT PRIMARY KEY,
          original TEXT,
          summary TEXT,
          scheduled_at TEXT,
          dismissed INTEGER,
          created_at TEXT,
          updated_at TEXT
        )
      ''');
    }
    try {
      Future<void> addColIfMissing(String name, String ddl) async {
        final cols = await dbClient.rawQuery('PRAGMA table_info(memos)');
        if (cols.any((c) => c['name'] == name)) return;
        await dbClient.execute(ddl);
      }

      await addColIfMissing(
          'category', 'ALTER TABLE memos ADD COLUMN category TEXT');
      await addColIfMissing(
          'inquiry_phone', 'ALTER TABLE memos ADD COLUMN inquiry_phone TEXT');
      await addColIfMissing('inquiry_school_grade',
          'ALTER TABLE memos ADD COLUMN inquiry_school_grade TEXT');
      await addColIfMissing('inquiry_availability',
          'ALTER TABLE memos ADD COLUMN inquiry_availability TEXT');
      await addColIfMissing(
          'inquiry_note', 'ALTER TABLE memos ADD COLUMN inquiry_note TEXT');
      await addColIfMissing('inquiry_sort_index',
          'ALTER TABLE memos ADD COLUMN inquiry_sort_index INTEGER');
    } catch (e) {
      print('[DB][ensureMemosTable] 컬럼 보강 실패: $e');
    }
  }

  // ======== RESOURCES (FOLDERS/FILES) ========
  Future<void> ensureResourceTables() async {
    final dbClient = await db;
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_folders (
        id TEXT PRIMARY KEY,
        name TEXT,
        description TEXT,
        color INTEGER,
        pos_x REAL,
        pos_y REAL,
        width REAL,
        height REAL,
        shape TEXT,
        parent_id TEXT,
        order_index INTEGER
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_files (
        id TEXT PRIMARY KEY,
        name TEXT,
        url TEXT,
        color INTEGER,
        grade TEXT,
        parent_id TEXT,
        pos_x REAL,
        pos_y REAL,
        width REAL,
        height REAL
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_file_orders (
        scope_type TEXT NOT NULL,
        category TEXT NOT NULL,
        parent_id TEXT NOT NULL,
        file_id TEXT NOT NULL,
        order_index INTEGER,
        updated_at INTEGER,
        PRIMARY KEY (scope_type, category, parent_id, file_id)
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_file_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        file_id TEXT,
        grade TEXT,
        url TEXT
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_grades (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT,
        order_index INTEGER
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_file_bookmarks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        file_id TEXT,
        name TEXT,
        description TEXT,
        path TEXT,
        order_index INTEGER
      )
    ''');
    // 아이콘 매핑 테이블 (이름별 아이콘 코드포인트 저장)
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS resource_grade_icons (
        name TEXT PRIMARY KEY,
        icon INTEGER
      )
    ''');
  }

  // ======== SEASON ROADMAP ========
  Future<void> _createSeasonRoadmapTables(DatabaseExecutor dbClient) async {
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS season_roadmap_entries (
        id TEXT PRIMARY KEY,
        season_year INTEGER NOT NULL,
        season_code TEXT NOT NULL,
        school TEXT,
        education_level INTEGER NOT NULL,
        grade INTEGER NOT NULL,
        grade_key TEXT,
        course_label_snapshot TEXT NOT NULL,
        is_optional INTEGER NOT NULL DEFAULT 0,
        order_index INTEGER NOT NULL DEFAULT 0,
        note TEXT,
        updated_at TEXT
      )
    ''');
    await dbClient.execute('''
      CREATE INDEX IF NOT EXISTS idx_season_roadmap_year_code
      ON season_roadmap_entries(season_year, season_code)
    ''');
    await dbClient.execute('''
      CREATE INDEX IF NOT EXISTS idx_season_roadmap_lookup
      ON season_roadmap_entries(season_year, season_code, school, education_level, grade)
    ''');
  }

  Future<void> ensureSeasonRoadmapTables() async {
    final dbClient = await db;
    await _createSeasonRoadmapTables(dbClient);
  }

  Future<List<Map<String, dynamic>>> loadSeasonRoadmapEntriesForYear(
      int seasonYear) async {
    final dbClient = await db;
    await ensureSeasonRoadmapTables();
    return await dbClient.query(
      'season_roadmap_entries',
      where: 'season_year = ?',
      whereArgs: [seasonYear],
      orderBy:
          'season_code ASC, education_level ASC, grade ASC, order_index ASC',
    );
  }

  Future<void> upsertSeasonRoadmapEntries(
      List<Map<String, dynamic>> rows) async {
    final dbClient = await db;
    await ensureSeasonRoadmapTables();
    await dbClient.transaction((txn) async {
      for (final row in rows) {
        await txn.insert(
          'season_roadmap_entries',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<List<Map<String, dynamic>>> lookupSeasonRoadmapEntries({
    required int seasonYear,
    required String seasonCode,
    required String? school,
    required int educationLevel,
    required int grade,
  }) async {
    final dbClient = await db;
    await ensureSeasonRoadmapTables();
    final schoolValue = (school ?? '').trim();
    final rows = await dbClient.query(
      'season_roadmap_entries',
      where: '''
        season_year = ?
        AND season_code = ?
        AND education_level = ?
        AND grade = ?
        AND (school IS NULL OR school = '' OR school = ?)
      ''',
      whereArgs: [
        seasonYear,
        seasonCode,
        educationLevel,
        grade,
        schoolValue,
      ],
      orderBy: 'school DESC, order_index ASC',
    );
    if (schoolValue.isEmpty) {
      return rows.where((row) {
        final rowSchool = (row['school'] ?? '').toString().trim();
        return rowSchool.isEmpty;
      }).toList();
    }
    final schoolSpecific = rows.where((row) {
      final rowSchool = (row['school'] ?? '').toString().trim();
      return rowSchool == schoolValue;
    }).toList();
    return schoolSpecific.isNotEmpty
        ? schoolSpecific
        : rows.where((row) {
            final rowSchool = (row['school'] ?? '').toString().trim();
            return rowSchool.isEmpty;
          }).toList();
  }

  // ======== ANSWER KEY (우측 사이드시트: 책 리스트) ========
  Future<void> ensureAnswerKeyTables() async {
    final dbClient = await db;
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS answer_key_books (
        id TEXT PRIMARY KEY,
        name TEXT,
        description TEXT,
        grade_key TEXT,
        order_index INTEGER
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS answer_key_book_pdfs (
        book_id TEXT,
        grade_key TEXT,
        path TEXT,
        name TEXT,
        PRIMARY KEY (book_id, grade_key)
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS answer_key_grades (
        grade_key TEXT PRIMARY KEY,
        label TEXT,
        order_index INTEGER
      )
    ''');
  }

  Future<List<Map<String, dynamic>>> loadAnswerKeyGrades() async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    return await dbClient.query('answer_key_grades',
        orderBy: 'order_index ASC');
  }

  Future<void> saveAnswerKeyGrades(List<Map<String, dynamic>> rows) async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    await dbClient.transaction((txn) async {
      await txn.delete('answer_key_grades');
      for (final row in rows) {
        await txn.insert('answer_key_grades', row,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, dynamic>>> loadAnswerKeyBooks() async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    return await dbClient.query('answer_key_books', orderBy: 'order_index ASC');
  }

  Future<void> saveAnswerKeyBook(Map<String, dynamic> row) async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    final String id = row['id'] as String;
    // 기존 레코드가 있으면 병합하여 덮어쓰기 (일부 필드만 저장하는 호출에서도 안전)
    final existingList = await dbClient.query('answer_key_books',
        where: 'id = ?', whereArgs: [id], limit: 1);
    Map<String, dynamic> merged = {};
    if (existingList.isNotEmpty) {
      merged = Map<String, dynamic>.from(existingList.first);
    }
    merged.addAll(row);
    await dbClient.insert('answer_key_books', merged,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> saveAnswerKeyBooks(List<Map<String, dynamic>> rows) async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    await dbClient.transaction((txn) async {
      await txn.delete('answer_key_books');
      for (final row in rows) {
        await txn.insert('answer_key_books', row,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> deleteAnswerKeyBook(String id) async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    await dbClient.delete('answer_key_books', where: 'id = ?', whereArgs: [id]);
    await dbClient
        .delete('answer_key_book_pdfs', where: 'book_id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> loadAnswerKeyBookPdfs() async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    return await dbClient.query('answer_key_book_pdfs');
  }

  Future<void> saveAnswerKeyBookPdf(Map<String, dynamic> row) async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    await dbClient.insert('answer_key_book_pdfs', row,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteAnswerKeyBookPdf({
    required String bookId,
    required String gradeKey,
  }) async {
    final dbClient = await db;
    await ensureAnswerKeyTables();
    await dbClient.delete(
      'answer_key_book_pdfs',
      where: 'book_id = ? AND grade_key = ?',
      whereArgs: [bookId, gradeKey],
    );
  }

  Future<void> saveResourceFolders(List<Map<String, dynamic>> rows) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.transaction((txn) async {
      // 기존 모든 폴더 레코드를 지우고 현재 상태를 그대로 저장
      // 이렇게 해야 UI에서 삭제한 폴더가 재시작 시 다시 나타나는 문제를 방지할 수 있음
      await txn.delete('resource_folders');
      for (final row in rows) {
        await txn.insert('resource_folders', row,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  // Category-scoped save to avoid wiping other tabs' data
  Future<void> saveResourceFoldersForCategory(
      String category, List<Map<String, dynamic>> rows) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.transaction((txn) async {
      // v30+: category 열 기반으로 해당 카테고리만 정리
      // 구버전 데이터(카테고리 null)는 교재(textbook)로 간주하여 함께 정리
      if (category == 'textbook') {
        await txn.delete('resource_folders',
            where: 'category = ? OR category IS NULL', whereArgs: [category]);
      } else {
        await txn.delete('resource_folders',
            where: 'category = ?', whereArgs: [category]);
      }
      for (final raw in rows) {
        final row = Map<String, dynamic>.from(raw);
        row['category'] = category;
        await txn.insert('resource_folders', row,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, dynamic>>> loadResourceFolders() async {
    final dbClient = await db;
    await ensureResourceTables();
    return await dbClient.query('resource_folders');
  }

  Future<List<Map<String, dynamic>>> loadResourceFoldersForCategory(
      String category) async {
    final dbClient = await db;
    await ensureResourceTables();
    if (category == 'textbook') {
      return await dbClient.query('resource_folders',
          where: 'category = ? OR category IS NULL', whereArgs: [category]);
    }
    return await dbClient.query('resource_folders',
        where: 'category = ?', whereArgs: [category]);
  }

  Future<void> saveResourceFile(Map<String, dynamic> row) async {
    final dbClient = await db;
    await ensureResourceTables();
    final String id = row['id'] as String;
    // 기존 레코드가 있으면 병합하여 덮어쓰기 (일부 필드만 저장하는 호출에서도 안전하게 유지)
    final existingList = await dbClient.query('resource_files',
        where: 'id = ?', whereArgs: [id], limit: 1);
    Map<String, dynamic> merged = {};
    if (existingList.isNotEmpty) {
      merged = Map<String, dynamic>.from(existingList.first);
    }
    merged.addAll(row);
    await dbClient.insert('resource_files', merged,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> saveResourceFileWithCategory(
      Map<String, dynamic> row, String category) async {
    final dbClient = await db;
    await ensureResourceTables();
    final String id = row['id'] as String;
    final existingList = await dbClient.query('resource_files',
        where: 'id = ?', whereArgs: [id], limit: 1);
    Map<String, dynamic> merged = {};
    if (existingList.isNotEmpty) {
      merged = Map<String, dynamic>.from(existingList.first);
    }
    merged.addAll(row);
    merged['category'] = category;
    await dbClient.insert('resource_files', merged,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> saveResourceFileOrders({
    required String scopeType,
    required String category,
    required String? parentId,
    required List<Map<String, dynamic>> rows,
  }) async {
    final dbClient = await db;
    await ensureResourceTables();
    final parent = (parentId ?? '').trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    await dbClient.transaction((txn) async {
      final existing = await txn.query(
        'resource_file_orders',
        columns: ['file_id'],
        where: 'scope_type = ? AND category = ? AND parent_id = ?',
        whereArgs: [scopeType, category, parent],
      );
      final existingIds = existing
          .map((r) => (r['file_id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final newIds = rows
          .map((r) => (r['file_id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final removed = existingIds.difference(newIds);
      for (final id in removed) {
        await txn.delete(
          'resource_file_orders',
          where:
              'scope_type = ? AND category = ? AND parent_id = ? AND file_id = ?',
          whereArgs: [scopeType, category, parent, id],
        );
      }
      for (final raw in rows) {
        final fileId = (raw['file_id'] as String?) ?? '';
        if (fileId.isEmpty) continue;
        final order = (raw['order_index'] as int?) ?? 0;
        await txn.insert(
          'resource_file_orders',
          {
            'scope_type': scopeType,
            'category': category,
            'parent_id': parent,
            'file_id': fileId,
            'order_index': order,
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<List<Map<String, dynamic>>> loadResourceFileOrders({
    required String scopeType,
    required String category,
    String? parentId,
  }) async {
    final dbClient = await db;
    await ensureResourceTables();
    if (parentId != null) {
      final parent = parentId.trim();
      return await dbClient.query(
        'resource_file_orders',
        where: 'scope_type = ? AND category = ? AND parent_id = ?',
        whereArgs: [scopeType, category, parent],
      );
    }
    return await dbClient.query(
      'resource_file_orders',
      where: 'scope_type = ? AND category = ?',
      whereArgs: [scopeType, category],
    );
  }

  /// category 범위의 resource_files를 "서버 스냅샷"으로 동기화한다.
  ///
  /// - 해당 category에 존재하지만 rows에는 없는 파일은 로컬에서 제거한다.
  /// - rows에 있는 파일은 upsert(기존 레코드와 병합)한다.
  /// - **서버 write는 하지 않는 local-only 동작**이다.
  Future<void> saveResourceFilesForCategory(
      String category, List<Map<String, dynamic>> rows) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.transaction((txn) async {
      final newIds = <String>{};
      for (final r in rows) {
        final id = (r['id'] as String?) ?? '';
        if (id.isNotEmpty) newIds.add(id);
      }

      final existing = (category == 'textbook')
          ? await txn.query('resource_files',
              columns: ['id'],
              where: 'category = ? OR category IS NULL',
              whereArgs: [category])
          : await txn.query('resource_files',
              columns: ['id'], where: 'category = ?', whereArgs: [category]);
      final existingIds = existing
          .map((r) => (r['id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();

      final removed = existingIds.difference(newIds);
      for (final id in removed) {
        await txn.delete('resource_file_links',
            where: 'file_id = ?', whereArgs: [id]);
        await txn.delete('resource_files', where: 'id = ?', whereArgs: [id]);
      }

      for (final raw in rows) {
        final id = (raw['id'] as String?) ?? '';
        if (id.isEmpty) continue;
        final existingList = await txn.query('resource_files',
            where: 'id = ?', whereArgs: [id], limit: 1);
        Map<String, dynamic> merged = {};
        if (existingList.isNotEmpty) {
          merged = Map<String, dynamic>.from(existingList.first);
        }
        merged.addAll(Map<String, dynamic>.from(raw));
        merged['category'] = category;
        await txn.insert('resource_files', merged,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, dynamic>>> loadResourceFiles() async {
    final dbClient = await db;
    await ensureResourceTables();
    return await dbClient.query('resource_files');
  }

  Future<List<Map<String, dynamic>>> loadResourceFilesForCategory(
      String category) async {
    final dbClient = await db;
    await ensureResourceTables();
    if (category == 'textbook') {
      final rows = await dbClient.query('resource_files',
          where: 'category = ? OR category IS NULL', whereArgs: [category]);
      return await _applyResourceFileOrders(category, rows);
    }
    final rows = await dbClient
        .query('resource_files', where: 'category = ?', whereArgs: [category]);
    return await _applyResourceFileOrders(category, rows);
  }

  Future<List<Map<String, dynamic>>> _applyResourceFileOrders(
    String category,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return rows;
    final scopeType =
        category == 'file_shortcut' ? 'file_shortcut' : 'resources';
    final orders =
        await loadResourceFileOrders(scopeType: scopeType, category: category);
    if (orders.isEmpty) {
      await _seedResourceFileOrdersFromRows(
          scopeType: scopeType, category: category, rows: rows);
      return rows;
    }
    final orderByKey = <String, int>{};
    for (final o in orders) {
      final fileId = (o['file_id'] as String?) ?? '';
      if (fileId.isEmpty) continue;
      final parent = (o['parent_id'] as String?) ?? '';
      final order = (o['order_index'] as int?) ?? 0;
      orderByKey['$fileId|$parent'] = order;
    }
    for (final row in rows) {
      final fileId = (row['id'] as String?) ?? '';
      if (fileId.isEmpty) continue;
      final parent = (row['parent_id'] as String?) ?? '';
      final key = '$fileId|$parent';
      if (orderByKey.containsKey(key)) {
        row['order_index'] = orderByKey[key];
      }
    }
    return rows;
  }

  Future<void> _seedResourceFileOrdersFromRows({
    required String scopeType,
    required String category,
    required List<Map<String, dynamic>> rows,
  }) async {
    if (rows.isEmpty) return;
    final byParent = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final fileId = (row['id'] as String?) ?? '';
      if (fileId.isEmpty) continue;
      final parent = (row['parent_id'] as String?) ?? '';
      final order = (row['order_index'] as int?) ?? 0;
      byParent.putIfAbsent(parent, () => <Map<String, dynamic>>[]).add({
        'file_id': fileId,
        'order_index': order,
      });
    }
    for (final entry in byParent.entries) {
      final list = entry.value;
      list.sort((a, b) {
        final ai = (a['order_index'] as int?) ?? 0;
        final bi = (b['order_index'] as int?) ?? 0;
        return ai.compareTo(bi);
      });
      for (int i = 0; i < list.length; i++) {
        list[i]['order_index'] = i;
      }
      await saveResourceFileOrders(
        scopeType: scopeType,
        category: category,
        parentId: entry.key,
        rows: list,
      );
    }
  }

  Future<void> saveResourceFileLinks(
      String fileId, Map<String, String> links) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.transaction((txn) async {
      await txn.delete('resource_file_links',
          where: 'file_id = ?', whereArgs: [fileId]);
      for (final entry in links.entries) {
        final grade = entry.key;
        final url = entry.value.trim();
        if (url.isEmpty) continue;
        await txn.insert('resource_file_links', {
          'file_id': fileId,
          'grade': grade,
          'url': url,
        });
      }
    });
  }

  Future<Map<String, String>> loadResourceFileLinks(String fileId) async {
    final dbClient = await db;
    await ensureResourceTables();
    final rows = await dbClient.query('resource_file_links',
        where: 'file_id = ?', whereArgs: [fileId]);
    final Map<String, String> result = {};
    for (final r in rows) {
      final grade = (r['grade'] as String?) ?? '';
      final url = (r['url'] as String?) ?? '';
      if (grade.isNotEmpty && url.isNotEmpty) result[grade] = url;
    }
    return result;
  }

  Future<void> deleteResourceFile(String fileId) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient
        .delete('resource_files', where: 'id = ?', whereArgs: [fileId]);
  }

  Future<void> deleteResourceFileOrdersByFileId(String fileId) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.delete('resource_file_orders',
        where: 'file_id = ?', whereArgs: [fileId]);
  }

  Future<void> deleteResourceFileLinksByFileId(String fileId) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.delete('resource_file_links',
        where: 'file_id = ?', whereArgs: [fileId]);
  }

  // ======== RESOURCE GRADES ========
  Future<List<Map<String, dynamic>>> getResourceGrades() async {
    final dbClient = await db;
    await ensureResourceTables();
    return await dbClient.query('resource_grades', orderBy: 'order_index ASC');
  }

  Future<void> saveResourceGrades(List<String> names) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.transaction((txn) async {
      await txn.delete('resource_grades');
      for (int i = 0; i < names.length; i++) {
        await txn.insert('resource_grades', {
          'name': names[i],
          'order_index': i,
        });
      }
    });
  }

  // ======== RESOURCE GRADE ICONS ========
  Future<Map<String, int>> getResourceGradeIcons() async {
    final dbClient = await db;
    await ensureResourceTables();
    final rows = await dbClient.query('resource_grade_icons');
    final Map<String, int> result = {};
    for (final r in rows) {
      final name = (r['name'] as String?) ?? '';
      final icon = (r['icon'] as int?) ?? 0;
      if (name.isNotEmpty && icon != 0) result[name] = icon;
    }
    return result;
  }

  Future<void> setResourceGradeIcon(String name, int icon) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient.insert(
        'resource_grade_icons',
        {
          'name': name,
          'icon': icon,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteResourceGradeIcon(String name) async {
    final dbClient = await db;
    await ensureResourceTables();
    await dbClient
        .delete('resource_grade_icons', where: 'name = ?', whereArgs: [name]);
  }

  Future<Map<String, dynamic>?> getAcademySettings() async {
    final dbClient = await db;
    final result = await dbClient
        .query('academy_settings', where: 'id = ?', whereArgs: [1]);
    if (result.isNotEmpty) {
      return result.first;
    }
    return null;
  }

  // 로컬 DB 사용 중단에 따라 미사용 보관 (호출 금지)
  Future<void> saveTeachers(List teachers) async {
    return;
  }

  // 로컬 DB 사용 중단에 따라 미사용 보관 (호출 금지)
  Future<List<Map<String, dynamic>>> getTeachers() async {
    return [];
  }

  Future<void> saveGroups(List<GroupInfo> groups) async {
    final dbClient = await db;
    // upsert로 순서/내용 반영
    print('[GROUPS][local][save] saving ' + groups.length.toString() + ' rows');
    for (int i = 0; i < groups.length; i++) {
      final g = groups[i];
      await dbClient.insert(
        'groups',
        {
          'id': g.id,
          'name': g.name,
          'description': g.description,
          'capacity': g.capacity,
          'duration': g.duration,
          'color': g.color.value,
          'display_order': g.displayOrder ?? i,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<List<GroupInfo>> getGroups() async {
    final dbClient = await db;
    final result =
        await dbClient.query('groups', orderBy: 'display_order ASC, name ASC');
    print('[GROUPS][local][load] loaded ' + result.length.toString() + ' rows');
    return result
        .map((row) => GroupInfo(
              id: row['id'] as String,
              name: row['name'] as String,
              description: row['description'] as String,
              capacity: row['capacity'] as int?, // null 허용
              duration: row['duration'] as int,
              color: Color(row['color'] as int),
              displayOrder: row['display_order'] as int?,
            ))
        .toList();
  }

  Future<void> addGroup(GroupInfo group) async {
    final dbClient = await db;
    await dbClient.insert('groups', {
      'id': group.id,
      'name': group.name,
      'description': group.description,
      'capacity': group.capacity,
      'duration': group.duration,
      'color': group.color.value,
      'display_order': group.displayOrder,
    });
  }

  Future<void> updateGroup(GroupInfo group) async {
    final dbClient = await db;
    await dbClient.update(
        'groups',
        {
          'name': group.name,
          'description': group.description,
          'capacity': group.capacity,
          'duration': group.duration,
          'color': group.color.value,
          'display_order': group.displayOrder,
        },
        where: 'id = ?',
        whereArgs: [group.id]);
  }

  Future<void> deleteGroup(String groupId) async {
    final dbClient = await db;
    await dbClient.delete('groups', where: 'id = ?', whereArgs: [groupId]);
  }

  Future<void> saveOperatingHours(List<OperatingHours> hoursList) async {
    final dbClient = await db;
    await dbClient.delete('operating_hours');
    await dbClient.delete('break_times');
    for (final h in hoursList) {
      // operating_hours 저장
      final opId = await dbClient.insert('operating_hours', {
        'day_of_week': h.dayOfWeek,
        'start_hour': h.startHour,
        'start_minute': h.startMinute,
        'end_hour': h.endHour,
        'end_minute': h.endMinute,
      });
      // break_times 저장
      for (final b in h.breakTimes) {
        await dbClient.insert('break_times', {
          'operating_hour_id': opId,
          'start_hour': b.startHour,
          'start_minute': b.startMinute,
          'end_hour': b.endHour,
          'end_minute': b.endMinute,
        });
      }
    }
  }

  Future<List<OperatingHours>> getOperatingHours() async {
    final dbClient = await db;
    final opRows = await dbClient.query('operating_hours');
    List<OperatingHours> result = [];
    for (final row in opRows) {
      final opId = row['id'] as int;
      final breakRows = await dbClient.query('break_times',
          where: 'operating_hour_id = ?', whereArgs: [opId]);
      final breakTimes = breakRows
          .map((b) => BreakTime(
                startHour: b['start_hour'] as int,
                startMinute: b['start_minute'] as int,
                endHour: b['end_hour'] as int,
                endMinute: b['end_minute'] as int,
              ))
          .toList();
      result.add(OperatingHours(
        id: opId,
        dayOfWeek: row['day_of_week'] as int,
        startHour: row['start_hour'] as int,
        startMinute: row['start_minute'] as int,
        endHour: row['end_hour'] as int,
        endMinute: row['end_minute'] as int,
        breakTimes: breakTimes,
      ));
    }
    return result;
  }

  Future<void> addStudent(Student student) async {
    try {
      final dbClient = await db;
      print('[DB] addStudent: ' + student.toDb().toString());
      await dbClient.transaction((txn) async {
        await txn.insert('students', student.toDb(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      });
    } catch (e, st) {
      print('[DB][ERROR] addStudent: $e\n$st');
      rethrow;
    }
  }

  Future<void> updateStudent(Student student) async {
    print(
        '[DB] updateStudent:  [33m${student.name} [0m, id= [36m${student.id} [0m');
    final dbClient = await db;
    await dbClient.update('students', student.toDb(),
        where: 'id = ?', whereArgs: [student.id]);
  }

  Future<void> deleteStudent(String id) async {
    final dbClient = await db;
    await dbClient.delete('students', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Student>> getStudents() async {
    final dbClient = await db;
    final result = await dbClient.query('students');
    print('DB에서 학생 불러오기: ' + result.toString());
    return result.map((row) => Student.fromDb(row)).toList();
  }

  Future<void> saveStudents(List<Student> students) async {
    final dbClient = await db;
    await dbClient.delete('students');
    for (final s in students) {
      await dbClient.insert('students', s.toDb());
    }
  }

  Future<void> insertStudentBasicInfo(Map<String, dynamic> info) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      await txn.insert('student_basic_info', info,
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<Map<String, dynamic>?> getStudentBasicInfo(String studentId) async {
    final dbClient = await db;
    final result = await dbClient.query('student_basic_info',
        where: 'student_id = ?', whereArgs: [studentId]);
    if (result.isNotEmpty) return result.first;
    return null;
  }

  Future<void> updateStudentBasicInfo(
      String studentId, Map<String, dynamic> info) async {
    print(
        '[DB] updateStudentBasicInfo:  [33mstudentId=$studentId [0m, groupId= [36m${info['group_id']} [0m');
    final dbClient = await db;
    await dbClient.update('student_basic_info', info,
        where: 'student_id = ?', whereArgs: [studentId]);
  }

  Future<void> deleteStudentBasicInfo(String studentId) async {
    final dbClient = await db;
    await dbClient.delete('student_basic_info',
        where: 'student_id = ?', whereArgs: [studentId]);
  }

  Future<void> ensureStudentLevelTables() async {
    final dbClient = await db;
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS student_level_scales (
        level_code INTEGER PRIMARY KEY,
        display_name TEXT NOT NULL,
        upper_percent REAL NOT NULL
      )
    ''');
    await dbClient.execute('''
      CREATE TABLE IF NOT EXISTS student_level_states (
        student_id TEXT PRIMARY KEY,
        current_level_code INTEGER,
        target_level_code INTEGER,
        desired_level_code INTEGER,
        self_assessed_top_percent INTEGER,
        desired_top_percent INTEGER,
        current_top_percent INTEGER,
        predicted_future_top_percent INTEGER,
        updated_at TEXT
      )
    ''');
    final cols =
        await dbClient.rawQuery('PRAGMA table_info(student_level_states)');
    final hasDesired =
        cols.any((c) => '${c['name'] ?? ''}' == 'desired_level_code');
    if (!hasDesired) {
      await dbClient.execute(
        'ALTER TABLE student_level_states ADD COLUMN desired_level_code INTEGER',
      );
    }
    final hasDesiredTop =
        cols.any((c) => '${c['name'] ?? ''}' == 'desired_top_percent');
    if (!hasDesiredTop) {
      await dbClient.execute(
        'ALTER TABLE student_level_states ADD COLUMN desired_top_percent INTEGER',
      );
    }
    for (final column in const [
      'self_assessed_top_percent',
      'current_top_percent',
      'predicted_future_top_percent',
    ]) {
      final exists = cols.any((c) => '${c['name'] ?? ''}' == column);
      if (!exists) {
        await dbClient.execute(
          'ALTER TABLE student_level_states ADD COLUMN $column INTEGER',
        );
      }
    }
  }

  Future<List<Map<String, dynamic>>> getStudentLevelScales() async {
    await ensureStudentLevelTables();
    final dbClient = await db;
    return dbClient.query(
      'student_level_scales',
      orderBy: 'level_code ASC',
    );
  }

  Future<void> saveStudentLevelScales(List<Map<String, dynamic>> rows) async {
    await ensureStudentLevelTables();
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      await txn.delete('student_level_scales');
      for (final row in rows) {
        final int? code = row['level_code'] is int
            ? row['level_code'] as int
            : int.tryParse('${row['level_code'] ?? ''}');
        if (code == null) continue;
        final String name =
            (row['display_name'] as String?)?.trim().isNotEmpty == true
                ? (row['display_name'] as String).trim()
                : '${code}등급';
        final double percent = row['upper_percent'] is num
            ? (row['upper_percent'] as num).toDouble()
            : (double.tryParse('${row['upper_percent'] ?? ''}') ?? 0);
        await txn.insert(
          'student_level_scales',
          {
            'level_code': code,
            'display_name': name,
            'upper_percent': percent,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<Map<String, dynamic>?> getStudentLevelState(String studentId) async {
    await ensureStudentLevelTables();
    final dbClient = await db;
    final rows = await dbClient.query(
      'student_level_states',
      where: 'student_id = ?',
      whereArgs: [studentId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<void> saveStudentLevelState({
    required String studentId,
    int? currentLevelCode,
    int? desiredLevelCode,
    int? selfAssessedTopPercent,
    int? desiredTopPercent,
    int? targetLevelCode,
    int? currentTopPercent,
    int? predictedFutureTopPercent,
  }) async {
    await ensureStudentLevelTables();
    final dbClient = await db;
    if (currentLevelCode == null &&
        desiredLevelCode == null &&
        selfAssessedTopPercent == null &&
        desiredTopPercent == null &&
        targetLevelCode == null &&
        currentTopPercent == null &&
        predictedFutureTopPercent == null) {
      await dbClient.delete(
        'student_level_states',
        where: 'student_id = ?',
        whereArgs: [studentId],
      );
      return;
    }
    await dbClient.insert(
      'student_level_states',
      {
        'student_id': studentId,
        'current_level_code': currentLevelCode,
        'desired_level_code': desiredLevelCode,
        'self_assessed_top_percent': selfAssessedTopPercent,
        'desired_top_percent': desiredTopPercent,
        'target_level_code': targetLevelCode,
        'current_top_percent': currentTopPercent,
        'predicted_future_top_percent': predictedFutureTopPercent,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> addStudentTimeBlock(StudentTimeBlock block) async {
    final dbClient = await db;
    print('[DB] addStudentTimeBlock: ${block.toJson()}');
    await dbClient.insert(
      'student_time_blocks',
      {
        'id': block.id,
        'student_id': block.studentId,
        'day_index': block.dayIndex,
        'start_hour': block.startHour,
        'start_minute': block.startMinute,
        'duration': block.duration.inMinutes,
        'created_at': block.createdAt.toIso8601String(),
        'start_date': block.toJson()['start_date'],
        'end_date': block.toJson()['end_date'],
        'set_id': block.setId,
        'number': block.number,
        'session_type_id': block.sessionTypeId,
        'weekly_order': block.weeklyOrder,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<StudentTimeBlock>> getStudentTimeBlocks() async {
    final dbClient = await db;
    final result = await dbClient.query('student_time_blocks');
    return result
        .map((row) => StudentTimeBlock(
              id: row['id'] as String,
              studentId: row['student_id'] as String,
              dayIndex: row['day_index'] as int? ?? 0,
              startHour: row['start_hour'] as int? ?? 0,
              startMinute: row['start_minute'] as int? ?? 0,
              duration: Duration(minutes: row['duration'] as int? ?? 0),
              createdAt: DateTime.parse(row['created_at'] as String),
              startDate: DateTime.parse(row['start_date'] as String? ??
                  (row['created_at'] as String)),
              endDate: (row['end_date'] as String?) != null
                  ? DateTime.tryParse(row['end_date'] as String)
                  : null,
              setId: row['set_id'] as String?,
              number: row['number'] as int?,
              sessionTypeId: row['session_type_id'] as String?,
              weeklyOrder: row['weekly_order'] as int?,
            ))
        .toList();
  }

  Future<void> saveStudentTimeBlocks(List<StudentTimeBlock> blocks) async {
    final dbClient = await db;
    await dbClient.delete('student_time_blocks');
    for (final block in blocks) {
      await dbClient.insert('student_time_blocks', {
        'id': block.id,
        'student_id': block.studentId,
        'day_index': block.dayIndex,
        'start_hour': block.startHour,
        'start_minute': block.startMinute,
        'duration': block.duration.inMinutes,
        'created_at': block.createdAt.toIso8601String(),
        'start_date': block.toJson()['start_date'],
        'end_date': block.toJson()['end_date'],
        'set_id': block.setId,
        'number': block.number,
        'session_type_id': block.sessionTypeId,
        'weekly_order': block.weeklyOrder,
      });
    }
  }

  Future<void> deleteStudentTimeBlock(String id) async {
    final dbClient = await db;
    await dbClient
        .delete('student_time_blocks', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteStudentTimeBlocksByStudentId(String studentId) async {
    final dbClient = await db;
    await dbClient.delete('student_time_blocks',
        where: 'student_id = ?', whereArgs: [studentId]);
  }

  Future<void> bulkAddStudentTimeBlocks(List<StudentTimeBlock> blocks) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      for (final block in blocks) {
        await txn.insert(
          'student_time_blocks',
          {
            'id': block.id,
            'student_id': block.studentId,
            'day_index': block.dayIndex,
            'start_hour': block.startHour,
            'start_minute': block.startMinute,
            'duration': block.duration.inMinutes,
            'created_at': block.createdAt.toIso8601String(),
            'start_date': block.toJson()['start_date'],
            'end_date': block.toJson()['end_date'],
            'set_id': block.setId,
            'number': block.number,
            'session_type_id': block.sessionTypeId,
            'weekly_order': block.weeklyOrder,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> bulkDeleteStudentTimeBlocks(List<String> blockIds) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      for (final id in blockIds) {
        await txn
            .delete('student_time_blocks', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  Future<void> addSelfStudyTimeBlock(SelfStudyTimeBlock block) async {
    final dbClient = await db;
    await dbClient.insert('self_study_time_blocks', {
      'id': block.id,
      'student_id': block.studentId,
      'day_index': block.dayIndex,
      'start_hour': block.startHour,
      'start_minute': block.startMinute,
      'duration': block.duration.inMinutes,
      'created_at': block.createdAt.toIso8601String(),
      'set_id': block.setId,
      'number': block.number,
    });
  }

  Future<List<SelfStudyTimeBlock>> getSelfStudyTimeBlocks() async {
    final dbClient = await db;
    final result = await dbClient.query('self_study_time_blocks');
    return result
        .map((row) => SelfStudyTimeBlock(
              id: row['id'] as String,
              studentId: row['student_id'] as String,
              dayIndex: row['day_index'] as int,
              startHour: row['start_hour'] as int,
              startMinute: row['start_minute'] as int,
              duration: Duration(minutes: row['duration'] as int),
              createdAt: DateTime.parse(row['created_at'] as String),
              setId: row['set_id'] as String?,
              number: row['number'] as int?,
            ))
        .toList();
  }

  Future<void> saveSelfStudyTimeBlocks(List<SelfStudyTimeBlock> blocks) async {
    final dbClient = await db;
    await dbClient.delete('self_study_time_blocks');
    for (final block in blocks) {
      await dbClient.insert('self_study_time_blocks', {
        'id': block.id,
        'student_id': block.studentId,
        'day_index': block.dayIndex,
        'start_hour': block.startHour,
        'start_minute': block.startMinute,
        'duration': block.duration.inMinutes,
        'created_at': block.createdAt.toIso8601String(),
        'set_id': block.setId,
        'number': block.number,
      });
    }
  }

  Future<void> deleteSelfStudyTimeBlock(String id) async {
    final dbClient = await db;
    await dbClient
        .delete('self_study_time_blocks', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateSelfStudyTimeBlock(
      String id, SelfStudyTimeBlock newBlock) async {
    final dbClient = await db;
    await dbClient.update(
      'self_study_time_blocks',
      newBlock.toDb(),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteSelfStudyTimeBlocksByStudentId(String studentId) async {
    final dbClient = await db;
    await dbClient.delete('self_study_time_blocks',
        where: 'student_id = ?', whereArgs: [studentId]);
  }

  Future<void> bulkAddSelfStudyTimeBlocks(
      List<SelfStudyTimeBlock> blocks) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      for (final block in blocks) {
        await txn.insert(
          'self_study_time_blocks',
          {
            'id': block.id,
            'student_id': block.studentId,
            'day_index': block.dayIndex,
            'start_hour': block.startHour,
            'start_minute': block.startMinute,
            'duration': block.duration.inMinutes,
            'created_at': block.createdAt.toIso8601String(),
            'set_id': block.setId,
            'number': block.number,
          },
        );
      }
    });
  }

  Future<void> bulkDeleteSelfStudyTimeBlocks(List<String> blockIds) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      for (final id in blockIds) {
        await txn
            .delete('self_study_time_blocks', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  Future<void> updateStudentTimeBlock(
      String id, StudentTimeBlock newBlock) async {
    final dbClient = await db;
    // print('[DEBUG][AcademyDbService.updateStudentTimeBlock] id=$id, newBlock=${newBlock.toJson()}');
    final result = await dbClient.update(
      'student_time_blocks',
      newBlock.toJson(),
      where: 'id = ?',
      whereArgs: [id],
    );
    // print('[DEBUG][AcademyDbService.updateStudentTimeBlock] update result: $result');
  }

  Future<void> closeStudentTimeBlocks(
      List<String> blockIds, DateTime endDate) async {
    final dbClient = await db;
    final endIso = DateTime(endDate.year, endDate.month, endDate.day)
        .toIso8601String()
        .split('T')
        .first;
    await dbClient.transaction((txn) async {
      for (final id in blockIds) {
        await txn.update(
          'student_time_blocks',
          {'end_date': endIso},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
  }

  // ClassInfo CRUD
  Future<void> addClass(ClassInfo c) async {
    final dbClient = await db;
    await dbClient.insert('classes', c.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateClass(ClassInfo c) async {
    final dbClient = await db;
    await dbClient
        .update('classes', c.toJson(), where: 'id = ?', whereArgs: [c.id]);
  }

  Future<void> deleteClass(String id) async {
    final dbClient = await db;
    await dbClient.delete('classes', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<ClassInfo>> getClasses() async {
    final dbClient = await db;
    // reorderable 순서 유지: 저장 시 삽입 순서를 rowid로 보존하므로 rowid ASC로 조회
    final result = await dbClient.query('classes', orderBy: 'rowid');
    return result.map((row) => ClassInfo.fromJson(row)).toList();
  }

  Future<void> deleteAllClasses() async {
    final dbClient = await db;
    await dbClient.delete('classes');
  }

  // Payment Records 관련 메소드들
  Future<List<PaymentRecord>> getPaymentRecords() async {
    final dbClient = await db;
    final result = await dbClient.query('payment_records');
    return result.map((map) => PaymentRecord.fromMap(map)).toList();
  }

  Future<PaymentRecord> addPaymentRecord(PaymentRecord record) async {
    final dbClient = await db;
    final id = await dbClient.insert(
      'payment_records',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return record.copyWith(id: id);
  }

  Future<void> updatePaymentRecord(PaymentRecord record) async {
    final dbClient = await db;
    await dbClient.update(
      'payment_records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
  }

  Future<void> deletePaymentRecord(int id) async {
    final dbClient = await db;
    await dbClient.delete(
      'payment_records',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<PaymentRecord>> getPaymentRecordsForStudent(
      String studentId) async {
    final dbClient = await db;
    final result = await dbClient.query(
      'payment_records',
      where: 'student_id = ?',
      whereArgs: [studentId],
    );
    return result.map((map) => PaymentRecord.fromMap(map)).toList();
  }

  // payment_records 테이블 존재 여부 확인 및 생성
  Future<void> ensurePaymentRecordsTable() async {
    final dbClient = await db;

    try {
      // 테이블 존재 여부 확인
      final result = await dbClient.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='payment_records'");

      if (result.isEmpty) {
        print('[DEBUG] payment_records 테이블이 존재하지 않음. 생성 중...');

        // 테이블 생성
        await dbClient.execute('''
          CREATE TABLE payment_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            student_id TEXT,
            cycle INTEGER,
            due_date INTEGER,
            paid_date INTEGER,
            postpone_reason TEXT,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');

        print('[DEBUG] payment_records 테이블 생성 완료');
      } else {
        print('[DEBUG] payment_records 테이블이 이미 존재함');
        // 컬럼 존재 여부 점검 후 없으면 추가
        final columns =
            await dbClient.rawQuery("PRAGMA table_info(payment_records)");
        final hasPostpone =
            columns.any((col) => col['name'] == 'postpone_reason');
        if (!hasPostpone) {
          print('[DB][마이그레이션] payment_records.postpone_reason 컬럼 추가');
          await dbClient.execute(
              'ALTER TABLE payment_records ADD COLUMN postpone_reason TEXT');
        }
      }
    } catch (e) {
      print('[ERROR] payment_records 테이블 확인/생성 중 오류: $e');
      rethrow;
    }
  }

  // =================== STUDENT PAYMENT INFO ===================

  // student_payment_info 테이블 존재 여부 확인 및 생성
  Future<void> ensureStudentPaymentInfoTable() async {
    final dbClient = await db;

    try {
      // 테이블 존재 여부 확인
      final result = await dbClient.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='student_payment_info'");

      if (result.isEmpty) {
        print('[DEBUG] student_payment_info 테이블이 존재하지 않음. 생성 중...');

        // 테이블 생성
        await dbClient.execute('''
          CREATE TABLE student_payment_info (
            id TEXT PRIMARY KEY,
            student_id TEXT UNIQUE,
            registration_date INTEGER,
            payment_method TEXT,
            tuition_fee INTEGER,
            lateness_threshold INTEGER DEFAULT 10,
            schedule_notification INTEGER DEFAULT 0,
            attendance_notification INTEGER DEFAULT 0,
            departure_notification INTEGER DEFAULT 0,
            lateness_notification INTEGER DEFAULT 0,
            payment_channel TEXT DEFAULT 'card',
            payment_note TEXT,
            created_at INTEGER,
            updated_at INTEGER,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');

        print('[DEBUG] student_payment_info 테이블 생성 완료');
      } else {
        print('[DEBUG] student_payment_info 테이블이 이미 존재함');
        final cols =
            await dbClient.rawQuery("PRAGMA table_info(student_payment_info)");
        final names = cols.map((c) => (c['name'] as String?) ?? '').toSet();
        if (!names.contains('payment_channel')) {
          await dbClient.execute(
              "ALTER TABLE student_payment_info ADD COLUMN payment_channel TEXT DEFAULT 'card'");
        }
        if (!names.contains('payment_note')) {
          await dbClient.execute(
              "ALTER TABLE student_payment_info ADD COLUMN payment_note TEXT");
        }
      }
    } catch (e) {
      print('[ERROR] student_payment_info 테이블 확인/생성 중 오류: $e');
      rethrow;
    }
  }

  // 학생 결제 정보 추가
  Future<void> addStudentPaymentInfo(
      Map<String, dynamic> paymentInfoData) async {
    final dbClient = await db;
    await dbClient.insert(
      'student_payment_info',
      paymentInfoData,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    print('[DEBUG] 학생 결제 정보 추가: ${paymentInfoData['student_id']}');
  }

  // 학생 결제 정보 업데이트
  Future<void> updateStudentPaymentInfo(
      String studentId, Map<String, dynamic> paymentInfoData) async {
    final dbClient = await db;
    await dbClient.update(
      'student_payment_info',
      paymentInfoData,
      where: 'student_id = ?',
      whereArgs: [studentId],
    );
    print('[DEBUG] 학생 결제 정보 업데이트: $studentId');
  }

  // 특정 학생의 결제 정보 조회
  Future<Map<String, dynamic>?> getStudentPaymentInfo(String studentId) async {
    final dbClient = await db;
    final result = await dbClient.query(
      'student_payment_info',
      where: 'student_id = ?',
      whereArgs: [studentId],
    );

    if (result.isNotEmpty) {
      return result.first;
    }
    return null;
  }

  // 모든 학생 결제 정보 조회
  Future<List<Map<String, dynamic>>> getAllStudentPaymentInfo() async {
    final dbClient = await db;
    return await dbClient.query('student_payment_info');
  }

  // 학생 결제 정보 삭제
  Future<void> deleteStudentPaymentInfo(String studentId) async {
    final dbClient = await db;
    await dbClient.delete(
      'student_payment_info',
      where: 'student_id = ?',
      whereArgs: [studentId],
    );
    print('[DEBUG] 학생 결제 정보 삭제: $studentId');
  }

  // =================== ATTENDANCE RECORDS ===================

  Future<void> addAttendanceRecord(Map<String, dynamic> attendanceData) async {
    final dbClient = await db;
    await dbClient.insert('attendance_records', attendanceData);
    print(
        '[DEBUG] 출석 기록 추가: ${attendanceData['student_id']} - ${attendanceData['class_date_time']}');
  }

  Future<List<Map<String, dynamic>>> getAttendanceRecords() async {
    final dbClient = await db;
    return await dbClient.query('attendance_records',
        orderBy: 'class_date_time DESC');
  }

  Future<void> updateAttendanceRecord(
      String id, Map<String, dynamic> attendanceData) async {
    final dbClient = await db;
    await dbClient.update(
      'attendance_records',
      attendanceData,
      where: 'id = ?',
      whereArgs: [id],
    );
    print('[DEBUG] 출석 기록 수정: $id');
  }

  Future<void> deleteAttendanceRecord(String id) async {
    final dbClient = await db;
    await dbClient.delete(
      'attendance_records',
      where: 'id = ?',
      whereArgs: [id],
    );
    print('[DEBUG] 출석 기록 삭제: $id');
  }

  // =================== LESSON SNAPSHOTS ===================

  Future<void> addLessonSnapshot({
    required Map<String, dynamic> header,
    required List<Map<String, dynamic>> blocks,
  }) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      await txn.insert(
        'lesson_snapshot_headers',
        header,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      for (final b in blocks) {
        await txn.insert(
          'lesson_snapshot_blocks',
          b,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<List<Map<String, dynamic>>> getAttendanceRecordsForStudent(
      String studentId) async {
    final dbClient = await db;
    final result = await dbClient.query(
      'attendance_records',
      where: 'student_id = ?',
      whereArgs: [studentId],
      orderBy: 'class_date_time DESC',
    );
    return result;
  }

  Future<Map<String, dynamic>?> getAttendanceRecord(
      String studentId, String classDateTime) async {
    final dbClient = await db;
    final result = await dbClient.query(
      'attendance_records',
      where: 'student_id = ? AND class_date_time = ?',
      whereArgs: [studentId, classDateTime],
      limit: 1,
    );
    return result.isNotEmpty ? result.first : null;
  }

  Future<void> ensureAttendanceRecordsTable() async {
    final dbClient = await db;

    try {
      // 테이블 존재 여부 확인
      final result = await dbClient.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='attendance_records'");

      if (result.isEmpty) {
        print('[DEBUG] attendance_records 테이블이 존재하지 않음. 생성 중...');

        // 테이블 생성
        await dbClient.execute('''
          CREATE TABLE attendance_records (
            id TEXT PRIMARY KEY,
            student_id TEXT,
            class_date_time TEXT,
            class_end_time TEXT,
            class_name TEXT,
            is_present INTEGER,
            arrival_time TEXT,
            departure_time TEXT,
            notes TEXT,
            occurrence_id TEXT,
            snapshot_id TEXT,
            created_at TEXT,
            updated_at TEXT,
            FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
          )
        ''');

        print('[DEBUG] attendance_records 테이블 생성 완료');
      } else {
        print('[DEBUG] attendance_records 테이블이 이미 존재함');

        // 기존 테이블이 있으면 스키마 업데이트 확인
        final tableInfo =
            await dbClient.rawQuery("PRAGMA table_info(attendance_records)");
        final columnNames =
            tableInfo.map((col) => col['name'] as String).toList();

        // class_end_time 컬럼이 없으면 추가
        if (!columnNames.contains('class_end_time')) {
          print('[DEBUG] class_end_time 컬럼 추가 중...');
          await dbClient.execute(
              'ALTER TABLE attendance_records ADD COLUMN class_end_time TEXT');
        }

        if (!columnNames.contains('occurrence_id')) {
          print('[DEBUG] occurrence_id 컬럼 추가 중...');
          await dbClient.execute(
              'ALTER TABLE attendance_records ADD COLUMN occurrence_id TEXT');
        }

        // date 컬럼이 있으면 삭제 (SQLite는 DROP COLUMN을 지원하지 않으므로 테이블 재생성)
        // 하지만 이 마이그레이션은 한 번만 실행되어야 함
        if (columnNames.contains('date')) {
          print('[DEBUG] date 컬럼 제거를 위해 테이블 재생성 중...');
          print(
              '[WARNING] 이 작업은 한 번만 실행되어야 합니다. 프로그램 재시작 시 데이터 손실 방지를 위해 주의깊게 진행합니다.');

          // 기존 데이터 백업 (더 안전한 방식)
          final existingData = await dbClient.query('attendance_records');
          print('[DEBUG] 백업된 기존 데이터: ${existingData.length}개 레코드');

          // 기존 테이블 삭제
          await dbClient.execute('DROP TABLE attendance_records');

          // 새 테이블 생성
          await dbClient.execute('''
            CREATE TABLE attendance_records (
              id TEXT PRIMARY KEY,
              student_id TEXT,
              class_date_time TEXT,
              class_end_time TEXT,
              class_name TEXT,
              is_present INTEGER,
              arrival_time TEXT,
              departure_time TEXT,
              notes TEXT,
              occurrence_id TEXT,
              snapshot_id TEXT,
              created_at TEXT,
              updated_at TEXT,
              FOREIGN KEY(student_id) REFERENCES students(id) ON DELETE CASCADE
            )
          ''');

          // 데이터 복원 (date 컬럼 제외, 더 안전한 방식)
          int restoredCount = 0;
          for (final row in existingData) {
            try {
              final newRow = Map<String, dynamic>.from(row);
              newRow.remove('date');

              // class_end_time 계산 (기존 로직에서 duration 사용)
              if (newRow['class_date_time'] != null) {
                try {
                  final classDateTime =
                      DateTime.parse(newRow['class_date_time']);
                  final classEndTime =
                      classDateTime.add(const Duration(minutes: 50)); // 기본 50분
                  newRow['class_end_time'] = classEndTime.toIso8601String();
                } catch (e) {
                  print('[WARNING] class_end_time 계산 실패: $e');
                }
              }

              await dbClient.insert('attendance_records', newRow);
              restoredCount++;
            } catch (e) {
              print('[ERROR] 데이터 복원 실패: $e, 레코드: $row');
            }
          }

          print(
              '[DEBUG] 테이블 재생성 및 데이터 복원 완료: $restoredCount/${existingData.length}개 복원됨');
        }
      }
    } catch (e) {
      print('[ERROR] attendance_records 테이블 확인/생성 중 오류: $e');
      rethrow;
    }
  }

  // =================== SESSION OVERRIDES ===================

  Future<void> addSessionOverride(Map<String, dynamic> data) async {
    final dbClient = await db;
    await dbClient.insert('session_overrides', data,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateSessionOverride(
      String id, Map<String, dynamic> data) async {
    final dbClient = await db;
    await dbClient
        .update('session_overrides', data, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteSessionOverride(String id) async {
    final dbClient = await db;
    await dbClient
        .delete('session_overrides', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteSessionOverridesByStudentId(String studentId) async {
    final dbClient = await db;
    await dbClient.delete('session_overrides',
        where: 'student_id = ?', whereArgs: [studentId]);
  }

  Future<List<Map<String, dynamic>>> getSessionOverridesForStudent(
      String studentId) async {
    final dbClient = await db;
    return await dbClient.query('session_overrides',
        where: 'student_id = ?',
        whereArgs: [studentId],
        orderBy: 'replacement_class_datetime ASC, original_class_datetime ASC');
  }

  Future<List<Map<String, dynamic>>> getSessionOverridesAll() async {
    final dbClient = await db;
    return await dbClient.query('session_overrides',
        orderBy: 'replacement_class_datetime ASC, original_class_datetime ASC');
  }

  // ======== TAG EVENTS PERSISTENCE ========
  Future<void> setTagEventsForSet(
      String setId, List<Map<String, dynamic>> events) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      await txn.delete('tag_events', where: 'set_id = ?', whereArgs: [setId]);
      for (final e in events) {
        final map = Map<String, dynamic>.from(e);
        map['set_id'] = setId;
        await txn.insert('tag_events', map,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> appendTagEvent(Map<String, dynamic> map) async {
    final dbClient = await db;
    await dbClient.insert('tag_events', map,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getTagEventsForSet(String setId) async {
    final dbClient = await db;
    return await dbClient.query('tag_events',
        where: 'set_id = ?', whereArgs: [setId], orderBy: 'timestamp ASC');
  }

  Future<List<Map<String, dynamic>>> getAllTagEvents() async {
    final dbClient = await db;
    return await dbClient.query('tag_events', orderBy: 'timestamp ASC');
  }
}
