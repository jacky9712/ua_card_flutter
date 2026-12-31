-- 推薦牌組補上「跟上一次 Tier 表相比的變動」與資料日期，給 App 顯示 NEW／↑／↓。
-- 執行方式：Supabase Dashboard -> SQL Editor -> 貼上整份執行（冪等，可重複執行）。
--
-- 內容由 ua_card_py 更新上位牌組時一起寫入，來源是 torecards 自己標示的升降，
-- 不是拿我們資料庫的舊資料比（以前沒收錄的牌組不等於環境上的新牌組）。
--
-- RLS 不用改：recommended_decks 只有公開讀取的 policy，新欄位沿用。
alter table public.recommended_decks add column if not exists tier_change text;
alter table public.recommended_decks add column if not exists previous_tier text;
alter table public.recommended_decks add column if not exists tier_as_of date;

alter table public.recommended_decks drop constraint if exists recommended_decks_tier_change_check;
alter table public.recommended_decks add constraint recommended_decks_tier_change_check
  check (tier_change in ('new', 'up', 'down'));

notify pgrst, 'reload schema';
