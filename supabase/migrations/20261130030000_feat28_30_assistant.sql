-- FEAT-28/29/30: conversations and drafts only. No task/calendar mutation.
BEGIN;

CREATE TABLE IF NOT EXISTS public.assistant_conversations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  title text NOT NULL DEFAULT 'Cuộc trò chuyện mới' CHECK (char_length(title) BETWEEN 1 AND 100),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS assistant_conversations_owner_idx ON public.assistant_conversations(user_id,updated_at DESC,id);
CREATE TABLE IF NOT EXISTS public.assistant_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES public.assistant_conversations(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('user','assistant')),
  content text NOT NULL CHECK (char_length(content) BETWEEN 1 AND 12000),
  context_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  planning_intent jsonb,
  reply_to uuid UNIQUE REFERENCES public.assistant_messages(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS assistant_messages_owner_thread_idx ON public.assistant_messages(user_id,conversation_id,created_at,id);
CREATE TABLE IF NOT EXISTS public.assistant_reply_requests (
  message_id uuid PRIMARY KEY REFERENCES public.assistant_messages(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  state text NOT NULL CHECK (state IN ('pending','succeeded','failed')),
  started_at timestamptz NOT NULL DEFAULT now(),
  attempt_id uuid NOT NULL DEFAULT gen_random_uuid()
);
CREATE TABLE IF NOT EXISTS public.assistant_reply_limits (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  window_start timestamptz NOT NULL,
  used integer NOT NULL CHECK(used BETWEEN 1 AND 10)
);
ALTER TABLE public.assistant_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assistant_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assistant_reply_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assistant_reply_limits ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS assistant_conversations_read ON public.assistant_conversations;
DROP POLICY IF EXISTS assistant_conversations_delete ON public.assistant_conversations;
DROP POLICY IF EXISTS assistant_messages_read ON public.assistant_messages;
CREATE POLICY assistant_conversations_read ON public.assistant_conversations FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()));
CREATE POLICY assistant_conversations_delete ON public.assistant_conversations FOR DELETE TO authenticated USING (user_id=(SELECT auth.uid()));
CREATE POLICY assistant_messages_read ON public.assistant_messages FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM public.assistant_conversations c WHERE c.id=conversation_id AND c.user_id=(SELECT auth.uid())));
REVOKE ALL ON public.assistant_conversations,public.assistant_messages,public.assistant_reply_requests FROM anon,authenticated;
REVOKE ALL ON public.assistant_reply_limits FROM anon,authenticated;
GRANT SELECT,DELETE ON public.assistant_conversations TO authenticated;
GRANT SELECT ON public.assistant_messages TO authenticated;

ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS conversation_id uuid REFERENCES public.assistant_conversations(id) ON DELETE CASCADE;
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS planning_request jsonb;
ALTER TABLE public.ai_plan_proposals ADD COLUMN IF NOT EXISTS draft_items jsonb;
CREATE INDEX IF NOT EXISTS assistant_proposals_thread_idx ON public.ai_plan_proposals(conversation_id) WHERE conversation_id IS NOT NULL;
REVOKE INSERT,UPDATE,DELETE ON public.ai_plan_proposals,public.ai_proposal_items FROM authenticated,anon;

CREATE OR REPLACE FUNCTION public.create_assistant_conversation(p_id uuid,p_title text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); row_value public.assistant_conversations;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_id IS NULL OR p_title IS NULL OR char_length(trim(p_title)) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid conversation' USING ERRCODE='22023'; END IF;
  INSERT INTO public.assistant_conversations(id,user_id,title) VALUES(p_id,u,trim(p_title)) ON CONFLICT(id) DO NOTHING;
  SELECT * INTO row_value FROM public.assistant_conversations WHERE id=p_id AND user_id=u;
  IF NOT FOUND THEN RAISE EXCEPTION 'Conversation unavailable' USING ERRCODE='42501'; END IF;
  RETURN to_jsonb(row_value);
END $$;

CREATE OR REPLACE FUNCTION public.append_assistant_user_message(p_conversation uuid,p_message uuid,p_content text,p_context jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); existing public.assistant_messages; task_id_text text; consent_tasks boolean; consent_schedule boolean;
BEGIN
  IF u IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(u::text,0));
  IF p_message IS NULL OR p_content IS NULL OR p_context IS NULL OR jsonb_typeof(p_context) IS DISTINCT FROM 'object' OR char_length(trim(p_content)) NOT BETWEEN 1 AND 6000 THEN RAISE EXCEPTION 'Invalid message' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.assistant_conversations WHERE id=p_conversation AND user_id=u) THEN RAISE EXCEPTION 'Conversation unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO existing FROM public.assistant_messages WHERE id=p_message;
  IF FOUND THEN
    IF existing.user_id<>u OR existing.conversation_id<>p_conversation OR existing.role<>'user' OR existing.content<>trim(p_content) OR existing.context_data<>p_context THEN RAISE EXCEPTION 'Message ID reused with different content' USING ERRCODE='22023'; END IF;
    RETURN to_jsonb(existing);
  END IF;
  IF jsonb_typeof(p_context->'use_selected_tasks') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p_context->'use_day_schedule') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p_context->'task_ids') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Invalid context permission' USING ERRCODE='22023'; END IF;
  consent_tasks:=(p_context->>'use_selected_tasks')::boolean;
  consent_schedule:=(p_context->>'use_day_schedule')::boolean;
  IF jsonb_array_length(p_context->'task_ids')>20 OR (NOT consent_tasks AND jsonb_array_length(p_context->'task_ids')>0) THEN RAISE EXCEPTION 'Invalid task selection' USING ERRCODE='22023'; END IF;
  IF consent_schedule AND (p_context->>'day' IS NULL OR (p_context->>'day')::date NOT BETWEEN (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AND (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date+366) THEN RAISE EXCEPTION 'Invalid schedule date' USING ERRCODE='22023'; END IF;
  FOR task_id_text IN SELECT jsonb_array_elements_text(p_context->'task_ids') LOOP
    IF NOT EXISTS(SELECT 1 FROM public.tasks t WHERE t.id=task_id_text::uuid AND t.user_id=u AND NOT t.is_archived AND t.status IN ('TODO','IN_PROGRESS')) THEN RAISE EXCEPTION 'Selected task unavailable' USING ERRCODE='42501'; END IF;
  END LOOP;
  INSERT INTO public.assistant_messages(id,conversation_id,user_id,role,content,context_data) VALUES(p_message,p_conversation,u,'user',trim(p_content),p_context) RETURNING * INTO existing;
  UPDATE public.assistant_conversations SET title=CASE WHEN title='Cuộc trò chuyện mới' THEN left(trim(p_content),70) ELSE title END,updated_at=clock_timestamp() WHERE id=p_conversation;
  RETURN to_jsonb(existing);
END $$;

-- Only the authenticated Edge Function's service client may claim/finish AI output.
CREATE OR REPLACE FUNCTION public.claim_assistant_reply(p_user uuid,p_message uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE request_row public.assistant_reply_requests; reply_row public.assistant_messages;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user::text,0));
  IF NOT EXISTS(SELECT 1 FROM public.assistant_messages m JOIN public.assistant_conversations c ON c.id=m.conversation_id WHERE m.id=p_message AND m.user_id=p_user AND c.user_id=p_user AND m.role='user') THEN RAISE EXCEPTION 'Message unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO reply_row FROM public.assistant_messages WHERE reply_to=p_message AND user_id=p_user;
  IF FOUND THEN RETURN jsonb_build_object('state','succeeded','message',to_jsonb(reply_row)); END IF;
  SELECT * INTO request_row FROM public.assistant_reply_requests WHERE message_id=p_message FOR UPDATE;
  IF FOUND AND request_row.state='pending' AND request_row.started_at>clock_timestamp()-interval '90 seconds' THEN RETURN jsonb_build_object('state','pending'); END IF;
  IF EXISTS(SELECT 1 FROM public.assistant_reply_limits WHERE user_id=p_user AND window_start>clock_timestamp()-interval '1 minute' AND used>=10) THEN
    RAISE EXCEPTION 'Too many assistant requests' USING ERRCODE='22023'; END IF;
  INSERT INTO public.assistant_reply_limits(user_id,window_start,used) VALUES(p_user,clock_timestamp(),1)
  ON CONFLICT(user_id) DO UPDATE SET
    used=CASE WHEN public.assistant_reply_limits.window_start<=clock_timestamp()-interval '1 minute' THEN 1 ELSE public.assistant_reply_limits.used+1 END,
    window_start=CASE WHEN public.assistant_reply_limits.window_start<=clock_timestamp()-interval '1 minute' THEN clock_timestamp() ELSE public.assistant_reply_limits.window_start END;
  INSERT INTO public.assistant_reply_requests(message_id,user_id,state) VALUES(p_message,p_user,'pending') ON CONFLICT(message_id) DO UPDATE SET state='pending',started_at=clock_timestamp(),attempt_id=gen_random_uuid() RETURNING * INTO request_row;
  RETURN jsonb_build_object('state','claimed','attempt_id',request_row.attempt_id);
END $$;

CREATE OR REPLACE FUNCTION public.finish_assistant_reply(p_user uuid,p_message uuid,p_attempt uuid,p_content text,p_intent jsonb,p_failed boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE request_row public.assistant_reply_requests; source_row public.assistant_messages; reply_row public.assistant_messages;
BEGIN
  SELECT * INTO request_row FROM public.assistant_reply_requests WHERE message_id=p_message AND user_id=p_user FOR UPDATE;
  IF NOT FOUND OR request_row.attempt_id<>p_attempt THEN RAISE EXCEPTION 'Reply attempt unavailable' USING ERRCODE='40001'; END IF;
  IF p_failed THEN UPDATE public.assistant_reply_requests SET state='failed' WHERE message_id=p_message; RETURN '{}'::jsonb; END IF;
  IF p_content IS NULL OR char_length(trim(p_content)) NOT BETWEEN 1 AND 12000 THEN RAISE EXCEPTION 'Invalid assistant reply' USING ERRCODE='22023'; END IF;
  SELECT * INTO source_row FROM public.assistant_messages WHERE id=p_message AND user_id=p_user;
  IF NOT FOUND THEN RAISE EXCEPTION 'Message unavailable' USING ERRCODE='42501'; END IF;
  INSERT INTO public.assistant_messages(conversation_id,user_id,role,content,planning_intent,reply_to) VALUES(source_row.conversation_id,p_user,'assistant',trim(p_content),p_intent,p_message) ON CONFLICT(reply_to) DO NOTHING;
  SELECT * INTO reply_row FROM public.assistant_messages WHERE reply_to=p_message AND user_id=p_user;
  UPDATE public.assistant_reply_requests SET state='succeeded' WHERE message_id=p_message;
  UPDATE public.assistant_conversations SET updated_at=clock_timestamp() WHERE id=source_row.conversation_id;
  RETURN to_jsonb(reply_row);
END $$;

CREATE OR REPLACE FUNCTION public.save_assistant_draft(p_id uuid,p_conversation uuid,p_request jsonb,p_items jsonb)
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
    IF (req_task->>'minutes') IS NULL OR (req_task->>'minutes')::integer NOT BETWEEN 1 AND 1440 OR NOT EXISTS(SELECT 1 FROM public.tasks t WHERE t.id=(req_task->>'task_id')::uuid AND t.user_id=u AND NOT t.is_archived AND t.status IN ('TODO','IN_PROGRESS')) THEN RAISE EXCEPTION 'Selected task unavailable' USING ERRCODE='22023'; END IF;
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
      SELECT title INTO task_title FROM public.tasks WHERE id=item_task AND user_id=u;
      task_index:=task_index+1;
    END IF;
    IF item_end-item_start<>make_interval(mins=>expected_minutes) THEN RAISE EXCEPTION 'Invalid block duration' USING ERRCODE='22023'; END IF;
    IF (p_request->>'use_day_schedule')::boolean AND EXISTS(SELECT 1 FROM public.schedule_events e WHERE e.user_id=u AND e.start_time<item_end AND e.end_time>item_start) THEN RAISE EXCEPTION 'Calendar changed; regenerate draft' USING ERRCODE='40001'; END IF;
    canonical_items:=canonical_items||jsonb_build_array(jsonb_build_object('task_id',item_task,'title',task_title,'start_time',item->>'start_time','end_time',item->>'end_time','is_break',item_task IS NULL));
    previous_end:=item_end; block_index:=block_index+1;
  END LOOP;
  -- Reject forged titles instead of persisting untrusted provider/client labels.
  IF canonical_items<>p_items THEN RAISE EXCEPTION 'Task titles changed; refresh tasks' USING ERRCODE='40001'; END IF;
  INSERT INTO public.ai_plan_proposals(id,user_id,original_prompt,conversation_id,planning_request,draft_items) VALUES(p_id,u,'Bản nháp từ yêu cầu đã kiểm tra',p_conversation,p_request,canonical_items) RETURNING * INTO old_row;
  INSERT INTO public.ai_proposal_items(proposal_id,task_id,start_time,end_time,reasoning) SELECT p_id,(block->>'task_id')::uuid,(block->>'start_time')::timestamptz,(block->>'end_time')::timestamptz,'Theo thời lượng bạn đã chọn' FROM jsonb_array_elements(canonical_items) block WHERE block->>'task_id' IS NOT NULL;
  RETURN jsonb_build_object('id',p_id,'created_at',old_row.created_at);
END $$;

REVOKE ALL ON FUNCTION public.create_assistant_conversation(uuid,text),public.append_assistant_user_message(uuid,uuid,text,jsonb),public.save_assistant_draft(uuid,uuid,jsonb,jsonb),public.claim_assistant_reply(uuid,uuid),public.finish_assistant_reply(uuid,uuid,uuid,text,jsonb,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_assistant_conversation(uuid,text),public.append_assistant_user_message(uuid,uuid,text,jsonb),public.save_assistant_draft(uuid,uuid,jsonb,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.claim_assistant_reply(uuid,uuid),public.finish_assistant_reply(uuid,uuid,uuid,text,jsonb,boolean) TO service_role;
NOTIFY pgrst,'reload schema';
COMMIT;
