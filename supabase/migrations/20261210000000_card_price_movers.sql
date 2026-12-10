-- 價格漲跌榜：比較每張卡「最新價」跟「N 天前當時的最新價」，一次回傳漲幅前 N 跟跌幅前 N。
-- 執行方式：Supabase Dashboard -> SQL Editor -> 貼上整份執行（冪等，可重複執行）。
--
-- * 基準價 = created_at <= now() - p_days 的最後一筆；N 天前還沒有報價的新卡不列入。
-- * p_min_price 濾掉基準價太低的卡：10 円漲到 30 円就是 +200%，不濾的話榜上全是雜卡。
-- * 只回傳 card_id 和價格，卡片本身由 App 用既有的 cardSelectColumns 再查一次，
--   卡片欄位就不用在這裡跟 UACard 各維護一份。
-- * 每張卡用 LATERAL ... ORDER BY created_at DESC LIMIT 1 走下面的索引各查兩次，
--   不用 DISTINCT ON 把整張 price_history 掃過排序（歷史越多越慢）。
--   漲跌兩榜共用同一次計算，App 只要打一次 RPC。

CREATE INDEX IF NOT EXISTS idx_price_history_card_created
  ON price_history (card_id, created_at DESC);

-- 第一版（分開查漲/跌）的簽名
DROP FUNCTION IF EXISTS public.card_price_movers(integer, boolean, integer, numeric);
DROP FUNCTION IF EXISTS public.card_price_movers(integer, integer, numeric);

CREATE OR REPLACE FUNCTION public.card_price_movers(
  p_days integer DEFAULT 7,
  p_limit integer DEFAULT 50,
  p_min_price numeric DEFAULT 100
)
RETURNS TABLE (card_id integer, old_price real, new_price real, change_pct numeric, rising boolean)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  WITH diff AS (
    SELECT c.id AS cid, b.price_jpy AS old_p, l.price_jpy AS new_p,
           ((l.price_jpy - b.price_jpy) / b.price_jpy * 100)::numeric AS pct
    FROM cards c
    CROSS JOIN LATERAL (
      SELECT ph.price_jpy FROM price_history ph
      WHERE ph.card_id = c.id
      ORDER BY ph.created_at DESC LIMIT 1
    ) l
    CROSS JOIN LATERAL (
      SELECT ph.price_jpy FROM price_history ph
      WHERE ph.card_id = c.id AND ph.created_at <= now() - make_interval(days => greatest(p_days, 1))
      ORDER BY ph.created_at DESC LIMIT 1
    ) b
    WHERE b.price_jpy >= p_min_price AND l.price_jpy <> b.price_jpy
  ),
  up AS (
    SELECT * FROM diff WHERE pct > 0 ORDER BY pct DESC, cid LIMIT least(greatest(p_limit, 1), 100)
  ),
  down AS (
    SELECT * FROM diff WHERE pct < 0 ORDER BY pct, cid LIMIT least(greatest(p_limit, 1), 100)
  )
  SELECT cid, old_p, new_p, round(pct, 1), true FROM up
  UNION ALL
  SELECT cid, old_p, new_p, round(pct, 1), false FROM down;
$$;

-- anon key 打包在 App 裡：只開給 authenticated（App 的匿名登入也算）
REVOKE ALL ON FUNCTION public.card_price_movers(integer, integer, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.card_price_movers(integer, integer, numeric) TO authenticated;

NOTIFY pgrst, 'reload config';
