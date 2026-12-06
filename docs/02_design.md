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
Notation: A -> B means A determines B. Only dependencies that hold under the business rules are listed.

- department: department_id -> code, name; code -> department_id, name
- student: student_id -> student_no, name, gender, email, enrolled_on, status, department_id; student_no -> student_id; email -> student_id
- teacher: teacher_id -> staff_no, name, email, title, status, department_id; staff_no -> teacher_id; email -> teacher_id
- course: course_id -> course_code, title, credits, department_id; course_code -> course_id
- course_prerequisite: (course_id, required_course_id) is the whole key; no other dependency
- semester: semester_id -> name, start_date, end_date, reg_start, reg_end; name -> semester_id
- classroom: classroom_id -> building, room_no, capacity; (building, room_no) -> classroom_id
- section: section_id -> course_id, semester_id, section_no, teacher_id, capacity; (course_id, semester_id, section_no) -> section_id
- section_meeting: meeting_id -> section_id, classroom_id, weekday, start_period, end_period
- enrollment: enrollment_id -> student_id, section_id, enrolled_on, status, final_score; (student_id, section_id) -> enrollment_id
- class_session: session_id -> section_id, session_date, topic
- attendance: (enrollment_id, session_id) -> section_id, mark; enrollment_id -> section_id (see exception in normalization)
- invoice: invoice_id -> student_id, semester_id, amount, issue_date, due_date; (student_id, semester_id) -> invoice_id
- payment: payment_id -> invoice_id, amount, paid_at, method, reference
- user_account: account_id -> login_name, password_hash, role, status, student_id, teacher_id; login_name -> account_id
- grade_audit: audit_id -> enrollment_id, old_score, new_score, changed_by, changed_at

## Normalization up to BCNF
### Worked example: from UNF to BCNF

Start with a registration sheet, as a registrar might keep it in a spreadsheet. One student row holds a repeating group of courses.

**UNF:**
REGISTRATION (student_no, student_name, department_code, department_name, semester_name, {course_code, course_title, credits, section_no, teacher_staff_no, teacher_name, final_score})

The braces mark a repeating group.

**1NF** (remove the repeating group, one value per cell). Each course now gets its own row, with the student data repeated.
REG1 (student_no, semester_name, course_code, student_name, department_code, department_name, course_title, credits, section_no, teacher_staff_no, teacher_name, final_score)
Key: (student_no, semester_name, course_code). A student takes at most one section of a course per semester (BR-07).

Dependencies:
- student_no -> student_name, department_code
- department_code -> department_name
- course_code -> course_title, credits
- (student_no, semester_name, course_code) -> section_no, final_score
- (course_code, semester_name, section_no) -> teacher_staff_no
- teacher_staff_no -> teacher_name

**2NF** (remove partial dependencies on part of the key):
- student_no -> student_name, department_code, department_name depends only on student_no, so it moves to STUDENT1 (student_no, student_name, department_code, department_name).
- course_code -> course_title, credits depends only on course_code, so it moves to COURSE (course_code, course_title, credits).
- What remains is REG2 (student_no, semester_name, course_code, section_no, teacher_staff_no, teacher_name, final_score).

**3NF** (remove transitive dependencies):
- department_name depends on department_code, which depends on student_no. It moves to DEPARTMENT (department_code, department_name), and STUDENT keeps department_code as a foreign key.
- teacher_name depends on teacher_staff_no, which depends on the section. It moves to TEACHER (teacher_staff_no, teacher_name).
- teacher_staff_no depends on (course_code, semester_name, section_no), so it moves to SECTION (course_code, semester_name, section_no, teacher_staff_no).
- What remains is ENROLLMENT (student_no, semester_name, course_code, section_no, final_score).

**BCNF** (every determinant is a candidate key): in DEPARTMENT, STUDENT, COURSE, TEACHER, SECTION and ENROLLMENT, each determinant is a key of its relation, so all six are in BCNF. These are the same relations as in the final design. The final design adds surrogate integer keys (student_id, course_id, and so on) and keeps the business numbers as unique keys.

### Normal form of each table in the final design

| Table | Candidate keys | Highest normal form | Note |
|---|---|---|---|
| department | department_id; code | BCNF | |
| student | student_id; student_no; email | BCNF | |
| teacher | teacher_id; staff_no; email | BCNF | |
| course | course_id; course_code | BCNF | |
| course_prerequisite | (course_id, required_course_id) | BCNF | all-key relation |
| semester | semester_id; name | BCNF | |
| classroom | classroom_id; (building, room_no) | BCNF | capacity depends on the whole room |
| section | section_id; (course_id, semester_id, section_no) | BCNF | |
| section_meeting | meeting_id; (section_id, weekday, start_period) | BCNF | end_period is not fixed by start_period because class lengths vary (assumption 4) |
| enrollment | enrollment_id; (student_id, section_id) | BCNF | |
| class_session | session_id | BCNF | |
| attendance | (enrollment_id, session_id) | 1NF (justified exception) | see below |
| invoice | invoice_id; (student_id, semester_id) | BCNF | |
| payment | payment_id | BCNF | |
| user_account | account_id; login_name; student_id; teacher_id | BCNF | |
| grade_audit | audit_id | BCNF | |

### Justified exception: attendance

attendance has the key (enrollment_id, session_id), but section_id depends on enrollment_id alone. That is a partial dependency, so the table is not in 2NF.

The repeated section_id is deliberate. It lets two composite foreign keys, (enrollment_id, section_id) -> enrollment and (session_id, section_id) -> class_session, guarantee that a mark links an enrollment and a class session of the same section (BR-16). The database enforces the rule without a trigger.

The risk is that section_id could be stored inconsistently. The composite foreign keys prevent this, because a wrong section_id cannot match both parent rows. The cost is one extra small column per row.

## Relational algebra

_To be written._

## Data dictionary

_To be written._