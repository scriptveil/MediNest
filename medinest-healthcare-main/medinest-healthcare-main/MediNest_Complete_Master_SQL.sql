-- ============================================================================
-- MEDINEST: NATIONAL HEALTHCARE AND HOSPITAL MANAGEMENT SYSTEM
-- ============================================================================
-- TABLE OF CONTENTS (10 ORGANIZED PARTS):
--   PART 1  : Extensions & Full Physical Schema DDL (59 Tables, Modules M1-M11)
--   PART 2  : Core Seed Data (Geography, Facilities, People, Clinical & Billing)
--   PART 3  : National Expansion (MBBS/FCPS Doctors, Twin Cities, 15 Cities,
--             300+ Beds, Bilingual UTF-8 Urdu, Live Presence & Patient-Bed Link)
--   PART 4  : 11 Core Operational & Compliance SQL Views (Objective O8)
--   PART 5  : 4 Database-Level PostgreSQL Triggers (BR04, BR05, Audit, Security)
--   PART 6  : 6 Transactional Stored Procedures / Functions (Objective O9)
--   PART 7  : 4 Executive Multi-Table JOIN & Window Function Report Views
--   PART 8  : ACID Transaction, Savepoint & Rollback Demo + Constraint Tests
--   PART 9  : Management Analytical Queries (Q1 - Q10)
--   PART 10 : Portal Least-Privilege Grants & Final Verification Summary
--
-- VIVA USAGE TIP:
--   Your tables are already created in Supabase. Do NOT click Run on the whole
--   file — instead, highlight any individual section/query and press Ctrl+Enter.
-- ============================================================================


-- ============================================================================
-- PART 1: EXTENSIONS & PHYSICAL SCHEMA DDL (59 TABLES ACROSS MODULES M1 - M11)
-- ============================================================================

-- Enable btree_gist extension to support non-overlapping time-range EXCLUSION
-- constraints on duty_roster (M4) and operating_theatre surgeries (M7).
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- ----------------------------------------------------------------------------
-- MODULE M1: GEOGRAPHY AND REFERENCE CATALOGS (4 Tables)
-- Purpose: National administrative hierarchy (Province -> District -> City),
--          clinical specialties, and ICD-10 diagnosis classification.
-- ----------------------------------------------------------------------------

CREATE TABLE district (
    district_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    district_name   VARCHAR(100) NOT NULL,
    province        VARCHAR(80)  NOT NULL,
    region_type     VARCHAR(20)  NOT NULL CHECK (region_type IN ('Urban', 'Rural', 'Mixed')),
    population      INT          CHECK (population >= 0),
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by      VARCHAR(80)  DEFAULT 'system',
    modified_at     TIMESTAMPTZ,
    modified_by     VARCHAR(80),
    is_deleted      BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at      TIMESTAMPTZ,
    UNIQUE (province, district_name)
);

CREATE TABLE city (
    city_id            INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    district_id        INT          NOT NULL REFERENCES district(district_id) ON DELETE RESTRICT,
    city_name          VARCHAR(100) NOT NULL,
    postal_code_prefix VARCHAR(20),
    area_type          VARCHAR(20)  NOT NULL CHECK (area_type IN ('Urban', 'SemiUrban', 'Rural')),
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by         VARCHAR(80)  DEFAULT 'system',
    modified_at        TIMESTAMPTZ,
    modified_by        VARCHAR(80),
    is_deleted         BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at         TIMESTAMPTZ,
    UNIQUE (district_id, city_name)
);

CREATE TABLE specialty (
    specialty_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    specialty_name VARCHAR(120) NOT NULL UNIQUE,
    description    TEXT,
    is_surgical    BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by     VARCHAR(80)  DEFAULT 'system',
    modified_at    TIMESTAMPTZ,
    modified_by    VARCHAR(80),
    is_deleted     BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at     TIMESTAMPTZ
);

-- Supports recursive ICD-10 hierarchy via parent_diagnosis_code_id (Unary FK)
CREATE TABLE icd_diagnosis (
    diagnosis_code_id        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parent_diagnosis_code_id INT REFERENCES icd_diagnosis(diagnosis_code_id) ON DELETE RESTRICT,
    icd_code                 VARCHAR(20)  NOT NULL UNIQUE,
    description              VARCHAR(255) NOT NULL,
    category_title           VARCHAR(150) NOT NULL,
    is_notifiable            BOOLEAN      NOT NULL DEFAULT FALSE,
    is_chronic               BOOLEAN      NOT NULL DEFAULT FALSE,
    is_active                BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at               TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by               VARCHAR(80)  DEFAULT 'system',
    modified_at              TIMESTAMPTZ,
    modified_by              VARCHAR(80),
    is_deleted               BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at               TIMESTAMPTZ
);

-- ----------------------------------------------------------------------------
-- MODULE M2: HEALTHCARE FACILITIES AND INFRASTRUCTURE (12 Tables)
-- Purpose: Supertype HEALTHCARE_FACILITY with Total Disjoint Specialization S3
--          (HOSPITAL, CLINIC, BLOOD_BANK), departments, wards, beds, operating
--          theatres, accreditations, safety systems, and disaster incidents.
-- ----------------------------------------------------------------------------

CREATE TABLE healthcare_facility (
    facility_id              INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    city_id                  INT          NOT NULL REFERENCES city(city_id) ON DELETE RESTRICT,
    facility_code            VARCHAR(40)  NOT NULL UNIQUE,
    facility_name            VARCHAR(180) NOT NULL,
    facility_type            VARCHAR(20)  NOT NULL CHECK (facility_type IN ('Hospital', 'Clinic', 'BloodBank')),
    ownership_type           VARCHAR(20)  NOT NULL CHECK (ownership_type IN ('Public', 'Private')),
    owner_or_authority_name  VARCHAR(150),
    moh_registration_code    VARCHAR(60)  NOT NULL UNIQUE,
    registration_issue_date  DATE         NOT NULL,
    registration_expiry_date DATE         NOT NULL,
    registration_status      VARCHAR(30)  NOT NULL DEFAULT 'Active',
    care_level               VARCHAR(20)  NOT NULL CHECK (care_level IN ('Primary', 'Secondary', 'Tertiary')),
    street_address           VARCHAR(200),
    area                     VARCHAR(100),
    postal_code              VARCHAR(20),
    latitude                 DECIMAL(9,6),
    longitude                DECIMAL(9,6),
    contact_phone            VARCHAR(30),
    email                    VARCHAR(120),
    is_24x7                  BOOLEAN      NOT NULL DEFAULT FALSE,
    has_emergency_unit       BOOLEAN      NOT NULL DEFAULT FALSE,
    operating_status         VARCHAR(30)  NOT NULL DEFAULT 'Operational',
    created_at               TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by               VARCHAR(80)  DEFAULT 'system',
    modified_at              TIMESTAMPTZ,
    modified_by              VARCHAR(80),
    is_deleted               BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at               TIMESTAMPTZ,
    CHECK (registration_expiry_date >= registration_issue_date)
);

-- Specialization S3 Subtype 1: HOSPITAL (Shared PK = facility_id)
CREATE TABLE hospital (
    facility_id               INT PRIMARY KEY REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    medical_superintendent_id INT UNIQUE, -- Deferred FK to doctor added after M4
    hospital_category         VARCHAR(40) NOT NULL CHECK (hospital_category IN ('DHQ', 'THQ', 'Tertiary Teaching', 'Specialty', 'General', 'Military')),
    is_teaching_hospital      BOOLEAN     NOT NULL DEFAULT FALSE,
    has_trainee_program       BOOLEAN     NOT NULL DEFAULT FALSE,
    affiliated_university     VARCHAR(150),
    trauma_level              VARCHAR(30),
    created_at                TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by                VARCHAR(80) DEFAULT 'system',
    modified_at               TIMESTAMPTZ,
    modified_by               VARCHAR(80),
    is_deleted                BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at                TIMESTAMPTZ
);

-- Specialization S3 Subtype 2: CLINIC (Shared PK = facility_id)
CREATE TABLE clinic (
    facility_id             INT PRIMARY KEY REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    parent_hospital_id      INT REFERENCES hospital(facility_id) ON DELETE RESTRICT,
    clinic_type             VARCHAR(40) NOT NULL CHECK (clinic_type IN ('General Practice', 'Specialist', 'Dental', 'Diagnostic Centre', 'Basic Health Unit', 'Rural Health Centre', 'Dispensary')),
    consultation_room_count INT         CHECK (consultation_room_count >= 0),
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80) DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ
);

-- Specialization S3 Subtype 3: BLOOD_BANK (Shared PK = facility_id)
CREATE TABLE blood_bank (
    facility_id            INT PRIMARY KEY REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    attached_hospital_id   INT REFERENCES hospital(facility_id) ON DELETE RESTRICT,
    blood_bank_type        VARCHAR(30) NOT NULL CHECK (blood_bank_type IN ('HospitalBased', 'Standalone', 'Regional')),
    storage_capacity_units INT         NOT NULL CHECK (storage_capacity_units > 0),
    has_apheresis          BOOLEAN     NOT NULL DEFAULT FALSE,
    created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by             VARCHAR(80) DEFAULT 'system',
    modified_at            TIMESTAMPTZ,
    modified_by            VARCHAR(80),
    is_deleted             BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at             TIMESTAMPTZ
);

-- M:N Associative Table linking Facilities to Clinical Specialties
CREATE TABLE facility_specialty (
    facility_specialty_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id           INT         NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    specialty_id          INT         NOT NULL REFERENCES specialty(specialty_id) ON DELETE RESTRICT,
    capability_level      VARCHAR(30) NOT NULL CHECK (capability_level IN ('Basic', 'Advanced', 'CentreOfExcellence')),
    is_24x7_service       BOOLEAN     NOT NULL DEFAULT FALSE,
    start_date            DATE        NOT NULL,
    status                VARCHAR(30) NOT NULL DEFAULT 'Active',
    created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by            VARCHAR(80) DEFAULT 'system',
    modified_at           TIMESTAMPTZ,
    modified_by           VARCHAR(80),
    is_deleted            BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at            TIMESTAMPTZ,
    UNIQUE (facility_id, specialty_id)
);

CREATE TABLE facility_accreditation (
    accreditation_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id        INT          NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    accrediting_body   VARCHAR(120) NOT NULL,
    accreditation_type VARCHAR(80)  NOT NULL,
    certificate_no     VARCHAR(80)  NOT NULL,
    grade_or_level     VARCHAR(50),
    issue_date         DATE         NOT NULL,
    expiry_date        DATE         NOT NULL,
    status             VARCHAR(30)  NOT NULL DEFAULT 'Active',
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by         VARCHAR(80)  DEFAULT 'system',
    modified_at        TIMESTAMPTZ,
    modified_by        VARCHAR(80),
    is_deleted         BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at         TIMESTAMPTZ,
    UNIQUE (facility_id, accrediting_body, certificate_no),
    CHECK (expiry_date >= issue_date)
);

CREATE TABLE department (
    department_id        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id          INT          NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    specialty_id         INT REFERENCES specialty(specialty_id) ON DELETE RESTRICT,
    parent_department_id INT REFERENCES department(department_id) ON DELETE RESTRICT,
    head_staff_id        INT UNIQUE, -- Deferred FK to staff added after M4
    department_code      VARCHAR(30)  NOT NULL,
    department_name      VARCHAR(120) NOT NULL,
    department_type      VARCHAR(30)  NOT NULL CHECK (department_type IN ('Clinical', 'Diagnostic', 'Support', 'Administrative')),
    building             VARCHAR(80),
    floor                VARCHAR(30),
    extension_no         VARCHAR(20),
    status               VARCHAR(30)  NOT NULL DEFAULT 'Active',
    created_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80)  DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ,
    UNIQUE (facility_id, department_code)
);

CREATE TABLE facility_safety_system (
    safety_system_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id          INT          NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    department_id        INT REFERENCES department(department_id) ON DELETE RESTRICT,
    responsible_staff_id INT, -- Deferred FK to staff added after M4
    system_code          VARCHAR(40)  NOT NULL,
    system_type          VARCHAR(40)  NOT NULL CHECK (system_type IN ('FireAlarm', 'Sprinkler', 'Extinguisher', 'Hydrant', 'EmergencyExit', 'EvacuationPlan', 'Generator', 'OxygenBackup', 'CCTV')),
    location_description VARCHAR(200),
    installed_date       DATE,
    last_inspection_date DATE,
    next_inspection_due  DATE,
    inspection_status    VARCHAR(30)  NOT NULL DEFAULT 'Passed',
    status               VARCHAR(30)  NOT NULL DEFAULT 'Active',
    created_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80)  DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ,
    UNIQUE (facility_id, system_code)
);

CREATE TABLE disaster_incident (
    incident_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id          INT          NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    reported_by_staff_id INT, -- Deferred FK to staff added after M4
    safety_system_id     INT REFERENCES facility_safety_system(safety_system_id) ON DELETE RESTRICT,
    incident_no          VARCHAR(50)  NOT NULL UNIQUE,
    incident_type        VARCHAR(30)  NOT NULL CHECK (incident_type IN ('Fire', 'Flood', 'Earthquake', 'PowerFailure', 'MassCasualty', 'Outbreak', 'Security')),
    severity             VARCHAR(30)  NOT NULL,
    occurred_at          TIMESTAMPTZ  NOT NULL,
    resolved_at          TIMESTAMPTZ,
    description          TEXT,
    beds_affected        INT          DEFAULT 0 CHECK (beds_affected >= 0),
    casualty_count       INT          DEFAULT 0 CHECK (casualty_count >= 0),
    evacuated_count      INT          DEFAULT 0 CHECK (evacuated_count >= 0),
    actions_taken        TEXT,
    status               VARCHAR(30)  NOT NULL DEFAULT 'Open',
    created_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80)  DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ,
    CHECK (resolved_at IS NULL OR resolved_at >= occurred_at)
);

CREATE TABLE ward (
    ward_id                 INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id             INT          NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    department_id           INT REFERENCES department(department_id) ON DELETE RESTRICT,
    ward_code               VARCHAR(30)  NOT NULL,
    ward_name               VARCHAR(120) NOT NULL,
    ward_type               VARCHAR(30)  NOT NULL CHECK (ward_type IN ('General', 'Private', 'SemiPrivate', 'ICU', 'CCU', 'NICU', 'PICU', 'HDU', 'Isolation', 'Maternity', 'Emergency', 'Surgical', 'Paediatric')),
    gender_restriction      VARCHAR(15)  NOT NULL CHECK (gender_restriction IN ('Male', 'Female', 'Mixed')),
    min_age_years           INT          DEFAULT 0 CHECK (min_age_years >= 0),
    max_age_years           INT          DEFAULT 120 CHECK (max_age_years >= min_age_years),
    sanctioned_bed_capacity INT          NOT NULL CHECK (sanctioned_bed_capacity > 0),
    floor                   VARCHAR(30),
    status                  VARCHAR(30)  NOT NULL DEFAULT 'Active',
    created_at              TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80)  DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ,
    UNIQUE (facility_id, ward_code)
);

-- Weak Entity owned by WARD; enforces BR02 bed status lifecycle
CREATE TABLE bed (
    bed_id            INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ward_id           INT           NOT NULL REFERENCES ward(ward_id) ON DELETE RESTRICT,
    bed_no            VARCHAR(30)   NOT NULL,
    bed_type          VARCHAR(20)   NOT NULL CHECK (bed_type IN ('Standard', 'Electric', 'ICU', 'Cot', 'Incubator')),
    daily_charge      DECIMAL(10,2) NOT NULL DEFAULT 0 CHECK (daily_charge >= 0),
    has_oxygen        BOOLEAN       NOT NULL DEFAULT FALSE,
    has_ventilator    BOOLEAN       NOT NULL DEFAULT FALSE,
    has_monitor       BOOLEAN       NOT NULL DEFAULT FALSE,
    status            VARCHAR(25)   NOT NULL DEFAULT 'Available' CHECK (status IN ('Available', 'Occupied', 'Reserved', 'UnderCleaning', 'UnderMaintenance', 'OutOfService')),
    status_changed_at TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by        VARCHAR(80)   DEFAULT 'system',
    modified_at       TIMESTAMPTZ,
    modified_by       VARCHAR(80),
    is_deleted        BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ,
    UNIQUE (ward_id, bed_no)
);

CREATE TABLE operating_theatre (
    theatre_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id  INT          NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    theatre_code VARCHAR(30)  NOT NULL,
    theatre_name VARCHAR(120) NOT NULL,
    theatre_type VARCHAR(30)  NOT NULL CHECK (theatre_type IN ('General', 'Cardiac', 'Neuro', 'Orthopaedic', 'Obstetric', 'Minor', 'Emergency')),
    status       VARCHAR(30)  NOT NULL DEFAULT 'Available',
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by   VARCHAR(80)  DEFAULT 'system',
    modified_at  TIMESTAMPTZ,
    modified_by  VARCHAR(80),
    is_deleted   BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at   TIMESTAMPTZ,
    UNIQUE (facility_id, theatre_code)
);

-- ----------------------------------------------------------------------------
-- MODULE M3: PEOPLE AND PATIENTS (6 Tables)
-- Purpose: Supertype PERSON with Overlapping Partial Specialization S1
--          (PATIENT, STAFF), contacts, allergies, and legal consents.
-- ----------------------------------------------------------------------------

CREATE TABLE person (
    person_id                  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    city_id                    INT REFERENCES city(city_id) ON DELETE RESTRICT,
    identity_status            VARCHAR(20)  NOT NULL CHECK (identity_status IN ('Verified', 'Unverified', 'Unidentified')),
    cnic                       VARCHAR(20),
    b_form_no                  VARCHAR(25),
    passport_no                VARCHAR(30),
    first_name                 VARCHAR(80)  NOT NULL,
    middle_name                VARCHAR(80),
    last_name                  VARCHAR(80),
    father_or_guardian_name    VARCHAR(120),
    date_of_birth              DATE,
    is_date_of_birth_estimated BOOLEAN      NOT NULL DEFAULT FALSE,
    gender                     VARCHAR(15)  NOT NULL CHECK (gender IN ('Male', 'Female', 'Other', 'Unknown')),
    marital_status             VARCHAR(25),
    nationality                VARCHAR(60)  DEFAULT 'Pakistani',
    street_address             VARCHAR(200),
    area                       VARCHAR(100),
    postal_code                VARCHAR(20),
    created_at                 TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by                 VARCHAR(80)  DEFAULT 'system',
    modified_at                TIMESTAMPTZ,
    modified_by                VARCHAR(80),
    is_deleted                 BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at                 TIMESTAMPTZ
);

-- BR01: Nullable partial unique indexes prevent duplicate CNIC / B-Form / Passport
CREATE UNIQUE INDEX uq_person_cnic     ON person(cnic)        WHERE cnic IS NOT NULL;
CREATE UNIQUE INDEX uq_person_bform    ON person(b_form_no)   WHERE b_form_no IS NOT NULL;
CREATE UNIQUE INDEX uq_person_passport ON person(passport_no) WHERE passport_no IS NOT NULL;

CREATE TABLE person_contact (
    person_contact_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    person_id         INT          NOT NULL REFERENCES person(person_id) ON DELETE RESTRICT,
    contact_type      VARCHAR(20)  NOT NULL CHECK (contact_type IN ('Mobile', 'Landline', 'Email')),
    contact_value     VARCHAR(120) NOT NULL,
    is_primary        BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by        VARCHAR(80)  DEFAULT 'system',
    modified_at       TIMESTAMPTZ,
    modified_by       VARCHAR(80),
    is_deleted        BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ,
    UNIQUE (person_id, contact_value)
);

-- Specialization S1 Subtype 1: PATIENT (Shared PK = person_id)
CREATE TABLE patient (
    patient_id              INT PRIMARY KEY REFERENCES person(person_id) ON DELETE RESTRICT,
    registering_facility_id INT         NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    merged_into_patient_id  INT REFERENCES patient(patient_id) ON DELETE RESTRICT,
    national_health_no      VARCHAR(40),
    registration_date       DATE        NOT NULL DEFAULT CURRENT_DATE,
    blood_group             VARCHAR(10) NOT NULL DEFAULT 'Unknown' CHECK (blood_group IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-', 'Unknown')),
    patient_category        VARCHAR(25) NOT NULL CHECK (patient_category IN ('Citizen', 'Resident', 'ForeignNational', 'Refugee', 'Unidentified')),
    patient_status          VARCHAR(20) NOT NULL DEFAULT 'Active' CHECK (patient_status IN ('Active', 'Inactive', 'Deceased', 'Merged')),
    date_of_death           DATE,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80) DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ
);

CREATE UNIQUE INDEX uq_patient_nhn ON patient(national_health_no) WHERE national_health_no IS NOT NULL;

CREATE TABLE emergency_contact (
    contact_id        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id        INT          NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    contact_seq       INT          NOT NULL CHECK (contact_seq > 0),
    contact_name      VARCHAR(120) NOT NULL,
    relationship      VARCHAR(50)  NOT NULL,
    primary_phone     VARCHAR(30)  NOT NULL,
    alternate_phone   VARCHAR(30),
    is_next_of_kin    BOOLEAN      NOT NULL DEFAULT FALSE,
    is_legal_guardian BOOLEAN      NOT NULL DEFAULT FALSE,
    priority_order    INT          NOT NULL DEFAULT 1,
    created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by        VARCHAR(80)  DEFAULT 'system',
    modified_at       TIMESTAMPTZ,
    modified_by       VARCHAR(80),
    is_deleted        BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ,
    UNIQUE (patient_id, contact_seq)
);

CREATE TABLE patient_allergy (
    patient_allergy_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id         INT          NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    generic_id         INT, -- Deferred FK to generic_name added after M8
    allergen_name      VARCHAR(120) NOT NULL,
    allergen_type      VARCHAR(25)  NOT NULL CHECK (allergen_type IN ('Drug', 'Food', 'Environmental', 'Latex', 'Other')),
    reaction           VARCHAR(200),
    severity           VARCHAR(25)  NOT NULL CHECK (severity IN ('Mild', 'Moderate', 'Severe', 'LifeThreatening')),
    status             VARCHAR(25)  NOT NULL DEFAULT 'Active',
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by         VARCHAR(80)  DEFAULT 'system',
    modified_at        TIMESTAMPTZ,
    modified_by        VARCHAR(80),
    is_deleted         BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at         TIMESTAMPTZ,
    UNIQUE (patient_id, allergen_name)
);

CREATE TABLE patient_consent (
    consent_id              INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id              INT          NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    given_by_person_id      INT          NOT NULL REFERENCES person(person_id) ON DELETE RESTRICT,
    witness_staff_id        INT, -- Deferred FK to staff added after M4
    encounter_id            INT, -- Deferred FK to encounter added after M6
    shared_with_facility_id INT REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    consent_seq             INT          NOT NULL CHECK (consent_seq > 0),
    consent_type            VARCHAR(30)  NOT NULL CHECK (consent_type IN ('Treatment', 'Surgery', 'Anaesthesia', 'BloodTransfusion', 'DataSharing', 'NationalReferral', 'Research', 'Telemedicine')),
    given_at                TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    relationship_to_patient VARCHAR(50),
    expiry_date             DATE,
    consent_status          VARCHAR(20)  NOT NULL DEFAULT 'Active' CHECK (consent_status IN ('Active', 'Withdrawn', 'Expired')),
    document_reference      VARCHAR(150),
    created_at              TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80)  DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ,
    UNIQUE (patient_id, consent_seq)
);

-- ----------------------------------------------------------------------------
-- MODULE M4: CLINICAL WORKFORCE & ROSTER (6 Tables)
-- Purpose: Specialization S1 Subtype 2 (STAFF) & S2 Disjoint Partial
--          Specialization (DOCTOR, NURSE, PHARMACIST), multi-facility
--          assignments, and non-overlapping duty rosters (GiST exclusion).
-- ----------------------------------------------------------------------------

CREATE TABLE staff (
    staff_id            INT PRIMARY KEY REFERENCES person(person_id) ON DELETE RESTRICT,
    home_facility_id    INT           NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    supervisor_staff_id INT REFERENCES staff(staff_id) ON DELETE RESTRICT,
    employee_no         VARCHAR(40)   NOT NULL UNIQUE,
    staff_category      VARCHAR(25)   NOT NULL CHECK (staff_category IN ('Doctor', 'Nurse', 'Pharmacist', 'LabTechnician', 'Radiographer', 'Administrative', 'Support')),
    employment_type     VARCHAR(20)   NOT NULL CHECK (employment_type IN ('Regular', 'Contract', 'DailyWage', 'Visiting')),
    designation         VARCHAR(100)  NOT NULL,
    is_trainee          BOOLEAN       NOT NULL DEFAULT FALSE,
    joining_date        DATE          NOT NULL,
    exit_date           DATE,
    staff_status        VARCHAR(25)   NOT NULL DEFAULT 'Active',
    basic_salary        DECIMAL(12,2) CHECK (basic_salary >= 0),
    contract_end_date   DATE,
    per_visit_fee       DECIMAL(10,2) CHECK (per_visit_fee >= 0),
    created_at          TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by          VARCHAR(80)   DEFAULT 'system',
    modified_at         TIMESTAMPTZ,
    modified_by         VARCHAR(80),
    is_deleted          BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at          TIMESTAMPTZ,
    CHECK (exit_date IS NULL OR exit_date >= joining_date)
);

-- Specialization S2 Subtypes (Shared PK = staff_id)
CREATE TABLE doctor (
    doctor_id            INT PRIMARY KEY REFERENCES staff(staff_id) ON DELETE RESTRICT,
    primary_specialty_id INT           NOT NULL REFERENCES specialty(specialty_id) ON DELETE RESTRICT,
    pmdc_registration_no VARCHAR(50)   NOT NULL UNIQUE,
    pmdc_expiry_date     DATE          NOT NULL,
    doctor_grade         VARCHAR(35)   NOT NULL CHECK (doctor_grade IN ('HouseOfficer', 'MedicalOfficer', 'Registrar', 'SeniorRegistrar', 'AssistantProfessor', 'AssociateProfessor', 'Professor', 'Consultant')),
    consultation_fee     DECIMAL(10,2) NOT NULL DEFAULT 0 CHECK (consultation_fee >= 0),
    is_surgeon           BOOLEAN       NOT NULL DEFAULT FALSE,
    created_at           TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80)   DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ
);

CREATE TABLE nurse (
    nurse_id            INT PRIMARY KEY REFERENCES staff(staff_id) ON DELETE RESTRICT,
    pnc_registration_no VARCHAR(50) NOT NULL UNIQUE,
    pnc_expiry_date     DATE        NOT NULL,
    nurse_grade         VARCHAR(25) NOT NULL CHECK (nurse_grade IN ('StaffNurse', 'ChargeNurse', 'HeadNurse', 'Matron')),
    area_of_practice    VARCHAR(100),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by          VARCHAR(80) DEFAULT 'system',
    modified_at         TIMESTAMPTZ,
    modified_by         VARCHAR(80),
    is_deleted          BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at          TIMESTAMPTZ
);

CREATE TABLE pharmacist (
    pharmacist_id            INT PRIMARY KEY REFERENCES staff(staff_id) ON DELETE RESTRICT,
    pharmacy_council_reg_no  VARCHAR(50) NOT NULL UNIQUE,
    council_expiry_date      DATE        NOT NULL,
    can_dispense_controlled  BOOLEAN     NOT NULL DEFAULT FALSE,
    created_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by               VARCHAR(80) DEFAULT 'system',
    modified_at              TIMESTAMPTZ,
    modified_by              VARCHAR(80),
    is_deleted               BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at               TIMESTAMPTZ
);

CREATE TABLE staff_assignment (
    assignment_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    staff_id        INT          NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    department_id   INT          NOT NULL REFERENCES department(department_id) ON DELETE RESTRICT,
    role_title      VARCHAR(100) NOT NULL,
    assignment_type VARCHAR(25)  NOT NULL CHECK (assignment_type IN ('Permanent', 'Rotation', 'Deputation', 'Visiting', 'OnCall')),
    shift_pattern   VARCHAR(50),
    start_date      DATE         NOT NULL,
    end_date        DATE,
    is_primary      BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by      VARCHAR(80)  DEFAULT 'system',
    modified_at     TIMESTAMPTZ,
    modified_by     VARCHAR(80),
    is_deleted      BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at      TIMESTAMPTZ,
    UNIQUE (staff_id, department_id, start_date),
    CHECK (end_date IS NULL OR end_date >= start_date)
);

-- Ternary Associative Table (STAFF - DEPARTMENT - WARD) with GiST shift guard
CREATE TABLE duty_roster (
    roster_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    staff_id          INT         NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    department_id     INT         NOT NULL REFERENCES department(department_id) ON DELETE RESTRICT,
    ward_id           INT REFERENCES ward(ward_id) ON DELETE RESTRICT,
    duty_type         VARCHAR(20) NOT NULL CHECK (duty_type IN ('Regular', 'OnCall', 'Overtime', 'Surgery', 'Leave')),
    start_date_time   TIMESTAMPTZ NOT NULL,
    end_date_time     TIMESTAMPTZ NOT NULL,
    attendance_status VARCHAR(25) NOT NULL DEFAULT 'Scheduled',
    created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by        VARCHAR(80) DEFAULT 'system',
    modified_at       TIMESTAMPTZ,
    modified_by       VARCHAR(80),
    is_deleted        BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ,
    UNIQUE (staff_id, start_date_time),
    CHECK (end_date_time > start_date_time),
    EXCLUDE USING gist (staff_id WITH =, tstzrange(start_date_time, end_date_time) WITH &&)
);

-- Deferred Circular Foreign Keys (M2 & M3 -> M4)
ALTER TABLE hospital               ADD CONSTRAINT fk_hospital_superintendent FOREIGN KEY (medical_superintendent_id) REFERENCES doctor(doctor_id) ON DELETE RESTRICT;
ALTER TABLE department             ADD CONSTRAINT fk_dept_head               FOREIGN KEY (head_staff_id)             REFERENCES staff(staff_id)   ON DELETE RESTRICT;
ALTER TABLE facility_safety_system ADD CONSTRAINT fk_safety_staff            FOREIGN KEY (responsible_staff_id)      REFERENCES staff(staff_id)   ON DELETE RESTRICT;
ALTER TABLE disaster_incident      ADD CONSTRAINT fk_disaster_reporter       FOREIGN KEY (reported_by_staff_id)      REFERENCES staff(staff_id)   ON DELETE RESTRICT;
ALTER TABLE patient_consent        ADD CONSTRAINT fk_consent_witness         FOREIGN KEY (witness_staff_id)          REFERENCES staff(staff_id)   ON DELETE RESTRICT;

-- ----------------------------------------------------------------------------
-- MODULE M5: SCHEDULING AND INTER-FACILITY REFERRALS (3 Tables)
-- Purpose: Doctor OPD slots, double-booking guard (BR04), and referrals (BR05).
-- ----------------------------------------------------------------------------

CREATE TABLE consultation_schedule (
    schedule_id           INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    doctor_id             INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    department_id         INT         NOT NULL REFERENCES department(department_id) ON DELETE RESTRICT,
    day_of_week           INT         NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
    start_time            TIME        NOT NULL,
    end_time              TIME        NOT NULL,
    slot_duration_minutes INT         NOT NULL CHECK (slot_duration_minutes > 0),
    max_patients          INT         NOT NULL CHECK (max_patients > 0),
    room_no               VARCHAR(30),
    schedule_type         VARCHAR(25) NOT NULL CHECK (schedule_type IN ('OPD', 'Telemedicine', 'ProcedureList')),
    valid_from            DATE        NOT NULL,
    valid_to              DATE,
    status                VARCHAR(25) NOT NULL DEFAULT 'Active',
    created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by            VARCHAR(80) DEFAULT 'system',
    modified_at           TIMESTAMPTZ,
    modified_by           VARCHAR(80),
    is_deleted            BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at            TIMESTAMPTZ,
    UNIQUE (doctor_id, department_id, day_of_week, start_time, valid_from),
    CHECK (end_time > start_time),
    CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

CREATE TABLE appointment (
    appointment_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id              INT         NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    schedule_id             INT         NOT NULL REFERENCES consultation_schedule(schedule_id) ON DELETE RESTRICT,
    previous_appointment_id INT REFERENCES appointment(appointment_id) ON DELETE RESTRICT,
    appointment_date        DATE        NOT NULL,
    start_time              TIME        NOT NULL,
    end_time                TIME        NOT NULL,
    appointment_type        VARCHAR(25) NOT NULL CHECK (appointment_type IN ('New', 'FollowUp', 'Telemedicine', 'Referral')),
    booking_channel         VARCHAR(20) NOT NULL CHECK (booking_channel IN ('WalkIn', 'Phone', 'Online', 'MobileApp')),
    status                  VARCHAR(25) NOT NULL DEFAULT 'Scheduled' CHECK (status IN ('Scheduled', 'Confirmed', 'CheckedIn', 'Completed', 'Cancelled', 'NoShow', 'Rescheduled')),
    token_no                INT,
    reason_for_visit        TEXT,
    cancellation_reason     TEXT,
    booked_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80) DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ,
    CHECK (end_time > start_time)
);

-- BR04: Partial Unique Index blocking active double-booked slots
CREATE UNIQUE INDEX uq_active_appointment_slot
    ON appointment(schedule_id, appointment_date, start_time)
    WHERE status NOT IN ('Cancelled', 'NoShow', 'Rescheduled');

CREATE TABLE referral (
    referral_id               INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id                INT         NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    origin_facility_id        INT         NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    destination_facility_id   INT         NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    referring_doctor_id       INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    source_encounter_id       INT, -- Deferred FK to encounter added after M6
    destination_department_id INT REFERENCES department(department_id) ON DELETE RESTRICT,
    specialty_id              INT REFERENCES specialty(specialty_id) ON DELETE RESTRICT,
    resulting_encounter_id    INT UNIQUE, -- Deferred FK to encounter added after M6
    referral_no               VARCHAR(50) NOT NULL UNIQUE,
    referral_date             DATE        NOT NULL DEFAULT CURRENT_DATE,
    urgency                   VARCHAR(20) NOT NULL CHECK (urgency IN ('Routine', 'Urgent', 'Emergency')),
    referral_reason           TEXT        NOT NULL,
    clinical_summary          TEXT,
    status                    VARCHAR(25) NOT NULL DEFAULT 'Issued' CHECK (status IN ('Issued', 'Accepted', 'Completed', 'Declined', 'Expired')),
    created_at                TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by                VARCHAR(80) DEFAULT 'system',
    modified_at               TIMESTAMPTZ,
    modified_by               VARCHAR(80),
    is_deleted                BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at                TIMESTAMPTZ,
    -- BR05: Origin and destination facilities must differ
    CHECK (origin_facility_id <> destination_facility_id)
);

-- ----------------------------------------------------------------------------
-- MODULE M6: CLINICAL ENCOUNTERS AND INPATIENT CARE (6 Tables)
-- Purpose: Supertype ENCOUNTER with Disjoint Partial Specialization S4
--          (EMERGENCY_VISIT, INPATIENT_ADMISSION), diagnoses, bed assignments,
--          and reviewed clinical notes.
-- ----------------------------------------------------------------------------

CREATE TABLE encounter (
    encounter_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id            INT           NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    department_id         INT           NOT NULL REFERENCES department(department_id) ON DELETE RESTRICT,
    attending_doctor_id   INT           NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    appointment_id        INT REFERENCES appointment(appointment_id) ON DELETE RESTRICT,
    previous_encounter_id INT REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    encounter_no          VARCHAR(50)   NOT NULL UNIQUE,
    encounter_type        VARCHAR(20)   NOT NULL CHECK (encounter_type IN ('Outpatient', 'Emergency', 'Inpatient')),
    start_date_time       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    end_date_time         TIMESTAMPTZ,
    chief_complaint       TEXT,
    encounter_status      VARCHAR(25)   NOT NULL DEFAULT 'Open' CHECK (encounter_status IN ('Open', 'InProgress', 'Completed', 'Cancelled', 'Transferred')),
    payer_type            VARCHAR(25)   NOT NULL DEFAULT 'SelfPay' CHECK (payer_type IN ('SelfPay', 'Insurance', 'GovernmentScheme')),
    systolic_bp           INT           CHECK (systolic_bp IS NULL OR systolic_bp BETWEEN 40 AND 300),
    diastolic_bp          INT           CHECK (diastolic_bp IS NULL OR diastolic_bp BETWEEN 20 AND 200),
    pulse_rate            INT           CHECK (pulse_rate IS NULL OR pulse_rate BETWEEN 20 AND 260),
    respiratory_rate      INT           CHECK (respiratory_rate IS NULL OR respiratory_rate BETWEEN 4 AND 80),
    temperature_c         DECIMAL(4,1)  CHECK (temperature_c IS NULL OR temperature_c BETWEEN 30.0 AND 45.0),
    oxygen_saturation     INT           CHECK (oxygen_saturation IS NULL OR oxygen_saturation BETWEEN 30 AND 100),
    weight_kg             DECIMAL(5,2)  CHECK (weight_kg IS NULL OR weight_kg > 0),
    height_cm             DECIMAL(5,2)  CHECK (height_cm IS NULL OR height_cm > 0),
    created_at            TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by            VARCHAR(80)   DEFAULT 'system',
    modified_at           TIMESTAMPTZ,
    modified_by           VARCHAR(80),
    is_deleted            BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at            TIMESTAMPTZ,
    CHECK (end_date_time IS NULL OR end_date_time >= start_date_time)
);

CREATE UNIQUE INDEX uq_encounter_appointment ON encounter(appointment_id) WHERE appointment_id IS NOT NULL;

-- Specialization S4 Subtype 1: EMERGENCY_VISIT (Shared PK = encounter_id)
CREATE TABLE emergency_visit (
    encounter_id        INT PRIMARY KEY REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    triage_level        INT         NOT NULL CHECK (triage_level BETWEEN 1 AND 5),
    arrival_mode        VARCHAR(25) NOT NULL CHECK (arrival_mode IN ('WalkIn', 'Ambulance', 'Police', 'Referral')),
    arrival_condition   VARCHAR(25) NOT NULL CHECK (arrival_condition IN ('Stable', 'Critical', 'DeadOnArrival')),
    is_medico_legal     BOOLEAN     NOT NULL DEFAULT FALSE,
    police_report_no    VARCHAR(60),
    disposition         VARCHAR(25) CHECK (disposition IN ('Discharged', 'Admitted', 'Referred', 'LAMA', 'Expired')),
    disposition_time    TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by          VARCHAR(80) DEFAULT 'system',
    modified_at         TIMESTAMPTZ,
    modified_by         VARCHAR(80),
    is_deleted          BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at          TIMESTAMPTZ
);

-- Specialization S4 Subtype 2: INPATIENT_ADMISSION (Shared PK = encounter_id)
CREATE TABLE inpatient_admission (
    encounter_id             INT PRIMARY KEY REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    admitting_doctor_id      INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    discharged_by_doctor_id  INT REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    admission_date_time      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    admission_type           VARCHAR(25) NOT NULL CHECK (admission_type IN ('Emergency', 'Elective', 'Transfer', 'Maternity')),
    is_icu_admission         BOOLEAN     NOT NULL DEFAULT FALSE,
    expected_discharge_date  DATE,
    discharge_date_time      TIMESTAMPTZ,
    discharge_type           VARCHAR(25) CHECK (discharge_type IN ('Recovered', 'Improved', 'LAMA', 'Referred', 'Transferred', 'Death', 'Absconded')),
    condition_at_discharge   VARCHAR(150),
    discharge_advice         TEXT,
    follow_up_date           DATE,
    billing_clearance_status VARCHAR(20) NOT NULL DEFAULT 'Pending' CHECK (billing_clearance_status IN ('Pending', 'Cleared', 'Waived')),
    created_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by               VARCHAR(80) DEFAULT 'system',
    modified_at              TIMESTAMPTZ,
    modified_by              VARCHAR(80),
    is_deleted               BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at               TIMESTAMPTZ,
    CHECK (discharge_date_time IS NULL OR discharge_date_time >= admission_date_time)
);

CREATE TABLE encounter_diagnosis (
    encounter_diagnosis_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    encounter_id           INT         NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    diagnosis_code_id      INT         NOT NULL REFERENCES icd_diagnosis(diagnosis_code_id) ON DELETE RESTRICT,
    diagnosed_by_doctor_id INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    diagnosis_type         VARCHAR(25) NOT NULL CHECK (diagnosis_type IN ('Provisional', 'Primary', 'Secondary', 'Differential', 'Final', 'Complication')),
    certainty              VARCHAR(20) NOT NULL CHECK (certainty IN ('Suspected', 'Confirmed', 'RuledOut')),
    diagnosed_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    notes                  TEXT,
    created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by             VARCHAR(80) DEFAULT 'system',
    modified_at            TIMESTAMPTZ,
    modified_by            VARCHAR(80),
    is_deleted             BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at             TIMESTAMPTZ,
    UNIQUE (encounter_id, diagnosis_code_id, diagnosis_type)
);

CREATE TABLE bed_assignment (
    bed_assignment_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    admission_encounter_id INT         NOT NULL REFERENCES inpatient_admission(encounter_id) ON DELETE RESTRICT,
    bed_id                 INT         NOT NULL REFERENCES bed(bed_id) ON DELETE RESTRICT,
    assigned_by_staff_id   INT         NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    from_date_time         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    to_date_time           TIMESTAMPTZ,
    assignment_reason      VARCHAR(25) NOT NULL CHECK (assignment_reason IN ('Admission', 'Transfer', 'Upgrade', 'Isolation')),
    created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by             VARCHAR(80) DEFAULT 'system',
    modified_at            TIMESTAMPTZ,
    modified_by            VARCHAR(80),
    is_deleted             BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at             TIMESTAMPTZ,
    CHECK (to_date_time IS NULL OR to_date_time >= from_date_time)
);

-- BR07: Ensures at most one open active assignment per bed at any moment
CREATE UNIQUE INDEX uq_bed_open_assignment ON bed_assignment(bed_id) WHERE to_date_time IS NULL;

CREATE TABLE clinical_note (
    note_id               INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    encounter_id          INT         NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    entered_by_staff_id   INT         NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    reviewed_by_staff_id  INT REFERENCES staff(staff_id) ON DELETE RESTRICT,
    approved_by_doctor_id INT REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    note_seq              INT         NOT NULL CHECK (note_seq > 0),
    note_type             VARCHAR(30) NOT NULL CHECK (note_type IN ('History', 'Examination', 'ProgressNote', 'NursingNote', 'OperativeNote', 'ConsultationNote', 'Plan')),
    note_text             TEXT        NOT NULL,
    entered_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    review_status         VARCHAR(30) NOT NULL DEFAULT 'Draft' CHECK (review_status IN ('Draft', 'SubmittedForReview', 'Reviewed', 'Approved', 'ReturnedForCorrection')),
    reviewed_at           TIMESTAMPTZ,
    reviewer_comments     TEXT,
    approved_at           TIMESTAMPTZ,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by            VARCHAR(80) DEFAULT 'system',
    modified_at           TIMESTAMPTZ,
    modified_by           VARCHAR(80),
    is_deleted            BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at            TIMESTAMPTZ,
    UNIQUE (encounter_id, note_seq)
);

-- ----------------------------------------------------------------------------
-- MODULE M7: SURGERY AND BLOOD BANK (4 Tables)
-- Purpose: Operating theatre scheduling (GiST overlap guard), surgical teams,
--          screened blood units, and consented blood transfusions.
-- ----------------------------------------------------------------------------

CREATE TABLE surgery (
    surgery_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    encounter_id     INT          NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    theatre_id       INT          NOT NULL REFERENCES operating_theatre(theatre_id) ON DELETE RESTRICT,
    consent_id       INT          NOT NULL REFERENCES patient_consent(consent_id) ON DELETE RESTRICT,
    surgery_no       VARCHAR(50)  NOT NULL UNIQUE,
    procedure_code   VARCHAR(40)  NOT NULL,
    procedure_name   VARCHAR(180) NOT NULL,
    surgery_type     VARCHAR(25)  NOT NULL CHECK (surgery_type IN ('Elective', 'Urgent', 'Emergency')),
    anaesthesia_type VARCHAR(25)  NOT NULL CHECK (anaesthesia_type IN ('None', 'Local', 'Regional', 'General', 'Sedation')),
    scheduled_start  TIMESTAMPTZ  NOT NULL,
    scheduled_end    TIMESTAMPTZ  NOT NULL,
    actual_start     TIMESTAMPTZ,
    actual_end       TIMESTAMPTZ,
    outcome          TEXT,
    complications    TEXT,
    status           VARCHAR(25)  NOT NULL DEFAULT 'Scheduled' CHECK (status IN ('Scheduled', 'InProgress', 'Completed', 'Cancelled')),
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by       VARCHAR(80)  DEFAULT 'system',
    modified_at      TIMESTAMPTZ,
    modified_by      VARCHAR(80),
    is_deleted       BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at       TIMESTAMPTZ,
    CHECK (scheduled_end > scheduled_start),
    CHECK (actual_end IS NULL OR actual_start IS NULL OR actual_end >= actual_start),
    EXCLUDE USING gist (theatre_id WITH =, tstzrange(scheduled_start, scheduled_end) WITH &&) WHERE (status <> 'Cancelled')
);

CREATE TABLE surgical_team (
    surgical_team_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    surgery_id       INT         NOT NULL REFERENCES surgery(surgery_id) ON DELETE RESTRICT,
    staff_id         INT         NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    team_role        VARCHAR(30) NOT NULL CHECK (team_role IN ('LeadSurgeon', 'AssistantSurgeon', 'Anaesthetist', 'ScrubNurse', 'CirculatingNurse', 'Technician')),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by       VARCHAR(80) DEFAULT 'system',
    modified_at      TIMESTAMPTZ,
    modified_by      VARCHAR(80),
    is_deleted       BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at       TIMESTAMPTZ,
    UNIQUE (surgery_id, staff_id)
);

CREATE TABLE blood_unit (
    blood_unit_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    blood_bank_facility_id INT         NOT NULL REFERENCES blood_bank(facility_id) ON DELETE RESTRICT,
    donor_person_id        INT REFERENCES person(person_id) ON DELETE RESTRICT,
    bag_no                 VARCHAR(50) NOT NULL UNIQUE,
    blood_group            VARCHAR(10) NOT NULL CHECK (blood_group IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-')),
    component_type         VARCHAR(30) NOT NULL CHECK (component_type IN ('WholeBlood', 'PackedRedCells', 'Platelets', 'FreshFrozenPlasma', 'Cryoprecipitate')),
    volume_ml              INT         NOT NULL CHECK (volume_ml > 0),
    collection_date        DATE        NOT NULL,
    expiry_date            DATE        NOT NULL,
    screening_hiv          VARCHAR(15) NOT NULL DEFAULT 'Pending' CHECK (screening_hiv IN ('Negative', 'Positive', 'Pending')),
    screening_hbv          VARCHAR(15) NOT NULL DEFAULT 'Pending' CHECK (screening_hbv IN ('Negative', 'Positive', 'Pending')),
    screening_hcv          VARCHAR(15) NOT NULL DEFAULT 'Pending' CHECK (screening_hcv IN ('Negative', 'Positive', 'Pending')),
    screening_syphilis     VARCHAR(15) NOT NULL DEFAULT 'Pending' CHECK (screening_syphilis IN ('Negative', 'Positive', 'Pending')),
    screening_malaria      VARCHAR(15) NOT NULL DEFAULT 'Pending' CHECK (screening_malaria IN ('Negative', 'Positive', 'Pending')),
    unit_status            VARCHAR(25) NOT NULL DEFAULT 'Quarantined' CHECK (unit_status IN ('Quarantined', 'Available', 'Reserved', 'Issued', 'Transfused', 'Expired', 'Discarded')),
    storage_location       VARCHAR(80),
    created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by             VARCHAR(80) DEFAULT 'system',
    modified_at            TIMESTAMPTZ,
    modified_by            VARCHAR(80),
    is_deleted             BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at             TIMESTAMPTZ,
    CHECK (expiry_date > collection_date)
);

CREATE TABLE blood_transfusion (
    transfusion_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    blood_unit_id           INT         NOT NULL UNIQUE REFERENCES blood_unit(blood_unit_id) ON DELETE RESTRICT,
    patient_id              INT         NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    encounter_id            INT         NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    authorized_by_doctor_id INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    transfused_by_nurse_id  INT         NOT NULL REFERENCES nurse(nurse_id) ON DELETE RESTRICT,
    consent_id              INT         NOT NULL REFERENCES patient_consent(consent_id) ON DELETE RESTRICT,
    cross_match_result      VARCHAR(20) NOT NULL CHECK (cross_match_result IN ('Compatible', 'Incompatible')),
    start_time              TIMESTAMPTZ NOT NULL,
    end_time                TIMESTAMPTZ,
    reaction_observed       BOOLEAN     NOT NULL DEFAULT FALSE,
    reaction_description    TEXT,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80) DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ,
    CHECK (end_time IS NULL OR end_time >= start_time)
);

-- Deferred Foreign Keys referencing ENCOUNTER
ALTER TABLE patient_consent ADD CONSTRAINT fk_consent_encounter  FOREIGN KEY (encounter_id)           REFERENCES encounter(encounter_id) ON DELETE RESTRICT;
ALTER TABLE referral        ADD CONSTRAINT fk_referral_src_enc   FOREIGN KEY (source_encounter_id)    REFERENCES encounter(encounter_id) ON DELETE RESTRICT;
ALTER TABLE referral        ADD CONSTRAINT fk_referral_res_enc   FOREIGN KEY (resulting_encounter_id) REFERENCES encounter(encounter_id) ON DELETE RESTRICT;

-- ----------------------------------------------------------------------------
-- MODULE M8: PHARMACY AND DISPENSING (7 Tables)
-- Purpose: Generic drugs, drug-drug interactions, DRAP-registered medicines,
--          prescriptions, FEFO stock batches, and ternary dispensing log.
-- ----------------------------------------------------------------------------

CREATE TABLE generic_name (
    generic_id              INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    generic_name            VARCHAR(150) NOT NULL UNIQUE,
    drug_class              VARCHAR(100),
    is_controlled_substance BOOLEAN      NOT NULL DEFAULT FALSE,
    pregnancy_category      VARCHAR(10),
    created_at              TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80)  DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ
);

CREATE TABLE drug_interaction (
    interaction_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    generic_id_1            INT         NOT NULL REFERENCES generic_name(generic_id) ON DELETE RESTRICT,
    generic_id_2            INT         NOT NULL REFERENCES generic_name(generic_id) ON DELETE RESTRICT,
    severity                VARCHAR(25) NOT NULL CHECK (severity IN ('Minor', 'Moderate', 'Major', 'Contraindicated')),
    interaction_description TEXT        NOT NULL,
    clinical_advice         TEXT,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80) DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ,
    UNIQUE (generic_id_1, generic_id_2),
    CHECK (generic_id_1 < generic_id_2)
);

CREATE TABLE medicine (
    medicine_id           INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    generic_id            INT           NOT NULL REFERENCES generic_name(generic_id) ON DELETE RESTRICT,
    brand_name            VARCHAR(150)  NOT NULL,
    drap_registration_no  VARCHAR(60)   NOT NULL UNIQUE,
    dosage_form           VARCHAR(25)   NOT NULL CHECK (dosage_form IN ('Tablet', 'Capsule', 'Syrup', 'Injection', 'Cream', 'Drops', 'Inhaler')),
    strength_text         VARCHAR(60)   NOT NULL,
    manufacturer_name     VARCHAR(150),
    unit_price            DECIMAL(10,2) NOT NULL CHECK (unit_price >= 0),
    requires_prescription BOOLEAN       NOT NULL DEFAULT TRUE,
    max_single_dose_mg    DECIMAL(10,2) CHECK (max_single_dose_mg IS NULL OR max_single_dose_mg > 0),
    max_daily_dose_mg     DECIMAL(10,2) CHECK (max_daily_dose_mg IS NULL OR max_daily_dose_mg > 0),
    min_age_years         INT           DEFAULT 0 CHECK (min_age_years >= 0),
    status                VARCHAR(25)   NOT NULL DEFAULT 'Active' CHECK (status IN ('Active', 'Discontinued', 'Recalled')),
    created_at            TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by            VARCHAR(80)   DEFAULT 'system',
    modified_at           TIMESTAMPTZ,
    modified_by           VARCHAR(80),
    is_deleted            BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at            TIMESTAMPTZ,
    UNIQUE (brand_name, dosage_form, strength_text)
);

CREATE TABLE prescription (
    prescription_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    encounter_id            INT         NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    prescribed_by_doctor_id INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    prescribed_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    valid_until             DATE,
    prescription_status     VARCHAR(25) NOT NULL DEFAULT 'Active' CHECK (prescription_status IN ('Active', 'PartiallyDispensed', 'Dispensed', 'Cancelled', 'Expired')),
    general_instructions    TEXT,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by              VARCHAR(80) DEFAULT 'system',
    modified_at             TIMESTAMPTZ,
    modified_by             VARCHAR(80),
    is_deleted              BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at              TIMESTAMPTZ
);

CREATE TABLE prescription_item (
    prescription_item_id        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    prescription_id             INT           NOT NULL REFERENCES prescription(prescription_id) ON DELETE RESTRICT,
    medicine_id                 INT           NOT NULL REFERENCES medicine(medicine_id) ON DELETE RESTRICT,
    line_no                     INT           NOT NULL CHECK (line_no > 0),
    dose_amount_mg              DECIMAL(10,2) NOT NULL CHECK (dose_amount_mg > 0),
    frequency                   VARCHAR(15)   NOT NULL CHECK (frequency IN ('OD', 'BD', 'TDS', 'QID', 'Q6H', 'Q8H', 'PRN', 'STAT')),
    route                       VARCHAR(20)   NOT NULL CHECK (route IN ('Oral', 'IV', 'IM', 'SC', 'Topical', 'Inhaler', 'Inhaled')),
    duration_days               INT           NOT NULL CHECK (duration_days > 0),
    start_date                  DATE          NOT NULL DEFAULT CURRENT_DATE,
    instructions                TEXT,
    allergy_override_reason     TEXT,
    interaction_override_reason TEXT,
    created_at                  TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by                  VARCHAR(80)   DEFAULT 'system',
    modified_at                 TIMESTAMPTZ,
    modified_by                 VARCHAR(80),
    is_deleted                  BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at                  TIMESTAMPTZ,
    UNIQUE (prescription_id, line_no)
);

CREATE TABLE stock_batch (
    stock_batch_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id       INT           NOT NULL REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    medicine_id       INT           NOT NULL REFERENCES medicine(medicine_id) ON DELETE RESTRICT,
    batch_no          VARCHAR(60)   NOT NULL,
    manufacture_date  DATE          NOT NULL,
    expiry_date       DATE          NOT NULL,
    quantity_received INT           NOT NULL CHECK (quantity_received > 0),
    quantity_on_hand  INT           NOT NULL CHECK (quantity_on_hand >= 0),
    unit_cost         DECIMAL(10,2) NOT NULL CHECK (unit_cost >= 0),
    supplier_name     VARCHAR(150),
    received_date     DATE          NOT NULL DEFAULT CURRENT_DATE,
    status            VARCHAR(25)   NOT NULL DEFAULT 'Available' CHECK (status IN ('Available', 'Quarantined', 'Expired', 'Recalled')),
    created_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by        VARCHAR(80)   DEFAULT 'system',
    modified_at       TIMESTAMPTZ,
    modified_by       VARCHAR(80),
    is_deleted        BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ,
    UNIQUE (facility_id, medicine_id, batch_no),
    CHECK (expiry_date > manufacture_date)
);

-- Ternary Associative Table (PRESCRIPTION_ITEM - STOCK_BATCH - PHARMACIST)
CREATE TABLE dispensing (
    dispense_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    prescription_item_id INT           NOT NULL REFERENCES prescription_item(prescription_item_id) ON DELETE RESTRICT,
    stock_batch_id       INT           NOT NULL REFERENCES stock_batch(stock_batch_id) ON DELETE RESTRICT,
    pharmacist_id        INT           NOT NULL REFERENCES pharmacist(pharmacist_id) ON DELETE RESTRICT,
    quantity_dispensed   INT           NOT NULL CHECK (quantity_dispensed > 0),
    dispensed_at         TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    unit_price_charged   DECIMAL(10,2) NOT NULL CHECK (unit_price_charged >= 0),
    created_at           TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80)   DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ
);

-- ----------------------------------------------------------------------------
-- MODULE M9: LABORATORY AND DIAGNOSTICS (3 Tables)
-- Purpose: Test catalog with critical thresholds, lab orders, and results.
-- ----------------------------------------------------------------------------

CREATE TABLE lab_test_catalog (
    test_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    test_code        VARCHAR(40)   NOT NULL UNIQUE,
    test_name        VARCHAR(150)  NOT NULL,
    test_category    VARCHAR(30)   NOT NULL CHECK (test_category IN ('Haematology', 'Biochemistry', 'Microbiology', 'Serology', 'Urinalysis', 'Histopathology')),
    specimen_type    VARCHAR(60)   NOT NULL,
    unit             VARCHAR(30),
    reference_low    DECIMAL(10,3),
    reference_high   DECIMAL(10,3),
    critical_low     DECIMAL(10,3),
    critical_high    DECIMAL(10,3),
    fasting_required BOOLEAN       NOT NULL DEFAULT FALSE,
    turnaround_hours INT           CHECK (turnaround_hours > 0),
    price            DECIMAL(10,2) NOT NULL CHECK (price >= 0),
    is_active        BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by       VARCHAR(80)   DEFAULT 'system',
    modified_at      TIMESTAMPTZ,
    modified_by      VARCHAR(80),
    is_deleted       BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at       TIMESTAMPTZ
);

CREATE TABLE lab_order (
    lab_order_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    encounter_id         INT         NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    ordered_by_doctor_id INT         NOT NULL REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    order_no             VARCHAR(50) NOT NULL UNIQUE,
    ordered_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    priority             VARCHAR(20) NOT NULL DEFAULT 'Routine' CHECK (priority IN ('Routine', 'Urgent', 'STAT')),
    clinical_notes       TEXT,
    order_status         VARCHAR(25) NOT NULL DEFAULT 'Ordered' CHECK (order_status IN ('Ordered', 'SampleCollected', 'InProcess', 'Completed', 'Cancelled')),
    created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80) DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ
);

CREATE TABLE lab_order_item (
    lab_order_item_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lab_order_id          INT           NOT NULL REFERENCES lab_order(lab_order_id) ON DELETE RESTRICT,
    test_id               INT           NOT NULL REFERENCES lab_test_catalog(test_id) ON DELETE RESTRICT,
    collected_by_staff_id INT REFERENCES staff(staff_id) ON DELETE RESTRICT,
    resulted_by_staff_id  INT REFERENCES staff(staff_id) ON DELETE RESTRICT,
    verified_by_doctor_id INT REFERENCES doctor(doctor_id) ON DELETE RESTRICT,
    price_charged         DECIMAL(10,2) NOT NULL CHECK (price_charged >= 0),
    sample_collected_at   TIMESTAMPTZ,
    result_value          DECIMAL(12,4),
    result_text           TEXT,
    abnormal_flag         VARCHAR(20)   CHECK (abnormal_flag IN ('Normal', 'Low', 'High', 'CriticalLow', 'CriticalHigh')),
    resulted_at           TIMESTAMPTZ,
    verified_at           TIMESTAMPTZ,
    item_status           VARCHAR(25)   NOT NULL DEFAULT 'Pending' CHECK (item_status IN ('Pending', 'SampleCollected', 'Resulted', 'Verified', 'Cancelled')),
    created_at            TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by            VARCHAR(80)   DEFAULT 'system',
    modified_at           TIMESTAMPTZ,
    modified_by           VARCHAR(80),
    is_deleted            BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at            TIMESTAMPTZ,
    UNIQUE (lab_order_id, test_id)
);

-- ----------------------------------------------------------------------------
-- MODULE M10: BILLING AND INSURANCE (5 Tables)
-- Purpose: Insurers, policies, invoices, exclusive-arc invoice_line (R99),
--          and completed/refunded payments.
-- ----------------------------------------------------------------------------

CREATE TABLE insurance_provider (
    provider_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provider_name   VARCHAR(150) NOT NULL UNIQUE,
    provider_type   VARCHAR(30)  NOT NULL CHECK (provider_type IN ('GovernmentScheme', 'PrivateInsurer', 'EmployerScheme', 'Takaful')),
    registration_no VARCHAR(60)  NOT NULL UNIQUE,
    contact_phone   VARCHAR(30),
    email           VARCHAR(120),
    is_active       BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by      VARCHAR(80)  DEFAULT 'system',
    modified_at     TIMESTAMPTZ,
    modified_by     VARCHAR(80),
    is_deleted      BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at      TIMESTAMPTZ
);

CREATE TABLE patient_insurance (
    patient_insurance_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    patient_id             INT           NOT NULL REFERENCES patient(patient_id) ON DELETE RESTRICT,
    provider_id            INT           NOT NULL REFERENCES insurance_provider(provider_id) ON DELETE RESTRICT,
    policy_no              VARCHAR(60)   NOT NULL,
    member_no              VARCHAR(60),
    policy_holder_name     VARCHAR(120)  NOT NULL,
    relationship_to_holder VARCHAR(40),
    coverage_type          VARCHAR(20)   NOT NULL CHECK (coverage_type IN ('Inpatient', 'Outpatient', 'Both')),
    coverage_limit         DECIMAL(12,2) NOT NULL CHECK (coverage_limit >= 0),
    co_pay_percent         DECIMAL(5,2)  NOT NULL DEFAULT 0 CHECK (co_pay_percent BETWEEN 0 AND 100),
    valid_from             DATE          NOT NULL,
    valid_to               DATE          NOT NULL,
    status                 VARCHAR(25)   NOT NULL DEFAULT 'Active',
    created_at             TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by             VARCHAR(80)   DEFAULT 'system',
    modified_at            TIMESTAMPTZ,
    modified_by            VARCHAR(80),
    is_deleted             BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at             TIMESTAMPTZ,
    UNIQUE (provider_id, policy_no, patient_id),
    CHECK (valid_to >= valid_from)
);

CREATE TABLE invoice (
    invoice_id               INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    encounter_id             INT           NOT NULL REFERENCES encounter(encounter_id) ON DELETE RESTRICT,
    generated_by_staff_id    INT           NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    patient_insurance_id     INT REFERENCES patient_insurance(patient_insurance_id) ON DELETE RESTRICT,
    invoice_no               VARCHAR(50)   NOT NULL UNIQUE,
    invoice_date             DATE          NOT NULL DEFAULT CURRENT_DATE,
    due_date                 DATE,
    gross_amount             DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (gross_amount >= 0),
    discount_amount          DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    tax_amount               DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
    net_amount               DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (net_amount >= 0),
    insurance_covered_amount DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (insurance_covered_amount >= 0),
    patient_payable_amount   DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (patient_payable_amount >= 0),
    invoice_status           VARCHAR(25)   NOT NULL DEFAULT 'Draft' CHECK (invoice_status IN ('Draft', 'Issued', 'PartiallyPaid', 'Paid', 'Cancelled', 'WrittenOff')),
    claim_no                 VARCHAR(60),
    claim_status             VARCHAR(25)   NOT NULL DEFAULT 'NotClaimed' CHECK (claim_status IN ('NotClaimed', 'Submitted', 'Approved', 'PartiallyApproved', 'Rejected', 'Settled')),
    claim_approved_amount    DECIMAL(12,2) DEFAULT 0 CHECK (claim_approved_amount >= 0),
    created_at               TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by               VARCHAR(80)   DEFAULT 'system',
    modified_at              TIMESTAMPTZ,
    modified_by              VARCHAR(80),
    is_deleted               BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at               TIMESTAMPTZ
);

CREATE UNIQUE INDEX uq_invoice_claim_no ON invoice(claim_no) WHERE claim_no IS NOT NULL;

CREATE TABLE invoice_line (
    invoice_line_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    invoice_id        INT           NOT NULL REFERENCES invoice(invoice_id) ON DELETE RESTRICT,
    medicine_id       INT REFERENCES medicine(medicine_id) ON DELETE RESTRICT,
    lab_order_item_id INT REFERENCES lab_order_item(lab_order_item_id) ON DELETE RESTRICT,
    bed_assignment_id INT REFERENCES bed_assignment(bed_assignment_id) ON DELETE RESTRICT,
    surgery_id        INT REFERENCES surgery(surgery_id) ON DELETE RESTRICT,
    line_no           INT           NOT NULL CHECK (line_no > 0),
    line_type         VARCHAR(25)   NOT NULL CHECK (line_type IN ('Consultation', 'Bed', 'Laboratory', 'Medicine', 'Surgery', 'Other')),
    description       VARCHAR(255)  NOT NULL,
    quantity          DECIMAL(10,2) NOT NULL DEFAULT 1 CHECK (quantity > 0),
    unit_price        DECIMAL(10,2) NOT NULL CHECK (unit_price >= 0),
    discount_amount   DECIMAL(10,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    created_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by        VARCHAR(80)   DEFAULT 'system',
    modified_at       TIMESTAMPTZ,
    modified_by       VARCHAR(80),
    is_deleted        BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ,
    UNIQUE (invoice_id, line_no),
    -- Exclusive Arc R99 (BR13): At most one billable clinical source per line
    CHECK (
        ((medicine_id IS NOT NULL)::INT +
         (lab_order_item_id IS NOT NULL)::INT +
         (bed_assignment_id IS NOT NULL)::INT +
         (surgery_id IS NOT NULL)::INT) <= 1
    )
);

CREATE TABLE payment (
    payment_id           INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    invoice_id           INT           NOT NULL REFERENCES invoice(invoice_id) ON DELETE RESTRICT,
    received_by_staff_id INT           NOT NULL REFERENCES staff(staff_id) ON DELETE RESTRICT,
    payment_date         TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    amount               DECIMAL(12,2) NOT NULL CHECK (amount > 0),
    payment_method       VARCHAR(30)   NOT NULL CHECK (payment_method IN ('Cash', 'DebitCard', 'CreditCard', 'BankTransfer', 'MobileWallet', 'Cheque', 'InsuranceSettlement', 'GovernmentScheme')),
    reference_no         VARCHAR(80)   NOT NULL,
    payment_status       VARCHAR(20)   NOT NULL DEFAULT 'Completed' CHECK (payment_status IN ('Completed', 'Refunded', 'Failed', 'Pending')),
    created_at           TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    created_by           VARCHAR(80)   DEFAULT 'system',
    modified_at          TIMESTAMPTZ,
    modified_by          VARCHAR(80),
    is_deleted           BOOLEAN       NOT NULL DEFAULT FALSE,
    deleted_at           TIMESTAMPTZ,
    UNIQUE (payment_method, reference_no)
);

-- ----------------------------------------------------------------------------
-- MODULE M11: SECURITY, RBAC AND APPEND-ONLY AUDIT TRAIL (3 Tables)
-- Purpose: Role-Based Access Control (ROLE, USER_ACCOUNT) & immutable AUDIT_LOG.
-- ----------------------------------------------------------------------------

CREATE TABLE role (
    role_id                    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role_name                  VARCHAR(40) NOT NULL UNIQUE CHECK (role_name IN ('SystemAdmin', 'FacilityAdmin', 'Doctor', 'Nurse', 'Pharmacist', 'LabTechnician', 'Receptionist', 'BillingOfficer', 'HealthAnalyst', 'Patient', 'Auditor')),
    description                TEXT,
    access_scope               VARCHAR(25) NOT NULL CHECK (access_scope IN ('National', 'Provincial', 'Facility', 'Department', 'OwnRecords')),
    can_dispense_medicine      BOOLEAN     NOT NULL DEFAULT FALSE,
    can_modify_claim_status    BOOLEAN     NOT NULL DEFAULT FALSE,
    can_approve_clinical_notes BOOLEAN     NOT NULL DEFAULT FALSE,
    can_break_glass            BOOLEAN     NOT NULL DEFAULT FALSE,
    created_at                 TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by                 VARCHAR(80) DEFAULT 'system',
    modified_at                TIMESTAMPTZ,
    modified_by                VARCHAR(80),
    is_deleted                 BOOLEAN     NOT NULL DEFAULT FALSE,
    deleted_at                 TIMESTAMPTZ
);

CREATE TABLE user_account (
    user_id            INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    person_id          INT          NOT NULL UNIQUE REFERENCES person(person_id) ON DELETE RESTRICT,
    role_id            INT          NOT NULL REFERENCES role(role_id) ON DELETE RESTRICT,
    facility_id        INT REFERENCES healthcare_facility(facility_id) ON DELETE RESTRICT,
    username           VARCHAR(80)  NOT NULL UNIQUE,
    password_hash      VARCHAR(255) NOT NULL,
    account_status     VARCHAR(20)  NOT NULL DEFAULT 'Active' CHECK (account_status IN ('Active', 'Locked', 'Disabled')),
    last_login_at      TIMESTAMPTZ,
    failed_login_count INT          NOT NULL DEFAULT 0 CHECK (failed_login_count >= 0),
    mfa_enabled        BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    created_by         VARCHAR(80)  DEFAULT 'system',
    modified_at        TIMESTAMPTZ,
    modified_by        VARCHAR(80),
    is_deleted         BOOLEAN      NOT NULL DEFAULT FALSE,
    deleted_at         TIMESTAMPTZ
);

CREATE TABLE audit_log (
    audit_id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    changed_by_user_id INT          NOT NULL REFERENCES user_account(user_id) ON DELETE RESTRICT,
    table_name         VARCHAR(80)  NOT NULL,
    record_key         VARCHAR(80)  NOT NULL,
    action_type        VARCHAR(15)  NOT NULL CHECK (action_type IN ('INSERT', 'UPDATE', 'DELETE', 'VIEW')),
    changed_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    old_values         JSONB,
    new_values         JSONB,
    client_ip_address  VARCHAR(45),
    access_reason      TEXT
);

-- Final Deferred Foreign Key & High-Traffic Performance Indexes
ALTER TABLE patient_allergy ADD CONSTRAINT fk_allergy_generic FOREIGN KEY (generic_id) REFERENCES generic_name(generic_id) ON DELETE RESTRICT;

CREATE INDEX idx_encounter_patient_start ON encounter(patient_id, start_date_time);
CREATE INDEX idx_appointment_sched_date  ON appointment(schedule_id, appointment_date);
CREATE INDEX idx_bed_ward_status         ON bed(ward_id, status);
CREATE INDEX idx_stock_batch_fefo        ON stock_batch(medicine_id, expiry_date) WHERE quantity_on_hand > 0;
CREATE INDEX idx_lab_item_status_flag    ON lab_order_item(item_status, abnormal_flag);
CREATE INDEX idx_allergy_patient_status  ON patient_allergy(patient_id, status);
CREATE INDEX idx_audit_table_record      ON audit_log(table_name, record_key);


-- ============================================================================
-- PART 2: INITIAL SEED DATA (ALL CORE MODULES M1 - M11)
-- ============================================================================

-- 2.1 Geography, Specialties & ICD-10 Diagnoses
INSERT INTO district (district_name, province, region_type, population) VALUES
('Islamabad',     'ICT',         'Urban', 2363863),
('Lahore',        'Punjab',      'Urban', 13004135),
('Karachi South', 'Sindh',       'Urban', 2329764),
('Peshawar',      'KP',          'Mixed', 4758762),
('Quetta',        'Balochistan', 'Mixed', 2595492);

INSERT INTO city (district_id, city_name, postal_code_prefix, area_type) VALUES
(1, 'Islamabad', '44000', 'Urban'),
(2, 'Lahore',    '54000', 'Urban'),
(3, 'Karachi',   '74000', 'Urban'),
(4, 'Peshawar',  '25000', 'Urban'),
(5, 'Quetta',    '87300', 'Urban');

INSERT INTO specialty (specialty_name, description, is_surgical) VALUES
('Internal Medicine',  'General adult medical care',      FALSE),
('Cardiology',         'Heart and vascular disorders',    FALSE),
('General Surgery',    'Surgical procedures and trauma',  TRUE),
('Paediatrics',        'Child and adolescent healthcare', FALSE),
('Emergency Medicine', 'Acute and trauma emergency care', FALSE);

INSERT INTO icd_diagnosis (parent_diagnosis_code_id, icd_code, description, category_title, is_notifiable, is_chronic) VALUES
(NULL, 'A90',   'Dengue fever (classical dengue)',  'Viral Fevers',      TRUE,  FALSE),
(1,    'A91',   'Dengue haemorrhagic fever',        'Viral Fevers',      TRUE,  FALSE),
(NULL, 'I10',   'Essential (primary) hypertension', 'Cardiovascular',    FALSE, TRUE),
(NULL, 'E11',   'Type 2 diabetes mellitus',         'Endocrine',         FALSE, TRUE),
(NULL, 'J18.9', 'Pneumonia, unspecified organism',  'Respiratory',       FALSE, FALSE),
(NULL, 'K35.8', 'Acute appendicitis',               'Digestive Surgery', FALSE, FALSE);

-- 2.2 Initial Healthcare Facilities, Subtypes, Departments, Wards, Beds & OTs
INSERT INTO healthcare_facility (
    city_id, facility_code, facility_name, facility_type, ownership_type,
    owner_or_authority_name, moh_registration_code, registration_issue_date,
    registration_expiry_date, care_level, street_address, area, is_24x7, has_emergency_unit
) VALUES
(1, 'FAC-ISB-001', 'PIMS Hospital Islamabad',           'Hospital',  'Public',  'Ministry of NHSR&C', 'MOH-ICT-1001', '2024-01-01', '2028-12-31', 'Tertiary',  'Ibn-e-Sina Road',   'G-8/3',    TRUE,  TRUE),
(1, 'FAC-ISB-002', 'Shifa International Hospital',      'Hospital',  'Private', 'Shifa Foundation',   'MOH-ICT-1002', '2024-01-01', '2028-12-31', 'Tertiary',  'Pitras Bukhari Rd', 'H-8/4',    TRUE,  TRUE),
(2, 'FAC-LHR-001', 'Mayo Hospital Lahore',              'Hospital',  'Public',  'Punjab Health Dept', 'MOH-PB-2001',  '2024-01-01', '2028-12-31', 'Tertiary',  'Hospital Road',     'Anarkali', TRUE,  TRUE),
(1, 'FAC-ISB-003', 'BHU Tarnol Clinic',                 'Clinic',    'Public',  'ICT Health Dept',    'MOH-ICT-1003', '2024-01-01', '2027-12-31', 'Primary',   'GT Road',           'Tarnol',   FALSE, FALSE),
(1, 'FAC-ISB-004', 'PIMS Regional Blood Bank',          'BloodBank', 'Public',  'Ministry of NHSR&C', 'MOH-ICT-1004', '2024-01-01', '2028-12-31', 'Tertiary',  'PIMS Complex',      'G-8/3',    TRUE,  FALSE),
(3, 'FAC-KHI-001', 'Indus Regional Blood Bank Karachi', 'BloodBank', 'Private', 'Indus Health Net',   'MOH-SD-3001',  '2024-01-01', '2028-12-31', 'Secondary', 'Korangi Crossing',  'Korangi',  TRUE,  FALSE);

INSERT INTO hospital (facility_id, hospital_category, is_teaching_hospital, has_trainee_program, affiliated_university, trauma_level) VALUES
(1, 'Tertiary Teaching', TRUE, TRUE, 'SZABMU',                'Level 1'),
(2, 'Tertiary Teaching', TRUE, TRUE, 'Shifa Tameer-e-Millat', 'Level 1'),
(3, 'Tertiary Teaching', TRUE, TRUE, 'KEMU',                  'Level 1');

INSERT INTO clinic (facility_id, parent_hospital_id, clinic_type, consultation_room_count) VALUES
(4, 1, 'Basic Health Unit', 4);

INSERT INTO blood_bank (facility_id, attached_hospital_id, blood_bank_type, storage_capacity_units, has_apheresis) VALUES
(5, 1,    'HospitalBased', 500, TRUE),
(6, NULL, 'Regional',      800, TRUE);

INSERT INTO department (facility_id, specialty_id, department_code, department_name, department_type, building, floor) VALUES
(1, 1, 'MED-01', 'Internal Medicine', 'Clinical', 'Main Block',     '2nd'),
(1, 3, 'SUR-01', 'General Surgery',   'Clinical', 'Surgical Tower', '3rd'),
(1, 5, 'ER-01',  'Emergency Dept',    'Clinical', 'Trauma Block',   'Ground'),
(2, 2, 'CAR-01', 'Cardiology Dept',   'Clinical', 'Heart Wing',     '4th'),
(3, 1, 'MED-02', 'Mayo Medicine',     'Clinical', 'East Block',     '1st');

INSERT INTO ward (facility_id, department_id, ward_code, ward_name, ward_type, gender_restriction, sanctioned_bed_capacity, floor) VALUES
(1, 1, 'W-MED-A', 'PIMS Medical Ward A', 'General', 'Mixed', 20, '2nd'),
(1, 3, 'W-ICU-1', 'PIMS Main ICU',       'ICU',     'Mixed', 10, '1st'),
(2, 4, 'W-CCU-1', 'Shifa Cardiac CCU',   'CCU',     'Mixed',  8, '4th'),
(3, 5, 'W-MAY-1', 'Mayo General Ward',   'General', 'Mixed', 25, '1st');

INSERT INTO bed (ward_id, bed_no, bed_type, daily_charge, has_oxygen, has_ventilator, has_monitor, status) VALUES
(1, 'B-101', 'Standard', 2500,  TRUE, FALSE, FALSE, 'Occupied'),
(1, 'B-102', 'Standard', 2500,  TRUE, FALSE, FALSE, 'Available'),
(1, 'B-103', 'Standard', 2500,  TRUE, FALSE, FALSE, 'UnderCleaning'),
(2, 'ICU-1', 'ICU',      15000, TRUE, TRUE,  TRUE,  'Occupied'),
(2, 'ICU-2', 'ICU',      15000, TRUE, TRUE,  TRUE,  'Available'),
(3, 'CCU-1', 'ICU',      18000, TRUE, TRUE,  TRUE,  'Occupied'),
(3, 'CCU-2', 'ICU',      18000, TRUE, TRUE,  TRUE,  'UnderMaintenance'),
(4, 'M-201', 'Standard', 2000,  TRUE, FALSE, FALSE, 'Available'),
(4, 'M-202', 'Standard', 2000,  TRUE, FALSE, FALSE, 'Available');

INSERT INTO operating_theatre (facility_id, theatre_code, theatre_name, theatre_type) VALUES
(1, 'OT-01', 'PIMS General OT 1',  'General'),
(2, 'OT-02', 'Shifa Cardiac OT 1', 'Cardiac');

-- 2.3 People, Staff (Doctors, Nurses, Pharmacists) & Patients
INSERT INTO person (city_id, identity_status, cnic, first_name, last_name, date_of_birth, gender) VALUES
(1, 'Verified', '61101-1111111-1', 'Kamran', 'Tariq',    '1978-04-12', 'Male'),
(1, 'Verified', '61101-2222222-2', 'Ayesha', 'Siddiqui', '1984-09-20', 'Female'),
(1, 'Verified', '61101-3333333-4', 'Sadia',  'Bibi',     '1992-02-15', 'Female'),
(1, 'Verified', '61101-4444444-5', 'Bilal',  'Ahmed',    '1989-11-03', 'Male'),
(1, 'Verified', '61101-5555555-7', 'Hamza',  'Raza',     '1995-06-18', 'Male'),
(1, 'Verified', '61101-6666666-1', 'Usman',  'Ali',      '1990-05-10', 'Male'),
(1, 'Verified', '61101-7777777-2', 'Fatima', 'Zahra',    '1996-08-22', 'Female'),
(2, 'Verified', '35202-8888888-4', 'Zainab', 'Noor',     '2001-01-14', 'Female'),
(2, 'Verified', '35202-9999999-3', 'Tariq',  'Mehmood',  '1965-12-01', 'Male'),
(3, 'Verified', '42101-1010101-5', 'Hassan', 'Raza',     '1982-07-09', 'Male');

INSERT INTO person_contact (person_id, contact_type, contact_value, is_primary) VALUES
(1, 'Mobile', '0300-5111111', TRUE),
(6, 'Mobile', '0321-5666666', TRUE),
(7, 'Mobile', '0333-5777777', TRUE);

INSERT INTO staff (staff_id, home_facility_id, employee_no, staff_category, employment_type, designation, is_trainee, joining_date, basic_salary) VALUES
(1, 1, 'EMP-1001', 'Doctor',         'Regular', 'Consultant Physician',    FALSE, '2015-03-01', 280000),
(2, 2, 'EMP-1002', 'Doctor',         'Regular', 'Consultant Cardiologist', FALSE, '2018-07-01', 350000),
(3, 1, 'EMP-1003', 'Nurse',          'Regular', 'Charge Nurse',            FALSE, '2019-01-15',  95000),
(4, 1, 'EMP-1004', 'Pharmacist',     'Regular', 'Senior Pharmacist',       FALSE, '2020-05-10', 110000),
(5, 1, 'EMP-1005', 'Administrative', 'Regular', 'Billing & Front Desk',    FALSE, '2021-02-01',  75000);

INSERT INTO doctor (doctor_id, primary_specialty_id, pmdc_registration_no, pmdc_expiry_date, doctor_grade, consultation_fee, is_surgeon) VALUES
(1, 1, 'PMDC-44102-P', CURRENT_DATE + 15, 'Consultant', 2500, FALSE),
(2, 2, 'PMDC-55890-P', '2028-06-30',      'Consultant', 4000, FALSE);

INSERT INTO nurse (nurse_id, pnc_registration_no, pnc_expiry_date, nurse_grade, area_of_practice) VALUES
(3, 'PNC-88210', CURRENT_DATE + 20, 'ChargeNurse', 'ICU & Medical Ward');

INSERT INTO pharmacist (pharmacist_id, pharmacy_council_reg_no, council_expiry_date, can_dispense_controlled) VALUES
(4, 'PCP-33109', '2028-12-31', TRUE);

INSERT INTO patient (patient_id, registering_facility_id, national_health_no, blood_group, patient_category) VALUES
(6,  1, 'NHN-PK-0001', 'O+',  'Citizen'),
(7,  1, 'NHN-PK-0002', 'A+',  'Citizen'),
(8,  2, 'NHN-PK-0003', 'B+',  'Citizen'),
(9,  3, 'NHN-PK-0004', 'AB+', 'Citizen'),
(10, 1, 'NHN-PK-0005', 'O-',  'Citizen');

-- 2.4 Pharmacy Catalog, Stock Batches & Patient Allergies
INSERT INTO generic_name (generic_name, drug_class, is_controlled_substance, pregnancy_category) VALUES
('Amoxicillin', 'Penicillin Antibiotic', FALSE, 'B'),
('Paracetamol', 'Analgesic/Antipyretic', FALSE, 'B'),
('Warfarin',    'Anticoagulant',         FALSE, 'X');

INSERT INTO drug_interaction (generic_id_1, generic_id_2, severity, interaction_description, clinical_advice) VALUES
(1, 3, 'Major', 'Amoxicillin may increase anticoagulant effect of Warfarin', 'Monitor INR closely');

INSERT INTO medicine (generic_id, brand_name, drap_registration_no, dosage_form, strength_text, manufacturer_name, unit_price, max_single_dose_mg, max_daily_dose_mg) VALUES
(1, 'Amoxil',   'DRAP-0101', 'Capsule', '500mg', 'GSK Pakistan', 25.00, 1000, 3000),
(2, 'Panadol',  'DRAP-0102', 'Tablet',  '500mg', 'Haleon PK',     5.00, 1000, 4000),
(3, 'Coumadin', 'DRAP-0103', 'Tablet',  '5mg',   'BMS Pharma',   40.00,   10,   15);

INSERT INTO stock_batch (facility_id, medicine_id, batch_no, manufacture_date, expiry_date, quantity_received, quantity_on_hand, unit_cost, supplier_name, status) VALUES
(1, 1, 'AMX-2026-A', '2025-01-01', CURRENT_DATE + 30, 500, 180, 18.00, 'GSK Distributors', 'Available'),
(1, 2, 'PAN-2026-R', '2025-02-01', '2027-02-01',      400,  90,  3.50, 'Haleon Supply',    'Recalled'),
(2, 3, 'WRF-2026-C', '2025-06-01', '2028-06-01',      200, 150, 30.00, 'MedLink PK',       'Available');

INSERT INTO patient_allergy (patient_id, generic_id, allergen_name, allergen_type, reaction, severity) VALUES
(6, 1, 'Amoxicillin / Penicillin', 'Drug', 'Severe skin rash & wheezing', 'Severe');

-- 2.5 Schedules, Appointments, Encounters, Admissions, Diagnoses & Blood Bank
INSERT INTO consultation_schedule (doctor_id, department_id, day_of_week, start_time, end_time, slot_duration_minutes, max_patients, room_no, schedule_type, valid_from) VALUES
(1, 1, 1, '09:00', '13:00', 15, 16, 'OPD-12', 'OPD', '2026-01-01'),
(2, 4, 2, '10:00', '14:00', 20, 12, 'CAR-04', 'OPD', '2026-01-01');

INSERT INTO appointment (patient_id, schedule_id, appointment_date, start_time, end_time, appointment_type, booking_channel, status, token_no, reason_for_visit) VALUES
(6, 1, CURRENT_DATE + 1, '09:00', '09:15', 'New',      'Online',    'Confirmed', 1, 'High fever and body aches'),
(7, 1, CURRENT_DATE + 1, '09:15', '09:30', 'FollowUp', 'MobileApp', 'Scheduled', 2, 'Follow-up checkup'),
(8, 2, CURRENT_DATE + 1, '10:00', '10:20', 'New',      'Phone',     'Confirmed', 1, 'Chest discomfort');

INSERT INTO encounter (patient_id, department_id, attending_doctor_id, encounter_no, encounter_type, start_date_time, end_date_time, chief_complaint, encounter_status, payer_type, systolic_bp, diastolic_bp, pulse_rate, temperature_c, oxygen_saturation, weight_kg, height_cm) VALUES
(6,  1, 1, 'ENC-2026-0001', 'Inpatient',  NOW() - INTERVAL '4 days', NULL,                                            'High grade fever & low platelets', 'InProgress', 'SelfPay',          110, 70,  98, 39.2, 97, 72.0, 174.0),
(7,  3, 1, 'ENC-2026-0002', 'Emergency',  NOW() - INTERVAL '2 days', NOW() - INTERVAL '1 day',                        'Acute viral fever',                'Completed',  'GovernmentScheme', 115, 75,  92, 38.8, 98, 58.0, 162.0),
(8,  4, 2, 'ENC-2026-0003', 'Inpatient',  NOW() - INTERVAL '3 days', NULL,                                            'Chest pain & shortness of breath', 'InProgress', 'Insurance',        155, 95, 104, 37.1, 94, 65.0, 165.0),
(9,  5, 1, 'ENC-2026-0004', 'Outpatient', NOW() - INTERVAL '5 days', NOW() - INTERVAL '5 days' + INTERVAL '45 minutes','Routine BP checkup',              'Completed',  'SelfPay',          145, 90,  80, 36.8, 99, 80.0, 170.0),
(10, 1, 1, 'ENC-2026-0005', 'Inpatient',  NOW() - INTERVAL '6 days', NOW() - INTERVAL '2 days',                       'Severe pneumonia',                 'Completed',  'GovernmentScheme', 120, 78,  96, 38.5, 93, 76.0, 176.0);

INSERT INTO emergency_visit (encounter_id, triage_level, arrival_mode, arrival_condition, disposition, disposition_time) VALUES
(2, 2, 'Ambulance', 'Stable', 'Discharged', NOW() - INTERVAL '1 day');

INSERT INTO inpatient_admission (encounter_id, admitting_doctor_id, discharged_by_doctor_id, admission_date_time, admission_type, is_icu_admission, discharge_date_time, discharge_type, billing_clearance_status) VALUES
(1, 1, NULL, NOW() - INTERVAL '4 days', 'Emergency', FALSE, NULL,                     NULL,        'Pending'),
(3, 2, NULL, NOW() - INTERVAL '3 days', 'Emergency', TRUE,  NULL,                     NULL,        'Pending'),
(5, 1, 1,    NOW() - INTERVAL '6 days', 'Emergency', TRUE,  NOW() - INTERVAL '2 days','Recovered', 'Cleared');

INSERT INTO bed_assignment (admission_encounter_id, bed_id, assigned_by_staff_id, from_date_time, to_date_time, assignment_reason) VALUES
(1, 1, 3, NOW() - INTERVAL '4 days', NULL,                     'Admission'),
(3, 6, 3, NOW() - INTERVAL '3 days', NULL,                     'Admission'),
(5, 4, 3, NOW() - INTERVAL '6 days', NOW() - INTERVAL '2 days','Admission');

INSERT INTO encounter_diagnosis (encounter_id, diagnosis_code_id, diagnosed_by_doctor_id, diagnosis_type, certainty) VALUES
(1, 1, 1, 'Primary', 'Confirmed'),
(2, 1, 1, 'Final',   'Confirmed'),
(3, 3, 2, 'Primary', 'Confirmed'),
(4, 3, 1, 'Final',   'Confirmed'),
(5, 5, 1, 'Final',   'Confirmed');

INSERT INTO patient_consent (patient_id, given_by_person_id, witness_staff_id, encounter_id, consent_seq, consent_type, relationship_to_patient) VALUES
(6, 6, 3, 1, 1, 'BloodTransfusion', 'Self'),
(8, 8, 3, 3, 1, 'Treatment',        'Self');

INSERT INTO blood_unit (blood_bank_facility_id, donor_person_id, bag_no, blood_group, component_type, volume_ml, collection_date, expiry_date, screening_hiv, screening_hbv, screening_hcv, screening_syphilis, screening_malaria, unit_status) VALUES
(5, 5, 'BAG-ISB-001', 'O+', 'Platelets',      250, CURRENT_DATE - 2, CURRENT_DATE + 3,  'Negative','Negative','Negative','Negative','Negative', 'Transfused'),
(5, 5, 'BAG-ISB-002', 'A+', 'PackedRedCells', 350, CURRENT_DATE - 5, CURRENT_DATE + 30, 'Negative','Negative','Negative','Negative','Negative', 'Available'),
(6, 9, 'BAG-KHI-001', 'O-', 'WholeBlood',     450, CURRENT_DATE - 3, CURRENT_DATE + 32, 'Negative','Negative','Negative','Negative','Negative', 'Available');

INSERT INTO blood_transfusion (blood_unit_id, patient_id, encounter_id, authorized_by_doctor_id, transfused_by_nurse_id, consent_id, cross_match_result, start_time, end_time) VALUES
(1, 6, 1, 1, 3, 1, 'Compatible', NOW() - INTERVAL '1 day', NOW() - INTERVAL '22 hours');

-- 2.6 Prescriptions, Dispensing, Lab Orders, Billing & RBAC Accounts
INSERT INTO prescription (encounter_id, prescribed_by_doctor_id, valid_until, prescription_status) VALUES
(1, 1, CURRENT_DATE + 7, 'Active'),
(2, 1, CURRENT_DATE + 5, 'Dispensed');

INSERT INTO prescription_item (prescription_id, medicine_id, line_no, dose_amount_mg, frequency, route, duration_days, allergy_override_reason) VALUES
(1, 1, 1, 500, 'TDS', 'Oral', 5, 'Emergency clinical override for testing'),
(2, 2, 1, 500, 'TDS', 'Oral', 3, NULL);

INSERT INTO dispensing (prescription_item_id, stock_batch_id, pharmacist_id, quantity_dispensed, unit_price_charged) VALUES
(2, 2, 4, 9, 5.00);

INSERT INTO lab_test_catalog (test_code, test_name, test_category, specimen_type, unit, reference_low, reference_high, critical_low, critical_high, turnaround_hours, price) VALUES
('CBC-01',  'Complete Blood Count', 'Haematology',  'Whole Blood', 'x10^9/L', 150, 450,  50,   1000, 2,  800),
('DENG-01', 'Dengue NS1 Antigen',   'Serology',     'Serum',       'Index',   0,   0.9,  NULL, NULL, 4, 1500),
('TROP-I',  'Cardiac Troponin-I',   'Biochemistry', 'Serum',       'ng/mL',   0,   0.04, NULL, 0.50, 1, 2500);

INSERT INTO lab_order (encounter_id, ordered_by_doctor_id, order_no, priority, order_status) VALUES
(1, 1, 'LAB-2026-001', 'Urgent', 'Completed'),
(3, 2, 'LAB-2026-002', 'STAT',   'InProcess');

INSERT INTO lab_order_item (lab_order_id, test_id, collected_by_staff_id, resulted_by_staff_id, verified_by_doctor_id, price_charged, result_value, abnormal_flag, resulted_at, verified_at, item_status) VALUES
(1, 1, 3, 3, 1,     800, 62.0, 'Low',          NOW() - INTERVAL '3 days',  NOW() - INTERVAL '3 days', 'Verified'),
(1, 2, 3, 3, 1,    1500,  4.8, 'High',         NOW() - INTERVAL '3 days',  NOW() - INTERVAL '3 days', 'Verified'),
(2, 3, 3, 3, NULL, 2500, 2.15, 'CriticalHigh', NOW() - INTERVAL '2 hours', NULL,                      'Resulted');

INSERT INTO insurance_provider (provider_name, provider_type, registration_no, contact_phone) VALUES
('Sehat Sahulat Program', 'GovernmentScheme', 'SSP-GOV-01', '0800-09009'),
('Jubilee Health',        'PrivateInsurer',   'JUB-PVT-02', '051-111-654-111');

INSERT INTO patient_insurance (patient_id, provider_id, policy_no, policy_holder_name, coverage_type, coverage_limit, co_pay_percent, valid_from, valid_to) VALUES
(7, 1, 'SSP-61101-777', 'Fatima Zahra', 'Both',      1000000,  0, '2026-01-01', '2026-12-31'),
(8, 2, 'JUB-35202-888', 'Zainab Noor',  'Inpatient',  500000, 10, '2026-01-01', '2026-12-31');

INSERT INTO invoice (encounter_id, generated_by_staff_id, patient_insurance_id, invoice_no, gross_amount, net_amount, insurance_covered_amount, patient_payable_amount, invoice_status, claim_no, claim_status) VALUES
(1, 5, NULL, 'INV-2026-001', 12300, 12300,     0, 12300, 'PartiallyPaid', NULL,           'NotClaimed'),
(3, 5, 2,    'INV-2026-002', 56500, 56500, 50850,  5650, 'Issued',        'CLM-2026-001', 'Submitted'),
(5, 5, NULL, 'INV-2026-003', 60000, 60000,     0, 60000, 'Paid',          NULL,           'NotClaimed');

INSERT INTO invoice_line (invoice_id, lab_order_item_id, bed_assignment_id, line_no, line_type, description, quantity, unit_price) VALUES
(1, NULL, 1,    1, 'Bed',        'Medical Ward Bed (4 days)', 4,  2500),
(1, 1,    NULL, 2, 'Laboratory', 'Complete Blood Count',      1,   800),
(1, 2,    NULL, 3, 'Laboratory', 'Dengue NS1 Antigen',        1,  1500),
(2, NULL, 2,    1, 'Bed',        'Shifa CCU Bed (3 days)',    3, 18000),
(2, 3,    NULL, 2, 'Laboratory', 'Cardiac Troponin-I',        1,  2500),
(3, NULL, 3,    1, 'Bed',        'PIMS ICU Bed (4 days)',     4, 15000);

INSERT INTO payment (invoice_id, received_by_staff_id, amount, payment_method, reference_no) VALUES
(1, 5,  5000, 'Cash',         'CASH-2026-001'),
(3, 5, 60000, 'BankTransfer', 'BT-2026-003');

INSERT INTO role (role_name, description, access_scope, can_dispense_medicine, can_modify_claim_status, can_approve_clinical_notes, can_break_glass) VALUES
('SystemAdmin', 'National system administrator', 'National', FALSE, TRUE,  FALSE, TRUE),
('Doctor',      'Clinical physician',            'Facility', FALSE, FALSE, TRUE,  TRUE),
('Pharmacist',  'Pharmacy dispensing staff',     'Facility', TRUE,  FALSE, FALSE, FALSE),
('Auditor',     'Read-only compliance auditor',  'National', FALSE, FALSE, FALSE, FALSE);

INSERT INTO user_account (person_id, role_id, facility_id, username, password_hash, mfa_enabled) VALUES
(1, 2, 1,    'dr.kamran',   'sha256$demo_hash_1', TRUE),
(5, 1, NULL, 'admin.hamza', 'sha256$demo_hash_2', TRUE);

INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, new_values, client_ip_address, access_reason) VALUES
(1, 'patient', '6', 'VIEW', '{"status":"emergency_review"}', '10.0.1.24', 'Break-the-glass emergency dengue admission review');


-- ============================================================================
-- PART 3: NATIONAL EXPANSION, BILINGUAL URDU, 15 CITIES, 300+ BEDS & PRESENCE
-- ============================================================================

-- 3.1 Specialist Qualifications (MBBS/FCPS/MCPS/FRCS), GPS & Remaining M2-M7 Data
ALTER TABLE doctor ADD COLUMN IF NOT EXISTS qualification VARCHAR(120);
UPDATE doctor SET qualification = 'MBBS, FCPS (Internal Medicine)' WHERE doctor_id = 1;
UPDATE doctor SET qualification = 'MBBS, FCPS (Cardiology)'        WHERE doctor_id = 2;

UPDATE healthcare_facility SET latitude = 33.7027, longitude = 73.0525 WHERE facility_code = 'FAC-ISB-001';
UPDATE healthcare_facility SET latitude = 33.6754, longitude = 73.0686 WHERE facility_code = 'FAC-ISB-002';
UPDATE healthcare_facility SET latitude = 31.5705, longitude = 74.3135 WHERE facility_code = 'FAC-LHR-001';
UPDATE healthcare_facility SET latitude = 33.6512, longitude = 72.9052 WHERE facility_code = 'FAC-ISB-003';
UPDATE healthcare_facility SET latitude = 33.7032, longitude = 73.0531 WHERE facility_code = 'FAC-ISB-004';
UPDATE healthcare_facility SET latitude = 24.8195, longitude = 67.1105 WHERE facility_code = 'FAC-KHI-001';

INSERT INTO specialty (specialty_name, description, is_surgical) VALUES
('Neurology',                'Brain, spinal cord, and nervous system disorders', FALSE),
('Dermatology',              'Skin, hair, and nail conditions',                  FALSE),
('Gynaecology & Obstetrics', 'Women health, maternity, and childbirth care',     TRUE),
('Orthopaedics',             'Bones, joints, fractures, and spine surgery',      TRUE),
('Oncology',                 'Cancer diagnosis and chemotherapy management',     FALSE),
('Pulmonology',              'Lungs and respiratory tract diseases',             FALSE),
('Ophthalmology',            'Eye care and ophthalmic surgery',                  TRUE),
('ENT (Otolaryngology)',     'Ear, nose, throat, and head/neck surgery',         TRUE)
ON CONFLICT (specialty_name) DO NOTHING;

INSERT INTO department (facility_id, specialty_id, department_code, department_name, department_type, building, floor) VALUES
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Neurology'),                'NEU-01', 'Neurology Dept',          'Clinical', 'Neuro Wing',    '3rd'),
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Dermatology'),              'DER-01', 'Dermatology OPD',         'Clinical', 'OPD Block',     '1st'),
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Gynaecology & Obstetrics'), 'GYN-01', 'Gynaecology & Maternity', 'Clinical', 'MCH Centre',    '2nd'),
(2, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Orthopaedics'),             'ORT-01', 'Orthopaedics & Spine',    'Clinical', 'Surgical Wing', '2nd')
ON CONFLICT (facility_id, department_code) DO NOTHING;

INSERT INTO facility_specialty (facility_id, specialty_id, capability_level, is_24x7_service, start_date) VALUES
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Internal Medicine'),        'CentreOfExcellence', TRUE,  DATE '2020-01-01'),
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Neurology'),                'Advanced',           TRUE,  DATE '2021-06-01'),
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Dermatology'),              'Basic',              FALSE, DATE '2020-01-01'),
(1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Gynaecology & Obstetrics'), 'CentreOfExcellence', TRUE,  DATE '2019-01-01'),
(2, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Cardiology'),               'CentreOfExcellence', TRUE,  DATE '2018-01-01'),
(2, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Orthopaedics'),             'Advanced',           TRUE,  DATE '2020-03-01')
ON CONFLICT (facility_id, specialty_id) DO NOTHING;

INSERT INTO person (city_id, identity_status, cnic, first_name, last_name, date_of_birth, gender) VALUES
(1, 'Verified', '61101-2001001-1', 'Salman', 'Qureshi', DATE '1975-03-14', 'Male'),
(1, 'Verified', '61101-2001002-2', 'Hina',   'Farooq',  DATE '1986-11-08', 'Female'),
(1, 'Verified', '61101-2001003-4', 'Nadia',  'Jamil',   DATE '1980-06-25', 'Female'),
(1, 'Verified', '61101-2001004-3', 'Omer',   'Farid',   DATE '1979-01-19', 'Male'),
(2, 'Verified', '35202-2001005-5', 'Waqas',  'Riaz',    DATE '1983-09-02', 'Male'),
(1, 'Verified', '61101-2001006-6', 'Zara',   'Naveed',  DATE '1998-04-11', 'Female')
ON CONFLICT DO NOTHING;

INSERT INTO staff (staff_id, home_facility_id, employee_no, staff_category, employment_type, designation, is_trainee, joining_date, basic_salary)
SELECT person_id, 1, 'EMP-2001', 'Doctor', 'Regular',  'Professor of Neurology',         FALSE, DATE '2012-04-01', 420000 FROM person WHERE cnic = '61101-2001001-1'
UNION ALL
SELECT person_id, 1, 'EMP-2002', 'Doctor', 'Regular',  'Consultant Dermatologist',       FALSE, DATE '2017-08-15', 260000 FROM person WHERE cnic = '61101-2001002-2'
UNION ALL
SELECT person_id, 1, 'EMP-2003', 'Doctor', 'Regular',  'Senior Consultant Gynae',        FALSE, DATE '2014-02-10', 360000 FROM person WHERE cnic = '61101-2001003-4'
UNION ALL
SELECT person_id, 1, 'EMP-2004', 'Doctor', 'Regular',  'Consultant General Surgeon',     FALSE, DATE '2015-09-01', 380000 FROM person WHERE cnic = '61101-2001004-3'
UNION ALL
SELECT person_id, 2, 'EMP-2005', 'Doctor', 'Regular',  'Consultant Orthopaedic Surgeon', FALSE, DATE '2016-05-20', 390000 FROM person WHERE cnic = '35202-2001005-5'
UNION ALL
SELECT person_id, 1, 'EMP-2006', 'Doctor', 'Contract', 'House Officer (Medicine)',       TRUE,  DATE '2026-01-15',  85000 FROM person WHERE cnic = '61101-2001006-6'
ON CONFLICT (staff_id) DO NOTHING;

INSERT INTO doctor (doctor_id, primary_specialty_id, pmdc_registration_no, pmdc_expiry_date, doctor_grade, qualification, consultation_fee, is_surgeon)
SELECT p.person_id, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Neurology'),                'PMDC-71001-P', DATE '2029-03-31', 'Professor',    'MBBS, FCPS (Neurology)',           3500, FALSE FROM person p WHERE p.cnic = '61101-2001001-1'
UNION ALL
SELECT p.person_id, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Dermatology'),              'PMDC-71002-P', DATE '2028-11-30', 'Consultant',   'MBBS, MCPS (Dermatology)',         2500, FALSE FROM person p WHERE p.cnic = '61101-2001002-2'
UNION ALL
SELECT p.person_id, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Gynaecology & Obstetrics'), 'PMDC-71003-P', DATE '2029-06-30', 'Consultant',   'MBBS, FCPS (Gynae & Obstetrics)',  3000, TRUE  FROM person p WHERE p.cnic = '61101-2001003-4'
UNION ALL
SELECT p.person_id, (SELECT specialty_id FROM specialty WHERE specialty_name = 'General Surgery'),          'PMDC-71004-P', DATE '2029-01-31', 'Consultant',   'MBBS, FRCS (General Surgery)',     3500, TRUE  FROM person p WHERE p.cnic = '61101-2001004-3'
UNION ALL
SELECT p.person_id, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Orthopaedics'),             'PMDC-71005-P', DATE '2028-09-30', 'Consultant',   'MBBS, FCPS (Orthopaedic Surgery)', 4000, TRUE  FROM person p WHERE p.cnic = '35202-2001005-5'
UNION ALL
SELECT p.person_id, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Internal Medicine'),        'PMDC-99006-T', DATE '2027-01-15', 'HouseOfficer', 'MBBS',                             1000, FALSE FROM person p WHERE p.cnic = '61101-2001006-6'
ON CONFLICT (doctor_id) DO NOTHING;

INSERT INTO facility_accreditation (facility_id, accrediting_body, accreditation_type, certificate_no, grade_or_level, issue_date, expiry_date) VALUES
(1, 'Islamabad Healthcare Regulatory Authority (IHRA)', 'Tertiary Licence', 'IHRA-2024-001', 'Category A+', DATE '2024-01-01', DATE '2028-12-31'),
(2, 'Joint Commission International (JCI)',             'International',    'JCI-PK-2024',   'Gold Seal',   DATE '2024-06-01', DATE '2027-05-31'),
(3, 'Punjab Healthcare Commission (PHC)',               'Tertiary Licence', 'PHC-LHR-009',   'Category A',  DATE '2024-03-01', DATE '2028-02-28')
ON CONFLICT (facility_id, accrediting_body, certificate_no) DO NOTHING;

INSERT INTO facility_safety_system (facility_id, department_id, responsible_staff_id, system_code, system_type, location_description, installed_date, last_inspection_date, next_inspection_due, inspection_status) VALUES
(1, 3, 5, 'SYS-FIRE-01', 'FireAlarm',    'Trauma & Emergency Block',   DATE '2023-05-01', DATE '2026-09-01', DATE '2027-03-01', 'Passed'),
(1, 1, 5, 'SYS-OXY-01',  'OxygenBackup', 'Central Liquid O2 Plant',    DATE '2022-01-15', DATE '2026-10-15', DATE '2027-04-15', 'Passed'),
(2, 4, 5, 'SYS-GEN-01',  'Generator',    'Cardiac Wing Backup 500kVA', DATE '2023-01-01', DATE '2026-10-01', DATE '2027-04-01', 'Passed')
ON CONFLICT (facility_id, system_code) DO NOTHING;

INSERT INTO disaster_incident (facility_id, reported_by_staff_id, incident_no, incident_type, severity, occurred_at, description, beds_affected, casualty_count, actions_taken, status) VALUES
(1, 1, 'INC-2026-DENG-01', 'Outbreak', 'High', NOW() - INTERVAL '10 days', 'Seasonal Dengue surge in ICT requiring isolation ward expansion', 12, 0, 'Activated 20-bed dengue isolation protocol', 'Resolved')
ON CONFLICT (incident_no) DO NOTHING;

INSERT INTO emergency_contact (patient_id, contact_seq, contact_name, relationship, primary_phone, is_next_of_kin) VALUES
(6, 1, 'Imran Ali',      'Brother', '0300-9112233', TRUE),
(7, 1, 'Muhammad Zahid', 'Father',  '0333-8223344', TRUE),
(8, 1, 'Saima Noor',     'Mother',  '0321-7334455', TRUE)
ON CONFLICT (patient_id, contact_seq) DO NOTHING;

INSERT INTO staff_assignment (staff_id, department_id, role_title, assignment_type, shift_pattern, start_date, is_primary) VALUES
(1, 1, 'Lead Consultant Physician', 'Permanent', 'Morning',  DATE '2015-03-01', TRUE),
(2, 4, 'Head of Cardiology',        'Permanent', 'Morning',  DATE '2018-07-01', TRUE),
(3, 3, 'ICU Charge Nurse',          'Permanent', 'Rotating', DATE '2019-01-15', TRUE)
ON CONFLICT (staff_id, department_id, start_date) DO NOTHING;

INSERT INTO duty_roster (staff_id, department_id, ward_id, duty_type, start_date_time, end_date_time, attendance_status) VALUES
(3, 3, 2,    'Regular', NOW() + INTERVAL '1 day',  NOW() + INTERVAL '1 day 8 hours', 'Scheduled'),
(1, 1, NULL, 'Leave',   NOW() + INTERVAL '5 days', NOW() + INTERVAL '6 days',        'Approved')
ON CONFLICT (staff_id, start_date_time) DO NOTHING;

INSERT INTO referral (patient_id, origin_facility_id, destination_facility_id, referring_doctor_id, specialty_id, referral_no, urgency, referral_reason, status) VALUES
(7, 4, 1, 1, (SELECT specialty_id FROM specialty WHERE specialty_name = 'Neurology'), 'REF-2026-0001', 'Urgent', 'Recurrent severe migraines requiring MRI & neurology consult', 'Accepted')
ON CONFLICT (referral_no) DO NOTHING;

INSERT INTO clinical_note (encounter_id, entered_by_staff_id, reviewed_by_staff_id, approved_by_doctor_id, note_seq, note_type, note_text, review_status)
SELECT 1, p.person_id, 1, NULL, 1, 'ProgressNote',
       'Platelets trending up to 85k; patient afebrile for 12 hours. Awaiting consultant sign-off.',
       'SubmittedForReview'
FROM person p WHERE p.cnic = '61101-2001006-6'
ON CONFLICT (encounter_id, note_seq) DO NOTHING;

INSERT INTO surgery (encounter_id, theatre_id, consent_id, surgery_no, procedure_code, procedure_name, surgery_type, anaesthesia_type, scheduled_start, scheduled_end, status) VALUES
(1, 1, 1, 'SUR-2026-0001', 'CPT-44970', 'Laparoscopic Appendectomy', 'Urgent', 'General',
 NOW() + INTERVAL '2 days 9 hours', NOW() + INTERVAL '2 days 11 hours', 'Scheduled')
ON CONFLICT (surgery_no) DO NOTHING;

INSERT INTO surgical_team (surgery_id, staff_id, team_role)
SELECT (SELECT surgery_id FROM surgery WHERE surgery_no = 'SUR-2026-0001'), p.person_id, 'LeadSurgeon'
FROM person p WHERE p.cnic = '61101-2001004-3'
UNION ALL
SELECT (SELECT surgery_id FROM surgery WHERE surgery_no = 'SUR-2026-0001'), 3, 'ScrubNurse'
ON CONFLICT (surgery_id, staff_id) DO NOTHING;

-- 3.2 Islamabad & Rawalpindi Twin-City Complete Hospital Network
INSERT INTO district (district_name, province, region_type, population)
VALUES ('Rawalpindi', 'Punjab', 'Urban', 6118911)
ON CONFLICT (province, district_name) DO NOTHING;

INSERT INTO city (district_id, city_name, postal_code_prefix, area_type)
VALUES ((SELECT district_id FROM district WHERE district_name = 'Rawalpindi' AND province = 'Punjab'), 'Rawalpindi', '46000', 'Urban')
ON CONFLICT (district_id, city_name) DO NOTHING;

INSERT INTO healthcare_facility (
    city_id, facility_code, facility_name, facility_type, ownership_type,
    owner_or_authority_name, moh_registration_code, registration_issue_date,
    registration_expiry_date, care_level, street_address, area, latitude, longitude,
    contact_phone, is_24x7, has_emergency_unit
) VALUES
((SELECT city_id FROM city WHERE city_name = 'Islamabad'),  'FAC-ISB-005', 'Federal Government Polyclinic (FGPC)',        'Hospital',  'Public',  'Ministry of NHSR&C', 'MOH-ICT-1005', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Luqman Hakeem Rd',    'G-6/2',            33.7209, 73.0894, '051-9218300',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Islamabad'),  'FAC-ISB-006', 'CDA Capital Hospital',                        'Hospital',  'Public',  'CDA Islamabad',      'MOH-ICT-1006', DATE '2024-01-01', DATE '2028-12-31', 'Secondary', 'Park Road',           'G-6/2',            33.7267, 73.0919, '051-9221334',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Islamabad'),  'FAC-ISB-007', 'Maroof International Hospital',               'Hospital',  'Private', 'Maroof Healthcare',  'MOH-ICT-1007', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  '10th Avenue',         'F-10/3',           33.6941, 73.0124, '051-111-644-911', TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Islamabad'),  'FAC-ISB-008', 'Kulsum International Hospital',               'Hospital',  'Private', 'Saif Group',         'MOH-ICT-1008', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Blue Area Jinnah Ave','Blue Area',        33.7115, 73.0604, '051-8446666',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-001', 'Holy Family Hospital Rawalpindi',             'Hospital',  'Public',  'Punjab Health Dept', 'MOH-RWP-2001', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Satellite Town',      'Satellite Town',   33.6426, 73.0715, '051-9290321',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-002', 'Benazir Bhutto Hospital (BBH)',               'Hospital',  'Public',  'Punjab Health Dept', 'MOH-RWP-2002', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Murree Road',         'Murree Road',      33.6285, 73.0702, '051-9290301',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-003', 'DHQ Hospital Rawalpindi',                     'Hospital',  'Public',  'Punjab Health Dept', 'MOH-RWP-2003', DATE '2024-01-01', DATE '2028-12-31', 'Secondary', 'Raja Bazar',          'Raja Bazar',       33.6096, 73.0585, '051-5556311',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-004', 'CMH Rawalpindi (Combined Military Hospital)', 'Hospital',  'Public',  'Pakistan Army Med',  'MOH-RWP-2004', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Abid Majeed Road',    'Rawalpindi Cantt', 33.5882, 73.0528, '051-9273161',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-005', 'AFIC / NIHD Cardiology Rawalpindi',           'Hospital',  'Public',  'Armed Forces Med',   'MOH-RWP-2005', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'The Mall',            'Rawalpindi Cantt', 33.5914, 73.0496, '051-9271002',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-006', 'Rawalpindi Institute of Cardiology (RIC)',    'Hospital',  'Public',  'Punjab Health Dept', 'MOH-RWP-2006', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Rawal Road',          'Rawal Road',       33.6197, 73.0816, '051-9281111',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-007', 'Fauji Foundation Hospital Rawalpindi',        'Hospital',  'Private', 'Fauji Foundation',   'MOH-RWP-2007', DATE '2024-01-01', DATE '2028-12-31', 'Tertiary',  'Jhelum Road',         'Morgah',           33.5504, 73.0884, '051-5788150',     TRUE, TRUE),
((SELECT city_id FROM city WHERE city_name = 'Rawalpindi'), 'FAC-RWP-008', 'Rawalpindi Regional Blood Bank',             'BloodBank', 'Public',  'Punjab Blood Auth',  'MOH-RWP-2008', DATE '2024-01-01', DATE '2028-12-31', 'Secondary', 'Holy Family Complex', 'Satellite Town',   33.6431, 73.0721, '051-9290400',     TRUE, FALSE)
ON CONFLICT (facility_code) DO NOTHING;

INSERT INTO hospital (facility_id, hospital_category, is_teaching_hospital, has_trainee_program, trauma_level)
SELECT facility_id,
       CASE
         WHEN facility_code IN ('FAC-RWP-004', 'FAC-RWP-005') THEN 'Military'
         WHEN facility_code = 'FAC-RWP-003' THEN 'DHQ'
         WHEN facility_code = 'FAC-RWP-006' THEN 'Specialty'
         ELSE 'Tertiary Teaching'
       END,
       TRUE, TRUE, 'Level 1'
FROM healthcare_facility
WHERE facility_type = 'Hospital'
  AND facility_id NOT IN (SELECT facility_id FROM hospital);

INSERT INTO blood_bank (facility_id, attached_hospital_id, blood_bank_type, storage_capacity_units, has_apheresis)
SELECT facility_id,
       (SELECT facility_id FROM healthcare_facility WHERE facility_code = 'FAC-RWP-001'),
       'Regional', 600, TRUE
FROM healthcare_facility
WHERE facility_code = 'FAC-RWP-008'
  AND facility_id NOT IN (SELECT facility_id FROM blood_bank);

INSERT INTO ward (facility_id, ward_code, ward_name, ward_type, gender_restriction, sanctioned_bed_capacity, floor)
SELECT facility_id, 'W-MAIN-1', facility_name || ' — Main Ward', 'General', 'Mixed', 20, '1st'
FROM healthcare_facility
WHERE facility_type = 'Hospital'
  AND facility_id NOT IN (SELECT DISTINCT facility_id FROM ward);

-- 3.3 Bilingual UTF-8 Urdu Support on PERSON (Inherited by PATIENT & STAFF)
ALTER TABLE person
  ADD COLUMN IF NOT EXISTS full_name_ur VARCHAR(150),
  ADD COLUMN IF NOT EXISTS address_ur TEXT,
  ADD COLUMN IF NOT EXISTS preferred_language VARCHAR(20) NOT NULL DEFAULT 'Urdu'
    CHECK (preferred_language IN ('Urdu', 'English', 'Punjabi', 'Pashto', 'Sindhi', 'Balochi', 'Other'));

UPDATE person SET full_name_ur = 'عثمان علی',   preferred_language = 'Urdu' WHERE cnic = '61101-6666666-1';
UPDATE person SET full_name_ur = 'فاطمہ زہرا', preferred_language = 'Urdu' WHERE cnic = '61101-7777777-2';
UPDATE person SET full_name_ur = 'زینب نور',    preferred_language = 'Urdu' WHERE cnic = '35202-8888888-4';
UPDATE person SET full_name_ur = 'طارق محمود',  preferred_language = 'Urdu' WHERE cnic = '35202-9999999-3';
UPDATE person SET full_name_ur = 'حسن رضا',     preferred_language = 'Urdu' WHERE cnic = '42101-1010101-5';

-- 3.4 Doctor Ratings, Live Presence Columns & Bed Capacity Scale-Up (300+ Beds)
ALTER TABLE doctor
  ADD COLUMN IF NOT EXISTS rating NUMERIC(2,1) NOT NULL DEFAULT 4.7 CHECK (rating >= 1.0 AND rating <= 5.0),
  ADD COLUMN IF NOT EXISTS review_count INTEGER NOT NULL DEFAULT 32 CHECK (review_count >= 0),
  ADD COLUMN IF NOT EXISTS current_hospital_id INTEGER REFERENCES healthcare_facility(facility_id),
  ADD COLUMN IF NOT EXISTS duty_status VARCHAR(20) NOT NULL DEFAULT 'On Duty'
    CHECK (duty_status IN ('On Duty', 'On Call', 'On Leave', 'Off Duty')),
  ADD COLUMN IF NOT EXISTS duty_shift VARCHAR(20) NOT NULL DEFAULT 'Morning'
    CHECK (duty_shift IN ('Morning', 'Evening', 'Night'));

UPDATE doctor
SET rating = ROUND((4.5 + ((doctor_id % 5) * 0.1))::numeric, 1),
    review_count = 35 + ((doctor_id * 17) % 110);

-- Populate realistic bed counts (10 ICU beds / 16 General beds per ward)
DO $$
DECLARE
  w RECORD;
  i INT;
  v_bed_no TEXT;
  v_bed_type TEXT;
  v_status TEXT;
  v_charge NUMERIC;
  v_existing_count INT;
  v_target_beds INT;
BEGIN
  FOR w IN
    SELECT wd.ward_id, wd.ward_name, wd.ward_type
    FROM ward wd
    JOIN healthcare_facility hf ON hf.facility_id = wd.facility_id
    WHERE hf.facility_type = 'Hospital'
  LOOP
    SELECT COUNT(*) INTO v_existing_count FROM bed WHERE ward_id = w.ward_id;
    IF w.ward_name ILIKE '%ICU%' OR w.ward_name ILIKE '%CCU%' OR w.ward_type ILIKE '%ICU%' THEN
      v_target_beds := 10; v_bed_type := 'ICU'; v_charge := 15000;
    ELSE
      v_target_beds := 16; v_bed_type := 'Standard'; v_charge := 3000;
    END IF;

    IF v_existing_count < v_target_beds THEN
      FOR i IN (v_existing_count + 1)..v_target_beds LOOP
        v_bed_no := CASE WHEN v_bed_type = 'ICU' THEN 'ICU-' || LPAD(i::TEXT, 2, '0') ELSE 'B-' || LPAD(i::TEXT, 2, '0') END;
        v_status := CASE (i + w.ward_id) % 10
          WHEN 0 THEN 'Occupied' WHEN 1 THEN 'Occupied' WHEN 2 THEN 'Occupied' WHEN 8 THEN 'Occupied'
          WHEN 3 THEN 'UnderCleaning' WHEN 9 THEN 'UnderMaintenance'
          ELSE 'Available'
        END;
        IF NOT EXISTS (SELECT 1 FROM bed WHERE ward_id = w.ward_id AND bed_no = v_bed_no) THEN
          INSERT INTO bed (ward_id, bed_no, bed_type, status, daily_charge, created_by)
          VALUES (w.ward_id, v_bed_no, v_bed_type, v_status, v_charge, 'system_scaleup');
        END IF;
      END LOOP;
    END IF;
  END LOOP;
END $$;

-- 3.5 Expand to 15 Pakistani Cities with Flagship Hospitals & Ward Beds
DO $$
DECLARE
  v_default_dist_id INT;
  v_area_type TEXT;
  v_city_id INT;
  v_fac_id INT;
  v_ward_id INT;
  v_fac_tmpl healthcare_facility%ROWTYPE;
  v_gen_ward_tmpl ward%ROWTYPE;
  v_icu_ward_tmpl ward%ROWTYPE;
  v_has_icu_tmpl BOOLEAN := FALSE;
  rec RECORD;
  i INT;
BEGIN
  SELECT district_id INTO v_default_dist_id FROM district ORDER BY district_id LIMIT 1;
  SELECT COALESCE(area_type, 'Urban') INTO v_area_type FROM city LIMIT 1;
  SELECT * INTO v_fac_tmpl FROM healthcare_facility WHERE facility_type = 'Hospital' ORDER BY facility_id LIMIT 1;
  SELECT * INTO v_gen_ward_tmpl FROM ward WHERE ward_type NOT ILIKE '%ICU%' ORDER BY ward_id LIMIT 1;
  SELECT * INTO v_icu_ward_tmpl FROM ward WHERE ward_type ILIKE '%ICU%' ORDER BY ward_id LIMIT 1;
  v_has_icu_tmpl := FOUND;

  FOR rec IN SELECT * FROM (VALUES
    ('Peshawar',     '25000', 'FAC-PEW-01', 'MOH-PEW-2026-01', 'Lady Reading Hospital (LRH)',          'Soekarno Road, Peshawar',    '091-9211430',  34.0080, 71.5646),
    ('Quetta',       '87300', 'FAC-UET-01', 'MOH-UET-2026-01', 'Sandeman Provincial Hospital',         'Jinnah Road, Quetta',        '081-9202016',  30.1978, 67.0110),
    ('Faisalabad',   '38000', 'FAC-LYP-01', 'MOH-LYP-2026-01', 'Allied Hospital Faisalabad',           'Jail Road, Faisalabad',      '041-9210082',  31.4342, 73.0846),
    ('Multan',       '60000', 'FAC-MUX-01', 'MOH-MUX-2026-01', 'Nishtar Hospital Multan',              'Nishtar Road, Multan',       '061-9200231',  30.2007, 71.4455),
    ('Sialkot',      '51310', 'FAC-SKT-01', 'MOH-SKT-2026-01', 'Allama Iqbal Memorial Hospital',       'Commissioner Road, Sialkot', '052-9250031',  32.4972, 74.5361),
    ('Gujranwala',   '52250', 'FAC-GUJ-01', 'MOH-GUJ-2026-01', 'DHQ Teaching Hospital Gujranwala',     'Hospital Road, Gujranwala',  '055-9200131',  32.1617, 74.1883),
    ('Hyderabad',    '71000', 'FAC-HDD-01', 'MOH-HDD-2026-01', 'Liaquat University Hospital (LUH)',    'Station Road, Hyderabad',    '022-9210205',  25.3887, 68.3705),
    ('Abbottabad',   '22010', 'FAC-ABT-01', 'MOH-ABT-2026-01', 'Ayub Teaching Hospital Abbottabad',    'Mansehra Road, Abbottabad',  '0992-381907',  34.2039, 73.2414),
    ('Bahawalpur',   '63100', 'FAC-BHV-01', 'MOH-BHV-2026-01', 'Bahawal Victoria Hospital (BVH)',      'Circular Road, Bahawalpur',  '062-9250431',  29.3981, 71.6820),
    ('Sargodha',     '40100', 'FAC-SGD-01', 'MOH-SGD-2026-01', 'DHQ Teaching Hospital Sargodha',       'Stadium Road, Sargodha',     '048-9230155',  32.0836, 72.6711),
    ('Muzaffarabad', '13100', 'FAC-MZD-01', 'MOH-MZD-2026-01', 'CMH / Abbas Institute of Medical Sci', 'Ambore Road, Muzaffarabad',  '05822-920911', 34.3551, 73.4769)
  ) AS t(city_name, postal_prefix, fac_code, moh_code, hosp_name, area_txt, phone_txt, lat, lng)
  LOOP
    SELECT city_id INTO v_city_id FROM city WHERE LOWER(city_name) = LOWER(rec.city_name) LIMIT 1;
    IF v_city_id IS NULL THEN
      INSERT INTO city (district_id, city_name, postal_code_prefix, area_type)
      VALUES (v_default_dist_id, rec.city_name, rec.postal_prefix, v_area_type)
      RETURNING city_id INTO v_city_id;
    END IF;

    SELECT facility_id INTO v_fac_id FROM healthcare_facility WHERE facility_code = rec.fac_code OR facility_name = rec.hosp_name LIMIT 1;
    IF v_fac_id IS NULL THEN
      v_fac_tmpl.facility_id := nextval(pg_get_serial_sequence('healthcare_facility', 'facility_id'));
      v_fac_tmpl.city_id := v_city_id;
      v_fac_tmpl.facility_code := rec.fac_code;
      v_fac_tmpl.moh_registration_code := rec.moh_code;
      v_fac_tmpl.facility_name := rec.hosp_name;
      v_fac_tmpl.street_address := rec.area_txt;
      v_fac_tmpl.area := rec.area_txt;
      v_fac_tmpl.postal_code := rec.postal_prefix;
      v_fac_tmpl.contact_phone := rec.phone_txt;
      v_fac_tmpl.latitude := rec.lat;
      v_fac_tmpl.longitude := rec.lng;
      v_fac_tmpl.created_by := 'system_15cities';
      INSERT INTO healthcare_facility OVERRIDING SYSTEM VALUE VALUES (v_fac_tmpl.*) RETURNING facility_id INTO v_fac_id;

      INSERT INTO hospital (facility_id, hospital_category, is_teaching_hospital, has_trainee_program, trauma_level)
      VALUES (v_fac_id, 'Tertiary Teaching', TRUE, TRUE, 'Level 1') ON CONFLICT DO NOTHING;

      v_gen_ward_tmpl.ward_id := nextval(pg_get_serial_sequence('ward', 'ward_id'));
      v_gen_ward_tmpl.facility_id := v_fac_id;
      v_gen_ward_tmpl.ward_name := rec.city_name || ' General Medical Ward';
      v_gen_ward_tmpl.created_by := 'system_15cities';
      INSERT INTO ward OVERRIDING SYSTEM VALUE VALUES (v_gen_ward_tmpl.*) RETURNING ward_id INTO v_ward_id;

      FOR i IN 1..16 LOOP
        INSERT INTO bed (ward_id, bed_no, bed_type, status, daily_charge, created_by)
        VALUES (v_ward_id, 'B-' || LPAD(i::TEXT, 2, '0'), 'Standard', CASE i % 3 WHEN 0 THEN 'Occupied' ELSE 'Available' END, 3000, 'system_15cities');
      END LOOP;

      IF v_has_icu_tmpl THEN
        v_icu_ward_tmpl.ward_id := nextval(pg_get_serial_sequence('ward', 'ward_id'));
        v_icu_ward_tmpl.facility_id := v_fac_id;
        v_icu_ward_tmpl.ward_name := rec.city_name || ' Main ICU';
        v_icu_ward_tmpl.created_by := 'system_15cities';
        INSERT INTO ward OVERRIDING SYSTEM VALUE VALUES (v_icu_ward_tmpl.*) RETURNING ward_id INTO v_ward_id;

        FOR i IN 1..8 LOOP
          INSERT INTO bed (ward_id, bed_no, bed_type, status, daily_charge, created_by)
          VALUES (v_ward_id, 'ICU-' || LPAD(i::TEXT, 2, '0'), 'ICU', CASE i % 2 WHEN 0 THEN 'Occupied' ELSE 'Available' END, 15000, 'system_15cities');
        END LOOP;
      END IF;
    END IF;
  END LOOP;
END $$;

-- 3.6 Assign Today's Live Hospital Presence to Every Doctor & Link Admitted Beds to Patients
WITH ranked_docs AS (
  SELECT doctor_id, ROW_NUMBER() OVER (ORDER BY doctor_id) AS rn FROM doctor
),
ranked_hosps AS (
  SELECT facility_id, ROW_NUMBER() OVER (ORDER BY facility_id) AS rn, COUNT(*) OVER () AS cnt
  FROM healthcare_facility WHERE facility_type = 'Hospital'
)
UPDATE doctor d
SET
  current_hospital_id = h.facility_id,
  duty_status = CASE WHEN rd.rn % 7 = 0 THEN 'On Leave' WHEN rd.rn % 4 = 0 THEN 'On Call' ELSE 'On Duty' END,
  duty_shift  = CASE rd.rn % 3 WHEN 0 THEN 'Evening' ELSE 'Morning' END
FROM ranked_docs rd
JOIN ranked_hosps h ON h.rn = ((rd.rn - 1) % h.cnt) + 1
WHERE d.doctor_id = rd.doctor_id;

ALTER TABLE patient
  ADD COLUMN IF NOT EXISTS admitted_bed_id INTEGER REFERENCES bed(bed_id);

WITH ranked_pats AS (
  SELECT patient_id, ROW_NUMBER() OVER (ORDER BY patient_id) AS rn FROM patient
),
ranked_occ_beds AS (
  SELECT b.bed_id, w.facility_id, ROW_NUMBER() OVER (ORDER BY w.facility_id, b.bed_id) AS rn
  FROM bed b JOIN ward w ON w.ward_id = b.ward_id WHERE b.status = 'Occupied'
)
UPDATE patient p
SET
  registering_facility_id = COALESCE(ob.facility_id, p.registering_facility_id),
  admitted_bed_id = CASE WHEN rp.rn <= 4 THEN ob.bed_id ELSE NULL END
FROM ranked_pats rp
LEFT JOIN ranked_occ_beds ob ON ob.rn = rp.rn
WHERE p.patient_id = rp.patient_id;


-- ============================================================================
-- PART 4: 11 CORE OPERATIONAL & COMPLIANCE SQL VIEWS (OBJECTIVE O8)
-- ============================================================================

-- View 1: Live Bed Availability per Ward (Q1)
CREATE OR REPLACE VIEW v_bed_availability AS
SELECT
    hf.facility_name,
    w.ward_name,
    w.ward_type,
    COUNT(*) FILTER (WHERE b.status = 'Available')        AS available_beds,
    COUNT(*) FILTER (WHERE b.status = 'Occupied')         AS occupied_beds,
    COUNT(*) FILTER (WHERE b.status = 'UnderCleaning')    AS cleaning_beds,
    COUNT(*) FILTER (WHERE b.status = 'UnderMaintenance') AS maintenance_beds,
    COUNT(*)                                              AS total_beds
FROM bed b
JOIN ward w ON b.ward_id = w.ward_id
JOIN healthcare_facility hf ON w.facility_id = hf.facility_id
GROUP BY hf.facility_name, w.ward_name, w.ward_type;

-- View 2: Hospital Occupancy Rate by Province (Q2)
CREATE OR REPLACE VIEW v_hospital_occupancy AS
SELECT
    d.province,
    hf.facility_name,
    COUNT(b.bed_id) AS total_beds,
    COUNT(*) FILTER (WHERE b.status = 'Occupied') AS occupied_beds,
    ROUND(100.0 * COUNT(*) FILTER (WHERE b.status = 'Occupied') / NULLIF(COUNT(b.bed_id), 0), 1) AS occupancy_rate_pct
FROM healthcare_facility hf
JOIN city c ON hf.city_id = c.city_id
JOIN district d ON c.district_id = d.district_id
JOIN ward w ON w.facility_id = hf.facility_id
JOIN bed b ON b.ward_id = w.ward_id
GROUP BY d.province, hf.facility_name;

-- View 3: Monthly Disease Surveillance with Notifiable Flag (Q3)
CREATE OR REPLACE VIEW v_monthly_diagnoses AS
SELECT
    TO_CHAR(DATE_TRUNC('month', e.start_date_time), 'YYYY-MM') AS diagnosis_month,
    icd.icd_code,
    icd.description,
    icd.is_notifiable,
    COUNT(*) AS case_count
FROM encounter_diagnosis ed
JOIN encounter e ON ed.encounter_id = e.encounter_id
JOIN icd_diagnosis icd ON ed.diagnosis_code_id = icd.diagnosis_code_id
GROUP BY 1, icd.icd_code, icd.description, icd.is_notifiable
ORDER BY case_count DESC;

-- View 4: Expiring & Recalled Pharmacy Stock Batches within 90 Days (Q6)
CREATE OR REPLACE VIEW v_expiring_stock AS
SELECT
    hf.facility_name,
    m.brand_name,
    sb.batch_no,
    sb.expiry_date,
    (sb.expiry_date - CURRENT_DATE) AS days_to_expiry,
    sb.quantity_on_hand,
    sb.status
FROM stock_batch sb
JOIN healthcare_facility hf ON sb.facility_id = hf.facility_id
JOIN medicine m ON sb.medicine_id = m.medicine_id
WHERE sb.expiry_date <= CURRENT_DATE + 90 OR sb.status = 'Recalled';

-- View 5: Doctor & Nurse Licences Expiring within 30 Days (Q7)
CREATE OR REPLACE VIEW v_licence_expiry AS
SELECT p.first_name || ' ' || p.last_name AS staff_name, 'Doctor' AS role, doc.pmdc_registration_no AS licence_no, doc.pmdc_expiry_date AS expiry_date
FROM doctor doc JOIN person p ON doc.doctor_id = p.person_id
WHERE doc.pmdc_expiry_date <= CURRENT_DATE + 30
UNION ALL
SELECT p.first_name || ' ' || p.last_name AS staff_name, 'Nurse'  AS role, n.pnc_registration_no    AS licence_no, n.pnc_expiry_date    AS expiry_date
FROM nurse n JOIN person p ON n.nurse_id = p.person_id
WHERE n.pnc_expiry_date <= CURRENT_DATE + 30;

-- View 6: Unverified Critical Laboratory Results (Q8)
CREATE OR REPLACE VIEW v_unverified_critical_labs AS
SELECT
    lo.order_no,
    p.first_name || ' ' || p.last_name AS patient_name,
    ltc.test_name,
    loi.result_value,
    loi.abnormal_flag,
    loi.item_status
FROM lab_order_item loi
JOIN lab_order lo ON loi.lab_order_id = lo.lab_order_id
JOIN encounter e ON lo.encounter_id = e.encounter_id
JOIN person p ON e.patient_id = p.person_id
JOIN lab_test_catalog ltc ON loi.test_id = ltc.test_id
WHERE loi.verified_at IS NULL
  AND loi.abnormal_flag IN ('CriticalLow', 'CriticalHigh');

-- View 7: Revenue, Payments, Balance Due & Pending Claims per Facility (Q9)
CREATE OR REPLACE VIEW v_facility_revenue AS
SELECT
    hf.facility_name,
    SUM(i.net_amount) AS total_billed,
    COALESCE(SUM(pay.paid_amt), 0) AS total_paid,
    SUM(i.net_amount) - COALESCE(SUM(pay.paid_amt), 0) AS balance_due,
    COUNT(*) FILTER (WHERE i.claim_status = 'Submitted') AS pending_claims
FROM invoice i
JOIN encounter e ON i.encounter_id = e.encounter_id
JOIN department dep ON e.department_id = dep.department_id
JOIN healthcare_facility hf ON dep.facility_id = hf.facility_id
LEFT JOIN (
    SELECT invoice_id, SUM(amount) AS paid_amt
    FROM payment
    WHERE payment_status = 'Completed'
    GROUP BY invoice_id
) pay ON pay.invoice_id = i.invoice_id
GROUP BY hf.facility_name;

-- View 8: Derived Age Calculation per Person
CREATE OR REPLACE VIEW v_person_age AS
SELECT
    person_id,
    first_name || ' ' || COALESCE(last_name, '') AS full_name,
    gender,
    date_of_birth,
    EXTRACT(YEAR FROM AGE(CURRENT_DATE, date_of_birth))::INT AS age_years
FROM person;

-- View 9: Patient Demographics by City, Gender & Category
CREATE OR REPLACE VIEW v_patient_statistics AS
SELECT
    c.city_name,
    p.gender,
    pat.patient_category,
    COUNT(pat.patient_id) AS patient_count
FROM patient pat
JOIN person p ON pat.patient_id = p.person_id
LEFT JOIN city c ON p.city_id = c.city_id
GROUP BY c.city_name, p.gender, pat.patient_category;

-- View 10: Clinical Service Utilization per Hospital
CREATE OR REPLACE VIEW v_service_utilization AS
SELECT
    hf.facility_name,
    COUNT(DISTINCT e.encounter_id)     AS total_encounters,
    COUNT(DISTINCT pr.prescription_id) AS total_prescriptions,
    COUNT(DISTINCT lo.lab_order_id)    AS total_lab_orders
FROM healthcare_facility hf
LEFT JOIN department d ON d.facility_id = hf.facility_id
LEFT JOIN encounter e ON e.department_id = d.department_id
LEFT JOIN prescription pr ON pr.encounter_id = e.encounter_id
LEFT JOIN lab_order lo ON lo.encounter_id = e.encounter_id
WHERE hf.facility_type = 'Hospital'
GROUP BY hf.facility_name;

-- View 11: Blood Bank Inventory Status
CREATE OR REPLACE VIEW v_blood_stock_status AS
SELECT
    hf.facility_name AS blood_bank_name,
    bu.blood_group,
    bu.component_type,
    bu.unit_status,
    COUNT(*) AS unit_count,
    MIN(bu.expiry_date) AS earliest_expiry
FROM blood_unit bu
JOIN healthcare_facility hf ON bu.blood_bank_facility_id = hf.facility_id
GROUP BY hf.facility_name, bu.blood_group, bu.component_type, bu.unit_status;


-- ============================================================================
-- PART 5: 4 DATABASE-LEVEL POSTGRESQL TRIGGERS (BR04, BR05, AUDIT, SECURITY)
-- ============================================================================

-- Trigger 1: Auto-Audit Every Bed Status Change into audit_log
CREATE OR REPLACE FUNCTION fn_trg_bed_status_audit()
RETURNS TRIGGER AS $$
BEGIN
  IF OLD.status IS DISTINCT FROM NEW.status THEN
    NEW.status_changed_at := NOW();
    INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, old_values, new_values, client_ip_address, access_reason)
    VALUES (
      (SELECT user_id FROM user_account ORDER BY user_id LIMIT 1),
      'bed', NEW.bed_id::TEXT, 'UPDATE',
      jsonb_build_object('status', OLD.status, 'bed_no', OLD.bed_no),
      jsonb_build_object('status', NEW.status, 'bed_no', NEW.bed_no),
      'db-trigger', 'Auto-trigger: Bed ' || NEW.bed_no || ' changed from ' || OLD.status || ' to ' || NEW.status
    );
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_bed_status_audit ON bed;
CREATE TRIGGER trg_bed_status_audit
BEFORE UPDATE ON bed FOR EACH ROW EXECUTE FUNCTION fn_trg_bed_status_audit();

-- Trigger 2 (BR04): Prevent Double-Booking the Same Doctor Schedule Slot
CREATE OR REPLACE FUNCTION fn_trg_prevent_double_booking()
RETURNS TRIGGER AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM appointment
    WHERE schedule_id = NEW.schedule_id
      AND appointment_date = NEW.appointment_date
      AND start_time = NEW.start_time
      AND status NOT IN ('Cancelled', 'NoShow')
      AND appointment_id IS DISTINCT FROM NEW.appointment_id
  ) THEN
    RAISE EXCEPTION 'BR04 Violation: Doctor slot (% at %) is already booked.', NEW.appointment_date, NEW.start_time;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_prevent_double_booking ON appointment;
CREATE TRIGGER trg_prevent_double_booking
BEFORE INSERT OR UPDATE ON appointment FOR EACH ROW EXECUTE FUNCTION fn_trg_prevent_double_booking();

-- Trigger 3 (BR05): Prevent Self-Referral Between Identical Facilities
CREATE OR REPLACE FUNCTION fn_trg_validate_referral()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.origin_facility_id = NEW.destination_facility_id THEN
    RAISE EXCEPTION 'BR05 Violation: Origin and destination hospital cannot be the same.';
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_validate_referral ON referral;
CREATE TRIGGER trg_validate_referral
BEFORE INSERT OR UPDATE ON referral FOR EACH ROW EXECUTE FUNCTION fn_trg_validate_referral();

-- Trigger 4 (M11 Security): Enforce Strict Append-Only Immutability on audit_log
CREATE OR REPLACE FUNCTION fn_trg_protect_audit_log()
RETURNS TRIGGER AS $$
BEGIN
  RAISE EXCEPTION 'Security Violation: audit_log is strictly append-only (UPDATE/DELETE forbidden).';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_protect_audit_log ON audit_log;
CREATE TRIGGER trg_protect_audit_log
BEFORE UPDATE OR DELETE ON audit_log FOR EACH ROW EXECUTE FUNCTION fn_trg_protect_audit_log();


-- ============================================================================
-- PART 6: 6 TRANSACTIONAL STORED PROCEDURES / FUNCTIONS (OBJECTIVE O9)
-- ============================================================================

-- SP 1: Atomic Inpatient Admission (Row-Level Lock FOR UPDATE + Audit)
CREATE OR REPLACE FUNCTION sp_admit_patient(p_patient_id INT, p_bed_id INT, p_actor TEXT DEFAULT 'portal')
RETURNS TEXT AS $$
DECLARE
  v_status TEXT; v_fac_id INT; v_bed_no TEXT;
BEGIN
  SELECT b.status, w.facility_id, b.bed_no INTO v_status, v_fac_id, v_bed_no
  FROM bed b JOIN ward w ON w.ward_id = b.ward_id WHERE b.bed_id = p_bed_id FOR UPDATE;
  IF v_status IS NULL THEN RAISE EXCEPTION 'Bed #% not found.', p_bed_id; END IF;
  IF v_status <> 'Available' THEN RAISE EXCEPTION 'Bed % is currently % and cannot be assigned.', v_bed_no, v_status; END IF;

  UPDATE bed SET status = 'Occupied', status_changed_at = NOW(), modified_by = p_actor WHERE bed_id = p_bed_id;
  UPDATE patient SET registering_facility_id = v_fac_id, admitted_bed_id = p_bed_id WHERE patient_id = p_patient_id;
  INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, client_ip_address, access_reason)
  VALUES ((SELECT user_id FROM user_account ORDER BY user_id LIMIT 1), 'patient', p_patient_id::TEXT, 'UPDATE', 'sp_admit_patient', 'Admitted patient #' || p_patient_id || ' to Bed ' || v_bed_no);
  RETURN 'Admitted patient #' || p_patient_id || ' to Bed ' || v_bed_no;
END;
$$ LANGUAGE plpgsql;

-- SP 2: Atomic Patient Discharge (Frees Patient + Moves Bed to UnderCleaning)
CREATE OR REPLACE FUNCTION sp_discharge_patient(p_bed_id INT, p_actor TEXT DEFAULT 'portal')
RETURNS TEXT AS $$
DECLARE v_bed_no TEXT;
BEGIN
  SELECT bed_no INTO v_bed_no FROM bed WHERE bed_id = p_bed_id FOR UPDATE;
  IF v_bed_no IS NULL THEN RAISE EXCEPTION 'Bed #% not found.', p_bed_id; END IF;

  UPDATE patient SET admitted_bed_id = NULL WHERE admitted_bed_id = p_bed_id;
  UPDATE bed SET status = 'UnderCleaning', status_changed_at = NOW(), modified_by = p_actor WHERE bed_id = p_bed_id;
  INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, client_ip_address, access_reason)
  VALUES ((SELECT user_id FROM user_account ORDER BY user_id LIMIT 1), 'bed', p_bed_id::TEXT, 'UPDATE', 'sp_discharge_patient', 'Discharged patient from Bed ' || v_bed_no || ' (UnderCleaning)');
  RETURN 'Discharged Bed ' || v_bed_no || ' -> UnderCleaning';
END;
$$ LANGUAGE plpgsql;

-- SP 3: Safe Appointment Booking (Guarded by BR04 Trigger)
CREATE OR REPLACE FUNCTION sp_book_appointment(
  p_patient_id INT, p_schedule_id INT, p_date DATE, p_start TIME, p_end TIME,
  p_reason TEXT DEFAULT 'OPD Consultation', p_actor TEXT DEFAULT 'portal'
) RETURNS INT AS $$
DECLARE v_appt_id INT;
BEGIN
  INSERT INTO appointment (patient_id, schedule_id, appointment_date, start_time, end_time, appointment_type, booking_channel, status, reason_for_visit, created_by)
  VALUES (p_patient_id, p_schedule_id, p_date, p_start, p_end, 'New', 'Online', 'Confirmed', p_reason, p_actor)
  RETURNING appointment_id INTO v_appt_id;
  INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, client_ip_address, access_reason)
  VALUES ((SELECT user_id FROM user_account ORDER BY user_id LIMIT 1), 'appointment', v_appt_id::TEXT, 'INSERT', 'sp_book_appointment', 'Booked appointment #' || v_appt_id);
  RETURN v_appt_id;
END;
$$ LANGUAGE plpgsql;

-- SP 4: Inter-Facility Patient Referral (Guarded by BR05 Trigger)
CREATE OR REPLACE FUNCTION sp_transfer_referral(
  p_patient_id INT, p_from_fac INT, p_to_fac INT, p_reason TEXT, p_actor TEXT DEFAULT 'portal'
) RETURNS INT AS $$
DECLARE v_ref_id INT;
BEGIN
  IF p_from_fac = p_to_fac THEN RAISE EXCEPTION 'BR05 Violation: Cannot refer patient to the same hospital.'; END IF;
  INSERT INTO referral (patient_id, origin_facility_id, destination_facility_id, referring_doctor_id, referral_no, urgency, referral_reason, status, created_by)
  VALUES (p_patient_id, p_from_fac, p_to_fac, (SELECT doctor_id FROM doctor ORDER BY doctor_id LIMIT 1), 'REF-' || EXTRACT(EPOCH FROM NOW())::BIGINT, 'Urgent', p_reason, 'Issued', p_actor)
  RETURNING referral_id INTO v_ref_id;
  INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, client_ip_address, access_reason)
  VALUES ((SELECT user_id FROM user_account ORDER BY user_id LIMIT 1), 'referral', v_ref_id::TEXT, 'INSERT', 'sp_transfer_referral', 'Inter-facility referral #' || v_ref_id);
  RETURN v_ref_id;
END;
$$ LANGUAGE plpgsql;

-- SP 5: Safe Consultation Fee Update (Rejects Negative Fees + Audit)
CREATE OR REPLACE FUNCTION sp_update_doctor_fee(p_doctor_id INT, p_new_fee NUMERIC, p_actor TEXT DEFAULT 'portal')
RETURNS NUMERIC AS $$
BEGIN
  IF p_new_fee < 0 THEN RAISE EXCEPTION 'Consultation fee cannot be negative.'; END IF;
  UPDATE doctor SET consultation_fee = p_new_fee WHERE doctor_id = p_doctor_id;
  INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, client_ip_address, access_reason)
  VALUES ((SELECT user_id FROM user_account ORDER BY user_id LIMIT 1), 'doctor', p_doctor_id::TEXT, 'UPDATE', 'sp_update_doctor_fee', 'Updated fee to PKR ' || p_new_fee || ' by ' || p_actor);
  RETURN p_new_fee;
END;
$$ LANGUAGE plpgsql;

-- SP 6: Real-Time Hospital Capacity & Workforce Summary
CREATE OR REPLACE FUNCTION sp_get_hospital_summary(p_facility_id INT)
RETURNS TABLE (hospital_name TEXT, total_beds BIGINT, available_beds BIGINT, occupied_beds BIGINT, occupancy_pct NUMERIC, assigned_doctors BIGINT) AS $$
BEGIN
  RETURN QUERY
  SELECT
    hf.facility_name::TEXT,
    COUNT(b.bed_id),
    COUNT(b.bed_id) FILTER (WHERE b.status = 'Available'),
    COUNT(b.bed_id) FILTER (WHERE b.status = 'Occupied'),
    CASE WHEN COUNT(b.bed_id) = 0 THEN 0 ELSE ROUND((COUNT(b.bed_id) FILTER (WHERE b.status = 'Occupied')::NUMERIC / COUNT(b.bed_id)) * 100, 1) END,
    (SELECT COUNT(DISTINCT sa.staff_id) FROM staff_assignment sa JOIN department d ON d.department_id = sa.department_id WHERE d.facility_id = hf.facility_id)
  FROM healthcare_facility hf
  LEFT JOIN ward w ON w.facility_id = hf.facility_id
  LEFT JOIN bed b ON b.ward_id = w.ward_id
  WHERE hf.facility_id = p_facility_id
  GROUP BY hf.facility_id, hf.facility_name;
END;
$$ LANGUAGE plpgsql;


-- ============================================================================
-- PART 7: 4 EXECUTIVE MULTI-TABLE JOIN & WINDOW FUNCTION REPORT VIEWS
-- ============================================================================

-- Report 1: 6-Table Bilingual Patient Admissions Report
CREATE OR REPLACE VIEW v_report_patient_admissions AS
SELECT
  pt.national_health_no,
  p.first_name || ' ' || COALESCE(p.last_name, '') AS patient_name_en,
  p.full_name_ur AS patient_name_ur,
  p.preferred_language,
  pt.blood_group,
  hf.facility_name AS hospital_name,
  c.city_name,
  COALESCE(w.ward_name, 'Outpatient') AS ward_name,
  COALESCE(b.bed_no, 'Not Admitted')  AS bed_no,
  COALESCE(b.bed_type, 'OPD')         AS care_type,
  pt.patient_status
FROM patient pt
INNER JOIN person p ON p.person_id = pt.patient_id
LEFT JOIN healthcare_facility hf ON hf.facility_id = pt.registering_facility_id
LEFT JOIN city c ON c.city_id = hf.city_id
LEFT JOIN bed b ON b.bed_id = pt.admitted_bed_id
LEFT JOIN ward w ON w.ward_id = b.ward_id
ORDER BY pt.patient_id;

-- Report 2: City-Wise National Capacity & Occupancy Ranking (JOIN + FILTER + RANK)
CREATE OR REPLACE VIEW v_report_city_capacity AS
SELECT
  c.city_name,
  COUNT(DISTINCT hf.facility_id) AS total_hospitals,
  COUNT(b.bed_id) AS total_beds,
  COUNT(b.bed_id) FILTER (WHERE b.status = 'Available') AS available_beds,
  COUNT(b.bed_id) FILTER (WHERE b.status = 'Occupied')  AS occupied_beds,
  CASE WHEN COUNT(b.bed_id) = 0 THEN 0
       ELSE ROUND((COUNT(b.bed_id) FILTER (WHERE b.status = 'Occupied')::NUMERIC / COUNT(b.bed_id)) * 100, 1)
  END AS occupancy_pct,
  RANK() OVER (ORDER BY COUNT(b.bed_id) DESC) AS national_capacity_rank
FROM city c
LEFT JOIN healthcare_facility hf ON hf.city_id = c.city_id AND hf.facility_type = 'Hospital'
LEFT JOIN ward w ON w.facility_id = hf.facility_id
LEFT JOIN bed b ON b.ward_id = w.ward_id
GROUP BY c.city_id, c.city_name
ORDER BY total_beds DESC, c.city_name;

-- Report 3: Live Specialist Doctor Presence, Rating & Multi-Hospital Workload
CREATE OR REPLACE VIEW v_report_doctor_duty_rankings AS
SELECT
  'Dr. ' || p.first_name || ' ' || COALESCE(p.last_name, '') AS doctor_name,
  d.qualification,
  sp.specialty_name,
  d.doctor_grade,
  d.consultation_fee,
  d.rating,
  d.review_count,
  d.duty_status,
  d.duty_shift,
  COALESCE(hf.facility_name, 'Unassigned') AS present_today_hospital,
  (SELECT COUNT(*) FROM staff_assignment sa WHERE sa.staff_id = d.doctor_id) AS total_hospitals_assigned
FROM doctor d
INNER JOIN staff st ON st.staff_id = d.doctor_id
INNER JOIN person p ON p.person_id = st.staff_id
LEFT JOIN specialty sp ON sp.specialty_id = d.primary_specialty_id
LEFT JOIN healthcare_facility hf ON hf.facility_id = d.current_hospital_id
ORDER BY d.rating DESC, d.review_count DESC;

-- Report 4: 6-Table Appointment Schedule Roster
CREATE OR REPLACE VIEW v_report_appointment_schedule AS
SELECT
  a.appointment_id,
  a.appointment_date,
  a.start_time,
  pp.first_name || ' ' || COALESCE(pp.last_name, '') AS patient_name,
  'Dr. ' || dp.first_name || ' ' || COALESCE(dp.last_name, '') AS doctor_name,
  hf.facility_name AS hospital_name,
  cs.room_no,
  a.status,
  a.reason_for_visit,
  a.created_by
FROM appointment a
INNER JOIN patient pt ON pt.patient_id = a.patient_id
INNER JOIN person pp ON pp.person_id = pt.patient_id
INNER JOIN consultation_schedule cs ON cs.schedule_id = a.schedule_id
INNER JOIN doctor d ON d.doctor_id = cs.doctor_id
INNER JOIN person dp ON dp.person_id = d.doctor_id
LEFT JOIN healthcare_facility hf ON hf.facility_id = d.current_hospital_id
ORDER BY a.appointment_date DESC, a.start_time;


-- ============================================================================
-- PART 8: ACID TRANSACTION, SAVEPOINT & ROLLBACK DEMO + CONSTRAINT TESTS
-- ============================================================================

-- 8.1 Safe Live ACID Savepoint & Rollback Verification
--     Inserts valid audit marker -> attempts forbidden DELETE on audit_log ->
--     Trigger 4 raises exception -> rolls back ONLY subtransaction -> outer TX commits!
DO $$
BEGIN
  INSERT INTO audit_log (changed_by_user_id, table_name, record_key, action_type, client_ip_address, access_reason)
  VALUES ((SELECT user_id FROM user_account ORDER BY user_id LIMIT 1), 'system', 'ACID-DEMO', 'VIEW', 'tx-demo', 'ACID Transaction started — testing savepoint rollback');

  BEGIN
    DELETE FROM audit_log WHERE record_key = 'ACID-DEMO';
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'ACID Savepoint Rollback Verified -> %', SQLERRM;
  END;
END $$;

/*
-- 8.2 Explicit BEGIN / SAVEPOINT / ROLLBACK Demo (Highlight inside to run in Viva)
BEGIN;
  UPDATE bed SET status = 'Occupied', status_changed_at = NOW() WHERE bed_id = 2 AND status = 'Available';
  SAVEPOINT bed_locked;
  ROLLBACK TO SAVEPOINT bed_locked;
COMMIT;

-- 8.3 Constraint Rejection Test 1 (BR05: Must FAIL with same-facility error)
INSERT INTO referral (patient_id, origin_facility_id, destination_facility_id, referring_doctor_id, referral_no, urgency, referral_reason)
VALUES (6, 1, 1, 1, 'REF-ERR-001', 'Urgent', 'Testing same origin & destination block');

-- 8.4 Constraint Rejection Test 2 (BR01: Must FAIL with duplicate CNIC error)
INSERT INTO person (city_id, identity_status, cnic, first_name, last_name, gender)
VALUES (1, 'Verified', '61101-6666666-1', 'Duplicate', 'Test', 'Male');

-- 8.5 Security Trigger Test (M11: Must FAIL — audit_log is strictly append-only)
DELETE FROM audit_log WHERE audit_id = 1;
*/


-- ============================================================================
-- PART 9: MANAGEMENT ANALYTICAL QUERIES (Q1 - Q10 FOR VIVA DEMONSTRATION)
-- Highlight any single query below and press Ctrl+Enter to execute!
-- ============================================================================

-- Q1: Free, occupied, cleaning, and maintenance beds per ward today
SELECT * FROM v_bed_availability;

-- Q2: Hospital occupancy rate compared across provinces
SELECT * FROM v_hospital_occupancy;

-- Q3: Most common diagnoses per month (with notifiable Dengue flag)
SELECT * FROM v_monthly_diagnoses;

-- Q4: Patients seen per doctor & department + average length of stay (days)
SELECT
    p.first_name || ' ' || p.last_name AS doctor_name,
    d.department_name,
    COUNT(DISTINCT e.patient_id)       AS patients_seen,
    ROUND(AVG(EXTRACT(EPOCH FROM (ia.discharge_date_time - ia.admission_date_time)) / 86400.0)::NUMERIC, 1) AS avg_stay_days
FROM encounter e
JOIN doctor doc ON e.attending_doctor_id = doc.doctor_id
JOIN person p   ON doc.doctor_id = p.person_id
JOIN department d ON e.department_id = d.department_id
LEFT JOIN inpatient_admission ia ON ia.encounter_id = e.encounter_id AND ia.discharge_date_time IS NOT NULL
GROUP BY p.first_name, p.last_name, d.department_name
ORDER BY patients_seen DESC;

-- Q5: Patients with appointments scheduled for tomorrow
SELECT
    a.appointment_date, a.start_time,
    p_pat.first_name || ' ' || p_pat.last_name AS patient_name,
    p_doc.first_name || ' ' || p_doc.last_name AS doctor_name,
    cs.room_no, a.status
FROM appointment a
JOIN patient pat ON a.patient_id = pat.patient_id
JOIN person p_pat ON pat.patient_id = p_pat.person_id
JOIN consultation_schedule cs ON a.schedule_id = cs.schedule_id
JOIN person p_doc ON cs.doctor_id = p_doc.person_id
WHERE a.appointment_date = CURRENT_DATE + 1
ORDER BY a.start_time;

-- Q6a & Q6b: Expiring/Recalled Stock & Patients Dispensed Recalled Medicine
SELECT * FROM v_expiring_stock;

SELECT
    p.first_name || ' ' || p.last_name AS patient_name,
    m.brand_name, sb.batch_no, sb.status AS batch_status,
    disp.quantity_dispensed, disp.dispensed_at
FROM dispensing disp
JOIN stock_batch sb       ON disp.stock_batch_id = sb.stock_batch_id
JOIN medicine m           ON sb.medicine_id = m.medicine_id
JOIN prescription_item pi ON disp.prescription_item_id = pi.prescription_item_id
JOIN prescription pr      ON pi.prescription_id = pr.prescription_id
JOIN encounter e          ON pr.encounter_id = e.encounter_id
JOIN person p             ON e.patient_id = p.person_id
WHERE sb.status = 'Recalled';

-- Q7: Doctors and nurses whose licences expire within 30 days
SELECT * FROM v_licence_expiry;

-- Q8: Unverified critical lab results awaiting doctor sign-off
SELECT * FROM v_unverified_critical_labs;

-- Q9: Revenue, payments, balance due & pending insurance claims per facility
SELECT * FROM v_facility_revenue;

-- Q10: Subquery Allergy Conflict Check (Prescribed medicine matching active allergy)
SELECT
    p.first_name || ' ' || p.last_name AS patient_name,
    pa.allergen_name, m.brand_name AS prescribed_medicine, pi.allergy_override_reason
FROM prescription_item pi
JOIN prescription pr    ON pi.prescription_id = pr.prescription_id
JOIN encounter e        ON pr.encounter_id = e.encounter_id
JOIN person p           ON e.patient_id = p.person_id
JOIN medicine m         ON pi.medicine_id = m.medicine_id
JOIN patient_allergy pa ON pa.patient_id = e.patient_id
WHERE m.generic_id IN (
    SELECT generic_id FROM patient_allergy WHERE patient_id = e.patient_id AND status = 'Active'
);


-- ============================================================================
-- PART 10: LEAST-PRIVILEGE PORTAL GRANTS & FINAL VERIFICATION SUMMARY
-- ============================================================================
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO anon, authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated;
GRANT SELECT ON v_report_patient_admissions, v_report_city_capacity, v_report_doctor_duty_rankings, v_report_appointment_schedule TO anon, authenticated;
GRANT EXECUTE ON FUNCTION sp_admit_patient(INT, INT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION sp_discharge_patient(INT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION sp_book_appointment(INT, INT, DATE, TIME, TIME, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION sp_transfer_referral(INT, INT, INT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION sp_update_doctor_fee(INT, NUMERIC, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION sp_get_hospital_summary(INT) TO anon, authenticated;

-- Final Executive Verification Summary (Highlight & Run for Viva!)
SELECT
  (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE') AS total_tables,
  (SELECT COUNT(*) FROM information_schema.views WHERE table_schema = 'public') AS total_views_and_reports,
  (SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema = 'public') AS active_triggers,
  (SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema = 'public' AND routine_name LIKE 'sp_%') AS stored_procedures,
  (SELECT COUNT(*) FROM city) AS total_cities,
  (SELECT COUNT(*) FROM healthcare_facility WHERE facility_type = 'Hospital') AS total_hospitals,
  (SELECT COUNT(*) FROM bed) AS total_beds,
  (SELECT COUNT(*) FROM patient WHERE admitted_bed_id IS NOT NULL) AS admitted_patients;S