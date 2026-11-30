-- FEAT-24: immutable achievement snapshots. Run after FEAT-21–26.
BEGIN;
CREATE TABLE IF NOT EXISTS public.goal_milestones (
  goal_id uuid PRIMARY KEY REFERENCES public.goals(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  title text NOT NULL, target_value numeric NOT NULL CHECK(target_value > 0),
  achieved_value numeric NOT NULL, unit text NOT NULL, automatic boolean NOT NULL,
  minimum_minutes integer NOT NULL, focus_seconds bigint NOT NULL DEFAULT 0,
  start_date date NOT NULL, end_date date, achieved_at timestamptz NOT NULL,
  awarded_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.goal_milestones ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS goal_milestones_read_own ON public.goal_milestones;
CREATE POLICY goal_milestones_read_own ON public.goal_milestones FOR SELECT TO authenticated
  USING(user_id = (SELECT auth.uid()));
CREATE INDEX IF NOT EXISTS goal_milestones_owner_idx ON public.goal_milestones(user_id,awarded_at);
REVOKE ALL ON public.goal_milestones FROM anon,authenticated;
GRANT SELECT ON public.goal_milestones TO authenticated;

CREATE OR REPLACE FUNCTION public.claim_goal_milestones(p_goal uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  owner_id uuid := auth.uid();
  goal_record record;
  achievement public.goal_milestones;
  reached_at timestamptz;
  total_seconds bigint;
  result jsonb := '[]'::jsonb;
BEGIN
  IF owner_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(owner_id::text,0));
  FOR goal_record IN
    SELECT g.* FROM public.study_goal_totals g
    WHERE g.user_id=owner_id AND g.status='COMPLETED'
      AND ((p_goal IS NOT NULL AND g.id=p_goal) OR (p_goal IS NULL AND g.measurement='FOCUS_SESSIONS'))
      AND NOT EXISTS(SELECT 1 FROM public.goal_milestones m WHERE m.goal_id=g.id)
    ORDER BY g.created_at,g.id
  LOOP
    reached_at := clock_timestamp();
    total_seconds := 0;
    IF goal_record.measurement='FOCUS_SESSIONS' THEN
      SELECT coalesce(sum(s.actual_duration_seconds),0) INTO total_seconds
      FROM public.focus_sessions s WHERE s.user_id=owner_id
        AND s.status IN ('COMPLETED','EARLY_STOPPED')
        AND s.actual_duration_seconds>=goal_record.minimum_session_minutes*60
        AND s.ended_at>=goal_record.start_date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh'
        AND (goal_record.deadline IS NULL OR s.ended_at<=goal_record.deadline);
      SELECT s.ended_at INTO reached_at FROM public.focus_sessions s
      WHERE s.user_id=owner_id AND s.status IN ('COMPLETED','EARLY_STOPPED')
        AND s.actual_duration_seconds>=goal_record.minimum_session_minutes*60
        AND s.ended_at>=goal_record.start_date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh'
        AND (goal_record.deadline IS NULL OR s.ended_at<=goal_record.deadline)
      ORDER BY s.ended_at,s.id OFFSET (goal_record.target_value::integer-1) LIMIT 1;
      reached_at := greatest(reached_at,goal_record.updated_at);
    END IF;
    INSERT INTO public.goal_milestones(goal_id,user_id,title,target_value,achieved_value,unit,
      automatic,minimum_minutes,focus_seconds,start_date,end_date,achieved_at)
    VALUES(goal_record.id,owner_id,goal_record.title,goal_record.target_value,goal_record.current_value,
      goal_record.unit,goal_record.measurement='FOCUS_SESSIONS',goal_record.minimum_session_minutes,
      total_seconds,goal_record.start_date,(goal_record.deadline AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,reached_at)
    ON CONFLICT(goal_id) DO NOTHING RETURNING * INTO achievement;
    IF FOUND THEN
      INSERT INTO public.notifications(user_id,title,body,type,reference_id,reference_kind)
      VALUES(owner_id,'Bạn đã đạt mốc mục tiêu!',achievement.title,'MILESTONE',goal_record.id,'GOAL');
      result := result || jsonb_build_array(to_jsonb(achievement));
    END IF;
  END LOOP;
  RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.claim_goal_milestones(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.claim_goal_milestones(uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
