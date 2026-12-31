-- 對戰紀錄補上「對手牌組」與「先攻／後攻」，兩個都選填。
-- 執行方式：Supabase Dashboard -> SQL Editor -> 貼上整份執行（冪等，可重複執行）。
--
-- opponent_deck_name 只存名稱快照，不連 recommended_decks：對手的牌組可以自由輸入，
-- 推薦牌組之後改名或下架也不影響歷史紀錄。
-- went_first 從記錄者（player）的角度存：true = 先攻、false = 後攻、null = 沒填。
--
-- RLS 不用改：新欄位沿用 match_records 既有的 policy（記錄者可讀寫，對手唯讀）。
alter table public.match_records add column if not exists opponent_deck_name text;
alter table public.match_records add column if not exists went_first boolean;

notify pgrst, 'reload schema';
