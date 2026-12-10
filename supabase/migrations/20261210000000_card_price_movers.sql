-- 價格漲跌榜：比較每張卡「最新價」跟「N 天前當時的最新價」，回傳漲幅或跌幅最大的卡。
-- 執行方式：Supabase Dashboard -> SQL Editor -> 貼上整份執行（冪等，可重複執行）。
--
-- * 基準價 = created_at <= now() - p_days 的最後一筆；N 天前還沒有報價的新卡不列入。
-- * p_min_price 濾掉基準價太低的卡：10 円漲到 30 円就是 +200%，不濾的話榜上全是雜卡。
-- * 只回傳 card_id 和價格，卡片本身由 App 用既有的 cardSelectColumns 再查一次，
--   卡片欄位就不用在這裡跟 UACard 各維護一份。

-- 兩個 DISTINCT ON (card_id) ... ORDER BY card_id, created_at DESC 都靠這個索引
CREATE INDEX IF NOT EXISTS idx_price_history_card_created
  ON price_history (card_id, created_at DESC);

DROP FUNCTION IF EXISTS public.card_price_movers(integer, boolean, integer, numeric);

CREATE OR REPLACE FUNCTION public.card_price_movers(
  p_days integer DEFAULT 7,
  p_rising boolean DEFAULT true,
  p_limit integer DEFAULT 50,
  p_min_price numeric DEFAULT 100
)
RETURNS TABLE (card_id integer, old_price real, new_price real, change_pct numeric)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  WITH latest AS (
    SELECT DISTINCT ON (ph.card_id) ph.card_id AS cid, ph.price_jpy
    FROM price_history ph
    ORDER BY ph.card_id, ph.created_at DESC
  ),
  base AS (
    SELECT DISTINCT ON (ph.card_id) ph.card_id AS cid, ph.price_jpy
    FROM price_history ph
    WHERE ph.created_at <= now() - make_interval(days => greatest(p_days, 1))
    ORDER BY ph.card_id, ph.created_at DESC
  ),
  diff AS (
    SELECT l.cid, b.price_jpy AS old_p, l.price_jpy AS new_p,
           ((l.price_jpy - b.price_jpy) / b.price_jpy * 100)::numeric AS pct
    FROM latest l
    JOIN base b ON b.cid = l.cid
    WHERE b.price_jpy >= p_min_price
  )
  SELECT d.cid, d.old_p, d.new_p, round(d.pct, 1)
  FROM diff d
  WHERE CASE WHEN p_rising THEN d.pct > 0 ELSE d.pct < 0 END
  ORDER BY CASE WHEN p_rising THEN -d.pct ELSE d.pct END, d.cid
  LIMIT least(greatest(p_limit, 1), 100);
$$;

-- anon key 打包在 App 裡：只開給 authenticated（App 的匿名登入也算）
REVOKE ALL ON FUNCTION public.card_price_movers(integer, boolean, integer, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.card_price_movers(integer, boolean, integer, numeric) TO authenticated;

NOTIFY pgrst, 'reload config';
