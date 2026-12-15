# Conceptual and Logical Design

Owner: Ali

## ER diagram

Source: `er_diagram/er_diagram.mmd`. Picture: `er_diagram/er_diagram.png`.

![ER diagram](er_diagram/er_diagram.png)

The design has 16 entities. Each entity has a surrogate integer primary key (`..._id`) and, where the business uses a number or code, a separate unique key (for example `student_no`, `course_code`).

### Conceptual diagram

Source: `er_diagram/er_conceptual.mmd`. Picture: `er_diagram/er_conceptual.png`.

The conceptual diagram shows the many-to-many links directly, before they are resolved into tables.

![Conceptual ER diagram](er_diagram/er_conceptual.png)

How the many-to-many links are resolved in the logical design:
- student to section: enrollment
- course to course (prerequisites): course_prerequisite
- student to class_session: attendance (through enrollment)
- section to classroom: section_meeting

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
- grade_audit (audit_id PK, enrollment_id FK -> enrollment, old_score, new_score, changed_by (varchar, filled from USER(), no foreign key), changed_at)

### Many-to-many relationships resolved

- section to classroom: section_meeting
- course to course (prerequisites): course_prerequisite
- student to section: enrollment
- enrollment to class_session: attendance

### Design decisions

- grade_audit.changed_by stores the database user (the value of USER()) as text, with no foreign key, so audit history is kept even if an account is changed or removed.
- Calculated values (seats taken, invoice balance, attendance rate) are not stored. They are computed by queries, so they can never disagree with the real rows.
- BR-16 is enforced by composite foreign keys in attendance, so a mark can only link an enrollment and a class session of the same section.
- user_account has two nullable unique foreign keys. A CHECK makes the role match which key is set: a student account has only student_id, a teacher account has only teacher_id, and administrator, registrar and finance accounts have neither.
- Re-enrolling after a drop reuses the same enrollment row. The pair (student_id, section_id) is unique (BR-02), so the enrollment procedure sets status back to 'active' and updates enrolled_on, instead of inserting a second row. Attendance and audit rows that point to the enrollment stay valid. final_score must be empty for a dropped enrollment.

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

Notation: σ = selection, π = projection, ⋈(condition) = join on an explicit condition, − = difference, ÷ = division, γ = grouping with aggregate. Each relation is given an alias (s, d, e and so on) so that columns with the same name in different tables, such as name, status, enrolled_on, department_id and capacity, are never joined by accident.

**RA-1. Students of the department with code 'CS'**
π s.student_no, s.name (σ d.code = 'CS' (student s ⋈(s.department_id = d.department_id) department d))

**RA-2. Courses of 4 or more credits with their department**
π c.course_code, c.title, c.credits, d.name (σ c.credits >= 4 (course c ⋈(c.department_id = d.department_id) department d))

**RA-3. Students who passed a course (score 60 or more)**
π s.student_no, c.course_code
(σ e.final_score >= 60
(student s ⋈(s.student_id = e.student_id) enrollment e
 ⋈(e.section_id = sec.section_id) section sec
 ⋈(sec.course_id = c.course_id) course c))

**RA-4. Timetable of one student in one semester**
π c.course_code, c.title, m.weekday, m.start_period, m.end_period, r.building, r.room_no
(σ s.student_no = 'S0001' ∧ sem.name = 'Fall 2026' ∧ e.status = 'active'
(student s ⋈(s.student_id = e.student_id) enrollment e
 ⋈(e.section_id = sec.section_id) section sec
 ⋈(sec.course_id = c.course_id) course c
 ⋈(sec.semester_id = sem.semester_id) semester sem
 ⋈(sec.section_id = m.section_id) section_meeting m
 ⋈(m.classroom_id = r.classroom_id) classroom r))

**RA-5. Seats taken in each section**
γ e.section_id; COUNT(e.enrollment_id) → seats_taken (σ e.status = 'active' (enrollment e))

**RA-6. Students with no enrollment in a given semester**
π s.student_id (student s) − π e.student_id (σ sem.name = 'Fall 2026' (enrollment e ⋈(e.section_id = sec.section_id) section sec ⋈(sec.semester_id = sem.semester_id) semester sem))

**RA-7. Invoices not fully paid**
PAID = γ p.invoice_id; SUM(p.amount) → paid (payment p)
π i.invoice_id, i.student_id, i.amount, x.paid (σ i.amount > x.paid (invoice i ⋈(i.invoice_id = x.invoice_id) PAID x))
Invoices with no payment at all need a left outer join, because they have no row in PAID.

**RA-8. Students who passed every prerequisite of course 'DB301'**
PASSED = π e.student_id, sec.course_id (σ e.final_score >= 60 (enrollment e ⋈(e.section_id = sec.section_id) section sec))
PREREQ = π p.required_course_id → course_id (course_prerequisite p ⋈(p.course_id = c.course_id) (σ c.course_code = 'DB301' (course c)))
Result = PASSED ÷ PREREQ
This is the expression behind BR-05.
Note on an empty prerequisite set: if the course has no prerequisites, PREREQ is empty. Division by an empty relation returns every student who appears in PASSED, so a student who has never passed any course would be missed, although a course with no prerequisites should accept every student. In SQL this is written with NOT EXISTS (there is no prerequisite that the student has not passed), which returns every student when there are no prerequisites.

Each expression is written later as an SQL query on the same tables, so the group can show that the algebra and the SQL answer the same question.

## Data dictionary

Types are logical. Esa sets the exact lengths and character set in the physical design. PK = primary key, FK = foreign key, UK = unique, NN = not null.

### department
| Column | Type | Key | Meaning |
|---|---|---|---|
| department_id | int | PK | Surrogate identifier |
| code | varchar | UK, NN | Short department code |
| name | varchar | NN | Department name |

### student
| Column | Type | Key | Meaning |
|---|---|---|---|
| student_id | int | PK | Surrogate identifier |
| student_no | varchar | UK, NN | Student number used by the university |
| name | varchar | NN | Full name |
| gender | char | | Gender code |
| email | varchar | UK, NN | Email address |
| enrolled_on | date | NN | Date the student joined |
| status | varchar | NN | active or inactive (BR-19) |
| department_id | int | FK, NN | Department of the student |

### teacher
| Column | Type | Key | Meaning |
|---|---|---|---|
| teacher_id | int | PK | Surrogate identifier |
| staff_no | varchar | UK, NN | Staff number |
| name | varchar | NN | Full name |
| email | varchar | UK, NN | Email address |
| title | varchar | | Academic title |
| status | varchar | NN | active or inactive |
| department_id | int | FK, NN | Department of the teacher |

### course
| Column | Type | Key | Meaning |
|---|---|---|---|
| course_id | int | PK | Surrogate identifier |
| course_code | varchar | UK, NN | Course code |
| title | varchar | NN | Course title |
| credits | tinyint | NN | Credit value, greater than 0 |
| department_id | int | FK, NN | Offering department |

### course_prerequisite
| Column | Type | Key | Meaning |
|---|---|---|---|
| course_id | int | PK, FK | The course that has a prerequisite |
| required_course_id | int | PK, FK | The course that must be passed first |

### semester
| Column | Type | Key | Meaning |
|---|---|---|---|
| semester_id | int | PK | Surrogate identifier |
| name | varchar | UK, NN | Semester name, for example Fall 2026 |
| start_date | date | NN | First day |
| end_date | date | NN | Last day, after start_date |
| reg_start | date | NN | Registration opens (BR-12) |
| reg_end | date | NN | Registration closes |

### classroom
| Column | Type | Key | Meaning |
|---|---|---|---|
| classroom_id | int | PK | Surrogate identifier |
| building | varchar | NN, UK with room_no | Building name |
| room_no | varchar | NN, UK with building | Room number |
| capacity | smallint | NN | Number of seats, greater than 0 (BR-04) |

### section
| Column | Type | Key | Meaning |
|---|---|---|---|
| section_id | int | PK | Surrogate identifier |
| course_id | int | FK, NN | Course taught |
| semester_id | int | FK, NN | Semester |
| section_no | tinyint | NN | Section number; UK with course and semester |
| teacher_id | int | FK, NN | Responsible teacher |
| capacity | smallint | NN | Seat limit (BR-03, BR-04) |

### section_meeting
| Column | Type | Key | Meaning |
|---|---|---|---|
| meeting_id | int | PK | Surrogate identifier |
| section_id | int | FK, NN | Section that meets |
| classroom_id | int | FK, NN | Room used (BR-08) |
| weekday | tinyint | NN | 1 to 7 |
| start_period | tinyint | NN | First teaching period |
| end_period | tinyint | NN | Last teaching period, not before start_period |

### enrollment
| Column | Type | Key | Meaning |
|---|---|---|---|
| enrollment_id | int | PK | Surrogate identifier |
| student_id | int | FK, NN | Student |
| section_id | int | FK, NN | Section; UK with student_id (BR-02) |
| enrolled_on | date | NN | Date of enrollment |
| status | varchar | NN | active or dropped |
| final_score | decimal | | Empty or 0 to 100 (BR-13) |

### class_session
| Column | Type | Key | Meaning |
|---|---|---|---|
| session_id | int | PK | Surrogate identifier |
| section_id | int | FK, NN | Section |
| session_date | date | NN | Date of the class |
| topic | varchar | | Topic taught |

### attendance
| Column | Type | Key | Meaning |
|---|---|---|---|
| enrollment_id | int | PK, FK | Enrollment marked |
| session_id | int | PK, FK | Class session |
| section_id | int | FK, NN | Repeated on purpose to enforce BR-16 |
| mark | varchar | NN | present, absent, late or excused (BR-15) |

### invoice
| Column | Type | Key | Meaning |
|---|---|---|---|
| invoice_id | int | PK | Surrogate identifier |
| student_id | int | FK, NN | Student billed |
| semester_id | int | FK, NN | Semester billed; UK with student_id (FR-11) |
| amount | decimal | NN | Amount in CNY, greater than 0 (BR-17) |
| issue_date | date | NN | Date issued |
| due_date | date | NN | Payment due date (BR-11) |

### payment
| Column | Type | Key | Meaning |
|---|---|---|---|
| payment_id | int | PK | Surrogate identifier |
| invoice_id | int | FK, NN | Invoice paid |
| amount | decimal | NN | Amount paid, greater than 0 (BR-17, BR-18) |
| paid_at | datetime | NN | Time of payment |
| method | varchar | NN | Payment method |
| reference | varchar | | Receipt or transaction reference |

### user_account
| Column | Type | Key | Meaning |
|---|---|---|---|
| account_id | int | PK | Surrogate identifier |
| login_name | varchar | UK, NN | Login name (BR-01) |
| password_hash | varchar | NN | Salted hash, never a plain password |
| role | varchar | NN | administrator, registrar, teacher, student or finance |
| status | varchar | NN | active or inactive |
| student_id | int | FK, UK | Set for student accounts only |
| teacher_id | int | FK, UK | Set for teacher accounts only |
Constraint:

```sql
CHECK (
  (role = 'student' AND student_id IS NOT NULL AND teacher_id IS NULL)
  OR (role = 'teacher' AND teacher_id IS NOT NULL AND student_id IS NULL)
  OR (role IN ('administrator','registrar','finance') AND student_id IS NULL AND teacher_id IS NULL)
)
```

### grade_audit
| Column | Type | Key | Meaning |
|---|---|---|---|
| audit_id | int | PK | Surrogate identifier |
| enrollment_id | int | FK, NN | Enrollment whose score changed |
| old_score | decimal | | Score before the change |
| new_score | decimal | | Score after the change |
| changed_by | varchar | NN | Database user that made the change, stored from USER() (BR-14). No foreign key, so the history survives account changes |
| changed_at | datetime | NN | Time of the change |

## Requirements traceability

| Requirement | Entities and relationships |
|---|---|
| FR-01 | student, department |
| FR-02 | teacher, department |
| FR-03 | department, course, course_prerequisite |
| FR-04 | semester |
| FR-05 | section, course, semester, teacher |
| FR-06 | enrollment, student, section |
| FR-07 | class_session, attendance, enrollment |
| FR-08 | enrollment (final_score), grade_audit |
| FR-09 | classroom, section_meeting |
| FR-10 | section_meeting, section, enrollment, classroom (queries) |
| FR-11 | invoice, student, semester |
| FR-12 | payment, invoice |
| FR-13 | user_account |
| FR-14 | existing entities (queries and views) |