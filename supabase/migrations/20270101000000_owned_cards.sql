-- 使用者持有的卡片張數，給 App 算「已有幾張、補齊要多少錢」。
-- 執行方式：Supabase Dashboard -> SQL Editor -> 貼上整份執行（冪等，可重複執行）。
--
-- 用卡號（card_number）而不是 cards.id：同一個卡號有普通、平行等多個版本，
-- 組牌時哪個版本都能用，所以張數以卡號合計。
-- 只有正式帳號會用到這張表；匿名使用者的紀錄存在手機上（跟牌組一樣）。
create table if not exists public.owned_cards (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  card_number text not null,
  quantity integer not null check (quantity between 1 and 99),
  primary key (user_id, card_number)
);

alter table public.owned_cards enable row level security;

revoke all on table public.owned_cards from public, anon;
grant select, insert, update, delete on table public.owned_cards to authenticated;

drop policy if exists "Users manage their own owned cards" on public.owned_cards;
create policy "Users manage their own owned cards" on public.owned_cards
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

notify pgrst, 'reload schema';
