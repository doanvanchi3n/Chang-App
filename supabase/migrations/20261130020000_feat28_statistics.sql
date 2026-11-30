-- FEAT-28: personal weekly reflection. Statistics read real focus/task data.
BEGIN;

CREATE TABLE IF NOT EXISTS public.weekly_reviews (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  week_start date NOT NULL CHECK (extract(isodow FROM week_start) = 1),
  helped jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(helped) = 'array' AND jsonb_array_length(helped) <= 4),
  difficulty text NOT NULL DEFAULT '' CHECK (char_length(difficulty) <= 2000),
  next_step text NOT NULL DEFAULT '' CHECK (char_length(next_step) <= 2000),
  revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, week_start)
);
ALTER TABLE public.weekly_reviews ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS weekly_reviews_read_own ON public.weekly_reviews;
CREATE POLICY weekly_reviews_read_own ON public.weekly_reviews FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = user_id);

CREATE TABLE IF NOT EXISTS public.weekly_review_write_requests (
  request_id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  payload jsonb NOT NULL,
  result jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS weekly_review_requests_user_idx
  ON public.weekly_review_write_requests (user_id);
ALTER TABLE public.weekly_review_write_requests ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS tasks_owner_completed_statistics_idx
  ON public.tasks (user_id, completed_at, id) WHERE status = 'COMPLETED';

CREATE OR REPLACE FUNCTION public.save_weekly_review(
  p_request uuid,
  p_week date,
  p_helped jsonb,
  p_difficulty text,
  p_next_step text,
  p_expected bigint DEFAULT 0
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_user uuid := auth.uid();
  v_today date := (clock_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
  v_payload jsonb := jsonb_build_object('week', p_week, 'helped', p_helped,
    'difficulty', p_difficulty, 'next_step', p_next_step, 'expected', p_expected);
  v_previous public.weekly_review_write_requests;
  v_review public.weekly_reviews;
  v_result jsonb;
  v_helped jsonb;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
  IF p_request IS NULL OR p_week IS NULL OR extract(isodow FROM p_week) <> 1
    OR p_week > v_today OR p_expected IS NULL OR p_expected < 0
    OR p_helped IS NULL OR jsonb_typeof(p_helped) <> 'array'
    OR p_difficulty IS NULL OR p_next_step IS NULL
    OR char_length(p_difficulty) > 2000 OR char_length(p_next_step) > 2000 THEN
    RAISE EXCEPTION 'Invalid weekly review' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_helped) > 4 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_helped) AS factor(value)
    WHERE factor.value NOT IN ('"SMALL_STEPS"'::jsonb, '"QUIET"'::jsonb, '"ON_TIME"'::jsonb, '"OTHER"'::jsonb)
  ) THEN RAISE EXCEPTION 'Invalid reflection factors' USING ERRCODE = '22023'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_user::text, 0));
  SELECT * INTO v_previous FROM public.weekly_review_write_requests
    WHERE request_id = p_request AND user_id = v_user;
  IF FOUND THEN
    IF v_previous.payload <> v_payload THEN
      RAISE EXCEPTION 'Request already used' USING ERRCODE = '22023';
    END IF;
    RETURN v_previous.result;
  END IF;
  SELECT * INTO v_review FROM public.weekly_reviews
    WHERE user_id = v_user AND week_start = p_week FOR UPDATE;
  IF coalesce(v_review.revision, 0) <> p_expected THEN
    RAISE EXCEPTION 'Review changed elsewhere' USING ERRCODE = '40001';
  END IF;
  SELECT coalesce(jsonb_agg(items.factor ORDER BY items.factor), '[]'::jsonb) INTO v_helped
  FROM (SELECT DISTINCT factor.value AS factor
    FROM jsonb_array_elements(p_helped) AS factor(value)) AS items;
  INSERT INTO public.weekly_reviews(user_id, week_start, helped, difficulty, next_step)
    VALUES(v_user, p_week, v_helped, btrim(p_difficulty), btrim(p_next_step))
  ON CONFLICT (user_id, week_start) DO UPDATE SET
    helped = excluded.helped, difficulty = excluded.difficulty, next_step = excluded.next_step,
    revision = public.weekly_reviews.revision + 1, updated_at = clock_timestamp()
  RETURNING * INTO v_review;
  v_result := to_jsonb(v_review);
  INSERT INTO public.weekly_review_write_requests(request_id, user_id, payload, result)
    VALUES(p_request, v_user, v_payload, v_result);
  RETURN v_result;
END;
$$;

REVOKE ALL ON public.weekly_reviews, public.weekly_review_write_requests FROM anon, authenticated;
GRANT SELECT ON public.weekly_reviews TO authenticated;
REVOKE ALL ON FUNCTION public.save_weekly_review(uuid,date,jsonb,text,text,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_weekly_review(uuid,date,jsonb,text,text,bigint) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
