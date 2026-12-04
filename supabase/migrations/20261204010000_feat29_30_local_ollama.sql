-- FEAT-29/30 local Ollama. Run AFTER 20261203010000. No sample data.
BEGIN;
-- Laptop uses the caller JWT and public key; no service-role key on LAN.
CREATE OR REPLACE FUNCTION public.claim_own_assistant_reply(p_message uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  RETURN public.claim_assistant_reply(auth.uid(),p_message);
END $$;
CREATE OR REPLACE FUNCTION public.finish_own_assistant_reply(p_message uuid,p_attempt uuid,p_content text,p_intent jsonb,p_failed boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_intent IS NOT NULL AND (jsonb_typeof(p_intent)<>'object' OR octet_length(p_intent::text)>24000) THEN RAISE EXCEPTION 'Invalid intent' USING ERRCODE='22023'; END IF;
  RETURN public.finish_assistant_reply(auth.uid(),p_message,p_attempt,p_content,p_intent,p_failed);
END $$;
REVOKE ALL ON FUNCTION public.claim_own_assistant_reply(uuid),public.finish_own_assistant_reply(uuid,uuid,text,jsonb,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_own_assistant_reply(uuid),public.finish_own_assistant_reply(uuid,uuid,text,jsonb,boolean) TO authenticated;
-- Ad hoc activity UUIDs identify draft blocks only; applying never creates tasks.
CREATE OR REPLACE FUNCTION public.save_assistant_draft_v30(p_id uuid,p_conversation uuid,p_request jsonb,p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); old_row public.ai_plan_proposals; req_task jsonb; item jsonb; chosen_date date; from_min integer; to_min integer; rest_min integer; expected_count integer; task_count integer; block_index integer:=0; task_index integer:=0; expected_minutes integer; item_start timestamptz; item_end timestamptz; previous_end timestamptz; task_title text; item_task uuid; canonical_items jsonb:='[]'::jsonb; study_total integer:=0;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  IF p_id IS NULL OR p_request IS NULL OR p_items IS NULL
    OR jsonb_typeof(p_request) IS DISTINCT FROM 'object'
    OR jsonb_typeof(p_items) IS DISTINCT FROM 'array'
    OR jsonb_typeof(p_request->'tasks') IS DISTINCT FROM 'array'
    OR (p_request->>'keep_existing')::boolean IS DISTINCT FROM true
    OR jsonb_typeof(p_request->'use_selected_tasks') IS DISTINCT FROM 'boolean'
    OR (p_request->>'use_selected_tasks')::boolean IS DISTINCT FROM true
    OR jsonb_typeof(p_request->'use_day_schedule') IS DISTINCT FROM 'boolean'
    THEN RAISE EXCEPTION 'Invalid draft request' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.assistant_conversations WHERE id=p_conversation AND user_id=u) THEN RAISE EXCEPTION 'Conversation unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO old_row FROM public.ai_plan_proposals WHERE id=p_id;
  IF FOUND THEN
    IF old_row.user_id<>u OR old_row.conversation_id IS DISTINCT FROM p_conversation OR old_row.planning_request IS DISTINCT FROM p_request OR old_row.draft_items IS DISTINCT FROM p_items THEN RAISE EXCEPTION 'Draft ID reused with different content' USING ERRCODE='22023'; END IF;
    RETURN jsonb_build_object('id',old_row.id,'created_at',old_row.created_at);
  END IF;
  chosen_date:=(p_request->>'day')::date; from_min:=(p_request->>'start_minute')::integer; to_min:=(p_request->>'end_minute')::integer; rest_min:=(p_request->>'break_minutes')::integer;
  IF chosen_date IS NULL OR chosen_date NOT BETWEEN (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AND (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date+366 OR from_min IS NULL OR to_min IS NULL OR rest_min IS NULL OR from_min<0 OR to_min>1440 OR from_min>=to_min OR rest_min NOT BETWEEN 0 AND 120 THEN RAISE EXCEPTION 'Invalid planning window' USING ERRCODE='22023'; END IF;
  IF ((chosen_date+make_interval(mins=>from_min)) AT TIME ZONE 'Asia/Ho_Chi_Minh')<clock_timestamp() THEN
    RAISE EXCEPTION 'Planning window has already started' USING ERRCODE='22023'; END IF;
  task_count:=jsonb_array_length(p_request->'tasks');
  IF task_count NOT BETWEEN 1 AND 20 OR (SELECT count(DISTINCT task_value->>'task_id') FROM jsonb_array_elements(p_request->'tasks') task_value)<>task_count THEN RAISE EXCEPTION 'Invalid task selection' USING ERRCODE='22023'; END IF;
  FOR req_task IN SELECT jsonb_array_elements(p_request->'tasks') LOOP
    IF (req_task->>'minutes') IS NULL OR (req_task->>'minutes')::integer NOT BETWEEN 1 AND 1440
      OR (req_task ? 'is_ad_hoc' AND jsonb_typeof(req_task->'is_ad_hoc') IS DISTINCT FROM 'boolean') THEN RAISE EXCEPTION 'Invalid study activity' USING ERRCODE='22023'; END IF;
    PERFORM (req_task->>'task_id')::uuid;
    IF coalesce((req_task->>'is_ad_hoc')::boolean,false) THEN
      IF req_task->>'task_id' IS NULL OR jsonb_typeof(req_task->'title') IS DISTINCT FROM 'string' OR char_length(trim(req_task->>'title')) NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'Invalid activity title' USING ERRCODE='22023'; END IF;
    ELSIF NOT EXISTS(SELECT 1 FROM public.tasks t WHERE t.id=(req_task->>'task_id')::uuid AND t.user_id=u AND NOT t.is_archived AND t.status IN ('TODO','IN_PROGRESS')) THEN RAISE EXCEPTION 'Selected task unavailable' USING ERRCODE='22023'; END IF;
    study_total:=study_total+(req_task->>'minutes')::integer;
  END LOOP;
  IF study_total+rest_min*(task_count-1)>to_min-from_min THEN RAISE EXCEPTION 'Insufficient planning window' USING ERRCODE='22023'; END IF;
  expected_count:=task_count+CASE WHEN rest_min>0 THEN task_count-1 ELSE 0 END;
  IF jsonb_array_length(p_items)<>expected_count THEN RAISE EXCEPTION 'Invalid draft blocks' USING ERRCODE='22023'; END IF;
  FOR item IN SELECT jsonb_array_elements(p_items) LOOP
    item_start:=(item->>'start_time')::timestamptz; item_end:=(item->>'end_time')::timestamptz;
    IF item_start IS NULL OR item_end IS NULL OR item_start<((chosen_date+make_interval(mins=>from_min)) AT TIME ZONE 'Asia/Ho_Chi_Minh') OR item_end>((chosen_date+make_interval(mins=>to_min)) AT TIME ZONE 'Asia/Ho_Chi_Minh') OR item_end<=item_start OR (previous_end IS NOT NULL AND item_start<previous_end) THEN RAISE EXCEPTION 'Invalid draft times' USING ERRCODE='22023'; END IF;
    IF rest_min>0 AND block_index%2=1 THEN
      expected_minutes:=rest_min; item_task:=NULL; task_title:='Nghỉ giữa hai việc';
      IF item->>'task_id' IS NOT NULL OR (item->>'is_break')::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'Invalid break' USING ERRCODE='22023'; END IF;
    ELSE
      req_task:=p_request->'tasks'->task_index; item_task:=(req_task->>'task_id')::uuid; expected_minutes:=(req_task->>'minutes')::integer;
      IF item->>'task_id' IS DISTINCT FROM item_task::text OR (item->>'is_break')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'Invalid task block' USING ERRCODE='22023'; END IF;
      IF coalesce((req_task->>'is_ad_hoc')::boolean,false) THEN task_title:=trim(req_task->>'title'); ELSE SELECT title INTO task_title FROM public.tasks WHERE id=item_task AND user_id=u; END IF;
      task_index:=task_index+1;
    END IF;
    IF item_end-item_start<>make_interval(mins=>expected_minutes) THEN RAISE EXCEPTION 'Invalid block duration' USING ERRCODE='22023'; END IF;
    IF (p_request->>'use_day_schedule')::boolean AND EXISTS(SELECT 1 FROM public.schedule_events e WHERE e.user_id=u AND e.start_time<item_end AND e.end_time>item_start) THEN RAISE EXCEPTION 'Calendar changed; regenerate draft' USING ERRCODE='40001'; END IF;
    canonical_items:=canonical_items||jsonb_build_array(jsonb_build_object('task_id',item_task,'title',task_title,'start_time',item->>'start_time','end_time',item->>'end_time','is_break',item_task IS NULL)||CASE WHEN item_task IS NOT NULL AND coalesce((req_task->>'is_ad_hoc')::boolean,false) THEN '{"is_ad_hoc":true}'::jsonb ELSE '{}'::jsonb END);
    previous_end:=item_end; block_index:=block_index+1;
  END LOOP;
  -- Reject forged titles instead of persisting untrusted provider/client labels.
  IF canonical_items<>p_items THEN RAISE EXCEPTION 'Task titles changed; refresh tasks' USING ERRCODE='40001'; END IF;
  INSERT INTO public.ai_plan_proposals(id,user_id,original_prompt,conversation_id,planning_request,draft_items) VALUES(p_id,u,'Bản nháp từ yêu cầu đã kiểm tra',p_conversation,p_request,canonical_items) RETURNING * INTO old_row;
  INSERT INTO public.ai_proposal_items(proposal_id,task_id,start_time,end_time,reasoning) SELECT p_id,(block->>'task_id')::uuid,(block->>'start_time')::timestamptz,(block->>'end_time')::timestamptz,'Theo thời lượng bạn đã chọn' FROM jsonb_array_elements(canonical_items) block WHERE block->>'task_id' IS NOT NULL AND NOT coalesce((block->>'is_ad_hoc')::boolean,false);
  RETURN jsonb_build_object('id',p_id,'created_at',old_row.created_at);
END $$;

CREATE OR REPLACE FUNCTION public.validate_assistant_plan(r public.ai_plan_proposals,p_items jsonb,p_calendar boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); item jsonb; a timestamptz; b timestamptz; prev timestamptz;
  finish timestamptz; task uuid; seen uuid[]:='{}'; title_value text; selected_task jsonb; adhoc boolean; canonical jsonb:='[]'; mins integer;
BEGIN
  IF u IS NULL OR r.user_id IS DISTINCT FROM u THEN RAISE EXCEPTION 'Plan unavailable' USING ERRCODE='42501'; END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 39 THEN
    RAISE EXCEPTION 'Invalid blocks' USING ERRCODE='22023'; END IF;
  prev:=((r.planning_request->>'day')::date+make_interval(mins=>(r.planning_request->>'start_minute')::integer)) AT TIME ZONE 'Asia/Ho_Chi_Minh';
  finish:=((r.planning_request->>'day')::date+make_interval(mins=>(r.planning_request->>'end_minute')::integer)) AT TIME ZONE 'Asia/Ho_Chi_Minh';
  FOR item IN SELECT jsonb_array_elements(p_items) LOOP
    a:=(item->>'start_time')::timestamptz; b:=(item->>'end_time')::timestamptz; task:=(item->>'task_id')::uuid;
    IF a IS NULL OR b IS NULL OR a<prev OR b>finish OR b<=a OR date_trunc('minute',a)<>a OR date_trunc('minute',b)<>b THEN
      RAISE EXCEPTION 'Invalid block time' USING ERRCODE='22023'; END IF;
    mins:=extract(epoch FROM b-a)::integer/60;
    IF jsonb_typeof(item->'is_break') IS DISTINCT FROM 'boolean' OR (item->>'is_break')::boolean IS DISTINCT FROM (task IS NULL) THEN
      RAISE EXCEPTION 'Invalid block type' USING ERRCODE='22023'; END IF;
    IF task IS NULL THEN
      IF mins>120 THEN RAISE EXCEPTION 'Invalid break' USING ERRCODE='22023'; END IF;
      title_value:='Nghỉ giữa hai việc';
    ELSE
      IF task=ANY(seen) OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r.planning_request->'tasks') t WHERE t->>'task_id'=task::text) THEN
        RAISE EXCEPTION 'Invalid task selection' USING ERRCODE='22023'; END IF;
      SELECT t INTO selected_task FROM jsonb_array_elements(r.planning_request->'tasks') t WHERE t->>'task_id'=task::text;
      adhoc:=coalesce((selected_task->>'is_ad_hoc')::boolean,false);
      IF adhoc THEN title_value:=trim(selected_task->>'title');
      ELSE
        SELECT t.title INTO title_value FROM public.tasks t WHERE t.id=task AND t.user_id=u AND NOT t.is_archived AND t.status IN ('TODO','IN_PROGRESS') FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'TASK_UNAVAILABLE' USING ERRCODE='40001'; END IF;
      END IF;
      IF coalesce((item->>'is_ad_hoc')::boolean,false) IS DISTINCT FROM adhoc THEN RAISE EXCEPTION 'Invalid activity reference' USING ERRCODE='22023'; END IF;
      seen:=array_append(seen,task);
    END IF;
    IF p_calendar AND EXISTS(SELECT 1 FROM public.schedule_events e WHERE e.user_id=u AND e.start_time<b AND e.end_time>a) THEN
      RAISE EXCEPTION 'PLAN_CONFLICT' USING ERRCODE='40001'; END IF;
    canonical:=canonical||jsonb_build_array(jsonb_build_object('task_id',task,'title',title_value,'start_time',item->>'start_time','end_time',item->>'end_time','is_break',task IS NULL)||CASE WHEN task IS NOT NULL AND adhoc THEN '{"is_ad_hoc":true}'::jsonb ELSE '{}'::jsonb END);
    prev:=b;
  END LOOP;
  IF cardinality(seen)=0 THEN RAISE EXCEPTION 'At least one study block required' USING ERRCODE='22023'; END IF;
  RETURN canonical;
END $$;

CREATE OR REPLACE FUNCTION public.edit_assistant_draft(p_id uuid,p_expected bigint,p_edit uuid,p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.ai_plan_proposals; canonical jsonb;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO r FROM public.ai_plan_proposals WHERE id=p_id AND user_id=u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan unavailable' USING ERRCODE='42501'; END IF;
  IF p_edit IS NOT NULL AND r.last_edit_id=p_edit AND r.last_edit_payload=p_items THEN RETURN to_jsonb(r); END IF;
  IF r.status<>'DRAFT' OR r.revision IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'DRAFT_CHANGED' USING ERRCODE='40001'; END IF;
  IF p_edit IS NULL THEN RAISE EXCEPTION 'Missing edit ID' USING ERRCODE='22023'; END IF;
  canonical:=public.validate_assistant_plan(r,p_items,(r.planning_request->>'use_day_schedule')::boolean);
  UPDATE public.ai_plan_proposals SET draft_items=canonical,revision=revision+1,updated_at=clock_timestamp(),last_edit_id=p_edit,last_edit_payload=p_items
    WHERE id=p_id RETURNING * INTO r;
  DELETE FROM public.ai_proposal_items WHERE proposal_id=p_id;
  INSERT INTO public.ai_proposal_items(proposal_id,task_id,start_time,end_time,reasoning)
    SELECT p_id,(i->>'task_id')::uuid,(i->>'start_time')::timestamptz,(i->>'end_time')::timestamptz,'Bạn đã chỉnh sửa bản nháp'
    FROM jsonb_array_elements(canonical) i WHERE i->>'task_id' IS NOT NULL AND NOT coalesce((i->>'is_ad_hoc')::boolean,false);
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'DRAFT_EDITED',to_jsonb(r)-'applied_events');
  RETURN to_jsonb(r);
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
      VALUES(u,CASE WHEN coalesce((item->>'is_ad_hoc')::boolean,false) THEN NULL ELSE (item->>'task_id')::uuid END,p_id,item->>'title',CASE WHEN (item->>'is_break')::boolean THEN 'PERSONAL'::public.schedule_event_type ELSE 'STUDY'::public.schedule_event_type END,
        (item->>'start_time')::timestamptz,(item->>'end_time')::timestamptz,0,'NONE') RETURNING * INTO e;
    snapshots:=snapshots||jsonb_build_array(to_jsonb(e));
  END LOOP;
  UPDATE public.ai_plan_proposals SET status='APPLIED',applied_at=clock_timestamp(),applied_events=snapshots,revision=revision+1,updated_at=clock_timestamp()
    WHERE id=p_id RETURNING * INTO r;
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'APPLIED',to_jsonb(r));
  INSERT INTO public.notifications(user_id,title,body,type,reference_id,reference_kind) VALUES(u,'Kế hoạch đã được áp dụng','Đã thêm '||jsonb_array_length(canonical)||' khung vào lịch theo xác nhận của bạn.','AI_PLAN',p_id,'AI_PLAN');
  RETURN to_jsonb(r);
END $$;


REVOKE ALL ON FUNCTION public.save_assistant_draft_v30(uuid,uuid,jsonb,jsonb),public.validate_assistant_plan(public.ai_plan_proposals,jsonb,boolean) FROM PUBLIC,anon,authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
