import test from 'node:test';
import assert from 'node:assert/strict';
import { applyPlanningOperations, ollamaReply } from './ollama.mjs';

const initial = { reply: 'Mình đã ghi nhận.', operations: [
  { op: 'set_window', start_time: '20:10', end_time: '21:10' },
  { op: 'upsert_task', title: 'Ôn TOEIC', minutes: 20 },
  { op: 'set_break', minutes: 10 },
  { op: 'upsert_task', title: 'Đọc tài liệu', minutes: 30 },
] };

test('FEAT-29: structured patches preserve unaffected activities and report the exact excess', () => {
  const first = applyPlanningOperations(initial, null, '2030-10-08');
  assert.equal(first.planning_intent.total_minutes, 60);
  assert.equal(first.planning_intent.excess_minutes, 0);
  const second = applyPlanningOperations({ reply: 'Đã sửa TOEIC.', operations: [
    { op: 'upsert_task', title: 'TOEIC', minutes: 30 },
  ] }, first.planning_intent, '2030-10-08');
  assert.deepEqual(second.planning_intent.tasks.map(t => [t.title, t.minutes]), [['Ôn TOEIC',30],['Đọc tài liệu',30]]);
  assert.equal(second.planning_intent.break_minutes, 10);
  assert.equal(second.planning_intent.start_minute, 1210);
  assert.equal(second.planning_intent.end_minute, 1270);
  assert.equal(second.planning_intent.excess_minutes, 10);
  assert.match(second.reply, /vượt 10 phút/);
  assert.equal(second.planning_intent.tasks[0].task_id, first.planning_intent.tasks[0].task_id);
  const third=applyPlanningOperations({reply:'Đã sửa đọc tài liệu.',operations:[{op:'upsert_task',title:'đọc tài liệu',minutes:20}]},second.planning_intent,'2030-10-08');
  assert.equal(third.planning_intent.tasks.length,2);
  assert.equal(third.planning_intent.tasks[1].minutes,20);
});
test('FEAT-29: missing constraints prompt a question; malformed changes never erase prior state', () => {
  const result = applyPlanningOperations({reply:'Bạn muốn học từ mấy giờ đến mấy giờ?',operations:[{op:'upsert_task',title:'TOEIC',minutes:20}]},null,'2030-10-08');
  assert.equal(result.planning_intent.start_minute, null);
  assert.ok(result.planning_intent.missing.includes('window'));
  assert.throws(()=>applyPlanningOperations({reply:'x',operations:[{op:'set_break',minutes:-1}]},result.planning_intent,'2030-10-08'));
  assert.equal(result.planning_intent.tasks[0].minutes,20);
  for(const [start,end] of [['25:10','26:10'],['21:10','20:10'],['20:60','21:10']]) {
    assert.throws(()=>applyPlanningOperations({reply:'x',operations:[{op:'set_window',start_time:start,end_time:end}]},result.planning_intent,'2030-10-08'),/INVALID_RESPONSE/);
  }
});
test('FEAT-29: Ollama uses native chat, schema, think=false and existing structured state', async () => {
  let sent;
  const result=await ollamaReply({history:[{role:'user',content:'Sửa TOEIC thành 30 phút'}],previous:applyPlanningOperations(initial,null,'2030-10-08').planning_intent,today:'2030-10-08',fetcher:async(url,opts)=>{
    assert.equal(url,'http://127.0.0.1:11434/api/chat');sent=JSON.parse(opts.body);
    return new Response(JSON.stringify({message:{content:JSON.stringify({reply:'Đã sửa.',operations:[{op:'upsert_task',title:'TOEIC',minutes:30}]})}}));
  }});
  assert.equal(sent.model,'qwen3:1.7b');assert.equal(sent.think,false);assert.equal(sent.stream,false);
  assert.equal(sent.format.type,'object');assert.ok(sent.messages[0].content.includes('Đọc tài liệu'));
  assert.equal(result.planning_intent.total_minutes,70);
});
