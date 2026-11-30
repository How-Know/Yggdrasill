import 'package:flutter/material.dart';
import 'group_info.dart';
import 'education_level.dart';
import 'student_flow.dart';

class Student {
  final String id;
  final String name;
  final String school;
  final int grade;
  final EducationLevel educationLevel;
  final GroupInfo? groupInfo;
  final String? phoneNumber;
  final String? parentPhoneNumber;
  final String? groupId;
  /// photo | emoji | monogram
  final String? avatarKind;
  final String? avatarUrl;
  final String? avatarEmoji;
  final int? avatarMonogramStyle;

  /// 학생앱 표시용 닉네임. 없으면 null.
  final String? nickname;

  Student({
    required this.id,
    required this.name,
    required this.school,
    required this.grade,
    required this.educationLevel,
    this.groupInfo,
    this.phoneNumber,
    this.parentPhoneNumber,
    this.groupId,
    this.avatarKind,
    this.avatarUrl,
    this.avatarEmoji,
    this.avatarMonogramStyle,
    this.nickname,
  });

  Student copyWith({
    String? id,
    String? name,
    String? school,
    int? grade,
    EducationLevel? educationLevel,
    GroupInfo? groupInfo,
    String? phoneNumber,
    String? parentPhoneNumber,
    String? groupId,
    String? avatarKind,
    String? avatarUrl,
    String? avatarEmoji,
    int? avatarMonogramStyle,
    String? nickname,
    bool clearGroupInfo = false,
    bool clearGroupId = false,
    bool clearNickname = false,
  }) {
    return Student(
      id: id ?? this.id,
      name: name ?? this.name,
      school: school ?? this.school,
      grade: grade ?? this.grade,
      educationLevel: educationLevel ?? this.educationLevel,
      groupInfo: clearGroupInfo ? null : (groupInfo ?? this.groupInfo),
      phoneNumber: phoneNumber ?? this.phoneNumber,
      parentPhoneNumber: parentPhoneNumber ?? this.parentPhoneNumber,
      groupId: clearGroupId ? null : (groupId ?? this.groupId),
      avatarKind: avatarKind ?? this.avatarKind,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      avatarEmoji: avatarEmoji ?? this.avatarEmoji,
      avatarMonogramStyle: avatarMonogramStyle ?? this.avatarMonogramStyle,
      nickname: clearNickname ? null : (nickname ?? this.nickname),
    );
  }

  factory Student.fromDb(Map<String, dynamic> row) {
    final nick = (row['nickname'] as String?)?.trim();
    return Student(
      id: row['id'] as String,
      name: row['name'] as String,
      school: row['school'] as String,
      grade: row['grade'] as int,
      educationLevel: EducationLevel.values[row['education_level'] as int],
      phoneNumber: row['phone_number'] as String?,
      parentPhoneNumber: row['parent_phone_number'] as String?,

      groupId: row['group_id'] as String?,
      groupInfo: null,
      avatarKind: row['avatar_kind'] as String?,
      avatarUrl: row['avatar_url'] as String?,
      avatarEmoji: row['avatar_emoji'] as String?,
      avatarMonogramStyle: (row['avatar_monogram_style'] as num?)?.toInt(),
      nickname: (nick == null || nick.isEmpty) ? null : nick,
    );
  }

  Map<String, dynamic> toDb() {
    return {
      'id': id,
      'name': name,
      'school': school,
      'grade': grade,
      'education_level': educationLevel.index,
    };
  }

  // 호환성을 위한 getter들 (기본값 제공)
  DateTime get registrationDate => DateTime.now();

  @override
  String toString() {
    return 'Student(id: $id, name: $name, school: $school, grade: $grade, educationLevel: $educationLevel, groupInfo: $groupInfo, phoneNumber: $phoneNumber, parentPhoneNumber: $parentPhoneNumber, groupId: $groupId)';
  }
}

class StudentBasicInfo {
  final String studentId;
  final String? phoneNumber;
  final String? parentPhoneNumber;
  final String? groupId;
  final DateTime? registrationDate;
  final String? memo;
  final List<StudentFlow> flows;
  final bool notificationConsent;
  final bool todoSheetAlimtalkConsent;
  final bool studentSheetAlimtalkConsent;

  StudentBasicInfo({
    required this.studentId,
    this.phoneNumber,
    this.parentPhoneNumber,
    this.groupId,
    this.registrationDate,
    this.memo,
    List<StudentFlow>? flows,
    this.notificationConsent = false,
    this.todoSheetAlimtalkConsent = false,
    this.studentSheetAlimtalkConsent = false,
  }) : flows = flows ?? const <StudentFlow>[];

  StudentBasicInfo copyWith({
    String? phoneNumber,
    String? parentPhoneNumber,
    String? groupId,
    DateTime? registrationDate,
    String? memo,
    List<StudentFlow>? flows,
    bool clearGroupId = false,
    bool? notificationConsent,
    bool? todoSheetAlimtalkConsent,
    bool? studentSheetAlimtalkConsent,
  }) {
    return StudentBasicInfo(
      studentId: studentId,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      parentPhoneNumber: parentPhoneNumber ?? this.parentPhoneNumber,
      groupId: clearGroupId ? null : (groupId ?? this.groupId),
      registrationDate: registrationDate ?? this.registrationDate,
      memo: memo ?? this.memo,
      flows: flows ?? this.flows,
      notificationConsent: notificationConsent ?? this.notificationConsent,
      todoSheetAlimtalkConsent:
          todoSheetAlimtalkConsent ?? this.todoSheetAlimtalkConsent,
      studentSheetAlimtalkConsent:
          studentSheetAlimtalkConsent ?? this.studentSheetAlimtalkConsent,
    );
  }

  factory StudentBasicInfo.fromDb(Map<String, dynamic> row) {
    return StudentBasicInfo(
      studentId: row['student_id'] as String,
      phoneNumber: row['phone_number'] as String?,
      parentPhoneNumber: row['parent_phone_number'] as String?,
      groupId: row['group_id'] as String?,
      memo: row['memo'] as String?,
      flows: StudentFlow.decodeList(row['flows']),
      notificationConsent: (row['notification_consent'] as int?) == 1,
      todoSheetAlimtalkConsent:
          (row['todo_sheet_alimtalk_consent'] as int?) == 1,
      studentSheetAlimtalkConsent:
          (row['student_sheet_alimtalk_consent'] as int?) == 1,
    );
  }

  Map<String, dynamic> toDb() {
    return {
      'student_id': studentId,
      'phone_number': phoneNumber,
      'parent_phone_number': parentPhoneNumber,
      'group_id': groupId,
      'memo': memo,
      'flows': StudentFlow.encodeListToJson(flows),
      'notification_consent': notificationConsent ? 1 : 0,
      'todo_sheet_alimtalk_consent': todoSheetAlimtalkConsent ? 1 : 0,
      'student_sheet_alimtalk_consent': studentSheetAlimtalkConsent ? 1 : 0,
    };
  }

  // 호환성을 위한 getter들 (기본값 제공)
  String get studentPaymentType => 'monthly';
  int get studentSessionCycle => 1;

  @override
  String toString() {
    return 'StudentBasicInfo(studentId: $studentId, phoneNumber: $phoneNumber, parentPhoneNumber: $parentPhoneNumber, groupId: $groupId, memo: $memo)';
  }
}

 