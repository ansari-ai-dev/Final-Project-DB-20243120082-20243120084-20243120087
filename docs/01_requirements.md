# Requirements and System Definition

Smart Campus Management System. Database Design and Domestic Database Systems (YN3012140107), Fall 2026.
Owner: Ansari Mohammad Esa (20243120082). Version 1.0, 5 December 2026.

## 1. Problem statement

A university keeps student records, course registration, attendance, grades, timetables and tuition payments. When these are kept in separate files or systems, the same student appears with different details, classes are filled past their seats, rooms and teachers are booked twice, and staff cannot easily tell who owes fees. We will build one relational database that stores this data once and enforces the campus rules itself.

## 2. Objectives

1. Keep one consistent record for each student, teacher, course and classroom.
2. Allow course registration that never exceeds capacity, even when students register at the same moment.
3. Record attendance and grades, with a history of every grade change.
4. Build timetables without room, teacher or student clashes.
5. Record tuition invoices and payments so that balances are always correct.
6. Give each type of user access only to the data their work needs.
7. Recover the data after a mistake or failure.

## 3. Scope

**In scope:** student and teacher records; departments; courses and prerequisites; semesters and course sections; classrooms and weekly timetable; enrollment; attendance; grades; tuition invoices and payments; user accounts and roles.

**Out of scope:** admissions, hostel, library, transport, payroll, online payment gateways, biometric devices, messaging, and uploading course material.

## 4. How the requirements were gathered

The requirements come from the course project brief, the five functional areas of our chosen topic, and our own experience of university processes as students. No staff interviews were carried out. Values marked "assumption" in section 10 are our own choices.

## 5. Users

| Role | Main work | May change | May only read |
|---|---|---|---|
| Administrator | Manage the system and accounts | Accounts, roles, departments | All data |
| Registrar | Manage academic records | Students, teachers, courses, semesters, sections, timetable, enrollment | Attendance, grades |
| Teacher | Run own classes | Attendance and grades of own sections | Own timetable, students in own sections |
| Student | Study and register | Own enrollment (through the enrollment procedure) | Own profile, timetable, attendance, grades, invoices |
| Finance officer | Manage tuition | Invoices, payments | Student name, number and department |

## 6. Functional requirements

| ID | The system shall | Area |
|---|---|---|
| FR-01 | add, update, search and deactivate student records | Records |
| FR-02 | add, update, search and deactivate teacher records | Records |
| FR-03 | maintain departments, courses and course prerequisites | Records |
| FR-04 | maintain semesters and their registration periods | Registration |
| FR-05 | open course sections with a teacher and a seat capacity | Registration |
| FR-06 | enroll a student in a section and allow the student to drop it | Registration |
| FR-07 | record each class session and each student's attendance | Attendance |
| FR-08 | record final scores and keep a history of changes | Grades |
| FR-09 | maintain classrooms and weekly class meetings | Timetable |
| FR-10 | show the timetable of a student, teacher or room | Timetable |
| FR-11 | issue one tuition invoice per student per semester | Tuition |
| FR-12 | record full or part payments and show the outstanding balance | Tuition |
| FR-13 | manage user accounts linked to a role | Security |
| FR-14 | report enrollment per section, attendance rate, results per course and unpaid invoices | Reports |

## 7. Business rules

Each rule must have a test that shows it is enforced. "Planned enforcement" may be refined during design.

| ID | Rule | Planned enforcement | Phase |
|---|---|---|---|
| BR-01 | Student numbers, staff numbers, course codes and account names are unique. | UNIQUE | 3 |
| BR-02 | A student has at most one enrollment record for a section. | UNIQUE | 3 |
| BR-03 | Active enrollments never exceed the section capacity. | Procedure with row lock | 4, 5 |
| BR-04 | A section capacity never exceeds the capacity of any room it meets in. | Trigger or procedure | 4 |
| BR-05 | A student may enroll only after passing every prerequisite of the course. | Procedure | 4 |
| BR-06 | A student cannot take two sections with overlapping meeting times in one semester. | Procedure | 4 |
| BR-07 | A student cannot take two sections of the same course in one semester. | Procedure | 4 |
| BR-08 | A room cannot hold two meetings at overlapping times in one semester. | Trigger or procedure | 4 |
| BR-09 | A teacher cannot teach two meetings at overlapping times in one semester. | Trigger or procedure | 4 |
| BR-10 | A student's active credits in one semester do not exceed 25. | Procedure | 4 |
| BR-11 | A student with an overdue unpaid invoice cannot enroll. | Procedure | 4 |
| BR-12 | Enrollment and dropping happen only inside the registration period. | Procedure | 4 |
| BR-13 | A score is empty or between 0 and 100; 60 or more is a pass. | CHECK; pass mark used in queries | 3, 4 |
| BR-14 | Every change of a score records the old value, new value, user and time. | Trigger | 4 |
| BR-15 | There is one attendance mark per enrollment per class session: present, absent, late or excused. | UNIQUE and CHECK | 3 |
| BR-16 | Attendance can be marked only for a student enrolled in that session's section. | Trigger or composite foreign key | 3, 4 |
| BR-17 | Invoice and payment amounts are greater than zero. | CHECK | 3 |
| BR-18 | Total payments for an invoice never exceed its amount. | Procedure in a transaction | 4, 5 |
| BR-19 | Records with academic or payment history are deactivated, not deleted. | Foreign keys with RESTRICT; privileges | 3, 6 |
| BR-20 | Teachers change data only for their own sections; students see only their own data. | Views, procedures and privileges | 6 |

## 8. Data requirements and expected volume

All data is invented. No real person's details are used.

| Data | Rows | Basis |
|---|---|---|
| Departments | 5 | CS, SE, AI, MA, BA |
| Teachers | 60 | 2 inactive |
| Students | 1,000 | 25 inactive; three cohorts starting in different semesters |
| Courses | 40 | 30 prerequisite links |
| Classrooms | 40 | |
| Semesters | 4 | two past with results, one current (Fall 2026), one open for registration (Spring 2027) |
| Sections | 399 | about 100 per semester |
| Section meetings | 668 | weekly timetable slots |
| Enrollments | 14,224 | 14,095 active, 129 dropped |
| Class sessions | 6,384 | |
| Attendance marks | 192,925 | one per enrolled student per past session |
| Invoices | 2,575 | one per student per semester of study |
| Payments | 3,050 | partial and full payments |
| User accounts | 1,065 | admin, registrar, finance, teachers, students |
| Grade audit rows | 398 | registrar score corrections |

This is far above the 50-record minimum, so that index comparisons show a measurable difference.

## 9. Other requirements

- **Integrity:** primary keys, foreign keys and constraints in the database, not only in the application.
- **Transactions:** enrollment and payment either complete fully or leave no change.
- **Concurrency:** two requests for the last seat result in exactly one enrollment.
- **Security:** least privilege; application passwords stored only as salted hashes; parameterized queries.
- **Recovery:** full backup plus point-in-time recovery from the binary log.
- **Performance target:** common lookups (a student's timetable, attendance and balance) answer in under 0.5 seconds on the planned data.
- **Platform:** MySQL 8.0 (InnoDB, utf8mb4), Python 3.11.

## 10. Assumptions

1. Scores run from 0 to 100 and the pass mark is 60.
2. The maximum load is 25 credits per semester.
3. Money is in Chinese yuan (CNY), stored as exact decimals.
4. Class times are a weekday plus a start and end teaching period, the same every week of the semester.
5. Each section has one responsible teacher.
6. Each student and teacher belongs to one department.
7. A student with attendance below 75% is flagged in reports; nothing is blocked automatically.
8. One database serves one campus.

## 11. System definition

### 11.1 System boundary

```mermaid
flowchart LR
  ADM[Administrator] --> SYS
  REG[Registrar] --> SYS
  TEA[Teacher] --> SYS
  STU[Student] --> SYS
  FIN[Finance officer] --> SYS
  SYS[(Smart Campus database)]
```

Users reach the database through the demo application or, for staff and testing, through MySQL Workbench. Nothing is exchanged with external systems.

### 11.2 User views and data used

C = create, R = read, U = update. "own" means limited to the user's own records or sections.

| Data | Administrator | Registrar | Teacher | Student | Finance |
|---|---|---|---|---|---|
| Accounts | CRU | - | - | - | - |
| Departments | CRU | R | R | R | R |
| Students | R | CRU | R own | R own | R (limited) |
| Teachers | R | CRU | R own | R (name) | - |
| Courses, sections, timetable | R | CRU | R | R | - |
| Enrollment | R | CRU | R own | CRU own | - |
| Attendance | R | R | CRU own | R own | - |
| Grades | R | R | CRU own | R own | - |
| Invoices, payments | R | - | - | R own | CRU |

## 12. Draft entity list (input to Phase 2)

A starting point, not the final design. Phase 2 owns names, attributes, keys, relationships and normalization.

| Entity | Main attributes | Relationships | Requirements |
|---|---|---|---|
| department | code, name | has students, teachers, courses | FR-03 |
| student | student number, name, gender, email, enrollment date, status | belongs to a department | FR-01 |
| teacher | staff number, name, email, title, status | belongs to a department | FR-02 |
| course | course code, title, credits | belongs to a department | FR-03 |
| course_prerequisite | course, required course | course to course, many-to-many | FR-03 |
| semester | name, start and end date, registration start and end | has sections and invoices | FR-04 |
| classroom | building, room number, capacity | hosts meetings | FR-09 |
| section | section number, capacity | one course, one semester, one teacher | FR-05 |
| section_meeting | weekday, start period, end period | one section, one classroom | FR-09, FR-10 |
| enrollment | enrollment date, status, final score | student to section, many-to-many | FR-06, FR-08 |
| class_session | session date, topic | belongs to a section | FR-07 |
| attendance | mark | one enrollment, one class session | FR-07 |
| invoice | amount, issue date, due date | one student, one semester | FR-11 |
| payment | amount, paid time, method, reference | belongs to an invoice | FR-12 |
| user_account | login name, password hash, role, status | belongs to a student or teacher, or to neither (staff) | FR-13 |
| grade_audit | old score, new score, changed by, changed at | belongs to an enrollment | FR-08 |

FR-14 (reports) uses these entities and needs none of its own.

### Questions for Phase 2

1. Do not store values that can be calculated (seats taken, balance, attendance rate) unless the choice is justified.
2. Decide how to guarantee that an attendance mark's enrollment and class session belong to the same section (BR-16).
3. Decide how user_account links to a student or a teacher without allowing both.
4. Check whether any attribute of classroom or section_meeting breaks BCNF.
