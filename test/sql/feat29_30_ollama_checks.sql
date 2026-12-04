-- Disposable PostgreSQL only, after all migrations. All fixtures rollback.
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('10000000-0000-4000-8000-000000000001','demo-one@example.test'),('10000000-0000-4000-8000-000000000002','demo-two@example.test');
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE authenticated;
SELECT public.create_assistant_conversation('20000000-0000-4000-8000-000000000001','Demo');
SELECT public.append_assistant_user_message('20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','Xếp lịch học','{"use_selected_tasks":false,"task_ids":[],"use_day_schedule":false,"day":null}');
DO $$ DECLARE claimed jsonb; BEGIN
  claimed:=public.claim_own_assistant_reply('30000000-0000-4000-8000-000000000001');
  IF claimed->>'state'<>'claimed' THEN RAISE EXCEPTION 'Claim failed'; END IF;
  IF public.claim_own_assistant_reply('30000000-0000-4000-8000-000000000001')->>'state'<>'pending' THEN RAISE EXCEPTION 'Concurrent claim allowed'; END IF;
  PERFORM public.finish_own_assistant_reply('30000000-0000-4000-8000-000000000001',(claimed->>'attempt_id')::uuid,'Bạn muốn học lúc nào?',null,false);
  IF public.claim_own_assistant_reply('30000000-0000-4000-8000-000000000001')->>'state'<>'succeeded' THEN RAISE EXCEPTION 'Reply retry duplicated'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
DO $$ BEGIN
  BEGIN PERFORM public.claim_own_assistant_reply('30000000-0000-4000-8000-000000000001');RAISE EXCEPTION 'Cross-owner claim allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  IF EXISTS(SELECT 1 FROM public.assistant_messages) THEN RAISE EXCEPTION 'RLS message leak'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
INSERT INTO public.schedule_events(id,user_id,title,start_time,end_time) VALUES('40000000-0000-4000-8000-000000000001',auth.uid(),'Tiếng Anh',(((now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date+1)+time '19:00') AT TIME ZONE 'Asia/Ho_Chi_Minh',(((now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date+1)+time '20:00') AT TIME ZONE 'Asia/Ho_Chi_Minh');
DO $$
DECLARE day_value date:=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date+1; start_value timestamptz; request_value jsonb; blocks jsonb; plan jsonb; old_event jsonb;
BEGIN
  start_value:=(day_value+time '20:10') AT TIME ZONE 'Asia/Ho_Chi_Minh';
  SELECT to_jsonb(e) INTO old_event FROM public.schedule_events e WHERE id='40000000-0000-4000-8000-000000000001';
  request_value:=jsonb_build_object('day',day_value,'start_minute',1210,'end_minute',1270,'break_minutes',10,'keep_existing',true,'use_selected_tasks',true,'use_day_schedule',true,'tasks',jsonb_build_array(
    jsonb_build_object('task_id','50000000-0000-4000-8000-000000000001','title','Ôn TOEIC','minutes',20,'is_ad_hoc',true),
    jsonb_build_object('task_id','50000000-0000-4000-8000-000000000002','title','Đọc tài liệu','minutes',30,'is_ad_hoc',true)));
  blocks:=jsonb_build_array(
    jsonb_build_object('task_id','50000000-0000-4000-8000-000000000001','title','Ôn TOEIC','start_time',start_value,'end_time',start_value+interval '20 minutes','is_break',false,'is_ad_hoc',true),
    jsonb_build_object('task_id',null,'title','Nghỉ giữa hai việc','start_time',start_value+interval '20 minutes','end_time',start_value+interval '30 minutes','is_break',true),
    jsonb_build_object('task_id','50000000-0000-4000-8000-000000000002','title','Đọc tài liệu','start_time',start_value+interval '30 minutes','end_time',start_value+interval '60 minutes','is_break',false,'is_ad_hoc',true));
  BEGIN PERFORM public.save_assistant_draft(gen_random_uuid(),'20000000-0000-4000-8000-000000000001',jsonb_set(request_value,'{tasks,0,minutes}','30'),blocks);RAISE EXCEPTION 'Overfull request saved';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
  plan:=public.save_assistant_draft('60000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',request_value,blocks);
  IF EXISTS(SELECT 1 FROM public.tasks) OR (SELECT count(*) FROM public.schedule_events)<>1 THEN RAISE EXCEPTION 'Draft wrote business data'; END IF;
  PERFORM public.apply_assistant_plan((plan->>'id')::uuid,(plan->>'revision')::bigint);
  PERFORM public.apply_assistant_plan((plan->>'id')::uuid,(plan->>'revision')::bigint);
  IF (SELECT count(*) FROM public.schedule_events)<>4 OR EXISTS(SELECT 1 FROM public.tasks) OR EXISTS(SELECT 1 FROM public.schedule_events WHERE ai_proposal_id=(plan->>'id')::uuid AND task_id IS NOT NULL) THEN RAISE EXCEPTION 'Apply created tasks or duplicated events'; END IF;
  IF old_event IS DISTINCT FROM (SELECT to_jsonb(e) FROM public.schedule_events e WHERE id='40000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Existing event modified'; END IF;
  PERFORM public.revert_assistant_plan((plan->>'id')::uuid);
  IF (SELECT count(*) FROM public.schedule_events)<>1 THEN RAISE EXCEPTION 'Undo modified another event'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
