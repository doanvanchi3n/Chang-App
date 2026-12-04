import test from 'node:test';
import assert from 'node:assert/strict';
import { createAssistantHandler, parseAssistantAnswer } from './handler.mjs';

const user = '11111111-1111-4111-8111-111111111111';
const conversation = '22222222-2222-4222-8222-222222222222';
const messageId = '33333333-3333-4333-8333-333333333333';
const taskId = '44444444-4444-4444-8444-444444444444';
const env = { SUPABASE_URL: 'https://db.test', SUPABASE_ANON_KEY: 'public', SUPABASE_SERVICE_ROLE_KEY: 'server-secret',
  AI_API_URL: 'https://ai.test/chat/completions', AI_API_KEY: 'provider-secret', AI_MODEL: 'chosen-model' };
const json = data => new Response(JSON.stringify(data), { headers: { 'Content-Type': 'application/json' } });
const request = () => new Request('https://edge.test', { method: 'POST', headers: { authorization: 'Bearer user-jwt' },
  body: JSON.stringify({ conversation_id: conversation, message_id: messageId }) });

test('Unauthenticated calls cannot reach the database or provider', async () => {
  const handler = createAssistantHandler({ env, fetcher: () => { throw Error('must not fetch'); } });
  assert.equal((await handler(new Request('https://edge.test', { method: 'POST' }))).status, 401);
});
test('Provider answer validation strips unauthorized tasks and permission changes', () => {
  const content = JSON.stringify({ reply: 'Kiểm tra lại thời gian nhé.', planning_intent: {
    day: '2030-10-08', start_minute: 1200, end_minute: 1260, break_minutes: 10,
    use_day_schedule: true, tasks: [{ task_id: taskId, title: 'Bịa một công việc', minutes: 20 }],
  } });
  const parsed = parseAssistantAnswer(content, { use_day_schedule: false, use_selected_tasks: false });
  assert.deepEqual(parsed.planning_intent.tasks, []);
  assert.equal(parsed.planning_intent.use_day_schedule, false);
  assert.throws(() => parseAssistantAnswer(JSON.stringify({ reply: 123 })));
});
test('No configured API returns an honest error without a provider claim', async () => {
  const handler = createAssistantHandler({ env: { ...env, AI_API_KEY: '' }, fetcher: async url => {
    if (url.endsWith('/auth/v1/user')) return json({ id: user });
    if (url.includes('reply_to=')) return json([]);
    assert.ok(url.includes(`user_id=eq.${user}`));
    assert.ok(url.includes(`conversation_id=eq.${conversation}`));
    return json([{ id: messageId, created_at: '2030-10-08T12:00:00Z', context_data: {} }]);
  } });
  const result = await handler(request());
  assert.equal(result.status, 503);
  assert.equal((await result.json()).error.code, 'NOT_CONFIGURED');
});
test('Chat uses current conversation only, excludes unconsented calendar/tasks and keeps keys on server', async () => {
  let providerCalls = 0;
  const calls = [];
  const handler = createAssistantHandler({ env, fetcher: async (url, options) => {
    calls.push(url);
    if (url.endsWith('/auth/v1/user')) return json({ id: user });
    if (url.includes('reply_to=')) return json([]);
    if (url.endsWith('rpc/claim_assistant_reply')) return json({ state: 'claimed', attempt_id: 'attempt' });
    if (url.includes('order=created_at')) return json([{ role: 'user', content: 'Giúp mình học tối nay.' }]);
    if (url.startsWith('https://ai.test')) {
      providerCalls++;
      const body = JSON.parse(options.body);
      assert.equal(options.headers.Authorization, 'Bearer provider-secret');
      assert.equal(body.messages.length, 2);
      assert.ok(!options.body.includes('server-secret'));
      assert.ok(!options.body.includes(user));
      return json({ choices: [{ message: { content: '{"reply":"Bạn rảnh lúc nào?","planning_intent":null}' } }] });
    }
    if (url.endsWith('rpc/finish_assistant_reply')) {
      const body = JSON.parse(options.body);
      assert.equal(body.p_user, user);
      assert.equal(body.p_content, 'Bạn rảnh lúc nào?');
      return json({ id: 'reply', conversation_id: conversation, role: 'assistant', content: body.p_content, created_at: '2030-10-08T12:01:00Z' });
    }
    return json([{ id: messageId, created_at: '2030-10-08T12:00:00Z', context_data: { use_selected_tasks: false, use_day_schedule: false } }]);
  } });
  const result = await handler(request());
  assert.equal(result.status, 200);
  assert.equal(providerCalls, 1);
  assert.ok(!calls.some(url => url.includes('/tasks?') || url.includes('/schedule_events?') || url.includes('weekly_reviews')));
});
test('A persisted reply is replayed without another provider invocation', async () => {
  const handler = createAssistantHandler({ env, fetcher: async url => {
    if (url.endsWith('/auth/v1/user')) return json({ id: user });
    if (url.includes('reply_to=')) return json([{ content: 'Đã trả lời.' }]);
    assert.ok(!url.startsWith('https://ai.test'));
    return json([{ id: messageId, context_data: {} }]);
  } });
  assert.equal((await (await handler(request())).json()).message.content, 'Đã trả lời.');
});
test('Weekly notes are read only for the server-saved consent and exact owner/week', async () => {
  let noteReads = 0;
  const handler = createAssistantHandler({ env, fetcher: async (url, options) => {
    if (url.endsWith('/auth/v1/user')) return json({ id: user });
    if (url.includes('reply_to=')) return json([]);
    if (url.endsWith('rpc/claim_assistant_reply')) return json({ state: 'claimed', attempt_id: 'attempt' });
    if (url.includes('order=created_at')) return json([{ role: 'user', content: 'Nhìn lại cách học giúp mình.' }]);
    if (url.includes('weekly_reviews?')) {
      noteReads++;
      assert.ok(url.includes(`user_id=eq.${user}`));
      assert.ok(url.includes('week_start=eq.2030-10-07'));
      assert.ok(url.includes('limit=1'));
      return json([{ week_start: '2030-10-07', difficulty: 'Khó bắt đầu bài lớn', next_step: 'Chia nhỏ', helped: [] }]);
    }
    if (url.startsWith('https://ai.test')) {
      assert.ok(options.body.includes('Khó bắt đầu bài lớn'));
      return json({ choices: [{ message: { content: '{"reply":"Bạn có thể thử một bước nhỏ.","planning_intent":null}' } }] });
    }
    if (url.endsWith('rpc/finish_assistant_reply')) return json({ id: 'reply', role: 'assistant', conversation_id: conversation,
      content: 'Bạn có thể thử một bước nhỏ.', created_at: '2030-10-08T12:01:00Z' });
    assert.ok(!url.includes('/tasks?') && !url.includes('/schedule_events?'));
    return json([{ id: messageId, created_at: '2030-10-08T12:00:00Z', context_data: {
      use_selected_tasks: false, use_day_schedule: false, use_weekly_review: true, review_week: '2030-10-07',
    } }]);
  } });
  assert.equal((await handler(request())).status, 200);
  assert.equal(noteReads, 1);
});

test('Local chat patches persisted context using caller JWT and releases the claim when Ollama is offline', async () => {
  let offline = false, released = false;
  const previous = {day:'2030-10-08',start_minute:1210,end_minute:1270,break_minutes:10,tasks:[
    {task_id:taskId,title:'TOEIC',minutes:20,is_ad_hoc:true},
    {task_id:conversation,title:'Đọc tài liệu',minutes:30,is_ad_hoc:true},
  ]};
  const calls=[];
  const handler = createAssistantHandler({env:{SUPABASE_URL:env.SUPABASE_URL,SUPABASE_ANON_KEY:'public',AI_PROVIDER:'ollama'},fetcher:async(url,options)=>{
    calls.push(url);
    if(url.endsWith('/auth/v1/user'))return json({id:user});
    if(url.startsWith(env.SUPABASE_URL)) {
      assert.equal(options.headers.apikey,'public');
      assert.equal(options.headers.Authorization,'Bearer user-jwt');
    }
    if(url.includes('reply_to='))return json([]);
    if(url.includes('order=created_at')) {
      assert.ok(url.includes(`conversation_id=eq.${conversation}`));
      return json([{role:'user',content:'Chỉ sửa TOEIC thành 30 phút'},
        {role:'assistant',content:'Mình đã ghi nhận.',planning_intent:previous}]);
    }
    if(url.endsWith('rpc/claim_own_assistant_reply'))return json({state:'claimed',attempt_id:'attempt'});
    if(url==='http://127.0.0.1:11434/api/chat') {
      const body=JSON.parse(options.body);
      assert.ok(body.messages[0].content.includes('Đọc tài liệu'));
      assert.equal(options.headers.Authorization,undefined);
      if(offline)throw new TypeError('fetch failed');
      return json({message:{content:JSON.stringify({reply:'Đã sửa TOEIC.',operations:[{op:'upsert_task',title:'TOEIC',minutes:30}]})}});
    }
    if(url.endsWith('rpc/finish_own_assistant_reply')) {
      const body=JSON.parse(options.body);assert.equal(body.p_user,undefined);
      if(body.p_failed){released=true;return json(null);}
      assert.equal(body.p_intent.total_minutes,70);assert.equal(body.p_intent.excess_minutes,10);
      assert.equal(body.p_intent.tasks[1].minutes,30);assert.equal(body.p_intent.break_minutes,10);
      return json({role:'assistant',content:body.p_content,planning_intent:body.p_intent});
    }
    assert.ok(url.includes(`user_id=eq.${user}`)&&url.includes(`conversation_id=eq.${conversation}`));
    return json([{id:messageId,created_at:'2030-10-08T12:00:00Z',context_data:{}}]);
  }});
  assert.equal((await handler(request())).status,200);
  offline=true;
  const result=await handler(request());
  assert.equal(result.status,502);assert.match((await result.json()).error.message,/Tin nhắn được giữ/);
  assert.ok(released);
  assert.ok(!calls.some(url=>url.includes('/tasks?')||url.includes('/schedule_events?')||url.includes('weekly_reviews')));
});
