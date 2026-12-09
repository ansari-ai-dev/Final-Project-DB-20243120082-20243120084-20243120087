-- ============================================================================
-- 01_schema.sql  -  Smart Campus Management System (MySQL 8.0)
-- Phase 3. Owner: Esa. Design: docs/02_design.md. Business rules: docs/01_requirements.md
--
-- Creates the database and all 16 tables with keys and constraints.
-- Safe to re-run: tables are dropped first (children before parents).
-- Foreign keys use no ON DELETE / ON UPDATE clause. The default (NO ACTION) behaves
-- like RESTRICT in InnoDB: a parent row with children cannot be deleted (BR-19), and
-- MySQL allows CHECK constraints on those columns (it rejects them with CASCADE / SET NULL).
-- ============================================================================

CREATE DATABASE IF NOT EXISTS smart_campus
  DEFAULT CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE smart_campus;

DROP TABLE IF EXISTS grade_audit;
DROP TABLE IF EXISTS user_account;
DROP TABLE IF EXISTS payment;
DROP TABLE IF EXISTS invoice;
DROP TABLE IF EXISTS attendance;
DROP TABLE IF EXISTS class_session;
DROP TABLE IF EXISTS enrollment;
DROP TABLE IF EXISTS section_meeting;
DROP TABLE IF EXISTS section;
DROP TABLE IF EXISTS classroom;
DROP TABLE IF EXISTS semester;
DROP TABLE IF EXISTS course_prerequisite;
DROP TABLE IF EXISTS course;
DROP TABLE IF EXISTS teacher;
DROP TABLE IF EXISTS student;
DROP TABLE IF EXISTS department;

-- ---------------------------------------------------------------- department
CREATE TABLE department (
  department_id INT          NOT NULL AUTO_INCREMENT,
  code          VARCHAR(10)  NOT NULL,
  name          VARCHAR(100) NOT NULL,
  CONSTRAINT pk_department      PRIMARY KEY (department_id),
  CONSTRAINT uq_department_code UNIQUE (code),
  CONSTRAINT uq_department_name UNIQUE (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------------ student
CREATE TABLE student (
  student_id    INT          NOT NULL AUTO_INCREMENT,
  student_no    VARCHAR(10)  NOT NULL,
  name          VARCHAR(100) NOT NULL,
  gender        CHAR(1)      NULL,
  email         VARCHAR(120) NOT NULL,
  enrolled_on   DATE         NOT NULL,
  status        VARCHAR(10)  NOT NULL DEFAULT 'active',
  department_id INT          NOT NULL,
  CONSTRAINT pk_student            PRIMARY KEY (student_id),
  CONSTRAINT uq_student_no         UNIQUE (student_no),
  CONSTRAINT uq_student_email      UNIQUE (email),
  CONSTRAINT fk_student_department FOREIGN KEY (department_id) REFERENCES department (department_id),
  CONSTRAINT chk_student_gender    CHECK (gender IS NULL OR gender IN ('M','F')),
  CONSTRAINT chk_student_status    CHECK (status IN ('active','inactive')),
  CONSTRAINT chk_student_email     CHECK (email LIKE '%_@_%')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------------ teacher
CREATE TABLE teacher (
  teacher_id    INT          NOT NULL AUTO_INCREMENT,
  staff_no      VARCHAR(10)  NOT NULL,
  name          VARCHAR(100) NOT NULL,
  email         VARCHAR(120) NOT NULL,
  title         VARCHAR(30)  NULL,
  status        VARCHAR(10)  NOT NULL DEFAULT 'active',
  department_id INT          NOT NULL,
  CONSTRAINT pk_teacher            PRIMARY KEY (teacher_id),
  CONSTRAINT uq_teacher_staff_no   UNIQUE (staff_no),
  CONSTRAINT uq_teacher_email      UNIQUE (email),
  CONSTRAINT fk_teacher_department FOREIGN KEY (department_id) REFERENCES department (department_id),
  CONSTRAINT chk_teacher_status    CHECK (status IN ('active','inactive')),
  CONSTRAINT chk_teacher_email     CHECK (email LIKE '%_@_%')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------------- course
CREATE TABLE course (
  course_id     INT          NOT NULL AUTO_INCREMENT,
  course_code   VARCHAR(10)  NOT NULL,
  title         VARCHAR(100) NOT NULL,
  credits       TINYINT UNSIGNED NOT NULL,
  department_id INT          NOT NULL,
  CONSTRAINT pk_course            PRIMARY KEY (course_id),
  CONSTRAINT uq_course_code       UNIQUE (course_code),
  CONSTRAINT fk_course_department FOREIGN KEY (department_id) REFERENCES department (department_id),
  CONSTRAINT chk_course_credits   CHECK (credits BETWEEN 1 AND 10)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- -------------------------------------------------------- course_prerequisite
CREATE TABLE course_prerequisite (
  course_id          INT NOT NULL,
  required_course_id INT NOT NULL,
  CONSTRAINT pk_course_prerequisite PRIMARY KEY (course_id, required_course_id),
  CONSTRAINT fk_prereq_course       FOREIGN KEY (course_id)          REFERENCES course (course_id),
  CONSTRAINT fk_prereq_required     FOREIGN KEY (required_course_id) REFERENCES course (course_id),
  CONSTRAINT chk_prereq_not_self    CHECK (course_id <> required_course_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ----------------------------------------------------------------- semester
CREATE TABLE semester (
  semester_id INT         NOT NULL AUTO_INCREMENT,
  name        VARCHAR(20) NOT NULL,
  start_date  DATE        NOT NULL,
  end_date    DATE        NOT NULL,
  reg_start   DATE        NOT NULL,
  reg_end     DATE        NOT NULL,
  CONSTRAINT pk_semester        PRIMARY KEY (semester_id),
  CONSTRAINT uq_semester_name   UNIQUE (name),
  CONSTRAINT chk_semester_dates CHECK (start_date < end_date),
  CONSTRAINT chk_semester_reg   CHECK (reg_start <= reg_end AND reg_end <= end_date)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------- classroom
CREATE TABLE classroom (
  classroom_id INT         NOT NULL AUTO_INCREMENT,
  building     VARCHAR(30) NOT NULL,
  room_no      VARCHAR(10) NOT NULL,
  capacity     SMALLINT UNSIGNED NOT NULL,
  CONSTRAINT pk_classroom          PRIMARY KEY (classroom_id),
  CONSTRAINT uq_classroom_room     UNIQUE (building, room_no),
  CONSTRAINT chk_classroom_capacity CHECK (capacity > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------------ section
CREATE TABLE section (
  section_id  INT NOT NULL AUTO_INCREMENT,
  course_id   INT NOT NULL,
  semester_id INT NOT NULL,
  section_no  TINYINT UNSIGNED NOT NULL,
  teacher_id  INT NOT NULL,
  capacity    SMALLINT UNSIGNED NOT NULL,
  CONSTRAINT pk_section          PRIMARY KEY (section_id),
  CONSTRAINT uq_section_number   UNIQUE (course_id, semester_id, section_no),
  CONSTRAINT fk_section_course   FOREIGN KEY (course_id)   REFERENCES course (course_id),
  CONSTRAINT fk_section_semester FOREIGN KEY (semester_id) REFERENCES semester (semester_id),
  CONSTRAINT fk_section_teacher  FOREIGN KEY (teacher_id)  REFERENCES teacher (teacher_id),
  CONSTRAINT chk_section_no       CHECK (section_no > 0),
  CONSTRAINT chk_section_capacity CHECK (capacity > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------- section_meeting
CREATE TABLE section_meeting (
  meeting_id   INT NOT NULL AUTO_INCREMENT,
  section_id   INT NOT NULL,
  classroom_id INT NOT NULL,
  weekday      TINYINT UNSIGNED NOT NULL,
  start_period TINYINT UNSIGNED NOT NULL,
  end_period   TINYINT UNSIGNED NOT NULL,
  CONSTRAINT pk_section_meeting     PRIMARY KEY (meeting_id),
  CONSTRAINT uq_meeting_slot        UNIQUE (section_id, weekday, start_period),
  CONSTRAINT fk_meeting_section     FOREIGN KEY (section_id)   REFERENCES section (section_id),
  CONSTRAINT fk_meeting_classroom   FOREIGN KEY (classroom_id) REFERENCES classroom (classroom_id),
  CONSTRAINT chk_meeting_weekday    CHECK (weekday BETWEEN 1 AND 7),
  CONSTRAINT chk_meeting_periods    CHECK (start_period BETWEEN 1 AND 12
                                       AND end_period BETWEEN start_period AND 12)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- --------------------------------------------------------------- enrollment
CREATE TABLE enrollment (
  enrollment_id INT NOT NULL AUTO_INCREMENT,
  student_id    INT NOT NULL,
  section_id    INT NOT NULL,
  enrolled_on   DATE NOT NULL,
  status        VARCHAR(10)  NOT NULL DEFAULT 'active',
  final_score   DECIMAL(5,2) NULL,
  CONSTRAINT pk_enrollment            PRIMARY KEY (enrollment_id),
  CONSTRAINT uq_enrollment_student_section UNIQUE (student_id, section_id),      -- BR-02
  CONSTRAINT uq_enrollment_id_section UNIQUE (enrollment_id, section_id),        -- target of attendance FK (BR-16)
  CONSTRAINT fk_enrollment_student    FOREIGN KEY (student_id) REFERENCES student (student_id),
  CONSTRAINT fk_enrollment_section    FOREIGN KEY (section_id) REFERENCES section (section_id),
  CONSTRAINT chk_enrollment_status    CHECK (status IN ('active','dropped')),
  CONSTRAINT chk_enrollment_score     CHECK (final_score IS NULL OR final_score BETWEEN 0 AND 100),   -- BR-13
  CONSTRAINT chk_enrollment_dropped   CHECK (status <> 'dropped' OR final_score IS NULL)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------ class_session
CREATE TABLE class_session (
  session_id   INT NOT NULL AUTO_INCREMENT,
  section_id   INT NOT NULL,
  session_date DATE NOT NULL,
  topic        VARCHAR(100) NULL,
  CONSTRAINT pk_class_session       PRIMARY KEY (session_id),
  CONSTRAINT uq_session_id_section  UNIQUE (session_id, section_id),             -- target of attendance FK (BR-16)
  CONSTRAINT uq_session_section_date UNIQUE (section_id, session_date),
  CONSTRAINT fk_session_section     FOREIGN KEY (section_id) REFERENCES section (section_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- --------------------------------------------------------------- attendance
-- section_id is repeated on purpose (justified 2NF exception, docs/02_design.md):
-- the two composite foreign keys force the enrollment and the class session to belong
-- to the same section (BR-16) without a trigger.
CREATE TABLE attendance (
  enrollment_id INT NOT NULL,
  session_id    INT NOT NULL,
  section_id    INT NOT NULL,
  mark          VARCHAR(10) NOT NULL,
  CONSTRAINT pk_attendance            PRIMARY KEY (enrollment_id, session_id),   -- BR-15
  CONSTRAINT fk_attendance_enrollment FOREIGN KEY (enrollment_id, section_id)
                                      REFERENCES enrollment (enrollment_id, section_id),
  CONSTRAINT fk_attendance_session    FOREIGN KEY (session_id, section_id)
                                      REFERENCES class_session (session_id, section_id),
  CONSTRAINT chk_attendance_mark      CHECK (mark IN ('present','absent','late','excused'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------------ invoice
CREATE TABLE invoice (
  invoice_id  INT NOT NULL AUTO_INCREMENT,
  student_id  INT NOT NULL,
  semester_id INT NOT NULL,
  amount      DECIMAL(10,2) NOT NULL,
  issue_date  DATE NOT NULL,
  due_date    DATE NOT NULL,
  CONSTRAINT pk_invoice          PRIMARY KEY (invoice_id),
  CONSTRAINT uq_invoice_student_semester UNIQUE (student_id, semester_id),         -- FR-11
  CONSTRAINT fk_invoice_student  FOREIGN KEY (student_id)  REFERENCES student (student_id),
  CONSTRAINT fk_invoice_semester FOREIGN KEY (semester_id) REFERENCES semester (semester_id),
  CONSTRAINT chk_invoice_amount  CHECK (amount > 0),                               -- BR-17
  CONSTRAINT chk_invoice_dates   CHECK (due_date >= issue_date)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------------ payment
CREATE TABLE payment (
  payment_id INT NOT NULL AUTO_INCREMENT,
  invoice_id INT NOT NULL,
  amount     DECIMAL(10,2) NOT NULL,
  paid_at    DATETIME NOT NULL,
  method     VARCHAR(20) NOT NULL,
  reference  VARCHAR(40) NULL,
  CONSTRAINT pk_payment         PRIMARY KEY (payment_id),
  CONSTRAINT fk_payment_invoice FOREIGN KEY (invoice_id) REFERENCES invoice (invoice_id),
  CONSTRAINT chk_payment_amount CHECK (amount > 0),                                -- BR-17
  CONSTRAINT chk_payment_method CHECK (method IN ('alipay','wechat_pay','bank_transfer','card','cash'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ------------------------------------------------------------- user_account
CREATE TABLE user_account (
  account_id    INT NOT NULL AUTO_INCREMENT,
  login_name    VARCHAR(40)  NOT NULL,
  password_hash VARCHAR(255) NOT NULL,        -- salted hash, never a plain password
  role          VARCHAR(15)  NOT NULL,
  status        VARCHAR(10)  NOT NULL DEFAULT 'active',
  student_id    INT NULL,
  teacher_id    INT NULL,
  CONSTRAINT pk_user_account      PRIMARY KEY (account_id),
  CONSTRAINT uq_account_login     UNIQUE (login_name),                              -- BR-01
  CONSTRAINT uq_account_student   UNIQUE (student_id),
  CONSTRAINT uq_account_teacher   UNIQUE (teacher_id),
  CONSTRAINT fk_account_student   FOREIGN KEY (student_id) REFERENCES student (student_id),
  CONSTRAINT fk_account_teacher   FOREIGN KEY (teacher_id) REFERENCES teacher (teacher_id),
  CONSTRAINT chk_account_status   CHECK (status IN ('active','inactive')),
  CONSTRAINT chk_account_role     CHECK (
        (role = 'student' AND student_id IS NOT NULL AND teacher_id IS NULL)
     OR (role = 'teacher' AND teacher_id IS NOT NULL AND student_id IS NULL)
     OR (role IN ('administrator','registrar','finance') AND student_id IS NULL AND teacher_id IS NULL))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- -------------------------------------------------------------- grade_audit
-- changed_by holds USER() (database user), not a foreign key, so history survives account changes.
-- USER() can be up to 288 characters (32-character user + @ + 255-character host).
CREATE TABLE grade_audit (
  audit_id      INT NOT NULL AUTO_INCREMENT,
  enrollment_id INT NOT NULL,
  old_score     DECIMAL(5,2) NULL,
  new_score     DECIMAL(5,2) NULL,
  changed_by    VARCHAR(288) NOT NULL,
  changed_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT pk_grade_audit        PRIMARY KEY (audit_id),
  CONSTRAINT fk_audit_enrollment   FOREIGN KEY (enrollment_id) REFERENCES enrollment (enrollment_id),
  CONSTRAINT chk_audit_old_score   CHECK (old_score IS NULL OR old_score BETWEEN 0 AND 100),
  CONSTRAINT chk_audit_new_score   CHECK (new_score IS NULL OR new_score BETWEEN 0 AND 100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
