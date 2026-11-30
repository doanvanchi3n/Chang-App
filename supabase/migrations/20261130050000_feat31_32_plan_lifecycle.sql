-- FEAT-31/32. Run after 20261130040000. No sample data or API secrets.
BEGIN;

CREATE TABLE IF NOT EXISTS public.assistant_data_preferences (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  selected_tasks boolean NOT NULL DEFAULT true,
  day_schedule boolean NOT NULL DEFAULT true,
  weekly_review boolean NOT NULL DEFAULT false,
  revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.assistant_activities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  proposal_id uuid REFERENCES public.ai_plan_proposals(id) ON DELETE SET NULL,
  kind text NOT NULL CHECK (kind IN ('DRAFT_CREATED','DRAFT_EDITED','APPLIED','REVERTED','DISCARDED')),
  snapshot jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS assistant_activities_owner_idx ON public.assistant_activities(user_id,created_at DESC,id);
ALTER TABLE public.assistant_data_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assistant_activities ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS assistant_preferences_read ON public.assistant_data_preferences;
DROP POLICY IF EXISTS assistant_activity_read ON public.assistant_activities;
CREATE POLICY assistant_preferences_read ON public.assistant_data_preferences FOR SELECT TO authenticated USING(user_id=(SELECT auth.uid()));
CREATE POLICY assistant_activity_read ON public.assistant_activities FOR SELECT TO authenticated USING(user_id=(SELECT auth.uid()));
REVOKE ALL ON public.assistant_data_preferences,public.assistant_activities FROM anon,authenticated;
GRANT SELECT ON public.assistant_data_preferences,public.assistant_activities TO authenticated;
GRANT SELECT ON public.weekly_reviews TO service_role;

ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS revision bigint NOT NULL DEFAULT 1;
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS data_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS applied_events jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS last_edit_id uuid;
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS last_edit_payload jsonb;
-- Deleting a chat must not destroy the ability to inspect/undo its applied plans.
ALTER TABLE public.ai_plan_proposals DROP CONSTRAINT IF EXISTS ai_plan_proposals_conversation_id_fkey;
ALTER TABLE public.ai_plan_proposals ADD CONSTRAINT ai_plan_proposals_conversation_id_fkey
  FOREIGN KEY(conversation_id) REFERENCES public.assistant_conversations(id) ON DELETE SET NULL;

-- Existing M44 drafts stay discoverable after this incremental migration.
INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot,created_at)
  SELECT r.user_id,r.id,'DRAFT_CREATED',to_jsonb(r)-'applied_events',r.created_at FROM public.ai_plan_proposals r
  WHERE r.planning_request IS NOT NULL AND r.draft_items IS NOT NULL
    AND NOT EXISTS(SELECT 1 FROM public.assistant_activities a WHERE a.proposal_id=r.id AND a.kind='DRAFT_CREATED');

CREATE OR REPLACE FUNCTION public.save_assistant_data_preferences(p_selected boolean,p_schedule boolean,p_review boolean,p_expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.assistant_data_preferences;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  IF p_selected IS NULL OR p_schedule IS NULL OR p_review IS NULL OR p_expected IS NULL THEN RAISE EXCEPTION 'Invalid settings' USING ERRCODE='22023'; END IF;
  SELECT * INTO r FROM public.assistant_data_preferences WHERE user_id=u;
  IF FOUND AND r.selected_tasks=p_selected AND r.day_schedule=p_schedule AND r.weekly_review=p_review THEN RETURN to_jsonb(r); END IF;
  IF coalesce(r.revision,0)<>p_expected THEN RAISE EXCEPTION 'SETTINGS_CHANGED' USING ERRCODE='40001'; END IF;
  INSERT INTO public.assistant_data_preferences(user_id,selected_tasks,day_schedule,weekly_review)
    VALUES(u,p_selected,p_schedule,p_review)
    ON CONFLICT(user_id) DO UPDATE SET selected_tasks=p_selected,day_schedule=p_schedule,weekly_review=p_review,
      revision=public.assistant_data_preferences.revision+1,updated_at=clock_timestamp() RETURNING * INTO r;
  RETURN to_jsonb(r);
END $$;

-- Keep the existing validated creation/message contracts private behind scope checks.
DO $$ BEGIN
  IF to_regprocedure('public.save_assistant_draft_v30(uuid,uuid,jsonb,jsonb)') IS NULL THEN
    ALTER FUNCTION public.save_assistant_draft(uuid,uuid,jsonb,jsonb) RENAME TO save_assistant_draft_v30;
  END IF;
  IF to_regprocedure('public.append_assistant_user_message_v30(uuid,uuid,text,jsonb)') IS NULL THEN
    ALTER FUNCTION public.append_assistant_user_message(uuid,uuid,text,jsonb) RENAME TO append_assistant_user_message_v30;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.append_assistant_user_message(p_conversation uuid,p_message uuid,p_content text,p_context jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); old public.assistant_messages; prefs public.assistant_data_preferences; ctx jsonb; today date:=(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO old FROM public.assistant_messages WHERE id=p_message;
  IF FOUND THEN
    IF old.user_id<>u OR old.conversation_id IS DISTINCT FROM p_conversation OR old.role<>'user' OR old.content IS DISTINCT FROM trim(p_content)
      OR (old.context_data-'use_weekly_review'-'review_week') IS DISTINCT FROM (p_context-'use_weekly_review'-'review_week') THEN
      RAISE EXCEPTION 'Message ID reused with different content' USING ERRCODE='22023'; END IF;
    RETURN to_jsonb(old);
  END IF;
  SELECT * INTO prefs FROM public.assistant_data_preferences WHERE user_id=u;
  IF ((p_context->>'use_selected_tasks')::boolean AND NOT coalesce(prefs.selected_tasks,true))
    OR ((p_context->>'use_day_schedule')::boolean AND NOT coalesce(prefs.day_schedule,true)) THEN
    RAISE EXCEPTION 'DATA_PERMISSION_DISABLED' USING ERRCODE='42501'; END IF;
  ctx:=(p_context-'use_weekly_review'-'review_week')||jsonb_build_object(
    'use_weekly_review',coalesce(prefs.weekly_review,false),'review_week',today-(extract(isodow FROM today)::integer-1));
  RETURN public.append_assistant_user_message_v30(p_conversation,p_message,p_content,ctx);
END $$;

CREATE OR REPLACE FUNCTION public.save_assistant_draft(p_id uuid,p_conversation uuid,p_request jsonb,p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.ai_plan_proposals; prefs public.assistant_data_preferences; used_calendar jsonb;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  IF EXISTS(SELECT 1 FROM public.ai_plan_proposals WHERE id=p_id) THEN
    PERFORM public.save_assistant_draft_v30(p_id,p_conversation,p_request,p_items);
    SELECT * INTO r FROM public.ai_plan_proposals WHERE id=p_id AND user_id=u;
    RETURN to_jsonb(r);
  END IF;
  SELECT * INTO prefs FROM public.assistant_data_preferences WHERE user_id=u;
  IF NOT coalesce(prefs.selected_tasks,true) OR ((p_request->>'use_day_schedule')::boolean AND NOT coalesce(prefs.day_schedule,true)) THEN
    RAISE EXCEPTION 'DATA_PERMISSION_DISABLED' USING ERRCODE='42501'; END IF;
  PERFORM public.save_assistant_draft_v30(p_id,p_conversation,p_request,p_items);
  IF (p_request->>'use_day_schedule')::boolean THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'start_time',e.start_time,'end_time',e.end_time) ORDER BY e.start_time,e.id),'[]'::jsonb)
      INTO used_calendar FROM public.schedule_events e WHERE e.user_id=u
        AND e.start_time<(((p_request->>'day')::date+make_interval(mins=>(p_request->>'end_minute')::integer)) AT TIME ZONE 'Asia/Ho_Chi_Minh')
        AND e.end_time>(((p_request->>'day')::date+make_interval(mins=>(p_request->>'start_minute')::integer)) AT TIME ZONE 'Asia/Ho_Chi_Minh');
  END IF;
  UPDATE public.ai_plan_proposals SET data_snapshot=jsonb_build_object('tasks',p_request->'tasks',
    'calendar',coalesce(used_calendar,'[]'::jsonb),'used_calendar',(p_request->>'use_day_schedule')::boolean,'used_weekly_review',false)
    WHERE id=p_id AND user_id=u RETURNING * INTO r;
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'DRAFT_CREATED',to_jsonb(r)-'applied_events');
  RETURN to_jsonb(r);
END $$;

-- All authenticated calendar writes use the same user lock, including direct REST writes.
CREATE OR REPLACE FUNCTION public.lock_assistant_calendar_write()
RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN PERFORM pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0)); END IF;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS assistant_calendar_write_lock ON public.schedule_events;
CREATE TRIGGER assistant_calendar_write_lock BEFORE INSERT OR UPDATE OR DELETE ON public.schedule_events
  FOR EACH STATEMENT EXECUTE FUNCTION public.lock_assistant_calendar_write();

-- Private boundary validation shared by edits and apply, always against owned live tasks.
CREATE OR REPLACE FUNCTION public.validate_assistant_plan(r public.ai_plan_proposals,p_items jsonb,p_calendar boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); item jsonb; a timestamptz; b timestamptz; prev timestamptz;
  finish timestamptz; task uuid; seen uuid[]:='{}'; title_value text; canonical jsonb:='[]'; mins integer;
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
      SELECT t.title INTO title_value FROM public.tasks t WHERE t.id=task AND t.user_id=u AND NOT t.is_archived AND t.status IN ('TODO','IN_PROGRESS') FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'TASK_UNAVAILABLE' USING ERRCODE='40001'; END IF;
      seen:=array_append(seen,task);
    END IF;
    IF p_calendar AND EXISTS(SELECT 1 FROM public.schedule_events e WHERE e.user_id=u AND e.start_time<b AND e.end_time>a) THEN
      RAISE EXCEPTION 'PLAN_CONFLICT' USING ERRCODE='40001'; END IF;
    canonical:=canonical||jsonb_build_array(jsonb_build_object('task_id',task,'title',title_value,'start_time',item->>'start_time','end_time',item->>'end_time','is_break',task IS NULL));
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
    FROM jsonb_array_elements(canonical) i WHERE i->>'task_id' IS NOT NULL;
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
      VALUES(u,(item->>'task_id')::uuid,p_id,item->>'title',CASE WHEN (item->>'is_break')::boolean THEN 'PERSONAL'::public.schedule_event_type ELSE 'STUDY'::public.schedule_event_type END,
        (item->>'start_time')::timestamptz,(item->>'end_time')::timestamptz,0,'NONE') RETURNING * INTO e;
    snapshots:=snapshots||jsonb_build_array(to_jsonb(e));
  END LOOP;
  UPDATE public.ai_plan_proposals SET status='APPLIED',applied_at=clock_timestamp(),applied_events=snapshots,revision=revision+1,updated_at=clock_timestamp()
    WHERE id=p_id RETURNING * INTO r;
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'APPLIED',to_jsonb(r));
  RETURN to_jsonb(r);
END $$;

CREATE OR REPLACE FUNCTION public.revert_assistant_plan(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.ai_plan_proposals; item jsonb; e public.schedule_events;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO r FROM public.ai_plan_proposals WHERE id=p_id AND user_id=u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan unavailable' USING ERRCODE='42501'; END IF;
  IF r.status='REVERTED' THEN RETURN to_jsonb(r); END IF;
  IF r.status<>'APPLIED' OR jsonb_array_length(r.applied_events)=0 THEN RAISE EXCEPTION 'Plan not applied' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM public.schedule_events WHERE ai_proposal_id=p_id AND user_id=u ORDER BY id FOR UPDATE;
  FOR item IN SELECT jsonb_array_elements(r.applied_events) LOOP
    SELECT * INTO e FROM public.schedule_events WHERE id=(item->>'id')::uuid AND user_id=u AND ai_proposal_id=p_id;
    IF NOT FOUND OR to_jsonb(e) IS DISTINCT FROM item THEN RAISE EXCEPTION 'UNDO_CHANGED' USING ERRCODE='40001'; END IF;
  END LOOP;
  IF (SELECT count(*) FROM public.schedule_events WHERE ai_proposal_id=p_id AND user_id=u)<>jsonb_array_length(r.applied_events) THEN
    RAISE EXCEPTION 'UNDO_CHANGED' USING ERRCODE='40001'; END IF;
  DELETE FROM public.schedule_events WHERE ai_proposal_id=p_id AND user_id=u;
  UPDATE public.ai_plan_proposals SET status='REVERTED',reverted_at=clock_timestamp(),revision=revision+1,updated_at=clock_timestamp()
    WHERE id=p_id RETURNING * INTO r;
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'REVERTED',to_jsonb(r));
  RETURN to_jsonb(r);
END $$;

CREATE OR REPLACE FUNCTION public.discard_assistant_draft(p_id uuid,p_expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); r public.ai_plan_proposals;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  SELECT * INTO r FROM public.ai_plan_proposals WHERE id=p_id AND user_id=u FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan unavailable' USING ERRCODE='42501'; END IF;
  IF r.status='DISCARDED' THEN RETURN to_jsonb(r); END IF;
  IF r.status<>'DRAFT' OR r.revision IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'DRAFT_CHANGED' USING ERRCODE='40001'; END IF;
  UPDATE public.ai_plan_proposals SET status='DISCARDED',revision=revision+1,updated_at=clock_timestamp() WHERE id=p_id RETURNING * INTO r;
  INSERT INTO public.assistant_activities(user_id,proposal_id,kind,snapshot) VALUES(u,p_id,'DISCARDED',to_jsonb(r)-'applied_events');
  RETURN to_jsonb(r);
END $$;

REVOKE ALL ON FUNCTION public.save_assistant_draft_v30(uuid,uuid,jsonb,jsonb),public.append_assistant_user_message_v30(uuid,uuid,text,jsonb),public.validate_assistant_plan(public.ai_plan_proposals,jsonb,boolean),public.lock_assistant_calendar_write() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.save_assistant_data_preferences(boolean,boolean,boolean,bigint),public.edit_assistant_draft(uuid,bigint,uuid,jsonb),public.apply_assistant_plan(uuid,bigint),public.revert_assistant_plan(uuid),public.discard_assistant_draft(uuid,bigint),public.save_assistant_draft(uuid,uuid,jsonb,jsonb),public.append_assistant_user_message(uuid,uuid,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_assistant_data_preferences(boolean,boolean,boolean,bigint),public.edit_assistant_draft(uuid,bigint,uuid,jsonb),public.apply_assistant_plan(uuid,bigint),public.revert_assistant_plan(uuid),public.discard_assistant_draft(uuid,bigint),public.save_assistant_draft(uuid,uuid,jsonb,jsonb),public.append_assistant_user_message(uuid,uuid,text,jsonb) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
