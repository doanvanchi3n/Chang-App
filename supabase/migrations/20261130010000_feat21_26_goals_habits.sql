-- FEAT-21/22/23/25/26. Run after earlier migrations. No sample data.
BEGIN;
ALTER TABLE public.goals ADD COLUMN IF NOT EXISTS start_date date;
UPDATE public.goals SET start_date=(created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date WHERE start_date IS NULL;
ALTER TABLE public.goals ALTER COLUMN start_date SET NOT NULL;
ALTER TABLE public.goals ALTER COLUMN start_date SET DEFAULT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
ALTER TABLE public.goals ADD COLUMN IF NOT EXISTS measurement text NOT NULL DEFAULT 'MANUAL'
  CHECK(measurement IN ('MANUAL','FOCUS_SESSIONS'));
ALTER TABLE public.goals ADD COLUMN IF NOT EXISTS project_id uuid REFERENCES public.projects(id) ON DELETE SET NULL;
ALTER TABLE public.goals ADD COLUMN IF NOT EXISTS reason text NOT NULL DEFAULT '';
ALTER TABLE public.goals ADD COLUMN IF NOT EXISTS minimum_session_minutes integer NOT NULL DEFAULT 25
  CHECK(minimum_session_minutes BETWEEN 1 AND 1440);
ALTER TABLE public.goal_progress_logs ADD COLUMN IF NOT EXISTS recorded_on date;
UPDATE public.goal_progress_logs SET recorded_on=(logged_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date WHERE recorded_on IS NULL;
ALTER TABLE public.goal_progress_logs ALTER COLUMN recorded_on SET NOT NULL;
ALTER TABLE public.goal_progress_logs ALTER COLUMN recorded_on SET DEFAULT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
ALTER TABLE public.habits ADD COLUMN IF NOT EXISTS start_date date;
UPDATE public.habits SET start_date=(created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date WHERE start_date IS NULL;
ALTER TABLE public.habits ALTER COLUMN start_date SET NOT NULL;
ALTER TABLE public.habits ALTER COLUMN start_date SET DEFAULT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS reference_kind text;
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS reference_date date;
CREATE UNIQUE INDEX IF NOT EXISTS habit_reminder_once_per_day ON public.notifications(user_id,reference_id,reference_date)
  WHERE reference_kind='HABIT';
CREATE INDEX IF NOT EXISTS goals_user_start_idx ON public.goals(user_id,start_date);
CREATE INDEX IF NOT EXISTS goal_logs_goal_time_idx ON public.goal_progress_logs(goal_id,logged_at,id);
CREATE INDEX IF NOT EXISTS habits_user_start_idx ON public.habits(user_id,start_date);
CREATE INDEX IF NOT EXISTS habit_logs_user_date_idx ON public.habit_logs(user_id,log_date);
CREATE INDEX IF NOT EXISTS focus_sessions_user_ended_idx ON public.focus_sessions(user_id,ended_at)
  WHERE status IN ('COMPLETED','EARLY_STOPPED');

-- Versions preserve past planned rest days when weekdays change.
CREATE TABLE IF NOT EXISTS public.habit_schedule_versions (
  habit_id uuid NOT NULL REFERENCES public.habits(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  effective_from date NOT NULL, repeat_days jsonb NOT NULL,
  PRIMARY KEY(habit_id,effective_from)
);
ALTER TABLE public.habit_schedule_versions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS habit_versions_read_own ON public.habit_schedule_versions;
CREATE POLICY habit_versions_read_own ON public.habit_schedule_versions FOR SELECT TO authenticated
  USING(user_id=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM public.habits h WHERE h.id=habit_id AND h.user_id=(SELECT auth.uid())));
INSERT INTO public.habit_schedule_versions(habit_id,user_id,effective_from,repeat_days)
  SELECT id,user_id,start_date,repeat_days FROM public.habits ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS public.learning_write_requests (
  id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  payload jsonb NOT NULL, result jsonb NOT NULL, created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.learning_write_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.learning_write_requests FROM anon,authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.habit_schedule_versions FROM anon,authenticated;

-- Automatic progress is calculated from terminal sessions, using real seconds.
-- Each qualifying session contributes once; no manual log is inserted for it.
-- Related project is metadata: moving/deleting a task cannot remove earned sessions.
CREATE OR REPLACE VIEW public.study_goal_totals WITH(security_invoker=true) AS
SELECT g.id,g.user_id,g.title,g.target_value,
  CASE WHEN g.measurement='FOCUS_SESSIONS' THEN f.amount ELSE g.current_value END AS current_value,
  g.unit,g.start_date,g.deadline,g.measurement,g.minimum_session_minutes,
  g.project_id,p.name AS project_name,g.reason,g.created_at,g.updated_at,
  CASE WHEN g.status IN ('ARCHIVED','PAUSED') THEN g.status
    WHEN (CASE WHEN g.measurement='FOCUS_SESSIONS' THEN f.amount ELSE g.current_value END)>=g.target_value
    THEN 'COMPLETED'::public.goal_status_type ELSE 'ACTIVE'::public.goal_status_type END AS status
FROM public.goals g LEFT JOIN public.projects p ON p.id=g.project_id AND p.user_id=g.user_id
LEFT JOIN LATERAL (
  SELECT count(*)::numeric AS amount FROM public.focus_sessions s
  WHERE g.measurement='FOCUS_SESSIONS' AND s.user_id=g.user_id
    AND s.status IN ('COMPLETED','EARLY_STOPPED') AND s.actual_duration_seconds>=g.minimum_session_minutes*60
    AND s.ended_at >= g.start_date::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh'
    AND (g.deadline IS NULL OR s.ended_at<=g.deadline)
) f ON true;

CREATE OR REPLACE FUNCTION public.prepare_habit_reminders() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); today date:=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  INSERT INTO public.notifications(user_id,title,body,type,reference_id,reference_kind,reference_date,scheduled_at)
  SELECT u,left('Đến giờ: '||h.title,150),'Một hành động nhỏ cho hôm nay. Bạn có thể mở thói quen để ghi nhận.',
    'SYSTEM',h.id,'HABIT',d.day::date,(d.day::date+h.reminder_time) AT TIME ZONE 'Asia/Ho_Chi_Minh'
  FROM public.habits h CROSS JOIN generate_series(today::timestamp,(today+30)::timestamp,interval '1 day') d(day)
  CROSS JOIN LATERAL(SELECT v.repeat_days FROM public.habit_schedule_versions v
    WHERE v.habit_id=h.id AND v.effective_from<=d.day::date ORDER BY v.effective_from DESC LIMIT 1) v
  WHERE h.user_id=u AND h.status='ACTIVE' AND h.reminder_time IS NOT NULL AND d.day::date>=h.start_date
    AND v.repeat_days @> jsonb_build_array(extract(isodow FROM d.day)::integer)
    AND (d.day::date+h.reminder_time) AT TIME ZONE 'Asia/Ho_Chi_Minh'>clock_timestamp()
    AND NOT EXISTS(SELECT 1 FROM public.habit_logs l WHERE l.habit_id=h.id AND l.log_date=d.day::date AND l.status='COMPLETED')
  ON CONFLICT(user_id,reference_id,reference_date) WHERE reference_kind='HABIT' DO NOTHING;
END $$;

CREATE OR REPLACE FUNCTION public.apply_learning_change(
  p_request uuid,p_action text,p_id uuid,p_fields jsonb,p_expected timestamptz DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  u uuid:=auth.uid(); today date:=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
  payload jsonb:=jsonb_build_object('action',p_action,'id',p_id,'fields',p_fields,'expected',p_expected);
  previous public.learning_write_requests; g public.goals; h public.habits; l public.goal_progress_logs;
  is_new boolean; title text; unit_name text; mode text; start_day date; end_day date; record_day date;
  target numeric; delta numeric; new_total numeric; baseline numeric; project uuid; linked uuid;
  days jsonb; reminder time; minutes integer; min_minutes integer; result jsonb;
  d date; scheduled jsonb; run integer:=0; longest integer:=0;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_request IS NULL OR p_id IS NULL OR jsonb_typeof(p_fields) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Invalid request' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO previous FROM public.learning_write_requests WHERE id=p_request AND user_id=u;
  IF FOUND THEN
    IF previous.payload<>payload THEN RAISE EXCEPTION 'Request changed' USING ERRCODE='22023'; END IF;
    RETURN previous.result;
  END IF;
  IF p_action='goal_save' THEN
    SELECT * INTO g FROM public.goals WHERE id=p_id AND user_id=u FOR UPDATE;
    is_new:=NOT FOUND;
    IF NOT is_new AND (p_expected IS NULL OR g.updated_at<>p_expected) THEN
      RAISE EXCEPTION 'Goal changed; reload' USING ERRCODE='40001'; END IF;
    title:=btrim(p_fields->>'title'); target:=(p_fields->>'target_value')::numeric;
    unit_name:=btrim(p_fields->>'unit'); mode:=p_fields->>'measurement';
    start_day:=(p_fields->>'start_date')::date; end_day:=(p_fields->>'deadline')::date;
    project:=nullif(p_fields->>'project_id','')::uuid;
    min_minutes:=coalesce((p_fields->>'minimum_session_minutes')::integer,25);
    IF title IS NULL OR length(title) NOT BETWEEN 1 AND 200 OR target IS NULL OR target<=0 OR target>99999999.99
      OR target<>round(target,2) OR unit_name IS NULL OR length(unit_name) NOT BETWEEN 1 AND 50
      OR mode IS NULL OR mode NOT IN ('MANUAL','FOCUS_SESSIONS') OR start_day IS NULL OR end_day IS NULL
      OR end_day<start_day OR (is_new AND (start_day<today OR end_day<today))
      OR min_minutes NOT BETWEEN 1 AND 1440 OR length(coalesce(p_fields->>'reason',''))>4000
      OR (mode='FOCUS_SESSIONS' AND (target<>trunc(target) OR unit_name<>'phiên')) THEN
      RAISE EXCEPTION 'Invalid goal' USING ERRCODE='22023'; END IF;
    IF project IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.projects WHERE id=project AND user_id=u) THEN
      RAISE EXCEPTION 'Project unavailable' USING ERRCODE='42501'; END IF;
    IF NOT is_new AND (g.measurement<>mode OR g.unit<>unit_name OR g.start_date<>start_day
      OR g.minimum_session_minutes<>min_minutes) THEN
      RAISE EXCEPTION 'Measurement and start date cannot change' USING ERRCODE='22023'; END IF;
    IF is_new THEN
      INSERT INTO public.goals(id,user_id,title,target_value,unit,start_date,deadline,measurement,minimum_session_minutes,project_id,reason)
      VALUES(p_id,u,title,target,unit_name,start_day,((end_day+1)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')-interval '1 microsecond',mode,min_minutes,project,coalesce(p_fields->>'reason',''));
    ELSE
      UPDATE public.goals SET title=apply_learning_change.title,target_value=target,project_id=project,
        reason=coalesce(p_fields->>'reason',''),deadline=((end_day+1)::timestamp AT TIME ZONE 'Asia/Ho_Chi_Minh')-interval '1 microsecond',
        status=CASE WHEN mode='MANUAL' AND current_value>=target THEN 'COMPLETED'::public.goal_status_type ELSE 'ACTIVE'::public.goal_status_type END,
        updated_at=clock_timestamp() WHERE id=p_id;
    END IF;
  ELSIF p_action IN ('goal_log','goal_log_edit','goal_log_delete') THEN
    SELECT * INTO g FROM public.goals WHERE id=p_id AND user_id=u AND measurement='MANUAL' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Manual goal unavailable' USING ERRCODE='42501'; END IF;
    IF p_action<>'goal_log' AND (p_expected IS NULL OR g.updated_at<>p_expected) THEN
      RAISE EXCEPTION 'Goal changed; reload' USING ERRCODE='40001'; END IF;
    IF p_action<>'goal_log' THEN
      SELECT * INTO l FROM public.goal_progress_logs WHERE id=(p_fields->>'log_id')::uuid AND goal_id=p_id FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'Log unavailable' USING ERRCODE='22023'; END IF;
    END IF;
    IF p_action<>'goal_log_delete' THEN
      delta:=(p_fields->>'delta_value')::numeric; record_day:=(p_fields->>'recorded_on')::date;
      IF delta IS NULL OR delta<=0 OR delta>99999999.99 OR delta<>round(delta,2) OR record_day IS NULL
        OR record_day<g.start_date OR record_day>today
        OR (g.deadline IS NOT NULL AND record_day>(g.deadline AT TIME ZONE 'Asia/Ho_Chi_Minh')::date)
        OR length(coalesce(p_fields->>'note',''))>1000 THEN
        RAISE EXCEPTION 'Invalid progress' USING ERRCODE='22023'; END IF;
    END IF;
    new_total:=g.current_value + CASE WHEN p_action='goal_log_delete' THEN 0 ELSE delta END
      - CASE WHEN p_action='goal_log' THEN 0 ELSE l.delta_value END;
    IF new_total<0 OR new_total>99999999.99 THEN RAISE EXCEPTION 'Total out of range' USING ERRCODE='22023'; END IF;
    IF p_action='goal_log' THEN
      INSERT INTO public.goal_progress_logs(goal_id,delta_value,value_after,recorded_on,note)
        VALUES(p_id,delta,new_total,record_day,coalesce(p_fields->>'note',''));
    ELSIF p_action='goal_log_edit' THEN
      UPDATE public.goal_progress_logs SET delta_value=delta,recorded_on=record_day,note=coalesce(p_fields->>'note','') WHERE id=l.id;
    ELSE DELETE FROM public.goal_progress_logs WHERE id=l.id; END IF;
    SELECT new_total-coalesce(sum(delta_value),0) INTO baseline FROM public.goal_progress_logs WHERE goal_id=p_id;
    WITH totals AS(SELECT id,baseline+sum(delta_value) OVER(ORDER BY logged_at,id) AS amount
      FROM public.goal_progress_logs WHERE goal_id=p_id)
    UPDATE public.goal_progress_logs log SET value_after=t.amount FROM totals t WHERE log.id=t.id;
    UPDATE public.goals SET current_value=new_total,
      status=CASE WHEN new_total>=target_value THEN 'COMPLETED'::public.goal_status_type ELSE 'ACTIVE'::public.goal_status_type END,
      updated_at=clock_timestamp() WHERE id=p_id;
  ELSIF p_action='habit_save' THEN
    SELECT * INTO h FROM public.habits WHERE id=p_id AND user_id=u FOR UPDATE;
    is_new:=NOT FOUND;
    IF NOT is_new AND (p_expected IS NULL OR h.updated_at<>p_expected) THEN
      RAISE EXCEPTION 'Habit changed; reload' USING ERRCODE='40001'; END IF;
    title:=btrim(p_fields->>'title'); start_day:=(p_fields->>'start_date')::date;
    days:=p_fields->'repeat_days'; minutes:=(p_fields->>'duration_minutes')::integer;
    reminder:=nullif(p_fields->>'reminder_time','')::time; linked:=nullif(p_fields->>'linked_goal_id','')::uuid;
    IF title IS NULL OR length(title) NOT BETWEEN 1 AND 200 OR start_day IS NULL
      OR (is_new AND start_day<today) OR (NOT is_new AND h.start_date<>start_day)
      OR minutes IS NULL OR minutes NOT BETWEEN 1 AND 1440 OR jsonb_typeof(days) IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION 'Invalid habit' USING ERRCODE='22023'; END IF;
    IF jsonb_array_length(days) NOT BETWEEN 1 AND 7 OR EXISTS(SELECT 1 FROM jsonb_array_elements(days) x
      WHERE x::text NOT IN ('1','2','3','4','5','6','7')) THEN
      RAISE EXCEPTION 'Invalid weekdays' USING ERRCODE='22023'; END IF;
    SELECT jsonb_agg(weekdays.weekday_number ORDER BY weekdays.weekday_number) INTO days
    FROM (
      SELECT DISTINCT value::integer AS weekday_number
      FROM jsonb_array_elements_text(days)
    ) AS weekdays;
    IF linked IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.goals WHERE id=linked AND user_id=u AND status<>'ARCHIVED') THEN
      RAISE EXCEPTION 'Linked goal unavailable' USING ERRCODE='42501'; END IF;
    IF is_new THEN
      INSERT INTO public.habits(id,user_id,title,start_date,repeat_days,duration_minutes,reminder_time,linked_goal_id)
        VALUES(p_id,u,title,start_day,days,minutes,reminder,linked);
    ELSE
      UPDATE public.habits SET title=apply_learning_change.title,repeat_days=days,duration_minutes=minutes,
        reminder_time=reminder,linked_goal_id=linked,updated_at=clock_timestamp() WHERE id=p_id;
    END IF;
    IF is_new OR h.repeat_days IS DISTINCT FROM days THEN
      INSERT INTO public.habit_schedule_versions(habit_id,user_id,effective_from,repeat_days)
      VALUES(p_id,u,greatest(today,start_day),days)
      ON CONFLICT(habit_id,effective_from) DO UPDATE SET repeat_days=excluded.repeat_days;
    END IF;
    DELETE FROM public.notifications WHERE user_id=u AND reference_kind='HABIT' AND reference_id=p_id
      AND scheduled_at>clock_timestamp() AND NOT is_read;
    PERFORM public.prepare_habit_reminders();
  ELSIF p_action='habit_check' THEN
    SELECT * INTO h FROM public.habits WHERE id=p_id AND user_id=u AND status='ACTIVE' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Habit unavailable' USING ERRCODE='42501'; END IF;
    record_day:=(p_fields->>'date')::date;
    IF record_day IS NULL OR record_day>today OR record_day<h.start_date OR jsonb_typeof(p_fields->'done') IS DISTINCT FROM 'boolean' THEN
      RAISE EXCEPTION 'Invalid check-in date' USING ERRCODE='22023'; END IF;
    SELECT repeat_days INTO scheduled FROM public.habit_schedule_versions WHERE habit_id=p_id
      AND effective_from<=record_day ORDER BY effective_from DESC LIMIT 1;
    IF (p_fields->>'done')::boolean THEN
      IF NOT coalesce(scheduled @> jsonb_build_array(extract(isodow FROM record_day)::integer),false) THEN
        RAISE EXCEPTION 'Unscheduled day' USING ERRCODE='22023'; END IF;
      INSERT INTO public.habit_logs(habit_id,user_id,log_date) VALUES(p_id,u,record_day)
        ON CONFLICT(habit_id,log_date) DO UPDATE SET status='COMPLETED',logged_at=clock_timestamp(),user_id=u
        WHERE public.habit_logs.status<>'COMPLETED';
      DELETE FROM public.notifications WHERE user_id=u AND reference_kind='HABIT' AND reference_id=p_id
        AND reference_date=record_day AND scheduled_at>clock_timestamp() AND NOT is_read;
    ELSE
      DELETE FROM public.habit_logs WHERE habit_id=p_id AND user_id=u AND log_date=record_day;
      PERFORM public.prepare_habit_reminders();
    END IF;
  ELSE RAISE EXCEPTION 'Unknown action' USING ERRCODE='22023'; END IF;

  IF p_action IN ('habit_save','habit_check') THEN
    SELECT * INTO h FROM public.habits WHERE id=p_id AND user_id=u;
    FOR d IN SELECT generate_series(h.start_date::timestamp,today::timestamp,interval '1 day')::date LOOP
      SELECT repeat_days INTO scheduled FROM public.habit_schedule_versions WHERE habit_id=p_id AND effective_from<=d ORDER BY effective_from DESC LIMIT 1;
      IF EXISTS(SELECT 1 FROM public.habit_logs WHERE habit_id=p_id AND log_date=d AND status='COMPLETED') THEN
        run:=run+1; longest:=greatest(longest,run);
      ELSIF d<today AND coalesce(scheduled @> jsonb_build_array(extract(isodow FROM d)::integer),false) THEN run:=0;
      END IF;
    END LOOP;
    UPDATE public.habits SET current_streak=run,longest_streak=longest,updated_at=clock_timestamp() WHERE id=p_id;
  END IF;
  result:=jsonb_build_object('id',p_id);
  INSERT INTO public.learning_write_requests(id,user_id,payload,result) VALUES(p_request,u,payload,result);
  RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.apply_learning_change(uuid,text,uuid,jsonb,timestamptz) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.prepare_habit_reminders() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.apply_learning_change(uuid,text,uuid,jsonb,timestamptz),public.prepare_habit_reminders() TO authenticated;
GRANT SELECT ON public.goals,public.goal_progress_logs,public.habits,public.habit_logs,public.habit_schedule_versions,
  public.study_goal_totals,public.focus_sessions,public.projects,public.tasks TO authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.goals,public.goal_progress_logs,public.habits,public.habit_logs FROM authenticated,anon;
NOTIFY pgrst,'reload schema';
COMMIT;
