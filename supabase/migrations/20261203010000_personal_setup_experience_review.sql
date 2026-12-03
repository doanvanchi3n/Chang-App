-- M03/M04/M07/M08/M09/M10. Run after 20261130050000. No sample data.
BEGIN;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS study_role text NOT NULL DEFAULT 'student';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS study_area text NOT NULL DEFAULT '';
ALTER TABLE public.user_preferences ADD COLUMN IF NOT EXISTS study_setup jsonb NOT NULL DEFAULT '{"priorities":[],"weekdays":[1,3,5],"windows":[{"start":1200,"end":1260}],"focus_minutes":25,"break_minutes":5}';
ALTER TABLE public.user_preferences ADD COLUMN IF NOT EXISTS study_revision bigint NOT NULL DEFAULT 0;
ALTER TABLE public.user_preferences ADD COLUMN IF NOT EXISTS experience_settings jsonb NOT NULL DEFAULT '{"schedule_reminders":true,"task_reminders":true,"learning_suggestions":false,"quiet_enabled":false,"quiet_start":1320,"quiet_end":420,"show_companion":true,"reduced_motion":false,"interaction_sounds":false}';
ALTER TABLE public.user_preferences ADD COLUMN IF NOT EXISTS experience_revision bigint NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS public.personal_write_requests (
  id uuid PRIMARY KEY,user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind text NOT NULL,payload jsonb NOT NULL,result jsonb NOT NULL,created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS personal_write_requests_owner_idx ON public.personal_write_requests(user_id);
ALTER TABLE public.personal_write_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.personal_write_requests FROM PUBLIC,anon,authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.profiles,public.user_preferences FROM anon,authenticated;
GRANT SELECT ON public.profiles,public.user_preferences TO authenticated;

CREATE OR REPLACE FUNCTION public.read_personal_settings()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r jsonb;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  SELECT jsonb_build_object('name',coalesce(nullif(p.full_name,''),'Bạn'),'role',p.study_role,'area',p.study_area,'avatar',p.avatar_url,
    'setup',s.study_setup,'experience',s.experience_settings,'study_revision',coalesce(s.study_revision,0),'experience_revision',coalesce(s.experience_revision,0))
  INTO r FROM public.profiles p LEFT JOIN public.user_preferences s ON s.user_id=p.id WHERE p.id=u;
  RETURN coalesce(r,jsonb_build_object('name','Bạn'));
END $$;

CREATE OR REPLACE FUNCTION public.save_personal_settings(p_request uuid,p_expected bigint,p_kind text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); old public.personal_write_requests; prefs public.user_preferences; setup jsonb; w jsonb; v text;
  a integer; b integer; last_end integer:=0; result_value jsonb;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  IF p_request IS NULL OR p_expected IS NULL OR p_kind IS NULL OR p_kind NOT IN('study','experience') OR p_payload IS NULL
    OR jsonb_typeof(p_payload)<>'object' OR octet_length(p_payload::text)>410000 THEN RAISE EXCEPTION 'Invalid settings' USING ERRCODE='22023'; END IF;
  SELECT * INTO old FROM public.personal_write_requests WHERE id=p_request;
  IF FOUND THEN
    IF old.user_id<>u OR old.kind<>p_kind OR old.payload<>p_payload THEN RAISE EXCEPTION 'Request ID reused' USING ERRCODE='22023'; END IF;
    RETURN old.result;
  END IF;
  INSERT INTO public.user_preferences(user_id) VALUES(u) ON CONFLICT(user_id) DO NOTHING;
  SELECT * INTO prefs FROM public.user_preferences WHERE user_id=u FOR UPDATE;
  IF p_expected IS DISTINCT FROM (CASE WHEN p_kind='study' THEN prefs.study_revision ELSE prefs.experience_revision END) THEN
    RAISE EXCEPTION 'Settings changed' USING ERRCODE='40001'; END IF;
  IF p_kind='study' THEN
    IF jsonb_typeof(p_payload->'name') IS DISTINCT FROM 'string' OR char_length(trim(p_payload->>'name')) NOT BETWEEN 1 AND 80
      OR p_payload->>'role' IS NULL OR p_payload->>'role' NOT IN('student','school','self','other')
      OR jsonb_typeof(p_payload->'area') IS DISTINCT FROM 'string' OR char_length(p_payload->>'area')>120
      OR jsonb_typeof(p_payload->'finished') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid profile' USING ERRCODE='22023'; END IF;
    IF p_payload->>'avatar' IS NOT NULL AND (char_length(p_payload->>'avatar')>400000 OR
      NOT (p_payload->>'avatar' ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$' OR p_payload->>'avatar' ~ '^https://[^[:space:]]{1,1900}$')) THEN
      RAISE EXCEPTION 'Invalid avatar' USING ERRCODE='22023'; END IF;
    setup:=p_payload->'setup';
    IF jsonb_typeof(setup) IS DISTINCT FROM 'object' OR octet_length(setup::text)>4096
      OR jsonb_typeof(setup->'priorities') IS DISTINCT FROM 'array' OR jsonb_array_length(setup->'priorities')>4
      OR jsonb_typeof(setup->'weekdays') IS DISTINCT FROM 'array' OR jsonb_array_length(setup->'weekdays') NOT BETWEEN 1 AND 7
      OR jsonb_typeof(setup->'windows') IS DISTINCT FROM 'array' OR jsonb_array_length(setup->'windows') NOT BETWEEN 1 AND 4
      OR setup->>'focus_minutes' IS NULL OR (setup->>'focus_minutes')::integer NOT IN(15,25,45)
      OR setup->>'break_minutes' IS NULL OR (setup->>'break_minutes')::integer NOT IN(0,5,10,15) THEN RAISE EXCEPTION 'Invalid study preferences' USING ERRCODE='22023'; END IF;
    IF (SELECT count(DISTINCT x) FROM jsonb_array_elements_text(setup->'weekdays') x)<>jsonb_array_length(setup->'weekdays') OR
      (SELECT count(DISTINCT x) FROM jsonb_array_elements_text(setup->'priorities') x)<>jsonb_array_length(setup->'priorities') THEN RAISE EXCEPTION 'Duplicate preferences' USING ERRCODE='22023'; END IF;
    FOR v IN SELECT jsonb_array_elements_text(setup->'priorities') LOOP
      IF v NOT IN('organize','routine','exams','progress') THEN RAISE EXCEPTION 'Invalid priority' USING ERRCODE='22023'; END IF;
    END LOOP;
    FOR v IN SELECT jsonb_array_elements_text(setup->'weekdays') LOOP
      IF v::integer NOT BETWEEN 1 AND 7 THEN RAISE EXCEPTION 'Invalid weekday' USING ERRCODE='22023'; END IF;
    END LOOP;
    FOR w IN SELECT x FROM jsonb_array_elements(setup->'windows') x ORDER BY (x->>'start')::integer LOOP
      a:=(w->>'start')::integer;b:=(w->>'end')::integer;
      IF a IS NULL OR b IS NULL OR a<last_end OR a<0 OR b>1440 OR a>=b THEN RAISE EXCEPTION 'Invalid time windows' USING ERRCODE='22023'; END IF;
      last_end:=b;
    END LOOP;
    INSERT INTO public.profiles(id,full_name,study_role,study_area,avatar_url)
      VALUES(u,trim(p_payload->>'name'),p_payload->>'role',trim(p_payload->>'area'),p_payload->>'avatar')
      ON CONFLICT(id) DO UPDATE SET full_name=excluded.full_name,study_role=excluded.study_role,study_area=excluded.study_area,avatar_url=excluded.avatar_url;
    UPDATE public.user_preferences SET study_setup=setup,study_revision=study_revision+1,
      has_completed_onboarding=has_completed_onboarding OR (p_payload->>'finished')::boolean WHERE user_id=u;
  ELSE
    FOREACH v IN ARRAY ARRAY['schedule_reminders','task_reminders','learning_suggestions','quiet_enabled','show_companion','reduced_motion','interaction_sounds'] LOOP
      IF jsonb_typeof(p_payload->v) IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid setting switch' USING ERRCODE='22023'; END IF;
    END LOOP;
    a:=(p_payload->>'quiet_start')::integer;b:=(p_payload->>'quiet_end')::integer;
    IF a IS NULL OR b IS NULL OR a NOT BETWEEN 0 AND 1439 OR b NOT BETWEEN 0 AND 1439 OR ((p_payload->>'quiet_enabled')::boolean AND a=b) THEN RAISE EXCEPTION 'Invalid quiet hours' USING ERRCODE='22023'; END IF;
    UPDATE public.user_preferences SET experience_settings=p_payload,experience_revision=experience_revision+1,
      mascot_enabled=(p_payload->>'show_companion')::boolean,reduced_motion=(p_payload->>'reduced_motion')::boolean,
      quiet_hours_start=(time '00:00'+make_interval(mins=>a))::time,quiet_hours_end=(time '00:00'+make_interval(mins=>b))::time WHERE user_id=u;
  END IF;
  result_value:=public.read_personal_settings();
  INSERT INTO public.personal_write_requests(id,user_id,kind,payload,result) VALUES(p_request,u,p_kind,p_payload,result_value);
  RETURN result_value;
END $$;

CREATE OR REPLACE FUNCTION public.save_day_review_checked(p_request uuid,p_day date,p_tasks jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); today date:=(clock_timestamp() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date; old public.personal_write_requests;
  payload jsonb:=jsonb_build_object('day',p_day,'tasks',p_tasks); item jsonb; task public.tasks; moved integer:=0; returned integer:=0; completed integer; result_value jsonb;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  IF p_request IS NULL OR p_day IS NULL OR p_day NOT BETWEEN today-366 AND today OR jsonb_typeof(p_tasks) IS DISTINCT FROM 'array' OR jsonb_array_length(p_tasks)>1000 THEN RAISE EXCEPTION 'Invalid review' USING ERRCODE='22023'; END IF;
  SELECT * INTO old FROM public.personal_write_requests WHERE id=p_request;
  IF FOUND THEN
    IF old.user_id<>u OR old.kind<>'review' OR old.payload<>payload THEN RAISE EXCEPTION 'Request ID reused' USING ERRCODE='22023'; END IF;
    RETURN old.result;
  END IF;
  IF (SELECT count(DISTINCT x->>'id') FROM jsonb_array_elements(p_tasks) x)<>jsonb_array_length(p_tasks) THEN RAISE EXCEPTION 'Duplicate tasks' USING ERRCODE='22023'; END IF;
  IF (SELECT count(*) FROM public.tasks WHERE user_id=u AND scheduled_date=p_day AND NOT is_archived AND status IN('TODO','IN_PROGRESS'))<>jsonb_array_length(p_tasks) THEN RAISE EXCEPTION 'Day changed' USING ERRCODE='40001'; END IF;
  FOR item IN SELECT jsonb_array_elements(p_tasks) LOOP
    SELECT * INTO task FROM public.tasks WHERE id=(item->>'id')::uuid AND user_id=u AND scheduled_date=p_day AND NOT is_archived AND status IN('TODO','IN_PROGRESS') FOR UPDATE;
    IF NOT FOUND OR task.updated_at IS DISTINCT FROM (item->>'updated_at')::timestamptz THEN RAISE EXCEPTION 'Task changed' USING ERRCODE='40001'; END IF;
    IF item->>'action' IS NULL OR item->>'action' NOT IN('keep','tomorrow','inbox') THEN RAISE EXCEPTION 'Invalid review action' USING ERRCODE='22023'; END IF;
    IF item->>'action'='tomorrow' THEN
      UPDATE public.tasks SET scheduled_date=p_day+1,daily_order=NULL WHERE id=task.id; moved:=moved+1;
    ELSIF item->>'action'='inbox' THEN
      UPDATE public.tasks SET scheduled_date=NULL,daily_order=NULL WHERE id=task.id; returned:=returned+1;
    END IF;
  END LOOP;
  SELECT count(*) INTO completed FROM public.tasks WHERE user_id=u AND scheduled_date=p_day AND status='COMPLETED' AND NOT is_archived;
  INSERT INTO public.day_review_logs(user_id,review_date,completed_tasks_count,rolled_over_count,return_to_inbox_count) VALUES(u,p_day,completed,moved,returned)
    ON CONFLICT(user_id,review_date) DO UPDATE SET completed_tasks_count=completed,rolled_over_count=public.day_review_logs.rolled_over_count+moved,return_to_inbox_count=public.day_review_logs.return_to_inbox_count+returned;
  result_value:=jsonb_build_object('moved',moved,'returned',returned,'kept',jsonb_array_length(p_tasks)-moved-returned);
  INSERT INTO public.personal_write_requests(id,user_id,kind,payload,result) VALUES(p_request,u,'review',payload,result_value);
  RETURN result_value;
END $$;

CREATE OR REPLACE VIEW public.visible_notifications WITH (security_invoker=true) AS
SELECT n.* FROM public.notifications n LEFT JOIN public.user_preferences p ON p.user_id=n.user_id
CROSS JOIN LATERAL (SELECT CASE WHEN n.reference_kind IN('SCHEDULE','HABIT') OR n.type='SCHEDULE_CONFLICT' THEN 'schedule'
  WHEN n.type='REMINDER_TASK' THEN 'task' WHEN n.type='AI_PLAN' AND n.reference_kind IS DISTINCT FROM 'AI_PLAN' THEN 'suggestion' ELSE 'event' END AS category,
  coalesce(p.experience_settings,'{}'::jsonb) AS settings,
  (extract(hour FROM now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::integer*60+extract(minute FROM now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::integer) AS minute_now) v
WHERE n.user_id=(SELECT auth.uid()) AND (n.scheduled_at IS NULL OR n.scheduled_at<=now())
  AND CASE v.category WHEN 'schedule' THEN coalesce((v.settings->>'schedule_reminders')::boolean,true)
    WHEN 'task' THEN coalesce((v.settings->>'task_reminders')::boolean,true) WHEN 'suggestion' THEN coalesce((v.settings->>'learning_suggestions')::boolean,false) ELSE true END
  AND (v.category='event' OR NOT coalesce((v.settings->>'quiet_enabled')::boolean,false) OR NOT (
    CASE WHEN (v.settings->>'quiet_start')::integer<(v.settings->>'quiet_end')::integer
      THEN v.minute_now>=(v.settings->>'quiet_start')::integer AND v.minute_now<(v.settings->>'quiet_end')::integer
      ELSE v.minute_now>=(v.settings->>'quiet_start')::integer OR v.minute_now<(v.settings->>'quiet_end')::integer END));
GRANT SELECT ON public.visible_notifications TO authenticated;
CREATE OR REPLACE FUNCTION public.mark_visible_notifications_read()
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
  UPDATE public.notifications SET is_read=true WHERE user_id=auth.uid() AND NOT is_read AND id IN(SELECT id FROM public.visible_notifications);
$$;
REVOKE ALL ON FUNCTION public.read_personal_settings(),public.save_personal_settings(uuid,bigint,text,jsonb),public.save_day_review_checked(uuid,date,jsonb),public.mark_visible_notifications_read() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.read_personal_settings(),public.save_personal_settings(uuid,bigint,text,jsonb),public.save_day_review_checked(uuid,date,jsonb),public.mark_visible_notifications_read() TO authenticated;
CREATE OR REPLACE FUNCTION public.schedule_task_checked(
  p_id uuid, p_task uuid, p_subtask uuid, p_start timestamptz,
  p_minutes integer, p_reminder integer, p_allow_overlap boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  v_user uuid := auth.uid();
  v_end timestamptz;
  v_title text;
  v_task public.tasks;
  v_existing public.schedule_events;
  v_conflicts jsonb;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  -- Serialize schedule saves and task edits for this user across sessions.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_user::text,0));
  IF p_id IS NULL OR p_task IS NULL OR p_start IS NULL OR p_minutes IS NULL
    OR p_minutes NOT BETWEEN 1 AND 1440 OR p_reminder IS NULL
    OR p_reminder NOT IN (0,5,10,15,30,60) OR p_allow_overlap IS NULL THEN
    RAISE EXCEPTION 'Invalid schedule' USING ERRCODE='22023';
  END IF;
  v_end := p_start + make_interval(mins => p_minutes);
  SELECT * INTO v_existing FROM public.schedule_events WHERE id=p_id AND user_id=v_user;
  IF FOUND THEN
    IF v_existing.task_id IS DISTINCT FROM p_task OR v_existing.subtask_id IS DISTINCT FROM p_subtask
      OR v_existing.start_time<>p_start OR v_existing.end_time<>v_end
      OR v_existing.reminder_minutes<>p_reminder THEN
      RAISE EXCEPTION 'Request changed' USING ERRCODE='22023';
    END IF;
    RETURN jsonb_build_object('event_id',p_id,'conflicts','[]'::jsonb);
  END IF;
  IF p_start <= clock_timestamp() THEN
    RAISE EXCEPTION 'Start must be in the future' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_task FROM public.tasks WHERE id=p_task AND user_id=v_user
    AND NOT is_archived AND status<>'COMPLETED' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Task unavailable' USING ERRCODE='42501'; END IF;
  v_title := v_task.title;
  IF p_subtask IS NOT NULL THEN
    SELECT title INTO v_title FROM public.subtasks WHERE id=p_subtask AND task_id=p_task
      AND NOT is_completed FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Step unavailable' USING ERRCODE='22023'; END IF;
  END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.start_time,e.id),'[]'::jsonb)
    INTO v_conflicts FROM public.schedule_events e
    WHERE e.user_id=v_user AND e.start_time<v_end AND e.end_time>p_start;
  IF jsonb_array_length(v_conflicts)>0 AND NOT p_allow_overlap THEN
    RETURN jsonb_build_object('event_id',NULL,'conflicts',v_conflicts);
  END IF;
  INSERT INTO public.schedule_events(id,user_id,task_id,subtask_id,title,event_type,
    start_time,end_time,reminder_minutes,recurrence_rule)
    VALUES(p_id,v_user,p_task,p_subtask,v_title,'STUDY',p_start,v_end,p_reminder,'NONE');
  IF p_reminder>0 THEN
    INSERT INTO public.notifications(user_id,title,body,type,reference_id,reference_kind,scheduled_at)
    VALUES(
      v_user,
      left('Sắp đến giờ: '||v_title,150),
      CASE
        WHEN p_subtask IS NOT NULL THEN
          'Nhắc trước '||p_reminder||' phút · Công việc: '||v_task.title||' ('||p_minutes||' phút).'
        ELSE
          'Nhắc trước '||p_reminder||' phút · Thời lượng dự kiến: '||p_minutes||' phút.'
      END,
      'REMINDER_TASK',
      p_id,
      'SCHEDULE',
      greatest(clock_timestamp(),p_start-make_interval(mins=>p_reminder))
    );
  END IF;
  RETURN jsonb_build_object('event_id',p_id,'conflicts','[]'::jsonb);
END $$;

CREATE OR REPLACE FUNCTION public.apply_assistant_plan(p_id uuid,p_expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.ai_plan_proposals; item jsonb; canonical jsonb; e public.schedule_events; snapshots jsonb:='[]';
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO r FROM public.ai_plan_proposals WHERE id=p_id AND user_id=u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan unavailable' USING ERRCODE='42501'; END IF;
  IF r.status='APPLIED' THEN RETURN to_jsonb(r); END IF;
  IF r.status<>'DRAFT' OR r.revision IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'DRAFT_CHANGED' USING ERRCODE='40001'; END IF;
  canonical:=public.validate_assistant_plan(r,r.draft_items,true);
  IF (canonical->0->>'start_time')::timestamptz<=clock_timestamp() THEN RAISE EXCEPTION 'PLAN_IN_PAST' USING ERRCODE='22023'; END IF;
  -- A live title change requires a fresh preview rather than silently changing the approved plan.
  IF canonical<>r.draft_items THEN RAISE EXCEPTION 'TASK_UNAVAILABLE' USING ERRCODE='40001'; END IF;
  FOR item IN SELECT jsonb_array_elements(canonical) LOOP
    INSERT INTO public.schedule_events(user_id,task_id,ai_proposal_id,title,event_type,start_time,end_time,reminder_minutes,recurrence_rule)
      VALUES(u,(item->>'task_id')::uuid,p_id,item->>'title',CASE WHEN (item->>'is_break')::boolean THEN 'PERSONAL'::public.schedule_event_type ELSE 'STUDY'::public.schedule_event_type END,
        (item->>'start_time')::timestamptz,(item->>'end_time')::timestamptz,0,'NONE') RETURNING * INTO e;
    snapshots:=snapshots||jsonb_build_array(to_jsonb(e));
  END LOOP;
  UPDATE public.ai_plan_proposals SET status='APPLIED',applied_at=clock_timestamp(),applied_events=snapshots,revision=revision+1,updated_at=clock_timestamp()
    WHERE id=p_id RETURNING * INTO r;
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'APPLIED',to_jsonb(r));
  INSERT INTO public.notifications(user_id,title,body,type,reference_id,reference_kind) VALUES(u,'Kế hoạch đã được áp dụng','Đã thêm '||jsonb_array_length(canonical)||' khung vào lịch theo xác nhận của bạn.','AI_PLAN',p_id,'AI_PLAN');
  RETURN to_jsonb(r);
END $$;


NOTIFY pgrst,'reload schema';
COMMIT;
