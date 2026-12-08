begin;

truncate table public.measurements restart identity;

alter table public.measurements
drop column if exists solar_radiation;

commit;
