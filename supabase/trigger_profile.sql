-- Trigger pour créer automatiquement un profil après l'inscription
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, nom)
  values (
    new.id,
    new.email,
    new.raw_user_meta_data ->> 'nom'
  );
  return new;
end;
$$ language plpgsql security definer;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();
