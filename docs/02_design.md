# Conceptual and Logical Design

Owner: Ali

## ER diagram

Source: `er_diagram/er_diagram.mmd`. Picture: `er_diagram/er_diagram.png`.

![ER diagram](er_diagram/er_diagram.png)

The design has 16 entities. Each entity has a surrogate integer primary key (`..._id`) and, where the business uses a number or code, a separate unique key (for example `student_no`, `course_code`).

## ER to relational mapping

Rules used:
1. Each entity becomes one relation; its identifier becomes the primary key (PK).
2. A one-to-many relationship puts a foreign key (FK) on the "many" side.
3. A many-to-many relationship becomes its own relation whose key combines both parents.
4. An optional one-to-one relationship becomes a nullable, unique FK.

### Relations (PK = primary key, FK = foreign key, UK = unique)

- department (department_id PK, code UK, name)
- student (student_id PK, student_no UK, name, gender, email UK, enrolled_on, status, department_id FK -> department)
- teacher (teacher_id PK, staff_no UK, name, email UK, title, status, department_id FK -> department)
- course (course_id PK, course_code UK, title, credits, department_id FK -> department)
- course_prerequisite (course_id PK FK -> course, required_course_id PK FK -> course)
- semester (semester_id PK, name UK, start_date, end_date, reg_start, reg_end)
- classroom (classroom_id PK, building, room_no, capacity; UK (building, room_no))
- section (section_id PK, course_id FK -> course, semester_id FK -> semester, section_no, teacher_id FK -> teacher, capacity; UK (course_id, semester_id, section_no))
- section_meeting (meeting_id PK, section_id FK -> section, classroom_id FK -> classroom, weekday, start_period, end_period)
- enrollment (enrollment_id PK, student_id FK -> student, section_id FK -> section, enrolled_on, status, final_score; UK (student_id, section_id); UK (enrollment_id, section_id))
- class_session (session_id PK, section_id FK -> section, session_date, topic; UK (session_id, section_id))
- attendance (enrollment_id PK FK, session_id PK FK, section_id, mark; FK (enrollment_id, section_id) -> enrollment; FK (session_id, section_id) -> class_session)
- invoice (invoice_id PK, student_id FK -> student, semester_id FK -> semester, amount, issue_date, due_date; UK (student_id, semester_id))
- payment (payment_id PK, invoice_id FK -> invoice, amount, paid_at, method, reference)
- user_account (account_id PK, login_name UK, password_hash, role, status, student_id FK UK -> student, teacher_id FK UK -> teacher)
- grade_audit (audit_id PK, enrollment_id FK -> enrollment, old_score, new_score, changed_by FK -> user_account, changed_at)

### Many-to-many relationships resolved

- course to course (prerequisites): course_prerequisite
- student to section: enrollment
- enrollment to class_session: attendance

### Design decisions

- Calculated values (seats taken, invoice balance, attendance rate) are not stored. They are computed by queries, so they can never disagree with the real rows.
- BR-16 is enforced by composite foreign keys in attendance, so a mark can only link an enrollment and a class session of the same section.
- user_account has two nullable unique foreign keys, with a CHECK so a row never links to both a student and a teacher.

## Functional dependencies

_To be written._

## Normalization up to BCNF

_To be written._

## Relational algebra

_To be written._

## Data dictionary

_To be written._