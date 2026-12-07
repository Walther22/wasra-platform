-- WASPS Supabase structure (no data), exported 7 December 2026 for reference.
-- NOT a migration: do not run. Hard-coded member numbers have been removed.

-- WARNING: This schema is for context only and is not meant to be run.
-- Table order and constraints may not be valid for execution.

CREATE TABLE public.user_profiles (
  user_id uuid NOT NULL,
  display_name text NOT NULL,
  role text NOT NULL DEFAULT 'sign_in'::text CHECK (role = ANY (ARRAY['admin'::text, 'organiser'::text, 'sign_in'::text, 'read_only'::text])),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT user_profiles_pkey PRIMARY KEY (user_id),
  CONSTRAINT user_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id)
);
CREATE TABLE public.members (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  wasra_number integer NOT NULL UNIQUE CHECK (wasra_number > 0),
  first_name text NOT NULL,
  surname text NOT NULL,
  preferred_name text,
  firearms_authority text,
  firearms_authority_status text NOT NULL DEFAULT 'unknown'::text CHECK (firearms_authority_status = ANY (ARRAY['recorded'::text, 'collect'::text, 'not_required'::text, 'unknown'::text])),
  date_of_birth date,
  membership_type text,
  is_active boolean NOT NULL DEFAULT true,
  is_junior boolean NOT NULL DEFAULT false,
  can_be_official boolean NOT NULL DEFAULT true,
  fixed_bay smallint CHECK (fixed_bay IS NULL OR fixed_bay >= 1 AND fixed_bay <= 99),
  notes text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  club text NOT NULL DEFAULT 'WASPS'::text,
  CONSTRAINT members_pkey PRIMARY KEY (id)
);
CREATE TABLE public.member_credentials (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  member_id bigint NOT NULL,
  credential_type text NOT NULL DEFAULT 'wasra_card'::text CHECK (credential_type = ANY (ARRAY['wasra_card'::text, 'barcode'::text, 'manual'::text])),
  credential_value text NOT NULL UNIQUE,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT member_credentials_pkey PRIMARY KEY (id),
  CONSTRAINT member_credentials_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.members(id)
);
CREATE TABLE public.membership_periods (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  member_id bigint NOT NULL,
  membership_year text NOT NULL,
  membership_type text,
  entry_date date,
  renewal_status text NOT NULL DEFAULT 'unknown'::text CHECK (renewal_status = ANY (ARRAY['current'::text, 'renewal_required'::text, 'new_member'::text, 'not_member'::text, 'unknown'::text])),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  membership_category text NOT NULL DEFAULT 'wasps_member'::text CHECK (membership_category = ANY (ARRAY['wasps_member'::text, 'associate'::text, 'association_shooter'::text])),
  championship_eligible boolean NOT NULL DEFAULT false,
  may_shoot boolean NOT NULL DEFAULT true,
  fee_paid boolean NOT NULL DEFAULT false,
  fee_paid_date date,
  notes text,
  CONSTRAINT membership_periods_pkey PRIMARY KEY (id),
  CONSTRAINT membership_periods_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.members(id)
);
CREATE TABLE public.events (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  event_date date NOT NULL UNIQUE,
  name text,
  status text NOT NULL DEFAULT 'draft'::text CHECK (status = ANY (ARRAY['draft'::text, 'open'::text, 'finalised'::text, 'archived'::text])),
  sign_in_open boolean NOT NULL DEFAULT false,
  is_test boolean NOT NULL DEFAULT false,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  finalised_at timestamp with time zone,
  event_type text NOT NULL DEFAULT 'weekly_competition'::text CHECK (event_type = ANY (ARRAY['weekly_competition'::text, 'friday_competition'::text, 'special_competition'::text, 'practice'::text, 'test'::text])),
  description text,
  start_time time without time zone,
  end_time time without time zone,
  calendar_status text NOT NULL DEFAULT 'scheduled'::text CHECK (calendar_status = ANY (ARRAY['scheduled'::text, 'open'::text, 'closed'::text, 'finalised'::text, 'cancelled'::text])),
  is_active_event boolean NOT NULL DEFAULT false,
  nominations_required boolean NOT NULL DEFAULT true,
  assignments_required boolean NOT NULL DEFAULT true,
  assignments_imported boolean NOT NULL DEFAULT false,
  volunteers_imported boolean NOT NULL DEFAULT false,
  allow_walk_ins boolean NOT NULL DEFAULT true,
  allow_visitors boolean NOT NULL DEFAULT true,
  discipline text,
  competition_reference text,
  location_name text,
  detail_count smallint NOT NULL DEFAULT 4 CHECK (detail_count >= 1 AND detail_count <= 20),
  calendar_source text NOT NULL DEFAULT 'manual'::text CHECK (calendar_source = ANY (ARRAY['manual'::text, 'calendar_csv'::text, 'recurring'::text, 'assignment_import'::text])),
  external_event_key text,
  assignment_source_name text,
  assignment_imported_at timestamp with time zone,
  assignment_imported_by uuid,
  opened_by uuid,
  opened_at timestamp with time zone,
  closed_by uuid,
  closed_at timestamp with time zone,
  finalised_by uuid,
  entries_open boolean NOT NULL DEFAULT true,
  CONSTRAINT events_pkey PRIMARY KEY (id),
  CONSTRAINT events_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id),
  CONSTRAINT events_assignment_imported_by_fkey FOREIGN KEY (assignment_imported_by) REFERENCES auth.users(id),
  CONSTRAINT events_opened_by_fkey FOREIGN KEY (opened_by) REFERENCES auth.users(id),
  CONSTRAINT events_closed_by_fkey FOREIGN KEY (closed_by) REFERENCES auth.users(id),
  CONSTRAINT events_finalised_by_fkey FOREIGN KEY (finalised_by) REFERENCES auth.users(id)
);
CREATE TABLE public.class_mappings (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  source_shooting_class text NOT NULL,
  shooting_class text NOT NULL,
  distance text NOT NULL,
  fkcid integer NOT NULL,
  mcid integer NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT class_mappings_pkey PRIMARY KEY (id)
);
CREATE TABLE public.import_column_mappings (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  source_column text NOT NULL UNIQUE,
  destination_field text,
  is_required boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  CONSTRAINT import_column_mappings_pkey PRIMARY KEY (id)
);
CREATE TABLE public.weekly_entries (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  event_id bigint NOT NULL,
  member_id bigint,
  source_booking_id text,
  source_ticket_number text,
  entry_name text NOT NULL,
  first_name_snapshot text,
  surname_snapshot text,
  wasra_number_snapshot integer,
  firearms_authority_snapshot text,
  target_type text NOT NULL CHECK (target_type = ANY (ARRAY['E'::text, 'P'::text])),
  distance text NOT NULL,
  class_mapping_id bigint,
  shooting_class_snapshot text,
  position text,
  championship_score_eligible boolean NOT NULL DEFAULT false,
  entry_type text NOT NULL DEFAULT 'booking'::text CHECK (entry_type = ANY (ARRAY['booking'::text, 'late_entry'::text, 'visitor'::text, 'historical'::text])),
  volunteer_preference text,
  sharing_with_text text,
  sharing_partner_entry_id bigint,
  attendance_status text NOT NULL DEFAULT 'expected'::text CHECK (attendance_status = ANY (ARRAY['expected'::text, 'signed_in'::text, 'withdrawn'::text, 'no_show'::text, 'did_not_start'::text])),
  import_row_number integer,
  import_warning text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  weid integer,
  CONSTRAINT weekly_entries_pkey PRIMARY KEY (id),
  CONSTRAINT weekly_entries_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id),
  CONSTRAINT weekly_entries_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.members(id),
  CONSTRAINT weekly_entries_class_mapping_id_fkey FOREIGN KEY (class_mapping_id) REFERENCES public.class_mappings(id),
  CONSTRAINT weekly_entries_sharing_partner_entry_id_fkey FOREIGN KEY (sharing_partner_entry_id) REFERENCES public.weekly_entries(id)
);
CREATE TABLE public.bay_assignments (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  weekly_entry_id bigint NOT NULL,
  detail_number smallint NOT NULL CHECK (detail_number >= 1 AND detail_number <= 4),
  bay_number smallint NOT NULL CHECK (bay_number >= 1 AND bay_number <= 99),
  assignment_type text NOT NULL DEFAULT 'automatic'::text CHECK (assignment_type = ANY (ARRAY['automatic'::text, 'fixed'::text, 'shared'::text, 'manual'::text])),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT bay_assignments_pkey PRIMARY KEY (id),
  CONSTRAINT bay_assignments_weekly_entry_id_fkey FOREIGN KEY (weekly_entry_id) REFERENCES public.weekly_entries(id)
);
CREATE TABLE public.volunteer_assignments (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  event_id bigint NOT NULL,
  detail_number smallint NOT NULL CHECK (detail_number >= 1 AND detail_number <= 4),
  role text NOT NULL,
  member_id bigint,
  weekly_entry_id bigint,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT volunteer_assignments_pkey PRIMARY KEY (id),
  CONSTRAINT volunteer_assignments_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id),
  CONSTRAINT volunteer_assignments_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.members(id),
  CONSTRAINT volunteer_assignments_weekly_entry_id_fkey FOREIGN KEY (weekly_entry_id) REFERENCES public.weekly_entries(id)
);
CREATE TABLE public.event_sign_ins (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  event_id bigint NOT NULL,
  weekly_entry_id bigint,
  member_id bigint,
  status text NOT NULL DEFAULT 'signed_in'::text CHECK (status = ANY (ARRAY['signed_in'::text, 'attendance_only'::text, 'late_entry'::text, 'visitor'::text, 'withdrawn'::text, 'no_show'::text, 'cancelled'::text])),
  scanned_value text,
  signed_in_at timestamp with time zone NOT NULL DEFAULT now(),
  signed_in_by uuid,
  warning_code text,
  warning_acknowledged_at timestamp with time zone,
  warning_acknowledged_by uuid,
  notes text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT event_sign_ins_pkey PRIMARY KEY (id),
  CONSTRAINT event_sign_ins_warning_acknowledged_by_fkey FOREIGN KEY (warning_acknowledged_by) REFERENCES auth.users(id),
  CONSTRAINT event_sign_ins_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.members(id),
  CONSTRAINT event_sign_ins_signed_in_by_fkey FOREIGN KEY (signed_in_by) REFERENCES auth.users(id),
  CONSTRAINT event_sign_ins_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id),
  CONSTRAINT event_sign_ins_weekly_entry_id_fkey FOREIGN KEY (weekly_entry_id) REFERENCES public.weekly_entries(id)
);
CREATE TABLE public.event_visitors (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  event_id bigint NOT NULL,
  full_name text NOT NULL,
  date_of_birth date,
  firearms_authority text,
  firearms_authority_status text NOT NULL DEFAULT 'unknown'::text CHECK (firearms_authority_status = ANY (ARRAY['recorded'::text, 'collect'::text, 'declaration'::text, 'not_required'::text, 'unknown'::text])),
  wapol_declaration_completed boolean NOT NULL DEFAULT false,
  host_member_id bigint,
  assigned_bay smallint CHECK (assigned_bay IS NULL OR assigned_bay >= 1 AND assigned_bay <= 99),
  signed_in_at timestamp with time zone NOT NULL DEFAULT now(),
  signed_in_by uuid,
  notes text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  visitor_id bigint,
  CONSTRAINT event_visitors_pkey PRIMARY KEY (id),
  CONSTRAINT event_visitors_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id),
  CONSTRAINT event_visitors_host_member_id_fkey FOREIGN KEY (host_member_id) REFERENCES public.members(id),
  CONSTRAINT event_visitors_signed_in_by_fkey FOREIGN KEY (signed_in_by) REFERENCES auth.users(id),
  CONSTRAINT event_visitors_visitor_id_fkey FOREIGN KEY (visitor_id) REFERENCES public.visitors(id)
);
CREATE TABLE public.import_batches (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  event_id bigint,
  source_filename text NOT NULL,
  status text NOT NULL DEFAULT 'processing'::text CHECK (status = ANY (ARRAY['processing'::text, 'review'::text, 'completed'::text, 'failed'::text])),
  imported_rows integer NOT NULL DEFAULT 0,
  warning_rows integer NOT NULL DEFAULT 0,
  rejected_rows integer NOT NULL DEFAULT 0,
  imported_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  completed_at timestamp with time zone,
  CONSTRAINT import_batches_pkey PRIMARY KEY (id),
  CONSTRAINT import_batches_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id),
  CONSTRAINT import_batches_imported_by_fkey FOREIGN KEY (imported_by) REFERENCES auth.users(id)
);
CREATE TABLE public.import_issues (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  import_batch_id uuid NOT NULL,
  source_row_number integer,
  severity text NOT NULL CHECK (severity = ANY (ARRAY['warning'::text, 'error'::text])),
  issue_code text NOT NULL,
  field_name text,
  source_value text,
  message text NOT NULL,
  resolved_at timestamp with time zone,
  resolved_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT import_issues_pkey PRIMARY KEY (id),
  CONSTRAINT import_issues_import_batch_id_fkey FOREIGN KEY (import_batch_id) REFERENCES public.import_batches(id),
  CONSTRAINT import_issues_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES auth.users(id)
);
CREATE TABLE public.member_import_staging (
  new_mem_id text,
  full_name text,
  first_name text,
  surname text,
  fal text,
  imported_at timestamp with time zone NOT NULL DEFAULT now(),
  processed_at timestamp with time zone,
  import_status text,
  import_message text
);
CREATE TABLE public.membership_review_staging (
  member_number text,
  first_name text,
  surname text,
  previous_membership text,
  current_membership text,
  current_entry_date text,
  renewed text,
  imported_at timestamp with time zone NOT NULL DEFAULT now(),
  processed_at timestamp with time zone,
  import_status text,
  import_message text
);
CREATE TABLE public.open_competitors (
  competitor_id uuid NOT NULL DEFAULT gen_random_uuid(),
  wasra_number text UNIQUE,
  competitor_name text NOT NULL,
  club_name text,
  email text,
  phone text,
  active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT open_competitors_pkey PRIMARY KEY (competitor_id)
);
CREATE TABLE public.visitors (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  temporary_number text NOT NULL DEFAULT next_visitor_number() UNIQUE CHECK (temporary_number ~ '^V[0-9]{5,}$'::text),
  first_name text NOT NULL,
  surname text NOT NULL,
  date_of_birth date,
  firearms_authority text,
  firearms_authority_status text NOT NULL DEFAULT 'unknown'::text CHECK (firearms_authority_status = ANY (ARRAY['recorded'::text, 'declaration'::text, 'collect'::text, 'not_required'::text, 'unknown'::text])),
  declaration_received boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  notes text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT visitors_pkey PRIMARY KEY (id),
  CONSTRAINT visitors_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id)
);
CREATE TABLE public.clubs (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  club_name text NOT NULL UNIQUE,
  CONSTRAINT clubs_pkey PRIMARY KEY (id)
);
CREATE TABLE public.championship_scores (
  id bigint NOT NULL DEFAULT nextval('championship_scores_id_seq'::regclass),
  season integer NOT NULL,
  wasra_number integer NOT NULL,
  member_name text,
  class_name text NOT NULL,
  distance text NOT NULL CHECK (distance = ANY (ARRAY['50m'::text, '90m'::text])),
  night date NOT NULL,
  detail integer NOT NULL CHECK (detail >= 1 AND detail <= 4),
  score numeric NOT NULL,
  inners integer,
  source_scid integer,
  weid integer,
  loaded_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT championship_scores_pkey PRIMARY KEY (id)
);
CREATE TABLE public.championship_loads (
  id bigint NOT NULL DEFAULT nextval('championship_loads_id_seq'::regclass),
  season integer NOT NULL,
  loaded_at timestamp with time zone NOT NULL DEFAULT now(),
  loaded_by uuid,
  row_count integer NOT NULL,
  last_night date,
  note text,
  CONSTRAINT championship_loads_pkey PRIMARY KEY (id)
);
CREATE TABLE public.entry_submissions (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  event_id bigint NOT NULL,
  submitted_at timestamp with time zone NOT NULL DEFAULT now(),
  member_id bigint,
  wasra_number integer,
  is_visitor boolean NOT NULL DEFAULT false,
  first_name text NOT NULL,
  surname text NOT NULL,
  target_type text NOT NULL CHECK (target_type = ANY (ARRAY['Electronic'::text, 'Paper'::text])),
  distance text NOT NULL,
  shooting_class text NOT NULL,
  position text NOT NULL DEFAULT ''::text,
  volunteer_role text,
  sharing_with text,
  CONSTRAINT entry_submissions_pkey PRIMARY KEY (id),
  CONSTRAINT entry_submissions_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id)
);
CREATE TABLE public.member_accounts (
  user_id uuid NOT NULL,
  wasra_number integer NOT NULL UNIQUE,
  member_id bigint,
  linked_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT member_accounts_pkey PRIMARY KEY (user_id),
  CONSTRAINT member_accounts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id)
);
CREATE TABLE public.member_portal_allowlist (
  wasra_number integer NOT NULL,
  note text,
  CONSTRAINT member_portal_allowlist_pkey PRIMARY KEY (wasra_number)
);
CREATE TABLE public.member_invites (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  wasra_number integer NOT NULL UNIQUE,
  member_id bigint,
  email text NOT NULL,
  status text NOT NULL DEFAULT 'pending'::text CHECK (status = ANY (ARRAY['pending'::text, 'sent'::text, 'failed'::text, 'skipped'::text])),
  message text,
  user_id uuid,
  loaded_at timestamp with time zone NOT NULL DEFAULT now(),
  sent_at timestamp with time zone,
  send_count integer NOT NULL DEFAULT 0,
  CONSTRAINT member_invites_pkey PRIMARY KEY (id)
);
CREATE TABLE public.scores (
  id bigint NOT NULL DEFAULT nextval('scores_id_seq'::regclass),
  event_id bigint NOT NULL,
  weekly_entry_id bigint NOT NULL,
  detail smallint NOT NULL CHECK (detail >= 1 AND detail <= 4),
  score numeric NOT NULL CHECK (score >= 0::numeric AND score <= 1000::numeric),
  inners integer CHECK (inners IS NULL OR inners >= 0 AND inners <= 200),
  source text NOT NULL CHECK (source = ANY (ARRAY['meyton'::text, 'manual'::text, 'access'::text])),
  meyton_list text,
  shot_at timestamp with time zone,
  entered_by uuid,
  entered_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT scores_pkey PRIMARY KEY (id),
  CONSTRAINT scores_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id),
  CONSTRAINT scores_weekly_entry_id_fkey FOREIGN KEY (weekly_entry_id) REFERENCES public.weekly_entries(id)
);
CREATE TABLE public.score_seasons (
  season integer NOT NULL,
  starts_on date NOT NULL,
  ends_on date NOT NULL,
  best_50m integer NOT NULL DEFAULT 10,
  best_90m integer NOT NULL DEFAULT 5,
  CONSTRAINT score_seasons_pkey PRIMARY KEY (season)
);