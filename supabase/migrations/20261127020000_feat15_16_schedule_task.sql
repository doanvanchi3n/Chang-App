-- FEAT-15/16: chạy sau các migration trước đó. Không thêm dữ liệu mẫu.
-- Chỉ INSERT lịch mới, không di chuyển hay xóa lịch đang có.
BEGIN;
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
    INSERT INTO public.notifications(user_id,title,body,type,reference_id,scheduled_at)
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
      p_task,
      greatest(clock_timestamp(),p_start-make_interval(mins=>p_reminder))
    );
  END IF;
  RETURN jsonb_build_object('event_id',p_id,'conflicts','[]'::jsonb);
END $$;
REVOKE ALL ON FUNCTION public.schedule_task_checked(uuid,uuid,uuid,timestamptz,integer,integer,boolean)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.schedule_task_checked(uuid,uuid,uuid,timestamptz,integer,integer,boolean)
  TO authenticated;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT ON TABLE
  public.schedule_events,
  public.tasks,
  public.subtasks,
  public.projects,
  public.notifications
TO authenticated;
CREATE INDEX IF NOT EXISTS notifications_user_schedule_idx
  ON public.notifications(user_id,scheduled_at,created_at DESC);
NOTIFY pgrst, 'reload schema';
COMMIT;
