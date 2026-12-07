# Database checks

Run against an empty local Postgres 16 (not Supabase):

1. `supabase_stub.sql`: stand-ins for Supabase's roles and `auth` schema.
2. `wasra_one_sample_data.sql`: made-up `ClubT`, `memberT` and `PaidT` rows, including messy values.
3. Every file in `../migrations`, in order (twice, to prove re-running is safe).
4. `select platform.copy_from_wasra_one();` twice: the second run should change nothing.
5. `001_security_checks.sql`: who can see and change what.
