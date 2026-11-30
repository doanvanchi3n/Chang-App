-- Run on a disposable database after the migrations. All test data rolls back.
BEGIN;
INSERT INTO auth.users(id,email) VALUES
 ('10000000-0000-4000-8000-000000000001','feat31-owner@example.test'),
 ('10000000-0000-4000-8000-000000000002','feat31-other@example.test');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
DO $$
DECLARE
  u uuid:=auth.uid(); c uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); p2 uuid:=gen_random_uuid(); p3 uuid:=gen_random_uuid();
  t1 uuid:=gen_random_uuid(); t2 uuid:=gen_random_uuid(); edit_id uuid:=gen_random_uuid(); msg uuid:=gen_random_uuid();
  d date:=((now()+interval '1 day') AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
  a timestamptz; req jsonb; blocks jsonb; edited jsonb; r jsonb; prefs jsonb; original_event public.schedule_events; saved_event public.schedule_events;
  e_id uuid; n integer;
BEGIN
  a:=(d+time '20:10') AT TIME ZONE 'Asia/Ho_Chi_Minh';
  INSERT INTO public.tasks(id,user_id,title) VALUES(t1,u,'Ôn TOEIC'),(t2,u,'Đọc tài liệu');
  INSERT INTO public.schedule_events(user_id,title,event_type,start_time,end_time)
    VALUES(u,'Tiếng Anh','CLASS',a-interval '70 minutes',a-interval '10 minutes') RETURNING * INTO original_event;
  PERFORM public.create_assistant_conversation(c,'Kiểm tra kế hoạch');
  req:=jsonb_build_object('day',d,'start_minute',1210,'end_minute',1270,'break_minutes',10,
    'use_selected_tasks',true,'use_day_schedule',true,'keep_existing',true,'tasks',jsonb_build_array(
      jsonb_build_object('task_id',t1,'title','Ôn TOEIC','minutes',20),jsonb_build_object('task_id',t2,'title','Đọc tài liệu','minutes',30)));
  blocks:=jsonb_build_array(
    jsonb_build_object('task_id',t1,'title','Ôn TOEIC','start_time',a,'end_time',a+interval '20 minutes','is_break',false),
    jsonb_build_object('task_id',NULL,'title','Nghỉ giữa hai việc','start_time',a+interval '20 minutes','end_time',a+interval '30 minutes','is_break',true),
    jsonb_build_object('task_id',t2,'title','Đọc tài liệu','start_time',a+interval '30 minutes','end_time',a+interval '60 minutes','is_break',false));
  r:=public.save_assistant_draft(p,c,req,blocks);
  IF (SELECT count(*) FROM public.schedule_events WHERE ai_proposal_id=p)<>0 THEN RAISE EXCEPTION 'Draft changed calendar'; END IF;
  edited:=jsonb_build_array(
    jsonb_build_object('task_id',t2,'title','Đọc tài liệu','start_time',a,'end_time',a+interval '30 minutes','is_break',false),
    jsonb_build_object('task_id',NULL,'title','Nghỉ giữa hai việc','start_time',a+interval '30 minutes','end_time',a+interval '40 minutes','is_break',true),
    jsonb_build_object('task_id',t1,'title','Ôn TOEIC','start_time',a+interval '40 minutes','end_time',a+interval '60 minutes','is_break',false));
  r:=public.edit_assistant_draft(p,1,edit_id,edited);
  r:=public.edit_assistant_draft(p,1,edit_id,edited);
  IF (r->>'revision')::integer<>2 OR (SELECT count(*) FROM public.assistant_activities WHERE proposal_id=p)<>2 THEN RAISE EXCEPTION 'Edit retry duplicated history'; END IF;
  BEGIN PERFORM public.edit_assistant_draft(p,1,gen_random_uuid(),blocks); RAISE EXCEPTION 'Stale edit accepted'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  BEGIN PERFORM public.apply_assistant_plan(p,1); RAISE EXCEPTION 'Stale apply accepted'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  r:=public.apply_assistant_plan(p,2);
  r:=public.apply_assistant_plan(p,2);
  IF (SELECT count(*) FROM public.schedule_events WHERE ai_proposal_id=p)<>3 THEN RAISE EXCEPTION 'Apply not exactly once'; END IF;
  IF (SELECT count(*) FROM public.tasks WHERE id IN(t1,t2) AND status='TODO')<>2 THEN RAISE EXCEPTION 'Apply changed tasks'; END IF;
  r:=public.revert_assistant_plan(p); r:=public.revert_assistant_plan(p);
  IF r->>'status'<>'REVERTED' OR EXISTS(SELECT 1 FROM public.schedule_events WHERE ai_proposal_id=p) THEN RAISE EXCEPTION 'Undo failed'; END IF;
  SELECT * INTO saved_event FROM public.schedule_events WHERE id=original_event.id;
  IF saved_event IS DISTINCT FROM original_event THEN RAISE EXCEPTION 'Unrelated event changed'; END IF;
  IF (SELECT count(*) FROM public.assistant_activities WHERE proposal_id=p AND kind='APPLIED')<>1 OR
    (SELECT count(*) FROM public.assistant_activities WHERE proposal_id=p AND kind='REVERTED')<>1 THEN RAISE EXCEPTION 'Apply/undo replay duplicated history'; END IF;

  -- Undo detects an edited/deleted event and rolls back the whole batch.
  r:=public.save_assistant_draft(p2,c,req,blocks); r:=public.apply_assistant_plan(p2,1);
  SELECT id INTO e_id FROM public.schedule_events WHERE ai_proposal_id=p2 ORDER BY start_time LIMIT 1;
  UPDATE public.schedule_events SET title='Đã tự chỉnh sau khi áp dụng' WHERE id=e_id;
  BEGIN PERFORM public.revert_assistant_plan(p2); RAISE EXCEPTION 'Changed event removed'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  IF (SELECT count(*) FROM public.schedule_events WHERE ai_proposal_id=p2)<>3 THEN RAISE EXCEPTION 'Undo partially deleted batch'; END IF;
  DELETE FROM public.schedule_events WHERE id=e_id;
  BEGIN PERFORM public.revert_assistant_plan(p2); RAISE EXCEPTION 'Deleted event ignored'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  IF (SELECT count(*) FROM public.schedule_events WHERE ai_proposal_id=p2)<>2 THEN RAISE EXCEPTION 'Undo removed remaining changed batch'; END IF;

  -- Calendar consent off never bypasses conflict checks at apply.
  req:=req||'{"use_day_schedule":false}'::jsonb;
  r:=public.save_assistant_draft(p3,c,req,blocks);
  SELECT count(*) INTO n FROM public.schedule_events;
  BEGIN PERFORM public.apply_assistant_plan(p3,1); RAISE EXCEPTION 'Overlap applied'; EXCEPTION WHEN serialization_failure THEN NULL; END;
  IF (SELECT count(*) FROM public.schedule_events)<>n THEN RAISE EXCEPTION 'Conflict partially inserted'; END IF;
  r:=public.discard_assistant_draft(p3,1); r:=public.discard_assistant_draft(p3,1);
  BEGIN PERFORM public.apply_assistant_plan(p3,2); RAISE EXCEPTION 'Discarded plan applied'; EXCEPTION WHEN serialization_failure THEN NULL; END;

  -- Global scope is enforced server-side; replay retains its original consent snapshot.
  prefs:=public.save_assistant_data_preferences(false,false,true,0);
  BEGIN PERFORM public.save_assistant_draft(gen_random_uuid(),c,req,blocks); RAISE EXCEPTION 'Disabled task permission ignored'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  r:=public.append_assistant_user_message(c,msg,'Tin nhắn đầu', '{"use_selected_tasks":false,"task_ids":[],"use_day_schedule":false,"day":null}');
  IF r->'context_data'->>'use_weekly_review'<>'true' THEN RAISE EXCEPTION 'Weekly consent not recorded'; END IF;
  prefs:=public.save_assistant_data_preferences(true,true,false,1);
  r:=public.append_assistant_user_message(c,msg,'Tin nhắn đầu', '{"use_selected_tasks":false,"task_ids":[],"use_day_schedule":false,"day":null}');
  IF r->'context_data'->>'use_weekly_review'<>'true' THEN RAISE EXCEPTION 'Replay changed consent'; END IF;
  r:=public.append_assistant_user_message(c,gen_random_uuid(),'Tin nhắn mới', '{"use_selected_tasks":false,"task_ids":[],"use_day_schedule":false,"day":null,"use_weekly_review":true}');
  IF r->'context_data'->>'use_weekly_review'<>'false' THEN RAISE EXCEPTION 'Client forged weekly consent'; END IF;
  DELETE FROM public.assistant_conversations WHERE id=c;
  IF NOT EXISTS(SELECT 1 FROM public.ai_plan_proposals WHERE id=p2 AND conversation_id IS NULL) THEN RAISE EXCEPTION 'Chat deletion destroyed plan history'; END IF;
  IF has_function_privilege(current_user,'public.save_assistant_draft_v30(uuid,uuid,jsonb,jsonb)','EXECUTE') THEN RAISE EXCEPTION 'Private RPC exposed'; END IF;

  PERFORM set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
  IF EXISTS(SELECT 1 FROM public.ai_plan_proposals WHERE id=p2) OR EXISTS(SELECT 1 FROM public.assistant_activities) THEN RAISE EXCEPTION 'Owner data leaked'; END IF;
  BEGIN PERFORM public.revert_assistant_plan(p2); RAISE EXCEPTION 'Other owner undo accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RAISE NOTICE 'PASS: draft/edit/apply/retry/undo/conflict/permissions/owner isolation/chat deletion';
END $$;
ROLLBACK;
