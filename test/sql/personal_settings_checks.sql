-- Run after all migrations in a disposable local PostgreSQL database.
BEGIN;
INSERT INTO auth.users(id,email) VALUES('10000000-0000-0000-0000-000000000001','personal-one@example.test'),('10000000-0000-0000-0000-000000000002','personal-two@example.test');
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE result_value jsonb; payload jsonb; request_id uuid:=gen_random_uuid();
BEGIN
  payload:=jsonb_build_object('name','Chiến','role','student','area','CNTT','avatar',null,'finished',true,'setup',jsonb_build_object('priorities',jsonb_build_array('organize','routine'),'weekdays',jsonb_build_array(1,3,5),'windows',jsonb_build_array(jsonb_build_object('start',1200,'end',1260)),'focus_minutes',25,'break_minutes',5));
  result_value:=public.save_personal_settings(request_id,0,'study',payload);
  IF result_value->>'name'<>'Chiến' OR (result_value->>'study_revision')::integer<>1 THEN RAISE EXCEPTION 'Profile save failed'; END IF;
  IF public.save_personal_settings(request_id,0,'study',payload)<>result_value THEN RAISE EXCEPTION 'Retry not idempotent'; END IF;
  BEGIN PERFORM public.save_personal_settings(gen_random_uuid(),0,'study',payload); RAISE EXCEPTION 'Stale save allowed'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  BEGIN PERFORM public.save_personal_settings(gen_random_uuid(),1,'study',jsonb_set(payload,'{setup,windows}','[{"start":1200,"end":1260},{"start":1250,"end":1300}]')); RAISE EXCEPTION 'Overlap allowed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  IF EXISTS(SELECT 1 FROM public.tasks) OR EXISTS(SELECT 1 FROM public.schedule_events) THEN RAISE EXCEPTION 'Setup created business data'; END IF;
END $$;
RESET ROLE;
INSERT INTO public.tasks(id,user_id,title,scheduled_date,due_date,estimated_minutes) VALUES
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Move tomorrow',(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,now()+interval '7 days',30),
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','Return inbox',(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,now()+interval '8 days',20),
 ('20000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001','Keep today',(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,now()+interval '9 days',15),
 ('20000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000002','Other owner',(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,now()+interval '9 days',15);
INSERT INTO public.schedule_events(user_id,task_id,title,start_time,end_time) VALUES('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Existing calendar',now()+interval '1 day',now()+interval '1 day 30 minutes');
CREATE TEMP TABLE before_review AS SELECT id,due_date FROM public.tasks;
SET LOCAL ROLE authenticated;
DO $$
DECLARE entries jsonb; request_id uuid:=gen_random_uuid(); today date:=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date; result_value jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('id',id,'updated_at',updated_at,'action',CASE title WHEN 'Move tomorrow' THEN 'tomorrow' WHEN 'Return inbox' THEN 'inbox' ELSE 'keep' END) ORDER BY id) INTO entries FROM public.tasks;
  IF jsonb_array_length(entries)<>3 THEN RAISE EXCEPTION 'RLS leaked another owner'; END IF;
  BEGIN PERFORM public.save_day_review_checked(gen_random_uuid(),today,jsonb_set(entries,'{1,updated_at}','"2000-01-01T00:00:00Z"')); RAISE EXCEPTION 'Stale review allowed'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  IF (SELECT count(*) FROM public.tasks WHERE scheduled_date=today)<>3 THEN RAISE EXCEPTION 'Failed batch partially saved'; END IF;
  result_value:=public.save_day_review_checked(request_id,today,entries);
  IF result_value<>public.save_day_review_checked(request_id,today,entries) THEN RAISE EXCEPTION 'Review retry duplicated'; END IF;
  IF (SELECT scheduled_date FROM public.tasks WHERE title='Move tomorrow')<>today+1 OR (SELECT scheduled_date FROM public.tasks WHERE title='Return inbox') IS NOT NULL OR (SELECT scheduled_date FROM public.tasks WHERE title='Keep today')<>today THEN RAISE EXCEPTION 'Incorrect review destinations'; END IF;
  IF (SELECT count(*) FROM public.schedule_events)<>1 THEN RAISE EXCEPTION 'Review modified calendar'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM public.tasks t JOIN before_review b USING(id) WHERE t.due_date IS DISTINCT FROM b.due_date) THEN RAISE EXCEPTION 'Due dates changed'; END IF; END $$;
INSERT INTO public.notifications(user_id,title,body,type,reference_kind) VALUES
 ('10000000-0000-0000-0000-000000000001','Schedule reminder','body','REMINDER_TASK','SCHEDULE'),
 ('10000000-0000-0000-0000-000000000001','Task reminder','body','REMINDER_TASK','TASK'),
 ('10000000-0000-0000-0000-000000000001','Plan applied','body','AI_PLAN','AI_PLAN'),
 ('10000000-0000-0000-0000-000000000002','Private other owner','body','SYSTEM',null);
SET LOCAL ROLE authenticated;
DO $$
DECLARE settings jsonb;
BEGIN
  IF (SELECT count(*) FROM public.visible_notifications)<>3 THEN RAISE EXCEPTION 'Visible list leaked or hid events'; END IF;
  settings:=public.read_personal_settings()->'experience';
  PERFORM public.save_personal_settings(gen_random_uuid(),0,'experience',jsonb_set(settings,'{schedule_reminders}','false'));
  IF EXISTS(SELECT 1 FROM public.visible_notifications WHERE title='Schedule reminder') THEN RAISE EXCEPTION 'Schedule toggle ignored'; END IF;
  IF (SELECT count(*) FROM public.visible_notifications)<>2 THEN RAISE EXCEPTION 'Wrong category filtered'; END IF;
  PERFORM public.mark_visible_notifications_read();
  IF EXISTS(SELECT 1 FROM public.visible_notifications WHERE NOT is_read) THEN RAISE EXCEPTION 'Mark all failed'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.notifications WHERE title='Schedule reminder' AND NOT is_read) THEN RAISE EXCEPTION 'Mark all changed hidden reminder'; END IF;
  IF (SELECT name FROM (SELECT public.read_personal_settings()->>'name' AS name) p)<>'Chiến' THEN RAISE EXCEPTION 'Experience save lost profile'; END IF;
END $$;
RESET ROLE;
-- Schedule reminders deep-link to the newly saved event; retries cannot duplicate.
SET LOCAL ROLE authenticated;
DO $$
DECLARE event_id uuid:=gen_random_uuid(); result_value jsonb; starts timestamptz:=clock_timestamp()+interval '5 minutes';
BEGIN
  result_value:=public.schedule_task_checked(event_id,'20000000-0000-0000-0000-000000000001',null,starts,25,10,false);
  PERFORM public.schedule_task_checked(event_id,'20000000-0000-0000-0000-000000000001',null,starts,25,10,false);
  IF result_value->>'event_id' IS NULL OR (SELECT count(*) FROM public.notifications WHERE reference_id=event_id AND reference_kind='SCHEDULE')<>1 THEN RAISE EXCEPTION 'Schedule notification target/retry failed'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
