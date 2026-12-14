-- Private storage bucket for licence and car registration photos and its access rules:
-- a student can upload only to their own folder and only administrators can read the files.

do $$
begin
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    raise notice 'UJ Ride: this database has no Supabase Storage, the document bucket was skipped';
    return;
  end if;

  execute $sql$
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('driver-documents', 'driver-documents', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do update
      set public = false,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types
  $sql$;

  execute 'drop policy if exists "ujr documents upload" on storage.objects';
  execute $sql$
    create policy "ujr documents upload" on storage.objects
      for insert to authenticated
      with check (
        bucket_id = 'driver-documents'
        and array_length(storage.foldername(name), 1) = 1
        and (storage.foldername(name))[1] in ('licences', 'registrations')
        and storage.filename(name) like public.current_student_id() || '-%'
      )
  $sql$;

  execute 'drop policy if exists "ujr documents read" on storage.objects';
  execute $sql$
    create policy "ujr documents read" on storage.objects
      for select to authenticated
      using (
        bucket_id = 'driver-documents'
        and (
          storage.filename(name) like public.current_student_id() || '-%'
          or public.current_admin_id() is not null
        )
      )
  $sql$;
end $$;
